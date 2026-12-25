extends SceneTree

const TakeFile = preload("res://take_file.gd")
const SettingsFile = preload("res://settings_file.gd")

var job: Dictionary
var process: Dictionary
var failure := ""
var trace_file: FileAccess
var trace_failed := false
var trace_start_usec := 0
var stage_start_usec := 0
var render_viewport: SubViewport


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Offline renderer requires a job file.")
		quit(1)
		return
	var file := FileAccess.open(args[0], FileAccess.READ)
	if file == null:
		printerr("Cannot open offline rendering job.")
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		printerr("Invalid offline rendering job.")
		quit(1)
		return
	job = parsed
	var debug_path: String = job.get("debug_log", "")
	if not debug_path.is_empty():
		trace_file = FileAccess.open(debug_path, FileAccess.READ_WRITE)
		if trace_file == null:
			failure = "Cannot open debug log: " + error_string(FileAccess.get_open_error())
			_finish()
			return
		trace_file.seek_end()
		trace_start_usec = Time.get_ticks_usec()
		if not _trace("worker_start", "", -1, {
			"runtime_pid": OS.get_process_id(), "godot": Engine.get_version_info().string,
			"gpu": RenderingServer.get_video_adapter_name(), "display_driver": DisplayServer.get_name(),
			"gpu_vendor": RenderingServer.get_video_adapter_vendor(),
			"gpu_api": RenderingServer.get_video_adapter_api_version(),
			"gpu_driver": Array(OS.get_video_adapter_driver_info()),
		}):
			_finish()
			return
	if not await _wait_while_paused():
		_finish()
		return
	if not _begin("load_scene"):
		_finish()
		return
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	if not _end("load_scene"):
		_finish()
		return
	if not _begin("load_take"):
		_finish()
		return
	var take := TakeFile.new()
	failure = take.load_take(job.take, scene)
	if not _end("load_take"):
		_finish()
		return
	if not failure.is_empty():
		_finish()
		return
	if not _begin("apply_settings"):
		_finish()
		return
	var replay_settings: Dictionary = take.data.settings.duplicate(true)
	AudioServer.set_bus_mute(0, true)
	if take.data.has("performance"):
		for cloud in replay_settings.get("clouds", []):
			if cloud.has("midi"):
				cloud.midi.file = ""
	failure = SettingsFile.new()._apply(scene, replay_settings, {}, {})
	if not _end("apply_settings", -1, {"island_resolution": scene.get_node("Island").resolution}):
		_finish()
		return
	if not failure.is_empty():
		_finish()
		return
	if not _begin("setup_scene"):
		_finish()
		return
	var water = scene.ocean.get_node("Water")
	water.set_process(false)
	water.wave_generator.set_process(false)
	failure = scene.ripples.begin_replay(take.data.get("ripple_events", []), take.data.get("initial_ripples", {}))
	if not failure.is_empty():
		_finish()
		return
	scene.get_node("Controls").visible = false
	var source: Camera3D = scene.ocean.get_node("Camera")
	source.set_process(false)
	source.set_process_input(false)
	var viewport := SubViewport.new()
	render_viewport = viewport
	viewport.size = Vector2i(job.width, job.height)
	viewport.world_3d = root.world_3d
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.current = true
	root.disable_3d = true
	if not _end("setup_scene", -1, {
		"wave_resolution": water.map_size, "mesh_quality": water.mesh_quality,
		"cascades": water.parameters.size(), "root_3d_disabled": root.disable_3d,
		"viewport_width": viewport.size.x, "viewport_height": viewport.size.y,
		"viewport_update_mode": viewport.render_target_update_mode,
	}):
		_finish()
		return
	var executable := "ffmpeg"
	var prefix := PackedStringArray()
	if OS.has_environment("FLATPAK_ID"):
		executable = "/usr/bin/flatpak-spawn"
		prefix = PackedStringArray(["--host", "ffmpeg"])
	var frames := ceili(float(take.data.duration) * int(job.fps))
	var arguments := prefix.duplicate()
	arguments.append_array(PackedStringArray([
		"-v", "error", "-n", "-f", "rawvideo", "-pix_fmt", "rgb24",
		"-s", "%dx%d" % [job.width, job.height], "-r", str(job.fps), "-i", "pipe:0",
		"-i", take.audio_path, "-map", "0:v:0", "-map", "1:a:0",
		"-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p",
		"-c:a", "aac", "-b:a", "192k", "-af", "apad",
		"-t", "%.6f" % (float(frames) / int(job.fps)), "-movflags", "+faststart", job.temporary_output,
	]))
	if not _trace("encoder_command", "", -1, {"executable": executable, "arguments": Array(arguments)}):
		_finish()
		return
	if not _begin("start_ffmpeg"):
		_finish()
		return
	process = OS.execute_with_pipe(executable, arguments)
	if not _end("start_ffmpeg", -1, {"runtime_pid": process.get("pid", -1)}):
		if not process.is_empty():
			process.stdio.close()
			while OS.is_process_running(process.pid):
				await create_timer(0.1, true, false, true).timeout
		_finish()
		return
	if process.is_empty():
		failure = "Cannot start FFmpeg."
		_finish()
		return
	_trace("render_start", "", -1, {"frames": frames})
	await process_frame
	for index in water.parameters.size():
		water.parameters[index].time = take.data.wave_phase[index]
	for index in frames:
		if not await _wait_while_paused():
			break
		if FileAccess.file_exists(job.cancel):
			failure = "Export cancelled."
			break
		if not OS.is_process_running(process.pid):
			failure = "FFmpeg stopped during export."
			break
		if not _begin("apply_take", index):
			break
		failure = take.apply_at(float(index) / int(job.fps), scene)
		if not failure.is_empty():
			break
		var ripple_error: String = scene.ripples.replay_to(float(index) / int(job.fps))
		if not _end("apply_take", index):
			break
		if not ripple_error.is_empty():
			failure = ripple_error
			break
		if not _begin("schedule_waves", index):
			break
		water._update_water(0.0 if index == 0 else 1.0 / int(job.fps))
		if not _end("schedule_waves", index):
			break
		if not _begin("update_cascades", index):
			break
		while water.wave_generator.pass_num_cascades_remaining > 0:
			water.wave_generator._process(0.0)
		if not _end("update_cascades", index):
			break
		if not _begin("update_camera", index):
			break
		scene.ocean._physics_process(0.0)
		camera.global_transform = source.global_transform
		camera.projection = source.projection
		camera.fov = source.fov
		camera.size = source.size
		camera.frustum_offset = source.frustum_offset
		camera.near = source.near
		camera.far = source.far
		camera.keep_aspect = source.keep_aspect
		camera.h_offset = source.h_offset
		camera.v_offset = source.v_offset
		if not _end("update_camera", index):
			break
		var draw_state := {}
		if trace_file != null:
			if not _begin("draw_diagnostics", index):
				break
			draw_state = {
				"frames_drawn": Engine.get_frames_drawn(),
				"window_mode": DisplayServer.window_get_mode(),
				"window_focused": DisplayServer.window_is_focused(),
				"window_can_draw": DisplayServer.window_can_draw(),
				"vsync_mode": DisplayServer.window_get_vsync_mode(),
				"root_width": root.size.x, "root_height": root.size.y,
				"viewport_width": viewport.size.x, "viewport_height": viewport.size.y,
				"viewport_update_mode": viewport.render_target_update_mode,
				"previous_frame_primitives": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
				"previous_frame_draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				"gpu_texture_bytes": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED),
				"gpu_buffer_bytes": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED),
				"gpu_total_bytes": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED),
			}
			if not _end("draw_diagnostics", index, draw_state):
				break
		if not _begin("wait_frame_draw", index, draw_state):
			break
		await RenderingServer.frame_post_draw
		if not _end("wait_frame_draw", index):
			break
		if not _begin("gpu_readback", index):
			break
		var image := viewport.get_texture().get_image()
		if not _end("gpu_readback", index):
			break
		if image == null or image.is_empty() or image.get_size() != Vector2i(job.width, job.height):
			failure = "Could not render the requested output resolution."
			break
		if not _begin("convert_image", index):
			break
		image.convert(Image.FORMAT_RGB8)
		if not _end("convert_image", index):
			break
		if not _begin("copy_frame_bytes", index):
			break
		var frame_data := image.get_data()
		if not _end("copy_frame_bytes", index, {"bytes": frame_data.size()}):
			break
		if not _begin("write_ffmpeg_pipe", index, {"bytes": frame_data.size()}):
			break
		process.stdio.store_buffer(frame_data)
		if not _end("write_ffmpeg_pipe", index):
			break
		if process.stdio.get_error() != OK:
			failure = "Could not send a frame to FFmpeg."
			break
		if index % int(job.fps) == 0:
			if not _write_text(job.progress, "Rendering %d / %d frames" % [index + 1, frames]):
				failure = "Could not update export progress."
				break
		if not _begin("wait_process_frame", index):
			break
		await process_frame
		if not _end("wait_process_frame", index):
			break
	if failure.is_empty():
		await _wait_while_paused()
	_begin("close_ffmpeg_pipe")
	process.stdio.close()
	_end("close_ffmpeg_pipe")
	_begin("wait_ffmpeg")
	var last_wait_report := Time.get_ticks_usec()
	while OS.is_process_running(process.pid):
		if failure.is_empty():
			await _wait_while_paused()
		if trace_file != null and Time.get_ticks_usec() - last_wait_report >= 5000000:
			_trace("heartbeat", "wait_ffmpeg", -1)
			last_wait_report = Time.get_ticks_usec()
		await create_timer(0.1, true, false, true).timeout
	var code := OS.get_process_exit_code(process.pid)
	var diagnostic: String = process.stderr.get_as_text().strip_edges()
	_end("wait_ffmpeg", -1, {"exit_code": code, "stderr": diagnostic})
	if code != 0 and failure.is_empty():
		failure = "FFmpeg failed (%d): %s" % [code, diagnostic]
	elif not diagnostic.is_empty() and not failure.is_empty():
		failure += " " + diagnostic
	process.clear()
	if failure.is_empty():
		await _wait_while_paused()
	if failure.is_empty() and _begin("probe_output"):
		var probe := []
		var probe_args := PackedStringArray()
		var probe_executable := "ffprobe"
		if OS.has_environment("FLATPAK_ID"):
			probe_executable = "/usr/bin/flatpak-spawn"
			probe_args.append_array(PackedStringArray(["--host", "ffprobe"]))
		probe_args.append_array(PackedStringArray(["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height,nb_frames", "-of", "csv=p=0", job.temporary_output]))
		var probe_code := OS.execute(probe_executable, probe_args, probe, true)
		var expected := "%d,%d,%d" % [job.width, job.height, frames]
		if probe_code != 0 or "\n".join(probe).strip_edges() != expected:
			failure = "Rendered video has an unexpected frame count or resolution: " + "\n".join(probe).strip_edges()
		_end("probe_output", -1, {"exit_code": probe_code, "result": "\n".join(probe).strip_edges()})
	if failure.is_empty():
		await _wait_while_paused()
	if failure.is_empty() and _begin("save_output"):
		var result := DirAccess.rename_absolute(job.temporary_output, job.output)
		if result != OK:
			failure = "Cannot save MP4: " + error_string(result)
		_end("save_output", -1, {"error_code": result})
	_finish()

func _wait_while_paused() -> bool:
	if FileAccess.file_exists(job.cancel):
		failure = "Export cancelled."
		return false
	if FileAccess.file_exists(job.pause):
		if not _write_text(job.progress, "Offline export paused."):
			failure = "Could not update export progress."
			return false
		var previous_mode := SubViewport.UPDATE_DISABLED
		if is_instance_valid(render_viewport):
			previous_mode = render_viewport.render_target_update_mode
			render_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if not _trace("paused", "", -1, {"viewport_paused": is_instance_valid(render_viewport)}):
			return false
		while FileAccess.file_exists(job.pause):
			if FileAccess.file_exists(job.cancel):
				failure = "Export cancelled."
				return false
			await create_timer(0.1, true, false, true).timeout
		if is_instance_valid(render_viewport):
			render_viewport.render_target_update_mode = previous_mode
		if not _write_text(job.progress, "Resuming offline export..."):
			failure = "Could not update export progress."
			return false
		if not _trace("resumed", "", -1):
			return false
	return true


func _trace(event: String, phase: String, frame: int, details: Dictionary = {}) -> bool:
	if trace_failed:
		return false
	if trace_file == null:
		return true
	var entry := {
		"event": event, "time": Time.get_datetime_string_from_system(),
		"elapsed_ms": float(Time.get_ticks_usec() - trace_start_usec) / 1000.0,
	}
	if not phase.is_empty():
		entry["phase"] = phase
	if frame >= 0:
		entry["frame"] = frame
	if not process.is_empty():
		entry["encoder_pid"] = process.get("pid", -1)
	entry.merge(details, true)
	var line := JSON.stringify(entry) + "\n"
	var position := trace_file.get_position()
	trace_file.store_string(line)
	trace_file.flush()
	if trace_file.get_error() != OK or trace_file.get_position() != position + line.to_utf8_buffer().size():
		trace_failed = true
		if failure.is_empty():
			failure = "Cannot write debug log: " + job.debug_log
		else:
			failure += " Cannot write debug log: " + job.debug_log
		return false
	return true


func _begin(phase: String, frame: int = -1, details: Dictionary = {}) -> bool:
	if trace_file != null:
		stage_start_usec = Time.get_ticks_usec()
	return _trace("begin", phase, frame, details)


func _end(phase: String, frame: int = -1, details: Dictionary = {}) -> bool:
	if trace_file != null:
		details["duration_ms"] = float(Time.get_ticks_usec() - stage_start_usec) / 1000.0
	return _trace("end", phase, frame, details)


func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.flush()
	return file.get_error() == OK and file.get_length() == text.to_utf8_buffer().size()


func _finish() -> void:
	if not failure.is_empty() and FileAccess.file_exists(job.temporary_output):
		var result := DirAccess.remove_absolute(job.temporary_output)
		if result != OK:
			failure += " Cannot remove temporary output: " + error_string(result)
	_trace("worker_finish", "", -1, {"error": failure})
	if trace_file != null:
		trace_file.close()
		trace_file = null
	if not _write_text(job.result, JSON.stringify({"error": failure})):
		printerr("Cannot write offline render result: ", failure)
	quit(0 if failure.is_empty() else 1)
