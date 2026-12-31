extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func _stereo_rms(bytes: PackedByteArray, second: float) -> Vector2:
	var offset := int((second + 0.02) * 16000.0) * 8
	var frames := 8000
	if offset < 0 or offset + frames * 8 > bytes.size():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for i in frames:
		var left := bytes.decode_float(offset + i * 8)
		var right := bytes.decode_float(offset + i * 8 + 4)
		sum += Vector2(left * left, right * right)
	return Vector2(sqrt(sum.x / frames), sqrt(sum.y / frames))


func _check_render_configuration(scene: Node, swarm: Node) -> void:
	var panel = scene.swarm_controls
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var original := camera.global_transform
	var original_fov := camera.fov
	var old_window := root.size
	var saved: Dictionary = swarm.state.show.duplicate(true)
	panel._load()
	check(panel.record_size.get_selected_metadata() == "window", "new shows match the window by default")
	root.size = Vector2i(801, 601)
	await process_frame
	var actual: Vector2i = camera.get_viewport().size
	check(panel._record_size() == Vector2i(actual.x - actual.x % 2, actual.y - actual.y % 2),
		"match-window dimensions use actual viewport pixels rounded down to even values")
	swarm.state.show.erase("record_size_mode")
	swarm.state.show.erase("record_width")
	swarm.state.show.erase("record_output_height")
	swarm.state.show.record_height = 720.0
	panel._load()
	check(swarm.Show.validate(swarm.state.show).is_empty() and panel._record_size() == Vector2i(1280, 720),
		"older show settings retain their selected landscape size")
	swarm.state.show = saved.duplicate(true)
	panel._load()
	panel.record_toggle.button_pressed = true
	var portrait_index := -1
	for index in panel.record_size.item_count:
		if panel.record_size.get_item_metadata(index) == "1080x1920":
			portrait_index = index
	check(portrait_index >= 0, "portrait output preset is available")
	if portrait_index >= 0:
		panel.record_size.select(portrait_index)
		panel.record_size.item_selected.emit(portrait_index)
		check(panel._record_size() == Vector2i(1080, 1920)
			and swarm.state.show.record_size_mode == "custom"
			and swarm.state.show.record_width == 1080 and swarm.state.show.record_output_height == 1920,
			"portrait output is saved independently of the window")
		panel.render_preview.button_pressed = true
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var preview_size: Vector2i = panel.preview_viewport.size
		check(absf(float(preview_size.x) / preview_size.y - 9.0 / 16.0) < 0.005
			and panel.preview_camera.global_transform.is_equal_approx(camera.global_transform),
			"the live preview uses the portrait output aspect and camera")
		var image: Image = panel.preview_viewport.get_texture().get_image()
		check(image != null and not image.is_empty() and image.get_size() == preview_size,
			"the portrait preview renders a real image")
		var frame: Rect2 = panel.preview_frame.get_global_rect()
		check(frame.position.x >= 0 and frame.end.x <= root.size.x + 1 and frame.position.y >= 0,
			"the render preview is visible within the window: " + str(frame))
		var viewport := SubViewport.new()
		viewport.size = Vector2i(1080, 1920)
		viewport.world_3d = camera.get_viewport().world_3d
		scene.add_child(viewport)
		var reference := Camera3D.new()
		viewport.add_child(reference)
		reference.current = true
		preload("res://show_camera.gd").copy_view(camera, reference)
		var point := camera.global_position - camera.global_basis.z * 20.0 + camera.global_basis.x * 5.0
		var preview_point: Vector2 = panel.preview_camera.unproject_position(point) / Vector2(preview_size)
		var output_point := reference.unproject_position(point) / Vector2(viewport.size)
		check(preview_point.distance_to(output_point) < 0.01,
			"the preview and output camera frame the same scene points")
		viewport.queue_free()
		panel.render_preview.button_pressed = false
		check(panel.preview_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"turning off the preview stops its rendering")
	panel.record_width.value = 1200
	panel.record_height.value = 1500
	check(panel._record_size() == Vector2i(1200, 1500) and swarm.state.show.record_size_mode == "custom",
		"custom dimensions remain independent of the window")
	var invalid: Dictionary = swarm.state.show.duplicate(true)
	invalid.record_size_mode = []
	check(not swarm.Show.validate(invalid).is_empty(), "invalid render size modes are rejected")
	invalid.record_size_mode = "custom"
	invalid.record_width = 1201
	check(not swarm.Show.validate(invalid).is_empty(), "odd custom dimensions are rejected")
	invalid.record_width = 7000
	invalid.record_output_height = 7000
	check(not swarm.Show.validate(invalid).is_empty(), "oversized custom dimensions are rejected")
	var error: String = panel.recording.start(Vector2i(7000, 7000), 30)
	check(not error.is_empty() and not swarm.show_controller.active,
		"unsupported dimensions are rejected before a show starts")
	panel.record_toggle.button_pressed = false
	camera.global_transform = original
	camera.fov = original_fov
	panel._camera_action("save")
	var manually_saved := camera.global_transform
	camera.global_position += Vector3(3, 4, 5)
	camera.fov = 52.0
	var before_show := camera.global_transform
	error = panel._start_show()
	check(error.is_empty(), "start a show with automatic camera bookmarking: " + error)
	if error.is_empty():
		check(panel.pre_show_camera_view.transform.is_equal_approx(before_show)
			and is_equal_approx(panel.pre_show_camera_view.fov, 52.0),
			"the successful start records its camera position and view")
		panel._camera_action("restore")
		check(camera.global_transform.is_equal_approx(before_show), "a running show cannot be interrupted by camera restore")
		swarm.show_controller.stop("Test stop.")
		camera.global_position += Vector3(10, 0, 0)
		panel._camera_action("pre_show")
		check(camera.global_transform.is_equal_approx(before_show) and is_equal_approx(camera.fov, 52.0),
			"the pre-show camera view can be restored")
		panel._camera_action("restore")
		check(camera.global_transform.is_equal_approx(manually_saved) and is_equal_approx(camera.fov, original_fov),
			"the independently saved camera view remains available")
		var bookmarked: Dictionary = panel.pre_show_camera_view.duplicate()
		var playlist: Array = swarm.state.show.playlist
		swarm.state.show.playlist = []
		error = panel._start_show()
		check(not error.is_empty() and panel.pre_show_camera_view == bookmarked,
			"a failed start does not overwrite the pre-show view")
		swarm.state.show.playlist = playlist
	panel.record_size.select(0)
	panel.record_size.item_selected.emit(0)
	panel.record_toggle.button_pressed = true
	panel.recording.folder = ProjectSettings.globalize_path("user://")
	var expected: Vector2i = panel._record_size()
	error = panel._start_show()
	check(error.is_empty(), "start a show recording matched to the window: " + error)
	if error.is_empty():
		check(panel.recording.movie_size == expected and panel.pre_show_camera_view.transform.is_equal_approx(manually_saved),
			"recording snapshots both the selected dimensions and pre-show camera")
		root.size = Vector2i(901, 701)
		await process_frame
		check(panel.recording.movie_size == expected, "window resizing does not change an active recording's dimensions")
		swarm.show_controller.stop("Test stop.")
		await process_frame
		check(not panel.recording.busy(), "a stopped test recording ends without rendering")
		panel.recording.stage = "render"
		scene.offline_export.active = true
		camera.global_position += Vector3(7, 0, 0)
		panel._camera_action("pre_show")
		check(camera.global_transform.is_equal_approx(manually_saved),
			"the pre-show view can be restored while its offline render runs")
		scene.offline_export.active = false
		panel.recording.stage = ""
	panel.record_toggle.button_pressed = false
	swarm.state.show = saved
	panel._load()
	camera.global_transform = original
	camera.fov = original_fov
	root.size = old_window


func _check_camera_tour(scene: Node, swarm: Node, base: Dictionary, prefix: String) -> void:
	var midi_path := prefix + "-tour.mid"
	var file := FileAccess.open(midi_path, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([
		77, 84, 104, 100, 0, 0, 0, 6, 0, 0, 0, 1, 1, 224,
		77, 84, 114, 107, 0, 0, 0, 30,
		0, 255, 81, 3, 7, 161, 32, 0, 144, 60, 110, 129, 112, 128, 60, 0,
		203, 0, 144, 60, 110, 129, 112, 128, 60, 0, 0, 255, 47, 0,
	]))
	file.close()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var original := camera.global_transform
	camera.global_position = Vector3(0, 35, 100)
	var home := camera.global_transform
	var config := base.duplicate(true)
	config.playlist = [midi_path, midi_path, midi_path]
	config.tour_enabled = true
	config.tour_speed = 30.0
	config.tour_standoff = 12.0
	config.tour_clearance = 2.0
	check(swarm.configure({"show": config}).is_empty(), "configure the playlist camera tour")
	var panel = scene.swarm_controls
	panel._load()
	check(panel.tour_toggle.button_pressed and panel.tour_fields.tour_speed.value == 30.0,
		"camera tour controls reload the saved settings")
	camera.global_position.y = -100.0
	var camera_processing := camera.is_processing()
	var blocked: String = swarm.show_controller.start()
	check(blocked.begins_with("Camera tour:") and not swarm.show_controller.active
		and camera.is_processing() == camera_processing, "a blocked starting view is rejected without locking the camera")
	camera.global_transform = home
	var conductor_index: int = scene.get_node("Clouds").find_cloud_index(config.conductor)
	var conductor: Node = scene.get_node("Clouds").conductors[conductor_index]
	var single_tour = preload("res://swarm_camera_tour.gd").new()
	var single_error: String = single_tour.prepare(scene, conductor, [config.activate_order[0]], config, conductor.canopy_plan())
	check(single_error.is_empty() and single_tour.orbit_last > single_tour.orbit_first,
		"a single instrument gets a flyby and an ensemble orbit: " + single_error)
	var waves := []
	for parameter in scene.ocean.get_node("Water").parameters:
		waves.append(parameter.time)
	var recorded := {"settings": scene.SettingsFile.new()._snapshot(scene), "camera": {},
		"preferences": scene.general_settings.values.duplicate(true), "wave_times": waves, "duration": 60.0}
	var error: String = swarm.show_controller.start()
	check(error.is_empty(), "start the playlist camera tour: " + error)
	if error.is_empty():
		var tour = swarm.show_controller.camera_tour
		var started := false
		var saw_second_song := false
		var moved := false
		var paused := false
		var deadline := Time.get_ticks_msec() + 120000
		while swarm.show_controller.active and Time.get_ticks_msec() < deadline:
			await process_frame
			started = started or tour.started
			saw_second_song = saw_second_song or (tour.started and swarm.show_controller.song == 2 and not tour.returning)
			moved = moved or camera.global_position.distance_to(home.origin) > 0.25
			if moved and not paused and swarm.show_controller.phase == "perform":
				check(swarm.command("pause").is_empty(), "pause the show during the camera tour")
				var held := camera.global_transform
				await create_timer(0.3).timeout
				check(camera.global_transform.is_equal_approx(held), "pausing the show holds the camera")
				check(swarm.command("resume").is_empty(), "resume the camera tour")
				paused = true
		check(not swarm.show_controller.active and swarm.show_controller.last_status.begins_with("Show complete"),
			"the camera tour and show finish: " + swarm.show_controller.last_status)
		check(started and saw_second_song and moved and paused, "the camera moves throughout multiple playlist songs and pauses")
		check(tour.finished and camera.global_transform.is_equal_approx(home), "the camera returns to its starting pose")
		if swarm.show_controller.active:
			swarm.show_controller.stop("Test timeout.")
	if "--tour-export" in OS.get_cmdline_user_args():
		var show_path := prefix + "-tour.json"
		var movie_path := prefix + "-tour.mp4"
		file = FileAccess.open(show_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(recorded))
		file.close()
		var exporter = scene.offline_export
		var status := [""]
		var changed := func(text: String): status[0] = text
		exporter.status_changed.connect(changed)
		var output_size := Vector2i(1080, 1920) if "--portrait-export" in OS.get_cmdline_user_args() else Vector2i(320, 180)
		error = exporter.start(show_path, movie_path, output_size.x, output_size.y, 1, scene, true, false, true)
		check(error.is_empty(), "start the offline camera-tour render: " + error)
		var deadline := Time.get_ticks_msec() + 600000
		while exporter.active and Time.get_ticks_msec() < deadline:
			await process_frame
		if exporter.active:
			exporter.cancel()
			while exporter.active:
				await process_frame
		check(status[0].begins_with("Saved ") and FileAccess.file_exists(movie_path),
			"the offline tour saves an MP4: " + status[0])
		if "--portrait-export" in OS.get_cmdline_user_args() and FileAccess.file_exists(movie_path):
			var probe := "ffprobe"
			var probe_args := PackedStringArray(["-v", "error", "-select_streams", "v:0", "-show_entries",
				"stream=width,height", "-of", "csv=s=x:p=0", movie_path])
			if OS.has_environment("FLATPAK_ID"):
				probe = "/usr/bin/flatpak-spawn"
				probe_args = PackedStringArray(["--host", "ffprobe"]) + probe_args
			var probe_output := []
			var probe_code := OS.execute(probe, probe_args, probe_output, true)
			check(probe_code == 0 and "\n".join(probe_output).strip_edges() == "1080x1920",
				"the exported MP4 is exactly 1080 × 1920: " + str(probe_output))
		var log_path: String = exporter.job.get("debug_log", "")
		var log := FileAccess.open(log_path, FileAccess.READ)
		var trace := []
		var score := {}
		if log != null:
			while not log.eof_reached():
				var line := log.get_line()
				if line.is_empty():
					continue
				var entry: Variant = JSON.parse_string(line)
				if entry is Dictionary and entry.get("event") == "score_renderer_finished":
					score = entry.get("score", {})
					trace = score.get("tour_trace", [])
			log.close()
		var moved_offline := false
		for sample in trace:
			moved_offline = moved_offline or Vector3(sample[1], sample[2], sample[3]).distance_to(home.origin) > 0.25
		check(trace.size() > 2 and moved_offline, "the rendered camera actually moves: " + str(trace.size()))
		if not trace.is_empty():
			var last: Array = trace.back()
			check(Vector3(last[1], last[2], last[3]).distance_to(home.origin) < 0.1,
				"the rendered camera returns to its starting position")
			check(Quaternion(last[4], last[5], last[6], last[7]).angle_to(home.basis.get_rotation_quaternion()) < 0.01,
				"the rendered camera returns to its starting view")
		var audio_path := prefix + "-tour-audio.f32"
		var executable := "ffmpeg"
		var args := PackedStringArray(["-v", "error", "-y", "-i", movie_path, "-vn", "-ac", "2", "-ar", "16000", "-f", "f32le", audio_path])
		if OS.has_environment("FLATPAK_ID"):
			executable = "/usr/bin/flatpak-spawn"
			args = PackedStringArray(["--host", "ffmpeg"]) + args
		var output := []
		var code := OS.execute(executable, args, output, true)
		var audio := FileAccess.open(audio_path, FileAccess.READ)
		var impacts: Array = score.get("impacts", []).filter(func(item): return int(item[1]) >= 0)
		check(code == 0 and audio != null and impacts.size() >= 2, "extract audio and identify repeated instrument impacts")
		if audio != null and impacts.size() >= 2:
			var bytes := audio.get_buffer(audio.get_length())
			audio.close()
			var samples := []
			for impact in impacts:
				var sample := _stereo_rms(bytes, float(impact[0]) / 60.0)
				if sample.x + sample.y > 0.001:
					samples.append(sample)
			var level_change := 0.0
			var balance_change := 0.0
			for first in samples:
				for last in samples:
					var first_level: float = first.x + first.y
					var last_level: float = last.x + last.y
					level_change = maxf(level_change, absf(first_level - last_level) / maxf(first_level, last_level))
					balance_change = maxf(balance_change, absf((first.x - first.y) / first_level - (last.x - last.y) / last_level))
			check(samples.size() >= 2 and level_change > 0.1,
				"repeated notes change loudness as the rendered camera moves: " + str(samples))
			check(samples.size() >= 2 and balance_change > 0.05,
				"repeated notes change stereo balance as the rendered camera moves: " + str(samples))
		exporter.status_changed.disconnect(changed)
		for path in [show_path, movie_path, movie_path.get_basename() + "-chapters.txt",
				log_path, str(exporter.job.get("watchdog_log", "")), audio_path]:
			if not path.is_empty() and FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
	camera.global_transform = original
	DirAccess.remove_absolute(midi_path)


func _check_finale(scene: Node, swarm: Node, base: Dictionary, midi_path: String, instruments: Array, cued: bool) -> void:
	for instrument in instruments:
		if not instrument.emergence.is_at_submerged_target():
			check(instrument.emergence.prepare_submerged().is_empty(), "reset an instrument for the closing message show")
	var config := base.duplicate(true)
	config.playlist = [midi_path, midi_path]
	config.deactivation_depart = "wait"
	config.word_cues = [{"song": 2, "time": 0.0}] if cued else []
	config.finale = "HAPPY NEW|YEAR!"
	config.finale_hold = 0.5
	config.rain_flash = true
	config.rain_flash_color = [0.9, 0.2, 0.1]
	config.rain_flash_seconds = 0.5
	config.finale_flash_seconds = 3.0
	config.fireworks.enabled = true
	config.fireworks.cue = "finale"
	config.fireworks.delay = 2.0
	config.fireworks.firing_duration = 0.1
	config.fireworks.volley_size = 1
	config.fireworks.flight = 0.5
	config.fireworks.volume = 0.0
	var panel = scene.get_node("Controls/Panel/Layout/SettingsButtons/Swarm")
	check(swarm.configure({"show": config, "words": ["HI"], "count": 500, "formation": 1.0, "hold": 0.5, "wander": 0.5, "loops": 1}).is_empty(), "configure a closing message")
	panel._load()
	check(panel.fireworks_cue.get_selected_metadata() == "finale", "the fireworks cue is available in the show UI")
	check(panel.finale_flash_seconds.value == 3.0, "the closing-message flash duration loads in the show UI")
	panel.finale_flash_seconds.value = 12.0
	panel.finale_text.text = "Happy New|Year!"
	panel.finale_text.text_changed.emit()
	check(panel.lint_label.text.contains("HAPPY NEW / YEAR!"), "the panel previews the line split: " + panel.lint_label.text)
	panel.actions.apply.pressed.emit()
	check(swarm.state.show.finale == "HAPPY NEW|YEAR!", "apply keeps the closing message: " + panel.message.text)
	check(swarm.state.show.finale_flash_seconds == 12.0 and swarm.state.show.rain_flash_seconds == 0.5
		and scene.SettingsFile.new()._snapshot(scene).swarm.show.finale_flash_seconds == 12.0,
		"the separately configured closing-message flash duration is applied and saved")
	check(swarm.show_controller.start().is_empty(), "start the closing message show: " + swarm.show_controller.last_status)
	var written := false
	var held_after_song := false
	var fireworks = scene.get_node("Fireworks")
	var fired := false
	var aged_flash := false
	var flash_started := false
	var flash_advanced := false
	var waiting_for_flash := false
	var waited_for_flash := false
	var previous := PackedVector3Array()
	var previous_kind := ""
	var deadline := Time.get_ticks_msec() + 90000
	while swarm.show_controller.active and Time.get_ticks_msec() < deadline:
		await process_frame
		if not swarm.show_controller.active:
			break
		var motion: Dictionary = swarm.state.show_motion
		var points: PackedVector3Array = swarm.positions_at(swarm.state.elapsed)
		var closing: bool = motion.kind == "cue" and int(motion.word) == 1
		if not written and not closing:
			check(not fireworks.running, "closing-message fireworks do not start before the message")
			if swarm.show_controller.phase == "perform" and swarm.show_controller.song == 1:
				swarm.state.flash_age = 100.0
				aged_flash = true
		if closing and not written:
			fired = fireworks.running and fireworks.clock >= -2.0 and fireworks.clock < -1.5
			check(fired, "closing-message fireworks start once as formation begins, with the configured delay")
			check(aged_flash and not swarm.state.flash_finale and swarm.state.flash_age < 0.0,
				"the closing message does not flash while it starts forming")
		if not previous.is_empty() and motion.kind != previous_kind and (closing or previous_kind == "cue" and motion.kind == "visit"):
			var jump := 0.0
			for member in points.size():
				jump = maxf(jump, points[member].distance_to(previous[member]))
			check(jump < float(swarm.state.speed) * 0.25, "the closing message begins and ends without a jump (%.1f m)" % jump)
		if closing:
			written = true
			if swarm.state.elapsed < swarm._word_times(1).x:
				check(not swarm.state.flash_finale, "the closing message does not flash before it is fully formed")
			if swarm.state.flash_finale and not flash_started:
				flash_started = true
				check(swarm.state.elapsed >= swarm._word_times(1).x and swarm.state.flash_age < 0.5,
					"the closing-message flash starts after formation")
				swarm.render_frame()
				var flash_color: Array = swarm.state.show.rain_flash_color
				check(swarm.material.get_shader_parameter("color") == Color(flash_color[0], flash_color[1], flash_color[2]),
					"the closing message uses the configured rain-summoning color")
			if not flash_advanced and swarm.state.flash_age > 0.75:
				swarm.render_frame()
				flash_advanced = swarm.material.get_shader_parameter("unison") >= 0.0
			if swarm.phase_at(swarm.state.elapsed).kind == "hold" and swarm.show_controller.score_finished:
				held_after_song = true
		if swarm.show_controller.phase == "home" and not waited_for_flash:
			if waiting_for_flash:
				waited_for_flash = true
				swarm.state.flash_age = 12.0
			else:
				swarm.state.flash_age = 0.0
				if swarm.state.elapsed >= float(motion.duration) and swarm.show_controller.pending_movements.is_empty() and not fireworks.running:
					waiting_for_flash = true
		check(swarm.show_controller.direction != "deactivate" or written, "deactivation waits for the closing message")
		previous = points
		previous_kind = motion.kind
	check(written and held_after_song, "the closing message is on screen as the last song ends")
	check(flash_started, "the fully formed closing message starts flashing")
	check(flash_advanced, "the closing-message flash continues past the shorter rain-summoning duration")
	check(waited_for_flash, "the show waits at home for a longer closing-message flash")
	check(fired and fireworks.explosions == 1, "the closing-message fireworks complete without retriggering")
	check(swarm.show_controller.last_status.contains("Show complete"), "the closing message show finishes: " + swarm.show_controller.last_status)


func _check_impact_export(scene: Node, swarm: Node, base: Dictionary, midi_path: String, prefix: String, instruments: Array) -> void:
	# Overlapping receivers deliberately make some notes hit the wrong instrument.
	for instrument in instruments:
		instrument.move_receiver(Vector3(0, 6, 0))
		check(instrument.emergence.prepare_submerged().is_empty(), "submerge overlapping test instruments")
	var config := base.duplicate(true)
	config.playlist = [midi_path, midi_path, midi_path]
	config.quiet_db = -20.0
	check(swarm.configure({"show": config}).is_empty(), "configure the impact-error export")
	var waves := []
	for parameter in scene.ocean.get_node("Water").parameters:
		waves.append(parameter.time)
	var recorded := {"settings": scene.SettingsFile.new()._snapshot(scene), "camera": {},
		"preferences": scene.general_settings.values.duplicate(true), "wave_times": waves, "duration": 30.0}
	var path := prefix + "-impact-show.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(recorded))
	file.close()
	var panel = scene.swarm_controls
	var exporter = scene.offline_export
	var status := [""]
	var changed := func(text: String): status[0] = text
	exporter.status_changed.connect(changed)
	for allow in [false, true]:
		recorded.settings.swarm.show.song_gap = 10.1 if allow else config.song_gap
		file = FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(recorded))
		file.close()
		panel._load()
		panel.render_ignore_impacts.button_pressed = allow
		check(swarm.state.show.render_ignore_impact_errors == allow, "the export checkbox applies without Apply")
		var output: String = prefix + ("-continue.mp4" if allow else "-strict.mp4")
		var chapters: String = output.get_basename() + "-chapters.txt"
		var error: String = exporter.start(path, output, 320, 180, 1, scene, false, false, true)
		check(error.is_empty(), "start the impact-error export: " + error)
		var deadline := Time.get_ticks_msec() + 360000
		while exporter.active and Time.get_ticks_msec() < deadline:
			await process_frame
		if exporter.active:
			exporter.cancel()
			deadline = Time.get_ticks_msec() + 10000
			while exporter.active and Time.get_ticks_msec() < deadline:
				await process_frame
		check(not exporter.active, "the impact-error export finishes within its deadline")
		if allow:
			check(status[0].begins_with("Saved ") and FileAccess.file_exists(output),
				"tolerant rendering saves the complete MP4: " + status[0])
			var text := FileAccess.get_file_as_string(chapters) if FileAccess.file_exists(chapters) else ""
			check(text.begins_with("0:00 Opening - ") and text.count(midi_path.get_file().get_basename().replace("-", " ").replace("_", " ")) == 3,
				"the show export saves all three song titles in a copyable chapter file: " + text)
			var lines := text.strip_edges().split("\n")
			check(lines.size() == 3 and not lines[1].begins_with("0:00") and lines[1] != lines[2],
				"separated songs produce distinct timestamped chapters: " + text)
			check(status[0].contains(chapters.get_file()), "the saved status identifies the chapter file")
			var conflict: String = exporter.start(path, output, 320, 180, 1, scene, false, false, true)
			check(conflict.contains("Chapter file already exists") and FileAccess.get_file_as_string(chapters) == text,
				"an existing chapter file is never overwritten")
			check(status[0].contains("Warning:") and status[0].contains("Playlist item 3 had missed or incorrect impacts"),
				"the final status retains impact warnings from later playlist items")
			check(not recorded.settings.swarm.show.render_ignore_impact_errors,
				"the current export option can override an older strict recording")
		else:
			check(status[0].contains("missed or incorrect impacts") and not FileAccess.file_exists(output) and not FileAccess.file_exists(chapters),
				"strict rendering still refuses incorrect impacts: " + status[0])
		if FileAccess.file_exists(output):
			DirAccess.remove_absolute(output)
		if FileAccess.file_exists(chapters):
			DirAccess.remove_absolute(chapters)
	exporter.status_changed.disconnect(changed)
	DirAccess.remove_absolute(path)


func _check_recording(scene: Node, swarm: Node, folder: String, instruments: Array) -> void:
	var panel = scene.swarm_controls
	var recording = panel.recording
	var ambient: float = scene.ambient_volume_slider.value
	scene.ambient_volume_slider.value = 0.0
	recording.folder = folder
	check(recording.output_folder() == folder and not panel.record_toggle.button_pressed
		and panel.record_size.get_item_text(panel.record_size.selected) == "Match window"
		and panel.record_rate.get_item_text(panel.record_rate.selected) == "30 fps", "show recording is off and matches the window at 30 fps by default")
	panel.record_toggle.button_pressed = true
	check(swarm.state.show.record_show, "the recording choice applies without Apply configuration")
	var movies := []
	for completes in ([false, true] if "--export" in OS.get_cmdline_user_args() else [false]):
		for instrument in instruments:
			if instrument.emergence.is_active():
				instrument.emergence.cancel("Reset for recorded show test.")
			if not instrument.emergence.is_at_submerged_target():
				var reset_error: String = instrument.emergence.prepare_submerged()
				check(reset_error.is_empty(), "reset an instrument for the recorded show: " + reset_error)
		panel.actions.start.pressed.emit()
		check(recording.stage == "show" and not scene.take_capture.active and swarm.show_controller.active,
			"Start begins the steered show: " + panel.message.text)
		if recording.stage != "show":
			panel.record_toggle.button_pressed = false
			scene.ambient_volume_slider.value = ambient
			return
		var show_path: String = recording.show_path
		var shape := RegEx.create_from_string("^swarm-\\d{8}-\\d{6}(-\\d+)?\\.json$")
		check(shape.search(show_path.get_file()) != null and recording.movie_path == show_path.get_basename() + ".mp4"
			and recording.movie_path not in movies, "show file and movie share a new date-and-time name: " + show_path.get_file())
		movies.append(recording.movie_path)
		var camera: Camera3D = scene.ocean.get_node("Camera")
		for frame in 60:
			camera.global_position.x += 0.1
			await process_frame
		var steered: Dictionary = recording.path.segments
		check(steered.size() >= 1 and steered.values()[0].size() > 1
			and steered.values()[0].back()[1] > steered.values()[0][0][1], "the steered camera path is recorded")
		# Stand in for the end of the live show; the offline render still plays all of it.
		swarm.show_controller.stop("Show complete; test." if completes else "Test stop.")
		recording.movie_size = Vector2i(320, 180)
		recording.movie_fps = 1
		var deadline := Time.get_ticks_msec() + 600000
		while recording.busy() and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not recording.busy(), "show recording ends: " + panel.record_message.text)
		if completes:
			check(panel.record_message.text.begins_with("Saved ") and FileAccess.file_exists(show_path)
				and FileAccess.file_exists(recording.movie_path), "a completed show is rendered offline: " + panel.record_message.text)
			var chapters_path: String = recording.movie_path.get_basename() + "-chapters.txt"
			var chapters := FileAccess.get_file_as_string(chapters_path) if FileAccess.file_exists(chapters_path) else ""
			check(chapters.begins_with("0:00 Opening - "), "a recorded show saves its chapter file")
			if not str(swarm.state.show.finale).is_empty():
				check(chapters.contains("Finale - " + str(swarm.state.show.finale).replace("|", " ")),
					"the fully formed closing message is included in the chapters: " + chapters)
			if FileAccess.file_exists(recording.movie_path) and swarm.state.show.get("fireworks", {}).get("enabled", false):
				var saved_show: Variant = JSON.parse_string(FileAccess.get_file_as_string(show_path))
				check(saved_show is Dictionary and saved_show.settings.swarm.show.fireworks.pairs.size() == 3,
					"the offline show retains all three fireworks pairs")
				check(saved_show is Dictionary and saved_show.get("settings", {}).get("swarm", {}).get("show", {})
					.get("fireworks", {}).get("whistle_pitch") == swarm.state.show.fireworks.whistle_pitch,
					"the offline show retains the configured whistle pitch")
				check(saved_show is Dictionary and saved_show.get("settings", {}).get("swarm", {}).get("show", {})
					.get("fireworks", {}).get("explosion_tail") == swarm.state.show.fireworks.explosion_tail,
					"the offline show retains the explosion sound controls")
				var saved_fireworks: Dictionary = saved_show.settings.swarm.show.fireworks if saved_show is Dictionary else {}
				check(saved_show is Dictionary and saved_show.settings.swarm.show.finale_flash_seconds == swarm.state.show.finale_flash_seconds,
					"the offline show retains the closing-message flash duration")
				check(saved_fireworks.get("firing_duration") == swarm.state.show.fireworks.firing_duration,
					"the offline show retains the firing window")
				check(saved_fireworks.get("cue") == swarm.state.show.fireworks.cue,
					"the offline show retains the fireworks cue")
				check(saved_fireworks.get("whistle_volume") == swarm.state.show.fireworks.whistle_volume
					and saved_fireworks.get("explosion_volume") == swarm.state.show.fireworks.explosion_volume
					and saved_fireworks.get("explosion_depth") == swarm.state.show.fireworks.explosion_depth,
					"the offline show retains the relative levels and explosion depth")
				var raw_path: String = recording.movie_path + ".fireworks-audio"
				var executable := "ffmpeg"
				var arguments := PackedStringArray(["-v", "error", "-y", "-sseof", "-7", "-i", recording.movie_path,
					"-t", "3", "-ac", "1", "-ar", "8000", "-f", "f32le", raw_path])
				if OS.has_environment("FLATPAK_ID"):
					executable = "/usr/bin/flatpak-spawn"
					arguments = PackedStringArray(["--host", "ffmpeg"]) + arguments
				var output := []
				var code := OS.execute(executable, arguments, output, true)
				var audio := FileAccess.open(raw_path, FileAccess.READ)
				var peak := 0.0
				if audio != null:
					var bytes := audio.get_buffer(audio.get_length())
					for offset in range(0, bytes.size() - 3, 4):
						peak = maxf(peak, absf(bytes.decode_float(offset)))
					audio.close()
					DirAccess.remove_absolute(raw_path)
				check(code == 0 and peak > 0.01, "offline movie contains audible finale audio (peak %.4f): %s" % [peak, "\n".join(output)])
		else:
			check(panel.record_message.text.contains("stopped early") and not FileAccess.file_exists(recording.movie_path),
				"a stopped show is not rendered: " + panel.record_message.text)
	panel.record_toggle.button_pressed = false
	scene.ambient_volume_slider.value = ambient
	for instrument in instruments:
		if not instrument.emergence.is_at_submerged_target():
			check(instrument.emergence.prepare_submerged().is_empty(), "reset an instrument after recording")


func _check_held_title(scene: Node, swarm: Node, base: Dictionary, midi_path: String, prefix: String, instruments: Array) -> void:
	for instrument in instruments:
		if not instrument.emergence.is_at_submerged_target():
			check(instrument.emergence.prepare_submerged().is_empty(), "reset an instrument for the held title show")
	# Notes at 0 s and 10 s, far longer than the usual word hold and the instrument visits.
	var long_path := prefix + "-long.mid"
	var file := FileAccess.open(long_path, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([
		77, 84, 104, 100, 0, 0, 0, 6, 0, 0, 0, 1, 1, 224,
		77, 84, 114, 107, 0, 0, 0, 30,
		0, 255, 81, 3, 7, 161, 32, 0, 144, 60, 110, 129, 112, 128, 60, 0,
		203, 0, 144, 60, 110, 129, 112, 128, 60, 0, 0, 255, 47, 0,
	]))
	file.close()
	var config := base.duplicate(true)
	config.playlist = [long_path, long_path]
	config.deactivation_depart = "wait"
	config.word_cues = [{"song": 2, "time": 0.0}]
	config.finale = ""
	config.hold_title = true
	var panel = scene.get_node("Controls/Panel/Layout/SettingsButtons/Swarm")
	check(swarm.configure({"show": config, "words": ["HI"], "count": 500, "formation": 2.0, "hold": 0.5}).is_empty(), "configure a held title")
	panel._load()
	panel.actions.apply.pressed.emit()
	check(swarm.state.show.hold_title, "apply keeps the title hold option")
	check(swarm.show_controller.start().is_empty(), "start the held title show: " + swarm.show_controller.last_status)
	var longest := 0.0
	var early := false
	var dispersed := false
	var early_start := false
	var deadline := Time.get_ticks_msec() + 90000
	while swarm.show_controller.active and Time.get_ticks_msec() < deadline:
		await process_frame
		var motion: Dictionary = swarm.state.show_motion
		if motion.kind != "cue" or int(motion.word) != 0:
			continue
		if swarm.show_controller.song == 0:
			for source in swarm.show_controller.song_sources:
				early_start = early_start or scene.get_node("Hail").has_ringing(source)
		var kind: String = swarm.phase_at(swarm.state.elapsed).kind
		if kind == "hold":
			longest = maxf(longest, swarm.state.elapsed - swarm._word_times(0).x)
		elif kind == "disperse":
			dispersed = true
			early = early or not swarm.show_controller.score_finished
	check(early_start, "the next title starts forming while the previous song still rings")
	check(longest > 2.0 and dispersed and not early, "the title stays until its song ends (%.1f s)" % longest)
	check(swarm.show_controller.last_status.contains("Show complete"), "the held title show finishes: " + swarm.show_controller.last_status)
	DirAccess.remove_absolute(long_path)


func _check_rain_flash(swarm: Node) -> void:
	var original: Dictionary = swarm.state.duplicate(true)
	var look := func(age: float) -> Array:
		swarm.state.flash_age = age
		swarm.render_frame()
		var material: ShaderMaterial = swarm.material
		return [material.get_shader_parameter("unison"), material.get_shader_parameter("color"),
			material.get_shader_parameter("blink_rate"), material.get_shader_parameter("blink")]
	var usual := Color(swarm.state.color[0], swarm.state.color[1], swarm.state.color[2])
	check(look.call(0.2)[0] > 0.9 and look.call(0.2)[1] == Color(1, 1, 1), "the swarm flashes together in the first summoning color")
	check(look.call(0.7)[1] == Color(0.6, 0.2, 1.0), "the next flash takes the second color")
	check(look.call(2.6)[0] < 0.0 and look.call(2.6)[1] == usual, "the swarm returns to its colors after the flash duration")
	swarm.state.show.rain_flash_seconds = 1.0
	swarm.state.show.finale_flash_seconds = 3.0
	swarm.state.flash_finale = false
	check(look.call(1.2)[0] < 0.0, "playlist flashes use the rain-summoning duration")
	swarm.state.flash_finale = true
	check(look.call(1.2)[0] >= 0.0 and look.call(3.0)[0] < 0.0,
		"closing-message flashes use their own duration and stop at its endpoint")
	look.call(1.2)
	var captured: Dictionary = swarm.settings_snapshot()
	check(swarm.apply_settings(captured, true).is_empty() and swarm.state.flash_finale and look.call(1.2)[0] >= 0.0,
		"a replayed swarm preserves the closing-message flash type and duration")
	captured.erase("flash_finale")
	check(swarm.apply_settings(captured, true).is_empty() and not swarm.state.flash_finale and look.call(1.2)[0] < 0.0,
		"older recorded states without a flash type keep the playlist duration")
	captured.flash_finale = true
	captured.show.erase("finale_flash_seconds")
	check(swarm.apply_settings(captured, true).is_empty() and look.call(1.2)[0] < 0.0,
		"older show settings default the closing flash duration to the rain duration")
	swarm.state.flash_finale = false
	swarm.state.show.rain_flash_style = "twinkle"
	swarm.state.show.rain_flash_rate = 3.0
	var twinkle: Array = look.call(0.2)
	check(twinkle[0] < 0.0 and twinkle[2] == 3.0 and twinkle[3], "members can twinkle individually at the chosen rate")
	swarm.state.show.rain_flash_style = "steady"
	check(look.call(0.2)[0] < 0.0 and not look.call(0.2)[3], "a steady summoning color does not blink")
	swarm.state.show.rain_flash = false
	check(look.call(0.2)[1] == usual, "the summoning color can be turned off")
	var invalid: Dictionary = original.show.duplicate(true)
	invalid.rain_flash_style = "strobe"
	check(not swarm.Show.validate(invalid).is_empty(), "reject an unknown flash style")
	for value in [0.0, 30.25, NAN]:
		invalid = original.show.duplicate(true)
		invalid.finale_flash_seconds = value
		check(not swarm.Show.validate(invalid).is_empty(), "reject an invalid closing-message flash duration")
	var legacy_show: Dictionary = original.show.duplicate(true)
	legacy_show.erase("finale_flash_seconds")
	check(swarm.Show.validate(legacy_show).is_empty(), "older shows without a closing flash duration remain valid")
	check(swarm.apply_settings(original).is_empty() and swarm.state.flash_age < 0.0, "restore the swarm after flash checks")


func _check_quiet_end(scene: Node, swarm: Node, base: Dictionary, prefix: String, instruments: Array) -> void:
	# One short note followed by ten seconds of silence before the end of the file.
	var path := prefix + "-tail.mid"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([
		77, 84, 104, 100, 0, 0, 0, 6, 0, 0, 0, 1, 1, 224,
		77, 84, 114, 107, 0, 0, 0, 21,
		0, 255, 81, 3, 7, 161, 32, 0, 144, 60, 110,
		129, 112, 128, 60, 0, 203, 0, 255, 47, 0,
	]))
	file.close()
	var conductor: Node
	var show: Node = swarm.show_controller
	var panel = scene.swarm_controls
	for quiet_end in [true, false]:
		for instrument in instruments:
			# A stopped show lets its instrument movements finish.
			var settle := Time.get_ticks_msec() + 30000
			while instrument.emergence.is_active() and Time.get_ticks_msec() < settle:
				await process_frame
			if not instrument.emergence.is_at_submerged_target():
				check(instrument.emergence.prepare_submerged().is_empty(), "reset an instrument for the quiet ending")
		var config := base.duplicate(true)
		config.playlist = [path]
		config.debounce = quiet_end
		check(swarm.configure({"show": config, "words": ["HI"]}).is_empty(), "configure the quiet ending show")
		panel._load()
		panel.quiet_toggle.button_pressed = quiet_end
		panel.quiet_db.value = -30.0
		panel.actions.apply.pressed.emit()
		check(swarm.state.show.quiet_end == quiet_end and swarm.state.show.quiet_db == -30.0, "apply keeps the quiet ending settings: " + panel.message.text)
		check(show.start().is_empty(), "start the quiet ending show: " + show.last_status)
		conductor = show.conductor
		var ends := []
		var ended := func(completed: bool, _message: String): ends.append([completed, show.show_clock])
		conductor.playback_ended.connect(ended)
		var started := -1.0
		var sources: Array = []
		var deadline := Time.get_ticks_msec() + 60000
		while ends.is_empty() and show.active and Time.get_ticks_msec() < deadline:
			await process_frame
			if started < 0.0 and conductor.active:
				started = show.show_clock
				sources = conductor.members.duplicate()
				check(swarm.state.flash_age >= 0.0, "cueing a song starts the rain summoning flash")
				check(scene.get_node("Hail").single_hit == quiet_end, "the show applies its hail debounce setting")
		conductor.playback_ended.disconnect(ended)
		check(swarm.state.flash_age > 1.0, "the summoning flash advances with the show")
		var length: float = ends[0][1] - started if not ends.is_empty() else -1.0
		check(not ends.is_empty() and ends[0][0], "the quiet ending song completes: " + show.last_status)
		if quiet_end:
			check(length > 0.0 and length < 8.0, "a quiet tail ends the song before the file does (%.2f s)" % length)
			check(sources.all(func(source): return source.played == source.performance_notes.size()), "every note strikes before the song ends")
			await create_timer(0.3).timeout
			check(sources.all(func(source): return not scene.get_node("Hail").has_ringing(source)), "the remaining ringing is faded out")
		else:
			check(length > 10.0, "without the threshold the whole file plays (%.2f s)" % length)
		show.stop()
		check(not scene.get_node("Hail").single_hit, "debounce ends with the show")
		swarm.command("stop")


func _check_finished_score_tail(scene: Node, swarm: Node, base: Dictionary, midi_path: String, instruments: Array) -> void:
	var hail = scene.get_node("Hail")
	var show: Node = swarm.show_controller
	var sample := AudioStreamWAV.new()
	sample.format = AudioStreamWAV.FORMAT_16_BITS
	sample.mix_rate = 8000
	var data := PackedByteArray()
	data.resize(8000 * 2 * 10)
	data.fill(64)
	sample.data = data
	for quiet_end in [true, false]:
		for instrument in instruments:
			var settle := Time.get_ticks_msec() + 30000
			while instrument.emergence.is_active() and Time.get_ticks_msec() < settle:
				await process_frame
			if not instrument.emergence.is_at_submerged_target():
				check(instrument.emergence.prepare_submerged().is_empty(), "reset an instrument for the finished-score tail")
		var config := base.duplicate(true)
		config.playlist = [midi_path, midi_path]
		config.word_cues = [{"song": 2, "time": 0.0}]
		config.quiet_end = quiet_end
		config.quiet_db = -20.0
		config.song_gap = 0.0
		check(swarm.configure({"show": config, "words": ["HI"]}).is_empty(), "configure the finished-score tail show")
		check(show.start().is_empty(), "start the finished-score tail show: " + show.last_status)
		var tail := {}
		var ended := func(completed: bool, _message: String):
			if not completed or not tail.is_empty():
				return
			for source in show.song_sources:
				hail.clear_emitter(source)
			var source: Node = show.song_sources[0]
			var receiver: Node = instruments[0]
			if receiver.play_impact_event({"stream": sample}, receiver.global_position, source, true, 9.0, 127):
				tail.voice = receiver.voices[(receiver.next_voice - 1 + receiver.voices.size()) % receiver.voices.size()]
		show.conductor.playback_ended.connect(ended)
		var deadline := Time.get_ticks_msec() + 30000
		while tail.is_empty() and show.active and Time.get_ticks_msec() < deadline:
			await process_frame
		show.conductor.playback_ended.disconnect(ended)
		check(not tail.is_empty(), "the finished score has a lingering test sound")
		if not tail.is_empty():
			await create_timer(0.5).timeout
			check(tail.voice.playing and show.song == 0, "an above-threshold tail keeps the next song waiting")
			tail.voice.volume_db = -60.0
			await create_timer(0.7).timeout
			if quiet_end:
				check(not tail.voice.playing or show.song == 1, "a quiet tail fades even when the score has already finished")
				deadline = Time.get_ticks_msec() + 10000
				while show.song == 0 and show.active and Time.get_ticks_msec() < deadline:
					await process_frame
				check(show.song == 1, "the next song starts after the finished-score tail fades")
			else:
				check(tail.voice.playing and show.song == 0, "disabled quiet ending preserves the full tail")
		show.stop()
		swarm.command("stop")


func _check_cues(scene: Node, swarm: Node, base: Dictionary, midi_path: String, instruments: Array) -> void:
	for instrument in instruments:
		instrument.emergence.duration = 0.4
		if not instrument.emergence.is_at_submerged_target():
			check(instrument.emergence.prepare_submerged().is_empty(), "reset an instrument for the cue show")
	var config := base.duplicate(true)
	config.playlist = [midi_path, midi_path, midi_path]
	config.deactivation_depart = "wait"
	config.word_cues = [{"song": 2, "time": 0.0}, {"song": 2, "time": 4.0}, {"song": 3, "time": 0.0}]
	var panel = scene.get_node("Controls/Panel/Layout/SettingsButtons/Swarm")
	check(swarm.configure({"show": config, "words": ["HI", "GO", "UP"], "formation": 1.0, "hold": 0.5}).is_empty(), "configure word cues")
	panel._load()
	check(panel.cue_toggle.button_pressed and panel.cue_rows.get_child_count() == 3, "the panel shows one cue row per phrase")
	panel.actions.apply.pressed.emit()
	check(swarm.state.show.word_cues == config.word_cues, "applying the panel keeps the cues")
	var invalid := config.duplicate(true)
	invalid.word_cues[0].song = 1
	check(not swarm.Show.validate(invalid).is_empty(), "the intro cannot be cued")
	invalid = config.duplicate(true)
	invalid.word_cues[1].time = 0.01
	check(swarm.apply_settings(swarm.state.merged({"show": invalid}, true)).is_empty(), "load tightly spaced cues")
	check(swarm.show_controller.start().contains("after 'HI'"), "cues closer than the forming time are refused")
	check(swarm.configure({"show": config}).is_empty(), "restore word cues")
	check(swarm.show_controller.start().is_empty(), "start the cued show: " + swarm.show_controller.last_status)
	var starts := {}
	var conductor: Node = swarm.show_controller.conductor
	var started := func():
		var number: int = swarm.show_controller.song
		if number == 0:
			return
		var motion: Dictionary = swarm.state.show_motion
		var word := int(motion.get("word", -1))
		if word >= 0 and int(config.word_cues[word].song) == number + 1 and float(config.word_cues[word].time) == 0.0:
			starts[number] = swarm.state.elapsed - swarm._word_times(word).x
	conductor.playback_started.connect(started)
	var formed := {}
	var previous := PackedVector3Array()
	var previous_motion: Dictionary = {}
	var deadline := Time.get_ticks_msec() + 90000
	while swarm.show_controller.active and Time.get_ticks_msec() < deadline:
		await process_frame
		var motion: Dictionary = swarm.state.show_motion
		if motion.kind != "cue":
			previous_motion = {}
			continue
		if not previous_motion.is_empty() and previous_motion.word != motion.word:
			# Compare the same cloud instant on both sides of the hand-over.
			var current: Dictionary = motion.duplicate(true)
			var after: PackedVector3Array = swarm.positions_at(0.0)
			swarm.state.show_motion = previous_motion
			var before: PackedVector3Array = swarm.positions_at(float(current.cloud_time) - float(previous_motion.cloud_time))
			swarm.state.show_motion = current
			for member in after.size():
				check(after[member].distance_to(before[member]) < 0.01, "a new word starts where the last one left off")
		previous_motion = motion.duplicate(true)
		var word := int(motion.word)
		if word >= 0 and float(config.word_cues[word].time) > 0.0 and not formed.has(word) and swarm.phase_at(swarm.state.elapsed).kind == "hold":
			var times: Vector3 = swarm._word_times(word)
			formed[word] = [swarm.show_controller.song,
				swarm.show_controller.show_clock + swarm.show_controller.song_offset - (swarm.state.elapsed - times.x)]
	conductor.playback_started.disconnect(started)
	check(swarm.show_controller.last_status.contains("Show complete"), "the cued show finishes: " + swarm.show_controller.last_status)
	check(starts.size() == 2, "both song-start cues have a formed title when the conductor starts")
	for number in starts:
		check(starts[number] >= 0.0, "song %d and its rain start only after the title is fully formed" % (number + 1))
	check(formed.size() == 1, "the later cue is written")
	for word in formed:
		var cue: Dictionary = config.word_cues[word]
		var late: float = formed[word][1] - float(cue.time)
		check(formed[word][0] == int(cue.song) - 1 and late < 0.2 and late > -0.2,
			"word %d forms on its cue (song %d, %.2f s from it)" % [word, formed[word][0] + 1, late])


func _run() -> void:
	var prefix := ProjectSettings.globalize_path("user://swarm-show-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var midi_path := prefix + ".mid"
	var file := FileAccess.open(midi_path, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([
		77, 84, 104, 100, 0, 0, 0, 6, 0, 0, 0, 1, 1, 224,
		77, 84, 114, 107, 0, 0, 0, 20,
		0, 255, 81, 3, 7, 161, 32, 0, 144, 60, 110,
		129, 112, 128, 60, 0, 0, 255, 47, 0,
	]))
	file.close()
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	scene.ocean.get_node("Water").map_size = 128
	scene.island_controls.enabled.button_pressed = false
	var first = scene.instruments.get_instrument("xylophone")
	check(first.set_enabled(true).is_empty(), "enable the first instrument")
	first.move_receiver(Vector3(-20, 6, 0))
	var created: Dictionary = scene.instruments.create_instrument("mallet")
	check(created.has("instrument"), "create the second instrument")
	if not created.has("instrument"):
		quit(1)
		return
	var second = created.instrument
	second.move_receiver(Vector3(20, 6, 0))
	var clouds = scene.get_node("Clouds")
	var conductor_index: int = clouds.create_cloud()
	var canopy_index: int = clouds.create_cloud()
	var conductor = clouds.conductors[conductor_index]
	var conductor_id: String = clouds.configurations[conductor_index].id
	var canopy_id: String = clouds.configurations[canopy_index].id
	check(conductor.set_enabled(true).is_empty(), "enable conductor")
	check(conductor.set_route(canopy_id, [], [], true, 0, first.instrument_id).is_empty(), "assign first canopy route")
	check(conductor.set_route(canopy_id, [], [], true, 0, second.instrument_id).is_empty(), "assign second canopy route")
	for receiver in [first, second]:
		receiver.emergence.duration = 0.4
		check(receiver.emergence.prepare_submerged().is_empty(), "prepare a submerged instrument")
	var config: Dictionary = scene.swarm.Show.DEFAULTS.duplicate(true)
	config.conductor = conductor_id
	config.playlist = [midi_path, midi_path, midi_path]
	config.activate_order = [first.instrument_id, second.instrument_id]
	config.deactivate_order = [second.instrument_id, first.instrument_id]
	config.activation_hover = 0.2
	config.deactivation_hover = 0.2
	config.activation_depart = "delay"
	config.activation_delay = 0.1
	config.deactivation_depart = "wait"
	config.song_gap = 0.2
	config.hover_height = 2.0
	var swarm = scene.swarm
	check(swarm.configure({
		"count": 64, "words": ["HI"], "home": [0.0, 10.0, 10.0], "center": [0.0, 10.0, 10.0],
		"bounds": [10.0, 10.0, 10.0], "speed": 100.0, "formation": 0.25, "wander": 0.25,
		"hold": 0.25, "loops": 1, "midi_trigger_distance": 20.0, "show": config,
	}).is_empty(), "configure the complete show")
	var legacy_export: Dictionary = config.duplicate(true)
	legacy_export.erase("render_ignore_impact_errors")
	check(swarm.Show.validate(legacy_export).is_empty(), "older shows retain strict rendering by default")
	for value in [1, "true", null]:
		var invalid_export: Dictionary = config.duplicate(true)
		invalid_export.render_ignore_impact_errors = value
		check(not swarm.Show.validate(invalid_export).is_empty(), "the impact-error export option must be boolean")
	scene.swarm_controls._load()
	check(not scene.swarm_controls.render_ignore_impacts.button_pressed, "impact-error continuation is off by default")
	scene.swarm_controls.render_ignore_impacts.button_pressed = true
	check(scene.SettingsFile.new()._snapshot(scene).swarm.show.render_ignore_impact_errors,
		"the export option is saved in scene settings without Apply")
	scene.swarm_controls._load()
	check(scene.swarm_controls.render_ignore_impacts.button_pressed, "the export option reloads in the UI")
	scene.swarm_controls.render_ignore_impacts.button_pressed = false
	if "--render-size-only" in OS.get_cmdline_user_args():
		await _check_render_configuration(scene, swarm)
		DirAccess.remove_absolute(midi_path)
		scene.queue_free()
		await process_frame
		print("Swarm render size and camera views: ", "PASS" if failures == 0 else "FAIL")
		quit(1 if failures else 0)
		return
	if "--tour-only" in OS.get_cmdline_user_args():
		await _check_camera_tour(scene, swarm, config, prefix)
		DirAccess.remove_absolute(midi_path)
		scene.queue_free()
		await process_frame
		print("Swarm show camera tour: ", "PASS" if failures == 0 else "FAIL")
		quit(1 if failures else 0)
		return
	if "--impact-export-only" in OS.get_cmdline_user_args():
		await _check_impact_export(scene, swarm, config, midi_path, prefix, [first, second])
		DirAccess.remove_absolute(midi_path)
		scene.queue_free()
		await process_frame
		print("Impact-error export: ", "PASS" if failures == 0 else "FAIL")
		quit(1 if failures else 0)
		return
	if "--title-rain-timing-only" in OS.get_cmdline_user_args():
		await _check_cues(scene, swarm, config, midi_path, [first, second])
		for cued in [false, true]:
			await _check_finale(scene, swarm, config, midi_path, [first, second], cued)
		DirAccess.remove_absolute(midi_path)
		scene.queue_free()
		await process_frame
		print("Title rain timing: ", "PASS" if failures == 0 else "FAIL")
		quit(1 if failures else 0)
		return
	if "--finished-score-tail-only" in OS.get_cmdline_user_args():
		await _check_finished_score_tail(scene, swarm, config, midi_path, [first, second])
		DirAccess.remove_absolute(midi_path)
		scene.queue_free()
		await process_frame
		print("Finished-score quiet tail: ", "PASS" if failures == 0 else "FAIL")
		quit(1 if failures else 0)
		return
	var missing_finale := config.duplicate(true)
	missing_finale.fireworks.enabled = true
	missing_finale.fireworks.cue = "finale"
	check(swarm.Show.validate(missing_finale).contains("closing message"),
		"the closing-message cue requires a closing message")
	missing_finale.fireworks.enabled = false
	check(swarm.Show.validate(missing_finale).is_empty(),
		"a disabled closing-message cue does not require a message")
	if "--fireworks-finale-only" in OS.get_cmdline_user_args():
		var legacy_config := config.duplicate(true)
		legacy_config.erase("finale_flash_seconds")
		legacy_config.rain_flash_seconds = 4.5
		check(swarm.configure({"show": legacy_config}).is_empty(), "load settings without a closing flash duration")
		scene.swarm_controls._load()
		check(scene.swarm_controls.finale_flash_seconds.value == 4.5, "old settings initialize the closing flash duration from the rain duration")
		check(swarm.configure({"show": config}).is_empty(), "restore the test show settings")
		_check_rain_flash(swarm)
		for cued in [false, true]:
			await _check_finale(scene, swarm, config, midi_path, [first, second], cued)
		DirAccess.remove_absolute(midi_path)
		scene.queue_free()
		await process_frame
		print("Closing-message fireworks: ", "PASS" if failures == 0 else "FAIL")
		quit(1 if failures else 0)
		return
	var legacy_state: Dictionary = swarm.state.duplicate(true)
	legacy_state.show_motion = {"kind": "hover", "from": [0.0, 10.0, 0.0], "to": [0.0, 10.0, 0.0], "duration": 1.0}
	check(swarm.apply_settings(legacy_state, true).is_empty(), "load a legacy recorded hover")
	var legacy_cloud: PackedVector3Array = swarm.positions_at(0.5)
	var legacy_flat := true
	for point in legacy_cloud:
		legacy_flat = legacy_flat and is_equal_approx(point.y, 10.0)
	check(legacy_flat, "legacy recorded hovers preserve their original positions")
	check(swarm.apply_settings(legacy_state).is_empty(), "restore live swarm settings")
	_check_rain_flash(swarm)
	var panel = scene.swarm_controls
	panel.pressed.emit()
	check(panel.playlist.text.contains(midi_path) and panel.visit_lists.activate_order.item_count == 2, "show UI restores playlist and instrument order")
	panel.visit_lists.activate_order.select(1)
	panel._move_visit("activate_order", -1)
	check(panel._visit_ids("activate_order") == [second.instrument_id, first.instrument_id], "the instrument order can be changed in the panel")
	panel._move_visit("activate_order", 1)
	panel.playlist_dialog.files_selected.emit(PackedStringArray([midi_path]))
	check(panel._playlist_paths().size() == 4, "the MIDI file picker appends selected files")
	panel.playlist.text = "\n".join(config.playlist)
	var unavailable: Dictionary = config.duplicate(true)
	unavailable.activate_order.append("missing-instrument")
	panel._load_visit_lists(unavailable)
	check("missing-instrument" in panel._visit_ids("activate_order"), "unavailable saved instruments are not silently discarded")
	panel._load_visit_lists(config)
	await process_frame
	check(panel.dialog.size.y <= root.size.y, "the scrollable show dialog fits the screen")
	panel.dialog.hide()
	var invalid: Dictionary = config.duplicate(true)
	invalid.playlist = ["relative.mid"]
	check(not swarm.Show.validate(invalid).is_empty(), "reject a relative MIDI path")
	invalid = config.duplicate(true)
	invalid.activate_order = [first.instrument_id, first.instrument_id]
	check(not swarm.Show.validate(invalid).is_empty(), "reject duplicate visit identities")
	var settings = scene.SettingsFile.new()
	check(settings.export_settings(scene, prefix + ".json").is_empty(), "save show settings")
	var saved: Dictionary = settings._snapshot(scene)
	check(saved.swarm.show == config, "scene snapshot persists playlist, orders and timing")
	var saved_config: Dictionary = config.duplicate(true)
	scene.general_settings.default_buttons.swarm.pressed.emit()
	var defaults: Dictionary = scene.general_settings.preferences.load_preferences(scene.preferences_path)
	check(defaults.menus.swarm.show == saved_config, "swarm defaults persist the complete show configuration")
	if "--fireworks-export-only" in OS.get_cmdline_user_args():
		config.playlist = [midi_path]
		config.finale = "HI"
		config.finale_hold = 0.5
		config.finale_flash_seconds = 4.0
		config.fireworks.enabled = true
		config.fireworks.cue = "finale"
		config.fireworks.firing_duration = 1.5
		config.fireworks.erase("count")
		config.fireworks.volley_size = 3
		config.fireworks.frequency = 1.5
		config.fireworks.jitter = 0.5
		config.fireworks.delay = 0.0
		config.fireworks.flight = 0.5
		config.fireworks.volume = 0.5
		config.fireworks.whistle_pitch = 6.0
		config.fireworks.whistle_volume = 0.3
		config.fireworks.explosion_volume = 1.4
		config.fireworks.explosion_depth = 0.9
		config.fireworks.explosion_tail = 4.0
		var export_error: String = swarm.configure({"show": config, "launch": 0.25, "return": 0.25})
		check(export_error.is_empty(), "configure fireworks show export: " + export_error)
		if not export_error.is_empty():
			DirAccess.remove_absolute(midi_path)
			DirAccess.remove_absolute(prefix + ".cfg")
			DirAccess.remove_absolute(prefix + ".json")
			scene.queue_free()
			await process_frame
			quit(1)
			return
		var folder := prefix + "-render"
		await _check_recording(scene, swarm, folder, [first, second])
		for recorded in DirAccess.get_files_at(folder):
			DirAccess.remove_absolute(folder.path_join(recorded))
		DirAccess.remove_absolute(folder)
		DirAccess.remove_absolute(midi_path)
		DirAccess.remove_absolute(prefix + ".cfg")
		DirAccess.remove_absolute(prefix + ".json")
		scene.queue_free()
		await process_frame
		print("Fireworks show export: ", "PASS" if failures == 0 else "FAIL")
		quit(1 if failures else 0)
		return
	var transitions: Array[String] = []
	var song_starts: Array = []
	var song_lanes: Array = []
	var song_results: Array = []
	var previous_motion: Dictionary = {}
	var paused_once := false
	var checked_hover_cloud := false
	var checked_flight_cloud := false
	var last_tails := {}
	var deactivation_time := -1.0
	conductor.playback_started.connect(func():
		song_starts.append([swarm.show_controller.song, first.emergence.state, second.emergence.state, swarm.show_controller.show_clock])
		song_lanes.append(conductor.members.duplicate())
	)
	conductor.playback_ended.connect(func(completed: bool, _message: String):
		if completed:
			var results := []
			for lane in song_lanes.back():
				results.append([lane.played, lane.performance_notes.size(), lane.missed, lane.wrong_notes, lane.first_wrong_note.duplicate()])
			song_results.append(results)
	)
	check(scene.take_capture.start(prefix + "-take.json", scene).is_empty(), "start recording a real show take")
	panel.actions.start.pressed.emit()
	check(swarm.show_controller.active, "the native Start control starts the swarm-led show: " + panel.message.text)
	check(not swarm.show_controller.start().is_empty(), "starting an already active show is rejected")
	var deadline := Time.get_ticks_msec() + 70000
	var last := ""
	while swarm.show_controller.active and Time.get_ticks_msec() < deadline:
		await process_frame
		var phase: String = swarm.show_controller.phase
		var motion: Dictionary = swarm.state.show_motion.duplicate(true)
		if not previous_motion.is_empty() and motion != previous_motion:
			var new_start: PackedVector3Array = swarm.positions_at(0.0)
			swarm.state.show_motion = previous_motion
			var endpoint: float = float(motion.get("from_wander_time", previous_motion.duration))
			if previous_motion.has("cloud_time") and motion.has("cloud_time"):
				endpoint = float(motion.cloud_time) - float(previous_motion.cloud_time)
			var old_end: PackedVector3Array = swarm.positions_at(endpoint)
			swarm.state.show_motion = motion
			for member in new_start.size():
				check(new_start[member].distance_to(old_end[member]) < 0.001, "show phase transition keeps every member continuous")
			if previous_motion.kind != "writing":
				swarm.state.show_motion = previous_motion
				var peak := 0.0
				for fraction in [0.05, 0.25, 0.5, 0.75, 0.95]:
					var sample: float = float(previous_motion.duration) * fraction
					var before: PackedVector3Array = swarm.positions_at(sample)
					var after: PackedVector3Array = swarm.positions_at(sample + 0.001)
					for member in before.size():
						peak = maxf(peak, before[member].distance_to(after[member]) / 0.001)
				swarm.state.show_motion = motion
				check(peak <= float(swarm.state.speed) * 1.01 + 0.01, "show travel respects the configured member speed")
		previous_motion = motion
		if not checked_flight_cloud and motion.kind == "visit":
			var airborne: PackedVector3Array = swarm.positions_at(float(motion.duration) * 0.5)
			var low := INF
			var high := -INF
			for point in airborne:
				low = minf(low, point.y)
				high = maxf(high, point.y)
			check(high - low > 0.5, "flight to an instrument remains a three-dimensional cloud")
			checked_flight_cloud = true
		if not checked_hover_cloud and motion.kind == "hover":
			var cloud: PackedVector3Array = swarm.positions_at(swarm.state.elapsed)
			var later: PackedVector3Array = swarm.positions_at(swarm.state.elapsed + 0.5)
			var low := INF
			var high := -INF
			var movement := 0.0
			for member in cloud.size():
				low = minf(low, cloud[member].y)
				high = maxf(high, cloud[member].y)
				movement = maxf(movement, cloud[member].distance_to(later[member]))
			check(high - low > 0.5 and movement > 0.01, "hovering remains a moving three-dimensional cloud")
			swarm.render_frame()
			var rendered_low := INF
			var rendered_high := -INF
			for member in cloud.size():
				var origin: Vector3 = swarm.body.multimesh.get_instance_transform(member).origin
				rendered_low = minf(rendered_low, origin.y)
				rendered_high = maxf(rendered_high, origin.y)
			check(rendered_high - rendered_low > 0.5, "the rendered swarm retains vertical cloud depth")
			var bounds: AABB = preload("res://island_asset_catalog.gd").model_bounds(first)
			var raised_top: float = (first.global_transform * bounds).end.y
			if first.emergence.state == "submerged":
				raised_top += maxf(0.0, first.emergence._surface_height() - first.global_position.y)
			check(low >= maxf(raised_top, scene.ocean.get_node("Water").global_position.y) + config.hover_height,
				"the entire hover cloud clears the instrument at its raised height")
			checked_hover_cloud = true
		if not paused_once and first.emergence.is_active():
			check(swarm.command("pause").is_empty(), "pause the running show")
			var elapsed: float = first.emergence.elapsed
			var swarm_elapsed: float = swarm.state.elapsed
			await create_timer(0.3).timeout
			check(is_equal_approx(first.emergence.elapsed, elapsed) and is_equal_approx(swarm.state.elapsed, swarm_elapsed), "pause freezes both the swarm and its instrument movement")
			check(swarm.command("resume").is_empty(), "resume the running show")
			paused_once = true
		if swarm.show_controller.song > 0 and swarm.show_controller.score_finished:
			for source in swarm.show_controller.song_sources:
				if scene.get_node("Hail").has_ringing(source):
					last_tails[swarm.show_controller.song] = swarm.show_controller.show_clock
		if swarm.show_controller.direction == "deactivate" and deactivation_time < 0.0:
			deactivation_time = swarm.show_controller.show_clock
		var tag: String = phase + ":" + swarm.show_controller.direction + ":" + str(swarm.show_controller.index)
		if tag != last:
			transitions.append(tag)
			last = tag
	check(not swarm.show_controller.active and swarm.show_controller.last_status.contains("Show complete"), "show reaches its home finale: " + swarm.show_controller.last_status)
	check(song_starts.size() == 3 and song_results.size() == 3, "playlist plays each MIDI exactly once")
	check(paused_once, "a real activation was exercised during pause")
	check(checked_hover_cloud, "the instrument hover cloud was exercised")
	check(checked_flight_cloud, "the instrument flight cloud was exercised")
	check(last_tails.has(2) and deactivation_time - float(last_tails.get(2, 0.0)) >= config.song_gap - 0.06,
		"deactivation waits until the final audible tail and configured gap have finished")
	if song_starts.size() == 3 and song_results.size() == 3:
		check(song_starts[0][1] == "submerged" and song_starts[0][2] == "submerged", "intro starts before activation")
		check(song_starts[1][1] == "surface" and song_starts[1][2] == "surface", "second song starts only after both rises finish")
		check(last_tails.has(1) and float(song_starts[2][3]) - float(last_tails.get(1, 0.0)) >= config.song_gap - 0.06,
			"the next song waits until the previous audible tail and configured gap have finished")
		for results in [song_results[1], song_results[2]]:
			for lane in results:
				check(lane[0] == lane[1] and lane[2] == 0 and lane[3] == 0,
					"each later-song note hits the intended surfaced instrument (played=%d expected=%d missed=%d wrong=%d first_wrong=%s)" % lane)
	check(transitions.has("visit:activate:0") and transitions.has("visit:activate:1") and transitions.has("perform:activate:2"), "both activation visits precede sky writing")
	check(transitions.has("visit:deactivate:0") and transitions.has("visit:deactivate:1") and transitions.has("home:deactivate:2"), "both deactivation visits precede return")
	check(first.emergence.is_at_submerged_target() and second.emergence.is_at_submerged_target(), "the finale leaves both instruments submerged")
	check(swarm.positions_at(swarm.state.elapsed)[0].distance_to(swarm.homes[0]) < 0.001, "the swarm returns to its configured home")
	if scene.take_capture.active:
		scene.take_capture.stop()
	if song_lanes.size() == 3:
		var lane: Node = song_lanes[2][0]
		check(swarm.show_controller._impact_failure(lane).is_empty(), "correct impacts have no failure diagnostic")
		lane.missed = 1
		lane.played -= 1
		var detail: String = swarm.show_controller._impact_failure(lane)
		check(detail.contains(lane.instrument.instrument_label) and detail.contains("0/1 impacts") and detail.contains("1 expired"),
			"expired impacts identify the instrument and counts")
		lane.missed = 0
		lane.played += 1
		lane.wrong_notes = 1
		lane.first_wrong_note = {"expected": 60, "actual": 61}
		check(swarm.show_controller._impact_failure(lane).contains("expected MIDI 60; hit MIDI 61"),
			"wrong-note diagnostics include the expected and actual pitch")
		lane.first_wrong_note = {"expected": 60, "actual": -1}
		swarm.show_controller.song = 2
		swarm.show_controller.allow_impact_errors = true
		var warning_count: int = swarm.show_controller.warnings.size()
		check(swarm.show_controller._check_impacts() and swarm.show_controller.warnings.size() == warning_count + 1,
			"offline continuation turns incorrect impacts into a warning")
		check(swarm.show_controller._check_impacts() and swarm.show_controller.warnings.size() == warning_count + 1,
			"waiting for the next song does not repeat the same warning")
		swarm.show_controller.allow_impact_errors = false
		swarm.state.show.render_ignore_impact_errors = true
		swarm.show_controller.active = true
		swarm.state.running = true
		swarm.show_controller.phase = "perform"
		swarm.show_controller.song = 2
		swarm.show_controller.score_finished = true
		swarm.show_controller._process(0.0)
		check(not swarm.show_controller.active and swarm.show_controller.last_status.contains(lane.instrument.instrument_label)
			and swarm.show_controller.last_status.contains("expected MIDI 60; hit water or another instrument"),
			"the export option does not suppress live-show impact failures")
		swarm.state.show.render_ignore_impact_errors = false
		lane.wrong_notes = 0
		lane.first_wrong_note.clear()
	if "--export" in OS.get_cmdline_user_args():
		var output := prefix + ".mp4"
		var exporter = scene.offline_export
		var export_status := [""]
		exporter.status_changed.connect(func(message): export_status[0] = message)
		var export_error: String = exporter.start(prefix + "-take.json", output, 320, 180, 1, scene)
		check(export_error.is_empty(), "start offline show export: " + export_error)
		var export_deadline := Time.get_ticks_msec() + 180000
		while exporter.active and Time.get_ticks_msec() < export_deadline:
			await process_frame
		if exporter.active:
			exporter.cancel()
			export_deadline = Time.get_ticks_msec() + 10000
			while exporter.active and Time.get_ticks_msec() < export_deadline:
				await process_frame
		check(export_status[0].begins_with("Saved ") and FileAccess.file_exists(output), "render captured show to MP4: " + export_status[0])
		if FileAccess.file_exists(output):
			var probe := []
			var executable := "ffprobe"
			var arguments := PackedStringArray(["-v", "error", "-show_entries", "stream=codec_name", "-of", "csv=p=0", output])
			if OS.has_environment("FLATPAK_ID"):
				executable = "/usr/bin/flatpak-spawn"
				arguments = PackedStringArray(["--host", "ffprobe"]) + arguments
			var probe_code := OS.execute(executable, arguments, probe, true)
			check(probe_code == 0 and "\n".join(probe).contains("h264") and "\n".join(probe).contains("aac"), "export contains video and captured audio")
			DirAccess.remove_absolute(output)
	first.emergence.duration = 4.0
	var restart_error: String = swarm.show_controller.start()
	check(restart_error.is_empty(), "restart after a completed show: " + restart_error)
	deadline = Time.get_ticks_msec() + 30000
	while swarm.show_controller.active and swarm.show_controller.index == 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	check(swarm.show_controller.active and first.emergence.is_active(), "delay departure leaves the first activation moving")
	first.emergence.cancel("Test interruption.")
	check(not swarm.show_controller.active and swarm.show_controller.last_status.contains("Test interruption"),
		"an interrupted activation is reported after the swarm has departed")
	check(first.emergence.prepare_submerged().is_empty(), "reset the interrupted instrument")
	var kit_result: Dictionary = scene.instruments.create_instrument("drum_kit")
	check(kit_result.has("instrument"), "create an unmatched acoustic drum kit")
	var kit: Node3D = kit_result.instrument
	kit.move_receiver(Vector3(0, 6, -25))
	kit.emergence.duration = 0.4
	check(kit.emergence.prepare_submerged().is_empty()
		and conductor.set_route(canopy_id, [9], [], true, 0, kit.instrument_id).is_empty(), "assign a drum route with no matching MIDI channel")
	config.playlist = [midi_path]
	config.activate_order.append(kit.instrument_id)
	config.deactivate_order.push_front(kit.instrument_id)
	config.activation_depart = "wait"
	config.deactivation_depart = "delay"
	config.deactivation_delay = 0.0
	config.fireworks.enabled = true
	config.fireworks.cue = "home"
	config.fireworks.firing_duration = 0.1
	config.fireworks.delay = 5.0
	config.fireworks.flight = 0.5
	config.fireworks.volume = 0.0
	first.emergence.duration = 2.0
	check(swarm.configure({"show": config, "launch": 0.25, "return": 0.25}).is_empty(), "configure a one-song show with delayed deactivation")
	check(swarm.show_controller.start().is_empty(), "start the one-song show")
	var home_while_lowering := false
	var home_while_fireworks := false
	deadline = Time.get_ticks_msec() + 70000
	while swarm.show_controller.active and Time.get_ticks_msec() < deadline:
		await process_frame
		if swarm.show_controller.phase == "home" and swarm.state.elapsed >= swarm.state.show_motion.duration and first.emergence.is_active():
			home_while_lowering = true
		if swarm.show_controller.phase == "home" and swarm.state.elapsed >= swarm.state.show_motion.duration and scene.get_node("Fireworks").running:
			home_while_fireworks = true
	check(home_while_lowering, "the swarm can return home before a delayed final lowering finishes")
	check(home_while_fireworks, "the show waits at home for its delayed fireworks finale")
	check(not swarm.show_controller.active and swarm.show_controller.last_status.contains("Show complete") and first.emergence.is_at_submerged_target(),
		"the one-song show finishes only after the final lowering completes")
	check(swarm.show_controller.last_status.contains("Warning") and swarm.show_controller.last_status.contains(kit.instrument_label),
		"the show retains a visible warning for the skipped drum route")
	config.fireworks.enabled = false
	check(swarm.configure({"show": config}).is_empty(), "disable fireworks for subsequent shows")
	first.emergence.duration = 0.4
	check(swarm.show_controller.start().is_empty(), "start a show for conductor removal coverage")
	check(conductor.set_enabled(false).is_empty(), "disable the selected conductor during the show")
	await process_frame
	await process_frame
	check(not swarm.show_controller.active and swarm.show_controller.last_status.contains("conductor"), "a removed or disabled conductor stops the show visibly")
	check(conductor.set_enabled(true).is_empty(), "restore the conductor")
	await _check_cues(scene, swarm, config, midi_path, [first, second, kit])
	for cued in [false, true]:
		await _check_finale(scene, swarm, config, midi_path, [first, second, kit], cued)
	await _check_held_title(scene, swarm, config, midi_path, prefix, [first, second, kit])
	await _check_finished_score_tail(scene, swarm, config, midi_path, [first, second, kit])
	var one_song: Dictionary = swarm.state.show.duplicate(true)
	one_song.playlist = [midi_path]
	one_song.word_cues = []
	one_song.fireworks.enabled = true
	one_song.fireworks.firing_duration = 0.1
	one_song.fireworks.delay = 0.0
	one_song.fireworks.flight = 0.5
	one_song.fireworks.volume = 0.5
	check(swarm.configure({"show": one_song}).is_empty(), "configure a show to record")
	var render_folder := prefix + "-render"
	await _check_recording(scene, swarm, render_folder, [first, second, kit])
	DirAccess.remove_absolute(midi_path)
	check(swarm.show_controller.start().contains("Playlist"), "missing playlist files fail preflight")
	var recorded_files := DirAccess.get_files_at(render_folder)
	scene.swarm_controls.record_toggle.button_pressed = true
	scene.swarm_controls.actions.start.pressed.emit()
	check(not scene.take_capture.active and not scene.swarm_controls.recording.busy()
		and scene.swarm_controls.message.text.contains("Playlist") and DirAccess.get_files_at(render_folder) == recorded_files,
		"a refused show leaves no recording behind")
	scene.swarm_controls.record_toggle.button_pressed = false
	for recorded in recorded_files:
		DirAccess.remove_absolute(render_folder.path_join(recorded))
	DirAccess.remove_absolute(render_folder)
	await _check_quiet_end(scene, swarm, config, prefix, [first, second, kit])
	var take = preload("res://take_file.gd").new()
	check(take.load_take(prefix + "-take.json", scene).is_empty(), "the complete show take loads")
	var seen := {}
	if not take.data.is_empty():
		for frame in take.data.performance:
			if frame.has("swarm") and not frame.swarm.get("show_motion", {}).is_empty():
				seen[frame.swarm.show_motion.kind] = true
		check(seen.has("approach") and seen.has("visit") and seen.has("hover") and seen.has("writing") and seen.has("home"), "take records each choreography phase")
		for frame in take.data.performance:
			if frame.has("swarm") and not frame.swarm.get("show_motion", {}).is_empty():
				var error: String = take.apply_at(frame.time, scene)
				check(error.is_empty(), "seek a recorded show phase: " + error)
		var interpolated := {}
		for i in take.data.performance.size():
			var frame: Dictionary = take.data.performance[i]
			var recorded: Dictionary = frame.get("swarm", {})
			var motion: Dictionary = recorded.get("show_motion", {})
			if not recorded.get("running", false) or not motion.has("cloud_time") or motion.kind not in ["visit", "hover"] or interpolated.has(motion.kind):
				continue
			var next_time: float = take.data.duration
			for j in range(i + 1, take.data.performance.size()):
				if take.data.performance[j].has("swarm"):
					next_time = float(take.data.performance[j].time)
					break
			var delta := minf(0.1, (next_time - float(frame.time)) * 0.5)
			if delta <= 0.001:
				continue
			check(swarm.apply_settings(recorded, true).is_empty(), "load recorded cloud motion")
			var expected: PackedVector3Array = swarm.positions_at(float(recorded.elapsed) + delta)
			check(take.apply_at(float(frame.time) + delta, scene).is_empty(), "seek between cloud motion samples")
			var replayed: PackedVector3Array = swarm.positions_at(swarm.state.elapsed)
			var drift := 0.0
			for member in expected.size():
				drift = maxf(drift, expected[member].distance_to(replayed[member]))
			check(drift < 0.001, "take seeking reproduces the moving cloud between samples")
			interpolated[motion.kind] = true
		check(interpolated.has("visit") and interpolated.has("hover"), "take seeks both flight and hover cloud motion")
		if FileAccess.file_exists(take.audio_path):
			DirAccess.remove_absolute(take.audio_path)
	scene.queue_free()
	await process_frame
	var restored = load("res://waves1.tscn").instantiate()
	restored.preferences_path = prefix + ".cfg"
	root.add_child(restored)
	await process_frame
	check(restored.swarm.state.show == saved_config and not restored.swarm.state.running, "restart restores the show defaults without starting playback")
	restored.queue_free()
	await process_frame
	for path in [midi_path, prefix + "-tail.mid", prefix + ".json", prefix + ".cfg", prefix + "-take.json"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	print("Swarm-led ensemble show: ", "PASS" if failures == 0 else "FAIL")
	quit(int(failures != 0))
