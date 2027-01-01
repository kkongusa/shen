extends SceneTree

# Re-runs a swarm show with fixed time steps under Godot's movie writer. The movie
# writer only keeps the audio (and a tiny window); full-size frames go to FFmpeg.
const ShowCamera = preload("res://show_camera.gd")
const ShowChapters = preload("res://show_chapters.gd")
const SettingsFile = preload("res://settings_file.gd")
const PreferencesFile = preload("res://preferences_file.gd")
const FPS := 60
const TAIL_SECONDS := 3.0
const SETTLE_FRAMES := 120
const MAX_MOVIE_BYTES := 4000000000

var job: Dictionary
var failure := ""
var scene: Node
var encoder: Dictionary = {}
var captured := 0
var timeline: Array = []
var impacts: Array = []
var tick := 0
var song_markers: Array = []
var impact_connections: Array = []
var finale_tick := -1
var tour_trace: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0])) if args.size() == 1 else null
	if not parsed is Dictionary:
		printerr("Show renderer requires a job file.")
		quit(1)
		return
	job = parsed
	var show: Variant = JSON.parse_string(FileAccess.get_file_as_string(job.take))
	if not show is Dictionary or not show.get("settings") is Dictionary or not show.get("camera") is Dictionary:
		failure = "The recorded show file is missing or invalid."
		_finish(0, 0)
		return
	Engine.physics_ticks_per_second = FPS
	scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	failure = _restore(show)
	if not failure.is_empty():
		_finish(0, 0)
		return
	var source: Camera3D = scene.ocean.get_node("Camera")
	var viewport := _make_viewport(source)
	var camera: Camera3D = viewport.get_child(0)
	# Deferred scene refits are due by wall-clock time, so let them finish first.
	await process_frame
	OS.delay_msec(400)
	for frame in SETTLE_FRAMES:
		await process_frame
	var water = scene.ocean.get_node("Water")
	for index in mini(water.parameters.size(), show.wave_times.size()):
		water.parameters[index].time = show.wave_times[index]
	var controller: Node = scene.swarm.show_controller
	controller.allow_impact_errors = job.get("render_ignore_impact_errors",
		scene.swarm.state.show.get("render_ignore_impact_errors", false))
	controller.song_started.connect(_song_started)
	failure = controller.start()
	if not failure.is_empty():
		_finish(0, 0)
		return
	if not _start_encoder():
		_finish(0, 0)
		return
	scene.get_node("Hail").collided.connect(func(_stone, _receiver, note: int): impacts.append([tick, note]))
	var path := ShowCamera.new()
	path.segments = show.camera
	var estimate: float = float(show.get("duration", 0.0))
	var firework_config: Dictionary = scene.swarm.state.show.get("fireworks", scene.get_node("Fireworks").DEFAULTS)
	var firework_allowance := 0.0
	if firework_config.enabled and int(firework_config.get("version", 1)) >= 4:
		firework_allowance = float(firework_config.delay) + float(firework_config.firing_duration) \
			+ float(firework_config.flight) + maxf(3.5, float(firework_config.get("explosion_tail", scene.get_node("Fireworks").DEFAULTS.explosion_tail)))
	var deadline := ceili((estimate * 2.0 + 600.0 + firework_allowance) * FPS)
	# Godot stops drawing a minimized or hidden window while the show keeps running,
	# so draw each tick here instead of waiting for the main loop to do it.
	RenderingServer.render_loop_enabled = false
	var start_frame := Engine.get_process_frames()
	var tail := 0
	var previous := ""
	while failure.is_empty():
		if not _checkpoint() or not _check_movie():
			break
		if not controller.active:
			if not controller.last_status.begins_with("Show complete"):
				failure = "The show stopped during rendering: " + controller.last_status
				break
			var fireworks: Node = scene.get_node("Fireworks")
			var expected: int = fireworks.scheduled_explosions if int(firework_config.get("version", 1)) >= 4 else int(firework_config.count)
			if firework_config.enabled and (expected <= 0 or fireworks.explosions != expected):
				failure = "The offline show did not render every configured fireworks explosion."
				break
			tail += 1
			if tail > TAIL_SECONDS * FPS:
				break
		elif tick > deadline:
			failure = "The show did not finish within its expected time."
			break
		var step := ShowCamera.key(controller)
		if finale_tick < 0 and controller.finale_done and not controller.finale_flash_pending:
			finale_tick = tick
		if step != previous:
			previous = step
			timeline.append([tick, step])
		if not scene.swarm.state.show.get("tour_enabled", false):
			path.apply(step, 1.0 / FPS, source)
		elif tick % FPS == 0 and not str(job.get("debug_log", "")).is_empty():
			var position := source.global_position
			var rotation := source.global_basis.get_rotation_quaternion()
			tour_trace.append([tick, position.x, position.y, position.z, rotation.x, rotation.y, rotation.z, rotation.w])
		_draw_tick(viewport, camera, source)
		if tick % FPS == 0 and not _write_text(job.progress, "Rendering show: %d s of about %d s" % [tick / FPS, roundi(estimate)]):
			failure = "Could not update export progress."
			break
		tick += 1
		await process_frame
	_finish(start_frame, Engine.get_process_frames())


func _song_started(number: int) -> void:
	for connection in impact_connections:
		if is_instance_valid(connection.source) and connection.source.impact.is_connected(connection.callback):
			connection.source.impact.disconnect(connection.callback)
	impact_connections.clear()
	var controller: Node = scene.swarm.show_controller
	var first := INF
	for source in controller.conductor.members:
		for event in source.performance_notes:
			first = minf(first, float(event.time) - float(source.clock))
		var callback := _song_impact.bind(number)
		source.impact.connect(callback)
		impact_connections.append({"source": source, "callback": callback})
	song_markers.append({"number": number, "impact": -1, "expected": tick + maxi(0, floori(first * FPS))})


func _song_impact(_expected: float, _actual: float, note: int, _velocity: int, number: int) -> void:
	if note >= 0 and number < song_markers.size() and int(song_markers[number].impact) < 0:
		song_markers[number].impact = tick


func _chapters() -> Dictionary:
	var config: Dictionary = scene.swarm.state.show
	if song_markers.size() != config.playlist.size():
		return {"error": "The show renderer did not record every playlist item."}
	var words: Array = scene.swarm.state.words
	var events := [{"time": 0.0, "title": "Opening - " + ShowChapters.song_title(0, config, words)}]
	var warnings := PackedStringArray()
	for number in range(1, song_markers.size()):
		var marker: Dictionary = song_markers[number]
		var frame := int(marker.impact)
		if frame < 0:
			frame = int(marker.expected)
			warnings.append("Playlist item %d had no instrument impact; its chapter uses the scheduled first note." % (number + 1))
		events.append({"time": float(frame) / FPS, "title": ShowChapters.song_title(number, config, words)})
	if finale_tick >= 0:
		var finale := {"time": float(finale_tick) / FPS, "title": "Finale - " + scene.swarm._word_text(words.size())}
		var position := events.size()
		while position > 1 and float(events[position - 1].time) > float(finale.time):
			position -= 1
		events.insert(position, finale)
	var result: Dictionary = ShowChapters.make(events, float(captured) / int(job.fps))
	if result.has("warning") and not str(result.warning).is_empty():
		warnings.append(result.warning)
	result["warnings"] = Array(warnings)
	return result


func _restore(show: Dictionary) -> String:
	var values: Dictionary = PreferencesFile.DEFAULTS.duplicate(true)
	values.merge(show.get("preferences", {}), true)
	values.ui_scale = 1.0
	scene.general_settings.values = values
	scene.general_settings.apply_defaults()
	var settings: Dictionary = show.settings.duplicate(true)
	for cloud in settings.get("clouds", []):
		if cloud.has("midi"):
			cloud.midi.file = ""
	var error: String = SettingsFile.new()._apply(scene, settings, {}, {})
	if not error.is_empty():
		return error
	scene.get_node("Controls").visible = false
	scene.bonfire.fixed_step = true
	scene.weather.fixed_step = true
	scene.swarm.fixed_step = true
	for torch in scene.torches.objects:
		torch.fixed_step = true
	return ""


func _make_viewport(source: Camera3D) -> SubViewport:
	source.set_process(false)
	source.set_physics_process(false)
	source.set_process_input(false)
	source.set_process_unhandled_input(false)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(job.width, job.height)
	viewport.world_3d = root.world_3d
	viewport.msaa_3d = root.msaa_3d
	viewport.screen_space_aa = root.screen_space_aa
	viewport.use_taa = root.use_taa
	viewport.use_debanding = root.use_debanding
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.current = true
	root.disable_3d = true
	return viewport


func _start_encoder() -> bool:
	var program := "ffmpeg"
	var arguments := PackedStringArray()
	if OS.has_environment("FLATPAK_ID"):
		program = "/usr/bin/flatpak-spawn"
		arguments.append_array(PackedStringArray(["--host", "ffmpeg"]))
	arguments.append_array(PackedStringArray([
		"-v", "error", "-n", "-f", "rawvideo", "-pix_fmt", "rgb24",
		"-s", "%dx%d" % [job.width, job.height], "-r", str(int(job.fps)), "-i", "pipe:0",
		"-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", job.show_video,
	]))
	encoder = OS.execute_with_pipe(program, arguments)
	if encoder.is_empty():
		failure = "Cannot start FFmpeg."
	return not encoder.is_empty()


func _draw_tick(viewport: SubViewport, camera: Camera3D, source: Camera3D) -> void:
	var due := tick * int(job.fps) / FPS >= captured
	if due:
		ShowCamera.copy_view(source, camera)
		camera.force_update_transform()
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	RenderingServer.force_draw(false, 1.0 / FPS)
	if due:
		_capture(viewport)


func _capture(viewport: SubViewport) -> void:
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != viewport.size:
		failure = "Could not render the requested output resolution."
		return
	image.convert(Image.FORMAT_RGB8)
	encoder.stdio.store_buffer(image.get_data())
	if encoder.stdio.get_error() != OK or not OS.is_process_running(encoder.pid):
		failure = "FFmpeg stopped during rendering."
		return
	captured += 1


func _check_movie() -> bool:
	var file := FileAccess.open(job.score_movie, FileAccess.READ)
	if file != null and file.get_length() >= MAX_MOVIE_BYTES:
		failure = "The temporary audio movie is approaching its 4 GiB limit; shorten the playlist."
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


func _finish(start_frame: int, end_frame: int) -> void:
	if not encoder.is_empty():
		encoder.stdio.close()
		while OS.is_process_running(encoder.pid):
			OS.delay_msec(100)
		var code := OS.get_process_exit_code(encoder.pid)
		var diagnostic: String = encoder.stderr.get_as_text().strip_edges()
		if code != 0:
			failure = (failure + " " if not failure.is_empty() else "") + "FFmpeg failed (%d): %s" % [code, diagnostic]
	var result := {"error": failure, "start_frame": start_frame, "end_frame": end_frame,
		"frames": captured, "timeline": timeline, "impacts": impacts,
		"warnings": scene.swarm.show_controller.warnings if is_instance_valid(scene) else []}
	if not tour_trace.is_empty():
		result["tour_trace"] = tour_trace
	if failure.is_empty():
		var chapters := _chapters()
		if chapters.has("error"):
			result.error = chapters.error
		else:
			result["chapters"] = chapters.text
			result.warnings.append_array(chapters.warnings)
	if not _write_text(job.score_result, JSON.stringify(result)):
		printerr("Cannot write show rendering result: ", failure)
		quit(1)
		return
	if is_instance_valid(scene):
		scene.queue_free()
	quit(0 if str(result.error).is_empty() else 1)
