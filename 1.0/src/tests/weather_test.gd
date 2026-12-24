extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func ticks(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame


func click(button: Button) -> void:
	var window := button.get_window()
	window.grab_focus()
	window.find_children("*", "ScrollContainer", true, false)[0].ensure_control_visible(button)
	await ticks(2)
	var position := button.get_global_rect().get_center() + Vector2(window.position)
	var move := InputEventMouseMotion.new()
	move.position = position
	move.global_position = position
	root.push_input(move, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		event.global_position = position
		root.push_input(event, true)
	await ticks(1)


func screenshot(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join(name + ".png")) == OK, "save rendered " + name)


func blue_sky(image: Image) -> bool:
	var blue := 0
	var count := 0
	for y in range(int(image.get_height() * 0.05), int(image.get_height() * 0.3), 30):
		for x in range(int(image.get_width() * 0.45), int(image.get_width() * 0.95), 30):
			var color := image.get_pixel(x, y)
			count += 1
			if color.b > color.r + 0.05 and color.b > 0.3:
				blue += 1
	return float(blue) / count > 0.8


func gpu_time() -> float:
	var total := 0.0
	for index in 24:
		await process_frame
		if index >= 8:
			total += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
	return total / 16.0


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await ticks(2)
	scene.island_controls.enabled.button_pressed = false
	scene.ambient_volume_slider.value = 0.0
	var water = scene.ocean.get_node("Water")
	water.map_size = 128
	water.get_node("WaterSprayEmitter").hide()
	var weather = scene.weather
	var hail = scene.get_node("Hail")
	var clouds = scene.get_node("Clouds")
	var settings_file = preload("res://settings_file.gd").new()
	check(not weather.enabled and weather.snow == null, "legacy startup preserves the original scene without snow allocation")
	scene.mood._set_blend(0.37)
	var original_mood: Dictionary = scene.mood.settings_snapshot()
	var original_rotation: Vector3 = weather.sun.rotation
	var baseline: float = water.parameters[0].displacement_scale
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var base_gpu := await gpu_time()
	var token := "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var prefix := ProjectSettings.globalize_path("user://weather-test-" + token)
	var settings_path := prefix + "-settings.json"
	check(not weather.set_preset("bad", 1.0).is_empty() and not weather.set_preset("clear_day", NAN).is_empty(), "invalid preset and duration fail explicitly")
	check(weather.set_preset("clear_day", 0.0).is_empty(), "apply Clear Day")
	await create_timer(1.0).timeout
	var sky_deadline := Time.get_ticks_msec() + 10000
	while not blue_sky(root.get_texture().get_image()) and Time.get_ticks_msec() < sky_deadline:
		await ticks(5)
	check(blue_sky(root.get_texture().get_image()), "Clear Day renders a blue sky rather than a placeholder shader")
	check(weather.sun.rotation_degrees.x < -50.0 and not weather.snow.visible and not weather.world.environment.volumetric_fog_enabled, "Clear Day provides high sun without snow or volumetric fog")
	check(scene.mood.preset.disabled and not scene.mood.brightness.editable, "weather explicitly locks conflicting mood controls")
	var day_gpu := await gpu_time()
	await screenshot("weather-clear-day")
	for cycle in 3:
		scene._play()
		await ticks(2)
		scene._stop()
		check(is_equal_approx(water.parameters[0].displacement_scale, baseline * weather.wave_scale), "music play and stop preserve the unscaled wave baseline")
	check(is_equal_approx(settings_file.ocean_snapshot(scene).cascades[0].displacement_scale, baseline), "settings store raw rather than weather-scaled amplitudes")
	check(weather.set_preset("winter_snow", 0.0).is_empty(), "apply Winter Snow")
	await create_timer(1.0).timeout
	check(weather.snow.visible and weather.snow.multimesh.instance_count == weather.FLAKES, "snow uses a bounded instanced population")
	check(hail.allocated == 0 and clouds.objects.is_empty() and not scene.ripples.enabled, "decorative snowfall allocates no musical hail, emitters, audio or ripples")
	var winter_gpu := await gpu_time()
	print("Weather fixture at %s, viewport GPU ms: base %.3f, Clear Day %.3f, Winter Snow %.3f" % [root.size, base_gpu, day_gpu, winter_gpu])
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), false)
	var first_flake: Color = weather.snow.multimesh.get_instance_custom_data(0)
	var winter: Dictionary = weather.settings_snapshot()
	var changed_seed := winter.duplicate(true)
	changed_seed.seed = 12345
	weather.restore_settings(changed_seed, true)
	check(weather.snow.multimesh.get_instance_custom_data(0) != first_flake, "a different recording seed produces a different snow field")
	weather.restore_settings(winter, true)
	check(weather.snow.multimesh.get_instance_custom_data(0) == first_flake, "restoring a seed reconstructs the original flakes")
	await ticks(2)
	await RenderingServer.frame_post_draw
	var snow_image := root.get_texture().get_image()
	await screenshot("weather-winter-snow")
	weather.snow.hide()
	await ticks(2)
	await RenderingServer.frame_post_draw
	var without_snow := root.get_texture().get_image()
	var flake_pixels := 0
	for y in range(120, snow_image.get_height(), 2):
		for x in range(40, snow_image.get_width() - 40, 2):
			var a := snow_image.get_pixel(x, y)
			var b := without_snow.get_pixel(x, y)
			if a.r - b.r > 0.04 and a.g - b.g > 0.04 and a.b - b.b > 0.04:
				flake_pixels += 1
	check(flake_pixels > 50, "actual rendered snowfall changes visible pixels, not just controller state: %d" % flake_pixels)
	weather.restore_settings(winter)
	check(settings_file.export_settings(scene, settings_path).is_empty(), "weather settings export")
	check(weather.disable().is_empty(), "Weather Off restores manual mood")
	check(not scene.mood.preset.disabled and scene.mood.settings_snapshot() == original_mood and weather.sun.rotation.is_equal_approx(original_rotation), "Off restores the preceding custom blend, colors, sun orientation and mood controls")
	check(is_equal_approx(water.parameters[0].displacement_scale, baseline), "Off restores original wave amplitude")
	check(settings_file.import_settings(scene, settings_path).is_empty() and weather.enabled and weather.preset == "winter_snow", "settings reload the active weather")
	check(weather.snow.multimesh.get_instance_custom_data(0) == first_flake and is_equal_approx(water.parameters[0].displacement_scale, baseline * weather.wave_scale), "settings preserve seeded flakes and do not double-scale waves")
	var ocean: Dictionary = settings_file.ocean_snapshot(scene)
	ocean.cascades[0].displacement_scale = baseline * 0.9
	settings_file.apply_ocean(scene, ocean)
	check(is_equal_approx(water.parameters[0].displacement_scale, baseline * 0.9 * weather.wave_scale), "advanced ocean edits compose with weather immediately")
	var old_settings: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(settings_path))
	old_settings.erase("weather")
	old_settings.mood.sun_brightness = 0.75
	_write(settings_path, old_settings)
	check(settings_file.import_settings(scene, settings_path).is_empty() and not weather.enabled and is_equal_approx(weather.sun.light_energy, 0.75), "legacy settings disable weather and retain the newly imported mood")
	check(weather.disable().is_empty() and is_equal_approx(weather.sun.light_energy, 0.75), "Off is idempotent and never restores a stale mood")
	var finishes: Array = []
	weather.finished.connect(func(name, completed, message): finishes.append([name, completed, message]))
	check(weather.set_preset("sunrise", 0.8).is_empty(), "start a scripted sunrise")
	check(weather.current_look().elevation < 0.0, "Sunrise explicitly starts below the horizon")
	await create_timer(0.2).timeout
	var elevation: float = weather.current_look().elevation
	check(elevation > -7.0 and elevation < 18.0, "sunrise advances continuously")
	scene._toggle_preview_pause()
	var paused_clock: float = weather.clock
	var paused_elapsed: float = weather.elapsed
	await create_timer(0.2).timeout
	check(weather.clock == paused_clock and weather.elapsed == paused_elapsed, "preview pause freezes snowfall and sunrise")
	check(not weather.set_preset("clear_day", 0.0).is_empty(), "paused weather edits fail explicitly")
	scene._toggle_preview_pause()
	await create_timer(0.8).timeout
	check(is_equal_approx(weather.current_look().elevation, 18.0) and finishes.size() == 1 and finishes[0][1], "sunrise reaches morning and completes exactly once")
	await screenshot("weather-sunrise")
	check(weather.set_preset("winter_snow", 2.0).is_empty(), "start a cancellable transition")
	await ticks(3)
	weather.cancel()
	var held: Dictionary = weather.current_look()
	await ticks(3)
	check(weather.current_look() == held and finishes.size() == 2 and not finishes[1][1], "Hold weather cancels exactly once and preserves the current look")
	check(weather.set_preset("clear_day", 2.0).is_empty(), "start a transition before scene restoration")
	weather.reset()
	check(not weather.enabled and finishes.size() == 3 and not finishes[2][1], "scene restoration cancels an outstanding scripted transition")
	var panel = scene.performance_controls
	panel.pressed.emit()
	await ticks(3)
	panel.weather_choice.select(1)
	var line: LineEdit = panel.weather_seconds.get_line_edit()
	line.grab_focus()
	await ticks(1)
	line.text = "7"
	await click(panel.actions.weather_apply)
	check(weather.enabled and weather.preset == "winter_snow" and weather.duration == 7.0, "native Apply commits pending typed duration and selected preset")
	panel.dialog.hide()
	check(weather.disable().is_empty(), "reset before recording")
	var capture = scene.take_capture
	var take_path := prefix + ".json"
	check(capture.start(take_path, scene).is_empty(), "start weather-aware capture")
	await ticks(3)
	check(weather.set_preset("winter_snow", 0.0).is_empty(), "record snowfall cue")
	await create_timer(0.25).timeout
	check(weather.set_snow_strength(0.45).is_empty(), "record a snow-density cue")
	await ticks(3)
	check(weather.set_preset("sunrise", 1.0).is_empty(), "record sunrise cue")
	await create_timer(1.2).timeout
	check(weather.disable().is_empty(), "record Weather Off")
	await ticks(3)
	capture.stop()
	var take = preload("res://take_file.gd").new()
	var export_files: Array[String] = []
	var error: String = take.load_take(take_path, scene)
	check(error.is_empty(), "load v4 weather take: " + error)
	if error.is_empty():
		check(take.data.version == 4 and take.data.weather_track.size() >= 5, "takes retain compact timed weather command anchors")
		var track: Array = take.data.weather_track
		var winter_index := -1
		var sunrise_index := -1
		for index in track.size():
			if winter_index == -1 and track[index].state.enabled and track[index].state.preset == "winter_snow":
				winter_index = index
			if track[index].state.enabled and track[index].state.preset == "sunrise":
				sunrise_index = index
		check(winter_index >= 0 and sunrise_index > winter_index, "weather cue ordering is retained")
		var seek: float = track[winter_index].time + 0.01
		check(take.apply_at(seek, scene).is_empty() and weather.enabled and weather.snow.visible, "seek to recorded snowfall")
		var state := [weather.clock, weather.current_look(), weather.wind_offset, weather.snow_material.get_shader_parameter("camera_position")]
		var wave: float = water.parameters[0].displacement_scale
		await ticks(4)
		check(weather.clock == state[0] and water.parameters[0].displacement_scale == wave, "replay ignores wall-clock weather and does not rescale recorded wave samples")
		check(take.apply_at(take.data.duration, scene).is_empty() and not weather.enabled, "recorded Off restores the base scene")
		check(take.apply_at(track[sunrise_index].time + 0.25, scene).is_empty() and weather.current_look().elevation > -7.0 and weather.current_look().elevation < 18.0, "recorded sunrise reconstructs its transition at arbitrary export time")
		check(take.apply_at(seek, scene).is_empty(), "backward seek to snow")
		check(state == [weather.clock, weather.current_look(), weather.wind_offset, weather.snow_material.get_shader_parameter("camera_position")], "repeated and backward seeks reproduce clock, look, wind and snow camera")
		var invalid: Dictionary = take.data.duplicate(true)
		invalid.weather_track[0].time = 0.1
		_write(settings_path, invalid)
		check(not preload("res://take_file.gd").new().load_take(settings_path, scene).is_empty(), "missing initial weather anchor is rejected")
		invalid = take.data.duplicate(true)
		invalid.weather_track[0].state.duration = -1
		_write(settings_path, invalid)
		check(not preload("res://take_file.gd").new().load_take(settings_path, scene).is_empty(), "malformed weather commands are rejected")
		invalid = take.data.duplicate(true)
		invalid.erase("weather_track")
		_write(settings_path, invalid)
		check(not preload("res://take_file.gd").new().load_take(settings_path, scene).is_empty(), "v4 requires a weather timeline")
		invalid.version = 3
		invalid.settings.erase("weather")
		_write(settings_path, invalid)
		check(preload("res://take_file.gd").new().load_take(settings_path, scene).is_empty(), "legacy v3 takes remain readable without weather")
		weather.reset()
		var exporter = scene.offline_export
		var output := prefix + ".mp4"
		export_files.append(output)
		var status := [""]
		exporter.status_changed.connect(func(message): status[0] = message)
		error = exporter.start(take_path, output, 640, 360, 30, scene)
		check(error.is_empty(), "start actual weather MP4 export: " + error)
		if error.is_empty():
			var deadline := Time.get_ticks_msec() + 180000
			while exporter.active and Time.get_ticks_msec() < deadline:
				await process_frame
			check(not exporter.active and status[0].begins_with("Saved ") and FileAccess.file_exists(output), "weather-aware offline rendering completes: " + status[0])
		if FileAccess.file_exists(output):
			var images: Array[Image] = []
			for at in [lerpf(float(track[winter_index].time), float(track[winter_index + 1].time), 0.5), float(track[sunrise_index].time) + 0.8]:
				var path := prefix + "-frame%d.png" % images.size()
				export_files.append(path)
				var ignored := []
				var code := OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-ss", str(at), "-i", output, "-frames:v", "1", path]), ignored, true)
				check(code == 0, "decode actual exported weather frame")
				if code == 0:
					images.append(Image.load_from_file(path))
			if images.size() == 2:
				var args := OS.get_cmdline_user_args()
				if not args.is_empty():
					check(images[0].save_png(args[0].path_join("weather-export-winter.png")) == OK, "save winter export evidence")
					check(images[1].save_png(args[0].path_join("weather-export-sunrise.png")) == OK, "save sunrise export evidence")
				var winter_color := _sky_average(images[0])
				var sunrise_color := _sky_average(images[1])
				check(winter_color.b > winter_color.r + 0.03 and sunrise_color.r > sunrise_color.b + 0.08, "MP4 retains cool winter and warm sunrise lighting")
				var flakes := 0
				for y in range(10, 110):
					for x in range(5, 635):
						var color := images[0].get_pixel(x, y)
						var isolated := true
						for offset in [Vector2i(-3, 0), Vector2i(3, 0), Vector2i(0, -3), Vector2i(0, 3)]:
							var nearby := images[0].get_pixel(x + offset.x, y + offset.y)
							if color.r <= nearby.r + 0.05 or color.g <= nearby.g + 0.05 or color.b <= nearby.b + 0.05:
								isolated = false
								break
						if isolated:
							flakes += 1
				check(flakes > 3, "MP4 visibly contains isolated snowflakes against the sky, not water foam: %d pixels" % flakes)
	scene.queue_free()
	await process_frame
	if failures == 0:
		for path in [settings_path, take_path, take.audio_path] + export_files:
			if FileAccess.file_exists(path):
				check(DirAccess.remove_absolute(path) == OK, "clean weather test output")
	else:
		print("TEST OUTPUT ", prefix)
	print("Weather presets, controls and reproducible takes: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)


func _write(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _sky_average(image: Image) -> Color:
	var result := Color(0, 0, 0)
	var count := 0
	for y in range(10, 100, 4):
		for x in range(200, 600, 4):
			result += image.get_pixel(x, y)
			count += 1
	return result / count
