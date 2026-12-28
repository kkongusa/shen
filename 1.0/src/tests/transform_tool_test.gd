extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func ticks(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame


func key(code: Key, pressed: bool, shift: bool = false, ctrl: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func mouse(position: Vector2, relative := Vector2.ZERO, shift: bool = false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	event.relative = relative
	event.shift_pressed = shift
	root.push_input(event, true)


func button(position: Vector2, pressed: bool, code: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = position
	event.global_position = position
	event.button_index = code
	event.pressed = pressed
	root.push_input(event, true)


func screenshot(title: String) -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join(title + ".png")) == OK, "save transform UI evidence")


func models(scene: Node) -> void:
	var manager = scene.get_node("Instruments")
	var tool = scene.transform_tool
	for kind in ["mallet", "piano", "drum_kit"]:
		var result: Dictionary = manager.create_instrument(kind)
		check(not result.has("error"), "create transformable " + kind)
		if not result.has("instrument"):
			continue
		var receiver: Node3D = result.instrument
		tool.open_object("instrument", receiver.instrument_id)
		var original: Transform3D = receiver.global_transform
		check(tool.begin_edit("test") and tool.translate_by(Vector3(1, 2, 3)), "move " + kind)
		tool.finish_edit()
		check(receiver.global_position.is_equal_approx(original.origin + Vector3(1, 2, 3)), "move whole model including collision surfaces")
		tool.undo()
		check(receiver.global_transform.is_equal_approx(original), "undo " + kind + " placement")
		var pivot: Vector3 = tool.targets.pivot(tool.selected)
		check(tool.begin_edit("test") and tool.rotate_by(Vector3.UP, 0.3), "rotate " + kind)
		tool.finish_edit()
		check(tool.targets.pivot(tool.selected).is_equal_approx(pivot), "rotate " + kind + " about its own center")
		tool.undo()
		check(receiver.global_transform.is_equal_approx(original), "undo " + kind + " rotation")


func keyboard(scene: Node, receiver: Node3D) -> void:
	var tool = scene.transform_tool
	tool.open_object("instrument", receiver.instrument_id)
	tool.mode.select(0)
	tool.frame.select(0)
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = Vector3(35, 30, 45)
	camera.look_at(receiver.global_position)
	var original := receiver.global_position
	var forward: Vector3 = tool.movement_basis() * Vector3.FORWARD
	key(KEY_UP, true)
	key(KEY_UP, false)
	check(receiver.global_position.is_equal_approx(original + forward * 0.1) and absf(forward.x) > 0.2 and absf(forward.z) > 0.2, "arrow taps move along the oblique camera heading while preserving height")
	tool.undo()
	key(KEY_UP, true, true)
	key(KEY_UP, false, true)
	check(receiver.global_position.is_equal_approx(original + forward * 0.01), "Shift preserves one-centimetre fine nudging")
	tool.undo()
	key(KEY_UP, true, false, true)
	key(KEY_UP, false, false, true)
	check(receiver.global_position.is_equal_approx(original + forward * 0.5), "Ctrl gives independent coarse movement")
	tool.undo()
	var count: int = tool.undo_stack.size()
	key(KEY_RIGHT, true)
	await ticks(36)
	key(KEY_RIGHT, false)
	check(receiver.global_position.distance_to(original) > 0.5 and tool.undo_stack.size() == count + 1, "holding an arrow travels continuously and creates one undo operation")
	key(KEY_Z, true, false, true)
	key(KEY_Z, false, false, true)
	check(receiver.global_position.is_equal_approx(original), "Ctrl+Z undoes a whole held-key movement")
	key(KEY_Z, true, true, true)
	key(KEY_Z, false, true, true)
	check(receiver.global_position.distance_to(original) > 0.5, "Ctrl+Shift+Z redoes movement")
	tool.undo()
	var field: LineEdit = tool.move_step.get_line_edit()
	field.grab_focus()
	await ticks(1)
	key(KEY_RIGHT, true)
	await ticks(3)
	key(KEY_RIGHT, false)
	check(receiver.global_position.is_equal_approx(original), "editing numbers never nudges objects")
	field.release_focus()
	tool.frame.select(3)
	tool.heading.value = 123.0
	var expected := Basis(Vector3.UP, deg_to_rad(123.0)) * Vector3.FORWARD
	key(KEY_UP, true)
	key(KEY_UP, false)
	check(receiver.global_position.is_equal_approx(original + expected * 0.1), "custom movement bearing does not require rotating the object")
	tool.undo()
	tool.frame.select(1)
	var saved_basis: Basis = receiver.global_basis
	receiver.global_rotation.y = 0.6
	var local_forward: Vector3 = -receiver.global_basis.z
	key(KEY_UP, true)
	key(KEY_UP, false)
	check(receiver.global_position.is_equal_approx(original + local_forward * 0.1), "object-local nudging follows the instrument's heading")
	tool.undo()
	receiver.global_basis = saved_basis
	tool.frame.select(2)
	tool.mode.select(1)
	key(KEY_LEFT, true)
	key(KEY_LEFT, false)
	check(receiver.global_basis.is_equal_approx(Basis(Vector3.UP, deg_to_rad(1.0)) * saved_basis), "rotation keys nudge heading by the independent angle step")
	tool.undo()
	key(KEY_UP, true)
	key(KEY_UP, false)
	check(receiver.global_basis.is_equal_approx(Basis(Vector3.RIGHT, deg_to_rad(1.0)) * saved_basis), "free instruments support pitch rotation")
	tool.undo()
	tool.mode.select(0)
	tool.frame.select(0)
	tool.frame.select(2)
	var snap_start := receiver.global_transform
	check(tool.begin_edit("test") and tool.translate_by(Vector3(0.146, 0, 0), true), "apply relative movement snapping")
	tool.finish_edit()
	check(receiver.global_position.is_equal_approx(snap_start.origin + Vector3(0.1, 0, 0)), "drag snapping uses the selected movement increment")
	tool.undo()
	check(tool.begin_edit("test") and tool.rotate_by(Vector3.UP, deg_to_rad(7.0), true), "apply rotation snapping")
	tool.finish_edit()
	check(receiver.global_basis.is_equal_approx(Basis(Vector3.UP, deg_to_rad(5.0)) * snap_start.basis), "rotation snapping uses the independent five-degree interval")
	tool.undo()
	tool.advanced.show()
	tool.positions[0].value = snap_start.origin.x + 1.25
	check(is_equal_approx(receiver.global_position.x, snap_start.origin.x + 1.25), "exact world-coordinate field applies to the actual receiver")
	tool.undo()
	tool.advanced.hide()
	receiver.move_receiver(Vector3(500, 6, 1000))
	var distant := receiver.global_transform
	count = tool.undo_stack.size()
	tool.move_step.value = 0.001
	key(KEY_RIGHT, true, true)
	key(KEY_RIGHT, false, true)
	check(receiver.global_position.x > distant.origin.x and tool.undo_stack.size() == count + 1, "submillimetre nudges remain undoable far from the world origin")
	tool.undo()
	check(receiver.global_transform == distant, "fine-movement undo restores exact coordinates rather than using relative comparison tolerances")
	receiver.move_receiver(original)
	tool.move_step.value = 0.1
	tool.frame.select(0)


func dragging(scene: Node, receiver: Node3D) -> void:
	var tool = scene.transform_tool
	tool.open_object("instrument", receiver.instrument_id)
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = Vector3(0, 30, 40)
	camera.look_at(tool.targets.pivot(tool.selected))
	await ticks(3)
	var original := receiver.global_transform
	var center: Vector2 = camera.unproject_position(tool.targets.pivot(tool.selected))
	mouse(center)
	button(center, true)
	check(not tool.gesture.is_empty(), "native scene click selects the object without dropping hail")
	mouse(center + Vector2(70, 0), Vector2(70, 0))
	await ticks(1)
	var coarse := receiver.global_position
	mouse(center + Vector2(90, 0), Vector2(20, 0), true)
	await ticks(1)
	var fine := receiver.global_position
	button(center + Vector2(90, 0), false)
	check(coarse.distance_to(original.origin) > 1.0 and absf(coarse.y - original.origin.y) < 0.0001, "direct mouse dragging covers large distances on a horizontal plane")
	check(fine.distance_to(coarse) > 0.001 and fine.distance_to(coarse) < coarse.distance_to(original.origin) * 0.15 \
		and (fine - coarse).dot(coarse - original.origin) > 0.0, "engaging Shift mid-drag slows movement without jumping back")
	check(scene.get_node("Hail").bodies.is_empty(), "moving an instrument never triggers its click-to-drop action")
	tool.undo()
	check(receiver.global_transform.is_equal_approx(original), "one undo restores an entire multi-speed drag")
	await ticks(2)
	var vertical := {}
	for handle in tool.handles:
		if handle.axis.dot(Vector3.UP) > 0.99:
			vertical = handle
			break
	check(not vertical.is_empty(), "selected object has a visible vertical movement handle")
	if not vertical.is_empty():
		var point: Vector2 = (vertical.a + vertical.b) * 0.5
		mouse(point)
		button(point, true)
		mouse(point + Vector2(0, -50), Vector2(0, -50))
		button(point + Vector2(0, -50), false)
		check(receiver.global_position.y > original.origin.y + 0.1 and absf(receiver.global_position.x - original.origin.x) < 0.001, "dragging the vertical handle changes only height")
		tool.undo()
	tool.mode.select(1)
	tool._refresh_fields()
	await ticks(2)
	var pivot: Vector3 = tool.targets.pivot(tool.selected)
	center = camera.unproject_position(pivot)
	mouse(center)
	button(center, true)
	mouse(center + Vector2(60, 10), Vector2(60, 10))
	button(center + Vector2(60, 10), false)
	check(not receiver.global_basis.is_equal_approx(original.basis) and tool.targets.pivot(tool.selected).is_equal_approx(pivot), "native rotation drag turns around the object center")
	tool.undo()
	tool.mode.select(0)
	await ticks(2)
	mouse(center)
	button(center, true)
	mouse(center + Vector2(40, 0), Vector2(40, 0))
	key(KEY_ESCAPE, true)
	key(KEY_ESCAPE, false)
	button(center + Vector2(40, 0), false)
	check(tool.active and receiver.global_transform.is_equal_approx(original), "Esc reverts the current gesture without closing the tool or losing selection")
	tool.plane.select(1)
	mouse(center)
	button(center, true)
	mouse(center + Vector2(0, -40), Vector2(0, -40))
	button(center + Vector2(0, -40), false)
	check(absf(receiver.global_position.y - original.origin.y) > 0.1, "native screen-plane dragging includes altitude")
	tool.undo()
	tool.plane.select(0)
	mouse(Vector2(50, 50))
	button(Vector2(50, 50), true, MOUSE_BUTTON_RIGHT)
	var camera_before := camera.global_position
	key(KEY_W, true)
	await ticks(8)
	key(KEY_W, false)
	key(KEY_UP, true)
	key(KEY_UP, false)
	button(Vector2(50, 50), false, MOUSE_BUTTON_RIGHT)
	check(camera.global_position.distance_to(camera_before) > 0.01 and receiver.global_transform.is_equal_approx(original), "right-mouse camera navigation remains independent of object nudging")
	check(Input.get_mouse_mode() == Input.MOUSE_MODE_VISIBLE, "camera navigation releases mouse capture")


func clouds_and_fires(scene: Node) -> void:
	var tool = scene.transform_tool
	var clouds = scene.get_node("Clouds")
	var index: int = clouds.create_cloud()
	clouds.configurations[index].rain_canopy = true
	clouds.configurations[index].canopy_manual_height_offset = 3.0
	clouds.update_cloud(index)
	tool.open_object("cloud", clouds.configurations[index].id)
	var original: Transform3D = clouds.objects[index].global_transform
	check(tool.begin_edit("test") and tool.translate_by(Vector3(2, 4, 3)), "move a Rain Canopy through the shared tool")
	tool.finish_edit()
	check(is_equal_approx(clouds.configurations[index].canopy_manual_height_offset, 7.0), "canopy vertical moves retain the manual-height mechanism")
	tool.undo()
	check(clouds.objects[index].global_transform.is_equal_approx(original) and is_equal_approx(clouds.configurations[index].canopy_manual_height_offset, 3.0), "undo restores canopy pose and its exact original offset")
	tool.redo()
	check(is_equal_approx(clouds.configurations[index].canopy_manual_height_offset, 7.0), "redo does not accumulate extra canopy height")
	tool.undo()
	check(tool.begin_edit("test") and tool.translate_by(Vector3(0, 2, 0)), "start a cancellable canopy drag")
	tool.cancel_edit()
	check(is_equal_approx(clouds.configurations[index].canopy_manual_height_offset, 3.0), "cancel restores the canopy offset")
	check(tool.begin_edit("test") and tool.rotate_by(Vector3.UP, 0.37), "rotate a cloud about yaw")
	tool.finish_edit()
	check(tool.begin_edit("test") and tool.rotate_by(Vector3.RIGHT, 0.23), "rotate that cloud about pitch")
	tool.finish_edit()
	var rotated: Transform3D = clouds.objects[index].global_transform
	tool.undo()
	tool.undo()
	check(clouds.objects[index].global_transform.is_equal_approx(original), "consecutive undo handles cloud Euler round trips")
	tool.redo()
	tool.redo()
	check(clouds.objects[index].global_transform.is_equal_approx(rotated), "consecutive redo restores compound cloud rotations")
	tool.undo()
	tool.undo()
	var result: Dictionary = scene.torches.create_torch(Vector3(100, 0, 0), "water")
	check(not result.has("error"), "create a water-mounted torch")
	if result.has("error"):
		return
	var torch: Node3D = result.torch
	tool.open_object("torch", torch.state.id)
	var before := torch.global_transform
	check(tool.begin_edit("test") and tool.translate_by(Vector3(3, 0, 2)), "move water-mounted torch horizontally")
	tool.finish_edit()
	check(is_equal_approx(torch.global_position.y, scene.ocean.get_node("Water").global_position.y), "torch stays on the still-water surface")
	tool.undo()
	check(torch.global_transform.is_equal_approx(before), "torch movement is undoable without changing flame settings")
	check(tool.begin_edit("test") and not tool.translate_by(Vector3.UP), "surface-anchored torches explicitly reject vertical dragging")
	tool.finish_edit()
	check(torch.global_transform.is_equal_approx(before), "rejected torch move leaves pose unchanged")
	check(tool.begin_edit("test") and tool.rotate_by(Vector3.UP, 0.4), "torches support heading rotation")
	tool.finish_edit()
	tool.undo()
	check(tool.begin_edit("test") and not tool.rotate_by(Vector3.RIGHT, 0.2), "torches explicitly reject tilting")
	tool.finish_edit()
	check(torch.global_transform.is_equal_approx(before), "rejected torch tilt does not change its base")
	scene.island_controls.enabled.button_pressed = true
	scene.island_controls.populate_input.button_pressed = false
	scene.island_controls._generate()
	var island = scene.get_node("Island")
	var beach := Vector3.ZERO
	var found := false
	for z in range(-60, 61, 2):
		for x in range(-60, 61, 2):
			var ground: Vector2 = island.ground_at(Vector2(x, z))
			if is_finite(ground.x) and ground.x > 0.2 and ground.x < 1.0 and ground.y < 0.2:
				beach = island.to_global(Vector3(x, ground.x, z))
				found = true
				break
		if found:
			break
	check(found, "find actual dry beach for the anchored bonfire")
	if found:
		check(scene.bonfire.place_at(beach).is_empty(), "place a bonfire on actual terrain")
		tool.open_object("bonfire", "bonfire")
		before = scene.bonfire.global_transform
		check(tool.begin_edit("test") and tool.translate_by(Vector3(0.05, 0, 0)) \
			and tool.translate_by(Vector3(0.05, 0, 0)), "continuous bonfire movement follows varying ground height")
		tool.finish_edit()
		var grounded: Dictionary = scene.bonfire.ground_position(scene, scene.bonfire.global_position)
		check(not grounded.has("error") and scene.bonfire.global_position.is_equal_approx(grounded.position), "bonfire stays snapped to dry, fairly level terrain")
		tool.undo()
		check(scene.bonfire.global_transform.is_equal_approx(before), "undo restores the bonfire base exactly")
		check(tool.begin_edit("test") and not tool.translate_by(Vector3(10000, 0, 0)), "bonfire rejects movement off the island")
		tool.finish_edit()
		check(tool.begin_edit("drag") and not tool.translate_by(Vector3(10000, 0, 0)), "a pointer can leave valid terrain without moving the fire")
		check(tool.translate_by(Vector3(-9999.9, 0, 0)) and scene.bonfire.global_position.x > before.origin.x \
			and scene.bonfire.global_position.x < before.origin.x + 0.2, "returning the pointer to valid ground resumes at the intended drag offset")
		tool.finish_edit()
		tool.undo()
	scene.island_controls.enabled.button_pressed = false


func auto_adjust_clouds(scene: Node, receiver: Node3D) -> void:
	var clouds = scene.get_node("Clouds")
	var tool = scene.transform_tool
	var other = scene.instruments.get_instrument("xylophone")
	var other_pose: Transform3D = other.global_transform
	var other_enabled: bool = other.enabled
	check(other.set_enabled(true).is_empty(), "enable a second player for a shared canopy")
	other.move_receiver(receiver.global_position + Vector3(30, 0, 0))
	var first_index: int = clouds.objects.size()
	var ordinary_index: int = clouds.create_cloud()
	var unrelated_index: int = clouds.create_cloud()
	var canopy_index: int = clouds.create_cloud()
	var conductor_index: int = clouds.create_cloud()
	var score: Node = clouds.emitters[ordinary_index]
	var conductor: Node = clouds.conductors[conductor_index]
	check(score.set_target(receiver.instrument_id).is_empty() and score.fit_above_instrument().is_empty()
		and score.load_file(ProjectSettings.globalize_path("res://demo.mid")).is_empty(), "configure an ordinary instrument cloud")
	check(clouds.emitters[unrelated_index].set_target(other.instrument_id).is_empty()
		and conductor.set_enabled(true).is_empty()
		and conductor.set_route(clouds.configurations[canopy_index].id, [], [], true, 0, receiver.instrument_id).is_empty()
		and conductor.set_route(clouds.configurations[canopy_index].id, [], [], true, 0, other.instrument_id).is_empty(),
		"associate one Rain Canopy with two instruments")
	await ticks(25)
	clouds.move_cloud(ordinary_index, clouds.objects[ordinary_index].position + Vector3(3, 0, 0))
	check(score.set_aimed_trajectories(true).is_empty(), "start with a deliberately offset, aimed cloud")
	var before: Dictionary = clouds.instrument_cloud_snapshot(receiver.instrument_id)
	var unrelated_pose: Transform3D = clouds.objects[unrelated_index].global_transform
	var conductor_pose: Transform3D = conductor.cloud.global_transform
	tool.open_object("instrument", receiver.instrument_id)
	var original := receiver.global_transform
	check(tool.begin_edit("test") and tool.translate_by(Vector3(6, 2, -4)), "moving an instrument auto-adjusts its linked clouds")
	tool.finish_edit()
	var after: Dictionary = clouds.instrument_cloud_snapshot(receiver.instrument_id)
	check(after != before and not score.aimed_trajectories and score.launch_map == receiver.launch_points()
		and clouds.objects[unrelated_index].global_transform == unrelated_pose and conductor.cloud.global_transform == conductor_pose,
		"auto-adjust recalibrates only linked musician clouds, not unrelated clouds or the conductor")
	check(score.play().is_empty(), "the auto-adjusted ordinary cloud can play immediately")
	check(not score.trajectory_plan.paths.is_empty() and score.trajectory_plan.paths.values().all(func(drop):
		return drop.velocity.is_zero_approx() and Vector2(drop.position.x, drop.position.z).is_equal_approx(Vector2(drop.target.x, drop.target.z))),
		"ordinary hail launches from rest directly above the new strike positions")
	score.stop()
	var canopy_plan: Dictionary = conductor.canopy_plan()
	check(not canopy_plan.has("error"), "recompute the shared canopy's playable coverage")
	if not canopy_plan.has("error"):
		var group: Dictionary = canopy_plan.groups[canopy_index]
		for id in group.maps:
			var model: Dictionary = score.physics.plan(group.maps[id], clouds.objects[canopy_index], 1.0 / Engine.physics_ticks_per_second,
				ProjectSettings.get_setting("physics/3d/default_gravity"), Vector3.ZERO, false, Basis.IDENTITY, true, group)
			check(not model.has("error") and model.paths.values().all(func(drop):
				return drop.velocity.is_zero_approx() and Vector2(drop.position.x, drop.position.z).is_equal_approx(Vector2(drop.target.x, drop.target.z))),
				"shared canopy hail still falls vertically onto both instruments")
	tool.undo()
	check(receiver.global_transform.is_equal_approx(original) and clouds.instrument_cloud_snapshot(receiver.instrument_id) == before,
		"undo restores instrument, custom cloud placement, aimed mode and launch maps together")
	tool.redo()
	check(clouds.instrument_cloud_snapshot(receiver.instrument_id) == after, "redo restores the auto-adjusted cloud and canopy geometry")
	check(tool.begin_edit("test") and tool.rotate_by(Vector3.UP, 0.4), "rotation also refits the ordinary cloud")
	tool.finish_edit()
	check(score.cloud.global_basis.is_equal_approx(receiver.global_basis.orthonormalized())
		and score.launch_map == receiver.launch_points(), "rotation updates the cloud frame and its strike map")
	tool.undo()
	var safe_state: Dictionary = tool.targets.snapshot(tool.selected)
	check(tool.begin_edit("test") and not tool.translate_by(Vector3(1000, 0, 0)),
		"an oversized shared canopy rejects the whole instrument move")
	tool.finish_edit()
	check(tool.targets.same(safe_state, tool.targets.snapshot(tool.selected)),
		"a rejected auto-adjust leaves instrument and all cloud geometry and calibrations unchanged")
	scene.general_settings.values.auto_adjust_instrument_clouds = false
	var unchanged: Dictionary = clouds.instrument_cloud_snapshot(receiver.instrument_id)
	receiver.move_receiver(receiver.global_position + Vector3(2, 0, 1))
	await ticks(25)
	check(clouds.instrument_cloud_snapshot(receiver.instrument_id) == unchanged, "disabling auto-adjust leaves both ordinary clouds and canopies untouched")
	scene.general_settings.values.auto_adjust_instrument_clouds = true
	receiver.move_receiver(receiver.global_position + Vector3(1, 0, 2))
	await ticks(25)
	check(score.launch_map == receiver.launch_points(), "legacy numeric placement also auto-adjusts after editing settles")
	check(score.play().is_empty(), "start a real performance before testing safe deferred adjustment")
	var playing_pose: Transform3D = score.cloud.global_transform
	var playing_map: Dictionary = score.launch_map.duplicate()
	receiver.move_receiver(receiver.global_position + Vector3(2, 0, 0))
	await ticks(25)
	check(score.active and score.cloud.global_transform == playing_pose and score.launch_map == playing_map,
		"moving a live receiver never changes an active performance's cloud or launch map")
	score.stop()
	await ticks(25)
	check(score.launch_map == receiver.launch_points() and not clouds.pending_instrument_refits.has(receiver.instrument_id),
		"deferred auto-adjust runs once related MIDI playback stops")
	while clouds.objects.size() > first_index:
		clouds.delete_cloud(clouds.objects.size() - 1)
	var boundary_index: int = clouds.create_cloud()
	check(clouds.emitters[boundary_index].set_target(receiver.instrument_id).is_empty()
		and clouds.emitters[boundary_index].fit_above_instrument().is_empty(), "configure a cloud for the world-boundary check")
	tool.open_object("instrument", receiver.instrument_id)
	safe_state = tool.targets.snapshot(tool.selected)
	check(tool.begin_edit("test") and not tool.translate_by(Vector3(0, 1000000.0 - receiver.global_position.y, 0)),
		"auto-adjust refuses a legal instrument height that would put its cloud beyond the world bounds")
	tool.finish_edit()
	check(tool.targets.same(safe_state, tool.targets.snapshot(tool.selected)), "boundary rejection cannot clamp a cloud away from its strike points")
	clouds.delete_cloud(boundary_index)
	tool.close_tool()
	receiver.move_receiver(original.origin)
	receiver.global_basis = original.basis
	other.global_transform = other_pose
	check(other.set_enabled(other_enabled).is_empty(), "restore the shared-canopy test player")
	scene.get_node("Hail").clear()


func safety_and_persistence(scene: Node, receiver: Node3D, prefix: String) -> void:
	var tool = scene.transform_tool
	tool.open_object("instrument", receiver.instrument_id)
	var before := receiver.global_transform
	check(tool.begin_edit("test") and tool.translate_by(Vector3(2, 0, 0)), "start an edit before external change")
	receiver.move_receiver(receiver.global_position + Vector3(0, 0, 4))
	var external := receiver.global_transform
	check(not tool.translate_by(Vector3.ONE) and receiver.global_transform.is_equal_approx(external), "external changes abort stale gestures instead of overwriting newer positions")
	receiver.move_receiver(before.origin)
	receiver.global_basis = before.basis
	check(tool.begin_edit("test") and tool.translate_by(Vector3(1, 0, 0)), "create history before an external edit")
	tool.finish_edit()
	receiver.move_receiver(receiver.global_position + Vector3(0, 0, 2))
	external = receiver.global_transform
	tool.undo()
	check(tool.undo_stack.is_empty() and receiver.global_transform.is_equal_approx(external), "undo refuses to overwrite an external numeric placement")
	check(receiver.emergence.rise(0.5).is_empty(), "start emergence while the tool is open")
	check(not tool.begin_edit("test"), "emergence owns the instrument until it finishes or is cancelled")
	receiver.emergence.cancel()
	receiver.move_receiver(receiver.global_position)
	var clouds = scene.get_node("Clouds")
	var cloud_index: int = clouds.create_cloud()
	var score = clouds.emitters[cloud_index]
	check(score.set_target(receiver.instrument_id).is_empty() and score.place_above_target().is_empty() \
		and score.load_file(ProjectSettings.globalize_path("res://demo.mid")).is_empty() and score.play().is_empty(), "start actual cloud MIDI to check geometry ownership")
	tool.open_object("cloud", clouds.configurations[cloud_index].id)
	var cloud_pose: Transform3D = clouds.objects[cloud_index].global_transform
	check(not tool.begin_edit("test") and clouds.objects[cloud_index].global_transform.is_equal_approx(cloud_pose), "playing clouds reject shared-tool transforms without stopping playback")
	check(score.active, "a rejected transform preserves MIDI transport")
	score.stop()
	tool.open_object("instrument", receiver.instrument_id)
	scene.ensemble_preview_active = true
	check(not tool.begin_edit("test"), "ensemble preview locks manual transforms")
	scene.ensemble_preview_active = false
	scene._toggle_preview_pause()
	check(not tool.begin_edit("test"), "preview pause locks transforms")
	scene._toggle_preview_pause()
	var settings = scene.SettingsFile.new()
	var glow: Dictionary = receiver.glow.settings.duplicate(true)
	glow.mode = "emergence"
	check(receiver.glow.configure(glow).is_empty() and receiver.emergence.rise(0.2).is_empty(), "surface a glow-enabled instrument before testing pose history")
	await ticks(20)
	check(receiver.emergence.state == "surface" and receiver.glow.strength() == 1.0, "surfaced instrument has automatic glow")
	var surfaced := receiver.global_transform
	check(tool.begin_edit("test") and tool.translate_by(Vector3.RIGHT), "manually reposition a surfaced instrument")
	tool.finish_edit()
	check(receiver.emergence.state == "unmanaged" and receiver.glow.strength() == 0.0, "manual placement follows existing emergence-reset semantics")
	tool.undo()
	check(receiver.global_transform.is_equal_approx(surfaced) and receiver.emergence.state == "surface" \
		and receiver.glow.strength() == 1.0, "undo restores the pre-edit emergence state and its triggered glow")
	check(tool.begin_edit("test") and tool.translate_by(Vector3(0.5, 0, 0.7)), "make a persistent transform")
	tool.finish_edit()
	var saved: Dictionary = settings._snapshot(scene)
	check(settings._validate(saved, scene).is_empty(), "transformed clouds/instruments/fires validate as a normal saved scene")
	var saved_clock: float = scene.bonfire.state.clock
	var saved_pose := receiver.global_transform
	check(tool.begin_edit("test") and tool.translate_by(Vector3(0.1, 0, 0)), "start a transform immediately before capture")
	var error: String = scene.take_capture.start(prefix + ".json", scene)
	check(error.is_empty(), "capture the transformed scene: " + error)
	if error.is_empty():
		check(not tool.active and not tool.layer.visible and tool.gesture.is_empty(), "capture immediately commits and hides editing overlays")
		tool.open_tool()
		check(not tool.active, "capture prevents reopening transform mode")
		await ticks(4)
		scene.take_capture.stop()
		check(scene.bonfire.state.clock >= saved_clock, "transform history and capture do not rewind fire clocks")
		var take = preload("res://take_file.gd").new()
		check(take.load_take(prefix + ".json", scene).is_empty(), "a transformed scene produces a valid take")
		DirAccess.remove_absolute(prefix + ".json")
		DirAccess.remove_absolute(take.audio_path)
	check(settings._apply(scene, saved, {}, {}).is_empty() and receiver.global_transform.is_equal_approx(saved_pose), "scene restoration retains exact transformed positions and rotations")
	tool.open_object("instrument", receiver.instrument_id)
	var removed: Dictionary = tool.selected.duplicate()
	check(tool.begin_edit("test") and tool.translate_by(Vector3.RIGHT), "create history for a removable object")
	tool.finish_edit()
	check(scene.instruments.remove_instrument(receiver.instrument_id).is_empty(), "remove the selected instrument")
	tool.undo()
	check(not tool.targets.valid(removed), "deleted-object history cannot mutate a replacement object")
	tool.close_tool()


func _run() -> void:
	var prefix := ProjectSettings.globalize_path("user://transform-tool-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	scene.island_controls.enabled.button_pressed = false
	scene.get_node("Controls/Panel").hide()
	scene.ambient_volume_slider.value = 0.0
	scene.ocean.get_node("Water").map_size = 128
	scene.ocean.get_node("Water/WaterSprayEmitter").hide()
	var receiver = scene.instruments.get_instrument("drum")
	check(receiver.set_enabled(true).is_empty(), "enable the movable physical drum")
	receiver.emergence.droplet_amount = 0.0
	receiver.move_receiver(Vector3(0, 6, 0))
	root.grab_focus()
	await ticks(2)
	await models(scene)
	await keyboard(scene, receiver)
	await dragging(scene, receiver)
	await auto_adjust_clouds(scene, receiver)
	await screenshot("transform-tools")
	var original_size := root.size
	root.size = Vector2i(800, 720)
	await ticks(4)
	var rect: Rect2 = scene.transform_tool.panel.get_global_rect()
	check(rect.position.y >= 0.0 and rect.end.x <= root.size.x + 1 and rect.end.y <= root.size.y + 1, "the responsive tool panel fits the minimum supported window size")
	await screenshot("transform-tools-small")
	root.size = original_size
	await ticks(2)
	await clouds_and_fires(scene)
	await safety_and_persistence(scene, receiver, prefix)
	scene.queue_free()
	await process_frame
	DirAccess.remove_absolute(prefix + ".cfg")
	print("Shared transform tool: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
