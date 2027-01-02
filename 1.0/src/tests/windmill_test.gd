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
	for invalid in [["water"], ["sax", "sax"], [42], "sax"]:
		var candidate: Dictionary = Windmill.DEFAULTS.duplicate(true)
		candidate.closed_outlets = invalid
		check(not Windmill.validate(candidate).is_empty(), "invalid or duplicate outlet identities are rejected")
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
	var unit_state: Dictionary = mill.settings_snapshot()
	var base_position: Vector3 = mill.global_position
	var windmill_target := {"kind": "windmill", "id": "windmill", "node": mill, "label": "Windmill"}
	var unit_bounds: AABB = mill.global_transform * tool.targets.bounds(windmill_target)
	mill.advance(0.5, 0.3)
	var unit_flow: Dictionary = mill.settings_snapshot()
	check(mill.apply_settings(unit_state).is_empty(), "restore the unit-size windmill before resizing")
	for size in [0.5, 4.0]:
		check(mill.set_parameter("size_multiplier", size).is_empty() and mill.scale.is_equal_approx(Vector3.ONE * size),
			"the exact supported size boundary is accepted: " + str(size))
	controls.fields.size_multiplier.value = 2.5
	var enlarged: Dictionary = mill.settings_snapshot()
	var enlarged_bounds: AABB = mill.global_transform * tool.targets.bounds(windmill_target)
	check(is_equal_approx(mill.state.size_multiplier, 2.5) and mill.scale.is_equal_approx(Vector3.ONE * 2.5)
		and mill.global_position.is_equal_approx(base_position), "the UI uniformly resizes the complete windmill without moving its base")
	check(enlarged_bounds.size.distance_to(unit_bounds.size * 2.5) < 0.001,
		"actual world-space picking bounds grow with the windmill")
	var enlarged_foundation: MeshInstance3D = mill.get_node("Foundation")
	check(enlarged_foundation.to_global(Vector3(0, -0.125, 0)).distance_to(base_position) < 0.001,
		"the enlarged foundation remains seated at the original ground placement")
	var enlarged_hit: Vector3 = mill.to_global(Vector3(1.2, 0.125, 0))
	check(tool.targets.pick(enlarged_hit + Vector3.BACK * 8.0, Vector3.FORWARD).get("node") == mill,
		"picking the enlarged foundation outside its original footprint selects the windmill")
	mill.advance(0.5, 0.3)
	check(is_equal_approx(mill.state.pressure, unit_flow.pressure) and is_equal_approx(mill.state.angle, unit_flow.angle),
		"resizing leaves the same wind-driven pumping, pressure and sail speed")
	check(mill.apply_settings(enlarged).is_empty(), "restore the enlarged windmill after the airflow comparison")
	for value in [0.0, 0.49, 4.01, NAN, INF, true, "large"]:
		check(not mill.set_parameter("size_multiplier", value).is_empty() and mill.settings_snapshot() == enlarged,
			"invalid sizes are rejected without changing geometry or saved state: " + str(value))
	tool.open_tool(windmill_target)
	check(tool.begin_edit("test") and tool.translate_by(Vector3(1, 0, 0)), "move the resized windmill")
	tool.finish_edit()
	check(tool.begin_edit("test") and tool.rotate_by(Vector3.UP, 0.4), "rotate the resized windmill")
	tool.finish_edit()
	check(is_equal_approx(float(mill.state.heading), rad_to_deg(0.4)) and mill.scale.is_equal_approx(Vector3.ONE * 2.5),
		"heading extraction uses the resized basis without changing its size")
	tool.undo()
	tool.undo()
	check(mill.global_position.is_equal_approx(base_position) and mill.scale.is_equal_approx(Vector3.ONE * 2.5),
		"transform undo retains the visual size and returns the windmill to its base")
	tool.close_tool()
	if not args.is_empty():
		camera.global_position = base_position + outward.normalized() * 35.0 + Vector3.UP * 17.5
		camera.look_at(base_position + Vector3(3.75, 6.25, 0), Vector3.UP)
		for frame in 5:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].get_basename() + "-resized.png") == OK, "save the enlarged windmill for visual inspection")
	for change in [{"pressure": NAN}, {"wind_multiplier": -1.0}, {"angle": INF}, {"air_release": 2.0}, {"position": [0, "bad", 0]}, {"sails_locked": 1}]:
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
	var charged: Dictionary = mill.settings_snapshot()
	mill.state.pressure = 0.0
	mill.state.angle = 0.0
	mill.advance(0.5, 0.2)
	var slow: Dictionary = mill.settings_snapshot()
	mill.state.pressure = 0.0
	mill.state.angle = 0.0
	mill.advance(0.5, 0.4)
	check(is_equal_approx(mill.state.pressure, slow.pressure * 2.0) and is_equal_approx(mill.state.angle, slow.angle * 2.0), "doubling wind doubles sail rotation and pumping")
	check(mill.apply_settings(charged).is_empty(), "restore charged reservoir")
	controls.sail_lock.button_pressed = true
	var locked: Dictionary = mill.settings_snapshot()
	mill.advance(1.0, strength)
	mill.render_frame()
	check(mill.state.angle == locked.angle and mill.state.pressure < locked.pressure and mill.rotor_speed(strength) == 0.0, "the master lever freezes sails and pumping without removing wind or stored air")
	check(mill.brake_lever.rotation.z < 0.0, "the visible lever shows the locked position")
	controls.sail_lock.button_pressed = false
	mill.advance(1.0, strength)
	check(mill.state.angle != locked.angle and mill.state.pressure > locked.pressure - 0.02, "unlocking resumes wind-driven rotation and pumping")
	var manager = scene.get_node("Instruments")
	var consumers: Array[Node3D] = []
	for index in 2:
		var result: Dictionary = manager.create_instrument("saxophone")
		check(not result.has("error"), "add a shared-reservoir consumer")
		if result.has("error"):
			quit(1)
			return
		var sax: Node3D = result.instrument
		sax.move_receiver(mill.global_position + Vector3(8 + index * 3, 0, index * 4))
		sax.set_physics_process(false)
		sax.note_active = true
		sax.remaining = 10.0
		sax.envelope = 1.0
		sax.set_key_visual(true)
		consumers.append(sax)
	check(mill.set_parameter("sails_locked", true).is_empty(), "lock sails for combined-demand test")
	var before_demand: float = mill.state.pressure
	mill.advance(0.5, strength)
	var expected := before_demand - (0.24 + before_demand * Windmill.LEAK_RATE) * 0.5
	check(is_equal_approx(mill.state.pressure, expected), "two saxophones deplete one reservoir by their combined demand")
	mill.render_frame()
	check(mill.hoses.size() == 2 and consumers[0].pressure == consumers[1].pressure, "both consumers have hoses and receive the same pressure")
	check(mill.manifold != null and mill.outlets.size() == 2, "the manifold has an outlet for each saxophone")
	for sax in consumers:
		var hose: Node3D = mill.hoses[sax.instrument_id]
		var first: MeshInstance3D = hose.get_child(0)
		var last: MeshInstance3D = hose.get_child(hose.get_child_count() - 1)
		var outlet: Node3D = mill.outlets[sax.instrument_id]
		check(first.to_global(Vector3(0, -0.5, 0)).distance_to(outlet.to_global(Vector3(0, 0, 0.35))) < 0.001
			and last.to_global(Vector3(0, 0.5, 0)).distance_to(sax.air_inlet_position()) < 0.001,
			"the flexible hose joins the scaled manifold outlet and unchanged instrument inlet")
		check(is_equal_approx(first.global_basis.x.length(), 1.0), "external hoses retain their world-space thickness")
	controls.outlet_buttons[consumers[0].instrument_id].button_pressed = false
	check(consumers[0].pressure == 0.0 and consumers[1].pressure > 0.0 and is_equal_approx(mill.air_demand(), 0.12), "closing one UI outlet isolates only its instrument and demand")
	check(is_equal_approx(mill.outlets[consumers[0].instrument_id].get_node("ValveHandle").rotation.y, PI / 2.0), "the physical outlet handle shows the closed state")
	controls.outlet_buttons[consumers[0].instrument_id].button_pressed = true
	check(is_equal_approx(mill.air_demand(), 0.24), "opening the outlet restores shared demand")
	check(not mill.set_outlet_open("missing", false).is_empty(), "unknown outlets are rejected")
	if not args.is_empty():
		var target: Vector3 = mill.global_position + Vector3(5, 3, 1)
		camera.global_position = target + Vector3(12, 8, 22)
		camera.look_at(target, Vector3.UP)
		for frame in 5:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0]) == OK, "save connected saxophones and locked windmill for visual inspection")
	check(mill.set_outlet_open(consumers[0].instrument_id, false).is_empty(), "close an outlet before disabling its instrument")
	consumers[0].set_enabled(false)
	mill.render_frame()
	check(mill.state.closed_outlets.has(consumers[0].instrument_id) and mill.outlets.has(consumers[0].instrument_id) and not mill.hoses.has(consumers[0].instrument_id), "disabled instruments retain their closed outlet but lose their hose")
	check(is_equal_approx(mill.air_demand(), 0.12), "disabled instruments stop consuming air")
	scene._toggle_preview_pause()
	check(mill.air_demand() == 0.0, "global pause stops instrument demand")
	controls._refresh()
	check(not controls.fields.size_multiplier.editable and not mill.set_parameter("size_multiplier", 3.0).is_empty()
		and is_equal_approx(mill.state.size_multiplier, 2.5), "preview pause locks resizing in the UI and controller")
	check(not mill.set_outlet_open(consumers[0].instrument_id, true).is_empty() and not mill.outlet_open(consumers[0].instrument_id), "preview pause rejects outlet edits without changing valve state")
	scene._toggle_preview_pause()
	for sax in consumers:
		check(manager.remove_instrument(sax.instrument_id).is_empty(), "remove shared-reservoir consumer")
	mill.render_frame()
	check(mill.hoses.is_empty() and mill.outlets.is_empty() and mill.state.closed_outlets.is_empty() and mill.air_demand() == 0.0, "removing consumers cleans up hoses, manifold outlets, valve settings and demand")
	controls.sail_lock.button_pressed = false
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
	check(mill.set_parameter("sails_locked", true).is_empty(), "set the master lever before saving")
	saved = settings._snapshot(scene)
	check(settings._validate(saved, scene).is_empty(), "scene settings validate the windmill state")
	var bad: Dictionary = saved.duplicate(true)
	bad.windmill.pressure = -1.0
	check(not settings._validate(bad, scene).is_empty(), "scene settings reject invalid reservoir pressure")
	check(mill.set_parameter("wind_multiplier", 0.0).is_empty() and settings._apply(scene, saved, {}, {}).is_empty()
		and mill.state == saved.windmill, "scene settings restore the windmill and its reservoir")
	var settings_path := ProjectSettings.globalize_path("user://windmill-size-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()])
	check(settings.export_settings(scene, settings_path).is_empty(), "write an actual scene JSON with the enlarged windmill")
	check(mill.set_parameter("size_multiplier", 1.0).is_empty() and settings.import_settings(scene, settings_path).is_empty()
		and is_equal_approx(mill.state.size_multiplier, 2.5) and mill.scale.is_equal_approx(Vector3.ONE * 2.5),
		"scene JSON round-trip restores the multiplier and actual geometry")
	check(DirAccess.remove_absolute(settings_path) == OK, "remove the temporary windmill scene JSON")
	var performance = PerformanceTake.new()
	mill.state.pressure = 0.2
	mill.state.angle = 0.1
	performance.capture(0.0, scene)
	mill.state.pressure = 0.6
	mill.state.angle = 0.5
	check(mill.set_parameter("sails_locked", false).is_empty(), "unlock sails during the take")
	check(mill.set_parameter("size_multiplier", 3.0).is_empty(), "resize the windmill during the take")
	mill.render_frame()
	performance.capture(1.0, scene)
	mill.set_parameter("enabled", false)
	performance.capture(2.0, scene)
	var serialized: Array = JSON.parse_string(JSON.stringify(performance.frames))
	performance.frames.assign(serialized)
	check(PerformanceTake.validate(performance.frames, 2.0, scene, saved).is_empty(), "recorded windmill samples validate")
	check(performance.apply_at(0.5, scene).is_empty() and is_equal_approx(mill.state.pressure, 0.4) and is_equal_approx(mill.state.angle, 0.3) and mill.state.sails_locked, "take replay interpolates pressure and rotor motion while retaining the earlier lever state")
	check(mill.scale.is_equal_approx(Vector3.ONE * 2.5), "serialized take replay holds the earlier size until the recorded change")
	controls._refresh()
	check(not controls.fields.size_multiplier.editable and not mill.set_parameter("size_multiplier", 1.0).is_empty(),
		"replay locks resizing in the UI and controller")
	check(performance.apply_at(1.0, scene).is_empty() and not mill.state.sails_locked, "take replay restores unlocking at its recorded time")
	check(mill.scale.is_equal_approx(Vector3.ONE * 3.0), "take replay restores the resized geometry at its recorded time")
	check(performance.apply_at(2.0, scene).is_empty() and not mill.visible, "take replay restores removal")
	check(performance.apply_at(0.0, scene).is_empty() and mill.visible and is_equal_approx(mill.state.pressure, 0.2) and mill.state.sails_locked, "backward seeking restores the original windmill and locked lever")
	check(mill.scale.is_equal_approx(Vector3.ONE * 2.5), "backward seeking restores the earlier windmill size")
	var legacy_performance = PerformanceTake.new()
	legacy_performance.frames.assign(performance.frames.duplicate(true))
	for frame in legacy_performance.frames:
		if frame.has("windmill"):
			frame.windmill.erase("size_multiplier")
	check(PerformanceTake.validate(legacy_performance.frames, 2.0, scene, saved).is_empty()
		and legacy_performance.apply_at(0.0, scene).is_empty() and mill.scale.is_equal_approx(Vector3.ONE),
		"older recorded takes without a size multiplier restore unit-size geometry")
	var legacy: Dictionary = saved.duplicate(true)
	legacy.windmill.erase("sails_locked")
	legacy.windmill.erase("closed_outlets")
	legacy.windmill.erase("size_multiplier")
	check(settings._apply(scene, legacy, {}, {}).is_empty() and not mill.state.sails_locked and mill.state.closed_outlets.is_empty()
		and is_equal_approx(mill.state.size_multiplier, 1.0) and mill.scale.is_equal_approx(Vector3.ONE),
		"older windmill settings default to unit size, unlocked sails and open outlets")
	legacy.erase("windmill")
	check(settings._apply(scene, legacy, {}, {}).is_empty() and not mill.visible and not mill.replaying, "older scene settings disable the prototype and exit replay")
	scene.queue_free()
	await process_frame
	print("Windmill and bellows: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
