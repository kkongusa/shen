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


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var island = scene.get_node("Island")
	var controls = scene.island_controls
	var population = island.get_node("Population")
	controls.get_node("Parameters/Edit").pressed.emit()
	await process_frame
	var beach_row: Control = controls.get_node("Advanced/Layout/Beach")
	check(controls.beach_height_input.is_visible_in_tree() and controls.beach_height_input.get_global_rect().end.x <= beach_row.get_global_rect().end.x, "beach height control is visible in the details dialog")
	controls.advanced.hide()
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
