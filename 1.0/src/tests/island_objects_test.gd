extends SceneTree

const Scenery = preload("res://island_objects.gd")
const Catalog = preload("res://island_asset_catalog.gd")
const Preferences = preload("res://preferences_file.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func same_composition(a: Dictionary, b: Dictionary) -> bool:
	if a.removed != b.removed or a.objects.size() != b.objects.size():
		return false
	for index in a.objects.size():
		var left: Dictionary = a.objects[index].duplicate(true)
		var right: Dictionary = b.objects[index].duplicate(true)
		for key in ["position", "rotation", "scale"]:
			if Vector3(left[key][0], left[key][1], left[key][2]) != Vector3(right[key][0], right[key][1], right[key][2]):
				return false
			left.erase(key)
			right.erase(key)
		if left != right:
			return false
	return true


func _run() -> void:
	var prefix := ProjectSettings.globalize_path("user://scenery-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	var manager = scene.island_objects
	var controls = scene.island_object_controls
	var island = scene.get_node("Island")
	var population = island.get_node("Population")
	var tool = scene.transform_tool
	var settings = scene.SettingsFile.new()
	var baseline: Dictionary = settings._snapshot(scene)
	var first := {}
	var counts := {}
	check(manager.objects.size() == population.placements.size(), "all existing scenery is promoted without duplicates")
	for placement in population.placements:
		var index: int = counts.get(placement.kind, 0)
		counts[placement.kind] = index + 1
		var id := "population-%s-%d" % [placement.kind, index]
		var object: Node3D = manager.get_object(id)
		check(object != null and object.get_parent() == manager, "generated object has an independent identity and parent")
		if object != null:
			check(object.global_transform.is_equal_approx(island.global_transform * placement.transform), "promotion preserves the exact generated world pose")
			if not first.has(placement.kind):
				first[placement.kind] = id
	check(first.size() == 4, "existing huts, palms, plants and rocks are individually editable")
	var original: Node3D = manager.get_object(first.rock)
	var original_pose := original.global_transform
	scene.island_controls._generate()
	check(manager.get_object(first.rock) == original and original.global_transform == original_pose, "regeneration reuses unchanged model instances in place")
	tool.open_object("island_object", first.rock)
	check(tool.selected.node == original and tool.begin_edit("test"), "shared Move / rotate selects original scenery")
	check(tool.translate_by(Vector3(0.01, 0, 0.01)), "move an existing rock along the terrain")
	tool.finish_edit()
	var moved_pose := original.global_transform
	check(manager.states[first.rock].edited and moved_pose != original_pose, "moving pins the generated object's placement")
	tool.undo()
	check(original.global_transform.is_equal_approx(original_pose) and not manager.states[first.rock].edited, "Undo restores both pose and unedited generation state")
	tool.redo()
	check(original.global_transform.is_equal_approx(moved_pose) and manager.states[first.rock].edited, "Redo restores the independent placement")
	tool.close_tool()

	var water := {}
	var index := 0
	for kind in first:
		var state: Dictionary = manager.states[first[kind]]
		var created: Dictionary = manager.create_object(state.asset_id, Vector3(220 + 35 * index, 10, -200), "water")
		check(not created.has("error"), "create " + kind + " on water: " + str(created.get("error", "")))
		if created.has("object"):
			water[kind] = created.id
			var sea: float = scene.ocean.get_node("Water").global_position.y
			check(is_equal_approx(created.object.global_position.y, sea + float(Catalog.entry(state.asset_id).get("offset_y", 0.0))), "water model starts at the mean water surface")
		var ground: Dictionary = manager.create_object(state.asset_id, manager.get_object(first[kind]).global_position, "land")
		check(not ground.has("error"), "create " + kind + " on actual island terrain: " + str(ground.get("error", "")))
		index += 1
	if water.size() != 4:
		scene.queue_free()
		quit(1)
		return
	var palm_mesh: MeshInstance3D = manager.get_object(water.palm).find_children("*", "MeshInstance3D", true, false)[0]
	var pick_center := palm_mesh.to_global(palm_mesh.get_aabb().get_center())
	var picked: Dictionary = tool.targets.pick(pick_center + Vector3.UP * 50.0, Vector3.DOWN)
	check(picked.get("id") == water.palm, "click picking recognizes the actual scenery geometry")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = Vector3(450, 25, -175)
	camera.look_at(Vector3(450, 0, -200))
	controls._start(true, "water")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = camera.unproject_position(Vector3(450, 0, -200))
	var count: int = manager.objects.size()
	controls._unhandled_input(click)
	check(not controls.placing and manager.objects.size() == count + 1 and manager.get_object(controls.selected) != null, "Scenery click-placement creates and selects a real object")
	controls._start(true, "water")
	var cancel := InputEventKey.new()
	cancel.pressed = true
	cancel.keycode = KEY_ESCAPE
	controls._unhandled_input(cancel)
	check(not controls.placing and manager.objects.size() == count + 1, "Esc cancels placement without creating an object")
	controls._start(true, "water")
	scene.torch_controls._start(true, "water")
	check(not controls.placing and scene.torch_controls.placing, "torch placement cancels pending scenery placement")
	scene.torch_controls.placing = false
	controls._start(true, "water")
	scene.bonfire_controls._place()
	check(not controls.placing and scene.bonfire_controls.placing, "bonfire placement cancels pending scenery placement")
	scene.bonfire_controls.placing = false
	var vine: Node3D = manager.get_object(water.foliage)
	var vine_scale := vine.global_basis.get_scale()
	check(absf(vine.global_basis.orthonormalized().get_euler().x - PI * 0.5) < 0.00001, "plant creation preserves the imported ninety-degree model tilt")
	tool.open_object("island_object", water.foliage)
	var vine_before := vine.global_transform
	tool.frame.select(1)
	check(tool.movement_basis().y.is_equal_approx(Vector3.UP), "object-local movement stays horizontal even for tilted surface models")
	check(tool.begin_edit("test") and tool.rotate_by(Vector3.UP, 0.4), "rotate a tilted plant by heading")
	tool.finish_edit()
	check(vine.global_basis.get_scale().is_equal_approx(vine_scale), "heading changes preserve the original model scale")
	tool.undo()
	check(vine.global_transform.is_equal_approx(vine_before), "Undo restores a tilted plant exactly")
	tool.frame.select(0)
	tool.close_tool()
	check(manager.place_at(first.palm, Vector3(350, 20, -200), "water").is_empty(), "move an existing palm from ground to water")
	var palm: Node3D = manager.get_object(first.palm)
	check(manager.set_parameter(first.palm, "height_offset", -1.25).is_empty() and is_equal_approx(palm.global_position.y, -1.25), "height offset supports submerged placement")
	check(manager.set_parameter(first.palm, "scale", 1.65).is_empty(), "resize one scenery object")
	var copy: Dictionary = manager.create_object(manager.states[first.palm].asset_id, Vector3(375, 0, -200), "water", first.palm)
	check(copy.has("object") and copy.id != first.palm, "duplicate gets its own identity")
	if copy.has("object"):
		check(copy.object.global_basis.is_equal_approx(palm.global_basis) and manager.states[copy.id].height_offset == -1.25, "duplicate preserves appearance, tilt, scale and surface offset")
	check(manager.remove_object(first.house).is_empty(), "remove an existing hut individually")
	var preserved: Dictionary = manager.settings_snapshot()
	scene.island_controls.seed_input.value = 12345
	scene.island_controls._generate()
	check(manager.settings_snapshot() == preserved and manager.get_object(first.rock) == original, "terrain regeneration preserves edited poses and node identities")
	check(manager.get_object(first.house) == null, "regeneration does not resurrect deleted scenery")
	island.hide()
	check(palm.is_visible_in_tree() and vine.is_visible_in_tree(), "independent objects remain visible when the landscape is hidden")
	var ray: Dictionary = manager.ray_hit(Vector3(220, 30, -200), Vector3.DOWN, "water")
	check(not ray.has("error") and not manager.ray_hit(Vector3.ZERO, Vector3.ZERO, "water").get("error", "").is_empty(), "water placement ray works without land and rejects zero direction")
	check(manager.create_object(manager.states[first.palm].asset_id, Vector3.ZERO, "land").has("error"), "hidden terrain cannot be used for ground placement")
	island.show()
	scene.island_controls.populate_input.button_pressed = false
	scene.island_controls._generate()
	check(manager.settings_snapshot() == preserved and manager.objects.size() == preserved.objects.size(), "disabling generated population preserves all independent edits")
	scene.island_controls.populate_input.button_pressed = true
	scene.island_controls.seed_input.value = 42
	scene.island_controls._generate()

	var before_invalid: Dictionary = manager.settings_snapshot()
	check(manager.create_object("not-a-model", Vector3.ZERO, "water").has("error"), "unknown assets report an error")
	check(manager.create_object("ambientcg_rock030", Vector3.ZERO, "water").has("error"), "terrain textures cannot be created as objects")
	check(manager.create_object("pirate_rock_1", Vector3(INF, 0, 0), "water").has("error"), "nonfinite placement is rejected")
	check(not manager.place_at(water.palm, Vector3.ZERO, "bogus").is_empty(), "unknown placement surfaces are rejected")
	check(not manager.set_parameter(water.palm, "scale", 0.0).is_empty(), "singular scales are rejected")
	check(manager.settings_snapshot() == before_invalid, "invalid edits leave the existing composition unchanged")
	var invalid: Dictionary = preserved.duplicate(true)
	invalid.objects.append(invalid.objects[0].duplicate(true))
	check(not Scenery.validate(invalid).is_empty(), "duplicate saved identities are rejected")
	invalid = preserved.duplicate(true)
	invalid.objects[0].asset_id = "not-a-model"
	check(not Scenery.validate(invalid).is_empty(), "invalid saved models are rejected before scene mutation")
	invalid = preserved.duplicate(true)
	invalid.removed.append(first.rock)
	check(not Scenery.validate(invalid).is_empty(), "an object cannot be both present and removed")

	check(settings.export_settings(scene, prefix + ".json").is_empty(), "export edited scene JSON")
	check(manager.remove_object(first.palm).is_empty(), "alter scene before reload")
	check(settings.import_settings(scene, prefix + ".json").is_empty(), "reload scene JSON with independent objects")
	check(manager.settings_snapshot() == preserved, "scene JSON restores full transform precision, deletions and identities")
	controls.selected = first.palm
	controls._refresh()
	check(controls.choices.item_count == manager.objects.size() and controls.label_input.text == manager.states[first.palm].label, "Scenery UI lists the actual promoted and created objects")
	check(manager.set_parameter(first.palm, "label", "Water palm").is_empty(), "rename one scenery object")
	var saved: Dictionary = manager.settings_snapshot()
	scene.general_settings.default_buttons.island_objects.pressed.emit()
	var prefs: Dictionary = Preferences.new().load_preferences(scene.preferences_path)
	check(not prefs.has("error") and same_composition(prefs.menus.island_objects, saved), "Scenery Save as default retains exact transforms and deletion markers")
	var restored = load("res://waves1.tscn").instantiate()
	restored.preferences_path = scene.preferences_path
	root.add_child(restored)
	await process_frame
	check(restored.island_objects.settings_snapshot() == saved, "independent scenery defaults survive an actual application restart")
	restored.queue_free()
	await process_frame

	scene.preview_paused = true
	check(manager.create_object("pirate_rock_1", Vector3(450, 0, -200), "water").has("error") and not manager.remove_object(first.palm).is_empty(), "preview pause locks all scenery edits")
	scene.preview_paused = false
	scene.ensemble_preview_active = true
	check(not manager.set_parameter(first.palm, "label", "blocked").is_empty(), "ensemble preview locks scenery edits")
	scene.ensemble_preview_active = false
	var take_path := prefix + "-take.json"
	check(scene.take_capture.start(take_path, scene).is_empty(), "capture a real take containing edited scenery")
	if scene.take_capture.active:
		check(not manager.remove_object(first.palm).is_empty() and not tool.targets.global_error().is_empty(), "take capture prevents unrecorded scenery edits")
		for frame in 12:
			await process_frame
		scene.take_capture.stop()
		var take = preload("res://take_file.gd").new()
		check(take.load_take(take_path, scene).is_empty(), "captured scenery take validates and loads")
		if not take.data.is_empty():
			check(same_composition(take.data.settings.island_objects, saved), "take records the full-precision initial scenery composition")
			check(settings._apply(scene, take.data.settings, {}, {}).is_empty(), "offline scene restoration applies scenery before procedural generation")
			check(manager.settings_snapshot() == saved and take.apply_at(0.0, scene).is_empty(), "take seeking preserves saved scenery")
			var export_status := [""]
			scene.offline_export.status_changed.connect(func(text): export_status[0] = text)
			var error: String = scene.offline_export.start(take_path, prefix + ".mp4", 640, 360, 30, scene)
			check(error.is_empty(), "start a real offline export with independent scenery: " + error)
			if error.is_empty():
				root.disable_3d = true
				var deadline := Time.get_ticks_msec() + 120000
				while scene.offline_export.active and Time.get_ticks_msec() < deadline:
					await process_frame
				root.disable_3d = false
				check(not scene.offline_export.active and export_status[0].begins_with("Saved "), "scenery MP4 export completes: " + export_status[0])
				var executable := "ffmpeg"
				var arguments := PackedStringArray(["-v", "error", "-n", "-i", prefix + ".mp4", "-frames:v", "1", prefix + "-export.png"])
				if OS.has_environment("FLATPAK_ID"):
					executable = "/usr/bin/flatpak-spawn"
					arguments = PackedStringArray(["--host", "ffmpeg"]) + arguments
				var output := []
				check(OS.execute(executable, arguments, output, true) == 0 and FileAccess.file_exists(prefix + "-export.png"), "decode a real scenery export frame")
				var evidence := OS.get_cmdline_user_args()
				if not evidence.is_empty() and FileAccess.file_exists(prefix + "-export.png"):
					check(Image.load_from_file(prefix + "-export.png").save_png(evidence[0].path_join("scenery-export.png")) == OK, "save actual scenery export evidence")
		if FileAccess.file_exists(take.audio_path):
			DirAccess.remove_absolute(take.audio_path)
	scene.get_node("Hail").replaying = true
	check(not manager.set_parameter(first.palm, "scale", 2.0).is_empty(), "replay locks scenery edits")
	scene.get_node("Hail").replaying = false
	scene.offline_export.active = true
	check(not manager.place_at(first.palm, Vector3.ZERO, "water").is_empty(), "offline rendering locks scenery edits")
	scene.offline_export.active = false

	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		scene.get_node("Controls/Panel").hide()
		camera.global_position = Vector3(235, 10, -180)
		camera.look_at(Vector3(220, 2, -200))
		for frame in 5:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("scenery-objects.png")) == OK, "save rendered object placement evidence")
		controls.selected = first.palm
		controls.pressed.emit()
		for frame in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		check(controls.dialog.visible and controls.dialog.size.x <= root.size.x, "Scenery controls fit the application window")
		check(root.get_texture().get_image().save_png(args[0].path_join("scenery-controls.png")) == OK, "save rendered Scenery panel evidence")
		controls.dialog.hide()
	var nonuniform: Dictionary = saved.duplicate(true)
	nonuniform.objects[0].rotation = [0.3, 0.7, 0.1]
	nonuniform.objects[0].scale = [1.0, 2.0, 3.0]
	check(manager.apply_settings(nonuniform).is_empty(), "restore a valid nonuniformly scaled model")
	var scaled: Node3D = manager.get_object(nonuniform.objects[0].id)
	check(scaled.global_basis.get_scale().is_equal_approx(Vector3(1, 2, 3)), "restoration preserves local scale axes under rotation")
	tool.open_object("island_object", nonuniform.objects[0].id)
	tool._exact(true, 1, 60.0)
	check(scaled.global_basis.get_scale().is_equal_approx(Vector3(1, 2, 3)), "exact heading changes preserve nonuniform model scale")
	tool.close_tool()
	check(settings._apply(scene, baseline, {}, {}).is_empty(), "restore original generated scene")
	var legacy: Dictionary = baseline.duplicate(true)
	legacy.erase("island_objects")
	check(settings._apply(scene, legacy, {}, {}).is_empty() and manager.settings_snapshot() == Scenery.EMPTY, "legacy scenes regenerate their original unedited population")
	check(manager.objects.size() == population.placements.size(), "legacy import does not duplicate or lose existing scenery")
	scene.queue_free()
	await process_frame
	for file in [prefix + ".cfg", prefix + ".json", prefix + ".mp4", prefix + "-export.png", take_path]:
		if FileAccess.file_exists(file):
			check(DirAccess.remove_absolute(file) == OK, "clean scenery test fixtures")
	print("Independent scenery objects: ", "PASS" if failures == 0 else "FAIL")
	quit(int(failures != 0))
