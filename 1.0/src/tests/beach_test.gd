extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func beach_area(island, sea_level: float) -> float:
	var arrays: Array = island.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var count := 0
	for i in vertices.size():
		var relative_height: float = vertices[i].y - sea_level
		if relative_height >= island.beach_height * 0.95 and relative_height <= island.beach_height * 1.2 and normals[i].y >= 0.97 and colors[i].r < 0.25:
			count += 1
	var cell_area: float = 4.0 * island.terrain_extent.x * island.terrain_extent.y / (island.resolution * island.resolution)
	return count * cell_area


func shoreline_roughness(island, sea_level: float) -> float:
	var population = island.get_node("Population")
	population.heights = island.height_texture.get_image().get_data().to_float32_array()
	population.resolution = island.resolution
	population.extent = island.terrain_extent
	var radii: Array[float] = []
	for i in 360:
		var direction := Vector2.from_angle(TAU * i / 360.0)
		var low := 0.0
		var high: float = minf(island.terrain_extent.x, island.terrain_extent.y) * 0.99
		for iteration in 20:
			var middle := (low + high) / 2.0
			if population._sample(direction * middle).x > sea_level:
				low = middle
			else:
				high = middle
		radii.append((low + high) / 2.0)
	population.heights = PackedFloat32Array()
	var roughness := 0.0
	for i in radii.size():
		roughness += absf(radii[(i + 1) % 360] - 2.0 * radii[i] + radii[(i + 359) % 360])
	return roughness / radii.size()


func rendered_image() -> Image:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func image_difference(first: Image, second: Image) -> float:
	var total := 0.0
	var count := 0
	for y in range(0, first.get_height(), 4):
		for x in range(0, first.get_width(), 4):
			var a := first.get_pixel(x, y)
			var b := second.get_pixel(x, y)
			total += absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
			count += 3
	return total / count


func test_sand_material(scene) -> void:
	var island = scene.get_node("Island")
	var controls = scene.island_controls
	var material: ShaderMaterial = island.material_override
	var mesh: Mesh = island.mesh
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var camera_transform := camera.global_transform
	var water: Node3D = scene.ocean.get_node("Water")
	var water_visible := water.visible
	var population: Node3D = island.get_node("Population")
	var population_visible := population.visible
	var panel: Control = scene.get_node("Controls/Panel")
	var panel_visible := panel.visible
	water.hide()
	population.hide()
	panel.hide()
	material.set_shader_parameter("shore_enabled", false)
	camera.global_position = island.global_position + Vector3(0, 25, -40)
	camera.look_at(island.global_position + Vector3(0, 0.3, -35), Vector3.UP)
	for i in 30:
		await process_frame
	check(not controls.sand_material_input.button_pressed, "sand material is opt-in")
	var original := await rendered_image()
	controls.sand_material_input.button_pressed = true
	var textured := await rendered_image()
	var difference := image_difference(original, textured)
	print("Sand material rendered difference: ", difference)
	check(difference > 0.005, "enabling sand material visibly changes rendered beach shading")
	check(island.mesh == mesh, "sand appearance toggle does not regenerate terrain")
	controls.sand_material_input.button_pressed = false
	var restored := await rendered_image()
	var restored_difference := image_difference(original, restored)
	print("Restored sand rendered difference: ", restored_difference)
	check(restored_difference < 0.001, "disabling sand material restores the original beach rendering")
	camera.global_transform = camera_transform
	water.visible = water_visible
	population.visible = population_visible
	panel.visible = panel_visible
	material.set_shader_parameter("shore_enabled", island.is_visible_in_tree())

	controls.sand_material_input.button_pressed = true
	var settings_file = scene.SettingsFile.new()
	var saved: Dictionary = settings_file._snapshot(scene)
	var path := "user://sand-settings-%d.json" % scene.get_instance_id()
	var error: String = settings_file.export_settings(scene, path)
	check(error.is_empty(), "sand material settings export: " + error)
	controls.sand_material_input.button_pressed = false
	error = settings_file.import_settings(scene, path)
	check(error.is_empty() and controls.sand_material_input.button_pressed and material.get_shader_parameter("sand_material_enabled"), "sand material settings restore the control and shader: " + error)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for invalid_value in [1, "true", null]:
		var invalid: Dictionary = saved.duplicate(true)
		invalid.island.sand_material_enabled = invalid_value
		check(not settings_file._validate(invalid, scene).is_empty(), "non-boolean sand material setting is rejected")
	var legacy: Dictionary = saved.island.duplicate(true)
	legacy.erase("sand_material_enabled")
	controls.apply_settings(legacy)
	check(not controls.sand_material_input.button_pressed and not material.get_shader_parameter("sand_material_enabled"), "older settings restore untextured sand")


func test_terrain_materials(scene) -> void:
	var controls = scene.island_controls
	var island = scene.get_node("Island")
	var material: ShaderMaterial = island.material_override
	var saved: Dictionary = controls.settings_snapshot()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var camera_transform := camera.global_transform
	var water: Node3D = scene.ocean.get_node("Water")
	var population: Node3D = island.get_node("Population")
	var panel: Control = scene.get_node("Controls/Panel")
	water.hide()
	population.hide()
	panel.hide()
	material.set_shader_parameter("shore_enabled", false)
	camera.global_position = island.global_position + Vector3(0, 55, -65)
	camera.look_at(island.global_position + Vector3(0, 15, 0), Vector3.UP)
	for i in 30:
		await process_frame
	var original := await rendered_image()
	var materials = preload("res://island_surface_materials.gd")
	var catalog = preload("res://island_asset_catalog.gd")
	for kind in catalog.SURFACE_KINDS:
		var selected: Dictionary = catalog.surface_defaults()
		selected[kind] = catalog.entries(kind)[0].id
		materials.apply(material, selected)
		var textured := await rendered_image()
		var difference := image_difference(original, textured)
		print(kind, " material rendered difference: ", difference)
		check(difference > 0.001, "selected " + kind + " material visibly changes actual terrain")
		materials.apply(material, catalog.surface_defaults())
		var restored := await rendered_image()
		check(image_difference(original, restored) < 0.001, "Original color restores " + kind + " rendering")

	# Exercise triplanar shading on near-vertical faces as well as terrain slopes.
	var sphere: MeshInstance3D = materials.preview("ambientcg_rock030")
	island.add_child(sphere)
	sphere.position = Vector3(0, 50, 0)
	camera.global_position = island.to_global(sphere.position + Vector3(6, 3, -8))
	camera.look_at(sphere.global_position, Vector3.UP)
	for i in 30:
		await process_frame
	var detailed := await rendered_image()
	var preview_material: ShaderMaterial = sphere.material_override
	var normal: Texture2D = preview_material.get_shader_parameter("mountain_normal")
	var flat_image := Image.create(4, 4, false, Image.FORMAT_RGB8)
	flat_image.fill(Color(0.5, 0.5, 1.0))
	preview_material.set_shader_parameter("mountain_normal", ImageTexture.create_from_image(flat_image))
	var flat := await rendered_image()
	check(image_difference(detailed, flat) > 0.0005, "triplanar normal maps visibly affect steep surface lighting")
	preview_material.set_shader_parameter("mountain_normal", normal)
	sphere.free()
	camera.global_transform = camera_transform
	water.show()
	population.show()
	panel.show()
	material.set_shader_parameter("shore_enabled", island.is_visible_in_tree())
	controls.apply_settings(saved)


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var island = scene.get_node("Island")
	var controls = scene.island_controls
	var population = island.get_node("Population")
	controls.get_node("Parameters/Edit").pressed.emit()
	await process_frame
	var beach_row: Control = controls.get_node("Advanced/Layout/Beach")
	check(controls.beach_height_input.is_visible_in_tree() and controls.beach_height_input.get_global_rect().end.x <= beach_row.get_global_rect().end.x, "beach height control is visible in the details dialog")
	check(controls.sand_material_input.is_visible_in_tree() and controls.sand_material_input.get_global_rect().end.y <= controls.advanced.get_visible_rect().end.y, "sand material option fits in the details dialog")
	controls.advanced.hide()
	await test_sand_material(scene)
	await test_terrain_materials(scene)
	var water: Node3D = scene.ocean.get_node("Water")
	var sea_level: float = water.global_position.y - island.global_position.y
	check(is_equal_approx(island.beach_height, 0.3), "default beach height is 0.3 m above calm sea level")
	var default_area := beach_area(island, sea_level)
	var default_vertices: PackedVector3Array = island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var default_placements: Array = population.placements.duplicate(true)
	var default_roughness := shoreline_roughness(island, sea_level)
	print("Mean shoreline curvature at 128 cells: ", default_roughness)
	check(default_roughness < 0.27, "default coastline is smooth at the waterline")
	var beach_huts := 0
	var beach_palms := 0
	var beach_rocks := 0
	population.heights = island.height_texture.get_image().get_data().to_float32_array()
	for item in population.placements:
		var origin: Vector3 = item.transform.origin
		var h: float = population._sample(Vector2(origin.x, origin.z)).x - sea_level
		if h >= island.beach_height * 0.95 and h <= island.beach_height * 1.2:
			match item.kind:
				"house": beach_huts += 1
				"palm": beach_palms += 1
				"rock": beach_rocks += 1
		if item.kind == "house":
			check(origin.y > sea_level, "hut base remains above calm sea level")
	population.heights = PackedFloat32Array()
	check(beach_huts > 0 and beach_palms > 0 and beach_rocks > 0, "huts, palms and rocks populate the beach")
	controls.beach_input.value = 0
	check(island.beach_width == 15.0, "beach width applies only on Generate")
	controls._generate()
	var original_area := beach_area(island, sea_level)
	var legacy_vertices: PackedVector3Array = island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	controls.beach_input.value = 30
	controls._generate()
	var wide_area := beach_area(island, sea_level)
	print("Flat sandy beach areas (0 / 15 / 30 m): ", original_area, " / ", default_area, " / ", wide_area, " square units")
	check(default_area > original_area + 300.0, "default beach provides substantially more flat sand")
	check(wide_area > default_area + 300.0, "increasing width creates more flat sand")
	controls.beach_input.value = 15
	controls._generate()
	check(island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == default_vertices and population.placements == default_placements, "beach terrain and population are deterministic")
	controls.resolution_input.select(controls.resolution_input.get_item_index(256))
	controls._generate()
	var detailed_roughness := shoreline_roughness(island, sea_level)
	print("Mean shoreline curvature at 256 cells: ", detailed_roughness)
	check(detailed_roughness < 0.24, "shoreline smoothing maintains its scale at higher resolutions")
	controls.resolution_input.select(controls.resolution_input.get_item_index(128))
	controls._generate()

	var saved: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	check(scene.SettingsFile.new()._validate(saved, scene).is_empty(), "beach width is valid in settings")
	var invalid: Dictionary = saved.duplicate(true)
	invalid.island.beach_width = 31
	check(not scene.SettingsFile.new()._validate(invalid, scene).is_empty(), "out-of-range beach width is rejected")
	invalid.island.beach_width = 1.5
	check(not scene.SettingsFile.new()._validate(invalid, scene).is_empty(), "fractional beach width is rejected")
	invalid = saved.duplicate(true)
	invalid.island.beach_height = 5.1
	check(not scene.SettingsFile.new()._validate(invalid, scene).is_empty(), "out-of-range beach height is rejected")
	invalid.island.beach_height = 0.35
	check(not scene.SettingsFile.new()._validate(invalid, scene).is_empty(), "invalid beach height increment is rejected")
	controls.beach_height_input.value = 1.2
	check(is_equal_approx(island.beach_height, 0.3), "beach height applies only on Generate")
	controls._generate()
	check(is_equal_approx(island.beach_height, 1.2) and beach_area(island, sea_level) > 300.0, "beach height adjusts the terrain")
	for elevation in [0.1, 5.0]:
		controls.beach_height_input.value = elevation
		controls._generate()
		check(beach_area(island, sea_level) > 200.0, "beach remains usable at height %.1f" % elevation)
	controls.beach_height_input.value = 2.2
	controls._generate()
	var previous_beach: PackedVector3Array = island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var previous_placements: Array = population.placements.duplicate(true)
	var previous_settings: Dictionary = saved.island.duplicate(true)
	previous_settings.erase("beach_height")
	controls.apply_settings(previous_settings)
	check(is_equal_approx(island.beach_height, 2.2) and island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == previous_beach and population.placements == previous_placements, "settings without beach height preserve the previous beach and population")
	var old_island: Dictionary = saved.island.duplicate(true)
	old_island.erase("beach_width")
	old_island.erase("beach_height")
	controls.apply_settings(old_island)
	check(island.beach_width == 0.0 and island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == legacy_vertices, "older settings restore original terrain")
	controls.apply_settings(saved.island)
	check(island.beach_width == 15.0 and is_equal_approx(island.beach_height, 0.3) and island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == default_vertices, "settings restore beach terrain")
	water.global_position.y += 3.0
	controls._generate()
	check(beach_area(island, sea_level + 3.0) > 300.0, "beach elevation follows the water's mean level")
	water.global_position.y -= 3.0
	controls.radius_input.value = 20
	controls.width_input.value = 0.5
	controls.length_input.value = 0.5
	controls.beach_input.value = 30
	controls._generate()
	check(island.mesh.get_aabb().end.y > 15.0, "wide beaches preserve the interior on small islands")

	scene.queue_free()
	await process_frame
	if failures == 0:
		print("Island beaches: PASS")
	else:
		printerr("Island beaches: %d failures" % failures)
	quit(int(failures != 0))
