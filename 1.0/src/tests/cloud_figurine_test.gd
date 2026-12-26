extends SceneTree

const ModelBounds = preload("res://island_asset_catalog.gd")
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
	scene.ocean.get_node("Water").map_size = 128
	var clouds = scene.get_node("Clouds")
	var controls = scene.cloud_controls
	controls._create()
	check(not clouds.objects[0].has_node("Figurine"), "new clouds retain the original appearance")
	controls.figurine_choice.select(1)
	controls.figurine_choice.item_selected.emit(1)
	var figurine: Node3D = clouds.objects[0].get_node_or_null("Figurine")
	check(figurine != null and controls.figurine_height.editable, "Appearance selection creates the actual figurine")
	if figurine == null:
		quit(1)
		return
	var bounds := ModelBounds.model_bounds(figurine)
	check(absf(bounds.size.y - 2.0) < 0.001, "staged GLB preserves the two-metre model height")
	var meshes := figurine.find_children("*", "MeshInstance3D", true, false)
	check(meshes.size() == 1, "Buddha model contains its expected mesh")
	for mesh in meshes:
		var material: Material = mesh.get_active_material(0)
		check(material is StandardMaterial3D, "Buddha uses a standard PBR material")
		if material is StandardMaterial3D:
			check(material.albedo_texture != null and material.normal_enabled and material.normal_texture != null
				and material.metallic_texture != null and material.roughness_texture != null, "all four supplied texture maps survive GLB import")
	controls.figurine_height.value = 12.0
	controls.figurine_heading.value = 90.0
	controls.figurine_offset.value = -0.5
	var transformed: AABB = figurine.transform * bounds
	check(absf(transformed.size.y - 12.0) < 0.001 and absf(transformed.get_center().x) < 0.001
		and absf(transformed.get_center().z) < 0.001, "display height scales uniformly and keeps the base centred")
	check(absf(transformed.position.y - (clouds.objects[0].get_node("Volume").mesh.size.y * 0.25 - 0.5)) < 0.001,
		"the base sits at the upper cloud surface with the requested offset")
	check(absf(figurine.rotation.y - PI / 2.0) < 0.001, "heading changes the rendered model")
	clouds.move_cloud(0, Vector3(1.0, 10.0, 3.0))
	clouds.configurations[0].rotation = [0.0, -0.3, 0.0]
	controls.size_inputs[1].value = 20.0
	check(absf((figurine.transform * bounds).position.y - 4.5) < 0.001
		and figurine.global_transform.is_equal_approx(clouds.objects[0].global_transform * figurine.transform),
		"figurine placement follows cloud resizing, movement and rotation")
	var cloud_pose: Transform3D = clouds.objects[0].transform
	for axis in 3:
		controls.figurine_position_inputs[axis].value = [3.0, 1.5, -2.0][axis]
		controls.figurine_rotation_inputs[axis].value = [20.0, -15.0, 30.0][axis]
	var base := Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	check((figurine.transform * base).is_equal_approx(Vector3(3.0, 6.0, -2.0))
		and clouds.objects[0].transform == cloud_pose, "XYZ tweaks move the figurine's base without moving its cloud")
	var expected_rotation := Basis.from_euler(Vector3(deg_to_rad(20.0), deg_to_rad(75.0), deg_to_rad(30.0)))
	check(figurine.basis.get_rotation_quaternion().angle_to(expected_rotation.get_rotation_quaternion()) < 0.001
		and figurine.scale.is_equal_approx(Vector3.ONE * 6.0), "full rotation tweaks preserve uniform height scaling and add to heading")
	var current: Dictionary = clouds.configurations[0].figurine.duplicate(true)
	clouds.emitters[0].active = true
	controls.update_controls()
	check(controls.figurine_choice.disabled and not controls.figurine_height.editable
		and not controls.figurine_position_inputs[0].editable and not controls.figurine_rotation_inputs[0].editable
		and not clouds.set_figurine(0, clouds.FIGURINE_DEFAULTS).is_empty(), "active playback locks figurine changes")
	clouds.emitters[0].active = false
	controls.update_controls()
	var settings = scene.SettingsFile.new()
	var file := "user://cloud-figurine-test-%d.json" % OS.get_process_id()
	check(settings.export_settings(scene, file).is_empty(), "export selected figurine")
	controls._create()
	check(not clouds.objects[1].has_node("Figurine"), "figurine selection does not leak to other clouds")
	check(settings.import_settings(scene, file).is_empty() and clouds.objects.size() == 1
		and clouds.configurations[0].figurine == current and clouds.objects[0].has_node("Figurine"), "scene settings restore the selected model and transforms")
	var snapshot: Dictionary = settings._snapshot(scene)
	var older_figurine := snapshot.duplicate(true)
	older_figurine.clouds[0].figurine.erase("position")
	older_figurine.clouds[0].figurine.erase("rotation")
	check(settings._validate(older_figurine, scene).is_empty(), "older figurine settings without XYZ tweaks remain valid")
	controls.apply_settings(older_figurine.clouds)
	var restored: Node3D = clouds.objects[0].get_node("Figurine")
	check((restored.transform * base).is_equal_approx(Vector3(0.0, 4.5, 0.0))
		and absf(restored.rotation.y - PI / 2.0) < 0.001, "older settings retain heading and seating with zero new offsets")
	controls.apply_settings(snapshot.clouds)
	restored = clouds.objects[0].get_node("Figurine")
	check((restored.transform * base).is_equal_approx(Vector3(3.0, 6.0, -2.0))
		and restored.basis.get_rotation_quaternion().angle_to(expected_rotation.get_rotation_quaternion()) < 0.001,
		"restored XYZ tweaks reproduce the rendered pose")
	for field in ["position", "rotation"]:
		for vector in [[0, 0], [0, INF, 0], [0, "invalid", 0]]:
			var malformed := snapshot.duplicate(true)
			malformed.clouds[0].figurine[field] = vector
			check(not settings._validate(malformed, scene).is_empty(), "reject malformed figurine vector: " + field)
	for field in ["asset", "height", "heading", "offset_y"]:
		var malformed := snapshot.duplicate(true)
		malformed.clouds[0].figurine[field] = {"asset": "../other.glb", "height": INF, "heading": 181, "offset_y": -41}[field]
		check(not settings._validate(malformed, scene).is_empty(), "reject malformed figurine setting: " + field)
	var invalid := current.duplicate(true)
	invalid.asset = "missing"
	check(not clouds.set_figurine(0, invalid).is_empty() and clouds.configurations[0].figurine == current
		and clouds.objects[0].has_node("Figurine"), "invalid selection preserves the existing figurine")
	var legacy := snapshot.duplicate(true)
	legacy.clouds[0].erase("figurine")
	check(settings._validate(legacy, scene).is_empty(), "legacy cloud settings remain valid")
	controls.apply_settings(legacy.clouds)
	check(not clouds.objects[0].has_node("Figurine") and clouds.configurations[0].figurine.asset == "none", "legacy cloud restore defaults to no figurine")
	controls.figurine_choice.select(1)
	controls.figurine_choice.item_selected.emit(1)
	check(clouds.objects[0].has_node("Figurine"), "figurine can be selected again after legacy restore")
	controls.figurine_choice.select(0)
	controls.figurine_choice.item_selected.emit(0)
	check(not clouds.objects[0].has_node("Figurine") and not controls.figurine_height.editable, "None removes the model and disables transform fields")
	check(not controls.figurine_position_inputs[0].editable and not controls.figurine_rotation_inputs[0].editable,
		"None also disables XYZ tweak fields")
	check(DirAccess.remove_absolute(ProjectSettings.globalize_path(file)) == OK, "remove test settings")
	print("Cloud figurine tests: %d failure(s)" % failures)
	scene.queue_free()
	quit(1 if failures else 0)
