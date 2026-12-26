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
	failure = conductor.set_loop(false)
	if not failure.is_empty():
		_finish()
		return
	var camera_track: Dictionary = take.data.get("score_camera", {})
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
		failure = conductor.play()
	if not failure.is_empty():
		_finish()
		return
	var score_start_frame := Engine.get_process_frames()
	var members: Array = conductor.members.duplicate()
	for route in conductor.routes:
		var index: int = clouds.find_cloud_index(route.cloud_id)
		var score = clouds.emitters[index]
		var routed := 0
		for event in conductor.source_notes:
			if (route.channels.is_empty() or int(event.channel) in route.channels) and (route.tracks.is_empty() or int(event.track) in route.tracks):
				routed += 1
		if routed != score.performance_notes.size():
			failure = "Cloud %d cannot play %d routed score notes; adjust its instrument or route." % [index + 1, routed - score.performance_notes.size()]
			_finish()
			return
		var id: String = route.cloud_id
		musicians[id] = {"count": 0}
		score.impact.connect(func(expected: float, actual: float, note: int, velocity: int):
			var event := {"expected": expected, "actual": actual, "note": note, "velocity": velocity}
			var summary: Dictionary = musicians[id]
			summary.count += 1
			if summary.count == 1:
				summary["first"] = event
			summary["last"] = event
			if not str(job.get("debug_log", "")).is_empty():
				event["cloud_id"] = id
				impacts.append(event)
		)
		score.interrupted.connect(func(message: String): interrupted = message)
	var tick := 0
	var deadline := ceili((conductor.duration - members[0].clock + 15.0) * FPS)
	while conductor.active and failure.is_empty():
		if not _checkpoint():
			break
		if tick > deadline:
			failure = "Score playback did not finish within its expected simulation time."
			break
		if not _check_movie():
			break
		if tick % FPS == 0:
			if not _write_text(job.progress, "Rendering score: %.1f / %.1f seconds" % [maxf(0.0, members[0].clock), conductor.duration]):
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
		if failure.is_empty() and (score.missed != 0 or score.played != score.performance_notes.size()):
			failure = "Musician %d played %d of %d routed notes (%d expired)." % [index + 1, score.played, score.performance_notes.size(), score.missed]
		if failure.is_empty() and score.wrong_notes > 0:
			failure = "Musician %d hit %d wrong pitches (expected MIDI %d, hit %d). Check its launch map and instrument placement." % [index + 1, score.wrong_notes, score.first_wrong_note.expected, score.first_wrong_note.actual]
	var hail = scene.get_node("Hail")
	if failure.is_empty() and _ringing(hail, members) and not _write_text(job.progress, "Rendering instrument audio tails..."):
		failure = "Could not update export progress."
	var tail_deadline := tick + 120 * FPS
	while failure.is_empty() and (_ringing(hail, members) or float(timeline_tick) / FPS + camera_offset < camera_end):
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
	_finish({"start_frame": start_frame, "score_start_frame": score_start_frame, "score_end_frame": score_end_frame, "score_lead": conductor.lead_time, "end_frame": Engine.get_process_frames(), "musicians": musicians, "impacts": impacts, "camera": camera_trace})


func _apply_camera() -> void:
	var time := float(timeline_tick) / FPS
	capture_take.apply_score_camera(time + camera_offset, capture_camera)
	if not str(job.get("debug_log", "")).is_empty():
		var position: Vector3 = capture_camera.global_position
		var rotation := capture_camera.global_basis.get_rotation_quaternion()
		camera_trace.append({"time": time, "position": [position.x, position.y, position.z], "rotation": [rotation.x, rotation.y, rotation.z, rotation.w], "fov": capture_camera.fov,
			"fire_clock": scene.bonfire.state.clock, "weather_clock": scene.weather.clock,
			"rain_clock": scene.get_node("Clouds").rain.clock})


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
