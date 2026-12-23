extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func terrain(island) -> PackedFloat32Array:
	return island.height_texture.get_image().get_data().to_float32_array()


func generate(controls, ridges: float, erosion: float) -> void:
	controls.ridges_input.value = ridges
	controls.erosion_input.value = erosion
	controls._generate()


func silhouette() -> PackedInt32Array:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var skyline := PackedInt32Array()
	for x in range(0, image.get_width(), 2):
		var top := image.get_height()
		for y in range(0, image.get_height(), 2):
			if image.get_pixel(x, y).r > 0.5:
				top = y
				break
		skyline.append(top)
	return skyline


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var island = scene.get_node("Island")
	var controls = scene.island_controls
	var population = island.get_node("Population")
	var initial: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	var natural := terrain(island)
	var natural_population: Array = population.placements.duplicate(true)
	controls.get_node("Parameters/Edit").pressed.emit()
	await process_frame
	check(controls.ridges_input.is_visible_in_tree() and controls.erosion_input.is_visible_in_tree(), "ridge and erosion strengths are accessible in Island Details")
	check(controls.get_node("Advanced/Layout/Generate").get_global_rect().end.y <= controls.advanced.get_visible_rect().end.y, "expanded details dialog keeps Generate visible")
	controls.advanced.hide()
	controls.ridges_input.value = 0.0
	check(terrain(island) == natural, "landform edits wait for Generate")
	generate(controls, 0.0, 0.0)
	var legacy := terrain(island)
	generate(controls, 0.65, 0.0)
	var ridged := terrain(island)
	generate(controls, 0.65, 0.45)
	check(terrain(island) == natural and population.placements == natural_population, "landforms and population regenerate deterministically")
	var eroded := terrain(island)
	var relief := 0.0
	var erosion_loss := 0.0
	var deeply_eroded := 0
	var inland_count := 0
	var coast_unchanged := true
	var sea_level: float = scene.ocean.get_node("Water").global_position.y - island.global_position.y
	for i in legacy.size():
		if legacy[i] <= sea_level + 3.0:
			coast_unchanged = coast_unchanged and legacy[i] == eroded[i]
		if legacy[i] > sea_level + 12.0:
			relief += absf(legacy[i] - ridged[i])
			erosion_loss += ridged[i] - eroded[i]
			deeply_eroded += int(ridged[i] - eroded[i] > 0.3)
			inland_count += 1
	check(coast_unchanged, "underwater terrain, shoreline and low beaches are unchanged")
	print("Mean inland ridge relief: ", relief / inland_count, " m; erosion loss: ", erosion_loss / inland_count, " m")
	check(relief / inland_count > 1.0, "ridges meaningfully change inland terrain geometry")
	check(erosion_loss / inland_count > 0.05 and deeply_eroded > 20, "drainage erosion cuts visible gullies rather than only adding noise")

	var file = scene.SettingsFile.new()
	var path := "user://landform-settings-%d.json" % scene.get_instance_id()
	var error: String = file.export_settings(scene, path)
	check(error.is_empty(), "landform settings export: " + error)
	generate(controls, 0.0, 0.0)
	error = file.import_settings(scene, path)
	check(error.is_empty() and terrain(island) == natural and is_equal_approx(controls.erosion_input.value, 0.45), "landform settings round trip reproduces geometry: " + error)
	for field in ["ridges", "erosion"]:
		for invalid_value in [-0.05, 1.05, 0.12, "0.5", true, null]:
			var invalid: Dictionary = initial.duplicate(true)
			invalid.island[field] = invalid_value
			check(not file._validate(invalid, scene).is_empty(), "invalid landform strength is rejected: " + field)
	var old_settings: Dictionary = initial.island.duplicate(true)
	old_settings.erase("ridges")
	old_settings.erase("erosion")
	controls.apply_settings(old_settings)
	check(terrain(island) == legacy and controls.ridges_input.value == 0.0 and controls.erosion_input.value == 0.0, "older settings/takes retain the previous terrain")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	scene.get_node("Controls/Panel").hide()
	scene.ocean.get_node("Water").hide()
	population.hide()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	scene.mood.world.environment = environment
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.WHITE
	island.material_override = material
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = island.global_position + Vector3(45, 28, -65)
	camera.look_at(island.global_position + Vector3(0, 12, 0), Vector3.UP)
	var before := await silhouette()
	generate(controls, 0.65, 0.45)
	var after := await silhouette()
	var moved_columns := 0
	for i in before.size():
		if before[i] < root.size.y and after[i] < root.size.y and absi(before[i] - after[i]) > 4:
			moved_columns += 1
	print("Changed silhouette columns: ", moved_columns)
	check(moved_columns > 30, "natural landforms visibly change the rendered silhouette, independent of textures")

	controls.resolution_input.select(controls.resolution_input.get_item_index(256))
	controls._generate()
	var detailed := terrain(island)
	var error_sum := 0.0
	for z in 129:
		for x in 129:
			error_sum += absf(detailed[z * 2 * 257 + x * 2] - natural[z * 129 + x])
	print("Mean 128/256 terrain height difference: ", error_sum / natural.size(), " m")
	check(error_sum / natural.size() < 0.08, "ridge and erosion scale stays stable when mesh resolution changes")
	controls.resolution_input.select(controls.resolution_input.get_item_index(128))
	controls.seed_input.value = 789
	controls._generate()
	var other_seed := terrain(island)
	check(other_seed != natural, "seed changes ridge and drainage patterns")
	controls._generate()
	check(terrain(island) == other_seed, "non-default seeds are reproducible")

	for settings in [[20.0, 0.5, 2.0, 10.0], [100.0, 2.0, 0.5, 80.0]]:
		controls.radius_input.value = settings[0]
		controls.width_input.value = settings[1]
		controls.length_input.value = settings[2]
		controls.height_input.value = settings[3]
		generate(controls, 0.0, 0.0)
		var reference := terrain(island)
		generate(controls, 1.0, 1.0)
		var result := terrain(island)
		var safe := true
		for i in result.size():
			if not is_finite(result[i]) or (reference[i] > sea_level + 3.0 and result[i] < sea_level + 3.0):
				safe = false
		check(safe, "maximum ridge/erosion strengths keep extreme island shapes finite and inland terrain above the protected coast")
	scene.queue_free()
	await process_frame
	print("Island landforms: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
