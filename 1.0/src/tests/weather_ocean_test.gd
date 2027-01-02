extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func ticks(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame


func spectrum_energy(water: Node) -> float:
	water._update_water(0.0)
	await ticks(water.parameters.size() + 3)
	await RenderingServer.frame_post_draw
	var device := RenderingServer.get_rendering_device()
	var bytes := device.texture_get_data(water.wave_generator.descriptors[&"spectrum"].rid, 0)
	check(not bytes.is_empty(), "read the generated GPU wave spectrum")
	if bytes.is_empty():
		return 0.0
	var image := Image.create_from_data(water.map_size, water.map_size, false, Image.FORMAT_RGBAF, bytes)
	var energy := 0.0
	var travel := 0.0
	for y in range(0, image.get_height(), 2):
		for x in range(0, image.get_width(), 2):
			var amplitude := image.get_pixel(x, y)
			var power := amplitude.r * amplitude.r + amplitude.g * amplitude.g
			check(is_finite(power), "generated wave energy remains finite")
			energy += power
			var k := Vector2(x - water.map_size / 2, y - water.map_size / 2)
			if not k.is_zero_approx():
				travel += -k.normalized().y * power
	check(energy > 0.0 and travel / energy > 0.05, "the generated spectrum favors wave travel toward the shared +X wind")
	return energy


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.island_controls.enabled.button_pressed = false
	var weather = scene.weather
	var water = scene.ocean.get_node("Water")
	water.map_size = 128
	water.set_process(false)
	weather.fixed_step = true
	weather.set_process(false)
	var settings = preload("res://settings_file.gd").new()
	var original: Dictionary = settings.ocean_snapshot(scene)
	var generator: Node = water.wave_generator
	var initial_phase: float = water.parameters[0].time
	check(weather.set_preset("clear_day", 0.0).is_empty(), "enable shared weather wind")
	check(weather.controls_ocean_wind(), "new weather sessions drive the ocean by default")
	check(weather.set_wind(4.0, 90.0).is_empty(), "set a low wind toward +X")
	weather._advance_time(0.25)
	weather._apply()
	check(water.parameters[0].wind_speed == original.cascades[0].wind_speed, "waves do not jump immediately when wind changes")
	weather._advance_time(0.25)
	weather._apply()
	var first_speed: float = water.parameters[0].wind_speed
	check(first_speed > 4.0 and first_speed < original.cascades[0].wind_speed, "waves ease toward the new wind")
	weather._advance_time(0.1)
	weather._apply()
	check(water.parameters[0].wind_speed == first_speed, "spectrum parameters do not change more than twice per second")
	weather._advance_time(20.0)
	weather._apply()
	check(is_equal_approx(water.parameters[0].wind_speed, 4.0) and is_equal_approx(water.parameters[0].wind_direction, -180.0), "waves converge to physical wind speed and the vendor's travel-direction convention")
	check(water.wave_generator == generator and water.parameters[0].time == initial_phase, "weather changes preserve GPU resources, seeds and wave phase")
	for index in water.parameters.size():
		var cascade = water.parameters[index]
		for key in ["fetch_length", "swell", "spread", "detail", "normal_scale"]:
			check(cascade.get(key) == original.cascades[index][key], "weather preserves ocean " + key)
	scene.energy = 0.5
	scene.strength_slider.value = 2.0
	scene._apply_energy()
	var musical_scale: float = scene.baselines[0].displacement * weather.wave_scale * 2.0
	check(is_equal_approx(water.parameters[0].displacement_scale, musical_scale), "music modulation still composes with weather wave amplitude")
	scene.energy = 0.0
	scene._apply_energy()
	check(settings.ocean_snapshot(scene) == original, "ocean snapshots keep legacy cascade wind rather than weather-modulated values")
	scene.ocean_controls.refresh()
	scene.ocean_controls.update_controls()
	check(not scene.ocean_controls.cascade_fields[0].wind_speed.editable, "shared mode disables competing cascade wind controls")
	var low_energy: float = await spectrum_energy(water)
	check(weather.set_wind(20.0, 90.0).is_empty(), "increase shared wind")
	var anchor: Dictionary = weather.settings_snapshot()
	weather._advance_time(20.0)
	weather._apply()
	var high_energy: float = await spectrum_energy(water)
	print("Generated wave energy: low %.6f, high %.6f" % [low_energy, high_energy])
	check(high_energy > low_energy * 2.0 and low_energy > 0.0, "stronger weather wind measurably increases generated wave energy")
	check(is_equal_approx(water.parameters[0].wind_speed, 20.0), "strong wind reaches all wave cascades")
	var live: Array = [water.parameters[0].wind_speed, water.parameters[0].wind_direction]
	check(weather.restore_settings(anchor, true, 20.0).is_empty(), "replay reconstructs the wave response from its recorded anchor")
	check([water.parameters[0].wind_speed, water.parameters[0].wind_direction] == live, "replay seeking reproduces the live spectrum parameters")
	check(weather.restore_settings(anchor, true, 0.0).is_empty() and is_equal_approx(water.parameters[0].wind_speed, 4.0), "backward seeking restores the earlier wave state")
	check(weather.restore_settings(anchor).is_empty(), "exit weather replay")
	check(weather.set_wind(0.0, 90.0).is_empty(), "set calm weather")
	var before_calm: float = water.parameters[0].wind_speed
	weather._advance_time(0.5)
	weather._apply()
	check(water.parameters[0].wind_speed > 0.0 and water.parameters[0].wind_speed < before_calm, "calm wind lets existing waves subside rather than flattening instantly")
	var paused_speed: float = water.parameters[0].wind_speed
	scene._toggle_preview_pause()
	weather._advance_time(2.0)
	weather._apply()
	check(water.parameters[0].wind_speed == paused_speed, "preview pause freezes wave response")
	scene._toggle_preview_pause()
	check(weather.set_preset("winter_snow", 3.0).is_empty(), "start a wind-changing weather transition")
	var changes := 0
	var previous: float = water.parameters[0].wind_speed
	for step in 120:
		weather._advance_time(1.0 / 60.0)
		weather._apply()
		if water.parameters[0].wind_speed != previous:
			changes += 1
			previous = water.parameters[0].wind_speed
	check(changes <= 4 and changes > 0, "preset transitions also limit spectrum changes to two per second")
	var saved: Dictionary = settings._snapshot(scene)
	check(settings._validate(saved, scene).is_empty(), "shared wave response is valid scene state")
	var prefix := ProjectSettings.globalize_path("user://weather-ocean-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var scene_path := prefix + "-scene.json"
	var saved_wind: Array = [water.parameters[0].wind_speed, water.parameters[0].wind_direction]
	check(settings.export_settings(scene, scene_path).is_empty(), "write shared weather and wave response to scene JSON")
	check(weather.disable().is_empty() and settings.import_settings(scene, scene_path).is_empty(), "reload shared weather from the actual scene file")
	check(weather.controls_ocean_wind() and [water.parameters[0].wind_speed, water.parameters[0].wind_direction] == saved_wind, "scene JSON restores the exact wave-response state")
	var malformed: Dictionary = saved.duplicate(true)
	malformed.weather.ocean_base_wind.pop_back()
	malformed.weather.ocean_start_wind.pop_back()
	check(not settings._validate(malformed, scene).is_empty(), "mismatched ocean response state is rejected before scene restoration")
	check(weather.disable().is_empty(), "disable shared weather")
	check(settings.ocean_snapshot(scene) == original, "disabling weather restores original cascade winds")
	check(settings._apply(scene, saved, {}, {}).is_empty() and weather.controls_ocean_wind(), "scene settings restore shared wave control")
	var legacy: Dictionary = saved.duplicate(true)
	for key in ["ocean_wind_enabled", "ocean_base_wind", "ocean_start_wind", "ocean_wind_age", "ocean_start_elapsed"]:
		legacy.weather.erase(key)
	check(settings._apply(scene, legacy, {}, {}).is_empty() and not weather.controls_ocean_wind(), "older scenes keep independent ocean wind")
	check(settings.ocean_snapshot(scene) == original, "older scenes retain their exact cascade settings")
	check(weather.set_ocean_wind_enabled(true).is_empty(), "older scenes can opt into shared weather wind")
	var updated: Dictionary = settings.ocean_snapshot(scene)
	updated.cascades[0].swell = 1.2
	settings.apply_ocean(scene, updated)
	check(water.parameters[0].swell == 1.2 and weather.controls_ocean_wind(), "advanced ocean settings remain usable under shared wind")
	check(weather.set_ocean_wind_enabled(false).is_empty(), "switch to legacy wind mode")
	check(water.parameters[0].wind_speed == original.cascades[0].wind_speed, "switching wind ownership restores the legacy value")
	check(weather.set_ocean_wind_enabled(true).is_empty() and weather.set_wind(12.0, 90.0).is_empty(), "enable live shared wind for take verification")
	var mill = scene.windmill
	check(mill.set_parameter("enabled", true).is_empty() and mill.set_parameter("sails_locked", true).is_empty(), "enable a locked reservoir for take verification")
	mill.state.pressure = 0.5
	weather.fixed_step = false
	weather.set_process(true)
	water.set_process(true)
	var take_path := prefix + "-take.json"
	var capture = scene.take_capture
	check(capture.start(take_path, scene).is_empty(), "capture actual shared wind and reservoir playback")
	await ticks(45)
	var first_frame: Dictionary = capture.performance.frames.back().duplicate(true)
	var first_wind: Array = [water.parameters[0].wind_speed, water.parameters[0].wind_direction]
	check(weather.set_wind(8.0, 180.0).is_empty() and mill.set_parameter("sails_locked", false).is_empty(), "record a wind edit and sail unlock")
	await ticks(45)
	var second_frame: Dictionary = capture.performance.frames.back().duplicate(true)
	var second_wind: Array = [water.parameters[0].wind_speed, water.parameters[0].wind_direction]
	capture.stop()
	var take = preload("res://take_file.gd").new()
	var take_error: String = take.load_take(take_path, scene)
	check(take_error.is_empty(), "load the written weather and reservoir take: " + take_error)
	if take_error.is_empty():
		check(take.apply_at(first_frame.time, scene).is_empty(), "seek to the first recorded wind state")
		check([water.parameters[0].wind_speed, water.parameters[0].wind_direction] == first_wind, "take replay matches the first live ocean spectrum settings")
		check(mill.state.sails_locked and is_equal_approx(mill.state.pressure, first_frame.windmill.pressure), "take replay restores the recorded locked reservoir pressure")
		check(take.apply_at(second_frame.time, scene).is_empty(), "seek past the wind edit and unlock")
		check([water.parameters[0].wind_speed, water.parameters[0].wind_direction] == second_wind, "take replay matches the second live ocean spectrum settings")
		check(not mill.state.sails_locked and is_equal_approx(mill.state.pressure, second_frame.windmill.pressure), "take replay restores the recorded unlocked reservoir pressure")
		check(take.apply_at(first_frame.time, scene).is_empty() and [water.parameters[0].wind_speed, water.parameters[0].wind_direction] == first_wind and mill.state.sails_locked, "backward seeking reproduces ocean wind and sail-lock state")
		for path in [take_path, take.audio_path]:
			if FileAccess.file_exists(path):
				check(DirAccess.remove_absolute(path) == OK, "remove verification take files")
	if FileAccess.file_exists(scene_path):
		check(DirAccess.remove_absolute(scene_path) == OK, "remove verification scene JSON")
	scene.queue_free()
	await process_frame
	print("Shared weather ocean wind: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
