extends SceneTree

var failures := 0
var status := ""


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var prefix := ProjectSettings.globalize_path("user://score-export-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var midi_path := prefix + ".mid"
	var take_path := prefix + ".json"
	var missing_path := prefix + "-missing.json"
	var wrong_note_path := prefix + "-wrong-note.json"
	var early_frame_path := prefix + "-early.png"
	var later_frame_path := prefix + "-later.png"
	var output := prefix + ".mp4"
	var file := FileAccess.open(midi_path, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([
		77, 84, 104, 100, 0, 0, 0, 6, 0, 1, 0, 2, 1, 224,
		77, 84, 114, 107, 0, 0, 0, 42,
		0, 255, 81, 3, 7, 161, 32,
		0, 144, 60, 100, 0, 153, 36, 100,
		131, 96, 145, 64, 100, 0, 145, 38, 100, 0, 153, 38, 100,
		131, 96, 144, 67, 100, 0, 153, 42, 100,
		131, 96, 255, 47, 0,
		77, 84, 114, 107, 0, 0, 0, 9,
		0, 144, 72, 100, 139, 32, 255, 47, 0,
	]))
	file.close()
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var fire_settings: Dictionary = scene.bonfire.settings_snapshot()
	fire_settings.enabled = true
	check(scene.bonfire.apply_settings(fire_settings).is_empty(), "enable fire for fixed-time export")
	check(scene.weather.set_preset("clear_day", 0.0).is_empty(), "enable weather for fixed-time export")
	scene.get_node("Clouds").apply_rain({"enabled": true, "intensity": 20.0, "clock": 0.0, "sound": true, "volume": 0.55})
	scene.get_node("WaterReceiver").set_volume(0.32)
	scene.ambient_volume_slider.value = 0.0
	scene.ocean.get_node("Water").map_size = 128
	scene.island_controls.enabled.button_pressed = false
	var instruments = scene.get_node("Instruments")
	var mallet = instruments.get_instrument("xylophone")
	check(mallet.set_enabled(true).is_empty(), "enable mallet")
	mallet.global_position = Vector3(-50, 15, 0)
	var created: Dictionary = instruments.create_instrument("drum_kit")
	check(not created.has("error"), "create drum kit")
	if created.has("error"):
		quit(1)
		return
	var kit = created.instrument
	kit.global_position = Vector3(50, 15, 0)
	var clouds = scene.get_node("Clouds")
	var conductor_index: int = clouds.create_cloud()
	var melody_index: int = clouds.create_cloud()
	var drum_index: int = clouds.create_cloud()
	var conductor = clouds.conductors[conductor_index]
	var melody = clouds.emitters[melody_index]
	var drums = clouds.emitters[drum_index]
	check(melody.set_target(mallet.instrument_id).is_empty() and melody.fit_above_instrument().is_empty(), "fit melody cloud")
	check(drums.set_target(kit.instrument_id).is_empty() and drums.fit_above_instrument().is_empty(), "fit drum cloud")
	var melody_id: String = clouds.configurations[melody_index].id
	var drum_id: String = clouds.configurations[drum_index].id
	check(conductor.set_enabled(true).is_empty() and conductor.load_file(midi_path).is_empty(), "configure conductor")
	check(conductor.set_route(melody_id, [0, 1], [0], true, -50).is_empty(), "configure melody route and offset")
	check(conductor.set_route(drum_id, [9], [0], true).is_empty() and conductor.set_loop(false).is_empty(), "configure the drum route for one score pass")
	var figurine: Dictionary = clouds.FIGURINE_DEFAULTS.duplicate()
	figurine.asset = "buddha_conductor"
	check(clouds.set_figurine(conductor_index, figurine).is_empty(), "add textured conductor figurine for offline restoration")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.set_process(false)
	camera.set_process_input(false)
	camera.global_position = Vector3(0, 40, 100)
	camera.look_at(Vector3(0, 15, 0), Vector3.UP)
	var camera_origin := camera.global_position
	if "--loops-only" in OS.get_cmdline_user_args():
		scene.offline_export.status_changed.connect(func(message): status = message)
		await _capture_loops(scene, conductor, camera, prefix)
		check(DirAccess.remove_absolute(midi_path) == OK, "remove loop test MIDI")
		scene.queue_free()
		quit(1 if failures else 0)
		return
	if "--emergence-only" in OS.get_cmdline_user_args():
		scene.offline_export.status_changed.connect(func(message): status = message)
		await _capture_emergence(scene, conductor, camera, prefix)
		await _capture_edge_cases(scene, conductor, camera, prefix)
		check(DirAccess.remove_absolute(midi_path) == OK, "remove emergence test MIDI")
		scene.queue_free()
		quit(1 if failures else 0)
		return
	check(conductor.set_mix_gain(-3.0).is_empty() and conductor.set_mix_gain(6.0, kit.instrument_id).is_empty(),
		"configure the ensemble mix before capture")
	check(scene.take_capture.start(take_path, scene).is_empty(), "capture initial scene")
	check(not conductor.set_mix_gain(0.0).is_empty(), "capture protects the saved ensemble mix before playback starts")
	for index in 12:
		camera.global_position.x = camera_origin.x + float(index) * 0.1
		camera.look_at(Vector3(0, 15, 0), Vector3.UP)
		await physics_frame
		await process_frame
	check(conductor.play().is_empty(), "start the conductor during take capture")
	var capture_deadline := Time.get_ticks_msec() + 30000
	var maximum_clock_error := 0.0
	while conductor.active and Time.get_ticks_msec() < capture_deadline:
		maximum_clock_error = maxf(maximum_clock_error, absf(scene.take_capture.score_time - float(scene.take_capture.score_camera.start) - conductor.members[0].clock - conductor.lead_time))
		camera.global_position.x = camera_origin.x + 2.0 + (conductor.members[0].clock + conductor.lead_time) * 3.0
		camera.look_at(Vector3(0, 15, 0), Vector3.UP)
		camera.fov = 70.0 + (conductor.members[0].clock + conductor.lead_time) * 3.0
		await process_frame
		OS.delay_msec(30)
	check(not conductor.active and Time.get_ticks_msec() < capture_deadline, "capture completes the score under preview load")
	check(maximum_clock_error <= 1.0 / 60.0 + 0.0001, "camera timeline tracks the conductor clock despite preview load")
	var end_of_score_time: float = scene.take_capture.score_time
	for index in 12:
		camera.global_position.x += 0.2
		camera.look_at(Vector3(0, 15, 0), Vector3.UP)
		await physics_frame
		await process_frame
	scene.take_capture.stop()
	conductor.stop()
	check(FileAccess.file_exists(take_path), "save take")
	var take = preload("res://take_file.gd").new()
	var load_error: String = take.load_take(take_path, scene)
	check(load_error.is_empty(), "load captured take: " + load_error)
	if not load_error.is_empty() or not take.data.has("score_camera"):
		quit(1)
		return
	scene._select_take(take_path)
	check(scene.score_render.button_pressed, "selecting a timed conductor take defaults to fixed-step rendering")
	scene.offline_options.hide()
	check(take.data.has("score_camera") and take.data.score_camera.start != null and float(take.data.score_camera.start) > 0.0, "capture records the conductor start after the camera lead-in")
	check(take.data.settings.clouds[conductor_index].figurine == figurine, "take preserves the selected conductor figurine for deterministic export")
	var saved_mix: Dictionary = take.data.settings.clouds[conductor_index].conductor
	check(take.data.settings.cloud_rain.sound and take.data.settings.cloud_rain.volume == 0.55,
		"the take saves rain ambience for deterministic rendering")
	check(is_equal_approx(take.data.settings.playback.hail_water_volume, 0.32),
		"the score take preserves the global water splash volume")
	check(saved_mix.master_gain_db == -3.0 and saved_mix.instrument_gains_db[kit.instrument_id] == 6.0,
		"take preserves the master and drum trim for deterministic export")
	check(take.data.score_camera.issue.is_empty() and take.data.score_camera.samples.size() > 5 and take.score_camera_error().is_empty(), "capture records an unambiguous moving-camera score track")
	var captured_track: Dictionary = take.data.score_camera
	var camera_frames: Array = captured_track.samples
	check(float(camera_frames[-1].time) > end_of_score_time + 0.1, "capture retains camera movement after score completion")
	var turn := Quaternion(Vector3.UP, PI / 2.0)
	var synthetic_track := {"conductor_id": captured_track.conductor_id, "start": 0.0, "issue": "", "samples": [
		{"time": 0.0, "position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "fov": 40.0},
		{"time": 1.0, "position": [10.0, 0.0, 0.0], "rotation": [turn.x, turn.y, turn.z, turn.w], "fov": 60.0},
	]}
	take.data.score_camera = synthetic_track
	take.apply_score_camera(0.5, camera)
	var expected_rotation := Quaternion(Vector3.UP, PI / 4.0)
	check(absf(camera.global_position.x - 5.0) < 0.0001 and absf(camera.fov - 50.0) < 0.0001 and absf(camera.global_basis.get_rotation_quaternion().dot(expected_rotation)) > 0.9999, "score camera interpolates position, rotation and field of view")
	take.data.score_camera = captured_track
	take.score_camera_cursor = 0
	if camera_frames.size() > 1:
		var before: Dictionary = camera_frames[0]
		var after: Dictionary = camera_frames[-1]
		var middle := (float(before.time) + float(after.time)) / 2.0
		take.apply_score_camera(middle, camera)
		var between := false
		for i in range(camera_frames.size() - 1):
			var a: Dictionary = camera_frames[i]
			var b: Dictionary = camera_frames[i + 1]
			if float(a.time) <= middle and float(b.time) >= middle:
				var weight := (middle - float(a.time)) / (float(b.time) - float(a.time))
				between = absf(camera.global_position.x - lerpf(float(a.position[0]), float(b.position[0]), weight)) < 0.0001
				break
		check(between, "score camera positions interpolate on the simulation timeline")
	var invalid_track: Dictionary = captured_track.duplicate(true)
	invalid_track.samples[0].rotation = [0, 0, 0, 0]
	check(not take._validate_score_camera(invalid_track, take.data.settings).is_empty(), "invalid score camera rotations are rejected")
	invalid_track = captured_track.duplicate(true)
	invalid_track.start = null
	take.data.score_camera = invalid_track
	check(take.score_camera_error().contains("did not play"), "camera motion without a conductor start is rejected")
	take.data.erase("score_camera")
	check(take.score_camera_error().contains("older take"), "legacy camera motion is not silently discarded")
	var no_score_path := prefix + "-no-score.json"
	var no_score: Dictionary = take.data.duplicate(true)
	no_score.erase("score_emergence")
	file = FileAccess.open(no_score_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(no_score))
	file.close()
	scene._select_take(no_score_path)
	check(not scene.score_render.button_pressed, "a take without score timing defaults to faithful replay even after selecting a conductor take")
	scene.offline_options.hide()
	check(DirAccess.remove_absolute(no_score_path) == OK, "remove take without score timing")
	var legacy = preload("res://take_file.gd").new()
	legacy.data = {"samples": [take.data.samples[0], take.data.samples[0].duplicate(true)]}
	check(legacy.score_camera_error().is_empty(), "legacy static-camera takes remain usable")
	take.data.score_camera = captured_track
	var missing: Dictionary = take.data.duplicate(true)
	missing.settings.clouds[conductor_index].conductor.file = prefix + "-absent.mid"
	file = FileAccess.open(missing_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(missing))
	file.close()
	check(DirAccess.remove_absolute(take.audio_path) == OK, "remove captured WAV for score-mode test")
	check(not preload("res://take_file.gd").new().load_take(take_path, scene).is_empty(), "live replay still requires its WAV")
	check(preload("res://take_file.gd").new().load_take(take_path, scene, false).is_empty(), "score mode does not require the live WAV")
	var exporter = scene.offline_export
	exporter.status_changed.connect(func(message): status = message)
	scene.general_settings.values.pause_export = true
	scene.preview_paused = true
	var error: String = exporter.start(take_path, output, 320, 240, 30, scene, false, true)
	check(error.is_empty(), "start paused score export: " + error)
	if exporter.active:
		var deadline := Time.get_ticks_msec() + 30000
		while not FileAccess.file_exists(exporter.job.progress) and Time.get_ticks_msec() < deadline:
			await process_frame
		check(exporter.active and FileAccess.get_file_as_string(exporter.job.progress).contains("paused"), "score export waits while paused")
		exporter.cancel()
		await _wait(exporter)
		check(status.contains("cancelled") and not FileAccess.file_exists(output), "cancel paused score export without publishing")
	scene.preview_paused = false
	file = FileAccess.open(output, FileAccess.WRITE)
	file.store_string("existing output")
	file.close()
	error = exporter.start(missing_path, output, 320, 240, 30, scene, false, true)
	check(error.is_empty(), "start score export with missing MIDI")
	if exporter.active:
		await _wait(exporter)
		check(status.begins_with("Offline export failed:") and FileAccess.get_file_as_string(output) == "existing output", "missing MIDI is reported without replacing existing output")
	error = exporter.start(take_path, output, 320, 240, 30, scene, true, true)
	check(error.is_empty(), "start deterministic score export: " + error)
	var debug_path: String = exporter.job.get("debug_log", "")
	var watchdog_path: String = exporter.job.get("watchdog_log", "")
	if exporter.active:
		var deadline := Time.get_ticks_msec() + 120000
		while exporter.active and (not FileAccess.file_exists(exporter.job.progress) or not FileAccess.get_file_as_string(exporter.job.progress).begins_with("Rendering score:")) and Time.get_ticks_msec() < deadline:
			await process_frame
		if exporter.active and Time.get_ticks_msec() < deadline:
			check(exporter.set_paused(true).is_empty(), "request score render pause")
			while exporter.active and not FileAccess.get_file_as_string(exporter.job.progress).contains("paused") and Time.get_ticks_msec() < deadline:
				await process_frame
			check(exporter.active and exporter.paused, "score render reaches pause boundary")
			await create_timer(0.5).timeout
			check(FileAccess.get_file_as_string(output) == "existing output", "paused render does not publish an MP4")
			check(exporter.set_paused(false).is_empty(), "resume score render")
		else:
			check(false, "score render begins before timeout")
		await _wait(exporter)
		check(status.begins_with("Saved ") and FileAccess.file_exists(output), "complete deterministic score export: " + status)
		var report: Dictionary = {}
		for line in FileAccess.get_file_as_string(debug_path).split("\n", false):
			var entry: Variant = JSON.parse_string(line)
			if entry is Dictionary and entry.get("event") == "score_renderer_finished":
				report = entry.get("score", {})
		var events: Array = report.get("impacts", [])
		var rendered_camera: Array = report.get("camera", [])
		check(rendered_camera.size() > 2 and absf(float(rendered_camera[0].position[0]) - float(rendered_camera[-1].position[0])) > 1.0, "deterministic render actually moves the camera")
		if rendered_camera.size() > 2:
			var first_clock: Dictionary = rendered_camera[0]
			var last_clock: Dictionary = rendered_camera[-1]
			var simulated := float(last_clock.time) - float(first_clock.time)
			for key in ["fire_clock", "weather_clock", "rain_clock"]:
				check(absf(float(last_clock[key]) - float(first_clock[key]) - simulated) <= 2.0 / 60.0, key + " advances at video speed despite render load and pause")
		if not rendered_camera.is_empty() and not events.is_empty():
			check(absf(float(report.score_start_frame - report.start_frame) / 60.0 - float(captured_track.start)) <= 1.0 / 60.0 + 0.0001, "render preserves the captured camera lead-in")
			check(absf(float(rendered_camera[0].fov) - float(rendered_camera[-1].fov)) > 1.0 and rendered_camera[0].rotation != rendered_camera[-1].rotation, "render follows captured camera rotation and field of view")
			var score_end_index := clampi(int(report.score_end_frame - report.start_frame), 0, rendered_camera.size() - 1)
			check(absf(float(rendered_camera[-1].position[0]) - float(rendered_camera[score_end_index].position[0])) > 1.0, "render retains camera movement after the score ends")
			var elapsed := float(report.score_start_frame - report.start_frame) / 60.0 + float(report.score_lead) + float(events[0].actual)
			var frame_index := clampi(roundi(elapsed * 60.0), 0, rendered_camera.size() - 1)
			var point: Dictionary = rendered_camera[frame_index]
			var source_time: float = point.time + minf(float(captured_track.start), 0.0)
			var expected_x: float = camera_frames[-1].position[0]
			for i in range(camera_frames.size() - 1):
				var a: Dictionary = camera_frames[i]
				var b: Dictionary = camera_frames[i + 1]
				if source_time <= float(b.time):
					var weight := clampf((source_time - float(a.time)) / (float(b.time) - float(a.time)), 0.0, 1.0)
					expected_x = lerpf(float(a.position[0]), float(b.position[0]), weight)
					break
			check(absf(expected_x - float(point.position[0])) < 0.0001, "camera pose at an impact matches independently interpolated score capture")
		var melody_events := []
		var drum_events := []
		for event in events:
			if event.cloud_id == melody_id:
				melody_events.append(event)
			elif event.cloud_id == drum_id:
				drum_events.append(event)
		check(melody_events.size() == 4 and drum_events.size() == 3, "one pass delivers every routed note")
		if melody_events.size() == 4 and drum_events.size() == 3:
			check(absf(float(melody_events[-1].expected) - float(melody_events[0].expected) - 1.0) < 0.0001, "MIDI score spans one simulated second")
			check(absf(float(melody_events[-1].actual) - float(melody_events[0].actual) - 1.0) <= 2.0 / 60.0, "physical impacts retain score tempo")
			check(absf(float(melody_events[0].expected) - float(drum_events[0].expected) + 0.05) < 0.0001, "route offset is applied to score events")
			check(absf(float(melody_events[0].actual) - float(drum_events[0].actual) + 0.05) <= 2.0 / 60.0, "physical impacts honor the route offset")
		var args := PackedStringArray(["-v", "info", "-i", output, "-af", "volumedetect", "-f", "null", "-"])
		var program := "ffmpeg"
		if OS.has_environment("FLATPAK_ID"):
			program = "/usr/bin/flatpak-spawn"
			args = PackedStringArray(["--host", "ffmpeg"]) + args
		var audio := []
		var code := OS.execute(program, args, audio, true)
		var audio_report := "\n".join(audio)
		var peak := audio_report.get_slice("max_volume: ", 1).get_slice(" dB", 0)
		check(code == 0 and peak.is_valid_float() and float(peak) > -60.0, "rendered MP4 contains audible instrument audio")
		if report.has("score_lead") and float(report.score_lead) > 0.5:
			var start_seconds := float(report.score_start_frame - report.start_frame) / 60.0 + 0.25
			var rain_args := PackedStringArray(["-v", "info", "-ss", str(start_seconds), "-i", output, "-t", "0.20", "-af", "volumedetect", "-f", "null", "-"])
			if OS.has_environment("FLATPAK_ID"):
				rain_args = PackedStringArray(["--host", "ffmpeg"]) + rain_args
			var rain_output := []
			var rain_code := OS.execute(program, rain_args, rain_output, true)
			var rain_peak := "\n".join(rain_output).get_slice("max_volume: ", 1).get_slice(" dB", 0)
			check(rain_code == 0 and rain_peak.is_valid_float() and float(rain_peak) > -60.0,
				"deterministic MP4 includes rain ambience before the first instrument impact")
		check(_extract_frame(output, early_frame_path, 0.0) and _extract_frame(output, later_frame_path, float(camera_frames[-1].time)), "decode frames from the rendered MP4")
		if FileAccess.file_exists(early_frame_path) and FileAccess.file_exists(later_frame_path):
			var first := Image.load_from_file(early_frame_path)
			var last := Image.load_from_file(later_frame_path)
			check(first != null and last != null and first.get_data() != last.get_data(), "encoded video contains changing frames during camera movement")
	var wrong_note: Dictionary = take.data.duplicate(true)
	var map: Dictionary = wrong_note.settings.clouds[melody_index].midi.launch_map
	check(map.has("60") and map.has("61"), "test launch map has adjacent mallet notes")
	if map.has("60") and map.has("61") and FileAccess.file_exists(output):
		map["60"] = map["61"].duplicate()
		file = FileAccess.open(wrong_note_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(wrong_note))
		file.close()
		var existing_size := FileAccess.open(output, FileAccess.READ).get_length()
		error = exporter.start(wrong_note_path, output, 320, 240, 30, scene, false, true)
		check(error.is_empty(), "start export with an incorrect launch map: " + error)
		if exporter.active:
			await _wait(exporter)
			check(status.contains("wrong pitches") and FileAccess.open(output, FileAccess.READ).get_length() == existing_size, "wrong physical pitches fail without replacing the existing MP4")
	await _capture_loops(scene, conductor, camera, prefix)
	await _capture_emergence(scene, conductor, camera, prefix)
	await _capture_edge_cases(scene, conductor, camera, prefix)
	for path in [midi_path, take_path, missing_path, wrong_note_path, output, debug_path, watchdog_path, early_frame_path, later_frame_path]:
		if not path.is_empty() and FileAccess.file_exists(path):
			check(DirAccess.remove_absolute(path) == OK, "remove test file " + path)
	scene.queue_free()
	quit(1 if failures else 0)


func _wait(exporter: Node) -> void:
	var deadline := Time.get_ticks_msec() + 180000
	while exporter.active and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not exporter.active, "score export finished before timeout")
	if exporter.active:
		exporter.cancel()


func _extract_frame(input: String, output: String, time: float) -> bool:
	var args := PackedStringArray(["-v", "error", "-ss", str(time), "-i", input, "-frames:v", "1", "-y", output])
	var program := "ffmpeg"
	if OS.has_environment("FLATPAK_ID"):
		program = "/usr/bin/flatpak-spawn"
		args = PackedStringArray(["--host", "ffmpeg"]) + args
	var messages := []
	return OS.execute(program, args, messages, true) == 0 and FileAccess.file_exists(output)


func _capture_loops(scene: Node, conductor: Node, camera: Camera3D, prefix: String) -> void:
	var stage = preload("res://ensemble_stage.gd")
	var take_file = preload("res://take_file.gd")
	var path := prefix + "-loop.json"
	var legacy_path := prefix + "-loop-legacy.json"
	var output := prefix + "-loop.mp4"
	var group: Array = stage.members(scene, conductor, true).items
	for item in group:
		item.instrument.emergence.duration = 0.2
	check(stage.move_ensemble(scene, conductor, true).is_empty(), "prepare loop ensemble")
	var deadline := Time.get_ticks_msec() + 30000
	while group.any(func(item): return item.instrument.emergence.is_active()) and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(conductor.set_loop(true).is_empty() and scene.take_capture.start(path, scene).is_empty(), "capture a looping conductor")
	for index in 3:
		await physics_frame
		await process_frame
	check(conductor.play().is_empty(), "start looping MIDI during capture")
	var members: Array = conductor.members.duplicate()
	var melody = members[0]
	var cutoff: float = 2.0 * conductor.duration + melody.performance_notes[0].time - melody.flight_time + 0.15
	var origin := camera.global_position
	var lowered := false
	deadline = Time.get_ticks_msec() + 30000
	while conductor.active and members[0].clock < cutoff and Time.get_ticks_msec() < deadline:
		camera.global_position.x = origin.x + scene.take_capture.score_time * 2.0
		if not lowered and members[0].clock >= conductor.duration - 0.1:
			for item in group:
				item.instrument.emergence.duration = 0.4
			check(stage.move_ensemble(scene, conductor, false).is_empty(), "lower the ensemble across a loop boundary")
			lowered = true
		await process_frame
		OS.delay_msec(30)
	check(lowered and conductor.active and Time.get_ticks_msec() < deadline, "capture crosses a loop boundary under preview load")
	var launched := {}
	var partial := false
	var clouds = scene.get_node("Clouds")
	for member in members:
		var id: String = clouds.configurations[clouds.emitters.find(member)].id
		launched[id] = member.played + member.missed + member.pending.size()
		partial = partial or launched[id] % member.performance_notes.size() != 0
	check(partial, "captured launch interval includes a partial final cycle")
	scene.take_capture.stop()
	conductor.stop()
	var take = take_file.new()
	var error: String = take.load_take(path, scene)
	check(error.is_empty(), "load looping take: " + error)
	if error.is_empty():
		check(take.data.score_camera.issue.is_empty() and take.score_camera_error().is_empty(), "looping no longer invalidates camera synchronization")
		var legacy_data: Dictionary = take.data.duplicate(true)
		legacy_data.score_camera.issue = "The conductor looped during capture; record one score pass with looping disabled."
		var file := FileAccess.open(legacy_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(legacy_data))
		file.close()
		var legacy_take = take_file.new()
		check(legacy_take.load_take(legacy_path, scene, false).is_empty() and legacy_take.score_camera_error().is_empty(), "legacy loop-only warning is recoverable")
		legacy_take.data.score_camera.issue = "The camera moved while the conductor was paused."
		check(not legacy_take.score_camera_error().is_empty(), "other camera synchronization errors remain rejected")
		legacy_take.data.score_camera.issue = legacy_data.score_camera.issue
		var index: int = clouds.conductors.find(conductor)
		legacy_take.data.settings.clouds[index].conductor.loop = false
		check(not legacy_take.score_camera_error().is_empty(), "loop warning cannot bypass a non-looping scene")
		check(DirAccess.remove_absolute(take.audio_path) == OK, "loop render does not depend on the captured WAV")
		var exporter = scene.offline_export
		error = exporter.start(legacy_path, output, 320, 240, 30, scene, true, true)
		check(error.is_empty(), "start deterministic loop render from existing warned take: " + error)
		var debug: String = exporter.job.get("debug_log", "")
		var watchdog: String = exporter.job.get("watchdog_log", "")
		if exporter.active:
			await _wait(exporter)
			check(status.begins_with("Saved ") and FileAccess.file_exists(output), "deterministic loop movie succeeds: " + status)
			var report: Dictionary = {}
			for line in FileAccess.get_file_as_string(debug).split("\n", false):
				var entry: Variant = JSON.parse_string(line)
				if entry is Dictionary and entry.get("event") == "score_renderer_finished":
					report = entry.get("score", {})
			check(report.get("looped", false), "renderer actually uses looped playback")
			for id in launched:
				var musician: Dictionary = report.get("musicians", {}).get(id, {})
				check(musician.get("count", -1) == launched[id] and musician.get("expected_count", -1) == launched[id], "render matches the live count of launched notes across cycles")
			var frames: Array = report.get("camera", [])
			var boundary: float = take.data.score_camera.start + report.get("score_lead", 0.0) + conductor.duration
			var before := clampi(floori((boundary - 0.02) * 60.0), 0, frames.size() - 1)
			var after := clampi(ceili((boundary + 0.02) * 60.0), 0, frames.size() - 1)
			if not frames.is_empty():
				check(absf(frames[after].position[0] - frames[before].position[0]) < 0.2, "camera does not reset at the loop boundary")
				for item in group:
					var id: String = item.instrument.instrument_id
					check(frames[before].instruments[id].y > frames[after].instruments[id].y, "emergence continues through the loop boundary")
				var elapsed: float = frames[-1].time - frames[0].time
				for key in ["fire_clock", "weather_clock", "rain_clock"]:
					check(absf(frames[-1][key] - frames[0][key] - elapsed) <= 2.0 / 60.0, "loop render keeps " + key + " at video speed")
			else:
				check(false, "loop render provides timing diagnostics")
		for owned in [output, debug, watchdog, take.audio_path]:
			if not owned.is_empty() and FileAccess.file_exists(owned):
				check(DirAccess.remove_absolute(owned) == OK, "remove loop render file")
	check(stage.move_ensemble(scene, conductor, true).is_empty(), "restore ensemble after loop capture")
	deadline = Time.get_ticks_msec() + 30000
	while group.any(func(item): return item.instrument.emergence.is_active()) and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(conductor.set_loop(false).is_empty(), "restore single-pass conductor")
	for owned in [path, legacy_path]:
		if FileAccess.file_exists(owned):
			check(DirAccess.remove_absolute(owned) == OK, "remove loop take")


func _capture_emergence(scene: Node, conductor: Node, camera: Camera3D, prefix: String) -> void:
	var stage = preload("res://ensemble_stage.gd")
	var take_file = preload("res://take_file.gd")
	var midi_path := prefix + "-motion.mid"
	var path := prefix + "-motion.json"
	var output := prefix + "-motion.mp4"
	var file := FileAccess.open(midi_path, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([
		77, 84, 104, 100, 0, 0, 0, 6, 0, 1, 0, 2, 1, 224,
		77, 84, 114, 107, 0, 0, 0, 51,
		0, 255, 81, 3, 7, 161, 32,
		0, 144, 60, 100, 0, 153, 36, 100,
		131, 96, 145, 64, 100, 0, 145, 38, 100, 0, 153, 38, 100,
		144, 112, 144, 65, 100, 0, 153, 42, 100,
		133, 80, 144, 67, 100, 0, 153, 42, 100,
		131, 96, 255, 47, 0,
		77, 84, 114, 107, 0, 0, 0, 9,
		0, 144, 72, 100, 139, 32, 255, 47, 0,
	]))
	file.close()
	var original_midi: String = conductor.path
	var members: Array = stage.members(scene, conductor, true).items
	for item in members:
		item.instrument.emergence.duration = 0.2
	if members.any(func(item): return not item.instrument.emergence.is_at_surface_target()):
		check(stage.move_ensemble(scene, conductor, true).is_empty(), "prepare surfaced ensemble for live movement")
	var deadline := Time.get_ticks_msec() + 30000
	while members.any(func(item): return item.instrument.emergence.is_active()) and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(not members.any(func(item): return item.instrument.emergence.is_active()), "initial rise completes")
	check(conductor.load_file(midi_path).is_empty(), "load motion score")
	for item in members:
		item.instrument.emergence.duration = 2.0
		for musician in item.musicians:
			check(musician.set_aimed_trajectories(true).is_empty(), "enable angled hail for moving-instrument regression")
			var index: int = scene.get_node("Clouds").emitters.find(musician)
			var pose: Transform3D = musician.cloud.global_transform
			pose.origin.x += 10.0
			scene.get_node("Clouds").place_cloud(index, pose.origin, pose.basis)
	var cloud_poses: Array = scene.get_node("Clouds").settings_snapshot()
	check(scene.take_capture.start(path, scene).is_empty() and conductor.play().is_empty(), "capture live ensemble motion")
	check(not stage.guard(scene, conductor).is_empty() and stage.guard(scene, conductor, true).is_empty(), "arrangement remains blocked but live emergence is allowed")
	scene.take_capture.paused = true
	check(not stage.move_ensemble(scene, conductor, false).is_empty(), "paused capture blocks unrecorded group motion")
	scene.take_capture.paused = false
	var ui = scene.cloud_controls
	ui._select(scene.get_node("Clouds").conductors.find(conductor))
	await process_frame
	check(not ui.conductor_lower.disabled and not ui.conductor_rise.disabled, "live capture enables ensemble height controls")
	ui.conductor_lower.pressed.emit()
	check(members.all(func(item): return item.instrument.emergence.is_active()), "one UI action lowers the ensemble while MIDI and capture continue")
	var raised := false
	var returned := false
	deadline = Time.get_ticks_msec() + 30000
	while conductor.active and Time.get_ticks_msec() < deadline:
		if not raised and conductor.members[0].clock >= 2.5:
			for item in members:
				item.instrument.emergence.duration = 0.2
				item.instrument.emergence.clearance += 2.0
			check(stage.move_ensemble(scene, conductor, true).is_empty(), "raise the ensemble during playback")
			raised = true
		if raised and not returned and conductor.members[0].clock >= 3.0:
			for item in members:
				item.instrument.emergence.clearance -= 2.0
			check(stage.move_ensemble(scene, conductor, true).is_empty(), "restore calibrated heights before the final notes")
			returned = true
		await physics_frame
		await process_frame
	check(raised and not conductor.active and Time.get_ticks_msec() < deadline, "moving ensemble finishes uninterrupted")
	scene.take_capture.stop()
	check(scene.take_capture.emergence_connections.is_empty(), "capture disconnects emergence listeners")
	var take = take_file.new()
	var error: String = take.load_take(path, scene)
	check(error.is_empty(), "load captured motion: " + error)
	if error.is_empty():
		var events: Array = take.data.score_emergence
		check(events.size() == members.size() * 3 and events[0].emergence.state == "lowering" and events[-1].emergence.state == "rising", "capture records each group command on score time")
		check(take.data.impact_events.any(func(event): return event.type == "water"), "faithful take includes actual water impacts")
		var legacy_path := prefix + "-motion-legacy.json"
		var legacy_data: Dictionary = take.data.duplicate(true)
		legacy_data.erase("score_emergence")
		file = FileAccess.open(legacy_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(legacy_data))
		file.close()
		check(take_file.new().load_take(legacy_path, scene).is_empty(), "legacy takes without emergence commands still load")
		check(DirAccess.remove_absolute(legacy_path) == OK, "remove legacy motion take")
		for index in cloud_poses.size():
			for key in ["position", "rotation", "size"]:
				check(scene.get_node("Clouds").configurations[index][key] == cloud_poses[index][key], "live movement leaves cloud geometry fixed")
		var invalid := events.duplicate(true)
		invalid[0].instrument_id = "missing"
		check(not take_file.validate_score_emergence(invalid, take.data.settings, take.data.score_camera).is_empty(), "unknown motion instrument is rejected")
		invalid = events.duplicate(true)
		invalid[0].emergence.elapsed = INF
		check(not take_file.validate_score_emergence(invalid, take.data.settings, take.data.score_camera).is_empty(), "nonfinite emergence progress is rejected")
		invalid = events.duplicate(true)
		invalid[-1].time = -1.0
		check(not take_file.validate_score_emergence(invalid, take.data.settings, take.data.score_camera).is_empty(), "unordered motion time is rejected")
		var exporter = scene.offline_export
		error = exporter.start(path, output, 320, 240, 30, scene, true, true)
		check(error.is_empty(), "start deterministic emergence render: " + error)
		var debug: String = exporter.job.get("debug_log", "")
		var watchdog: String = exporter.job.get("watchdog_log", "")
		if exporter.active:
			await _wait(exporter)
			check(status.begins_with("Saved ") and FileAccess.file_exists(output), "deterministic emergence movie succeeds: " + status)
			var report: Dictionary = {}
			for line in FileAccess.get_file_as_string(debug).split("\n", false):
				var entry: Variant = JSON.parse_string(line)
				if entry is Dictionary and entry.get("event") == "score_renderer_finished":
					report = entry.get("score", {})
			var splashes := 0
			for musician in report.get("musicians", {}).values():
				splashes += int(musician.water_impacts)
			check(splashes > 0, "render produces real hail-to-water collisions")
			var frames: Array = report.get("camera", [])
			for item in members:
				var id: String = item.instrument.instrument_id
				var heights: Array = []
				for frame in frames:
					if frame.get("instruments", {}).has(id):
						heights.append(float(frame.instruments[id].y))
				check(not heights.is_empty() and heights.max() - heights.min() > 5.0, "render actually raises/lowers each instrument")
			var wrong_path := prefix + "-motion-wrong.json"
			var wrong_data: Dictionary = take.data.duplicate(true)
			for cloud in wrong_data.settings.clouds:
				if cloud.midi.launch_map.has("67") and cloud.midi.launch_map.has("68"):
					cloud.midi.launch_map["67"] = cloud.midi.launch_map["68"].duplicate()
			file = FileAccess.open(wrong_path, FileAccess.WRITE)
			file.store_string(JSON.stringify(wrong_data))
			file.close()
			if FileAccess.file_exists(output):
				var existing_size := FileAccess.open(output, FileAccess.READ).get_length()
				error = exporter.start(wrong_path, output, 320, 240, 30, scene, false, true)
				check(error.is_empty(), "start wrong-pitch emergence render")
				if exporter.active:
					await _wait(exporter)
					check(status.contains("wrong pitches") and FileAccess.open(output, FileAccess.READ).get_length() == existing_size, "captured water misses do not excuse unrelated wrong pitches")
				for log_path in [exporter.job.get("debug_log", ""), exporter.job.get("watchdog_log", "")]:
					if not log_path.is_empty() and FileAccess.file_exists(log_path):
						check(DirAccess.remove_absolute(log_path) == OK, "remove rejected motion render log")
			check(DirAccess.remove_absolute(wrong_path) == OK, "remove wrong-pitch motion take")
		for owned in [output, debug, watchdog, take.audio_path]:
			if not owned.is_empty() and FileAccess.file_exists(owned):
				check(DirAccess.remove_absolute(owned) == OK, "remove motion render file")
	check(conductor.load_file(original_midi).is_empty(), "restore original MIDI after motion test")
	for owned in [path, midi_path]:
		if FileAccess.file_exists(owned):
			check(DirAccess.remove_absolute(owned) == OK, "remove motion capture file")


func _capture_edge_cases(scene: Node, conductor: Node, camera: Camera3D, prefix: String) -> void:
	var mid_path := prefix + "-mid.json"
	var mid_output := prefix + "-mid.mp4"
	check(conductor.set_loop(true).is_empty() and conductor.play().is_empty(), "start a looping score before mid-score capture")
	var deadline := Time.get_ticks_msec() + 30000
	while conductor.active and conductor.members[0].clock < 0.1 and Time.get_ticks_msec() < deadline:
		await process_frame
	if not conductor.active or Time.get_ticks_msec() >= deadline:
		check(false, "reach the middle of the score before capture")
		conductor.stop()
		return
	var stage = preload("res://ensemble_stage.gd")
	var moving: Array = stage.members(scene, conductor, true).items
	for item in moving:
		item.instrument.emergence.duration = 0.4
	check(stage.move_ensemble(scene, conductor, false).is_empty(), "start live lowering before mid-score capture")
	await physics_frame
	await process_frame
	check(scene.take_capture.start(mid_path, scene).is_empty(), "start capture in the middle of a score")
	for index in 12:
		camera.global_position.x += 0.2
		await physics_frame
		await process_frame
	scene.take_capture.stop()
	conductor.stop()
	var mid_take = preload("res://take_file.gd").new()
	var error: String = mid_take.load_take(mid_path, scene)
	check(error.is_empty(), "load mid-score take: " + error)
	if error.is_empty():
		check(mid_take.data.score_emergence.size() == moving.size() and mid_take.data.score_emergence[0].emergence.elapsed > 0.0, "mid-motion capture preserves existing emergence progress")
		check(float(mid_take.data.score_camera.start) < 0.0 and mid_take.score_camera_error().is_empty(), "mid-score capture records its negative score start")
		var first_x: float = mid_take.data.score_camera.samples[0].position[0]
		mid_take.apply_score_camera(-1.0, camera)
		check(absf(camera.global_position.x - first_x) < 0.0001, "mid-score replay holds the first captured camera before capture begins")
		var exporter = scene.offline_export
		error = exporter.start(mid_path, mid_output, 320, 240, 30, scene, true, true)
		check(error.is_empty(), "start mid-score camera export: " + error)
		var debug: String = exporter.job.get("debug_log", "")
		var watchdog: String = exporter.job.get("watchdog_log", "")
		if exporter.active:
			await _wait(exporter)
			check(status.begins_with("Saved ") and FileAccess.file_exists(mid_output), "mid-score camera export succeeds: " + status)
			var report: Dictionary = {}
			for line in FileAccess.get_file_as_string(debug).split("\n", false):
				var entry: Variant = JSON.parse_string(line)
				if entry is Dictionary and entry.get("event") == "score_renderer_finished":
					report = entry.get("score", {})
			var frames: Array = report.get("camera", [])
			if not frames.is_empty():
				var held_index := clampi(floori((-float(mid_take.data.score_camera.start) - 0.1) * 60.0), 0, frames.size() - 1)
				check(report.score_start_frame == report.start_frame and absf(float(frames[held_index].position[0]) - first_x) < 0.0001, "full score starts immediately while the mid-score camera remains held")
				check(absf(float(frames[-1].position[0]) - first_x) > 1.0, "mid-score camera movement resumes at its captured score time")
			else:
				check(false, "mid-score export records camera diagnostics")
		for path in [mid_output, debug, watchdog]:
			if not path.is_empty() and FileAccess.file_exists(path):
				check(DirAccess.remove_absolute(path) == OK, "remove mid-score export file")
		if FileAccess.file_exists(mid_take.audio_path):
			check(DirAccess.remove_absolute(mid_take.audio_path) == OK, "remove mid-score test audio")
	var pause_path := prefix + "-pause.json"
	for item in moving:
		item.instrument.emergence.duration = 0.2
	check(stage.move_ensemble(scene, conductor, true).is_empty(), "restore surfaced instruments after mid-motion render")
	deadline = Time.get_ticks_msec() + 30000
	while moving.any(func(item): return item.instrument.emergence.is_active()) and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(conductor.set_loop(false).is_empty(), "disable looping for pause-ambiguity take")
	check(scene.take_capture.start(pause_path, scene).is_empty() and conductor.play().is_empty(), "start pause-ambiguity take")
	conductor.set_paused(true)
	await process_frame
	await process_frame
	camera.global_position.x += 2.0
	await process_frame
	await process_frame
	conductor.set_paused(false)
	await create_timer(0.25).timeout
	scene.take_capture.stop()
	conductor.stop()
	var pause_take = preload("res://take_file.gd").new()
	error = pause_take.load_take(pause_path, scene)
	check(error.is_empty(), "load pause-ambiguity take: " + error)
	if error.is_empty():
		check(pause_take.score_camera_error().contains("camera moved"), "camera movement while only the conductor is paused is explicitly rejected")
		if FileAccess.file_exists(pause_take.audio_path):
			check(DirAccess.remove_absolute(pause_take.audio_path) == OK, "remove pause test audio")
	for path in [mid_path, pause_path]:
		if FileAccess.file_exists(path):
			check(DirAccess.remove_absolute(path) == OK, "remove score-camera edge-case take")
