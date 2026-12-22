extends SceneTree

const Catalog = preload("res://island_asset_catalog.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func wait_for_thumbnails(gallery) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while (not gallery.pending.is_empty() or gallery.stage != null) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(gallery.pending.is_empty() and gallery.stage == null, "thumbnail rendering finishes")
	for item in Catalog.entries(gallery._kind()):
		check(gallery.thumbnails.has(item.id), "preview exists for " + item.id)
		if not gallery.thumbnails.has(item.id):
			continue
		var image: Image = gallery.thumbnails[item.id].get_image()
		var foreground := 0
		var background := image.get_pixel(0, 0)
		for y in range(0, image.get_height(), 4):
			for x in range(0, image.get_width(), 4):
				var color := image.get_pixel(x, y)
				if absf(color.r - background.r) + absf(color.g - background.g) + absf(color.b - background.b) > 0.1:
					foreground += 1
		check(foreground > 30, "thumbnail contains visible model geometry: " + item.id)


func click_card(gallery, asset_id: String) -> void:
	var button: Button = gallery.cards[asset_id]
	gallery.grid.get_parent().ensure_control_visible(button)
	await process_frame
	var event := InputEventMouseButton.new()
	event.position = button.get_global_rect().get_center()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	gallery.push_input(event)
	event = event.duplicate()
	event.pressed = false
	event.button_mask = 0
	gallery.push_input(event)
	await process_frame
	check(button.button_pressed and gallery.selections[gallery._kind()] == asset_id, "clicking a thumbnail selects " + asset_id)
	for id in gallery.cards:
		check(gallery.cards[id].button_pressed == (id == asset_id), "only the selected thumbnail is highlighted")


func check_selected_population(population, selections: Dictionary) -> void:
	for kind in Catalog.KINDS:
		var count := 0
		for item in population.placements:
			if item.kind == kind:
				check(item.asset_id == selections[kind], "only the selected %s model is placed" % kind)
				count += 1
		check(count > 0, "selected %s model is placed" % kind)


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var controls = scene.island_controls
	var island = scene.get_node("Island")
	var population = island.get_node("Population")
	var gallery = controls.asset_gallery
	var original: Array = population.placements.duplicate(true)
	var initial: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	controls.get_node("Parameters/Edit").pressed.emit()
	await process_frame
	controls.get_node("Advanced/Layout/AssetLibrary").pressed.emit()
	await process_frame
	check(gallery.visible, "population asset button opens the gallery")
	gallery.hide()
	check(gallery.stage == null, "closing the gallery cancels its in-progress preview")
	gallery.open()
	gallery._show_category(1)
	gallery._show_category(0)
	await wait_for_thumbnails(gallery)
	check(gallery.size.y <= root.size.y, "thumbnail layout stays within the application window")
	check(gallery.cards.size() == Catalog.entries("house").size() + 1, "all complete huts and original mix are shown")
	check(gallery.cards.has("shen_beach_cabin") and gallery.cards.has("pirate_house_1"), "hut gallery includes Shen and Quaternius sources")
	for item in Catalog.entries("house"):
		if item.source != "shen":
			continue
		var instance: Node3D = Catalog.scene_for(item).instantiate()
		var bounds := Catalog.model_bounds(instance)
		check(maxf(absf(bounds.position.x), absf(bounds.end.x)) <= item.footprint[0] and maxf(absf(bounds.position.z), absf(bounds.end.z)) <= item.footprint[1], "placement footprint covers roof and steps: " + item.id)
		instance.free()
	await click_card(gallery, "shen_beach_cabin")
	var selected := {"house": "shen_beach_cabin", "palm": "pirate_palm_2", "foliage": "village_vine_9", "rock": "pirate_rock_5"}
	for kind in ["palm", "foliage", "rock"]:
		gallery.category.select(Catalog.KINDS.keys().find(kind))
		gallery.category.item_selected.emit(gallery.category.selected)
		await process_frame
		await wait_for_thumbnails(gallery)
		await click_card(gallery, selected[kind])
	check(gallery.selections == selected, "selections survive switching categories")
	check(island.population_assets == Catalog.defaults() and population.placements == original, "gallery edits wait for Generate")
	check(controls.settings_snapshot().population.assets == Catalog.defaults(), "unapplied choices do not leak into saved settings")
	gallery.hide()
	controls.advanced.hide()
	controls._generate()
	check_selected_population(population, selected)
	var chosen_placements: Array = population.placements.duplicate(true)
	controls._generate()
	check(population.placements == chosen_placements, "selected asset population is deterministic")
	population.heights = island.height_texture.get_image().get_data().to_float32_array()
	for item in population.placements:
		if item.kind != "house":
			continue
		var origin: Vector3 = item.transform.origin
		var limits: Vector2 = population._footprint_heights(Vector2(origin.x, origin.z), item.transform.basis.get_euler().y, Vector2(2.9, 4.2), true)
		check(limits.y - limits.x <= 0.351 and absf(origin.y - limits.x + 0.03) < 0.001, "new cabin is grounded on sufficiently flat terrain")
	population.heights = PackedFloat32Array()

	var file = scene.SettingsFile.new()
	var saved: Dictionary = file._snapshot(scene)
	var path := "user://asset-gallery-%d.json" % scene.get_instance_id()
	var error: String = file.export_settings(scene, path)
	check(error.is_empty(), "selected asset settings export: " + error)
	controls.apply_settings(initial.island)
	error = file.import_settings(scene, path)
	check(error.is_empty() and population.placements == chosen_placements and gallery.selections == selected, "settings import restores selections and actual population: " + error)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for invalid_value in ["not-an-asset", "pirate_palm_1", 42]:
		var invalid: Dictionary = saved.duplicate(true)
		invalid.island.population.assets.house = invalid_value
		check(not file._validate(invalid, scene).is_empty(), "unknown, wrong-category and non-string assets are rejected")
	var legacy: Dictionary = initial.island.duplicate(true)
	legacy.population.erase("assets")
	controls.apply_settings(legacy)
	check(gallery.selections == Catalog.defaults() and population.placements == original, "older population settings preserve original random mixes")

	controls.advanced.popup_centered()
	gallery.open()
	await process_frame
	gallery._show_category(0)
	await click_card(gallery, "shen_palapa_shelter")
	gallery.hide()
	controls._generate()
	var palapas := 0
	for item in population.placements:
		if item.kind == "house":
			check(item.asset_id == "shen_palapa_shelter", "the palapa replaces the cabin when selected")
			palapas += 1
	check(palapas > 0, "the new palapa is integrated into island generation")
	controls.update_controls(true)
	check(controls.get_node("Advanced/Layout/AssetLibrary").disabled and gallery.locked and not gallery.visible, "take capture closes and locks asset selection")
	controls.update_controls(false)
	check(not gallery.locked and not controls.get_node("Advanced/Layout/AssetLibrary").disabled, "asset selection unlocks after capture")
	scene.queue_free()
	await process_frame
	print("Island asset gallery: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
