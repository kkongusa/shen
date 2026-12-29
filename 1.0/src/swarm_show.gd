extends Node

const MidiFile = preload("res://midi_file.gd")
const DEFAULTS := {
	"conductor": "", "playlist": [], "activate_order": [], "deactivate_order": [],
	"activation_hover": 3.0, "deactivation_hover": 3.0,
	"activation_depart": "wait", "deactivation_depart": "wait",
	"activation_delay": 0.0, "deactivation_delay": 0.0, "song_gap": 0.0,
	"hover_height": 8.0, "flash_color": [0.2, 0.8, 1.0],
}
const TIMES := ["activation_hover", "deactivation_hover", "activation_delay", "deactivation_delay", "song_gap"]

var swarm: Node3D
var app: Node
var conductor: Node
var active := false
var phase := ""
var direction := ""
var index := 0
var song := 0
var score_finished := false
var score_error := ""
var song_sources: Array[Node] = []
var quiet_elapsed := -1.0
var show_clock := 0.0
var triggered := false
var last_status := ""
var generation := 0
var configured_routes: Array = []
var pending_movements: Array[Node] = []
var paused_movements: Array[Node] = []
var warnings: Array[String] = []


func _ready() -> void:
	swarm = get_parent()
	app = swarm.get_parent()


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "Invalid swarm show configuration."
	var conductor_id: Variant = data.get("conductor")
	if not conductor_id is String or conductor_id.length() > 64 or "\n" in conductor_id or "\r" in conductor_id:
		return "Invalid swarm conductor identity."
	if not data.get("playlist") is Array or data.playlist.size() > 100:
		return "Choose at most 100 MIDI files for the swarm playlist."
	for path in data.playlist:
		if not path is String or not path.is_absolute_path() or path.begins_with("res://") or path.begins_with("user://") \
				or path.get_extension().to_lower() not in ["mid", "midi"] or "\n" in path or "\r" in path:
			return "Each playlist entry must be an absolute .mid or .midi path."
	for key in ["activate_order", "deactivate_order"]:
		if not data.get(key) is Array or data[key].size() > 16:
			return "Choose at most 16 instruments for each visit order."
		var ids := {}
		for id in data[key]:
			if not id is String or id.is_empty() or id.length() > 64 or "\n" in id or "\r" in id or ids.has(id):
				return "Invalid or duplicate instrument in " + key + "."
			ids[id] = true
	for key in TIMES + ["hover_height"]:
		var value: Variant = data.get(key)
		var low := 0.5 if key == "hover_height" else 0.0
		var high := 200.0 if key == "hover_height" else 3600.0
		if not (value is int or value is float) or not is_finite(float(value)) or value < low or value > high:
			return "Invalid swarm show " + key + "."
	for key in ["activation_depart", "deactivation_depart"]:
		if data.get(key) not in ["wait", "delay"]:
			return "Choose whether the swarm waits or departs after a delay."
	var color: Variant = data.get("flash_color")
	if not color is Array or color.size() != 3:
		return "Invalid swarm activation color."
	for value in color:
		if not (value is int or value is float) or not is_finite(float(value)) or value < 0.0 or value > 1.0:
			return "Invalid swarm activation color."
	return ""


func _error(message: String) -> void:
	if not warnings.is_empty():
		message += " Warning: " + " ".join(warnings)
	last_status = message
	app.status.text = "Swarm show: " + message
	app.swarm_midi_cue_status.emit(message)


func _scene_guard() -> String:
	if app.preview_paused or app.ensemble_preview_active or app.offline_export.active or swarm.replaying or app.get_node("Hail").replaying:
		return "Resume preview and finish ensemble preview or replay before starting the show."
	if app.auto_flight.active:
		return "Stop automatic camera flight before starting the show."
	return ""


func _members() -> Dictionary:
	if not is_instance_valid(conductor) or not app.get_node("Clouds").conductors.has(conductor) or not conductor.enabled:
		return {"error": "The selected conductor is unavailable or disabled."}
	var result := {}
	for route in conductor.routes:
		var instrument: Node3D = conductor.route_instrument(route)
		if not is_instance_valid(instrument) or not instrument.enabled or not app.instruments.objects.has(instrument):
			return {"error": "Every conductor route needs an enabled instrument."}
		if route.get("instrument_id", "").is_empty():
			return {"error": "The show requires Rain Canopy instrument routes."}
		result[instrument.instrument_id] = instrument
	if result.is_empty():
		return {"error": "Assign at least one instrument to the Rain Canopy conductor."}
	return {"items": result}


func start() -> String:
	if active:
		return "Stop the current show before starting another."
	var config: Dictionary = swarm.state.show
	var error := validate(config)
	if error.is_empty():
		error = _scene_guard()
	if not error.is_empty():
		return error
	if config.conductor.is_empty() or config.playlist.is_empty():
		return "Select a conductor and at least one MIDI file."
	if int(swarm.state.loops) < 1:
		return "Choose at least one finite sky-writing sequence repeat."
	var cloud_index: int = app.get_node("Clouds").find_cloud_index(config.conductor)
	if cloud_index < 0:
		return "The selected conductor no longer exists."
	conductor = app.get_node("Clouds").conductors[cloud_index]
	if conductor.active or conductor.ensemble_cue_pending:
		return "Stop the conductor and its pending cues before starting the show."
	var selected := _members()
	if selected.has("error"):
		return selected.error
	for order in [config.activate_order, config.deactivate_order]:
		if order.size() != selected.items.size():
			return "Each visit order must contain every assigned instrument exactly once."
		for id in order:
			if not selected.items.has(id):
				return "An instrument in the visit order is not assigned to this conductor."
	for instrument in selected.items.values():
		if instrument.emergence.is_active() or not instrument.emergence.is_at_submerged_target():
			return "%s must be fully submerged before the show starts." % instrument.instrument_label
	for path in config.playlist:
		var midi: Dictionary = MidiFile.new().load_file(path)
		if midi.has("error"):
			return "Playlist %s: %s" % [path.get_file(), midi.error]
		if midi.notes.is_empty():
			return "Playlist %s contains no note-on events." % path.get_file()
	var plan: Dictionary = conductor.canopy_plan()
	if plan.has("error"):
		return "Rain Canopy: " + str(plan.error)
	generation += 1
	configured_routes = conductor.routes.duplicate(true)
	active = true
	phase = "approach"
	direction = "activate"
	index = 0
	song = 0
	score_finished = false
	score_error = ""
	song_sources.clear()
	quiet_elapsed = -1.0
	show_clock = 0.0
	triggered = false
	pending_movements.clear()
	warnings.clear()
	swarm.proximity_armed = false
	swarm.proximity_pending_completion = false
	swarm.state.merge({"enabled": true, "running": true, "mode": "show", "anchor": []}, true)
	_travel("approach", _vector(swarm.state.home), _vector(swarm.state.center))
	_error("Flying toward the sky-writing destination.")
	return ""


func stop(message: String = "") -> void:
	active = false
	generation += 1
	_resume_movements()
	pending_movements.clear()
	if is_instance_valid(conductor) and conductor.active:
		conductor.stop("Swarm show stopped.")
	_disconnect()
	if not message.is_empty():
		_error(message)


func pause(value: bool) -> void:
	if is_instance_valid(conductor) and conductor.active:
		conductor.set_paused(value)
	if value:
		for movement in pending_movements:
			if is_instance_valid(movement) and movement.is_physics_processing():
				movement.set_physics_process(false)
				paused_movements.append(movement)
	else:
		_resume_movements()


func _resume_movements() -> void:
	for movement in paused_movements:
		if is_instance_valid(movement):
			movement.set_physics_process(true)
	paused_movements.clear()


func _disconnect() -> void:
	if is_instance_valid(conductor) and conductor.playback_ended.is_connected(_playback_ended):
		conductor.playback_ended.disconnect(_playback_ended)


func _playback_ended(completed: bool, message: String) -> void:
	score_finished = completed
	if not completed:
		score_error = message


func _start_song(number: int) -> String:
	if not is_instance_valid(conductor):
		return "The selected conductor was removed."
	_disconnect()
	var error: String = conductor.load_file(swarm.state.show.playlist[number])
	if not error.is_empty():
		return error
	conductor.playback_ended.connect(_playback_ended)
	var was_looping: bool = conductor.looping
	conductor.looping = false
	error = conductor.play()
	conductor.looping = was_looping
	if not error.is_empty():
		_disconnect()
		return error
	for warning in conductor.playback_warnings:
		warnings.append("Playlist item %d: %s" % [number + 1, warning])
	song_sources.assign(conductor.members)
	score_finished = false
	score_error = ""
	quiet_elapsed = -1.0
	app._stop_music()
	_error("Playing playlist item %d of %d: %s. %s" % [number + 1, swarm.state.show.playlist.size(), swarm.state.show.playlist[number].get_file(), conductor.status])
	return ""


func _vector(value: Array) -> Vector3:
	return Vector3(value[0], value[1], value[2])


func _array(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


func _travel(kind: String, from: Vector3, destination: Vector3, from_wander_time: float = -1.0) -> void:
	var previous: Dictionary = swarm.state.get("show_motion", {})
	var cloud_time := 0.0 if kind == "approach" else float(previous.get("cloud_time", 0.0)) + float(swarm.state.elapsed)
	if from_wander_time >= 0.0:
		cloud_time = from_wander_time
	cloud_time = minf(cloud_time, 1000000000.0)
	var distance := from.distance_to(destination)
	if kind in ["approach", "home", "to_writing"] or from_wander_time >= 0.0:
		var extent := _vector(swarm.state.bounds) * 0.5
		var radius := extent.length() + 0.6
		distance += radius + float(swarm.state.home_spread) if kind in ["approach", "home"] else 2.0 * radius
	var duration := maxf(0.25, 1.875 * distance / (float(swarm.state.speed) * 0.9))
	if kind == "approach":
		duration = maxf(duration, float(swarm.state.launch))
	elif kind == "home":
		duration = maxf(duration, float(swarm.state["return"]))
	var extra := {"cloud_time": cloud_time}
	if kind == "to_writing":
		extra.to_wander = true
	if from_wander_time >= 0.0:
		extra.from_wander_time = from_wander_time
	_set_motion(kind, from, destination, duration, extra)


func _set_motion(kind: String, from: Vector3, destination: Vector3, duration: float, extra: Dictionary = {}) -> void:
	swarm.state.show_motion = {"kind": kind, "from": _array(from), "to": _array(destination), "duration": duration}
	swarm.state.show_motion.merge(extra)
	swarm.state.elapsed = 0.0
	swarm.last_usec = Time.get_ticks_usec()
	swarm.changed.emit()


func _point() -> Vector3:
	var motion: Dictionary = swarm.state.show_motion
	var progress := clampf(float(swarm.state.elapsed) / float(motion.duration), 0.0, 1.0)
	return _vector(motion.from).lerp(_vector(motion.to), swarm._ease(progress))


func _visit() -> String:
	var members := _members()
	if members.has("error"):
		return members.error
	var order: Array = swarm.state.show.activate_order if direction == "activate" else swarm.state.show.deactivate_order
	if index >= order.size():
		if direction == "activate":
			phase = "writing"
			_travel("to_writing", _point(), _vector(swarm.state.center))
		else:
			phase = "home"
			_travel("home", _point(), _vector(swarm.state.home))
		return ""
	var instrument: Node3D = members.items.get(order[index])
	if not is_instance_valid(instrument):
		return "An instrument in the visit order is no longer assigned."
	var bounds: AABB = preload("res://island_asset_catalog.gd").model_bounds(instrument)
	var top: float = (instrument.global_transform * bounds).end.y
	if direction == "activate" and instrument.emergence.state == "submerged":
		top += maxf(0.0, instrument.emergence._surface_height() - instrument.global_position.y)
	var water: float = app.ocean.get_node("Water").global_position.y
	var cloud_clearance: float = float(swarm.state.bounds[1]) * 0.5 + 0.6
	var destination := Vector3(instrument.global_position.x, maxf(top, water) + float(swarm.state.show.hover_height) + cloud_clearance, instrument.global_position.z)
	if maxf(absf(destination.x), maxf(absf(destination.y), absf(destination.z))) > 200000.0:
		return "Move the instrument within the swarm's supported world bounds."
	var from_wander_time: float = float(swarm.state.elapsed) if phase == "perform" else -1.0
	phase = "visit"
	_travel("visit", _point(), destination, from_wander_time)
	_error("Flying to %s for %s." % [instrument.instrument_label, direction])
	return ""


func _all_risen() -> bool:
	var members := _members()
	if members.has("error"):
		_fail(members.error)
		return false
	for instrument in members.items.values():
		if instrument.emergence.is_active():
			return false
		if not instrument.emergence.is_at_surface_target():
			_fail("%s did not reach its playing position." % instrument.instrument_label)
			return false
	return true


func _fail(message: String) -> void:
	stop("Show stopped: " + message)
	swarm.state.running = false
	swarm.changed.emit()


func _impact_failure(source: Node) -> String:
	var expected: int = source.performance_notes.size()
	if source.missed == 0 and source.wrong_notes == 0 and source.played == expected:
		return ""
	var label: String = source.instrument.instrument_label
	var detail := "%s: %d/%d impacts, %d expired, %d incorrect" % [label, source.played, expected, source.missed, source.wrong_notes]
	if source.wrong_notes > 0 and not source.first_wrong_note.is_empty():
		var first: Dictionary = source.first_wrong_note
		detail += " (first expected MIDI %d; %s)" % [first.expected, "hit water or another instrument" if first.actual == -1 else "hit MIDI %d" % first.actual]
	return detail


func _movement_finished(_action: String, completed: bool, message: String, movement: Node, label: String, token: int) -> void:
	if not active or token != generation:
		return
	pending_movements.erase(movement)
	if not completed:
		_fail("%s: %s" % [label, message])


func _process(delta: float) -> void:
	if not active or not swarm.state.running or swarm.paused or swarm.replaying:
		return
	show_clock += delta
	if not score_error.is_empty():
		_fail(score_error)
		return
	if not is_instance_valid(conductor):
		_fail("The conductor was removed.")
		return
	if not app.get_node("Clouds").conductors.has(conductor) or not conductor.enabled or conductor.routes != configured_routes:
		_fail("The conductor or its instrument routes changed during the show.")
		return
	var available := _members()
	if available.has("error"):
		_fail(available.error)
		return
	for source in song_sources:
		if not is_instance_valid(source):
			_fail("A playlist audio source was removed before its notes finished.")
			return
	var elapsed: float = swarm.state.elapsed
	var motion: Dictionary = swarm.state.show_motion
	if phase == "approach":
		if not triggered and _point().distance_to(_vector(swarm.state.center)) <= float(swarm.state.midi_trigger_distance):
			var error := _start_song(0)
			if not error.is_empty():
				_fail("Cannot start the intro: " + error)
				return
			triggered = true
		if elapsed >= float(motion.duration):
			if not triggered:
				_fail("The swarm did not reach the intro cue distance.")
				return
			index = 0
			var error := _visit()
			if not error.is_empty():
				_fail(error)
	elif phase == "visit" and elapsed >= float(motion.duration):
		phase = "hover"
		triggered = false
		var point := _vector(motion.to)
		_set_motion("hover", point, point, 1.0, {"cloud_time": minf(1000000000.0, float(motion.cloud_time) + elapsed)})
	elif phase == "hover":
		var config: Dictionary = swarm.state.show
		var hover: float = config.activation_hover if direction == "activate" else config.deactivation_hover
		var depart: String = config.activation_depart if direction == "activate" else config.deactivation_depart
		var delay: float = config.activation_delay if direction == "activate" else config.deactivation_delay
		var order: Array = config.activate_order if direction == "activate" else config.deactivate_order
		var instrument: Node3D = app.instruments.get_instrument(order[index])
		if not is_instance_valid(instrument) or not instrument.enabled:
			_fail("The instrument being visited is unavailable.")
			return
		if not triggered and elapsed >= hover:
			var emergence: Node = instrument.emergence
			var already: bool = emergence.is_at_surface_target() if direction == "activate" else emergence.is_at_submerged_target()
			var callback := _movement_finished.bind(emergence, instrument.instrument_label, generation)
			if not already:
				emergence.finished.connect(callback, CONNECT_ONE_SHOT)
			var error: String = "" if already else (emergence.rise() if direction == "activate" else emergence.lower())
			if not error.is_empty():
				if emergence.finished.is_connected(callback):
					emergence.finished.disconnect(callback)
				_fail("%s: %s" % [instrument.instrument_label, error])
				return
			if not already:
				pending_movements.append(emergence)
			triggered = true
			_error("%s %s." % ["Activating" if direction == "activate" else "Deactivating", instrument.instrument_label])
		if triggered and ((depart == "wait" and not instrument.emergence.is_active()) or (depart == "delay" and elapsed >= hover + delay)):
			if depart == "wait":
				var reached: bool = instrument.emergence.is_at_surface_target() if direction == "activate" else instrument.emergence.is_at_submerged_target()
				if not reached:
					_fail("%s did not reach its requested position." % instrument.instrument_label)
					return
			index += 1
			var error := _visit()
			if not error.is_empty():
				_fail(error)
	elif phase == "writing" and elapsed >= float(motion.duration):
		phase = "perform"
		var center := _vector(swarm.state.center)
		_set_motion("writing", center, center, maxf(0.25, swarm.cycle_duration * int(swarm.state.loops)))
		_error("Writing the configured phrases.")
	elif phase == "home" and elapsed >= float(motion.duration) and pending_movements.is_empty():
		active = false
		swarm.state.running = false
		_disconnect()
		swarm.changed.emit()
		_error("Show complete; swarm returned home.")
	if not active:
		return
	if score_finished:
		var impact_failures := PackedStringArray()
		for source in song_sources:
			if song > 0:
				var detail := _impact_failure(source)
				if not detail.is_empty():
					impact_failures.append(detail)
		if not impact_failures.is_empty():
			var message := "Playlist item %d had missed or incorrect impacts: %s. Check instrument placement and conductor routes." % [song + 1, "; ".join(impact_failures)]
			print("Swarm show: " + message)
			_fail(message)
			return
		for source in song_sources:
			if app.get_node("Hail").has_ringing(source):
				quiet_elapsed = -1.0
				return
		if quiet_elapsed < 0.0:
			quiet_elapsed = show_clock
		var ready := phase == "perform" and _all_risen()
		if not active:
			return
		if song + 1 < swarm.state.show.playlist.size() and ready and show_clock - quiet_elapsed >= float(swarm.state.show.song_gap):
			song += 1
			var error := _start_song(song)
			if not error.is_empty():
				_fail("Cannot start playlist item %d: %s" % [song + 1, error])
				return
		elif song + 1 == swarm.state.show.playlist.size() and phase == "perform" and elapsed >= float(motion.duration) \
				and show_clock - quiet_elapsed >= float(swarm.state.show.song_gap) and _all_risen():
			direction = "deactivate"
			index = 0
			var error := _visit()
			if not error.is_empty():
				_fail(error)
