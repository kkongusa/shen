extends Node

signal status_changed(message: String)

const TakeFile = preload("res://take_file.gd")

var active := false
var cancelling := false
var paused := false
var pid := -1
var job: Dictionary
var job_path := ""
var last_progress := ""
var last_check_usec := 0
var watchdog_pid := -1
var watchdog_error := ""


func validate_output(width: int, height: int, fps: int) -> String:
	if width < 2 or height < 2 or maxi(width, height) > 7680 or mini(width, height) > 4320 \
			or width % 2 != 0 or height % 2 != 0 or fps < 1 or fps > 120:
		return "Invalid output dimensions or frame rate (use even dimensions up to 7680 × 4320 in either orientation)."
	var device := RenderingServer.get_rendering_device()
	if device == null:
		return "Offline export requires a Vulkan rendering device."
	var max_width := mini(device.limit_get(RenderingDevice.LIMIT_MAX_TEXTURE_SIZE_2D), mini(device.limit_get(RenderingDevice.LIMIT_MAX_FRAMEBUFFER_WIDTH), device.limit_get(RenderingDevice.LIMIT_MAX_VIEWPORT_DIMENSIONS_X)))
	var max_height := mini(device.limit_get(RenderingDevice.LIMIT_MAX_TEXTURE_SIZE_2D), mini(device.limit_get(RenderingDevice.LIMIT_MAX_FRAMEBUFFER_HEIGHT), device.limit_get(RenderingDevice.LIMIT_MAX_VIEWPORT_DIMENSIONS_Y)))
	if width > max_width or height > max_height:
		return "The GPU cannot render %dx%d (maximum %dx%d)." % [width, height, max_width, max_height]
	return ""


# With show_mode, take_path is a recorded swarm show file instead of a take.
func start(take_path: String, output: String, width: int, height: int, fps: int, scene: Node, debug_enabled: bool = false, score_mode: bool = false, show_mode: bool = false) -> String:
	if scene.ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview before export."
	if active:
		return "An offline export is already running."
	if not output.to_lower().ends_with(".mp4"):
		return "Choose an output filename ending in .mp4."
	var size_error := validate_output(width, height, fps)
	if not size_error.is_empty():
		return size_error
	var take := TakeFile.new()
	var error := "" if show_mode else take.load_take(take_path, scene, not score_mode)
	if not error.is_empty():
		return error
	var movie_mode := score_mode or show_mode
	if score_mode:
		var count := 0
		for cloud in take.data.settings.get("clouds", []):
			var conductor: Dictionary = cloud.get("conductor", {})
			if conductor.get("enabled", false):
				count += 1
		if count != 1:
			return "Deterministic score rendering requires exactly one enabled conductor in the take's initial scene."
		error = take.score_camera_error()
		if not error.is_empty():
			return error
	var ffmpeg_version := ""
	for program in ["ffmpeg", "ffprobe"]:
		var executable: String = program
		var arguments := PackedStringArray(["-version"])
		if OS.has_environment("FLATPAK_ID"):
			executable = "/usr/bin/flatpak-spawn"
			arguments = PackedStringArray(["--host", program, "-version"])
		var output_lines := []
		if OS.execute(executable, arguments, output_lines, true) != 0:
			return program + " is required for offline export."
		if program == "ffmpeg" and not output_lines.is_empty():
			ffmpeg_version = str(output_lines[0]).get_slice("\n", 0)
	var encoder_executable := "ffmpeg"
	var encoder_arguments := PackedStringArray(["-hide_banner", "-encoders"])
	if OS.has_environment("FLATPAK_ID"):
		encoder_executable = "/usr/bin/flatpak-spawn"
		encoder_arguments = PackedStringArray(["--host", "ffmpeg", "-hide_banner", "-encoders"])
	var encoder_output := []
	var encoder_code := OS.execute(encoder_executable, encoder_arguments, encoder_output, true)
	var encoders := "\n".join(encoder_output)
	if encoder_code != 0 or not encoders.contains("libx264") or not encoders.contains(" aac "):
		return "FFmpeg with libx264 and AAC encoders is required."
	var token := "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var prefix := ProjectSettings.globalize_path("user://waves1-export-" + token)
	job_path = prefix + ".json"
	job = {
		"take": take_path,
		"output": output,
		"width": width,
		"height": height,
		"fps": fps,
		"temporary_output": output.get_base_dir().path_join(".%s.waves1-%s.tmp.mp4" % [output.get_file(), token]),
		"progress": prefix + ".progress",
		"result": prefix + ".result",
		"cancel": prefix + ".cancel",
		"pause": prefix + ".pause",
		"debug_log": output.get_base_dir().path_join("%s.debug-%s.jsonl" % [output.get_file(), token]) if debug_enabled else "",
		"watchdog_log": output.get_base_dir().path_join("%s.debug-%s.watchdog.jsonl" % [output.get_file(), token]) if debug_enabled else "",
		"score_mode": score_mode,
		"score_movie": prefix + ".avi" if movie_mode else "",
		"score_result": prefix + ".score-result" if movie_mode else "",
		"show_mode": show_mode,
		"chapters": output.get_basename() + "-chapters.txt" if show_mode else "",
		"chapters_temp": output.get_base_dir().path_join(".%s.waves1-%s.chapters.tmp" % [output.get_file(), token]) if show_mode else "",
		"render_ignore_impact_errors": scene.swarm.state.show.get("render_ignore_impact_errors", false) if show_mode else false,
		"show_video": output.get_base_dir().path_join(".%s.waves1-%s.video.mp4" % [output.get_file(), token]) if show_mode else "",
		"display_driver": DisplayServer.get_name(),
	}
	for path in [job_path, job.temporary_output, job.progress, job.result, job.cancel, job.pause, job.debug_log, job.watchdog_log, job.score_movie, job.score_result, job.show_video, job.chapters_temp]:
		if not path.is_empty() and FileAccess.file_exists(path):
			return "Temporary export file already exists; try again."
	if show_mode and FileAccess.file_exists(job.chapters):
		return "Chapter file already exists: " + job.chapters
	var probe := FileAccess.open(job.temporary_output, FileAccess.WRITE)
	if probe == null:
		return "Cannot write to the selected destination: " + error_string(FileAccess.get_open_error())
	probe.close()
	var remove_error := DirAccess.remove_absolute(job.temporary_output)
	if remove_error != OK:
		return "Cannot remove temporary destination file: " + error_string(remove_error)
	if debug_enabled:
		var log := FileAccess.open(job.debug_log, FileAccess.WRITE)
		if log == null:
			return "Cannot create debug log: " + error_string(FileAccess.get_open_error())
		var entry := JSON.stringify({
			"event": "export_start", "time": Time.get_datetime_string_from_system(),
			"take": take_path, "output": output, "width": width, "height": height, "fps": fps,
			"ffmpeg_version": ffmpeg_version,
		}) + "\n"
		log.store_string(entry)
		log.flush()
		if log.get_error() != OK or log.get_length() != entry.to_utf8_buffer().size():
			log.close()
			return "Cannot write debug log: " + job.debug_log
		log.close()
		var watchdog_log := FileAccess.open(job.watchdog_log, FileAccess.WRITE)
		if watchdog_log == null:
			return "Cannot create watchdog log: " + error_string(FileAccess.get_open_error()) + _debug_suffix()
		watchdog_log.close()
	var file := FileAccess.open(job_path, FileAccess.WRITE)
	if file == null:
		return "Cannot create export job: " + error_string(FileAccess.get_open_error()) + _debug_suffix()
	var text := JSON.stringify(job)
	file.store_string(text)
	file.flush()
	if file.get_error() != OK or file.get_length() != text.to_utf8_buffer().size():
		file.close()
		return "Could not write export job." + _cleanup() + _debug_suffix()
	file.close()
	paused = false
	if scene.preview_paused and scene.general_settings.values.pause_export:
		error = _write_pause_request()
		if not error.is_empty():
			return error + _cleanup() + _debug_suffix()
		paused = true
	var worker_arguments := PackedStringArray()
	if movie_mode:
		worker_arguments.append("--headless")
	worker_arguments.append_array(PackedStringArray(["--path", ProjectSettings.globalize_path("res://")]))
	if not movie_mode:
		worker_arguments.append_array(PackedStringArray(["--fixed-fps", str(fps), "--disable-vsync"]))
		if DisplayServer.get_name().to_lower() == "wayland":
			worker_arguments.append_array(PackedStringArray(["--display-driver", "wayland"]))
	worker_arguments.append_array(PackedStringArray(["--script", "res://score_export_worker.gd" if movie_mode else "res://offline_worker.gd", "--", job_path]))
	pid = OS.create_process(OS.get_executable_path(), worker_arguments)
	if pid < 0:
		return "Cannot start offline renderer." + _cleanup() + _debug_suffix()
	watchdog_pid = -1
	watchdog_error = ""
	if debug_enabled:
		var watchdog_arguments := PackedStringArray([
			"--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--script", "res://offline_watchdog.gd", "--",
			job.watchdog_log, job.debug_log, job_path, str(pid), str(OS.get_process_id()),
		])
		watchdog_pid = OS.create_process(OS.get_executable_path(), watchdog_arguments)
		if watchdog_pid < 0:
			watchdog_error = "Debug watchdog could not start."
	if scene.transform_tool != null:
		scene.transform_tool.close_tool()
	active = true
	cancelling = false
	last_progress = ""
	last_check_usec = 0
	var mode := "deterministic show render" if show_mode else "deterministic score render" if score_mode else "faithful take replay"
	_emit_status(("Starting paused %s..." if paused else "Starting %s...") % mode + (" " + watchdog_error if not watchdog_error.is_empty() else ""))
	return ""


func _process(_delta: float) -> void:
	if not active:
		return
	var now := Time.get_ticks_usec()
	if now - last_check_usec < 250000:
		return
	last_check_usec = now
	if not OS.is_process_running(pid):
		_complete()
		return
	if watchdog_pid > 0 and not OS.is_process_running(watchdog_pid):
		var code := OS.get_process_exit_code(watchdog_pid)
		watchdog_pid = -1
		watchdog_error = "Debug watchdog stopped unexpectedly (%d)." % code
		_emit_status(watchdog_error)
	if not cancelling and FileAccess.file_exists(job.progress):
		var text := FileAccess.get_file_as_string(job.progress)
		if not text.is_empty() and text != last_progress:
			last_progress = text
			_emit_status(text)


func cancel() -> void:
	if not active or cancelling:
		return
	var file := FileAccess.open(job.cancel, FileAccess.WRITE)
	if file == null:
		_emit_status("Cannot cancel export: " + error_string(FileAccess.get_open_error()))
		return
	file.store_string("cancel")
	file.flush()
	if file.get_error() != OK or file.get_length() != 6:
		_emit_status("Cannot write export cancellation request.")
		return
	file.close()
	cancelling = true
	_emit_status("Cancelling export...")

func _write_pause_request() -> String:
	var file := FileAccess.open(job.pause, FileAccess.WRITE)
	if file == null:
		return "Cannot pause offline export: " + error_string(FileAccess.get_open_error())
	file.store_string("pause")
	file.flush()
	if file.get_error() != OK or file.get_length() != 5:
		file.close()
		var result := DirAccess.remove_absolute(job.pause)
		return "Cannot write offline export pause request." + (" Cannot remove the incomplete request: " + error_string(result) if result != OK else "")
	file.close()
	return ""


func set_paused(value: bool) -> String:
	if not active or paused == value:
		return ""
	if cancelling and value:
		return "Cannot change pause while export cancellation is in progress."
	var error := ""
	if value:
		error = _write_pause_request()
	else:
		var result := DirAccess.remove_absolute(job.pause)
		if result != OK:
			error = "Cannot resume offline export: " + error_string(result)
	if not error.is_empty():
		return error
	paused = value
	_emit_status("Pausing offline export..." if value else "Resuming offline export...")
	return ""


func _complete() -> void:
	var code := OS.get_process_exit_code(pid)
	var error := ""
	var warnings: Array = []
	if FileAccess.file_exists(job.result):
		var result: Variant = JSON.parse_string(FileAccess.get_file_as_string(job.result))
		if typeof(result) != TYPE_DICTIONARY or typeof(result.get("error")) != TYPE_STRING:
			error = "Invalid offline export result."
		else:
			error = result.error
			var reported: Variant = result.get("warnings", [])
			if not reported is Array or not reported.all(func(item): return item is String):
				error = "Invalid offline export warnings."
			else:
				warnings = reported
	else:
		error = "Offline renderer exited without a result (%d)." % code
	if code != 0 and error.is_empty():
		error = "Offline renderer failed (%d)." % code
	if error.is_empty() and not FileAccess.file_exists(job.output):
		error = "Offline renderer did not create an MP4."
	if error.is_empty() and job.get("show_mode", false):
		error = _save_show_chapters()
	error += _cleanup()
	active = false
	cancelling = false
	paused = false
	pid = -1
	if error.is_empty():
		_emit_status("Saved %s%s%s%s" % [job.output.get_file(), " and " + job.chapters.get_file() if job.get("show_mode", false) else "",
			" Warning: " + " ".join(warnings) if not warnings.is_empty() else "",
			" " + watchdog_error if not watchdog_error.is_empty() else ""])
	else:
		_emit_status("Offline export failed: " + error + (" " + watchdog_error if not watchdog_error.is_empty() else ""))


func _save_show_chapters() -> String:
	var result: Variant = JSON.parse_string(FileAccess.get_file_as_string(job.score_result))
	if not result is Dictionary or not result.get("chapters") is String or result.chapters.is_empty():
		return "MP4 saved, but the show renderer returned invalid chapters."
	if FileAccess.file_exists(job.chapters):
		return "MP4 saved, but the chapter file already exists: " + job.chapters
	var file := FileAccess.open(job.chapters_temp, FileAccess.WRITE)
	if file == null:
		return "MP4 saved, but cannot create the chapter file: " + error_string(FileAccess.get_open_error())
	file.store_string(result.chapters)
	file.flush()
	if file.get_error() != OK or file.get_length() != result.chapters.to_utf8_buffer().size():
		file.close()
		return "MP4 saved, but cannot write the chapter file: " + job.chapters
	file.close()
	if FileAccess.file_exists(job.chapters):
		return "MP4 saved, but the chapter file already exists: " + job.chapters
	var renamed := DirAccess.rename_absolute(job.chapters_temp, job.chapters)
	if renamed != OK:
		return "MP4 saved, but cannot save the chapter file: " + error_string(renamed)
	return ""


func _debug_suffix() -> String:
	var path: String = job.get("debug_log", "")
	var watchdog: String = job.get("watchdog_log", "")
	return " (debug logs: %s, %s)" % [path.get_file(), watchdog.get_file()] if not path.is_empty() else ""


func _emit_status(message: String) -> void:
	status_changed.emit(message + _debug_suffix())


func _cleanup() -> String:
	var errors := ""
	for path in [job_path, job.get("temporary_output", ""), job.get("progress", ""), job.get("result", ""), job.get("cancel", ""), job.get("pause", ""), job.get("score_movie", ""), job.get("score_result", ""), job.get("show_video", ""), job.get("chapters_temp", "")]:
		if not path.is_empty() and FileAccess.file_exists(path):
			var result := DirAccess.remove_absolute(path)
			if result != OK:
				errors += " Cannot remove %s: %s" % [path, error_string(result)]
	return errors


func _exit_tree() -> void:
	if active:
		cancel()
		while OS.is_process_running(pid):
			OS.delay_msec(100)
		_complete()
