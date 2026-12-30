extends SceneTree

var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var original_effect_count := AudioServer.get_bus_effect_count(0)
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var water = scene.ocean.get_node("Water")
	water.map_size = 128
	water.mesh_quality = water.MeshQuality.LOW
	water.get_node("WaterSprayEmitter").visible = false
	await process_frame
	var recorder = scene.recorder
	var token := "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var output := ProjectSettings.globalize_path("user://waves1-recording-test-%s.mp4" % token)
	var frame_path := ProjectSettings.globalize_path("user://waves1-recording-test-%s.png" % token)
	var last_frame_path := ProjectSettings.globalize_path("user://waves1-recording-test-%s-last.png" % token)
	var audio_path := ProjectSettings.globalize_path("user://waves1-recording-test-%s.f32" % token)
	var exit_output := ProjectSettings.globalize_path("user://waves1-recording-test-%s-exit.mp4" % token)
	var paused_output := ProjectSettings.globalize_path("user://waves1-recording-test-%s-paused.mp4" % token)
	var exit_audio_path := ProjectSettings.globalize_path("user://waves1-recording-test-%s-exit.f32" % token)
	var existing := FileAccess.open(output, FileAccess.WRITE)
	existing.store_string("existing output")
	existing.close()
	check(recorder.start(output + ".bad", scene.ocean.get_node("Camera")).contains(".mp4"), "invalid destination is rejected")
	check(recorder.start(output.path_join("missing.mp4"), scene.ocean.get_node("Camera")).contains("destination"), "unwritable destination is rejected before recording")
	check(recorder.state == recorder.State.IDLE, "invalid destination does not start recording")
	var original_3d_disabled := root.disable_3d
	var effect_count := AudioServer.get_bus_effect_count(0)
	scene.transform_tool.open_tool()
	check(recorder.start(output, scene.ocean.get_node("Camera")).is_empty(), "early-stop recording starts preparing")
	check(not scene.transform_tool.active and not scene.transform_tool.layer.visible, "recording immediately hides and locks object transform overlays")
	recorder.stop()
	var deadline := Time.get_ticks_msec() + 15000
	while recorder.state != recorder.State.IDLE and Time.get_ticks_msec() < deadline:
		await process_frame
	check(recorder.state == recorder.State.IDLE and FileAccess.get_file_as_string(output) == "existing output", "early stop preserves existing output")
	check(root.disable_3d == original_3d_disabled and AudioServer.get_bus_effect_count(0) == effect_count, "early stop restores viewport and audio effects")
	check(recorder.start(output, scene.ocean.get_node("Camera")).is_empty(), "failure-path recording starts")
	await create_timer(0.5).timeout
	check(DirAccess.remove_absolute(recorder.audio_path) == OK, "simulate missing temporary audio")
	recorder.stop()
	deadline = Time.get_ticks_msec() + 15000
	while recorder.state != recorder.State.IDLE and Time.get_ticks_msec() < deadline:
		await process_frame
	check(scene.record_status.text.begins_with("Recording failed:"), "mux failure is reported")
	check(FileAccess.get_file_as_string(output) == "existing output", "mux failure preserves existing output")
	check(root.disable_3d == original_3d_disabled and AudioServer.get_bus_effect_count(0) == effect_count, "mux failure restores viewport and audio effects")
	scene.ripple_controls.enabled.button_pressed = true
	scene.ambient_volume_slider.value = 0.0
	scene.music_volume_slider.value = 0.8
	scene._play()
	scene._start_recording(output)
	deadline = Time.get_ticks_msec() + 15000
	while recorder.state == recorder.State.PREPARING and Time.get_ticks_msec() < deadline:
		await process_frame
	check(recorder.state == recorder.State.RECORDING, "recording starts")
	if recorder.state != recorder.State.RECORDING:
		printerr(scene.record_status.text)
		scene.queue_free()
		await process_frame
		quit(1)
		return
	var recording_start := Time.get_ticks_usec()
	check(scene.record_start.disabled and not scene.record_stop.disabled and not scene.preview_pause.disabled, "recording can be paused")
	scene.ripples.drop()
	await create_timer(0.5).timeout
	scene.preview_pause.pressed.emit()
	var paused_audio_frames: int = recorder.audio_frames
	var paused_frame_index: int = recorder.last_frame_index
	await create_timer(1.0).timeout
	check(recorder.paused and recorder.audio_frames == paused_audio_frames and recorder.last_frame_index == paused_frame_index, "pause freezes recording audio and video")
	scene.preview_pause.pressed.emit()
	check(not recorder.paused and not scene.music.stream_paused, "recording and music resume together")
	scene.general_settings.values.pause_capture = false
	scene.preview_pause.pressed.emit()
	var continued_audio_frames: int = recorder.audio_frames
	await create_timer(0.25).timeout
	check(not recorder.paused and recorder.audio_frames > continued_audio_frames, "capture preference can leave a recording running")
	scene.preview_pause.pressed.emit()
	scene.general_settings.values.pause_capture = true
	await RenderingServer.frame_post_draw
	if recorder.state != recorder.State.RECORDING:
		check(false, "recording remains active while capturing preview: " + scene.record_status.text)
		scene.queue_free()
		await process_frame
		quit(1)
		return
	var reference: Image = recorder.viewport.get_texture().get_image()
	var overlay: Image = root.get_texture().get_image()
	overlay.resize(1280, 720)
	await create_timer(0.7).timeout
	scene.ocean.get_node("Camera").global_position += Vector3(30.0, 0.0, 0.0)
	scene.music_volume_slider.value = 0.0
	scene.ambient_volume_slider.value = 0.6
	await create_timer(1.2).timeout
	scene.ambient_volume_slider.value = 0.0
	await create_timer(1.2).timeout
	scene.record_stop.pressed.emit()
	var recording_wall_duration := float(Time.get_ticks_usec() - recording_start) / 1000000.0
	check(recorder.state == recorder.State.FINALIZING and scene.record_start.disabled, "stop begins finalization")
	deadline = Time.get_ticks_msec() + 120000
	while recorder.state != recorder.State.IDLE and Time.get_ticks_msec() < deadline:
		await create_timer(0.1).timeout
	check(recorder.state == recorder.State.IDLE, "recording finalizes")
	check(root.disable_3d == original_3d_disabled and AudioServer.get_bus_effect_count(0) == effect_count, "stop restores viewport and audio effects")
	check(scene.record_status.text.begins_with("Saved "), "recording reports success: " + scene.record_status.text)
	check(scene.ripples.enabled and not scene.ripples.falling, "real-time recording supports an impact")
	check(FileAccess.file_exists(output), "MP4 is created")
	if FileAccess.file_exists(output):
		var probe := []
		var code := OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", output]), probe, true)
		check(code == 0, "MP4 can be probed")
		if code == 0:
			var info: Dictionary = JSON.parse_string("\n".join(probe))
			var video := {}
			var audio := {}
			for stream in info.streams:
				if stream.codec_type == "video":
					video = stream
				elif stream.codec_type == "audio":
					audio = stream
			check(not video.is_empty() and video.codec_name == "h264" and video.width == 1280 and video.height == 720 and video.r_frame_rate == "30/1", "MP4 contains 720p 30 fps H.264 video")
			check(not audio.is_empty() and audio.codec_name == "aac", "MP4 contains AAC audio")
			if not video.is_empty() and not audio.is_empty():
				check(float(video.duration) >= 3.0 and absf(float(video.duration) - float(audio.duration)) < 0.1, "audio and video durations match")
				check(float(video.duration) < recording_wall_duration - 0.65, "recording excludes the paused interval")
				print("RECORDING DURATION ", video.duration, " STATUS ", scene.record_status.text)
		var decode := []
		code = OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-i", output, "-frames:v", "1", frame_path]), decode, true)
		check(code == 0, "first video frame decodes")
		if code == 0:
			var frame := Image.load_from_file(frame_path)
			var scene_difference := 0.0
			var overlay_difference := 0.0
			var samples := 0
			for y in range(20, 130, 10):
				for x in range(20, 450, 10):
					scene_difference += _color_difference(frame.get_pixel(x, y), reference.get_pixel(x, y))
					overlay_difference += _color_difference(frame.get_pixel(x, y), overlay.get_pixel(x, y))
					samples += 1
			print("FRAME DIFFERENCE scene=", scene_difference / samples, " overlay=", overlay_difference / samples)
			check(scene_difference / samples < 0.08 and overlay_difference / samples > 0.1, "video contains the 3D scene without either control overlay")
			code = OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-sseof", "-0.5", "-i", output, "-frames:v", "1", last_frame_path]), decode, true)
			check(code == 0, "last video frame decodes")
			if code == 0:
				var last_frame := Image.load_from_file(last_frame_path)
				var movement_difference := 0.0
				var movement_samples := 0
				for y in range(100, 700, 20):
					for x in range(20, 1260, 20):
						movement_difference += _color_difference(frame.get_pixel(x, y), last_frame.get_pixel(x, y))
						movement_samples += 1
				check(movement_difference / movement_samples > 0.02, "recording follows camera movement")
		code = OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-i", output, "-f", "f32le", "-ac", "2", "-ar", "44100", audio_path]), decode, true)
		check(code == 0, "recorded audio decodes")
		if code == 0:
			var bytes := FileAccess.get_file_as_bytes(audio_path)
			var music_rms := _rms(bytes, 0.3, 0.8)
			var ambient_rms := _rms(bytes, 1.5, 2.0)
			var muted_rms := _rms(bytes, 2.9, 3.3)
			print("AUDIO RMS music=", music_rms, " ambient=", ambient_rms, " muted=", muted_rms)
			check(music_rms > 0.001 and ambient_rms > 0.001 and muted_rms < 0.001, "recording captures independently controlled music and ocean sound")
	check(recorder.start(paused_output, scene.ocean.get_node("Camera")).is_empty(), "start recording for stop-while-paused test")
	while recorder.state == recorder.State.PREPARING:
		await process_frame
	await create_timer(0.3).timeout
	scene._toggle_preview_pause()
	scene.record_stop.pressed.emit()
	check(scene.preview_paused and root.disable_3d and recorder.state == recorder.State.FINALIZING, "stopping a paused recording keeps the preview paused")
	scene._toggle_preview_pause()
	check(not scene.preview_paused and not root.disable_3d, "preview can resume while the stopped recording finalizes")
	deadline = Time.get_ticks_msec() + 15000
	while recorder.state != recorder.State.IDLE and Time.get_ticks_msec() < deadline:
		await process_frame
	check(FileAccess.file_exists(paused_output) and recorder.state == recorder.State.IDLE, "stopping while paused saves the recording")
	scene.xylophone_controls.enabled.button_pressed = true
	scene.xylophone.drop_height = 4.0
	scene.cloud_controls._create()
	var emitter: Node = scene.cloud_controls.emitter()
	check(emitter.place_above_target().is_empty(), "place the recorded cloud above the instrument")
	scene.xylophone.focus_camera(-1, emitter.cloud)
	check(emitter.load_file(ProjectSettings.globalize_path("res://demo.mid")).is_empty(), "a standalone MIDI score loads for real-time recording")
	check(recorder.start(exit_output, scene.ocean.get_node("Camera")).is_empty(), "exit recording starts")
	deadline = Time.get_ticks_msec() + 15000
	while recorder.state == recorder.State.PREPARING and Time.get_ticks_msec() < deadline:
		await process_frame
	check(recorder.state == recorder.State.RECORDING, "exit recording is active before closing")
	scene.cloud_controls.midi_play.pressed.emit()
	var finish := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < finish:
		await process_frame
	scene._toggle_preview_pause()
	check(recorder.paused, "active recording pauses before closing")
	scene.queue_free()
	deadline = Time.get_ticks_msec() + 15000
	while is_instance_valid(scene) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(FileAccess.file_exists(exit_output), "closing the scene finalizes an active recording")
	check(root.disable_3d == original_3d_disabled and AudioServer.get_bus_effect_count(0) == original_effect_count, "closing restores viewport and audio effects")
	if FileAccess.file_exists(exit_output):
		var decoded := []
		var code := OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-i", exit_output, "-f", "f32le", "-ac", "2", "-ar", "44100", exit_audio_path]), decoded, true)
		check(code == 0, "recorded hail audio decodes")
		if code == 0:
			var bytes := FileAccess.get_file_as_bytes(exit_audio_path)
			var hail_rms := _rms(bytes, 0.8, 1.8)
			print("RECORDED HAIL RMS ", hail_rms)
			check(hail_rms > 0.001, "real-time video captures cloud-launched MIDI collision audio with music and ocean muted")
	for path in [output, frame_path, last_frame_path, audio_path, exit_output, exit_audio_path, paused_output]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	print("Recording integration: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)

func _color_difference(a: Color, b: Color) -> float:
	return (absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)) / 3.0

func _rms(bytes: PackedByteArray, from_seconds: float, to_seconds: float) -> float:
	var first := int(from_seconds * 44100.0) * 2
	var last := mini(int(to_seconds * 44100.0) * 2, bytes.size() / 4)
	if last <= first:
		return 0.0
	var sum := 0.0
	for i in range(first, last):
		var sample := bytes.decode_float(i * 4)
		sum += sample * sample
	return sqrt(sum / (last - first))
