extends SceneTree

const Windmill = preload("res://windmill.gd")
const PerformanceTake = preload("res://performance_take.gd")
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
	scene.island_controls.enabled.button_pressed = true
	scene.island_controls.populate_input.button_pressed = false
	scene.island_controls._generate()
	scene.get_node("Island/Population").hide()
	scene.island_objects.hide()
	var mill = scene.windmill
	var controls = scene.windmill_controls
	mill.set_process(false)
	check(not mill.visible and mill.rotor == null and mill.state == Windmill.DEFAULTS, "the windmill is disabled and allocates no geometry by default")
	var island = scene.get_node("Island")
	var water = scene.ocean.get_node("Water")
	var beach := Vector3.ZERO
	var found := false
	for z in range(-60, 61, 2):
		for x in range(-60, 61, 2):
			var ground: Vector2 = island.ground_at(Vector2(x, z))
			if is_finite(ground.x) and ground.x > water.global_position.y + 0.2 and ground.x < water.global_position.y + 1.0 and ground.y < 0.2:
				beach = island.to_global(Vector3(x, ground.x, z))
				found = true
				break
		if found:
			break
	check(found, "find suitable island ground")
	if not found:
		quit(1)
		return
	check(mill.place_ray(beach + Vector3.UP * 30, Vector3.DOWN).is_empty() and mill.visible and mill.rotor != null, "placing on the island builds the prototype")
	check(not mill.place_at(Vector3(10000, 0, 10000)).is_empty(), "placement rejects water")
	var tool = scene.transform_tool
	tool.open_tool()
	var windmill_index := -1
	for index in tool.catalog.size():
		if tool.catalog[index].kind == "windmill":
			windmill_index = index
			break
	check(windmill_index >= 0, "the main Move / rotate dropdown lists the enabled windmill")
	if windmill_index >= 0:
		tool.choices.select(windmill_index)
		tool.choices.item_selected.emit(windmill_index)
		check(tool.selected.node == mill and tool.positions[1].editable and not tool.rotations[0].editable
			and tool.rotations[1].editable and not tool.rotations[2].editable, "selecting the windmill allows 3D movement and heading-only rotation")
		var foundation: MeshInstance3D = mill.get_node("Foundation")
		var ray_origin := foundation.to_global(Vector3(0, 0, 4))
		var ray_direction := (foundation.global_position - ray_origin).normalized()
		check(tool.targets.pick(ray_origin, ray_direction).get("node") == mill, "clicking the windmill geometry selects it")
		var original: Transform3D = mill.global_transform
		check(tool.begin_edit("test") and tool.translate_by(Vector3(1, 2, -1)), "move the windmill in all three dimensions")
		tool.finish_edit()
		var moved: Transform3D = mill.global_transform
		check(moved.origin.is_equal_approx(original.origin + Vector3(1, 2, -1))
			and Vector3(mill.state.position[0], mill.state.position[1], mill.state.position[2]).is_equal_approx(moved.origin), "movement updates saved position")
		mill.state.pressure = 0.4
		tool.undo()
		check(mill.global_transform.is_equal_approx(original) and is_equal_approx(mill.state.pressure, 0.4), "undo restores the pose without rewinding pressure")
		tool.redo()
		check(mill.global_transform.is_equal_approx(moved), "redo restores windmill movement")
		check(tool.begin_edit("test") and tool.rotate_by(Vector3.UP, 0.4), "rotate the windmill heading")
		tool.finish_edit()
		check(mill.global_position.is_equal_approx(moved.origin) and is_equal_approx(float(mill.state.heading), rad_to_deg(0.4)), "heading rotation pivots around the base and updates saved state")
		tool.undo()
		check(mill.global_transform.is_equal_approx(moved), "undo restores the original heading")
		check(tool.begin_edit("test") and not tool.rotate_by(Vector3.RIGHT, 0.2), "windmill pitch is rejected")
		tool.cancel_edit()
		tool.undo()
		mill.state.pressure = 0.0
		check(mill.global_transform.is_equal_approx(original), "undo returns the windmill to its original location")
	tool.close_tool()
	controls.pressed.emit()
	var shortcut: Button
	for child in controls.place_button.get_parent().get_children():
		if child is Button and child.text == "Move / rotate...":
			shortcut = child
	check(shortcut != null, "windmill controls provide the shared transform shortcut")
	if shortcut != null:
		shortcut.pressed.emit()
		check(tool.active and tool.selected.get("node") == mill and not controls.dialog.visible, "the windmill shortcut selects it and closes the settings dialog")
	tool.close_tool()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var outward: Vector3 = mill.global_position - island.global_position
	outward.y = 0.0
	camera.global_position = mill.global_position + outward.normalized() * 14.0 + Vector3.UP * 7.0
	camera.look_at(mill.global_position + Vector3(1.5, 2.5, 0), Vector3.UP)
	camera.set_process(false)
	camera.set_physics_process(false)
	scene.get_node("Controls").hide()
	mill.set_paused(true)
	for frame in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var with_mill := root.get_texture().get_image()
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		check(with_mill.save_png(args[0]) == OK, "save windmill render evidence")
	mill.hide()
	for frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var without_mill := root.get_texture().get_image()
	var changed_pixels := 0
	for y in range(0, with_mill.get_height(), 3):
		for x in range(0, with_mill.get_width(), 3):
			var a := with_mill.get_pixel(x, y)
			var b := without_mill.get_pixel(x, y)
			if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.1:
				changed_pixels += 1
	check(changed_pixels > 100, "the windmill geometry is visible in the rendered scene")
	mill.show()
	mill.set_paused(false)
	for change in [{"pressure": NAN}, {"wind_multiplier": -1.0}, {"angle": INF}, {"air_release": 2.0}, {"position": [0, "bad", 0]}]:
		var invalid: Dictionary = mill.settings_snapshot()
		invalid.merge(change, true)
		check(not Windmill.validate(invalid).is_empty(), "invalid windmill state is rejected: " + str(change))
	var strength: float = mill.wind_strength()
	check(strength > 0.0, "the existing weather provides wind")
	var initial_angle: float = mill.state.angle
	var initial_top: float = mill.bellows_top.position.y
	for step in 100:
		mill.advance(0.1, strength)
	mill.render_frame()
	check(mill.state.pressure > 0.3 and mill.state.angle != initial_angle, "wind turns the rotor and builds reservoir pressure")
	check(not is_equal_approx(mill.bellows_top.position.y, initial_top) and is_equal_approx(mill.rotor.rotation.z, mill.crank.rotation.z), "the bellows and crank follow the rotating sails")
	var filled: float = mill.state.pressure
	controls.fields.wind_multiplier.value = 0.0
	controls.fields.air_release.value = 1.0
	check(mill.wind_strength() == 0.0 and mill.state.air_release == 1.0, "test controls change weather wind and open the valve")
	var held_angle: float = mill.state.angle
	for step in 100:
		mill.advance(0.1, mill.wind_strength())
	check(mill.state.pressure < filled * 0.2 and mill.state.angle == held_angle, "without wind the rotor stops and the open valve drains the reservoir")
	scene._toggle_preview_pause()
	check(mill.paused and not mill.set_parameter("air_release", 0.0).is_empty(), "global pause freezes the mill and locks edits")
	scene._toggle_preview_pause()
	check(not mill.paused, "global resume restores the mill")
	controls.fields.air_release.value = 0.0
	controls.fields.wind_multiplier.value = 1.0
	check(scene.weather.set_preset("winter_snow", 0.0).is_empty() and mill.wind_strength() > strength, "weather changes affect the drive wind")
	mill.set_process(true)
	var before_live: Dictionary = mill.settings_snapshot()
	await create_timer(0.25).timeout
	check(mill.state.pressure > before_live.pressure and mill.state.angle != before_live.angle, "the running scene advances the windmill and pressure")
	scene._toggle_preview_pause()
	var paused_live: Dictionary = mill.settings_snapshot()
	await create_timer(0.15).timeout
	check(mill.settings_snapshot() == paused_live, "preview pause stops live windmill motion and pressure")
	scene._toggle_preview_pause()
	mill.set_process(false)
	controls._place()
	check(controls.placing, "the windmill placement tool starts")
	scene.bonfire_controls._place()
	check(not controls.placing and scene.bonfire_controls.placing, "other placement tools cancel windmill placement")
	scene.bonfire_controls.placing = false
	var settings = preload("res://settings_file.gd").new()
	var saved: Dictionary = settings._snapshot(scene)
	check(settings._validate(saved, scene).is_empty(), "scene settings validate the windmill state")
	var bad: Dictionary = saved.duplicate(true)
	bad.windmill.pressure = -1.0
	check(not settings._validate(bad, scene).is_empty(), "scene settings reject invalid reservoir pressure")
	check(mill.set_parameter("wind_multiplier", 0.0).is_empty() and settings._apply(scene, saved, {}, {}).is_empty()
		and mill.state == saved.windmill, "scene settings restore the windmill and its reservoir")
	var performance = PerformanceTake.new()
	mill.state.pressure = 0.2
	mill.state.angle = 0.1
	performance.capture(0.0, scene)
	mill.state.pressure = 0.6
	mill.state.angle = 0.5
	mill.render_frame()
	performance.capture(1.0, scene)
	mill.set_parameter("enabled", false)
	performance.capture(2.0, scene)
	check(PerformanceTake.validate(performance.frames, 2.0, scene, saved).is_empty(), "recorded windmill samples validate")
	check(performance.apply_at(0.5, scene).is_empty() and is_equal_approx(mill.state.pressure, 0.4) and is_equal_approx(mill.state.angle, 0.3), "take replay interpolates pressure and rotor motion")
	check(performance.apply_at(2.0, scene).is_empty() and not mill.visible, "take replay restores removal")
	check(performance.apply_at(0.0, scene).is_empty() and mill.visible and is_equal_approx(mill.state.pressure, 0.2), "backward seeking restores the original windmill state")
	var legacy: Dictionary = saved.duplicate(true)
	legacy.erase("windmill")
	check(settings._apply(scene, legacy, {}, {}).is_empty() and not mill.visible and not mill.replaying, "older scene settings disable the prototype and exit replay")
	scene.queue_free()
	await process_frame
	print("Windmill and bellows: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
