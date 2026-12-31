extends Node

signal song_started(number: int)

const MidiFile = preload("res://midi_file.gd")
const Lettering = preload("res://swarm_font.gd")
const Fireworks = preload("res://fireworks.gd")
const CameraTour = preload("res://swarm_camera_tour.gd")
const MAX_PHRASES := 100
const DEFAULTS := {
	"finale": "", "finale_hold": 10.0,
	"conductor": "", "playlist": [], "activate_order": [], "deactivate_order": [],
	"activation_hover": 3.0, "deactivation_hover": 3.0,
	"activation_depart": "wait", "deactivation_depart": "wait",
	"activation_delay": 0.0, "deactivation_delay": 0.0, "song_gap": 0.0,
	"hover_height": 8.0, "flash_color": [0.2, 0.8, 1.0], "word_cues": [],
	"quiet_end": true, "quiet_db": -60.0, "debounce": false, "hold_title": false,
	"rain_flash": true, "rain_flash_style": "together", "rain_flash_color": [1.0, 1.0, 1.0],
	"rain_flash_color2": [0.6, 0.2, 1.0], "rain_flash_seconds": 2.5, "finale_flash_seconds": 2.5, "rain_flash_rate": 2.0,
	"record_show": false, "record_height": 2160.0, "record_fps": 30.0,
	"record_size_mode": "window", "record_width": 1080.0, "record_output_height": 1920.0,
	"render_ignore_impact_errors": false,
	"tour_enabled": false, "tour_speed": 12.0, "tour_standoff": 12.0, "tour_clearance": 3.0,
	"fireworks": Fireworks.DEFAULTS,
}
const RECORD_HEIGHTS := [480, 720, 1080, 2160, 4320]
const RECORD_RATES := [24, 30, 60]
const RAIN_FLASH_STYLES := {"together": "Flash together", "twinkle": "Twinkle individually", "steady": "Steady color (no flashing)"}
const HELD_TITLE := 1000000.0  # stands for "until the song ends"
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
# Show clock when the current song's remaining sound dropped below the threshold.
var tail_since := -1.0
var show_clock := 0.0
var triggered := false
var last_status := ""
var generation := 0
var configured_routes: Array = []
var pending_movements: Array[Node] = []
var paused_movements: Array[Node] = []
var warnings: Array[String] = []
var allow_impact_errors := false  # Enabled only by the offline show renderer.
# Seconds from the show clock to the current song's score time.
var song_offset := 0.0
var next_cue := 0
var finale_done := false
var finale_flash_pending := false
var camera_tour: RefCounted


func _ready() -> void:
	swarm = get_parent()
	app = swarm.get_parent()


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "Invalid swarm show configuration."
	var fireworks_error := Fireworks.validate(data.get("fireworks", Fireworks.DEFAULTS))
	if not fireworks_error.is_empty():
		return fireworks_error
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
	var finale: Variant = data.get("finale", "")
	if not finale is String or finale.length() > 64 or Lettering.lines(finale).size() > 4:
		return "The closing message can have at most 64 characters on 4 lines."
	if not Lettering.unsupported(finale).is_empty() or (not finale.is_empty() and Lettering.block(Lettering.lines(finale)).is_empty()):
		return "The closing message supports uppercase A-Z, 0-9, spaces and - . ! ? : ' with | between lines."
	var fireworks: Dictionary = data.get("fireworks", Fireworks.DEFAULTS)
	if fireworks.enabled and fireworks.cue == "finale" and finale.is_empty():
		return "Enter a closing message to fire fireworks when it begins."
	var finale_hold: Variant = data.get("finale_hold", DEFAULTS.finale_hold)
	if not (finale_hold is int or finale_hold is float) or not is_finite(float(finale_hold)) or finale_hold < 0.25 or finale_hold > 120.0:
		return "The closing message hold must be between 0.25 and 120 seconds."
	var quiet_db: Variant = data.get("quiet_db", DEFAULTS.quiet_db)
	if not data.get("quiet_end", DEFAULTS.quiet_end) is bool \
			or not (quiet_db is int or quiet_db is float) or not is_finite(float(quiet_db)) or quiet_db < -90.0 or quiet_db > -20.0:
		return "The quiet song ending threshold must be between -90 and -20 dBFS."
	var record_height: Variant = data.get("record_height", DEFAULTS.record_height)
	var record_fps: Variant = data.get("record_fps", DEFAULTS.record_fps)
	if not data.get("record_show", DEFAULTS.record_show) is bool \
			or not data.get("render_ignore_impact_errors", DEFAULTS.render_ignore_impact_errors) is bool \
			or not (record_height is int or record_height is float) or float(record_height) != int(record_height) \
			or int(record_height) not in RECORD_HEIGHTS \
			or not (record_fps is int or record_fps is float) or float(record_fps) != int(record_fps) \
			or int(record_fps) not in RECORD_RATES:
		return "Invalid swarm show recording setting."
	var size_mode: Variant = data.get("record_size_mode", "legacy")
	if not size_mode is String or size_mode not in ["window", "custom", "legacy"]:
		return "Invalid swarm show render size mode."
	for key in ["record_width", "record_output_height"]:
		var value: Variant = data.get(key, DEFAULTS[key])
		if not (value is int or value is float) or not is_finite(float(value)) \
				or float(value) != floorf(float(value)) or value < 2 or value > 7680 or int(value) % 2 != 0:
			return "Swarm render dimensions must be even numbers from 2 to 7680."
	if size_mode == "custom":
		var width := int(data.get("record_width", DEFAULTS.record_width))
		var height := int(data.get("record_output_height", DEFAULTS.record_output_height))
		if maxi(width, height) > 7680 or mini(width, height) > 4320:
			return "Swarm render dimensions cannot exceed 7680 × 4320 in either orientation."
	if not data.get("hold_title", DEFAULTS.hold_title) is bool:
		return "Invalid swarm title hold setting."
	if not data.get("tour_enabled", DEFAULTS.tour_enabled) is bool:
		return "Invalid camera tour setting."
	for limits in [["tour_speed", 1.0, 60.0], ["tour_standoff", 3.0, 100.0], ["tour_clearance", 1.0, 40.0]]:
		var value: Variant = data.get(limits[0], DEFAULTS[limits[0]])
		if not (value is int or value is float) or not is_finite(float(value)) or value < limits[1] or value > limits[2]:
			return "Invalid camera tour " + limits[0] + "."
	if not data.get("debounce", DEFAULTS.debounce) is bool:
		return "Invalid swarm hail debounce setting."
	if not data.get("rain_flash", DEFAULTS.rain_flash) is bool \
			or data.get("rain_flash_style", DEFAULTS.rain_flash_style) not in RAIN_FLASH_STYLES:
		return "Invalid swarm rain summoning flash."
	for key in ["rain_flash_color", "rain_flash_color2"]:
		var tint: Variant = data.get(key, DEFAULTS[key])
		if not tint is Array or tint.size() != 3:
			return "Invalid swarm rain summoning color."
		for value in tint:
			if not (value is int or value is float) or not is_finite(float(value)) or value < 0.0 or value > 1.0:
				return "Invalid swarm rain summoning color."
	for limits in [["rain_flash_seconds", 0.25, 30.0], ["rain_flash_rate", 0.25, 10.0]]:
		var value: Variant = data.get(limits[0], DEFAULTS[limits[0]])
		if not (value is int or value is float) or not is_finite(float(value)) or value < limits[1] or value > limits[2]:
			return "Invalid swarm " + limits[0] + "."
	var finale_flash: Variant = data.get("finale_flash_seconds", data.get("rain_flash_seconds", DEFAULTS.rain_flash_seconds))
	if not (finale_flash is int or finale_flash is float) or not is_finite(float(finale_flash)) or finale_flash < 0.25 or finale_flash > 30.0:
		return "Invalid swarm finale_flash_seconds."
	var cues: Variant = data.get("word_cues", [])
	if not cues is Array or cues.size() > MAX_PHRASES:
		return "Invalid swarm word cues."
	var previous_song := 0
	var previous_time := 0.0
	for cue in cues:
		if not cue is Dictionary:
			return "Invalid swarm word cue."
		var number: Variant = cue.get("song")
		var time: Variant = cue.get("time")
		if not (number is int or number is float) or number != floorf(number) or number < 2 or number > 100:
			return "Word cues must use playlist song 2 or later; song 1 plays before the swarm can write."
		if not (time is int or time is float) or not is_finite(float(time)) or time < 0.0 or time > 3600.0:
			return "Word cue times must be between 0 and 3600 seconds."
		if number < previous_song or (number == previous_song and time <= previous_time):
			return "Word cues must be in playing order, each later than the one before."
		previous_song = int(number)
		previous_time = float(time)
	return ""


func _cues() -> Array:
	return swarm.state.show.get("word_cues", [])


func _cue_guard() -> String:
	var cues := _cues()
	for i in cues.size():
		if int(cues[i].song) > swarm.state.show.playlist.size():
			return "The cue for '%s' uses song %d, but the playlist has only %d." % [swarm._word_text(i), cues[i].song, swarm.state.show.playlist.size()]
		if i > 0 and int(cues[i].song) == int(cues[i - 1].song):
			var needed: float = swarm._word_times(i).x
			if float(cues[i].time) - float(cues[i - 1].time) < needed:
				return "Cue '%s' at least %.1f s after '%s' so the swarm can reach it, or raise the maximum travel speed." % [
					swarm._word_text(i), ceilf(needed * 10.0) / 10.0, swarm._word_text(i - 1)]
	return ""


func _cloud_clock() -> float:
	var motion: Dictionary = swarm.state.show_motion
	var at: float = swarm.state.elapsed
	# The idle cloud after automatic writing drifts back and forth.
	if motion.kind == "writing":
		var wander: float = swarm.state.wander
		return wander * swarm._ease(pingpong(at / wander, 1.0))
	return minf(1000000000.0, float(motion.get("cloud_time", 0.0)) + at)


func _write_word(word: int) -> void:
	var previous: Dictionary = swarm.state.show_motion
	var at: float = swarm.state.elapsed
	var times: Vector3 = swarm._word_times(word)
	var extra := {"word": word, "cloud_time": _cloud_clock()}
	var shown := int(previous.get("word", -1))
	if shown >= 0 and at < swarm._word_times(shown, float(previous.get("hold", -1.0))).z:
		extra.from_time = at
		if previous.has("hold"):
			extra.from_hold = previous.hold
	var duration := times.z
	# Cued titles stay until their song ends; the closing message keeps its own hold.
	if word < swarm.state.words.size() and swarm.state.show.get("hold_title", DEFAULTS.hold_title):
		extra.hold = HELD_TITLE
		duration = swarm._word_times(word, HELD_TITLE).z
	var center := _vector(swarm.state.center)
	_set_motion("cue", center, center, duration, extra)
	_error("Writing %s." % swarm._word_text(word))


# Lets a held title go once its song has ended, but never before its usual hold.
func _release_title() -> void:
	var motion: Dictionary = swarm.state.show_motion
	if motion.kind != "cue" or float(motion.get("hold", 0.0)) < HELD_TITLE or int(_cues()[int(motion.word)].song) != song + 1:
		return
	var word := int(motion.word)
	motion.hold = maxf(float(swarm.state.hold), float(swarm.state.elapsed) - swarm._word_times(word).x)
	motion.duration = swarm._word_times(word, motion.hold).z


func _fire_cue() -> void:
	next_cue += 1
	_write_word(next_cue - 1)


func _has_finale() -> bool:
	return not str(swarm.state.show.get("finale", "")).is_empty()


# The closing message is timed to be fully formed as the last song ends.
func _update_finale() -> void:
	if phase != "perform" or not _has_finale() or song + 1 != swarm.state.show.playlist.size():
		return
	var motion: Dictionary = swarm.state.show_motion
	if finale_done:
		if finale_flash_pending and swarm.state.elapsed >= swarm._word_times(swarm.state.words.size()).x:
			finale_flash_pending = false
			swarm.state.flash_finale = true
			swarm.state.flash_age = 0.0
		return
	if motion.kind == "writing":
		if swarm.state.elapsed < float(motion.duration):
			return
	elif next_cue < _cues().size() or not _word_shown():
		return
	var word: int = swarm.state.words.size()
	if score_finished or show_clock + song_offset >= conductor.duration - swarm._word_times(word).x:
		finale_done = true
		finale_flash_pending = true
		swarm.state.flash_finale = false
		swarm.state.flash_age = -1.0
		_write_word(word)
		app.get_node("Fireworks").cue("finale")


# True once the word on screen, if any, has fully formed and been held.
func _word_shown() -> bool:
	var word := int(swarm.state.show_motion.word)
	return word < 0 or swarm.state.elapsed >= swarm._word_times(word).y


func _update_cues() -> void:
	var cues := _cues()
	if phase != "perform" or cues.is_empty() or next_cue >= cues.size() or song < 1 or int(cues[next_cue].song) != song + 1:
		return
	var word := int(swarm.state.show_motion.word)
	if word >= 0 and swarm.state.elapsed < swarm._word_times(word).x:
		return
	# Start early enough for the word to be fully formed on its cue.
	if show_clock + song_offset >= float(cues[next_cue].time) - swarm._word_times(next_cue).x:
		_fire_cue()


# Holds back the next song until the swarm is ready for its first cue.
func _cue_ready_for_next_song() -> bool:
	var cues := _cues()
	if cues.is_empty():
		return true
	if next_cue < cues.size() and int(cues[next_cue].song) <= song + 1:
		return false
	var word := int(swarm.state.show_motion.word)
	if word >= 0 and int(cues[word].song) == song + 2:
		if float(cues[word].time) == 0.0:
			return swarm.state.elapsed >= swarm._word_times(word).x
		return swarm.state.elapsed >= swarm._word_times(word).x - float(cues[word].time) - conductor.lead_time
	return _word_shown()


# Song-start titles and other early cues begin while the previous notes are ringing.
func _prepare_next_title() -> void:
	var cues := _cues()
	if phase == "perform" and next_cue < cues.size() and int(cues[next_cue].song) == song + 2 \
			and (float(cues[next_cue].time) == 0.0 \
				or float(cues[next_cue].time) + conductor.lead_time < swarm._word_times(next_cue).x) and _word_shown():
		_fire_cue()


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
	var cue_error := _cue_guard()
	if not cue_error.is_empty():
		return cue_error
	camera_tour = null
	if config.get("tour_enabled", DEFAULTS.tour_enabled):
		camera_tour = CameraTour.new()
		error = camera_tour.prepare(app, conductor, config.activate_order, config, plan)
		if not error.is_empty():
			camera_tour = null
			return error
		camera_tour.lock_camera()
	generation += 1
	next_cue = 0
	finale_done = false
	finale_flash_pending = false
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
	app.get_node("Fireworks").stop()
	app.get_node("Fireworks").cue("start")
	_travel("approach", _vector(swarm.state.home), _vector(swarm.state.center))
	_error("Flying toward the sky-writing destination.")
	return ""


func stop(message: String = "") -> void:
	active = false
	if camera_tour != null:
		camera_tour.stop()
		camera_tour = null
	app.get_node("Fireworks").stop()
	generation += 1
	swarm.state.flash_age = -1.0
	swarm.state.flash_finale = false
	_set_single_hit(false)
	_resume_movements()
	pending_movements.clear()
	if is_instance_valid(conductor) and conductor.active:
		conductor.stop("Swarm show stopped.")
	_disconnect()
	if not message.is_empty():
		_error(message)


func pause(value: bool) -> void:
	app.get_node("Fireworks").set_audio_paused(value)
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


func _set_single_hit(value: bool) -> void:
	if is_instance_valid(app):
		app.get_node("Hail").single_hit = value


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
	swarm.state.flash_finale = false
	swarm.state.flash_age = 0.0
	_set_single_hit(swarm.state.show.get("debounce", DEFAULTS.debounce))
	song_offset = -conductor.lead_time - show_clock
	score_finished = false
	score_error = ""
	quiet_elapsed = -1.0
	tail_since = -1.0
	app._stop_music()
	_error("Playing playlist item %d of %d: %s. %s" % [number + 1, swarm.state.show.playlist.size(), swarm.state.show.playlist[number].get_file(), conductor.status])
	song_started.emit(number)
	return ""


# Ends a song once all its notes have struck and what is left can barely be heard.
func _end_quiet_song() -> void:
	var settings: Dictionary = swarm.state.show
	if not settings.get("quiet_end", DEFAULTS.quiet_end) or song_sources.is_empty():
		return
	var hail: Node = app.get_node("Hail")
	var level := 0.0
	for source in song_sources:
		if source.active and (source.next_note < source.performance_notes.size() or not source.pending.is_empty()):
			tail_since = -1.0
			return
		level += hail.ringing_peak(source)
	if level > db_to_linear(float(settings.get("quiet_db", DEFAULTS.quiet_db))):
		tail_since = -1.0
		return
	if tail_since < 0.0:
		tail_since = show_clock
	if show_clock - tail_since >= hail.quiet_hold_seconds:
		for source in song_sources:
			source.end_quiet_tail()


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
			app.get_node("Fireworks").cue("home")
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
	var from_wander_time: float = -1.0
	if phase == "perform":
		from_wander_time = _cloud_clock()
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


func _check_impacts() -> bool:
	if song <= 0:
		return true
	var failures := PackedStringArray()
	for source in song_sources:
		var detail := _impact_failure(source)
		if not detail.is_empty():
			failures.append(detail)
	if failures.is_empty():
		return true
	var message := "Playlist item %d had missed or incorrect impacts: %s. Check instrument placement and conductor routes." % [song + 1, "; ".join(failures)]
	if not allow_impact_errors:
		print("Swarm show: " + message)
		_fail(message)
		return false
	if not warnings.has(message):
		warnings.append(message)
		push_warning("Swarm show: " + message + " Continuing offline rendering.")
		_error("Continuing offline rendering despite impact errors.")
	return true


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
	app.get_node("Fireworks").advance(delta)
	if camera_tour != null:
		if phase == "perform" and song > 0 and not score_finished and not camera_tour.returning:
			camera_tour.begin()
		camera_tour.advance(delta)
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
		app.get_node("Fireworks").cue("writing")
		var center := _vector(swarm.state.center)
		if _cues().is_empty():
			_set_motion("writing", center, center, maxf(0.25, swarm.cycle_duration * int(swarm.state.loops)))
			_error("Writing the configured phrases.")
		else:
			_set_motion("cue", center, center, 1.0, {"word": -1, "cloud_time": 0.0})
			_error("Waiting for the first word cue.")
	elif phase == "home" and elapsed >= float(motion.duration) and pending_movements.is_empty() \
			and not app.get_node("Fireworks").running and not swarm.finale_flash_active() \
			and (camera_tour == null or camera_tour.finished):
		active = false
		swarm.state.running = false
		if camera_tour != null:
			camera_tour.unlock_camera()
		_set_single_hit(false)
		_disconnect()
		swarm.changed.emit()
		_error("Show complete; swarm returned home.")
	if not active:
		return
	if not score_finished:
		for source in song_sources:
			song_offset = source.clock - show_clock
			break
	_end_quiet_song()
	if camera_tour != null and score_finished and song + 1 == swarm.state.show.playlist.size() and not camera_tour.returning:
		if not camera_tour.started:
			warnings.append("Camera tour did not start before the playlist ended.")
		camera_tour.return_home()
	if score_finished:
		_release_title()
	_update_cues()
	_update_finale()
	elapsed = swarm.state.elapsed
	motion = swarm.state.show_motion
	if score_finished:
		if not _check_impacts():
			return
		_prepare_next_title()
		for source in song_sources:
			if app.get_node("Hail").has_ringing(source):
				quiet_elapsed = -1.0
				return
		if quiet_elapsed < 0.0:
			quiet_elapsed = show_clock
		var ready := phase == "perform" and _all_risen()
		if not active:
			return
		if song + 1 < swarm.state.show.playlist.size() and ready and show_clock - quiet_elapsed >= float(swarm.state.show.song_gap) \
				and _cue_ready_for_next_song():
			song += 1
			var error := _start_song(song)
			if not error.is_empty():
				_fail("Cannot start playlist item %d: %s" % [song + 1, error])
				return
		elif song + 1 == swarm.state.show.playlist.size() and phase == "perform" and elapsed >= float(motion.duration) \
				and next_cue >= _cues().size() and (finale_done or not _has_finale()) and show_clock - quiet_elapsed >= float(swarm.state.show.song_gap) and _all_risen():
			direction = "deactivate"
			app.get_node("Fireworks").cue("deactivate")
			index = 0
			var error := _visit()
			if not error.is_empty():
				_fail(error)
