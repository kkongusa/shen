extends SceneTree

var failures := 0
var hits: Array = []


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
	scene.island_controls.enabled.button_pressed = false
	var manager = scene.get_node("Instruments")
	var clouds = scene.get_node("Clouds")
	var hail = scene.get_node("Hail")
	hail.collided.connect(func(_stone, receiver, note): hits.append([receiver.instrument_id, note]))
	var index: int = clouds.create_cloud()
	var other: int = clouds.create_cloud()
	var other_state: Dictionary = clouds.settings_snapshot()[other].duplicate(true)
	var score = clouds.emitters[index]
	var controls = scene.cloud_controls
	controls._select(index)
	check(score.set_target("water").is_empty(), "select water")
	controls.update_controls()
	var water_size: Vector3 = score.geometry().size
	check(controls.keep_cloud_size.disabled and controls.place_target.text == "Place above water", "water offers placement without footprint fitting")
	controls.place_target.pressed.emit()
	check(score.geometry().size == water_size and score.launch_map.size() == 128, "water placement preserves size and calibrates the water map")
	var kinds := ["mallet", "drum", "piano", "drum_kit"]
	var saved_kit_id := ""
	for i in kinds.size():
		var kind: String = kinds[i]
		var receiver: Node3D
		if kind == "mallet":
			receiver = manager.get_instrument("xylophone")
			check(receiver.set_enabled(true).is_empty(), "enable mallet")
		elif kind == "drum":
			receiver = manager.get_instrument("drum")
			check(receiver.set_enabled(true).is_empty(), "enable drum pad")
		else:
			var result: Dictionary = manager.create_instrument(kind)
			check(not result.has("error"), "create " + kind + ": " + str(result.get("error", "")))
			if result.has("error"):
				continue
			receiver = result.instrument
		receiver.global_position = Vector3(i * 200, 15, 20)
		receiver.global_rotation.y = 0.63
		if kind == "drum_kit":
			saved_kit_id = receiver.instrument_id
		check(score.set_target(receiver.instrument_id).is_empty(), "select " + kind)
		controls.update_controls()
		check(not controls.place_target.disabled, "placement is available for " + kind)
		controls.place_target.pressed.emit()
		check(score.launch_map == receiver.launch_points(), "fit captures the instance's actual note map for " + kind)
		var cloud: Node3D = clouds.objects[index]
		var old_cloud: Dictionary = score.geometry()
		receiver.global_position.x += 2.0
		check(score.geometry() == old_cloud and score.launch_map != receiver.launch_points(), "moving " + kind + " does not silently refit the cloud")
		controls.place_target.pressed.emit()
		check(score.launch_map == receiver.launch_points(), "explicit refit updates the moved " + kind)
		var size: Vector3 = cloud.get_node("Volume").mesh.size
		var reference := Transform3D(receiver.global_basis.orthonormalized(), receiver.hail_placement(0.0))
		var profile: Dictionary = receiver.cloud_fit_profile(reference)
		var launch_points: Dictionary = receiver.launch_points()
		check(not profile.has("error") and profile.targets.size() == launch_points.size(), "profile exposes each note's surface and safe point for " + kind)
		var footprint: AABB = profile.bounds
		check(is_equal_approx(size.x, footprint.size.x * 1.2) and is_equal_approx(size.z, footprint.size.z * 1.2), "cloud dimensions are exactly 120% of the full " + kind + " footprint")
		var original_origin: Vector3 = score.launch_origin
		check(score.calibrate().is_empty() and score.launch_origin.is_equal_approx(original_origin), "recalibration preserves the fitted footprint center for " + kind)
		var full_plan: Dictionary = hail.plan(score.launch_map, cloud, 1.0 / Engine.physics_ticks_per_second, 9.8, score.launch_origin, false, score.launch_basis)
		check(not full_plan.has("error"), "every " + kind + " launch point fits in its smaller cloud: " + str(full_plan.get("error", "")))
		if not full_plan.has("error"):
			for trajectory in full_plan.paths.values():
				check(Vector2(trajectory.position.x, trajectory.position.z).is_equal_approx(Vector2(trajectory.target.x, trajectory.target.z)), "fitted launch points remain vertically aligned for " + kind)
		if not profile.has("error"):
			for note_id in profile.targets:
				var target: Dictionary = profile.targets[note_id]
				check(target.surface.get_meta("hail_receiver") == receiver and target.point == launch_points[note_id] and not target.surface.find_children("*", "CollisionShape3D", true, false).is_empty(), "note targets expose the actual collider and launch point for " + kind)
				if kind in ["mallet", "piano"]:
					check(target.surface.get_meta("bar_index") == note_id - 21, "note maps to its own key or bar")
				elif kind == "drum_kit":
					check(target.surface.get_meta("kit_note") == note_id, "note maps to its own kit piece")
				else:
					check(target.surface == receiver.body, "drum pad notes share its actual surface")
				var shape: CollisionShape3D = target.surface.find_children("*", "CollisionShape3D", true, false)[0]
				var local: Vector3 = shape.to_local(target.point)
				if shape.shape is BoxShape3D:
					var half: Vector3 = shape.shape.size * 0.5
					check(absf(local.x) <= half.x and absf(local.z) <= half.z, "drop point is over its mapped rectangular surface")
				elif shape.shape is CylinderShape3D:
					check(Vector2(local.x, local.z).length() <= shape.shape.radius, "drop point is over its mapped circular surface")
		check((size.y > 12.0 if kind == "drum_kit" else size.y == 12.0) and cloud.global_basis.is_equal_approx(receiver.global_basis.orthonormalized()), "fit adjusts height only when needed and aligns orientation for " + kind)
		var top := -INF
		for mesh in receiver.find_children("*", "MeshInstance3D", true, false):
			var part: AABB = (cloud.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
			var margin_x := footprint.size.x * 0.1 - 0.001
			var margin_z := footprint.size.z * 0.1 - 0.001
			check(part.position.x >= -size.x * 0.5 + margin_x and part.end.x <= size.x * 0.5 - margin_x and part.position.z >= -size.z * 0.5 + margin_z and part.end.z <= size.z * 0.5 - margin_z, "full " + kind + " geometry has 10% margin per side")
			top = maxf(top, (mesh.global_transform * mesh.get_aabb()).end.y)
		var emission_y: float = cloud.to_global(Vector3(0, -size.y * 0.12, 0)).y
		check(emission_y >= top + score.drop_height, "emission region clears the whole " + kind)
		var note := 36 if kind == "drum_kit" else 60
		var expected := 35 if kind == "drum" else note
		score.source_notes = [{"time": 0.2, "note": note, "velocity": 100, "channel": 0}]
		score.duration = 0.4
		score._filter_notes()
		var error: String = score.play()
		check(error.is_empty(), "play from fitted cloud for " + kind + ": " + error)
		if error.is_empty():
			var trajectory: Dictionary = score.trajectory_plan.paths[note]
			check(Vector2(trajectory.position.x, trajectory.position.z).is_equal_approx(Vector2(trajectory.target.x, trajectory.target.z)), "fitted hail falls directly above " + kind)
			check(trajectory.position.y >= top + score.drop_height, "hail starts above the full fitted " + kind)
			var before: Dictionary = score.geometry()
			check(not score.fit_above_instrument().is_empty() and score.geometry() == before, "active cloud cannot be refitted")
			var deadline := Time.get_ticks_msec() + 20000
			while not hits.has([receiver.instrument_id, expected]) and Time.get_ticks_msec() < deadline:
				await physics_frame
				await process_frame
			check(hits.has([receiver.instrument_id, expected]), "actual hail hits fitted " + kind)
		score.stop()
		hail.clear()
		receiver.global_position += Vector3(3, 0, -1)
		receiver.global_rotation.y += 0.4
		check(score.place_above_target().is_empty() and cloud.global_basis.is_equal_approx(receiver.global_basis.orthonormalized()), "placing a fitted cloud follows the moved and rotated " + kind)
		var placed_plan: Dictionary = hail.plan(score.launch_map, cloud, 1.0 / Engine.physics_ticks_per_second, 9.8, score.launch_origin, false, score.launch_basis)
		check(not placed_plan.has("error"), "placed fitted cloud retains all launch points for " + kind)
		if not placed_plan.has("error"):
			for trajectory in placed_plan.paths.values():
				check(Vector2(trajectory.position.x, trajectory.position.z).is_equal_approx(Vector2(trajectory.target.x, trajectory.target.z)), "placed fitted cloud retains vertical alignment for " + kind)
		if kind == "mallet":
			var performance = scene.performance_controls
			performance.cloud_id = clouds.configurations[index].id
			performance._refresh()
			var previous: Dictionary = score.geometry()
			scene.general_settings.values.cloud_footprint_percent = 150.0
			check(score.geometry() == previous, "changing the default does not resize a placed cloud")
			performance.actions.place.pressed.emit()
			var custom_fit: Dictionary = score.geometry()
			check(is_equal_approx(custom_fit.size.x, footprint.size.x * 1.5)
				and is_equal_approx(custom_fit.size.z, footprint.size.z * 1.5), "Performance placement also uses the adjustable footprint default")
			controls.keep_cloud_size.button_pressed = true
			scene.general_settings.values.cloud_footprint_percent = 120.0
			check(performance.toggles.keep_cloud_size.button_pressed, "both panels share the cloud's Keep current size option")
			performance.actions.place.pressed.emit()
			check(score.geometry() == custom_fit and score.settings_snapshot().keep_current_size, "keeping size preserves custom dimensions at the same fitted pose")
			controls.keep_cloud_size.button_pressed = false
		if kind != "drum_kit":
			check(receiver.set_enabled(false).is_empty(), "disable " + kind)
		check(clouds.settings_snapshot()[other] == other_state, "fitting does not change other clouds")
	check(not saved_kit_id.is_empty(), "kit was available")
	var pad = manager.get_instrument("drum")
	check(pad.set_enabled(true).is_empty(), "enable the maximum-size pad")
	pad.pad_bounds = AABB(Vector3(-40, 0.3, -40), Vector3(80, 0.2, 80))
	pad._rebuild()
	check(score.set_target(pad.instrument_id).is_empty() and score.fit_above_instrument().is_empty(), "fit the maximum supported pad dimensions")
	var large: Vector3 = clouds.objects[index].get_node("Volume").mesh.size
	check(large.x > 80.0 and large.z > 80.0 and large.x <= clouds.MAX_FOOTPRINT_SIZE and large.z <= clouds.MAX_FOOTPRINT_SIZE, "maximum pad fits within the expanded cloud limit")
	var before: Dictionary = score.geometry()
	pad.scale = Vector3.ONE * 4.0
	check(not score.fit_above_instrument().is_empty() and score.geometry() == before, "oversize fits fail without altering the cloud")
	pad.scale = Vector3.ONE * 0.01
	check(score.fit_above_instrument().contains("minimum") and score.geometry() == before, "undersize fits fail without altering the cloud")
	pad.scale = Vector3.ONE
	var settings = preload("res://settings_file.gd").new()
	var snapshot: Dictionary = settings._snapshot(scene)
	check(settings._validate(snapshot, scene).is_empty(), "fitted cloud sizes are valid scene settings")
	var invalid := snapshot.duplicate(true)
	invalid.clouds[index].size[0] = clouds.MAX_FOOTPRINT_SIZE + 1.0
	check(not settings._validate(invalid, scene).is_empty(), "oversized horizontal dimensions are rejected")
	invalid = snapshot.duplicate(true)
	invalid.clouds[index].size[1] = clouds.MAX_HEIGHT + 1.0
	check(not settings._validate(invalid, scene).is_empty(), "the cloud height limit remains unchanged")
	invalid = snapshot.duplicate(true)
	invalid.clouds[index].midi.fit_centered = 1
	check(not settings._validate(invalid, scene).is_empty(), "invalid fitted alignment settings are rejected")
	var legacy := snapshot.duplicate(true)
	legacy.clouds[index].midi.erase("fit_centered")
	check(settings._validate(legacy, scene).is_empty(), "older cloud settings without fitted alignment remain valid")
	var fitted_midi: Dictionary = score.settings_snapshot()
	check(score.apply_settings(legacy.clouds[index].midi).is_empty() and not score.fit_centered, "legacy settings retain the original anchor behavior")
	check(score.apply_settings(fitted_midi).is_empty() and score.fit_centered, "fitted alignment can be restored")
	var path := "user://cloud-fit-%d.json" % OS.get_process_id()
	var expected_clouds: Array = clouds.settings_snapshot()
	check(settings.export_settings(scene, path).is_empty(), "export fitted cloud settings")
	check(settings.import_settings(scene, path).is_empty() and JSON.stringify(clouds.settings_snapshot()) == JSON.stringify(expected_clouds), "fitted cloud settings and maps round trip")
	score = clouds.emitters[index]
	var restored_origin: Vector3 = score.launch_origin
	check(score.fit_centered and score.calibrate().is_empty() and score.launch_origin.is_equal_approx(restored_origin), "restored fitted clouds retain centered recalibration")
	check(score.set_target("water").is_empty() and not score.fit_centered, "changing references clears fitted alignment")
	check(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK, "remove cloud fit fixture")
	scene.queue_free()
	await process_frame
	if failures == 0:
		print("Shared instrument cloud fitting: PASS")
	quit(1 if failures else 0)
