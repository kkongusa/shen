extends SceneTree

const FPS := 60
const MAX_MOVIE_BYTES := 4000000000

var job: Dictionary
var failure := ""
var scene: Node
var impacts: Array = []
var musicians: Dictionary = {}
var interrupted := ""
var camera_trace: Array = []
var timeline_tick := 0
var camera_offset := 0.0
var capture_camera: Camera3D
var capture_take = null
var emergence_cursor := 0
var moving_instruments := {}
var score_ids := {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Score renderer requires a job file.")
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not parsed is Dictionary:
		printerr("Invalid score rendering job.")
		quit(1)
		return
	job = parsed
	Engine.physics_ticks_per_second = FPS
	if not _checkpoint():
		_finish()
		return
	scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_size = Vector2i(job.width, job.height)
	await process_frame
	var take = preload("res://take_file.gd").new()
	failure = take.load_take(job.take, scene, false)
	if not failure.is_empty():
		_finish()
		return
	failure = take.score_camera_error()
	if not failure.is_empty():
		_finish()
		return
	var settings: Dictionary = take.data.settings.duplicate(true)
	for cloud in settings.get("clouds", []):
		if cloud.has("midi"):
			cloud.midi.file = ""
	failure = preload("res://settings_file.gd").new()._apply(scene, settings, {}, {})
	if not failure.is_empty():
		_finish()
		return
	scene.get_node("Controls").visible = false
	scene.bonfire.fixed_step = true
	scene.weather.fixed_step = true
	scene.swarm.fixed_step = true
	for torch in scene.torches.objects:
		torch.fixed_step = true
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.set_process(false)
	camera.set_physics_process(false)
	camera.set_process_input(false)
	capture_camera = camera
	capture_take = take
	for event in take.data.get("score_emergence", []):
		moving_instruments[event.instrument_id] = true
	if take.data.has("score_emergence"):
		for instrument in scene.get_node("Instruments").objects:
			if instrument.emergence.state == "submerged":
				moving_instruments[instrument.instrument_id] = true
	for instrument in scene.get_node("Instruments").objects:
		if moving_instruments.has(instrument.instrument_id):
			instrument.emergence.finished.connect(func(_action: String, completed: bool, message: String):
				if not completed:
					failure = "Captured emergence replay failed: " + message)
	var clouds = scene.get_node("Clouds")
	var conductor: Node
	for candidate in clouds.conductors:
		if candidate.enabled:
			if conductor != null:
				failure = "Deterministic score rendering requires exactly one conductor."
				_finish()
				return
			conductor = candidate
	if conductor == null:
		failure = "The take's initial scene has no enabled conductor."
		_finish()
		return
	var canopy: Dictionary = conductor.canopy_plan()
	if canopy.has("error"):
		failure = canopy.error
		_finish()
		return
	var looped: bool = conductor.looping
	var camera_track: Dictionary = take.data.get("score_camera", {})
	if looped and (camera_track.is_empty() or camera_track.start == null):
		failure = "Looped score rendering requires a captured score timeline. Capture while the conductor plays."
		_finish()
		return
	var score_start := 0.0
	var camera_end := 0.0
	if not camera_track.is_empty() and camera_track.start != null:
		score_start = float(camera_track.start)
		camera_offset = minf(score_start, 0.0)
		camera_end = float(camera_track.samples.back().time)
	var start_frame := Engine.get_process_frames()
	_apply_camera()
	while float(timeline_tick) / FPS + 0.000001 < maxf(0.0, score_start):
		if not _checkpoint() or not _check_movie():
			break
		if timeline_tick % FPS == 0 and not _write_text(job.progress, "Rendering camera lead-in..."):
			failure = "Could not update export progress."
			break
		await physics_frame
		timeline_tick += 1
		_apply_camera()
	if failure.is_empty():
		var initial_states := {}
		if take.data.has("score_emergence"):
			for instrument in scene.get_node("Instruments").objects:
				if moving_instruments.has(instrument.instrument_id) and not instrument.emergence.is_playable():
					initial_states[instrument.instrument_id] = instrument.emergence.settings_snapshot()
					instrument.emergence.operation_active = false
					instrument.emergence.state = "surface"
		failure = conductor.play(canopy)
		for instrument in scene.get_node("Instruments").objects:
			if initial_states.has(instrument.instrument_id):
				instrument.emergence.restore_settings(initial_states[instrument.instrument_id], true)
				instrument.emergence.operation_active = instrument.emergence.is_active()
	if not failure.is_empty():
		_finish()
		return
	var score_start_frame := Engine.get_process_frames()
	var members: Array = conductor.members.duplicate()
	var launch_end: float = camera_end - score_start - conductor.lead_time
	for member_index in members.size():
		var route: Dictionary = conductor.member_routes[member_index]
		var index: int = clouds.find_cloud_index(route.cloud_id)
		var score = members[member_index]
		var routed := 0
		for event in conductor.source_notes:
			if (route.channels.is_empty() or int(event.channel) in route.channels) and (route.tracks.is_empty() or int(event.track) in route.tracks):
				routed += 1
		if not score.canopy_lane and routed != score.performance_notes.size():
			failure = "Cloud %d cannot play %d routed score notes; adjust its instrument or route." % [index + 1, routed - score.performance_notes.size()]
			_finish()
			return
		var id: String = route.cloud_id if not score.canopy_lane else JSON.stringify([route.cloud_id, route.instrument_id])
		var expected_count: int = score.performance_notes.size()
		if looped:
			score.performance_launch_until = launch_end
			expected_count = 0
			for event in score.performance_notes:
				expected_count += maxi(0, floori((launch_end + float(event.get("flight_time", score.flight_time)) - float(event.time) + 0.000001) / conductor.duration) + 1)
		musicians[id] = {"count": 0, "water_impacts": 0, "expected_count": expected_count}
		score_ids[score.get_instance_id()] = id
		score.impact.connect(func(expected: float, actual: float, note: int, velocity: int):
			var event := {"expected": expected, "actual": actual, "note": note, "velocity": velocity}
			var summary: Dictionary = musicians[id]
			summary.count += 1
			if summary.count == 1:
				summary["first"] = event
			summary["last"] = event
			if not str(job.get("debug_log", "")).is_empty():
				event["cloud_id"] = route.cloud_id
				if score.canopy_lane:
					event["instrument_id"] = route.instrument_id
				impacts.append(event)
		)
		score.interrupted.connect(func(message: String): interrupted = message)
	scene.get_node("Hail").collided.connect(_water_impact)
	var tick := 0
	var playback_end: float = launch_end if looped else conductor.duration
	var deadline := ceili((playback_end - members[0].clock + 15.0) * FPS)
	while conductor.active and failure.is_empty():
		if not _checkpoint():
			break
		if tick > deadline:
			failure = "Score playback did not finish within its expected simulation time."
			break
		if not _check_movie():
			break
		if tick % FPS == 0:
			if not _write_text(job.progress, "Rendering score: %.1f / %.1f seconds" % [maxf(0.0, members[0].clock), maxf(0.0, playback_end)]):
				failure = "Could not update export progress."
				break
		await physics_frame
		tick += 1
		timeline_tick += 1
		_apply_camera()
	var score_end_frame := Engine.get_process_frames()
	if failure.is_empty() and not interrupted.is_empty():
		failure = "Score playback was interrupted: " + interrupted
	for index in members.size():
		var score = members[index]
		var expected_count: int = musicians[score_ids[score.get_instance_id()]].expected_count
		if failure.is_empty() and (score.missed != 0 or score.played != expected_count):
			failure = "Musician %d played %d of %d routed notes (%d expired)." % [index + 1, score.played, expected_count, score.missed]
		var water_impacts: int = musicians[score_ids[score.get_instance_id()]].water_impacts
		if failure.is_empty() and score.wrong_notes > water_impacts:
			if water_impacts > 0:
				failure = "Musician %d hit %d wrong pitches besides %d intended water impacts. Check its launch map and instrument placement." % [index + 1, score.wrong_notes - water_impacts, water_impacts]
			else:
				failure = "Musician %d hit %d wrong pitches (expected MIDI %d, hit %d). Check its launch map and instrument placement." % [index + 1, score.wrong_notes, score.first_wrong_note.expected, score.first_wrong_note.actual]
	var hail = scene.get_node("Hail")
	if failure.is_empty() and _ringing(hail, members) and not _write_text(job.progress, "Rendering instrument audio tails..."):
		failure = "Could not update export progress."
	var tail_deadline := tick + 120 * FPS
	while failure.is_empty() and (_ringing(hail, members) or float(timeline_tick) / FPS + camera_offset < camera_end or _emergence_pending()):
		if not _checkpoint():
			break
		if tick > tail_deadline and _ringing(hail, members):
			failure = "Instrument audio did not finish within 120 seconds."
			break
		if not _check_movie():
			break
		await physics_frame
		tick += 1
		timeline_tick += 1
		_apply_camera()
	_finish({"start_frame": start_frame, "score_start_frame": score_start_frame, "score_end_frame": score_end_frame, "score_lead": conductor.lead_time, "end_frame": Engine.get_process_frames(), "looped": looped, "launch_end": launch_end, "musicians": musicians, "impacts": impacts, "camera": camera_trace})


func _apply_camera() -> void:
	var time := float(timeline_tick) / FPS
	capture_take.apply_score_camera(time + camera_offset, capture_camera)
	var events: Array = capture_take.data.get("score_emergence", [])
	while emergence_cursor < events.size() and float(events[emergence_cursor].time) <= time + camera_offset + 0.000001:
		var event: Dictionary = events[emergence_cursor]
		var receiver = scene.get_node("Instruments").get_instrument(event.instrument_id)
		if not is_instance_valid(receiver):
			failure = "Captured emergence instrument is missing: " + event.instrument_id
			return
		if not receiver.enabled:
			failure = "Enable captured emergence instruments before starting the take: " + event.instrument_id
			return
		receiver.global_position = Vector3(event.position[0], event.position[1], event.position[2])
		receiver.emergence.restore_settings(event.emergence, true)
		receiver.emergence.operation_active = receiver.emergence.is_active()
		receiver.emergence.ripple_clock = float(event.get("ripple_clock", 0.0))
		emergence_cursor += 1
	if not str(job.get("debug_log", "")).is_empty():
		var position: Vector3 = capture_camera.global_position
		var rotation := capture_camera.global_basis.get_rotation_quaternion()
		var poses := {}
		for instrument in scene.get_node("Instruments").objects:
			if moving_instruments.has(instrument.instrument_id):
				poses[instrument.instrument_id] = {"y": instrument.global_position.y, "state": instrument.emergence.state,
					"glow": instrument.glow.strength()}
		camera_trace.append({"time": time, "position": [position.x, position.y, position.z], "rotation": [rotation.x, rotation.y, rotation.z, rotation.w], "fov": capture_camera.fov, "instruments": poses,
			"fire_clock": scene.bonfire.state.clock, "weather_clock": scene.weather.clock,
			"rain_clock": scene.get_node("Clouds").rain.clock})


func _water_impact(stone: RigidBody3D, receiver: Node3D, _note: int) -> void:
	if not receiver.instrument_id.is_empty() or not receiver.instrument_type.is_empty() or not stone.has_meta("emitter"):
		return
	var score = stone.get_meta("emitter")
	if is_instance_valid(score) and score_ids.has(score.get_instance_id()) and is_instance_valid(score.instrument) and moving_instruments.has(score.instrument.instrument_id):
		musicians[score_ids[score.get_instance_id()]].water_impacts += 1


func _emergence_pending() -> bool:
	if emergence_cursor < capture_take.data.get("score_emergence", []).size():
		return true
	for instrument in scene.get_node("Instruments").objects:
		if instrument.emergence.is_active():
			return true
	return false


func _ringing(hail: Node, members: Array) -> bool:
	for score in members:
		if hail.has_ringing(score):
			return true
	return false


func _check_movie() -> bool:
	if not FileAccess.file_exists(job.score_movie):
		return true
	var file := FileAccess.open(job.score_movie, FileAccess.READ)
	if file == null:
		failure = "Cannot inspect temporary score movie: " + error_string(FileAccess.get_open_error())
		return false
	if file.get_length() >= MAX_MOVIE_BYTES:
		failure = "The temporary AVI is approaching its 4 GiB limit. Choose a lower output resolution."
		return false
	return true


func _checkpoint() -> bool:
	if FileAccess.file_exists(job.cancel):
		failure = "Export cancelled."
		return false
	if FileAccess.file_exists(job.pause):
		if not _write_text(job.progress, "Offline export paused."):
			failure = "Could not update export progress."
			return false
		while FileAccess.file_exists(job.pause):
			if FileAccess.file_exists(job.cancel):
				failure = "Export cancelled."
				return false
			OS.delay_msec(100)
	return true


func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.flush()
	return file.get_error() == OK and file.get_length() == text.to_utf8_buffer().size()


func _finish(details: Dictionary = {}) -> void:
	details["error"] = failure
	if not _write_text(job.score_result, JSON.stringify(details)):
		printerr("Cannot write score rendering result: ", failure)
		quit(1)
		return
	if is_instance_valid(scene):
		scene.queue_free()
	quit(0 if failure.is_empty() else 1)
