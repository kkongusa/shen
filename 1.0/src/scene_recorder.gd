extends Node

signal status_changed(message: String)

enum State { IDLE, PREPARING, RECORDING, FINALIZING }

const WIDTH := 1280
const HEIGHT := 720
const FPS := 30
const MAX_PENDING_FRAMES := 4

var state := State.IDLE
var source_camera: Camera3D
var viewport: SubViewport
var camera: Camera3D
var source_viewport: Viewport
var previous_disable_3d := false
var preview_layer: CanvasLayer
var audio_capture: AudioEffectCapture
var audio_file: FileAccess
var audio_path := ""
var video_path := ""
var temporary_output := ""
var destination := ""
var executable := ""
var executable_prefix := PackedStringArray()
var process: Dictionary
var start_usec := 0
var last_frame_index := -1
var last_status_second := -1
var sample_rate := 0
var audio_frames := 0
var paused := false
var paused_usec := 0
var capture_error := ""
var writer := Thread.new()
var mutex := Mutex.new()
var available := Semaphore.new()
var queue: Array = []

func start(path: String, source: Camera3D) -> String:
	if state != State.IDLE:
		return "A recording is already in progress."
	if not path.to_lower().ends_with(".mp4"):
		return "Choose a filename ending in .mp4."
	if source == null or not source.is_inside_tree():
		return "The scene camera is unavailable."
	executable = "ffmpeg"
	executable_prefix = PackedStringArray()
	if OS.has_environment("FLATPAK_ID"):
		executable = "/usr/bin/flatpak-spawn"
		executable_prefix = PackedStringArray(["--host", "ffmpeg"])
	var output := []
	var check_args := executable_prefix.duplicate()
	check_args.append_array(PackedStringArray(["-hide_banner", "-encoders"]))
	var check_result := OS.execute(executable, check_args, output, true)
	var encoders := "\n".join(output)
	if check_result != 0 or not encoders.contains("libx264") or not encoders.contains(" aac "):
		return "FFmpeg with libx264 and AAC encoders is required."
	var token := "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	audio_path = ProjectSettings.globalize_path("user://waves1-recording-%s.f32" % token)
	video_path = ProjectSettings.globalize_path("user://waves1-recording-%s.mp4" % token)
	destination = path
	temporary_output = path.get_base_dir().path_join(".%s.waves1-%s.tmp.mp4" % [path.get_file(), token])
	if FileAccess.file_exists(audio_path) or FileAccess.file_exists(video_path) or FileAccess.file_exists(temporary_output):
		return "Temporary recording file already exists; try again."
	var output_probe := FileAccess.open(temporary_output, FileAccess.WRITE)
	if output_probe == null:
		return "Cannot write to the selected destination: " + error_string(FileAccess.get_open_error())
	output_probe.close()
	var probe_error := DirAccess.remove_absolute(temporary_output)
	if probe_error != OK:
		return "Cannot remove temporary destination file %s: %s" % [temporary_output, error_string(probe_error)]
	audio_file = FileAccess.open(audio_path, FileAccess.WRITE)
	if audio_file == null:
		return "Cannot create temporary audio file: " + error_string(FileAccess.get_open_error())
	var args := executable_prefix.duplicate()
	args.append_array(PackedStringArray([
		"-v", "error", "-n", "-f", "rawvideo", "-pix_fmt", "rgb24",
		"-s", "%dx%d" % [WIDTH, HEIGHT], "-r", str(FPS), "-i", "pipe:0",
		"-an", "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", video_path,
	]))
	process = OS.execute_with_pipe(executable, args)
	if process.is_empty():
		audio_file.close()
		audio_file = null
		var cleanup_error := _remove_temporary_files()
		return "Cannot start FFmpeg." + cleanup_error
	queue.clear()
	capture_error = ""
	audio_frames = 0
	paused = false
	paused_usec = 0
	last_frame_index = -1
	last_status_second = -1
	sample_rate = int(AudioServer.get_mix_rate())
	source_camera = source
	source_viewport = source.get_viewport()
	viewport = SubViewport.new()
	viewport.size = Vector2i(WIDTH, HEIGHT)
	viewport.world_3d = source_viewport.world_3d
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	camera = Camera3D.new()
	viewport.add_child(camera)
	_sync_camera()
	camera.current = true
	if get_parent().transform_tool != null:
		get_parent().transform_tool.close_tool()
	state = State.PREPARING
	var thread_error := writer.start(_write_video)
	if thread_error != OK:
		process.stdio.close()
		OS.kill(process.pid)
		audio_file.close()
		audio_file = null
		viewport.queue_free()
		state = State.IDLE
		var cleanup_error := _remove_temporary_files()
		return "Cannot start recording worker: " + error_string(thread_error) + cleanup_error
	previous_disable_3d = source_viewport.disable_3d
	source_viewport.disable_3d = true
	preview_layer = CanvasLayer.new()
	preview_layer.layer = -128
	add_child(preview_layer)
	var preview := TextureRect.new()
	preview.texture = viewport.get_texture()
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_SCALE
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_layer.add_child(preview)
	preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status_changed.emit("Preparing recording...")
	RenderingServer.frame_post_draw.connect(_begin_recording, CONNECT_ONE_SHOT)
	return ""

func _begin_recording() -> void:
	if state != State.PREPARING:
		return
	audio_capture = AudioEffectCapture.new()
	audio_capture.buffer_length = 5.0
	AudioServer.add_bus_effect(0, audio_capture)
	audio_capture.clear_buffer()
	start_usec = Time.get_ticks_usec()
	state = State.RECORDING
	status_changed.emit("Recording 00:00")

func _process(_delta: float) -> void:
	if state != State.PREPARING and state != State.RECORDING:
		return
	if paused:
		return
	if not is_instance_valid(source_camera):
		_finish_with_error("The scene camera was removed.")
		return
	_sync_camera()
	if state != State.RECORDING:
		return
	_capture_audio()
	if not capture_error.is_empty():
		stop()
		return
	var elapsed := float(Time.get_ticks_usec() - start_usec) / 1000000.0
	var frame_index := int(floor(elapsed * FPS))
	var seconds := int(elapsed)
	if seconds != last_status_second:
		last_status_second = seconds
		status_changed.emit("Recording %02d:%02d" % [seconds / 60, seconds % 60])
	if frame_index <= last_frame_index:
		return
	last_frame_index = frame_index
	mutex.lock()
	var full := queue.size() >= MAX_PENDING_FRAMES
	mutex.unlock()
	if full:
		return
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != Vector2i(WIDTH, HEIGHT):
		_finish_with_error("Could not capture the scene viewport.")
		return
	image.convert(Image.FORMAT_RGB8)
	mutex.lock()
	queue.append({"index": frame_index, "data": image.get_data()})
	mutex.unlock()
	available.post()

func stop() -> void:
	if state != State.RECORDING and state != State.PREPARING:
		return
	var count := 0
	if state == State.RECORDING:
		var now := paused_usec if paused else Time.get_ticks_usec()
		count = maxi(1, ceili(float(now - start_usec) * FPS / 1000000.0))
		if not paused:
			_capture_audio()
			_remove_audio_capture()
		if audio_frames == 0 and capture_error.is_empty():
			capture_error = "No audio was captured."
	else:
		if capture_error.is_empty():
			capture_error = "Recording was stopped before it started."
	audio_file.flush()
	if audio_file.get_error() != OK and capture_error.is_empty():
		capture_error = "Could not write temporary audio: " + error_string(audio_file.get_error())
	if audio_file.get_length() != audio_frames * 8 and capture_error.is_empty():
		capture_error = "Temporary audio file is incomplete."
	audio_file.close()
	audio_file = null
	source_viewport.disable_3d = previous_disable_3d
	preview_layer.visible = false
	preview_layer.queue_free()
	preview_layer = null
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.queue_free()
	viewport = null
	camera = null
	state = State.FINALIZING
	paused = false
	paused_usec = 0
	status_changed.emit("Finalizing recording...")
	mutex.lock()
	queue.append({"end": count, "error": capture_error})
	mutex.unlock()
	available.post()

func set_paused(value: bool) -> String:
	if state != State.RECORDING or paused == value:
		return ""
	if value:
		_capture_audio()
		if not capture_error.is_empty():
			var error := capture_error
			stop()
			return error
		paused_usec = Time.get_ticks_usec()
		_remove_audio_capture()
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		paused = true
		status_changed.emit("Recording paused.")
	else:
		start_usec += Time.get_ticks_usec() - paused_usec
		paused_usec = 0
		audio_capture = AudioEffectCapture.new()
		audio_capture.buffer_length = 5.0
		AudioServer.add_bus_effect(0, audio_capture)
		audio_capture.clear_buffer()
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		paused = false
		status_changed.emit("Recording resumed.")
	return ""

func _finish_with_error(message: String) -> void:
	capture_error = message
	stop()

func _sync_camera() -> void:
	camera.global_transform = source_camera.global_transform
	camera.projection = source_camera.projection
	camera.fov = source_camera.fov
	camera.size = source_camera.size
	camera.frustum_offset = source_camera.frustum_offset
	camera.near = source_camera.near
	camera.far = source_camera.far
	camera.keep_aspect = source_camera.keep_aspect
	camera.h_offset = source_camera.h_offset
	camera.v_offset = source_camera.v_offset

func _capture_audio() -> void:
	if audio_capture.get_discarded_frames() > 0:
		capture_error = "Audio capture overflowed; recording could not keep up."
		return
	var count := audio_capture.get_frames_available()
	if count == 0:
		return
	var samples := audio_capture.get_buffer(count)
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 8)
	for i in samples.size():
		bytes.encode_float(i * 8, samples[i].x)
		bytes.encode_float(i * 8 + 4, samples[i].y)
	var position := audio_file.get_position()
	audio_file.store_buffer(bytes)
	if audio_file.get_error() != OK or audio_file.get_position() != position + bytes.size():
		capture_error = "Could not write temporary audio."
	else:
		audio_frames += samples.size()

func _remove_audio_capture() -> void:
	for index in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, index) == audio_capture:
			AudioServer.remove_bus_effect(0, index)
			break
	audio_capture = null

func _write_video() -> void:
	var pipe: FileAccess = process.stdio
	var previous := PackedByteArray()
	var written := 0
	var duplicates := 0
	var error := ""
	var total := 0
	while true:
		available.wait()
		mutex.lock()
		var item: Dictionary = queue.pop_front()
		mutex.unlock()
		if item.has("end"):
			total = item.end
			if not item.error.is_empty() and error.is_empty():
				error = item.error
			break
		if not error.is_empty():
			continue
		if not OS.is_process_running(process.pid):
			error = "FFmpeg stopped while encoding."
			call_deferred("_finish_with_error", error)
			continue
		var frame: PackedByteArray = item.data
		if previous.is_empty():
			previous = frame
		while written < item.index:
			pipe.store_buffer(previous)
			written += 1
			duplicates += 1
		pipe.store_buffer(frame)
		if pipe.get_error() != OK:
			error = "Could not send video to FFmpeg: " + error_string(pipe.get_error())
			call_deferred("_finish_with_error", error)
			continue
		written += 1
		previous = frame
	if error.is_empty() and previous.is_empty():
		error = "No video frames were captured."
	if error.is_empty():
		while written < total:
			pipe.store_buffer(previous)
			written += 1
			duplicates += 1
		if pipe.get_error() != OK:
			error = "Could not finish video: " + error_string(pipe.get_error())
	pipe.close()
	while OS.is_process_running(process.pid):
		OS.delay_msec(50)
	var exit_code := OS.get_process_exit_code(process.pid)
	var diagnostic: String = process.stderr.get_as_text().strip_edges()
	if exit_code != 0 and error.is_empty():
		error = "FFmpeg video encoding failed (%d): %s" % [exit_code, diagnostic]
	elif exit_code != 0 and not diagnostic.is_empty():
		error += " " + diagnostic
	if error.is_empty():
		var args := executable_prefix.duplicate()
		args.append_array(PackedStringArray([
			"-v", "error", "-n", "-i", video_path, "-f", "f32le", "-ar", str(sample_rate),
			"-ac", "2", "-i", audio_path, "-c:v", "copy", "-c:a", "aac", "-b:a", "192k",
			"-af", "apad", "-t", "%.6f" % (float(total) / FPS), "-movflags", "+faststart", temporary_output,
		]))
		var output := []
		var mux_result := OS.execute(executable, args, output, true)
		if mux_result != 0:
			error = "FFmpeg audio encoding failed (%d): %s" % [mux_result, "\n".join(output).strip_edges()]
		else:
			var rename_error := DirAccess.rename_absolute(temporary_output, destination)
			if rename_error != OK:
				error = "Cannot save MP4: " + error_string(rename_error)
	error += _remove_temporary_files()
	call_deferred("_writer_finished", error, duplicates, total)

func _remove_temporary_files() -> String:
	var error := ""
	for path in [audio_path, video_path, temporary_output]:
		if not path.is_empty() and FileAccess.file_exists(path):
			var result := DirAccess.remove_absolute(path)
			if result != OK:
				error += " Could not remove temporary file %s: %s" % [path, error_string(result)]
	return error

func _writer_finished(error: String, duplicates: int, total: int) -> void:
	writer.wait_to_finish()
	# Release pipe handles before another recording opens files.
	process.clear()
	state = State.IDLE
	if error.is_empty():
		var warning := " (%d/%d repeated frames; video may stutter)" % [duplicates, total] if duplicates > 0 else ""
		status_changed.emit("Saved %s%s" % [destination.get_file(), warning])
	else:
		status_changed.emit("Recording failed: " + error)

func _exit_tree() -> void:
	if state == State.RECORDING or state == State.PREPARING:
		stop()
	if writer.is_started():
		writer.wait_to_finish()
