extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func ticks(count: int = 8) -> void:
	for index in count:
		await physics_frame
		await process_frame


func image(title: String) -> Image:
	await ticks()
	await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image()
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		check(result.save_png(args[0].path_join(title + ".png")) == OK, "save Moon render evidence")
	return result


func flux(value: Image, side: int = 0) -> float:
	var center := Vector2i(value.get_width() / 2, value.get_height() / 2)
	var radius := int(value.get_height() * 0.1)
	var background := value.get_pixelv(center + Vector2i(radius, 0)).get_luminance()
	var total := 0.0
	for y in range(center.y - radius, center.y + radius):
		for x in range(center.x - radius, center.x + radius):
			if side == 0 or (side < 0 and x < center.x) or (side > 0 and x >= center.x):
				total += maxf(0.0, value.get_pixel(x, y).get_luminance() - background)
	return total


func isolate_sky(weather: Node) -> void:
	weather.weather_environment.fog_enabled = false
	weather.weather_environment.adjustment_enabled = false
	for key in ["sky_top", "sky_horizon", "cloud_color"]:
		weather.sky_material.set_shader_parameter(key, Color.BLACK)
	weather.sky_material.set_shader_parameter("coverage", 0.0)


func surface_detail(value: Image) -> float:
	var center := Vector2i(value.get_width() / 2, value.get_height() / 2)
	var radius := int(value.get_height() * 0.03)
	var variation := 0.0
	var energy := 0.0
	for y in range(center.y - radius, center.y + radius):
		for x in range(center.x - radius, center.x + radius):
			var brightness := value.get_pixel(x, y).get_luminance()
			energy += brightness
			var neighbours := value.get_pixel(x - 1, y).get_luminance() + value.get_pixel(x + 1, y).get_luminance() + value.get_pixel(x, y - 1).get_luminance() + value.get_pixel(x, y + 1).get_luminance()
			variation += absf(4.0 * brightness - neighbours)
	return variation / maxf(energy, 0.00001)


func disk_color(value: Image) -> Color:
	var result := Color(0, 0, 0)
	var center := Vector2i(value.get_width() / 2, value.get_height() / 2)
	var radius := int(value.get_height() * 0.03)
	for y in range(center.y - radius, center.y + radius):
		for x in range(center.x - radius, center.x + radius):
			result += value.get_pixel(x, y)
	return result / (radius * radius * 4)


func water_change(value: Image, baseline: Image) -> Color:
	var result := Color(0, 0, 0)
	var count := 0
	for y in range(int(value.get_height() * 0.55), value.get_height() - 10, 4):
		for x in range(10, value.get_width() - 10, 4):
			var a := value.get_pixel(x, y)
			var b := baseline.get_pixel(x, y)
			result += Color(maxf(0.0, a.r - b.r), maxf(0.0, a.g - b.g), maxf(0.0, a.b - b.b))
			count += 1
	return result / count


func disk_bounds(value: Image, center: Vector2, extent: float) -> Rect2i:
	var first := value.get_size()
	var last := Vector2i(-1, -1)
	for y in range(maxi(0, int(center.y - extent)), mini(value.get_height(), int(center.y + extent))):
		for x in range(maxi(0, int(center.x - extent)), mini(value.get_width(), int(center.x + extent))):
			if value.get_pixel(x, y).get_luminance() > 0.05:
				first = first.min(Vector2i(x, y))
				last = last.max(Vector2i(x, y))
	return Rect2i(first, last - first + Vector2i.ONE) if last.x >= 0 else Rect2i()


func projection(scene: Node) -> void:
	var moon = scene.weather.moon
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var water = scene.ocean.get_node("Water")
	var original: Dictionary = moon.snapshot()
	var pose := camera.global_transform
	var original_fov := camera.fov
	var original_size := root.size
	var water_visible: bool = water.visible
	water.hide()
	var parameters := {"phase": 0.5, "diameter": 6.0, "detail": 0.0, "earthshine": 0.2}
	for key in parameters:
		check(moon.set_parameter(key, parameters[key]).is_empty(), "isolate lunar projection")
	isolate_sky(scene.weather)
	for sample in [
		["center", 80.0, Vector3.ZERO, Vector2i(1440, 900)],
		["left", 80.0, Vector3(0, 50, 0), Vector2i(1440, 900)],
		["right", 80.0, Vector3(0, -50, 0), Vector2i(1440, 900)],
		["up", 80.0, Vector3(32, 0, 0), Vector2i(1440, 900)],
		["down", 80.0, Vector3(-32, 0, 0), Vector2i(1440, 900)],
		["diagonal-roll", 80.0, Vector3(10, 35, 30), Vector2i(1440, 900)],
		["zoom", 40.0, Vector3.ZERO, Vector2i(1440, 900)],
		["square", 80.0, Vector3(0, 30, 0), Vector2i(900, 900)],
	]:
		root.size = sample[3]
		camera.fov = sample[1]
		var angles: Vector3 = sample[2]
		camera.global_transform = Transform3D(pose.basis * Basis.from_euler(angles * PI / 180.0), pose.origin)
		var frame := await image("moon-projection-" + sample[0])
		var center := camera.unproject_position(camera.global_position + moon.global_basis.z * 10000.0)
		var diameter := root.size.y * camera.get_camera_projection().y.y * tan(deg_to_rad(moon.state.diameter * 0.5))
		var bounds := disk_bounds(frame, center, diameter * 3.0)
		print("Moon projection %s: %s px, expected %.2f px at %s" % [sample[0], bounds.size, diameter, center])
		check(bounds.has_area() and absi(bounds.size.x - bounds.size.y) <= 2, sample[0] + ": Full Moon remains round while the camera turns")
		check(absf(bounds.size.x - diameter) <= 2.0 and absf(bounds.size.y - diameter) <= 2.0, sample[0] + ": apparent diameter depends on FOV, not position in the frame")
		check(Vector2(bounds.get_center()).distance_to(center) <= 2.0, sample[0] + ": lunar center remains at its projected world direction")
	camera.global_position += Vector3(1500, 300, -2000)
	var moved := await image("moon-projection-translated")
	var center := camera.unproject_position(camera.global_position + moon.global_basis.z * 10000.0)
	var diameter := root.size.y * camera.get_camera_projection().y.y * tan(deg_to_rad(moon.state.diameter * 0.5))
	var moved_bounds := disk_bounds(moved, center, diameter * 3.0)
	check(Vector2(moved_bounds.size).distance_to(Vector2(diameter, diameter)) <= 3.0 and Vector2(moved_bounds.get_center()).distance_to(center) <= 2.0, "camera translation does not introduce lunar parallax or size changes")
	root.size = original_size
	camera.fov = 80.0
	check(moon.set_parameter("brightness", 0.0).is_empty() and moon.set_parameter("glow", 0.15).is_empty(), "isolate lunar halo projection")
	isolate_sky(scene.weather)
	var halo_size := Vector2i.ZERO
	for yaw in [0.0, 40.0]:
		camera.global_transform = Transform3D(pose.basis * Basis(Vector3.UP, deg_to_rad(yaw)), pose.origin)
		var halo := await image("moon-halo-projection-%s" % yaw)
		center = camera.unproject_position(camera.global_position + moon.global_basis.z * 10000.0)
		var bounds := disk_bounds(halo, center, 200.0)
		check(bounds.has_area() and absi(bounds.size.x - bounds.size.y) <= 2, "lunar halo stays round away from the screen center")
		if yaw == 0.0:
			halo_size = bounds.size
		else:
			check(bounds.size.distance_to(halo_size) <= 3.0, "lunar halo does not swell as the camera turns")
	camera.global_transform = Transform3D(pose.basis * Basis(Vector3.UP, PI), pose.origin)
	var behind := await image("moon-projection-behind")
	check(disk_bounds(behind, Vector2(root.size) * 0.5, root.size.x).size == Vector2i.ZERO, "Moon and halo behind the camera never wrap into view")
	camera.global_transform = pose
	camera.fov = original_fov
	water.visible = water_visible
	moon.restore(original, 0.0)
	scene.weather._apply()
	isolate_sky(scene.weather)


func appearance(scene: Node, settings_file: RefCounted, settings_path: String) -> void:
	var weather = scene.weather
	var moon = weather.moon
	var original: Dictionary = moon.snapshot()
	var diagnostic_shader: Shader = weather.sky_material.shader
	check(not moon.set_parameter("softness", -1.0).is_empty() and not moon.set_parameter("haze", INF).is_empty(), "invalid lunar atmosphere parameters fail explicitly")
	check(not moon.set_color("color", Color(NAN, 1, 1)).is_empty() and not moon.set_palette("unknown").is_empty(), "invalid colors and palettes fail explicitly")
	check(moon.set_parameter("phase", 0.5).is_empty(), "isolate Full Moon surface detail")
	var details: Array[float] = []
	for sample in [[1.0, 0.0], [0.0, 0.0], [1.0, 4.0], [0.6, 1.0]]:
		check(moon.set_parameter("detail", sample[0]).is_empty() and moon.set_parameter("softness", sample[1]).is_empty(), "set lunar contrast and softness")
		isolate_sky(weather)
		details.append(surface_detail(await image("moon-detail-%s-softness-%s" % [sample[0], sample[1]])))
	print("Lunar surface detail: sharp %.5f, smooth %.5f, blurred %.5f, default %.5f" % details)
	check(details[1] < details[0] * 0.2, "detail control measurably removes crater contrast without removing spherical phase shading")
	check(details[2] < details[0] * 0.7 and details[3] < details[0] * 0.8, "softness and gentler defaults measurably reduce high-frequency lunar detail")
	check(moon.set_parameter("haze", 0.1).is_empty(), "configure atmospheric optical depth")
	var high_transmission: float = moon.transmission()
	check(moon.set_parameter("elevation", 1.0).is_empty() and moon.transmission() < high_transmission * 0.2, "air-mass attenuation grows close to the horizon")
	check(moon.set_parameter("elevation", 20.0).is_empty() and moon.set_parameter("haze", 0.0).is_empty(), "restore isolated clear atmosphere")
	check(moon.set_palette("Blood red").is_empty(), "apply linked Blood red palette")
	isolate_sky(weather)
	var red := disk_color(await image("moon-blood-red"))
	check(red.r > red.g * 3.0 and red.r > red.b * 5.0, "rendered lunar disk supports deep red rather than merely a colored UI swatch")
	check(moon.light.light_color.is_equal_approx(moon.PALETTES["Blood red"]) and moon.color_for("glow_color").is_equal_approx(moon.PALETTES["Blood red"]), "linked tint colors both glow and directional moonlight")
	check(not moon.set_color("glow_color", Color.BLUE).is_empty(), "independent glow edits while linked report an explicit error")
	check(moon.set_link_colors(false).is_empty() and moon.color_for("glow_color").is_equal_approx(moon.PALETTES["Blood red"]), "unlinking preserves the currently visible color")
	check(moon.set_color("glow_color", Color.BLUE).is_empty() and moon.set_color("light_color", Color.GREEN).is_empty() and moon.set_parameter("glow", 3.0).is_empty(), "compose independent glow and scene-light tints")
	isolate_sky(weather)
	var mixed := await image("moon-independent-colors")
	var halo := mixed.get_pixel(mixed.get_width() / 2 + 100, mixed.get_height() / 2)
	check(halo.b > halo.r + 0.1 and moon.light.light_color == Color.GREEN, "blue halo and green scene light remain independent of the red disk")
	check(settings_file.export_settings(scene, settings_path).is_empty(), "export lunar detail, atmosphere and color settings")
	var saved: Dictionary = moon.snapshot()
	check(moon.reset_appearance().is_empty() and settings_file.import_settings(scene, settings_path).is_empty(), "import lunar appearance settings")
	for key in moon.LEGACY_APPEARANCE:
		if key in moon.COLOR_KEYS:
			var values: Array = saved[key]
			check(moon.color_for(key).is_equal_approx(Color(values[0], values[1], values[2])), "settings round-trip lunar " + key)
		elif key == "link_colors":
			check(moon.state[key] == saved[key], "settings preserve independent color mode")
		else:
			check(is_equal_approx(moon.state[key], saved[key]), "settings round-trip lunar " + key)
	var anchor: Dictionary = weather.settings_snapshot()
	for field in ["detail", "color", "link_colors"]:
		var invalid := anchor.duplicate(true)
		invalid.moon[field] = "invalid"
		check(not weather.validate_settings(invalid).is_empty(), "malformed serialized lunar appearance is rejected: " + field)
	var old := anchor.duplicate(true)
	for field in moon.LEGACY_APPEARANCE:
		old.moon.erase(field)
	check(weather.validate_settings(old).is_empty(), "original Moon snapshots remain readable without appearance fields")
	weather.restore_settings(old, true)
	check(moon.state.detail == 1.0 and moon.state.softness == 0.0 and moon.state.haze == 0.0 and not moon.state.link_colors, "old recordings retain their original sharp, clear lunar appearance and independent lighting")
	weather.restore_settings(anchor)
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var old_camera := camera.global_transform
	camera.look_at(camera.global_position + Vector3.FORWARD, Vector3.UP)
	check(moon.set_parameter("glow", 0.0).is_empty() and moon.set_parameter("light_energy", 0.0).is_empty(), "isolate direct lunar scene lighting")
	isolate_sky(weather)
	var unlit := await image("moon-unlit-water")
	check(moon.set_parameter("light_energy", 0.2).is_empty() and moon.set_color("light_color", Color.RED).is_empty(), "apply red moonlight to the scene")
	isolate_sky(weather)
	var red_water := water_change(await image("moon-red-water"), unlit)
	check(moon.set_color("light_color", Color.GREEN).is_empty(), "apply green moonlight independently")
	isolate_sky(weather)
	var green_water := water_change(await image("moon-green-water"), unlit)
	print("Moonlit water RGB change: red %s, green %s" % [red_water, green_water])
	check(red_water.r > 0.0001 and red_water.r > red_water.g * 2.0 and red_water.r > red_water.b * 2.0, "red scene moonlight actually colors ocean lighting")
	check(green_water.g > 0.0001 and green_water.g > green_water.r * 2.0 and green_water.g > green_water.b * 2.0, "independent green moonlight actually colors ocean lighting")
	camera.global_transform = old_camera
	moon.restore(original, 0.0)
	weather._apply()
	weather.sky_material.shader = diagnostic_shader
	isolate_sky(weather)


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await ticks(2)
	scene.island_controls.enabled.button_pressed = false
	scene.ambient_volume_slider.value = 0.0
	scene.ocean.get_node("Water").map_size = 128
	scene.ocean.get_node("Water/WaterSprayEmitter").hide()
	var weather = scene.weather
	var moon = weather.moon
	var settings_file = preload("res://settings_file.gd").new()
	var prefix := ProjectSettings.globalize_path("user://moon-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var settings_path := prefix + "-settings.json"
	check(not moon.state.enabled and not moon.light.visible, "Moon is opt-in in existing scenes")
	check(not moon.start_motion("rise", 3.0).is_empty(), "motion while weather is Off reports an error")
	check(not moon.set_parameter("phase", NAN).is_empty() and not moon.set_parameter("diameter", 0.0).is_empty(), "non-finite and out-of-range Moon parameters fail explicitly")
	check(not moon.set_parameter("lower", 50.0).is_empty() and not moon.set_parameter("unknown", 1.0).is_empty(), "invalid endpoints and unknown parameters fail explicitly")
	check(weather.set_preset("moonlit_night", 0.0).is_empty() and moon.state.enabled, "night look enables the Moon")
	check(weather.sun.light_energy == 0.0 and weather.sun.global_basis.z.y < 0.0, "night look removes direct sunlight")
	check(moon.light.visible and moon.light.light_energy > 0.02, "above-horizon Full Moon provides configured directional moonlight")
	check(moon.set_parameter("phase", 0.0).is_empty() and moon.light.light_energy < 0.000001, "New Moon produces no direct moonlight")
	check(moon.set_parameter("phase", 0.5).is_empty(), "restore Full Moon")
	check(moon.set_parameter("lower", -4.0).is_empty() and moon.set_parameter("upper", 20.0).is_empty(), "configure Moon trajectory endpoints")
	check(moon.start_motion("rise", 10.0).is_empty(), "start timed Moonrise")
	await create_timer(0.2).timeout
	check(moon.elevation() > -4.0 and moon.elevation() < 20.0, "Moonrise actually advances")
	var moving_anchor: Dictionary = weather.settings_snapshot()
	moving_anchor.moon.duration = 10.0
	moving_anchor.moon.elapsed = 1.0
	weather.restore_settings(moving_anchor, true, 0.2)
	var seek_elevation: float = moon.elevation()
	check(is_equal_approx(moon.state.elapsed, float(moving_anchor.moon.elapsed) + 0.2), "replay analytically advances an unheld Moon trajectory")
	weather.restore_settings(moving_anchor, true, 0.1)
	check(moon.elevation() < seek_elevation, "backward replay seeks move Moonrise backward")
	weather.restore_settings(moving_anchor, true, 0.2)
	check(is_equal_approx(moon.elevation(), seek_elevation), "repeated Moon motion seeks reproduce the exact pose")
	weather.restore_settings(moving_anchor)
	scene._toggle_preview_pause()
	var elapsed: float = moon.state.elapsed
	await create_timer(0.15).timeout
	check(moon.state.elapsed == elapsed and not moon.set_parameter("phase", 0.1).is_empty(), "preview pause freezes Moon motion and rejects edits")
	scene._toggle_preview_pause()
	check(moon.start_motion("set", 8.0, 0.5, true).is_empty() and is_equal_approx(moon.elevation(), 8.0), "scrub and hold Moonset with eased custom endpoints")
	check(not moon.start_motion("bad", 1.0).is_empty() and not moon.start_motion("rise", 0.0, 0.5, true).is_empty(), "invalid motion and zero-duration scrub fail explicitly")
	await ticks(3)
	check(is_equal_approx(moon.elevation(), 8.0), "held Moon motion ignores wall time")
	check(settings_file.export_settings(scene, settings_path).is_empty(), "export Moon settings")
	var saved: Dictionary = moon.snapshot()
	check(moon.reset_settings().is_empty() and settings_file.import_settings(scene, settings_path).is_empty(), "import Moon scene settings")
	check(moon.state == saved, "settings preserve every Moon control and exact held motion")
	var anchor: Dictionary = weather.settings_snapshot()
	weather.restore_settings(anchor, true, 2.0)
	check(moon.state == saved and not moon.resume_motion().is_empty(), "held replay preserves Moon pose and prevents edits")
	weather.restore_settings(anchor)
	check(moon.resume_motion().is_empty(), "resume held Moonset")
	await ticks(3)
	check(moon.elevation() < 8.0, "resumed Moonset descends")
	check(moon.set_parameter("elevation", 15.0).is_empty() and moon.state.motion == "idle", "manual elevation exits motion without moving the camera")
	check(moon.start_motion("set", 0.0).is_empty() and is_equal_approx(moon.elevation(), -4.0), "instant Moonset reaches the lower endpoint")
	var invalid := anchor.duplicate(true)
	invalid.moon.phase = 1.1
	check(not weather.validate_settings(invalid).is_empty(), "invalid serialized phase is rejected")
	invalid = anchor.duplicate(true)
	invalid.moon.held = "yes"
	check(not weather.validate_settings(invalid).is_empty(), "malformed serialized Moon state is rejected")
	var legacy := anchor.duplicate(true)
	legacy.erase("moon")
	check(weather.validate_settings(legacy).is_empty(), "older weather snapshots remain readable")
	weather.restore_settings(legacy, true)
	check(moon.state == moon.DEFAULTS and not moon.light.visible, "legacy replay does not inherit a later Moon")
	weather.restore_settings(anchor)
	var panel = scene.performance_controls
	panel.pressed.emit()
	await ticks(2)
	panel.moon_phase_choice.select(2)
	panel.moon_phase_choice.item_selected.emit(2)
	check(is_equal_approx(moon.state.phase, 0.25), "phase preset selects actual first-quarter geometry")
	panel.sun_sliders.moon_phase.value = 75.0
	check(is_equal_approx(moon.state.phase, 0.75) and moon.phase_name() == "Last quarter", "phase slider controls the continuous lunar cycle")
	panel.moon_motion_choice.select(0)
	panel.moon_seconds.value = 5.0
	panel.sun_sliders.moon_progress.value = 50.0
	panel.actions.moon_preview.pressed.emit()
	check(moon.state.held and moon.state.motion == "rise" and is_equal_approx(moon.state.duration, 5.0), "Moon preview controls hold the selected timed motion")
	panel.actions.moon_resume.pressed.emit()
	check(not moon.state.held, "Moon Resume button resumes the preview")
	panel.sun_sliders.moon_detail.value = 0.3
	check(is_equal_approx(moon.state.detail, 0.3), "native surface-detail slider updates the model")
	panel.actions["moon_palette_Blood red"].pressed.emit()
	check(moon.state.link_colors and panel.moon_colors.glow_color.disabled and panel.moon_colors.color.color.is_equal_approx(moon.PALETTES["Blood red"]), "palette controls update linked pickers without changing motion")
	panel.toggles.moon_link_colors.button_pressed = false
	panel.moon_colors.glow_color.color = Color.BLUE
	panel.moon_colors.glow_color.color_changed.emit(Color.BLUE)
	check(moon.color_for("glow_color") == Color.BLUE and not panel.moon_colors.glow_color.disabled, "unlinked native color picker edits the actual halo")
	panel.actions.moon_appearance_reset.pressed.emit()
	check(is_equal_approx(moon.state.detail, 0.6) and moon.state.link_colors and moon.state.motion == "rise", "appearance reset preserves lunar motion and restores gentler defaults")
	var scroll: ScrollContainer = panel.dialog.find_children("*", "ScrollContainer", true, false)[0]
	scroll.ensure_control_visible(panel.numbers.moon_phase)
	await image("moon-controls")
	scroll.ensure_control_visible(panel.numbers.moon_softness)
	await image("moon-appearance-controls")
	scene._toggle_preview_pause()
	panel._refresh()
	check(not panel.numbers.moon_phase.editable and panel.actions.moon_start.disabled and panel.moon_phase_choice.disabled, "Moon controls lock during preview pause")
	check(panel.moon_colors.color.disabled and not panel.numbers.moon_haze.editable and panel.actions.moon_appearance_reset.disabled and not moon.set_color("color", Color.RED).is_empty(), "lunar appearance UI and script commands obey preview pause")
	scene._toggle_preview_pause()
	panel.dialog.hide()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var old_mode: int = scene.process_mode
	scene.process_mode = Node.PROCESS_MODE_DISABLED
	scene.get_node("Controls").hide()
	var production_shader: Shader = weather.sky_material.shader
	var diagnostic_shader := Shader.new()
	# Measure phase illumination against exact black, without output debanding noise.
	diagnostic_shader.code = production_shader.code.replace("render_mode use_debanding;", "")
	weather.sky_material.shader = diagnostic_shader
	check(moon.set_parameter("direction", 0.0).is_empty() and moon.set_parameter("elevation", 20.0).is_empty(), "compose Moon in world space")
	check(moon.set_parameter("diameter", 4.0).is_empty() and moon.set_parameter("glow", 0.0).is_empty() and moon.set_parameter("earthshine", 0.0).is_empty() and moon.set_parameter("light_energy", 0.0).is_empty(), "isolate lunar disk and phase from halo and scene lighting")
	check(moon.set_parameter("brightness", 3.0).is_empty(), "set test disk brightness")
	check(moon.set_parameter("haze", 0.0).is_empty() and moon.set_parameter("detail", 1.0).is_empty() and moon.set_parameter("softness", 0.0).is_empty(), "isolate phase geometry from atmospheric attenuation")
	camera.global_position = Vector3(0, 10, 0)
	camera.fov = 30.0
	camera.look_at(camera.global_position + moon.global_basis.z, Vector3.UP)
	var phase_images: Array[Image] = []
	for phase in [0.0, 0.125, 0.25, 0.5, 0.75]:
		check(moon.set_parameter("phase", phase).is_empty(), "set lunar cycle fraction")
		isolate_sky(weather)
		phase_images.append(await image("moon-phase-%s" % phase))
	var full := flux(phase_images[3])
	print("Lunar phase flux: new %.2f, crescent %.2f, quarter %.2f, full %.2f, last %.2f" % [
		flux(phase_images[0]), flux(phase_images[1]), flux(phase_images[2]), full, flux(phase_images[4]),
	])
	check(full > 100.0 and flux(phase_images[0]) < full * 0.001, "textured Full Moon is visible and New Moon has no directly lit hemisphere")
	check(flux(phase_images[1]) > full * 0.01 and flux(phase_images[1]) < full * 0.15, "crescent uses spherical illumination rather than a resized disk")
	check(flux(phase_images[2]) > full * 0.2 and flux(phase_images[2]) < full * 0.5, "quarter phase has the expected approximate Lambertian phase brightness")
	check(flux(phase_images[2], 1) > flux(phase_images[2], -1) * 5.0 and flux(phase_images[4], -1) > flux(phase_images[4], 1) * 5.0, "waxing and waning illuminate opposite hemispheres")
	await projection(scene)
	await appearance(scene, settings_file, settings_path)
	check(moon.set_parameter("roll", 180.0).is_empty(), "rotate the lunar pole")
	isolate_sky(weather)
	var rolled := await image("moon-tilted")
	check(flux(rolled, 1) > flux(rolled, -1) * 5.0, "tilt rotates the texture and illuminated limb together")
	check(moon.set_parameter("roll", 0.0).is_empty() and moon.set_parameter("phase", 0.5).is_empty() and moon.set_parameter("elevation", 0.0).is_empty(), "place a Full Moon on the horizon")
	isolate_sky(weather)
	camera.look_at(camera.global_position + Vector3.FORWARD, Vector3.UP)
	var half_set := await image("moon-half-set")
	var upper := 0.0
	for y in range(half_set.get_height() / 2 - 80, half_set.get_height() / 2 + 80):
		for x in range(half_set.get_width() / 2 - 80, half_set.get_width() / 2 + 80):
			if y < half_set.get_height() / 2:
				upper += half_set.get_pixel(x, y).get_luminance()
	check(upper > full * 0.35 and upper < full * 0.65, "Moon sets progressively with half the disk above the waterline")
	check(not moon.light.visible, "Moonlight is off at and below the horizon")
	check(moon.set_parameter("elevation", -4.0).is_empty(), "set Moon fully below the horizon")
	isolate_sky(weather)
	var below := await image("moon-below-horizon")
	var sky_light := 0.0
	for y in range(below.get_height() / 2 - 80, below.get_height() / 2):
		for x in range(below.get_width() / 2 - 80, below.get_width() / 2 + 80):
			sky_light = maxf(sky_light, below.get_pixel(x, y).get_luminance())
	check(sky_light < 0.001, "no lunar disk remains once its upper limb is below the waterline: %.5f" % sky_light)
	weather.sky_material.shader = production_shader
	scene.process_mode = old_mode
	check(moon.set_parameter("elevation", 20.0).is_empty() and moon.set_parameter("brightness", 2.0).is_empty(), "frame the Moon for recording")
	camera.look_at(camera.global_position + moon.global_basis.z, Vector3.UP)
	var take_path := prefix + ".json"
	check(scene.take_capture.start(take_path, scene).is_empty(), "capture a Moon performance")
	await create_timer(0.4).timeout
	check(moon.set_parameter("phase", 0.25).is_empty(), "record a phase change")
	check(moon.set_palette("Blood red").is_empty() and moon.set_parameter("detail", 0.2).is_empty() and moon.set_parameter("softness", 2.0).is_empty() and moon.set_parameter("haze", 0.1).is_empty(), "record a softened red lunar appearance")
	await create_timer(0.4).timeout
	check(moon.start_motion("rise", 2.0, 0.5, true).is_empty(), "record a held Moonrise")
	await create_timer(0.2).timeout
	scene.take_capture.stop()
	var take = preload("res://take_file.gd").new()
	var error: String = take.load_take(take_path, scene)
	check(error.is_empty(), "load recorded Moon take: " + error)
	var outputs: Array[String] = []
	if error.is_empty():
		check(take.apply_at(0.2, scene).is_empty() and is_equal_approx(moon.state.phase, 0.5), "seek to Full Moon")
		check(take.apply_at(0.6, scene).is_empty() and is_equal_approx(moon.state.phase, 0.25), "seek to quarter Moon")
		check(is_equal_approx(moon.state.detail, 0.2) and is_equal_approx(moon.state.softness, 2.0) and moon.color_for("color").is_equal_approx(moon.PALETTES["Blood red"]), "offline replay reconstructs detail and linked lunar colors")
		check(take.apply_at(0.9, scene).is_empty() and moon.state.held and is_equal_approx(moon.elevation(), 8.0), "seek into held Moonrise")
		check(take.apply_at(0.2, scene).is_empty() and is_equal_approx(moon.state.phase, 0.5), "backward seek restores lunar phase without wall-clock drift")
		check(moon.color_for("color") == Color.WHITE and moon.state.detail == 1.0, "backward seek restores original lunar detail and tint")
		weather.reset()
		var output := prefix + ".mp4"
		outputs.append(output)
		var status := [""]
		scene.offline_export.status_changed.connect(func(text): status[0] = text)
		error = scene.offline_export.start(take_path, output, 640, 360, 30, scene)
		check(error.is_empty(), "render actual Moon MP4: " + error)
		if error.is_empty():
			var deadline := Time.get_ticks_msec() + 150000
			while scene.offline_export.active and Time.get_ticks_msec() < deadline:
				await process_frame
			check(not scene.offline_export.active and status[0].begins_with("Saved "), "Moon MP4 export completes: " + status[0])
			var exported: Array[Image] = []
			for at in [0.2, 0.6]:
				var path := prefix + "-%s.png" % at
				outputs.append(path)
				var ignored := []
				var code := OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-ss", str(at), "-i", output, "-frames:v", "1", path]), ignored, true)
				check(code == 0, "decode Moon export frame")
				if code == 0:
					exported.append(Image.load_from_file(path))
			if exported.size() == 2:
				print("Exported lunar flux: full %.2f, quarter %.2f" % [flux(exported[0]), flux(exported[1])])
				check(flux(exported[0]) > 5.0 and flux(exported[1]) < flux(exported[0]) * 0.75, "MP4 visibly reproduces the recorded Full-to-quarter phase change")
				var export_red := disk_color(exported[1])
				check(export_red.r > export_red.g * 2.0 and export_red.r > export_red.b * 2.0, "actual MP4 preserves the recorded red lunar tint")
	scene.queue_free()
	await process_frame
	if failures == 0:
		for path in [settings_path, take_path, take.audio_path] + outputs:
			if FileAccess.file_exists(path):
				check(DirAccess.remove_absolute(path) == OK, "clean Moon test fixture")
	else:
		print("TEST OUTPUT ", prefix)
	print("Textured Moon phases, motion, controls and reproducible export: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
