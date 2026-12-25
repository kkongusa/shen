extends SceneTree

const StarSky = preload("res://star_sky.gd")
const PreferencesFile = preload("res://preferences_file.gd")
const TakeFile = preload("res://take_file.gd")

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func image() -> Image:
	for index in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func difference(a: Image, b: Image) -> float:
	var total := 0.0
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			var first := a.get_pixel(x, y)
			var second := b.get_pixel(x, y)
			total += absf(first.r - second.r) + absf(first.g - second.g) + absf(first.b - second.b)
	return total


func visible_pixels(background: Image, value: Image) -> int:
	var count := 0
	for y in range(0, value.get_height(), 2):
		for x in range(0, value.get_width(), 2):
			var change := value.get_pixel(x, y) - background.get_pixel(x, y)
			if maxf(change.r, maxf(change.g, change.b)) > 0.02:
				count += 1
	return count


func peak_near_center(value: Image, radius: int) -> float:
	var peak := 0.0
	var center := Vector2i(value.get_width() / 2, value.get_height() / 2)
	for y in range(center.y - radius, center.y + radius + 1):
		for x in range(center.x - radius, center.x + radius + 1):
			var color := value.get_pixel(x, y)
			peak = maxf(peak, maxf(color.r, maxf(color.g, color.b)))
	return peak


func changing_pixels(a: Image, b: Image) -> Vector2i:
	var counts := Vector2i.ZERO
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			var first := a.get_pixel(x, y)
			var second := b.get_pixel(x, y)
			var change := (second.r + second.g + second.b) - (first.r + first.g + first.b)
			if change > 0.03:
				counts.x += 1
			elif change < -0.03:
				counts.y += 1
	return counts


func gpu_time() -> float:
	var total := 0.0
	for index in 24:
		await process_frame
		if index >= 8:
			total += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
	return total / 16.0


func _run() -> void:
	check(StarSky.validate(StarSky.DEFAULTS).is_empty(), "default star settings validate")
	for date in ["2000-02-29T12:34:56Z", "2024-12-31T23:59:59Z"]:
		check(StarSky.valid_utc(date), "valid UTC timestamp is accepted: " + date)
	for date in ["1900-02-29T12:00:00Z", "2026-04-31T00:00:00Z", "2026-01-01T24:00:00Z", "2026-01-01T00:00:00", "not a date"]:
		check(not StarSky.valid_utc(date), "invalid UTC timestamp is rejected: " + date)
	var coordinates := StarSky.DEFAULTS.duplicate()
	coordinates.utc = "2000-01-01T12:00:00Z"
	check(absf(rad_to_deg(StarSky.sidereal_radians(coordinates)) - 280.46061837) < 0.00001, "J2000 Greenwich sidereal angle matches the astronomical reference")
	coordinates.longitude = 90.0
	check(absf(rad_to_deg(StarSky.sidereal_radians(coordinates)) - 10.46061837) < 0.00001, "east longitude rotates local sidereal time")
	coordinates.elapsed = 3600.0
	check(absf(rad_to_deg(StarSky.sidereal_radians(coordinates)) - 25.50168699) < 0.0001, "one hour advances the sky by a sidereal hour")

	var path := "user://stars-preferences-%d.cfg" % Time.get_ticks_usec()
	var old_path := path + ".old"
	var old_config := ConfigFile.new()
	old_config.set_value("general", "version", 2)
	check(old_config.save(old_path) == OK, "create old preferences without a threshold")
	var old_preferences: Dictionary = PreferencesFile.new().load_preferences(old_path)
	check(old_preferences.has("values") and old_preferences.values.stars_threshold == 0.0, "old preferences retain the full star map")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(old_path))
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = path
	root.add_child(scene)
	await process_frame
	var preferences = scene.general_settings
	var weather = scene.weather
	check(not weather.stars.enabled and not PreferencesFile.DEFAULTS.stars_enabled, "stars default to off")
	preferences.pressed.emit()
	check(not preferences.fields.stars_twinkle.editable, "twinkle is unavailable for disabled texture stars")
	preferences.fields.stars_enabled.button_pressed = true
	preferences.fields.stars_mode.select(1)
	preferences.fields.stars_mode.item_selected.emit(1)
	check(preferences.fields.stars_twinkle.editable, "detailed star mode enables the twinkle control")
	preferences.fields.stars_latitude.value = -16.72
	preferences.fields.stars_longitude.value = -179.17
	preferences.fields.stars_utc.text = "2000-01-01T12:00:00Z"
	preferences.fields.stars_brightness.value = 3.0
	preferences.fields.stars_threshold.value = 45.0
	preferences.fields.stars_twinkle.value = 1.0
	preferences.dialog.confirmed.emit()
	check(weather.stars.enabled and weather.stars.mode == 1 and weather.stars.utc == "2000-01-01T12:00:00Z" and weather.stars.threshold == 45.0, "global star settings are applied")
	var saved: Dictionary = preferences.preferences.load_preferences(path)
	check(saved.values.stars_enabled and saved.values.stars_mode == 1 and saved.values.stars_latitude == -16.72 and saved.values.stars_threshold == 45.0, "global star settings survive reload")
	var invalid: Dictionary = saved.values.duplicate()
	invalid.stars_utc = "2026-02-30T00:00:00Z"
	check(not preferences.preferences.validate(invalid).is_empty(), "invalid global UTC is rejected")
	invalid = saved.values.duplicate()
	invalid.stars_threshold = 101.0
	check(not preferences.preferences.validate(invalid).is_empty(), "out-of-range brightness threshold is rejected")

	check(weather.set_preset("moonlit_night", 0).is_empty(), "enable a dark weather sky")
	check(weather.stars_bound and weather.sky_material.get_shader_parameter("stars_map") != null, "NASA sky textures load")
	var phases: Image = weather.sky_material.get_shader_parameter("stars_phase_map").get_image()
	var sirius_phase := phases.get_pixel(896, 1214)
	var other_phase := phases.get_pixel(950, 1214)
	check(sirius_phase != Color.BLACK and sirius_phase.is_equal_approx(phases.get_pixel(900, 1214)) and other_phase != Color.BLACK and not sirius_phase.is_equal_approx(other_phase), "a star retains one twinkle phase while another has an independent phase")
	check(weather.moon.set_enabled(false).is_empty(), "isolate the stars from the Moon")
	weather.set_paused(true)
	weather.stars.elapsed = 100.0
	preferences.pressed.emit()
	preferences.fields.stars_mode.select(0)
	preferences.dialog.confirmed.emit()
	check(weather.stars.mode == 0 and is_equal_approx(weather.stars.elapsed, 100.0), "changing rendering mode does not rewind the star clock")
	preferences.pressed.emit()
	preferences.fields.stars_mode.select(1)
	preferences.dialog.confirmed.emit()
	weather.stars.elapsed = 0.0
	weather.set_paused(false)
	var settings = scene.SettingsFile.new()
	var snapshot: Dictionary = settings._snapshot(scene)
	check(settings._validate(snapshot, scene).is_empty() and snapshot.weather.stars.mode == 1 and snapshot.weather.stars.threshold == 45.0, "scene settings include star configuration")
	var old_stars: Dictionary = snapshot.duplicate(true)
	old_stars.weather.stars.erase("threshold")
	check(settings._validate(old_stars, scene).is_empty(), "older star settings without a threshold validate")
	check(weather.restore_settings(old_stars.weather).is_empty() and weather.stars.threshold == 0.0, "older star settings retain the full map")
	check(weather.restore_settings(snapshot.weather).is_empty(), "restore threshold after loading old star settings")
	var invalid_scene: Dictionary = snapshot.duplicate(true)
	invalid_scene.weather.stars.latitude = 91.0
	check(not settings._validate(invalid_scene, scene).is_empty(), "invalid scene latitude is rejected")
	invalid_scene = snapshot.duplicate(true)
	invalid_scene.weather.stars.threshold = -1.0
	check(not settings._validate(invalid_scene, scene).is_empty(), "invalid scene threshold is rejected")
	var legacy: Dictionary = snapshot.duplicate(true)
	legacy.weather.erase("stars")
	weather.restore_settings(legacy.weather)
	check(weather.stars.enabled and weather.stars.mode == 1, "legacy scenes retain the global star setting")
	weather.restore_settings(legacy.weather, true)
	check(not weather.stars.enabled, "legacy offline weather does not inherit unrelated current stars")
	weather.restore_settings(snapshot.weather)
	var take_path := "user://stars-take-%d.json" % Time.get_ticks_usec()
	var capture_error: String = scene.take_capture.start(take_path, scene)
	check(capture_error.is_empty(), "start a real take with stars: " + capture_error)
	if capture_error.is_empty():
		await create_timer(0.25).timeout
		var changed: Dictionary = weather.stars.duplicate()
		changed.mode = 0
		changed.animate = true
		changed.threshold = 75.0
		check(weather.set_star_settings(changed).is_empty(), "change star settings during take capture")
		await create_timer(0.25).timeout
		scene.take_capture.stop()
		var take := TakeFile.new()
		var load_error: String = take.load_take(take_path, scene)
		check(load_error.is_empty(), "load a take with star changes: " + load_error)
		if load_error.is_empty():
			check(take.data.weather_track.size() >= 2, "take records star setting changes")
			var replay = load("res://waves1.tscn").instantiate()
			replay.use_preferences = false
			root.add_child(replay)
			await process_frame
			check(settings._apply(replay, take.data.settings, {}, {}).is_empty(), "restore a star take in an offline scene")
			check(take.apply_at(take.data.duration, replay).is_empty() and replay.weather.stars.mode == 0 and replay.weather.stars.animate and replay.weather.stars.threshold == 75.0, "offline playback restores the changed star mode and threshold")
			check(take.apply_at(0.0, replay).is_empty() and replay.weather.stars.mode == 1 and not replay.weather.stars.animate and replay.weather.stars.threshold == 45.0, "backward seeking restores the original star mode and threshold")
			replay.queue_free()
			await process_frame
			DirAccess.remove_absolute(ProjectSettings.globalize_path(take.audio_path))
			DirAccess.remove_absolute(ProjectSettings.globalize_path(take_path))
	weather.restore_settings(snapshot.weather)
	var animated: Dictionary = weather.settings_snapshot()
	animated.stars.animate = true
	animated.stars.elapsed = 0.0
	weather.restore_settings(animated, true, 10.0)
	check(is_equal_approx(weather.stars.elapsed, 10.0), "offline replay advances the configured sky time")
	weather.restore_settings(animated, true, 2.0)
	check(is_equal_approx(weather.stars.elapsed, 2.0), "offline backward seeking restores star time deterministically")
	weather.restore_settings(snapshot.weather)
	weather.set_paused(true)

	scene.get_node("Controls").hide()
	scene.process_mode = Node.PROCESS_MODE_DISABLED
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = Vector3(0, 20, 0)
	camera.fov = 30.0
	camera.look_at(camera.global_position + Vector3.UP, Vector3.FORWARD)
	var material: ShaderMaterial = weather.sky_material
	for key in ["sky_top", "sky_horizon", "cloud_color"]:
		material.set_shader_parameter(key, Color.BLACK)
	material.set_shader_parameter("coverage", 0.0)
	material.set_shader_parameter("moon_enabled", false)
	material.set_shader_parameter("stars_mode", 0)
	material.set_shader_parameter("stars_threshold", 0.0)
	material.set_shader_parameter("stars_enabled", false)
	var empty := await image()
	material.set_shader_parameter("stars_enabled", true)
	material.set_shader_parameter("stars_clock", 0.0)
	var textured := await image()
	var delta := difference(empty, textured)
	var sirius := peak_near_center(textured, 24)
	print("NASA stars: image delta ", delta, ", Sirius center peak ", sirius)
	check(delta > 5.0, "NASA texture produces visible stars")
	check(sirius > 0.1, "Sirius appears near the expected zenith for the configured location and time")
	for mode in [0, 1]:
		material.set_shader_parameter("stars_mode", mode)
		material.set_shader_parameter("stars_clock", 0.0)
		material.set_shader_parameter("stars_threshold", 0.0)
		var unfiltered := await image()
		material.set_shader_parameter("stars_threshold", 40.0)
		var moderate := await image()
		material.set_shader_parameter("stars_threshold", 70.0)
		var strong := await image()
		var all_pixels := visible_pixels(empty, unfiltered)
		var moderate_pixels := visible_pixels(empty, moderate)
		var strong_pixels := visible_pixels(empty, strong)
		print("Star threshold mode ", mode, " visible pixels: ", all_pixels, ", ", moderate_pixels, ", ", strong_pixels)
		check(moderate_pixels < all_pixels * 0.95 and strong_pixels < moderate_pixels * 0.9, "higher thresholds progressively remove dimmer map pixels in mode %d" % mode)
		check(strong_pixels > 0 and peak_near_center(strong, 24) > 0.1, "bright stars remain visible at a high threshold in mode %d" % mode)
	material.set_shader_parameter("stars_mode", 0)
	material.set_shader_parameter("stars_threshold", 0.0)
	var right_ascension := deg_to_rad(101.287155)
	var declination := deg_to_rad(-16.716116)
	var hour_angle := deg_to_rad(20.0)
	var direction := Vector3(-cos(declination) * sin(hour_angle), cos(declination) * cos(hour_angle), -sin(declination))
	camera.look_at(camera.global_position + direction, Vector3.UP)
	material.set_shader_parameter("stars_latitude", 0.0)
	material.set_shader_parameter("stars_sidereal", right_ascension + hour_angle)
	check(peak_near_center(await image(), 24) > 0.1, "Sirius appears at its calculated off-zenith direction")
	camera.look_at(camera.global_position + Vector3.UP, Vector3.FORWARD)
	material.set_shader_parameter("stars_latitude", weather.stars.latitude)
	material.set_shader_parameter("stars_sidereal", StarSky.sidereal_radians(weather.stars))
	textured = await image()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var texture_gpu := await gpu_time()
	material.set_shader_parameter("stars_clock", 1.0)
	var still := await image()
	check(difference(textured, still) < 0.1, "texture mode does not twinkle")
	material.set_shader_parameter("stars_mode", 1)
	material.set_shader_parameter("stars_clock", 0.0)
	var twinkle_gpu := await gpu_time()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), false)
	print("NASA stars GPU ms: texture %.3f, detailed %.3f" % [texture_gpu, twinkle_gpu])
	var twinkle_start := await image()
	material.set_shader_parameter("stars_clock", 1.0)
	var twinkle_end := await image()
	var flicker := difference(twinkle_start, twinkle_end)
	print("Individual star twinkle difference: ", flicker)
	check(flicker > 1.0, "detailed mode independently twinkles the NASA bright stars")
	var changes := changing_pixels(twinkle_start, twinkle_end)
	check(changes.x > 10 and changes.y > 10, "different stars brighten and dim independently")
	material.set_shader_parameter("stars_clock", 0.0)
	check(difference(twinkle_start, await image()) < 0.1, "twinkling is deterministic at a given time")
	material.set_shader_parameter("stars_mode", 0)
	material.set_shader_parameter("coverage", 1.0)
	check(difference(empty, await image()) < delta * 0.05, "weather clouds obscure the stars")
	material.set_shader_parameter("coverage", 0.0)
	material.set_shader_parameter("moon_enabled", true)
	material.set_shader_parameter("moon_direction", Vector3.UP)
	material.set_shader_parameter("moon_view", camera.global_basis.orthonormalized().transposed())
	material.set_shader_parameter("moon_diameter", 10.0)
	material.set_shader_parameter("moon_brightness", 0.0)
	material.set_shader_parameter("moon_glow", 0.0)
	check(peak_near_center(await image(), 8) < 0.05, "the Moon's dark disk occludes stars")
	material.set_shader_parameter("moon_enabled", false)
	weather.sun.global_rotation_degrees = Vector3(-55, 180, 0)
	material.set_shader_parameter("stars_enabled", false)
	var daylight := await image()
	material.set_shader_parameter("stars_enabled", true)
	check(difference(daylight, await image()) < 0.1, "daylight suppresses the star map")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		check(textured.save_png(args[0]) == OK, "save NASA star rendering")
	scene.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("NASA stars: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
