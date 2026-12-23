extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var island = scene.get_node("Island")
	var population = island.get_node("Population")
	var controls = scene.island_controls
	var counts := {}
	for item in population.placements:
		counts[item.kind] = counts.get(item.kind, 0) + 1
	check(counts.get("palm", 0) > 0, "default island contains palms")
	check(counts.get("foliage", 0) > 0, "default island contains foliage")
	check(counts.get("house", 0) > 0, "default island contains huts")
	check(counts.get("rock", 0) > 0, "default island contains rocks")
	var original: Array = population.placements.duplicate(true)
	var camera: Camera3D = scene.ocean.get_node("Camera")
	scene.ocean.get_node("Water").visible = false
	scene.get_node("Controls/Panel").hide()
	camera.global_position = island.global_position + Vector3(15, 30, -55)
	camera.look_at(island.global_position + Vector3(0, 7, 0), Vector3.UP)
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var populated_image := root.get_texture().get_image()
	population.visible = false
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var empty_image := root.get_texture().get_image()
	var changed_pixels := 0
	for y in range(0, populated_image.get_height(), 4):
		for x in range(0, populated_image.get_width(), 4):
			var populated_color := populated_image.get_pixel(x, y)
			var empty_color := empty_image.get_pixel(x, y)
			if absf(populated_color.r - empty_color.r) + absf(populated_color.g - empty_color.g) + absf(populated_color.b - empty_color.b) > 0.1:
				changed_pixels += 1
	check(changed_pixels > 30, "population is visible in the rendered scene")
	population.visible = true
	controls._generate()
	check(population.placements == original, "population is deterministic for the same terrain and settings")
	controls.seed_input.value = 12345
	controls._generate()
	check(population.placements != original, "changing island seed changes population")
	controls.seed_input.value = 42
	controls._generate()
	check(population.placements == original, "restoring the seed restores population")

	population.heights = island.height_texture.get_image().get_data().to_float32_array()
	for item in population.placements:
		var origin: Vector3 = item.transform.origin
		var sample: Vector2 = population._sample(Vector2(origin.x, origin.z))
		var adjustment: float = -minf(0.3, maxf(0.0, sample.x - population.sea_level - 0.05)) if item.kind == "house" else (0.12 if item.kind == "foliage" else 0.0)
		check(absf(origin.y - sample.x - adjustment) < 0.001, "asset follows terrain mesh")
		check(sample.x >= population.sea_level + population.minimum_clearance, "asset is above mean sea level")
	population.heights = PackedFloat32Array()

	controls.tree_input.value = 200
	controls._generate()
	var dense_palms := 0
	for item in population.placements:
		if item.kind == "palm":
			dense_palms += 1
	check(dense_palms > counts.get("palm", 0), "higher palm density adds palms")
	controls.tree_input.value = 100
	controls.building_input.value = 0
	controls._generate()
	for item in population.placements:
		check(item.kind != "house", "zero hut density removes huts")
	controls.building_input.value = 100
	controls._generate()
	check(population.placements == original, "restoring density restores population")
	controls.plant_input.value = 0
	check(population.placements == original, "density edits wait for Generate")
	controls._generate()
	for item in population.placements:
		check(item.kind != "foliage" and item.kind != "rock", "zero plant density removes foliage and rocks")
	check(population.placements.size() < original.size(), "density changes population count")
	controls.plant_input.value = 100
	controls.populate_input.button_pressed = false
	controls._generate()
	check(population.placements.is_empty() and population.get_child_count() == 0, "population can be disabled")
	controls.populate_input.button_pressed = true
	controls._generate()
	check(population.placements == original, "re-enabling restores deterministic population")

	var saved: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	check(scene.SettingsFile.new()._validate(saved, scene).is_empty(), "population settings validate")
	var invalid: Dictionary = saved.duplicate(true)
	invalid.island.population.trees = 210
	check(not scene.SettingsFile.new()._validate(invalid, scene).is_empty(), "invalid density is rejected")
	invalid = saved.duplicate(true)
	invalid.island.population.plants = 15
	check(not scene.SettingsFile.new()._validate(invalid, scene).is_empty(), "invalid density increment is rejected")
	controls.tree_input.value = 0
	controls._generate()
	controls.apply_settings(saved.island)
	check(population.placements == original and controls.tree_input.value == 100, "settings restore the same population")
	var legacy: Dictionary = saved.island.duplicate(true)
	legacy.erase("population")
	controls.apply_settings(legacy)
	check(not island.populate_enabled and population.placements.is_empty(), "old settings preserve an unpopulated island")

	controls.update_controls(true)
	check(controls.get_node("Parameters/Generate").disabled and controls.get_node("Parameters/Randomize").disabled and controls.get_node("Advanced/Layout/Generate").disabled, "take capture locks regeneration")
	controls.update_controls(false)
	check(not controls.get_node("Parameters/Generate").disabled, "regeneration is unlocked after capture")

	scene.queue_free()
	await process_frame
	if failures == 0:
		print("Island population: PASS")
	else:
		printerr("Island population: %d failures" % failures)
	quit(int(failures != 0))
