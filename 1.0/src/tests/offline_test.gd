extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var water = scene.ocean.get_node("Water")
	water.mesh_quality = water.MeshQuality.HIGH
	water.get_node("WaterSprayEmitter").visible = false
	await process_frame
	var capture = scene.take_capture
	var exporter = scene.offline_export
	var last_status := [""]
	exporter.status_changed.connect(func(message): last_status[0] = message)
	var token := "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var prefix := ProjectSettings.globalize_path("user://waves1-offline-test-" + token)
	var take_path := prefix + ".json"
	var output := prefix + ".mp4"
	var first_path := prefix + "-first.png"
	var last_path := prefix + "-last.png"
	var decoded_audio_path := prefix + ".f32"
	var invalid_path := prefix + "-invalid.json"
	var cancelled_output := prefix + "-cancelled.mp4"
	var short_take_path := prefix + "-short.json"
	var normal_output := prefix + "-normal.mp4"
	var cancelled_debug_path := ""
	var cancelled_watchdog_path := ""
	var fake_trace_path := prefix + "-watchdog-trace.jsonl"
	var fake_job_path := prefix + "-watchdog-job.json"
	var fake_watchdog_path := prefix + "-watchdog.jsonl"
	var fake_trace := FileAccess.open(fake_trace_path, FileAccess.WRITE)
	fake_trace.store_line(JSON.stringify({"event": "begin", "phase": "wait_frame_draw", "frame": 69, "encoder_pid": OS.get_process_id()}))
	fake_trace.close()
	var fake_job := FileAccess.open(fake_job_path, FileAccess.WRITE)
	fake_job.store_string("{}")
	fake_job.close()
	var fake_watchdog := FileAccess.open(fake_watchdog_path, FileAccess.WRITE)
	fake_watchdog.close()
	var watchdog_args := PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://offline_watchdog.gd", "--", fake_watchdog_path,
		fake_trace_path, fake_job_path, str(OS.get_process_id()), str(OS.get_process_id()),
	])
	var watchdog_pid := OS.create_process(OS.get_executable_path(), watchdog_args)
	check(watchdog_pid > 0, "independent watchdog starts")
	if watchdog_pid > 0:
		await create_timer(16.0).timeout
		DirAccess.remove_absolute(fake_job_path)
		var watchdog_deadline := Time.get_ticks_msec() + 10000
		while OS.is_process_running(watchdog_pid) and Time.get_ticks_msec() < watchdog_deadline:
			await process_frame
		check(not OS.is_process_running(watchdog_pid), "watchdog exits after the job is removed")
		var saw_stall := false
		var saw_finish := false
		for line in FileAccess.get_file_as_string(fake_watchdog_path).split("\n", false):
			var entry: Variant = JSON.parse_string(line)
			if typeof(entry) == TYPE_DICTIONARY:
				if entry.get("event") == "heartbeat" and entry.get("trace_idle_ms", 0.0) >= 10000.0:
					var last: Dictionary = entry.get("last_worker_event", {})
					if last.get("phase") == "wait_frame_draw" and last.get("frame") == 69 and entry.get("encoder_pid") == OS.get_process_id() and entry.get("process_snapshot_exit_code", -1) == 0 and not str(entry.get("process_snapshot", "")).is_empty():
						saw_stall = true
				if entry.get("event") == "watchdog_finish":
					saw_finish = true
		check(saw_stall and saw_finish, "watchdog records an unchanged draw wait, thread snapshot and shutdown")
	var effect_count := AudioServer.get_bus_effect_count(0)
	scene.record_mode.select(1)
	scene.record_mode.item_selected.emit(1)
	check(scene.render_take.visible and scene.record_start.text == "Capture take", "offline mode exposes take controls")
	check(not scene.offline_debug.button_pressed, "debug logging is disabled by default")
	scene.island_controls.width_input.value = 1.4
	scene.island_controls.fine_input.value = 0.8
	scene.island_controls.ridges_input.value = 0.8
	scene.island_controls.erosion_input.value = 0.6
	scene.island_controls.beach_input.value = 20
	scene.island_controls.beach_height_input.value = 0.7
	scene.island_controls.surface_input.value = 0.5
	scene.island_controls.sand_material_input.button_pressed = true
	var assets: Dictionary = scene.island_controls.asset_gallery.selections.duplicate()
	assets.house = "shen_beach_cabin"
	scene.island_controls.asset_gallery.set_selections(assets)
	scene.island_controls.asset_gallery.set_surface_selections({"mountain": "ambientcg_rock030", "inland": "ambientcg_ground037"})
	scene.island_controls.get_node("Advanced/Layout/Generate").pressed.emit()
	for picker in [scene.island_controls.sand_picker, scene.island_controls.grass_picker, scene.island_controls.rock_picker]:
		picker.color = Color.GREEN
		picker.color_changed.emit(picker.color)
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var island: Node3D = scene.get_node("Island")
	camera.global_position = island.global_position + Vector3(0, 60, -85)
	camera.look_at(island.global_position + Vector3(0, 10, 0), Vector3.UP)
	scene.cloud_controls._create()
	scene.get_node("Clouds").move_cloud(0, island.global_position + Vector3(0, 23, -35))
	scene.cloud_controls._refresh()
	scene.cloud_controls.brightness.value = 10.0
	scene.cloud_controls.color.color = Color(1.0, 0.02, 0.7)
	scene.cloud_controls.color.color_changed.emit(scene.cloud_controls.color.color)
	var captured_clouds: Array = scene.get_node("Clouds").settings_snapshot()
	scene._play()
	scene._start_take(take_path)
	check(capture.active and scene.record_start.disabled and not scene.record_stop.disabled and not scene.preview_pause.disabled, "take starts through application controls and can be paused")
	check(scene.island_controls.get_node("Parameters/Generate").disabled and scene.island_controls.get_node("Parameters/Randomize").disabled, "capturing a take prevents population regeneration")
	check(not scene.cloud_controls.create_button.disabled and scene.cloud_controls.brightness.editable, "capturing a take leaves live cloud controls available")
	if not capture.active:
		quit(1)
		return
	await create_timer(0.25).timeout
	scene.preview_pause.pressed.emit()
	var paused_audio_frames: int = capture.audio_frames
	var paused_sample_count: int = capture.samples.size()
	await create_timer(1.0).timeout
	check(capture.paused and capture.audio_frames == paused_audio_frames and capture.samples.size() == paused_sample_count, "pause freezes take audio and samples")
	scene.preview_pause.pressed.emit()
	check(not capture.paused, "take capture resumes")
	var origin := camera.global_position
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 1300:
		var elapsed := float(Time.get_ticks_msec() - start) / 1000.0
		camera.global_position = origin + Vector3(elapsed * 20.0, 0.0, 0.0)
		await process_frame
	scene._stop_recording()
	check(FileAccess.file_exists(take_path), "take is saved")
	check(AudioServer.get_bus_effect_count(0) == effect_count, "take restores audio effects")
	var take = preload("res://take_file.gd").new()
	var error: String = take.load_take(take_path, scene)
	check(error.is_empty(), "load take: " + error)
	if not error.is_empty():
		scene.queue_free()
		quit(1)
		return
	check(take.data.samples.size() > 2, "take captures multiple camera samples")
	check(float(take.data.duration) < 2.5, "paused time is excluded from the take")
	check(JSON.stringify(take.data.settings.clouds) == JSON.stringify(captured_clouds), "offline take captures cloud position, volume and central light")
	scene.cloud_controls._delete()
	check(take.data.settings.clouds.size() == 1, "later cloud deletion does not change the captured take")
	check(is_equal_approx(take.data.settings.island.width_scale, 1.4) and is_equal_approx(take.data.settings.island.fine_detail, 0.8) and is_equal_approx(take.data.settings.island.surface_detail, 0.5), "take captures island detail and appearance for offline rendering")
	check(take.data.settings.island.population == scene.island_controls.settings_snapshot().population, "take captures island population settings")
	check(take.data.settings.island.population.assets.house == "shen_beach_cabin", "offline take captures the selected Shen hut")
	check(take.data.settings.island.surface_materials == {"mountain": "ambientcg_rock030", "inland": "ambientcg_ground037"}, "offline take captures both terrain material choices")
	check(is_equal_approx(take.data.settings.island.ridges, 0.8) and is_equal_approx(take.data.settings.island.erosion, 0.6), "offline take captures ridge and erosion strengths")
	check(is_equal_approx(take.data.settings.island.beach_width, 20.0), "take captures beach width for offline rendering")
	check(is_equal_approx(take.data.settings.island.beach_height, 0.7), "take captures beach height for offline rendering")
	check(take.data.settings.island.sand_material_enabled, "take captures the sand material for offline rendering")
	scene.island_controls.sand_material_input.button_pressed = false
	check(take.data.settings.island.sand_material_enabled, "later sand material edits do not change the captured take")
	scene.island_controls.asset_gallery.set_surface_selections({"mountain": "original", "inland": "original"})
	scene.island_controls.ridges_input.value = 0.0
	scene.island_controls.erosion_input.value = 0.0
	scene.island_controls._generate()
	check(take.data.settings.island.surface_materials.inland == "ambientcg_ground037", "later terrain edits do not change a captured take")
	check(is_equal_approx(take.data.settings.island.ridges, 0.8), "later landform edits do not change a captured take")
	check(take.data.settings.island.grass_color == [0.0, 1.0, 0.0], "take captures the island color")
	take.apply_at(float(take.data.duration) / 2.0, scene)
	check(camera.global_position.x > origin.x + 5.0, "camera samples interpolate")
	var wav_info := []
	var code := OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffprobe", "-v", "error", "-show_entries", "stream=codec_name,channels", "-of", "csv=p=0", take.audio_path]), wav_info, true)
	check(code == 0 and "\n".join(wav_info).strip_edges() == "pcm_f32le,2", "take audio is float WAV")
	var wav_duration := []
	code = OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "default=noprint_wrappers=1:nokey=1", take.audio_path]), wav_duration, true)
	check(code == 0 and absf(float("\n".join(wav_duration).strip_edges()) - float(take.data.duration)) < 0.15, "take audio and timeline stay synchronized across pause")
	var invalid: Dictionary = take.data.duplicate(true)
	invalid.audio_file = "missing.wav"
	var invalid_file := FileAccess.open(invalid_path, FileAccess.WRITE)
	invalid_file.store_string(JSON.stringify(invalid))
	invalid_file.close()
	check(not preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "missing take audio is rejected")
	scene.preview_pause.pressed.emit()
	check(scene.preview_paused and scene.record_start.disabled, "take capture is disabled while the preview is paused")
	scene.selected_take = take_path
	scene.resolution_choice.select(0)
	scene.fps_choice.select(2)
	scene.offline_debug.button_pressed = true
	scene._start_offline_export(output)
	check(exporter.active and scene.record_mode.disabled and not scene.record_stop.disabled and not scene.preview_pause.disabled, "offline render and controls work with the preview paused")
	var debug_path: String = exporter.job.get("debug_log", "")
	var watchdog_path: String = exporter.job.get("watchdog_log", "")
	check(not debug_path.is_empty() and FileAccess.file_exists(debug_path), "debug log is created before rendering")
	check(not watchdog_path.is_empty() and FileAccess.file_exists(watchdog_path), "independent watchdog log is created before rendering")
	var actual_watchdog_pid: int = exporter.watchdog_pid
	if exporter.active:
		var deadline := Time.get_ticks_msec() + 180000
		while not FileAccess.file_exists(exporter.job.progress) and Time.get_ticks_msec() < deadline:
			await process_frame
		check(exporter.paused and FileAccess.get_file_as_string(exporter.job.progress).contains("paused"), "new export waits while globally paused")
		await create_timer(0.4).timeout
		check(exporter.active and not FileAccess.file_exists(output), "paused export does not finish")
		scene.preview_pause.pressed.emit()
		check(not exporter.paused and not scene.preview_paused, "global resume restarts the export")
		while exporter.active and not FileAccess.get_file_as_string(exporter.job.progress).begins_with("Rendering") and Time.get_ticks_msec() < deadline:
			await process_frame
		check(exporter.active, "export is active before a mid-render pause")
		if exporter.active:
			scene.preview_pause.pressed.emit()
			while exporter.active and not FileAccess.get_file_as_string(exporter.job.progress).contains("paused") and Time.get_ticks_msec() < deadline:
				await process_frame
			check(exporter.active and exporter.paused, "an active export reaches the pause boundary")
			await create_timer(0.4).timeout
			check(exporter.active and not FileAccess.file_exists(output), "mid-render pause holds the output")
			scene.preview_pause.pressed.emit()
		while exporter.active and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not exporter.active, "offline export finishes")
		check(last_status[0].begins_with("Saved ") and not last_status[0].contains("watchdog stopped"), "offline export succeeds with a working watchdog: " + last_status[0])
		check(FileAccess.file_exists(output), "offline MP4 exists")
		check(last_status[0].contains(debug_path.get_file()), "export status identifies the retained debug log")
		var watchdog_deadline := Time.get_ticks_msec() + 10000
		while actual_watchdog_pid > 0 and OS.is_process_running(actual_watchdog_pid) and Time.get_ticks_msec() < watchdog_deadline:
			await process_frame
		check(actual_watchdog_pid > 0 and not OS.is_process_running(actual_watchdog_pid), "export watchdog exits after completion")
		var watchdog_content := FileAccess.get_file_as_string(watchdog_path)
		check(watchdog_content.contains("watchdog_start") and watchdog_content.contains("heartbeat") and watchdog_content.contains("watchdog_finish"), "export retains watchdog lifecycle and heartbeat")
		var stages := {}
		var start_seen := false
		var finish_seen := false
		var entries_valid := true
		var worker_display := ""
		var draw_details := false
		var viewport_paused := false
		for line in FileAccess.get_file_as_string(debug_path).split("\n", false):
			var entry: Variant = JSON.parse_string(line)
			if typeof(entry) != TYPE_DICTIONARY:
				entries_valid = false
				continue
			if entry.get("event") == "export_start":
				start_seen = entry.get("width") == 854 and entry.get("height") == 480 and entry.get("fps") == 60
			if entry.get("event") == "worker_start":
				worker_display = str(entry.get("display_driver", "")).to_lower()
			if entry.get("event") == "worker_finish":
				finish_seen = entry.get("error") == ""
			if entry.get("event") == "paused" and entry.get("viewport_paused", false):
				viewport_paused = true
			if entry.get("frame") == 0 and entry.get("event") in ["begin", "end"]:
				var phase: String = entry.get("phase", "")
				var key: String = phase + ":" + entry.event
				stages[key] = true
				if entry.event == "end" and (not entry.has("duration_ms") or float(entry.duration_ms) < 0.0):
					entries_valid = false
				if entry.event == "begin" and phase == "wait_frame_draw":
					draw_details = entry.has("frames_drawn") and entry.has("window_mode") and entry.has("window_can_draw") and entry.has("viewport_update_mode") and entry.has("gpu_buffer_bytes") and entry.has("encoder_pid")
		check(entries_valid and start_seen and finish_seen, "debug log is valid JSONL with export metadata and outcome")
		check(viewport_paused, "mid-render pause disables the export viewport")
		check(draw_details, "draw wait includes window, viewport and GPU memory diagnostics")
		if DisplayServer.get_name().to_lower() == "wayland":
			check(worker_display == "wayland", "offline worker uses the preview's Wayland display driver")
		for phase in ["apply_take", "schedule_waves", "update_cascades", "update_camera", "wait_frame_draw", "gpu_readback", "convert_image", "copy_frame_bytes", "write_ffmpeg_pipe", "wait_process_frame"]:
			check(stages.has(phase + ":begin") and stages.has(phase + ":end"), "debug log captures timing for " + phase)
		if FileAccess.file_exists(output):
			var info := []
			code = OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffprobe", "-v", "error", "-show_streams", "-of", "json", output]), info, true)
			check(code == 0, "offline MP4 probes")
			if code == 0:
				var streams: Dictionary = JSON.parse_string("\n".join(info))
				var video := {}
				var audio := {}
				for stream in streams.streams:
					if stream.codec_type == "video":
						video = stream
					elif stream.codec_type == "audio":
						audio = stream
				check(not video.is_empty() and video.width == 854 and video.height == 480 and int(video.nb_frames) == ceili(float(take.data.duration) * 60.0) and video.r_frame_rate == "60/1", "offline video has every requested frame")
				check(not audio.is_empty() and audio.codec_name == "aac", "offline video contains audio")
			var ignored := []
			code = OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-i", output, "-frames:v", "1", first_path]), ignored, true)
			code += OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-sseof", "-0.2", "-i", output, "-frames:v", "1", last_path]), ignored, true)
			check(code == 0, "offline frames decode")
			if code == 0:
				var first := Image.load_from_file(first_path)
				var last := Image.load_from_file(last_path)
				var difference := 0.0
				var count := 0
				var green_pixels := 0
				var cloud_pixels := 0
				for y in range(10, 470, 10):
					for x in range(10, 844, 10):
						var a := first.get_pixel(x, y)
						var b := last.get_pixel(x, y)
						difference += absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
						if a.g > 0.3 and a.g > a.r * 1.5 and a.g > a.b * 1.5:
							green_pixels += 1
						if a.r > 0.35 and a.b > 0.2 and a.r > a.g * 1.35 and a.b > a.g * 1.35:
							cloud_pixels += 1
						count += 3
				print("OFFLINE FRAME DIFFERENCE ", difference / count)
				check(difference / count > 0.004, "offline render follows camera movement")
				check(green_pixels > 5, "offline render includes the captured island appearance")
				check(cloud_pixels > 5, "offline video visibly includes the captured cloud and its colored core after live deletion")
			var source_audio := FileAccess.get_file_as_bytes(take.audio_path)
			var rate := source_audio.decode_u32(24)
			code = OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-i", output, "-f", "f32le", "-ac", "2", "-ar", str(rate), decoded_audio_path]), ignored, true)
			check(code == 0, "offline audio decodes")
			if code == 0:
				var rendered_audio := FileAccess.get_file_as_bytes(decoded_audio_path)
				var audio_samples := mini((source_audio.size() - 44) / 4, rendered_audio.size() / 4)
				var cross := 0.0
				var src_energy := 0.0
				var dst_energy := 0.0
				for i in audio_samples:
					var a := source_audio.decode_float(44 + i * 4)
					var b := rendered_audio.decode_float(i * 4)
					cross += a * b
					src_energy += a * a
					dst_energy += b * b
				check(src_energy > 0.001 and dst_energy > 0.001 and cross / sqrt(src_energy * dst_energy) > 0.95, "offline audio matches the recorded take without a timing shift")
			var frame_differences := []
			code = OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-i", output, "-an", "-vf", "tblend=all_mode=difference,signalstats,metadata=print:file=-", "-f", "null", "-"]), frame_differences, true)
			var changed := 0
			var compared := 0
			for line in "\n".join(frame_differences).split("\n"):
				if line.begins_with("lavfi.signalstats.YAVG="):
					compared += 1
					if float(line.get_slice("=", 1)) > 1.5:
						changed += 1
			check(code == 0 and compared > 20 and float(changed) / compared > 0.8, "successive offline frames change without real-time duplicate-frame stutter")
		var existing := FileAccess.open(cancelled_output, FileAccess.WRITE)
		existing.store_string("existing output")
		existing.close()
		error = exporter.start(take_path, cancelled_output, 854, 480, 60, scene, true)
		check(error.is_empty(), "cancellation test starts: " + error)
		if error.is_empty():
			cancelled_debug_path = exporter.job.debug_log
			cancelled_watchdog_path = exporter.job.watchdog_log
			scene.preview_pause.pressed.emit()
			check(exporter.paused, "cancellation test pauses the export")
			exporter.cancel()
			deadline = Time.get_ticks_msec() + 180000
			while exporter.active and Time.get_ticks_msec() < deadline:
				await process_frame
			check(not exporter.active and last_status[0].contains("cancelled"), "offline export cancellation is reported")
			check(FileAccess.get_file_as_string(cancelled_output) == "existing output", "cancellation preserves existing output")
			check(FileAccess.file_exists(cancelled_debug_path) and FileAccess.get_file_as_string(cancelled_debug_path).contains("worker_finish"), "cancelled export retains its debug log")
			scene.preview_pause.pressed.emit()
		var short_take: Dictionary = take.data.duplicate(true)
		var last_sample: Dictionary = short_take.samples.back().duplicate(true)
		last_sample.time = 0.1
		short_take.duration = 0.1
		short_take.samples = [short_take.samples[0], last_sample]
		var last_performance: Dictionary = short_take.performance[0].duplicate(true)
		last_performance.time = 0.1
		short_take.performance = [short_take.performance[0], last_performance]
		var short_file := FileAccess.open(short_take_path, FileAccess.WRITE)
		short_file.store_string(JSON.stringify(short_take))
		short_file.close()
		scene.general_settings.values.pause_export = false
		scene.preview_pause.pressed.emit()
		error = exporter.start(short_take_path, normal_output, 320, 180, 10, scene)
		check(error.is_empty(), "non-debug export starts: " + error)
		if error.is_empty():
			check(not exporter.paused, "export preference can leave an export running while the scene is paused")
			check(exporter.job.debug_log.is_empty() and exporter.job.watchdog_log.is_empty(), "non-debug export does not create debug logs")
			deadline = Time.get_ticks_msec() + 180000
			while exporter.active and Time.get_ticks_msec() < deadline:
				await process_frame
			check(not exporter.active and last_status[0].begins_with("Saved ") and FileAccess.file_exists(normal_output), "non-debug export completes")
		scene.preview_pause.pressed.emit()
		scene.general_settings.values.pause_export = true
	check(not scene.preview_paused and not root.disable_3d, "preview can resume after offline exports")
	if failures == 0:
		for path in [take_path, take.audio_path, output, first_path, last_path, decoded_audio_path, invalid_path, cancelled_output, debug_path, watchdog_path, cancelled_debug_path, cancelled_watchdog_path, fake_trace_path, fake_job_path, fake_watchdog_path, short_take_path, normal_output]:
			if not path.is_empty() and FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
	else:
		print("TEST OUTPUT ", prefix)
	scene.queue_free()
	await process_frame
	print("Offline integration: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
