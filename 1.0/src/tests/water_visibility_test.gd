extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func image() -> Image:
	for index in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func difference(a: Image, b: Image) -> float:
	var total := 0.0
	var count := 0
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			var first := a.get_pixel(x, y)
			var second := b.get_pixel(x, y)
			total += absf(first.r - second.r) + absf(first.g - second.g) + absf(first.b - second.b)
			count += 3
	return total / count


func save_image(value: Image, title: String) -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		check(value.save_png(args[0].path_join(title + ".png")) == OK, "save underwater rendering evidence")


func contrast(object: Node3D, title: String) -> float:
	object.hide()
	var empty := await image()
	object.show()
	var visible := await image()
	save_image(visible, title)
	return difference(empty, visible)


func maps(value: Color) -> Texture2DArray:
	var layer := Image.create(4, 4, false, Image.FORMAT_RGBAF)
	layer.fill(value)
	var texture := Texture2DArray.new()
	check(texture.create_from_images([layer]) == OK, "create controlled ocean surface")
	return texture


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
	await process_frame
	scene.island_controls.enabled.button_pressed = false
	scene.get_node("Controls").hide()
	scene.ambient_volume_slider.value = 0.0
	var water = scene.ocean.get_node("Water")
	water.map_size = 128
	water.get_node("WaterSprayEmitter").hide()
	var mallet = scene.get_node("Instruments").get_instrument("xylophone")
	check(mallet.set_enabled(true).is_empty(), "build the actual mallet instrument")
	mallet.move_receiver(Vector3(0, -1.0, 0))
	for index in 12:
		await process_frame
	scene.process_mode = Node.PROCESS_MODE_DISABLED
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.10, 0.15, 0.20)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.8
	scene.mood.world.environment = environment
	water.water_color = Color(0.06, 0.15, 0.20)
	water.foam_color = Color(0.9, 0.95, 1.0)
	water.global_position = Vector3.ZERO
	var plane := PlaneMesh.new()
	plane.size = Vector2(512, 512)
	water.mesh = plane
	var flat := maps(Color(0, 0, 0, 0))
	RenderingServer.global_shader_parameter_set("normals", flat)
	RenderingServer.global_shader_parameter_set("num_cascades", 1)
	var material: ShaderMaterial = water.material_override
	material.set_shader_parameter("infinite_horizon", false)
	material.set_shader_parameter("map_scales", PackedVector4Array([Vector4(0.01, 0.01, 0, 0)]))
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.fov = 60.0
	camera.global_position = Vector3(0, 30, 40)
	camera.look_at(Vector3(0, -2, -7))
	water.refraction_strength = 0.0
	water.underwater_visibility = false
	var opaque := await contrast(mallet, "underwater-opaque")
	water.underwater_visibility = true
	var shallow := await contrast(mallet, "underwater-shallow")
	check(opaque < 0.0001 and shallow > 0.003, "the submerged instrument is visible through clear water but not opaque water")
	mallet.global_position.y = -20.0
	var deep := await contrast(mallet, "underwater-deep")
	check(deep < shallow * 0.25, "deep instruments naturally fade rather than retaining shallow-water contrast")
	water.water_clarity = 60.0
	var clear_deep := await contrast(mallet, "underwater-deep-clear")
	check(clear_deep > deep * 2.0 and clear_deep > 0.001, "clarity controls the actual rendered underwater visibility")
	water.water_clarity = 12.0
	mallet.global_position.y = -1.0
	var foam := maps(Color(0, 0, 0, 2))
	RenderingServer.global_shader_parameter_set("normals", foam)
	var foamy := await contrast(mallet, "underwater-foam")
	check(foamy < shallow * 0.7, "whitecaps obscure rather than transmit the full instrument")
	RenderingServer.global_shader_parameter_set("normals", flat)

	var swatch := MeshInstance3D.new()
	swatch.mesh = BoxMesh.new()
	swatch.mesh.size = Vector3(8, 0.1, 8)
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	white.albedo_color = Color.WHITE
	swatch.material_override = white
	scene.add_child(swatch)
	swatch.position = Vector3(24, -3, 0)
	var with_white := await image()
	var pixel := Vector2i(camera.unproject_position(swatch.global_position))
	swatch.hide()
	var without_white := await image()
	var transmitted := with_white.get_pixelv(pixel) - without_white.get_pixelv(pixel)
	check(transmitted.b > transmitted.r + 0.03, "water absorbs red light more strongly than blue light")
	swatch.show()
	var tilted_normals := maps(Color(0.5, 0, 0, 0))
	RenderingServer.global_shader_parameter_set("normals", tilted_normals)
	material.set_shader_parameter("map_scales", PackedVector4Array([Vector4(0.01, 0.01, 0, 1)]))
	var undistorted := await image()
	water.refraction_strength = 24.0
	var distorted := await image()
	save_image(distorted, "underwater-refraction")
	check(difference(undistorted, distorted) > 0.0001, "wave normals visibly refract the submerged instrument")

	var foreground := MeshInstance3D.new()
	foreground.mesh = BoxMesh.new()
	foreground.mesh.size = Vector3(5, 6, 5)
	var pink := StandardMaterial3D.new()
	pink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pink.albedo_color = Color(1, 0, 1)
	foreground.material_override = pink
	scene.add_child(foreground)
	foreground.position = Vector3(-24, 3.1, -8)
	water.hide()
	var no_water := await image()
	water.show()
	var with_water := await image()
	var leaks := 0
	var unaffected := 0
	for y in range(0, with_water.get_height(), 2):
		for x in range(0, with_water.get_width(), 2):
			var before := no_water.get_pixel(x, y)
			var after := with_water.get_pixel(x, y)
			if before.r > 0.9 and before.b > 0.9 and before.g < 0.05:
				if absf(after.r - before.r) + absf(after.g - before.g) + absf(after.b - before.b) < 0.01:
					unaffected += 1
			elif after.r > 0.6 and after.b > 0.6 and after.g < 0.1:
				leaks += 1
	check(unaffected > 100 and leaks == 0, "above-water foreground is preserved and does not leak into refracted water")

	# Water must composite before volumetric clouds and translucent emergence droplets.
	var transparent := MeshInstance3D.new()
	transparent.mesh = BoxMesh.new()
	transparent.mesh.size = Vector3(6, 4, 4)
	var translucent := StandardMaterial3D.new()
	translucent.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	translucent.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	translucent.albedo_color = Color(0.1, 1, 0.1, 0.8)
	transparent.material_override = translucent
	scene.add_child(transparent)
	transparent.position = Vector3(0, 7, 0)
	check(await contrast(transparent, "underwater-transparent-foreground") > 0.0005, "transparent objects above water remain visible after water compositing")
	transparent.position.y = -3
	check(await contrast(transparent, "underwater-transparent-submerged") < 0.0001, "unsupported submerged transparent geometry is depth-occluded rather than painted over the surface")
	var clouds = scene.get_node("Clouds")
	var cloud_index: int = clouds.create_cloud()
	var cloud: Node3D = clouds.objects[cloud_index]
	cloud.get_node("Light").light_energy = 0.0
	clouds.move_cloud(cloud_index, Vector3(0, 15, 0))
	check(await contrast(cloud, "underwater-cloud-above") > 0.0001, "actual volumetric clouds remain visible above the new water pass")
	clouds.move_cloud(cloud_index, Vector3(0, -15, 0))
	check(await contrast(cloud, "underwater-cloud-below") < 0.0001, "volumetric clouds do not render over the surface from below water")
	cloud.hide()

	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	water.underwater_visibility = false
	var opaque_gpu := await gpu_time()
	water.underwater_visibility = true
	var visible_gpu := await gpu_time()
	print("Underwater contrast: opaque %.6f, shallow %.6f, deep %.6f, clearer deep %.6f, foamy %.6f" % [opaque, shallow, deep, clear_deep, foamy])
	print("Water fixture at %s, viewport GPU ms: visibility off %.3f, on %.3f" % [root.size, opaque_gpu, visible_gpu])
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), false)
	scene.queue_free()
	await process_frame
	print("Underwater visibility: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
