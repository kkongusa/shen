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


func water_difference(first: Image, second: Image) -> Vector2:
	var total := 0.0
	var peak := 0.0
	var count := 0
	for y in range(first.get_height() / 2 + 20, first.get_height() - 20, 3):
		for x in range(20, first.get_width() - 20, 3):
			var a := first.get_pixel(x, y)
			var b := second.get_pixel(x, y)
			var difference := maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))
			total += difference
			peak = maxf(peak, difference)
			count += 1
	return Vector2(total / count, peak)


func direct_water_lighting(scene: Node) -> void:
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var sun: DirectionalLight3D = scene.weather.sun
	var old_camera := camera.global_transform
	var old_sun := sun.global_transform
	var old_color := sun.light_color
	var old_energy := sun.light_energy
	var old_visible := sun.visible
	var old_environment: Environment = scene.weather.world.environment
	var old_mode := scene.process_mode
	scene.process_mode = Node.PROCESS_MODE_DISABLED
	scene.get_node("Controls").hide()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.06, 0.08, 0.12)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.2
	scene.weather.world.environment = environment
	camera.global_position = Vector3(0, 10, 0)
	camera.look_at(camera.global_position + Vector3.FORWARD, Vector3.UP)
	scene.ocean._physics_process(0.0)
	sun.hide()
	await ticks(8)
	await RenderingServer.frame_post_draw
	var baseline := root.get_texture().get_image()
	var images: Array[Image] = []
	for sample in [[5.0, 1.0], [5.0, 0.001], [-1.0, 1.0], [-5.0, 1.0], [-7.0, 1.0]]:
		sun.show()
		sun.light_color = Color(1.0, 0.25, 0.05)
		sun.light_energy = sample[1]
		sun.global_rotation_degrees = Vector3(-sample[0], 180, 0)
		await ticks(5)
		await RenderingServer.frame_post_draw
		images.append(root.get_texture().get_image())
		await screenshot("weather-direct-sun-%s-%s" % [sample[0], sample[1]])
	var above := water_difference(images[0], baseline)
	var dimmed := water_difference(images[1], baseline)
	print("Direct ocean lighting: daylight %s, dimmed %s" % [above, dimmed])
	check(above.x > 0.005, "above-horizon sun still produces a visible glitter path")
	check(dimmed.x < above.x * 0.05, "ocean specular respects directional light energy")
	for index in range(2, images.size()):
		var difference := water_difference(images[index], baseline)
		print("Below-horizon ocean lighting %d: %s" % [index, difference])
		check(difference.x < 0.001 and difference.y < 0.02, "no direct sun glitter or hourglass remains below the horizon")
	sun.global_rotation_degrees = Vector3(-5, 180, 0)
	sun.light_energy = 1.0
	sun.light_color = Color.RED
	await ticks(5)
	await RenderingServer.frame_post_draw
	var red_image := root.get_texture().get_image()
	var red_change := Vector2.ZERO
	var minimum_red := 0.0
	var count := 0
	for y in range(red_image.get_height() / 2 + 20, red_image.get_height() - 20, 6):
		for x in range(20, red_image.get_width() - 20, 6):
			var a := red_image.get_pixel(x, y)
			var b := baseline.get_pixel(x, y)
			red_change += Vector2(a.r - b.r, absf(a.b - b.b))
			minimum_red = minf(minimum_red, a.r - b.r)
			count += 1
	red_change /= count
	check(red_change.x > 0.005 and red_change.y < 0.001, "sun glitter takes the light color rather than remaining white")
	check(minimum_red >= -0.005, "wave lighting stays nonnegative on back-facing normal-map slopes")
	sun.global_rotation_degrees = Vector3(7, 180, 0)
	var point := OmniLight3D.new()
	point.omni_range = 60.0
	point.light_energy = 5.0
	point.light_color = Color(0.1, 0.5, 1.0)
	scene.add_child(point)
	point.global_position = Vector3(0, 8, -20)
	await ticks(5)
	await RenderingServer.frame_post_draw
	check(water_difference(root.get_texture().get_image(), baseline).x > 0.005, "local lights can illuminate water while the sun is below the horizon")
	point.queue_free()
	sun.global_transform = old_sun
	sun.light_color = old_color
	sun.light_energy = old_energy
	sun.visible = old_visible
	camera.global_transform = old_camera
	scene.weather.world.environment = old_environment
	scene.get_node("Controls").show()
	scene.process_mode = old_mode
	scene.ocean._physics_process(0.0)
	await ticks(2)


func ocean_horizon(scene: Node) -> void:
	var water = scene.ocean.get_node("Water")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var old_camera := camera.global_transform
	var old_far := camera.far
	var old_fov := camera.fov
	var old_mode := scene.process_mode
	var old_environment: Environment = scene.weather.world.environment
	var old_material: ShaderMaterial = water.material_override
	var old_quality: int = water.mesh_quality
	scene.process_mode = Node.PROCESS_MODE_DISABLED
	scene.get_node("Controls").hide()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0, 0, 1)
	scene.weather.world.environment = environment
	# Keep the real vertex/depth shader; flat colors isolate coverage from reflections and fog.
	var shader := Shader.new()
	shader.code = old_material.shader.code.replace("render_mode world_vertex_coords,", "render_mode unshaded, world_vertex_coords,").replace(
		"}\n\nfloat smith_masking_shadowing", "\tALBEDO = vec3(0.0, 1.0, 0.0);\n\tEMISSION = vec3(0.0);\n}\n\nfloat smith_masking_shadowing")
	var material: ShaderMaterial = old_material.duplicate()
	material.shader = shader
	var scales: PackedVector4Array = material.get_shader_parameter("map_scales")
	for index in scales.size():
		var scale := scales[index]
		scale.z = 0.0
		scale.w = 0.0
		scales[index] = scale
	material.set_shader_parameter("map_scales", scales)
	water.material_override = material
	camera.fov = 60.0
	camera.far = 400.0
	for quality in [water.MeshQuality.LOW, water.MeshQuality.HIGH]:
		water.mesh_quality = quality
		for height in [10.0, 80.0, 1000.0]:
			for heading in [0.0, 37.0]:
				camera.global_position = Vector3(1200, height, -800)
				var angle := deg_to_rad(heading)
				camera.look_at(camera.global_position + Vector3(sin(angle), 0.0, -cos(angle)), Vector3.UP)
				scene.ocean._physics_process(0.0)
				await ticks(3)
				await RenderingServer.frame_post_draw
				var image := root.get_texture().get_image()
				var covered := 0
				for x in [int(image.get_width() * 0.2), image.get_width() / 2, int(image.get_width() * 0.8)]:
					for below in [2, 5, 12]:
						var pixel := image.get_pixel(x, image.get_height() / 2 + below)
						if pixel.g > pixel.b + 0.2:
							covered += 1
				check(covered == 9, "ocean reaches the true horizon: quality %d, height %.0f, heading %.0f (%d/9 pixels)" % [quality, height, heading, covered])
				if quality == water.MeshQuality.HIGH and height == 80.0 and heading == 0.0:
					await screenshot("weather-horizon-coverage")
	camera.far = 4000.0
	camera.fov = 30.0
	camera.global_position = Vector3(1200, 40, -800)
	camera.look_at(camera.global_position + Vector3.FORWARD, Vector3.UP)
	scene.ocean._physics_process(0.0)
	var marker := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(40, 20, 2)
	marker.mesh = box
	var red := StandardMaterial3D.new()
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red.albedo_color = Color.RED
	marker.material_override = red
	scene.add_child(marker)
	marker.global_position = Vector3(1200, 0, -1600)
	await ticks(4)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var above := camera.unproject_position(marker.global_position + Vector3(0, 2, 1))
	var below := camera.unproject_position(marker.global_position + Vector3(0, -2, 1))
	var land := image.get_pixelv(Vector2i(above))
	var submerged := image.get_pixelv(Vector2i(below))
	check(land.r > land.g + 0.2 and submerged.g > submerged.r + 0.2, "distant water preserves terrain above sea level and occludes terrain below it")
	marker.queue_free()
	water.material_override = old_material
	water.mesh_quality = old_quality
	camera.global_transform = old_camera
	camera.far = old_far
	camera.fov = old_fov
	scene.weather.world.environment = old_environment
	scene.get_node("Controls").show()
	scene.process_mode = old_mode
	scene.ocean._physics_process(0.0)
	await ticks(2)


func sun_composition(scene: Node, settings_file: RefCounted, settings_path: String) -> void:
	var weather = scene.weather
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var original_camera := camera.global_transform
	check(not weather.set_sun_direction(NAN).is_empty() and not weather.set_sun_direction(361.0).is_empty(), "invalid sun direction is rejected")
	check(not weather.set_sun_elevation(-16.0).is_empty() and not weather.set_sunrise_range(20.0, 10.0).is_empty(), "invalid elevations and descending sunrise ranges are rejected")
	check(weather.set_sun_direction(73.5).is_empty() and not weather.enabled, "sun direction can be composed before enabling weather")
	check(weather.set_sun_elevation(12.0).is_empty(), "compose a fixed sun elevation")
	for name in ["clear_day", "winter_snow"]:
		check(weather.set_preset(name, 0.0).is_empty(), "apply " + name + " with composed sun")
		check(is_equal_approx(weather.sun_heading(), 73.5) and is_equal_approx(weather.current_look().elevation, 12.0), "weather changes preserve composed direction and fixed elevation")
	for heading in [0.0, 90.0, 180.0, 270.0, 360.0]:
		check(weather.set_sun_direction(heading).is_empty(), "apply cardinal sun direction")
		var angle := deg_to_rad(heading)
		var elevation := deg_to_rad(12.0)
		var expected := Vector3(sin(angle) * cos(elevation), sin(elevation), -cos(angle) * cos(elevation))
		check(weather.sun.global_basis.z.is_equal_approx(expected), "sky light points toward the requested world heading, not its opposite")
	camera.look_at(camera.global_position + Vector3(1, 0.4, -1), Vector3.UP)
	check(weather.use_camera_heading().is_empty() and is_equal_approx(weather.sun_heading(), 45.0), "camera heading ignores pitch and uses world orientation")
	var direction: Vector3 = weather.sun.global_basis.z
	camera.rotate_y(0.7)
	await ticks(2)
	check(weather.sun.global_basis.z.is_equal_approx(direction), "moving the camera does not drag the composed sun")
	camera.global_rotation = Vector3(PI / 2.0, 0, 0)
	check(not weather.use_camera_heading().is_empty() and is_equal_approx(weather.sun_heading(), 45.0), "vertical camera aim fails without changing sun direction")
	check(weather.set_preset("clear_day", 0.0).is_empty() and weather.set_sun_elevation(20.0).is_empty(), "prepare a visible sun alignment")
	camera.look_at(camera.global_position + weather.sun.global_basis.z, Vector3.UP)
	weather.set_paused(true)
	await ticks(8)
	await RenderingServer.frame_post_draw
	var centered := root.get_texture().get_image()
	await screenshot("weather-sun-position")
	check(weather.set_sun_direction(105.0).is_empty(), "move sun away from the same camera view")
	await ticks(8)
	await RenderingServer.frame_post_draw
	var away := root.get_texture().get_image()
	var center := Vector2i(centered.get_width() / 2, centered.get_height() / 2)
	var sun_difference := 0.0
	for y in range(-3, 4):
		for x in range(-3, 4):
			sun_difference += centered.get_pixelv(center + Vector2i(x, y)).r - away.get_pixelv(center + Vector2i(x, y)).r
	check(sun_difference / 49.0 > 0.15, "rendered sun disk is actually at the composed view direction: %.3f" % (sun_difference / 49.0))
	check(weather.preview_sunrise(0.35, 30.0).is_empty(), "preview sunrise just above the actual horizon")
	direction = weather.sun.global_basis.z
	camera.look_at(camera.global_position + Vector3(direction.x, 0, direction.z), Vector3.UP)
	await ticks(8)
	await RenderingServer.frame_post_draw
	var horizon := root.get_texture().get_image()
	center = Vector2i(horizon.get_width() / 2, horizon.get_height() / 2)
	var sun_edge := horizon.get_pixel(center.x, center.y - 2)
	var nearby_sky := horizon.get_pixel(center.x + 80, center.y - 2)
	check(sun_edge.r > nearby_sky.r + 0.12, "sunrise disk remains visible immediately above the waterline instead of disappearing into a gap")
	await screenshot("weather-horizon-sunrise")
	check(weather.preview_sunrise(0.1, 30.0).is_empty(), "preview actual twilight with the sun fully below the horizon")
	var old_mode := scene.process_mode
	scene.process_mode = Node.PROCESS_MODE_DISABLED
	await ticks(8)
	await RenderingServer.frame_post_draw
	var twilight := root.get_texture().get_image()
	await screenshot("weather-below-horizon-twilight")
	weather.sun.hide()
	await ticks(8)
	await RenderingServer.frame_post_draw
	var hidden := root.get_texture().get_image()
	var night_difference := water_difference(twilight, hidden)
	print("Actual twilight direct sun difference: ", night_difference)
	check(night_difference.x < 0.001 and night_difference.y < 0.02, "actual twilight has no phantom glitter or sun-shaped water artifact")
	var ambient_level := 0.0
	var ambient_pixels := 0
	for y in range(twilight.get_height() / 2 + 20, twilight.get_height() - 20, 8):
		for x in range(twilight.get_width() / 2, twilight.get_width() - 20, 8):
			ambient_level += twilight.get_pixel(x, y).get_luminance()
			ambient_pixels += 1
	ambient_level /= ambient_pixels
	print("Twilight ambient water luminance: ", ambient_level)
	check(ambient_level > 0.001, "removing phantom sun reflections retains ambient twilight visibility")
	scene.process_mode = old_mode
	weather.set_paused(false)
	camera.global_transform = original_camera
	check(weather.set_sunrise_range(-4.0, 28.0).is_empty(), "set custom sunrise endpoints")
	check(weather.preview_sunrise(0.5, 8.0).is_empty(), "scrub and hold a custom sunrise")
	check(not weather.sun_position.fixed_elevation and is_equal_approx(weather.current_look().elevation, 12.0), "preview uses custom eased endpoints and exits fixed-elevation mode")
	var held: Dictionary = weather.current_look()
	var phase: float = weather.clock
	await ticks(4)
	check(weather.current_look() == held and weather.clock > phase and weather.transition_held and not weather.operation_active, "scrubbing holds lighting while decorative weather continues")
	check(not weather.preview_sunrise(0.5, 0.0).is_empty() and not weather.preview_sunrise(1.1).is_empty(), "invalid preview duration and progress fail explicitly")
	check(settings_file.export_settings(scene, settings_path).is_empty(), "export composed and held sun settings")
	check(weather.disable().is_empty() and settings_file.import_settings(scene, settings_path).is_empty(), "restore composed sun scene")
	check(weather.transition_held and not weather.operation_active and is_equal_approx(weather.sun_heading(), 105.0) and weather.current_look() == held, "settings preserve direction, endpoints and exact held progress")
	var anchor: Dictionary = weather.settings_snapshot()
	weather.restore_settings(anchor, true, 1.0)
	var first_wind: Vector2 = weather.wind_offset
	weather.restore_settings(anchor, true, 2.0)
	var wind: Array = held.wind
	check(weather.current_look() == held and weather.wind_offset.is_equal_approx(first_wind + Vector2(wind[0], wind[1])), "held replay freezes sunrise but analytically advances wind")
	check(not weather.set_sun_direction(0.0).is_empty() and not weather.preview_sunrise(0.2).is_empty(), "sun editing is blocked during replay")
	weather.restore_settings(anchor)
	check(weather.resume_sunrise().is_empty() and weather.operation_active, "resume from held progress")
	check(weather.current_look() == held, "resuming does not jump the sun or lighting")
	await ticks(3)
	weather.cancel()
	check(weather.current_look().elevation > 12.0 and weather.transition_held, "resumed sunrise continues toward its custom end and can be held again")
	var invalid := anchor.duplicate(true)
	invalid.sun_position.direction = INF
	check(not weather.validate_settings(invalid).is_empty(), "non-finite serialized sun positioning is rejected")
	invalid = anchor.duplicate(true)
	invalid.transition_held = "yes"
	check(not weather.validate_settings(invalid).is_empty(), "malformed serialized hold state is rejected")
	var legacy := anchor.duplicate(true)
	legacy.erase("sun_position")
	legacy.erase("transition_held")
	check(weather.validate_settings(legacy).is_empty(), "existing v4 weather snapshots remain readable")
	weather.restore_settings(legacy)
	check(not weather.transition_held and not weather.sun_position.direction_enabled, "legacy snapshots do not inherit later sun overrides")
	check(weather.reset_sun_position().is_empty(), "restore preset sun positioning")
	check(weather.sun_position == weather.SUN_DEFAULTS, "Reset restores direction, elevation mode and sunrise defaults")
	weather.reset()


func sun_sizing(scene: Node, settings_file: RefCounted, settings_path: String) -> void:
	var weather = scene.weather
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var old_camera := camera.global_transform
	var old_fov := camera.fov
	var old_aspect := camera.keep_aspect
	var old_mode := scene.process_mode
	check(not weather.set_sun_size_mode("unknown").is_empty(), "invalid sun size mode fails explicitly")
	check(not weather.set_sun_diameter(2.0).is_empty(), "Earth mode rejects artistic diameters")
	check(weather.set_sun_size_mode("artistic").is_empty(), "enable artistic sun sizing")
	for value in [NAN, INF, -1.0, 0.0, 10.001]:
		check(not weather.set_sun_diameter(value).is_empty(), "invalid angular diameter fails explicitly")
	check(not weather.set_sun_glow(NAN).is_empty() and not weather.set_sun_glow(3.01).is_empty(), "invalid halo strength fails explicitly")
	check(weather.set_sun_diameter(2.0).is_empty() and weather.set_sun_glow(0.4).is_empty(), "compose sun size while weather is Off")
	check(weather.set_preset("clear_day", 0.0).is_empty(), "enable composed sun appearance")
	check(settings_file.export_settings(scene, settings_path).is_empty(), "export sun angular size and glow")
	check(weather.reset_sun_size().is_empty() and settings_file.import_settings(scene, settings_path).is_empty(), "restore composed sun appearance")
	check(weather.sun_appearance == {"mode": "artistic", "diameter": 2.0, "glow": 0.4}, "scene settings preserve disk size, mode and independent glow")
	var snapshot: Dictionary = weather.settings_snapshot()
	for field in ["mode", "diameter", "glow"]:
		var invalid := snapshot.duplicate(true)
		invalid.sun_appearance[field] = "invalid"
		check(not weather.validate_settings(invalid).is_empty(), "malformed sun appearance is rejected: " + field)
	var invalid := snapshot.duplicate(true)
	invalid.sun_appearance.mode = "earth"
	check(not weather.validate_settings(invalid).is_empty(), "serialized Earth mode enforces Earth-sized diameter")
	var legacy := snapshot.duplicate(true)
	legacy.erase("sun_appearance")
	check(weather.validate_settings(legacy).is_empty(), "older weather snapshots without appearance remain readable")
	weather.restore_settings(legacy, true)
	check(weather.sun_appearance == weather.SUN_APPEARANCE_DEFAULTS, "legacy replay does not inherit the current sun size")
	check(not weather.set_sun_diameter(0.53).is_empty() and not weather.reset_sun_size().is_empty(), "replay locks sun appearance commands")
	weather.restore_settings(snapshot)
	check(weather.set_sun_size_mode("earth").is_empty() and is_equal_approx(weather.sun_appearance.diameter, 0.542), "returning to Earth mode clamps artistic diameter")
	check(weather.reset_sun_size().is_empty() and weather.sun_appearance == weather.SUN_APPEARANCE_DEFAULTS, "Earth reset restores physical diameter, mode and default glow")
	check(weather.set_sun_size_mode("artistic").is_empty() and weather.set_sun_glow(0.0).is_empty(), "isolate the solar disk from its halo")
	check(weather.set_sun_direction(0.0).is_empty() and weather.set_sun_elevation(20.0).is_empty(), "aim sun for angular measurement")
	scene.process_mode = Node.PROCESS_MODE_DISABLED
	scene.get_node("Controls").hide()
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.global_position = Vector3(0, 10, 0)
	camera.look_at(camera.global_position + weather.sun.global_basis.z, Vector3.UP)
	var baseline: Image
	var full_disk_pixels := 0
	for sample in [[0.53, 60.0], [2.0, 60.0], [0.53, 30.0], [10.0, 60.0]]:
		var energy: float = weather.sun.light_energy
		check(weather.set_sun_diameter(sample[0]).is_empty(), "set measured angular diameter")
		check(weather.sun.light_energy == energy, "resizing the disk preserves direct solar intensity")
		camera.fov = sample[1]
		weather.weather_environment.fog_enabled = false
		weather.weather_environment.adjustment_enabled = false
		for key in ["sky_top", "sky_horizon", "cloud_color"]:
			weather.sky_material.set_shader_parameter(key, Color.BLACK)
		weather.sky_material.set_shader_parameter("coverage", 0.0)
		await ticks(12)
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var width := 0
		for x in image.get_width():
			if image.get_pixel(x, image.get_height() / 2).get_luminance() > 0.5:
				width += 1
		var focal := float(image.get_height()) / (2.0 * tan(deg_to_rad(camera.fov) * 0.5))
		var expected := 2.0 * focal * tan(deg_to_rad(sample[0]) * 0.5)
		print("Solar disk %.3f deg, FOV %.1f: measured %d px, expected %.2f" % [sample[0], camera.fov, width, expected])
		check(absf(float(width) - expected) < 2.0, "rendered solar diameter follows perspective angular geometry, including camera zoom")
		if sample[0] == 0.53 and sample[1] == 60.0:
			baseline = image
		if sample[0] == 2.0:
			full_disk_pixels = _disk_pixels(image, false)
			check(water_difference(baseline, image).x < 0.001, "disk resizing does not inject duplicate sunlight into ocean sky reflections")
		await screenshot("weather-sun-diameter-%s-fov-%s" % [sample[0], sample[1]])
	camera.fov = 60.0
	check(weather.set_sun_diameter(2.0).is_empty() and weather.set_sun_elevation(0.0).is_empty(), "place the center of a large solar disk on the horizon")
	weather.weather_environment.fog_enabled = false
	weather.weather_environment.adjustment_enabled = false
	for key in ["sky_top", "sky_horizon", "cloud_color"]:
		weather.sky_material.set_shader_parameter(key, Color.BLACK)
	weather.sky_material.set_shader_parameter("coverage", 0.0)
	camera.look_at(camera.global_position + Vector3.FORWARD, Vector3.UP)
	await ticks(12)
	await RenderingServer.frame_post_draw
	var half_disk := root.get_texture().get_image()
	var visible_pixels := _disk_pixels(half_disk, true)
	check(float(visible_pixels) / full_disk_pixels > 0.4 and float(visible_pixels) / full_disk_pixels < 0.6, "solar disk sets progressively: half is visible with its center on the waterline")
	await screenshot("weather-sun-half-set")
	weather.sun.hide()
	await ticks(12)
	await RenderingServer.frame_post_draw
	var hidden := root.get_texture().get_image()
	var center := Vector2i(hidden.get_width() / 2, hidden.get_height() / 2)
	var below_difference := 0.0
	for y in range(center.y, center.y + 100):
		for x in range(center.x - 100, center.x + 100):
			var a := half_disk.get_pixel(x, y)
			var b := hidden.get_pixel(x, y)
			below_difference = maxf(below_difference, maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))))
	check(below_difference < 0.02, "solar disk does not leak beneath the ocean horizon: %.4f" % below_difference)
	var halo_images: Array[Image] = []
	for strength in [0.0, 2.0]:
		check(weather.set_sun_elevation(20.0).is_empty() and weather.set_sun_glow(strength).is_empty(), "compose independent halo rendering")
		weather.weather_environment.fog_enabled = false
		weather.weather_environment.adjustment_enabled = false
		for key in ["sky_top", "sky_horizon", "cloud_color"]:
			weather.sky_material.set_shader_parameter(key, Color.BLACK)
		weather.sky_material.set_shader_parameter("coverage", 0.0)
		camera.look_at(camera.global_position + weather.sun.global_basis.z, Vector3.UP)
		await ticks(12)
		await RenderingServer.frame_post_draw
		halo_images.append(root.get_texture().get_image())
	var halo_position := center + Vector2i(100, 0)
	check(halo_images[1].get_pixelv(halo_position).r > halo_images[0].get_pixelv(halo_position).r + 0.05, "glow control changes the actual halo outside the disk")
	scene.process_mode = old_mode
	scene.get_node("Controls").show()
	camera.global_transform = old_camera
	camera.fov = old_fov
	camera.keep_aspect = old_aspect
	weather.reset()
	scene.ocean._physics_process(0.0)
	await ticks(2)


func _disk_pixels(image: Image, above_horizon: bool) -> int:
	var count := 0
	var center := Vector2i(image.get_width() / 2, image.get_height() / 2)
	for y in range(center.y - 100, center.y if above_horizon else center.y + 100):
		for x in range(center.x - 100, center.x + 100):
			if image.get_pixel(x, y).get_luminance() > 0.5:
				count += 1
	return count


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
	await ocean_horizon(scene)
	await direct_water_lighting(scene)
	if failures > 0:
		scene.queue_free()
		await process_frame
		quit(1)
		return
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
	await sun_composition(scene, settings_file, settings_path)
	await sun_sizing(scene, settings_file, settings_path)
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
	line = panel.numbers.sun_direction.get_line_edit()
	line.grab_focus()
	await ticks(1)
	line.text = "73.5"
	await click(panel.toggles.sun_fixed)
	check(is_equal_approx(weather.sun_heading(), 73.5), "native sun controls commit typed heading when focus leaves")
	panel.sun_sliders.sun_direction.value = 140.0
	check(is_equal_approx(weather.sun_heading(), 140.0) and is_equal_approx(panel.numbers.sun_direction.value, 140.0), "direction slider and numeric input share the actual sun heading")
	await click(panel.actions.sun_preview)
	check(weather.preset == "sunrise" and weather.transition_held and weather.elapsed == 0.0, "native Preview can hold dawn at zero without first moving the slider")
	panel.sun_sliders.sun_progress.value = 50.0
	check(weather.preset == "sunrise" and weather.transition_held and is_equal_approx(weather.elapsed / weather.duration, 0.5), "preview slider holds the actual sunrise at the chosen progress")
	panel._refresh()
	check(is_equal_approx(panel.sun_sliders.sun_progress.value, 50.0), "refresh does not change held slider progress")
	var scroll: ScrollContainer = panel.dialog.find_children("*", "ScrollContainer", true, false)[0]
	scroll.ensure_control_visible(panel.numbers.sun_progress)
	await ticks(2)
	await screenshot("weather-sun-controls")
	await click(panel.actions.sun_resume)
	check(weather.operation_active and not weather.transition_held, "native Resume continues the scrubbed sunrise")
	panel.sun_size_mode.select(1)
	panel.sun_size_mode.item_selected.emit(1)
	line = panel.numbers.sun_diameter.get_line_edit()
	line.grab_focus()
	await ticks(1)
	line.text = "2.5"
	await click(panel.actions.sun_preview)
	check(is_equal_approx(weather.sun_appearance.diameter, 2.5), "native sun diameter commits typed artistic size")
	panel.sun_sliders.sun_glow.value = 0.4
	check(is_equal_approx(weather.sun_appearance.glow, 0.4) and is_equal_approx(weather.sun_appearance.diameter, 2.5), "glow slider changes halo independently from disk size")
	panel.sun_size_mode.select(0)
	panel.sun_size_mode.item_selected.emit(0)
	check(is_equal_approx(weather.sun_appearance.diameter, 0.542) and is_equal_approx(panel.sun_sliders.sun_diameter.max_value, 0.542), "Earth mode updates shared slider limits and clamps the actual diameter")
	await click(panel.actions.sun_size_reset)
	check(weather.sun_appearance == weather.SUN_APPEARANCE_DEFAULTS, "native Earth reset restores sun appearance defaults")
	scene._toggle_preview_pause()
	panel._refresh()
	check(not panel.numbers.sun_direction.editable and not panel.sun_sliders.sun_progress.editable and panel.actions.sun_camera.disabled and not weather.set_sun_direction(0.0).is_empty(), "sun controls and script commands obey preview pause")
	check(panel.sun_size_mode.disabled and not panel.numbers.sun_diameter.editable and not panel.sun_sliders.sun_glow.editable and panel.actions.sun_size_reset.disabled and not weather.set_sun_glow(0.0).is_empty(), "sun size and halo controls obey preview pause")
	scene._toggle_preview_pause()
	panel.dialog.hide()
	check(weather.disable().is_empty(), "reset before recording")
	check(weather.set_sun_direction(137.0).is_empty() and weather.set_sunrise_range(-5.0, 25.0).is_empty(), "prepare composed sun for recording")
	var capture = scene.take_capture
	var take_path := prefix + ".json"
	check(capture.start(take_path, scene).is_empty(), "start weather-aware capture")
	await ticks(3)
	check(weather.set_preset("winter_snow", 0.0).is_empty(), "record snowfall cue")
	await create_timer(0.25).timeout
	check(weather.set_snow_strength(0.45).is_empty(), "record a snow-density cue")
	check(weather.set_sun_size_mode("artistic").is_empty() and weather.set_sun_diameter(2.0).is_empty() and weather.set_sun_glow(0.3).is_empty(), "record sun appearance cues")
	await ticks(3)
	check(weather.set_preset("sunrise", 1.0).is_empty(), "record sunrise cue")
	await create_timer(1.2).timeout
	check(weather.preview_sunrise(0.4, 2.0).is_empty(), "record held sunrise preview")
	await create_timer(0.15).timeout
	check(weather.set_sun_direction(235.0).is_empty(), "record live sun repositioning")
	await create_timer(0.15).timeout
	check(weather.resume_sunrise().is_empty(), "record resume from held progress")
	await ticks(3)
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
		var held_index := -1
		for index in track.size():
			if winter_index == -1 and track[index].state.enabled and track[index].state.preset == "winter_snow":
				winter_index = index
			if sunrise_index == -1 and track[index].state.enabled and track[index].state.preset == "sunrise":
				sunrise_index = index
			if held_index == -1 and track[index].state.enabled and track[index].state.preset == "sunrise" and track[index].state.get("transition_held", false):
				held_index = index
		check(winter_index >= 0 and sunrise_index > winter_index, "weather cue ordering is retained")
		var seek: float = track[winter_index].time + 0.01
		check(take.apply_at(seek, scene).is_empty() and weather.enabled and weather.snow.visible, "seek to recorded snowfall")
		var state := [weather.clock, weather.current_look(), weather.wind_offset, weather.snow_material.get_shader_parameter("camera_position")]
		var wave: float = water.parameters[0].displacement_scale
		await ticks(4)
		check(weather.clock == state[0] and water.parameters[0].displacement_scale == wave, "replay ignores wall-clock weather and does not rescale recorded wave samples")
		check(take.apply_at(take.data.duration, scene).is_empty() and not weather.enabled, "recorded Off restores the base scene")
		check(take.apply_at(track[sunrise_index].time + 0.25, scene).is_empty() and weather.current_look().elevation > -5.0 and weather.current_look().elevation < 25.0 and is_equal_approx(weather.sun_heading(), 137.0), "recorded sunrise reconstructs composed direction and endpoints at arbitrary export time")
		check(weather.sun_appearance == {"mode": "artistic", "diameter": 2.0, "glow": 0.3} and is_equal_approx(weather.sky_material.get_shader_parameter("sun_angular_diameter"), 2.0), "offline seeks reproduce recorded disk size and halo in the actual shader")
		check(held_index > sunrise_index, "recorded timeline retains held sunrise composition")
		if held_index >= 0:
			check(take.apply_at(track[held_index].time + 0.02, scene).is_empty(), "seek into held sunrise")
			var held_look: Dictionary = weather.current_look()
			check(take.apply_at(track[held_index].time + 0.08, scene).is_empty() and weather.current_look() == held_look and weather.transition_held, "offline seeks keep scrubbed sunrise at its exact held pose")
			check(take.apply_at(track[held_index + 1].time + 0.02, scene).is_empty() and is_equal_approx(weather.sun_heading(), 235.0), "offline timeline reproduces live sun repositioning")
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
