extends Node

signal status_changed
signal impact(expected_time: float, actual_time: float, note: int, velocity: int)
signal finished
signal interrupted(message: String)
signal show_action_result(action: String, request_id: String, error: String)

const MidiFile = preload("res://midi_file.gd")
const PreferencesFile = preload("res://preferences_file.gd")
const HailSystem = preload("res://hail_system.gd")
const HIT_LINGER := HailSystem.HIT_LINGER
const MAX_SILENCE := 3600.0
const FIT_FOOTPRINT_SCALE := PreferencesFile.DEFAULTS.cloud_footprint_percent / 100.0
const DEFAULTS := {
	"target": "", "file": "", "include_percussion": false,
	"loop": false, "custom_silence": false, "silence_before": 0.0, "silence_after": 0.0,
	"ignore_velocity": false, "drop_height": 4.0,
}

var instrument: Node3D:
	get:
		return manager.target(target_id)
var cloud: Node3D
var manager: Node
var target_id := ""
var selected_path := ""
var ignore_velocity := false
var drop_height := 4.0
var hail_budget := 0
var path := ""
var source_notes: Array = []
var notes: Array[Dictionary] = []
var duration := 0.0
var performance_notes: Array[Dictionary] = []
var performance_duration := 0.0
var performance_loop := false
var performance_custom_silence := false
var conductor_owner: Node
var include_percussion := false
var loop_enabled := false
var custom_silence := false
var silence_before := 0.0
var silence_after := 0.0
var skipped_range := 0
var skipped_drums := 0
var active := false
var paused := false
var clock := 0.0
var next_note := 0
var played := 0
var flight_time := 0.0
var flight_height := 0.0
var step := 0.0
var gravity := 0.0
var flight_steps := 0
var launch_cycle := 0
var cycle_start := 0.0
var ring_end := -1.0
var quiet_since := -1.0
var tail_fading := false
var trajectory_plan: Dictionary = {}
var source_geometry: Dictionary = {}
var pending: Dictionary = {}
var launch_map: Dictionary = {}
var launch_origin := Vector3.ZERO
var launch_basis := Basis.IDENTITY
var aimed_trajectories := false
var fit_centered := false
var keep_current_size := false
var canopy_lane := false
var missed := 0
var performance_launch_until := INF
var wrong_notes := 0
var first_wrong_note: Dictionary = {}
var physics: Node3D:
	get:
		return manager.get_parent().get_node("Hail")
var status := "Choose a MIDI file; no matching WAV is needed."


static func owner_of(node: Node) -> Node:
	return HailSystem.owner_of(node)


static func validate_settings(data: Variant) -> String:
	if not data is Dictionary:
		return "Invalid cloud MIDI settings."
	for key in DEFAULTS:
		if not data.has(key):
			return "Missing cloud MIDI setting: " + key
		var value: Variant = data[key]
		if DEFAULTS[key] is bool:
			if not value is bool:
				return "Invalid cloud MIDI checkbox: " + key
		elif key in ["silence_before", "silence_after", "drop_height"]:
			var minimum := 0.5 if key == "drop_height" else 0.0
			var maximum := 80.0 if key == "drop_height" else MAX_SILENCE
			if not (value is float or value is int) or not is_finite(float(value)) or value < minimum or value > maximum or not is_equal_approx(float(value), snappedf(float(value), 0.1)):
				return "Invalid cloud MIDI " + key
		elif not value is String:
			return "Invalid cloud MIDI " + key
		elif key == "target" and (value.length() > 64 or "\n" in value or "\r" in value):
			return "Invalid launch-map reference identity."
		elif key == "file" and ("\n" in value or "\r" in value or (not value.is_empty() and (not value.is_absolute_path() or value.begins_with("res://") or value.begins_with("user://") or value.get_extension().to_lower() not in ["mid", "midi"]))):
			return "Use an absolute .mid or .midi path for cloud MIDI."
	if data.has("launch_map"):
		if not data.launch_map is Dictionary or data.launch_map.size() > 128:
			return "Invalid cloud launch map."
		for key in data.launch_map:
			if not key is String or not key.is_valid_int() or str(int(key)) != key or int(key) < 0 or int(key) > 127:
				return "Invalid launch-map MIDI note."
			var point: Variant = data.launch_map[key]
			if not _valid_position(point):
				return "Invalid launch-map position."
	if data.has("launch_origin") and not _valid_position(data.launch_origin):
		return "Invalid launch-map origin."
	if data.has("launch_rotation") and not _valid_position(data.launch_rotation):
		return "Invalid launch-map rotation."
	if data.has("aimed_trajectories") and not data.aimed_trajectories is bool:
		return "Invalid aimed trajectories checkbox."
	if data.has("fit_centered") and not data.fit_centered is bool:
		return "Invalid fitted cloud alignment."
	if data.has("keep_current_size") and not data.keep_current_size is bool:
		return "Invalid keep current cloud size checkbox."
	return ""


static func _valid_position(value: Variant) -> bool:
	if not value is Array or value.size() != 3:
		return false
	for coordinate in value:
		if not (coordinate is float or coordinate is int) or not is_finite(float(coordinate)) or absf(float(coordinate)) > 1000000.0:
			return false
	return true


func settings_snapshot() -> Dictionary:
	var points := {}
	var angles := launch_basis.get_euler()
	for note in launch_map:
		var point: Vector3 = launch_map[note]
		points[str(note)] = [point.x, point.y, point.z]
	return {"target": target_id, "file": selected_path, "include_percussion": include_percussion,
		"loop": loop_enabled, "custom_silence": custom_silence, "silence_before": silence_before,
		"silence_after": silence_after, 		"ignore_velocity": ignore_velocity, "drop_height": drop_height, "launch_map": points,
		"launch_origin": [launch_origin.x, launch_origin.y, launch_origin.z],
		"launch_rotation": [angles.x, angles.y, angles.z], "aimed_trajectories": aimed_trajectories,
		"fit_centered": fit_centered, "keep_current_size": keep_current_size}


func apply_settings(data: Dictionary) -> String:
	if active:
		return "Stop this cloud before applying MIDI settings."
	var error := validate_settings(data)
	if not error.is_empty():
		return error
	target_id = data.target
	ignore_velocity = data.ignore_velocity
	drop_height = data.drop_height
	include_percussion = data.include_percussion
	loop_enabled = data.loop
	custom_silence = data.custom_silence
	silence_before = data.silence_before
	silence_after = data.silence_after
	aimed_trajectories = data.get("aimed_trajectories", false)
	fit_centered = data.get("fit_centered", false)
	keep_current_size = data.get("keep_current_size", false)
	launch_map.clear()
	for note in data.get("launch_map", {}):
		var point: Array = data.launch_map[note]
		launch_map[int(note)] = Vector3(point[0], point[1], point[2])
	launch_origin = Vector3.ZERO
	if not launch_map.is_empty():
		var bounds := AABB(launch_map.values()[0], Vector3.ZERO)
		for point in launch_map.values():
			bounds = bounds.expand(point)
		launch_origin = bounds.get_center()
		launch_origin.y = bounds.end.y
	if data.has("launch_origin"):
		var origin: Array = data.launch_origin
		launch_origin = Vector3(origin[0], origin[1], origin[2])
	var angles: Array = data.get("launch_rotation", [0.0, 0.0, 0.0])
	launch_basis = Basis.from_euler(Vector3(angles[0], angles[1], angles[2]))
	if not data.file.is_empty():
		return load_file(data.file)
	selected_path = ""
	path = ""
	source_notes.clear()
	notes.clear()
	duration = 0.0
	_status("Choose a MIDI file; no matching WAV is needed.")
	return ""


func set_target(id: String) -> String:
	if active:
		return "Stop this cloud before changing its launch-map reference."
	if not id.is_empty() and manager.target(id) == null:
		return "Unknown launch-map reference."
	if id == target_id:
		return ""
	stop()
	target_id = id
	fit_centered = false
	launch_map.clear()
	launch_origin = Vector3.ZERO
	launch_basis = Basis.IDENTITY
	_filter_notes()
	status_changed.emit()
	return ""


func geometry() -> Dictionary:
	return {"transform": cloud.global_transform, "size": cloud.get_node("Volume").mesh.size}


func _reference_origin() -> Dictionary:
	var origin: Vector3 = instrument.hail_placement(0.0)
	if not fit_centered:
		return {"origin": origin}
	if not manager.get_node("../Instruments").objects.has(instrument):
		return {"error": "Choose an instrument to calibrate a fitted cloud."}
	var orientation := instrument.global_basis.orthonormalized()
	var profile: Dictionary = instrument.cloud_fit_profile(Transform3D(orientation, origin))
	if profile.has("error"):
		return profile
	var center: Vector3 = profile.bounds.get_center()
	return {"origin": origin + orientation * Vector3(center.x, 0.0, center.z)}


func calibrate() -> String:
	if active:
		return "Stop this cloud before recalibrating its launch map."
	if not is_instance_valid(instrument) or not instrument.enabled:
		return "Enable the reference instrument to calibrate a launch map."
	if instrument.emergence != null and not instrument.emergence.is_playable():
		return "Finish raising the reference instrument before calibrating its launch map."
	var calibration := calibration_at_height(instrument.global_position.y)
	if calibration.has("error"):
		return calibration.error
	apply_calibration(calibration)
	return ""


func calibration_at_height(height: float) -> Dictionary:
	var reference := _reference_origin()
	if reference.has("error"):
		return reference
	var offset := Vector3.UP * (height - instrument.global_position.y)
	var points: Dictionary = instrument.launch_points()
	for note in points:
		points[note] += offset
	return {"map": points, "origin": reference.origin + offset, "basis": cloud.global_basis.orthonormalized()}


func apply_calibration(calibration: Dictionary) -> void:
	launch_map = calibration.map
	launch_origin = calibration.origin
	launch_basis = calibration.basis
	_filter_notes()
	status_changed.emit()


func set_aimed_trajectories(value: bool) -> String:
	if active:
		return "Stop this cloud before changing its trajectory mode."
	aimed_trajectories = value
	status_changed.emit()
	return ""


func focus_camera() -> String:
	if launch_map.is_empty():
		var error := calibrate()
		if not error.is_empty():
			return error
	var camera: Camera3D = manager.get_parent().get_node("Ocean/Camera")
	var volume: MeshInstance3D = cloud.get_node("Volume")
	var bounds: AABB = volume.global_transform * volume.mesh.get_aabb()
	for point in launch_map.values():
		var destination: Vector3 = point
		if not aimed_trajectories:
			destination = cloud.to_global(launch_basis.inverse() * (point - launch_origin))
			destination.y = physics.water.global_position.y
		bounds = bounds.expand(destination)
	var viewport_size := camera.get_viewport().get_visible_rect().size
	var aspect := viewport_size.x / viewport_size.y
	var half_fov := deg_to_rad(camera.fov) * 0.5
	var other_fov := atan(tan(half_fov) / aspect if camera.keep_aspect == Camera3D.KEEP_WIDTH else tan(half_fov) * aspect)
	var distance := bounds.size.length() * 0.55 / sin(minf(half_fov, other_fov))
	camera.global_position = bounds.get_center() + Vector3(0, 0.8, 1).normalized() * distance
	camera.look_at(bounds.get_center(), Vector3.UP)
	return ""


func place_above_target() -> String:
	if active:
		return "Stop this cloud before placing it."
	if not is_instance_valid(instrument) or not instrument.enabled:
		return "Enable and choose the launch-map reference first."
	if instrument.emergence != null and not instrument.emergence.is_playable():
		return "Finish raising the reference instrument before placing the cloud."
	var reference := _reference_origin()
	if reference.has("error"):
		return reference.error
	stop()
	var size: Vector3 = cloud.get_node("Volume").mesh.size
	var orientation := instrument.global_basis.orthonormalized()
	var origin: Vector3 = reference.origin
	var location: Vector3 = origin + Vector3.UP * drop_height + orientation.y * size.y * 0.12
	manager.place_cloud(manager.objects.find(cloud), location, orientation)
	return calibrate()


func place_above_reference() -> String:
	if not is_instance_valid(instrument) or not manager.get_node("../Instruments").objects.has(instrument):
		return place_above_target()
	var percent: float = manager.get_parent().general_settings.values.cloud_footprint_percent
	return fit_above_instrument(keep_current_size, percent / 100.0)


func set_keep_current_size(value: bool) -> void:
	keep_current_size = value
	status_changed.emit()


func instrument_fit_plan(allow_resting: bool = false, scale: float = FIT_FOOTPRINT_SCALE, keep_size: bool = false) -> Dictionary:
	if active:
		return {"error": "Stop this cloud before fitting it."}
	if not is_instance_valid(instrument) or not manager.get_node("../Instruments").objects.has(instrument) or not instrument.enabled:
		return {"error": "Choose an enabled instrument as the reference."}
	if instrument.emergence != null and (instrument.emergence.is_active() or (not allow_resting and not instrument.emergence.is_playable())):
		return {"error": "Finish raising the instrument before fitting the cloud."}
	var orientation := instrument.global_basis.orthonormalized()
	var origin: Vector3 = instrument.hail_placement(0.0)
	var reference := Transform3D(orientation, origin)
	var geometry: Dictionary = instrument.cloud_fit_profile(reference)
	if geometry.has("error"):
		return geometry
	var bounds: AABB = geometry.bounds
	var current_size: Vector3 = cloud.get_node("Volume").mesh.size
	var width := current_size.x if keep_size else bounds.size.x * scale
	var depth := current_size.z if keep_size else bounds.size.z * scale
	if width < 2.0 or depth < 2.0:
		return {"error": "The fitted instrument footprint is smaller than the minimum cloud size."}
	if width > manager.MAX_FOOTPRINT_SIZE or depth > manager.MAX_FOOTPRINT_SIZE:
		return {"error": "The fitted instrument exceeds the maximum cloud footprint."}
	var center := bounds.get_center()
	origin += orientation * Vector3(center.x, 0.0, center.z)
	var calibration_origin := origin
	var current_height := current_size.y
	var required_height := current_height
	var lowest_world_offset := 0.0
	for target in geometry.targets.values():
		var point: Vector3 = target.point
		var local_y := (orientation.inverse() * (point - origin)).y
		# HailSystem offsets the pattern by -0.12 of the cloud height.
		required_height = maxf(required_height, maxf(-local_y / 0.38, local_y / 0.62))
		lowest_world_offset = minf(lowest_world_offset, point.y - origin.y)
	if required_height > current_height:
		if keep_size:
			return {"error": "The current cloud is too short for the instrument's playing surfaces. Increase its height or turn off Keep current size."}
		required_height = ceilf(required_height * 2.0) / 2.0
	if required_height > manager.MAX_HEIGHT:
		return {"error": "The instrument's playing surfaces exceed the maximum cloud height."}
	var minimum_surface: float = (reference * bounds).end.y - lowest_world_offset
	origin.y = maxf(origin.y, minimum_surface + HailSystem.RADIUS)
	var location := origin + Vector3.UP * drop_height + orientation.y * required_height * 0.12
	return {"size": Vector3(width, required_height, depth), "transform": Transform3D(orientation, location), "calibration_origin": calibration_origin}


func fit_above_instrument(keep_size: bool = false, scale: float = FIT_FOOTPRINT_SCALE) -> String:
	var plan := instrument_fit_plan(false, scale, keep_size)
	if plan.has("error"):
		return plan.error
	apply_instrument_fit(plan)
	return ""


func apply_instrument_fit(plan: Dictionary) -> void:
	var index: int = manager.objects.find(cloud)
	var pose: Transform3D = plan.transform
	var points: Dictionary = instrument.launch_points()
	stop()
	fit_centered = true
	manager.configurations[index].size = [plan.size.x, plan.size.y, plan.size.z]
	manager.place_cloud(index, pose.origin, pose.basis)
	apply_calibration({"map": points, "origin": plan.calibration_origin, "basis": cloud.global_basis.orthonormalized()})


func _status(message: String) -> void:
	status = message
	status_changed.emit()


func load_file(filename: String) -> String:
	if active:
		return "Stop MIDI playback before selecting another file."
	selected_path = filename
	var result := MidiFile.new().load_file(filename)
	path = ""
	source_notes = []
	notes.clear()
	duration = 0.0
	if result.has("error"):
		_status("MIDI error: " + result.error)
		return result.error
	if result.notes.is_empty():
		_status("MIDI error: the file has no note-on events.")
		return "The MIDI file has no note-on events."
	path = filename
	source_notes = result.notes
	duration = result.duration
	_filter_notes()
	return ""


func set_percussion(value: bool) -> String:
	if active:
		return "Stop MIDI playback before changing percussion filtering."
	include_percussion = value
	_filter_notes()
	return ""


func set_playback_options(loop_value: bool, custom: bool, before: float, after: float) -> String:
	if active:
		return "Stop MIDI playback before changing looping or silence."
	for seconds in [before, after]:
		if not is_finite(seconds) or seconds < 0 or seconds > MAX_SILENCE or not is_equal_approx(seconds, snappedf(seconds, 0.1)):
			return "Silence must be 0-3600 seconds, in 0.1-second steps."
	loop_enabled = loop_value
	custom_silence = custom
	silence_before = before
	silence_after = after
	status_changed.emit()
	return ""


func _filter_notes() -> void:
	notes.clear()
	skipped_range = 0
	skipped_drums = 0
	for note in source_notes:
		if note.channel == 9 and not include_percussion:
			skipped_drums += 1
		elif (not launch_map.is_empty() and not launch_map.has(int(note.note))) or (launch_map.is_empty() and (not is_instance_valid(instrument) or note.note < instrument.FIRST_NOTE or note.note > instrument.LAST_NOTE)):
			skipped_range += 1
		else:
			notes.append(note)
	if not path.is_empty():
		_status("%d playable notes; %d drums and %d out-of-range notes skipped." % [notes.size(), skipped_drums, skipped_range])


func request_show_action(action: String, request_id: String = "") -> void:
	var conductor = manager.conductor_for(cloud)
	var error: String = (conductor.play() if conductor != null and conductor.enabled else play()) if action == "play" else "Unknown cloud MIDI show action: " + action
	show_action_result.emit(action, request_id, error)


func play() -> String:
	var conductor = manager.conductor_for(cloud)
	if conductor != null and conductor.enabled:
		return "Use the conductor controls to play this cloud."
	return _play(notes, duration, loop_enabled, custom_silence, null)


func play_conducted(events: Array[Dictionary], score_duration: float, looping: bool, owner: Node) -> String:
	return _play(events, score_duration, looping, false, owner)


func _play(events: Array[Dictionary], score_duration: float, looping: bool, custom: bool, owner: Node) -> String:
	if manager.get_parent().ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview before playback."
	if active:
		return "The MIDI score is already playing."
	if not canopy_lane and manager.canopy_busy(cloud):
		return "Stop this cloud's Rain Canopy before playing it separately."
	if is_instance_valid(conductor_owner):
		return "This cloud is reserved by a conductor."
	if not is_instance_valid(cloud) or not cloud.is_inside_tree():
		return "Choose an existing cloud before playing MIDI."
	if launch_map.is_empty():
		var error := calibrate()
		if not error.is_empty():
			return error
	if physics.preview_paused:
		return "Resume the preview before playing MIDI."
	if events.is_empty():
		return "Choose a MIDI file with notes in the launch map's range, or include percussion."
	if physics.appearance.get("comet", false):
		for event in events:
			if not _valid_comet_duration(event):
				return "MIDI comet note lengths must be between 0 and %.0f seconds." % HailSystem.MAX_COMET_DURATION
	gravity = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
	var direction: Vector3 = ProjectSettings.get_setting("physics/3d/default_gravity_vector", Vector3.DOWN)
	if gravity <= 0 or not direction.is_equal_approx(Vector3.DOWN) or not is_equal_approx(Engine.time_scale, 1.0):
		return "MIDI hail requires downward gravity and normal simulation speed."
	step = 1.0 / Engine.physics_ticks_per_second
	var points := {}
	for note in events:
		points[int(note.note)] = launch_map[int(note.note)]
	var plan: Dictionary = physics.plan(points, cloud, step, gravity, launch_origin, aimed_trajectories, launch_basis, canopy_lane)
	if plan.has("error"):
		return plan.error
	flight_steps = plan.steps
	# Godot integrates gravity in fixed steps; include the contact-reporting step.
	flight_height = 0.5 * gravity * step * step * flight_steps * (flight_steps + 1)
	flight_time = (flight_steps + 1) * step
	if canopy_lane:
		var scheduled_events: Array[Dictionary] = []
		for event in events:
			var scheduled: Dictionary = event.duplicate()
			scheduled.flight_time = (maxi(4, ceili(plan.paths[int(event.note)].fall_steps)) + 1) * step
			flight_time = maxf(flight_time, scheduled.flight_time)
			var launch_time: float = scheduled.time - scheduled.flight_time
			scheduled.loop_cycle = floori(launch_time / score_duration) if looping and score_duration > 0.0 else 0
			scheduled.launch_time = launch_time - int(scheduled.loop_cycle) * score_duration
			scheduled_events.append(scheduled)
		scheduled_events.sort_custom(func(a, b): return a.launch_time < b.launch_time)
		events = scheduled_events
	if looping and not custom and score_duration <= 0:
		return "This MIDI has no positive loop duration. Enable custom silence to loop its ringing."
	var window: float = plan.airtime + HIT_LINGER + step * 2
	var passes := 1
	if looping and not custom:
		if window / score_duration * events.size() > HailSystem.MAX_HAIL:
			return _budget_error()
		passes = ceili(window / score_duration) + 1
	var first := 0
	hail_budget = 0
	for index in events.size() * passes:
		var event := events[index % events.size()]
		var when := float(event.get("launch_time", float(event.time) - flight_time)) + (index / events.size()) * score_duration
		while when - (float(events[first % events.size()].get("launch_time", float(events[first % events.size()].time) - flight_time)) + (first / events.size()) * score_duration) > window:
			first += 1
		if index - first + 1 > HailSystem.MAX_HAIL:
			return _budget_error()
		hail_budget = maxi(hail_budget, index - first + 1)
	if hail_budget + physics.reserved(self) > HailSystem.MAX_HAIL:
		return _budget_error()
	physics.clear_emitter(self)
	performance_notes = events.duplicate()
	performance_duration = score_duration
	performance_loop = looping
	performance_launch_until = INF
	performance_custom_silence = custom
	conductor_owner = owner
	trajectory_plan = plan
	source_geometry = geometry()
	active = true
	paused = false
	clock = 0.0 if custom else -flight_time
	next_note = 0
	played = 0
	missed = 0
	wrong_notes = 0
	first_wrong_note.clear()
	launch_cycle = 0
	if canopy_lane and looping:
		for event in events:
			launch_cycle = mini(launch_cycle, event.loop_cycle)
	cycle_start = 0.0
	ring_end = -1.0
	quiet_since = -1.0
	tail_fading = false
	pending.clear()
	if custom:
		_launch_due()
		if not active:
			return status
	_status("Playing MIDI.")
	return ""


func _budget_error() -> String:
	return "Clouds exceed the shared %d-stone flight budget. Lower the cloud, stop another cloud or use a less dense MIDI arrangement." % HailSystem.MAX_HAIL


func set_paused(value: bool, coordinated: bool = false) -> void:
	if is_instance_valid(conductor_owner) and not coordinated:
		conductor_owner.set_paused(value)
		return
	if not active:
		return
	paused = value
	physics.refresh_pause()
	_status("MIDI paused." if value else "Playing MIDI.")


func stop(message: String = "MIDI stopped.") -> void:
	var was_active := active
	var had_score := active or played > 0
	active = false
	paused = false
	next_note = 0
	played = 0
	wrong_notes = 0
	first_wrong_note.clear()
	clock = 0.0
	launch_cycle = 0
	cycle_start = 0.0
	ring_end = -1.0
	quiet_since = -1.0
	tail_fading = false
	pending.clear()
	trajectory_plan.clear()
	source_geometry.clear()
	physics.clear_emitter(self)
	physics.refresh_pause()
	if had_score:
		_status(message)
	if was_active:
		interrupted.emit(message)


func _physics_process(delta: float) -> void:
	if not active or paused or physics.preview_paused:
		return
	if geometry() != source_geometry:
		stop("MIDI stopped: source cloud geometry changed. Restart playback.")
		return
	if absf(delta - step) > step * 0.001:
		stop("MIDI stopped: physics timing changed. Restart playback.")
		return
	clock += delta
	_launch_due()
	if not active:
		return
	if performance_custom_silence and next_note == performance_notes.size() and pending.is_empty():
		if ring_end < 0:
			if not _ringing_finished():
				return
			ring_end = clock
			physics.clear_emitter(self, false)
		if clock + 0.000001 >= ring_end + silence_after:
			if performance_loop:
				cycle_start = ring_end + silence_after
				launch_cycle += 1
				next_note = 0
				ring_end = -1.0
				quiet_since = -1.0
				tail_fading = false
				_launch_due()
			else:
				_finish()
	elif not performance_custom_silence and not performance_loop and next_note == performance_notes.size() and pending.is_empty() and clock >= performance_duration:
		_finish()


func _ringing_finished() -> bool:
	if not physics.has_ringing(self):
		return true
	if physics.full_ring_out or tail_fading:
		return false
	var tail: Dictionary = physics.quiet_tail_state(self)
	if tail.level > 1.0:
		quiet_since = -1.0
		return false
	if quiet_since < 0:
		quiet_since = clock
	if clock + 0.000001 >= quiet_since + float(tail.hold):
		physics.fade_emitter(self)
		tail_fading = true
	return false


# For a conductor's player once every note has struck: fades what still rings.
func end_quiet_tail() -> void:
	physics.fade_emitter(self)
	if active:
		_finish()


func _finish() -> void:
	active = false
	_status("Finished: %d physical impacts, %d expired stones." % [played, missed])
	finished.emit()


func _valid_comet_duration(event: Dictionary) -> bool:
	if not event.has("key_duration"):
		return true
	var value: Variant = event.key_duration
	return (value is float or value is int) and is_finite(float(value)) and value >= 0.0 and value <= HailSystem.MAX_COMET_DURATION


func _launch_due() -> void:
	while next_note < performance_notes.size():
		var scheduled: Dictionary = performance_notes[next_note]
		var cycle := launch_cycle - int(scheduled.get("loop_cycle", 0))
		var travel: float = scheduled.get("flight_time", flight_time)
		var when := cycle_start + silence_before + float(scheduled.time) - float(performance_notes[0].time) if performance_custom_silence else cycle * performance_duration + float(scheduled.time)
		# Keep stones launched before the cutoff, even when their impacts occur later.
		if when - travel > performance_launch_until + 0.000001:
			performance_loop = false
			performance_duration = performance_launch_until
			next_note = performance_notes.size()
			return
		if when > clock + travel + 0.000001:
			break
		if cycle < 0 and canopy_lane:
			_advance_note()
			continue
		if physics.bodies.size() >= HailSystem.MAX_HAIL:
			stop("MIDI stopped: hail capacity was reached.")
			return
		var event: Dictionary = performance_notes[next_note].duplicate()
		event.time = when
		if physics.appearance.get("comet", false) and not _valid_comet_duration(event):
			stop("MIDI stopped: comet note lengths must be between 0 and %.0f seconds." % HailSystem.MAX_COMET_DURATION)
			return
		# Short custom lead-ins start at the correct point on the same falling trajectory.
		var elapsed := clampi(floori((clock + flight_time - when) / step + 0.000001), 0, flight_steps) if performance_custom_silence else 0
		var stone: RigidBody3D = physics.launch(int(event.note), trajectory_plan, elapsed, int(event.velocity), self)
		if physics.appearance.get("comet", false):
			var path_data: Dictionary = trajectory_plan.paths[int(event.note)]
			physics.start_comet(stone, float(event.get("key_duration", -1.0)), path_data.position - path_data.target)
		if canopy_lane:
			stone.set_meta("target_instrument", target_id)
		pending[stone.get_meta("launch_id")] = event
		_advance_note()


func _advance_note() -> void:
	next_note += 1
	if next_note == performance_notes.size() and performance_loop and not performance_custom_silence:
		next_note = 0
		launch_cycle += 1


# Written length of a stone's note in seconds, or -1 when the score gives none.
func note_duration(id: String) -> float:
	return float(pending.get(id, {}).get("duration", -1.0))


func key_note_duration(id: String) -> float:
	return float(pending.get(id, {}).get("key_duration", -1.0))


func on_impact(stone: RigidBody3D, note: int, velocity: int) -> void:
	on_impact_id(stone.get_meta("launch_id"), note, velocity)


func on_impact_id(id: String, note: int, velocity: int) -> void:
	if not pending.has(id):
		return
	var event: Dictionary = pending[id]
	pending.erase(id)
	played += 1
	if note != int(event.note):
		wrong_notes += 1
		if first_wrong_note.is_empty():
			first_wrong_note = {"expected": int(event.note), "actual": note}
	impact.emit(float(event.time), clock, note, velocity)


func on_expired(stone: RigidBody3D) -> void:
	if stone.has_meta("deferred_impact"):
		return
	on_expired_id(stone.get_meta("launch_id"))


func on_expired_id(id: String) -> void:
	if pending.has(id):
		pending.erase(id)
		missed += 1


func progress_text() -> String:
	if not active:
		return status
	if paused or physics.preview_paused:
		if performance_loop or performance_custom_silence:
			return "Paused at %.2f s (%d impacts)." % [maxf(clock, 0), played]
		return "Paused at %.2f / %.2f s (%d/%d impacts)." % [maxf(clock, 0), performance_duration, played, performance_notes.size()]
	if clock < 0:
		return "Pre-roll: %.2f s until the score starts." % -clock
	if performance_custom_silence:
		var prefix := "Loop %d: " % (launch_cycle + 1) if performance_loop else ""
		if ring_end >= 0:
			return prefix + "Quiet ending: %.1f s remaining." % maxf(0.0, ring_end + silence_after - clock)
		if next_note == performance_notes.size() and pending.is_empty():
			if tail_fading:
				return prefix + "Fading this cloud's quiet tails."
			if not physics.full_ring_out:
				return prefix + "Waiting for this cloud's quiet-tail threshold."
			return prefix + "Waiting for this cloud's collision sounds to finish."
		return prefix + "%.2f s (%d impacts)." % [maxf(0.0, clock - cycle_start), played]
	if performance_loop:
		return "Loop %d: %.2f / %.2f s (%d impacts)." % [floori(clock / performance_duration) + 1, fmod(clock, performance_duration), performance_duration, played]
	return "%.2f / %.2f s (%d/%d impacts)." % [clock, performance_duration, played, performance_notes.size()]
