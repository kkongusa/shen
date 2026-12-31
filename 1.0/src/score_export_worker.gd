extends SceneTree

const SCORE_FPS := 60

var job: Dictionary
var failure := ""
var child_pid := -1
var encoder: Dictionary = {}
var render_warnings: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Score export requires a job file.")
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not parsed is Dictionary:
		printerr("Invalid score export job.")
		quit(1)
		return
	job = parsed
	if not await _checkpoint():
		_finish()
		return
	var show_mode: bool = job.get("show_mode", false)
	if not _progress("Starting deterministic %s renderer..." % ("show" if show_mode else "score")):
		_finish()
		return
	var arguments := PackedStringArray([
		"--path", ProjectSettings.globalize_path("res://"),
		"--write-movie", job.score_movie, "--fixed-fps", str(SCORE_FPS),
		"--resolution", "320x180" if show_mode else "320x240", "--audio-driver", "Dummy", "--disable-vsync",
	])
	if str(job.display_driver).to_lower() == "wayland":
		arguments.append_array(PackedStringArray(["--display-driver", "wayland"]))
	arguments.append_array(PackedStringArray(["--script", "res://show_movie_worker.gd" if show_mode else "res://score_movie_worker.gd", "--", args[0]]))
	child_pid = OS.create_process(OS.get_executable_path(), arguments)
	if child_pid < 0:
		failure = "Cannot start the deterministic score renderer."
		_finish()
		return
	_trace("score_renderer_started", {"pid": child_pid})
	while OS.is_process_running(child_pid):
		await create_timer(0.2, true, false, true).timeout
	var code := OS.get_process_exit_code(child_pid)
	var result: Variant = JSON.parse_string(FileAccess.get_file_as_string(job.score_result)) if FileAccess.file_exists(job.score_result) else null
	if not result is Dictionary or not result.get("error") is String:
		failure = "Score renderer exited without a valid result (%d)." % code
	elif not result.error.is_empty():
		failure = result.error
	elif code != 0:
		failure = "Score renderer failed (%d)." % code
	elif not FileAccess.file_exists(job.score_movie):
		failure = "Score renderer did not create its temporary movie."
	elif not result.get("start_frame") is float or not result.get("end_frame") is float or result.end_frame < result.start_frame:
		failure = "Score renderer returned invalid frame timing."
	if result is Dictionary and result.get("warnings", []) is Array:
		render_warnings = result.get("warnings", [])
	_trace("score_renderer_finished", {"exit_code": code, "error": failure, "score": result})
	if not failure.is_empty() or not await _checkpoint():
		_finish()
		return
	if show_mode:
		await _mux_show(result)
		return
	var streams := _probe_streams(job.score_movie)
	var video: Dictionary = streams.video
	var audio: Dictionary = streams.audio
	var expected_frames := int(result.end_frame) + 1
	if video.is_empty() or audio.is_empty() or int(video.get("width", 0)) != int(job.width) or int(video.get("height", 0)) != int(job.height) or absi(int(video.get("nb_frames", "0")) - expected_frames) > 1:
		failure = "The temporary score movie is incomplete or has an unexpected resolution."
		_finish()
		return
	if not _progress("Encoding deterministic score MP4..."):
		_finish()
		return
	var program := "ffmpeg"
	var ffmpeg_args := PackedStringArray()
	if OS.has_environment("FLATPAK_ID"):
		program = "/usr/bin/flatpak-spawn"
		ffmpeg_args.append_array(PackedStringArray(["--host", "ffmpeg"]))
	ffmpeg_args.append_array(PackedStringArray([
		"-v", "error", "-n", "-ss", "%.9f" % (float(result.start_frame) / SCORE_FPS),
		"-i", job.score_movie, "-map", "0:v:0", "-map", "0:a:0",
		"-vf", "fps=%d" % int(job.fps),
		"-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p",
		"-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", job.temporary_output,
	]))
	encoder = OS.execute_with_pipe(program, ffmpeg_args)
	if encoder.is_empty():
		failure = "Cannot start FFmpeg for the deterministic score."
		_finish()
		return
	_trace("encoder_started", {"pid": encoder.pid, "arguments": Array(ffmpeg_args)})
	var sent_cancel := false
	while OS.is_process_running(encoder.pid):
		if FileAccess.file_exists(job.cancel) and not sent_cancel:
			encoder.stdio.store_string("q\n")
			encoder.stdio.flush()
			sent_cancel = true
		await create_timer(0.2, true, false, true).timeout
	code = OS.get_process_exit_code(encoder.pid)
	var diagnostic: String = encoder.stderr.get_as_text().strip_edges()
	encoder.stdio.close()
	encoder.clear()
	if sent_cancel or FileAccess.file_exists(job.cancel):
		failure = "Export cancelled."
	elif code != 0:
		failure = "FFmpeg failed (%d): %s" % [code, diagnostic]
	_trace("encoder_finished", {"exit_code": code, "error": failure})
	if not failure.is_empty() or not await _checkpoint():
		_finish()
		return
	if not FileAccess.file_exists(job.temporary_output):
		failure = "FFmpeg did not create the deterministic score MP4."
	else:
		streams = _probe_streams(job.temporary_output)
		video = streams.video
		audio = streams.audio
		var output_frames := roundi(float(expected_frames - int(result.start_frame)) * int(job.fps) / SCORE_FPS)
		if video.is_empty() or audio.is_empty() or int(video.get("width", 0)) != int(job.width) or int(video.get("height", 0)) != int(job.height) or int(video.get("nb_frames", "0")) < 1 or float(audio.get("duration", "0")) <= 0.0 or absi(int(video.get("nb_frames", "0")) - output_frames) > 2:
			failure = "The encoded MP4 is incomplete or has an unexpected resolution."
		elif not await _checkpoint():
			pass
		else:
			var rename_error := DirAccess.rename_absolute(job.temporary_output, job.output)
			if rename_error != OK:
				failure = "Cannot save MP4: " + error_string(rename_error)
	_finish()


# A show's frames are already encoded; add the audio kept by the movie writer.
func _mux_show(result: Dictionary) -> void:
	if not result.get("frames") is float or result.frames < 1 or not FileAccess.file_exists(job.show_video):
		failure = "The show renderer produced no video."
		_finish()
		return
	if not _progress("Adding the show audio..."):
		_finish()
		return
	var program := "ffmpeg"
	var arguments := PackedStringArray()
	if OS.has_environment("FLATPAK_ID"):
		program = "/usr/bin/flatpak-spawn"
		arguments.append_array(PackedStringArray(["--host", "ffmpeg"]))
	arguments.append_array(PackedStringArray([
		"-v", "error", "-n", "-i", job.show_video,
		"-ss", "%.9f" % (float(result.start_frame) / SCORE_FPS), "-i", job.score_movie,
		"-map", "0:v:0", "-map", "1:a:0", "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-af", "apad",
		"-t", "%.6f" % (float(result.frames) / int(job.fps)), "-movflags", "+faststart", job.temporary_output,
	]))
	var output := []
	var code := OS.execute(program, arguments, output, true)
	if code != 0:
		failure = "FFmpeg failed (%d): %s" % [code, "\n".join(output).strip_edges()]
	elif await _checkpoint():
		var streams := _probe_streams(job.temporary_output)
		var video: Dictionary = streams.video
		if streams.audio.is_empty() or int(video.get("width", 0)) != int(job.width) or int(video.get("height", 0)) != int(job.height) \
				or absi(int(video.get("nb_frames", "0")) - int(result.frames)) > 1:
			failure = "The rendered show MP4 is incomplete."
		else:
			var renamed := DirAccess.rename_absolute(job.temporary_output, job.output)
			if renamed != OK:
				failure = "Cannot save MP4: " + error_string(renamed)
	_finish()


func _probe_streams(path: String) -> Dictionary:
	var output := []
	var program := "ffprobe"
	var arguments := PackedStringArray()
	if OS.has_environment("FLATPAK_ID"):
		program = "/usr/bin/flatpak-spawn"
		arguments.append_array(PackedStringArray(["--host", "ffprobe"]))
	arguments.append_array(PackedStringArray([
		"-v", "error", "-show_entries", "stream=codec_type,width,height,nb_frames,duration",
		"-of", "json", path,
	]))
	var code := OS.execute(program, arguments, output, true)
	var metadata: Variant = JSON.parse_string("\n".join(output)) if code == 0 else null
	var streams := {"video": {}, "audio": {}}
	if metadata is Dictionary and metadata.get("streams") is Array:
		for stream in metadata.streams:
			if stream.get("codec_type") == "video":
				streams.video = stream
			elif stream.get("codec_type") == "audio":
				streams.audio = stream
	return streams


func _checkpoint() -> bool:
	if FileAccess.file_exists(job.cancel):
		failure = "Export cancelled."
		return false
	if FileAccess.file_exists(job.pause):
		if not _progress("Offline export paused."):
			return false
		while FileAccess.file_exists(job.pause):
			if FileAccess.file_exists(job.cancel):
				failure = "Export cancelled."
				return false
			await create_timer(0.1, true, false, true).timeout
	return true


func _progress(message: String) -> bool:
	if not _write_text(job.progress, message):
		failure = "Could not update export progress."
		return false
	return true


func _trace(event: String, details: Dictionary) -> void:
	if str(job.get("debug_log", "")).is_empty():
		return
	var file := FileAccess.open(job.debug_log, FileAccess.READ_WRITE)
	if file == null:
		failure = "Cannot open the score export debug log."
		return
	file.seek_end()
	details["event"] = event
	details["time"] = Time.get_datetime_string_from_system()
	var line := JSON.stringify(details) + "\n"
	var position := file.get_position()
	file.store_string(line)
	file.flush()
	if file.get_error() != OK or file.get_position() != position + line.to_utf8_buffer().size():
		failure = "Cannot write the score export debug log."


func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.flush()
	return file.get_error() == OK and file.get_length() == text.to_utf8_buffer().size()


func _finish() -> void:
	if not _write_text(job.result, JSON.stringify({"error": failure, "warnings": render_warnings})):
		printerr("Cannot write score export result: ", failure)
		quit(1)
		return
	quit(0 if failure.is_empty() else 1)
