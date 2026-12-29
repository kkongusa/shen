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


func mouse(position: Vector2, relative := Vector2.ZERO) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	event.relative = relative
	root.push_input(event, true)


func button(position: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = position
	event.global_position = position
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	root.push_input(event, true)


func _run() -> void:
	var scene = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(scene)
	await ticks(20)
	var swarm = scene.swarm
	var panel = scene.swarm_controls
	var box = scene.word_box
	var tool = scene.transform_tool
	check(swarm.configure({"words": ["HI|YO", "JOY"], "count": 200, "center": [0.0, 30.0, -40.0], "rotation": [0.0, 0.0, 0.0], "width": 40.0, "height": 20.0}).is_empty(), "configure titles")
	check(swarm.set_parameter("enabled", false).is_empty(), "hide the swarm")
	panel.pressed.emit()
	check(not box.visible, "the word box starts hidden")
	panel.fields.speed.value = 33.0
	panel.box_edit.pressed.emit()
	await ticks(3)
	check(box.visible and tool.active and tool.selected.get("kind") == "word_box" and not panel.dialog.visible, "the panel opens the word box in Move / rotate")
	check(box.letters.multimesh.instance_count == preload("res://swarm_font.gd").block(PackedStringArray(["HI", "YO"])).size(), "the box previews the split title")

	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = Vector3(0, 30, 40)
	camera.look_at(Vector3(0, 30, -40))
	await ticks(3)
	var start: Vector3 = box.global_position
	check(tool.begin_edit("test") and tool.translate_by(Vector3(5, 2, -3)), "move the word box")
	check(swarm.box_editing and not swarm.visible, "the swarm waits for the drag to end")
	tool.finish_edit()
	await ticks(2)
	check(not swarm.box_editing and not swarm.state.enabled, "moving the box leaves a hidden swarm hidden")
	check(box.global_position.is_equal_approx(start + Vector3(5, 2, -3)) and is_equal_approx(swarm.state.center[0], 5.0), "moving the box moves the words")
	check(is_equal_approx(panel.vectors.center[0].value, 5.0) and is_equal_approx(panel.fields.speed.value, 33.0), "the panel follows the box and keeps staged edits")
	tool.undo()
	check(box.global_position.is_equal_approx(start), "undo restores the box")

	check(tool.begin_edit("test") and tool.rotate_by(Vector3.UP, 0.5), "rotate the word box")
	tool.finish_edit()
	check(absf(swarm.state.rotation[1] - rad_to_deg(0.5)) < 0.001, "rotation is saved in degrees")
	tool.face_camera()
	check(box.global_basis.z.dot((camera.global_position - box.global_position).normalized()) > 0.999, "Face camera turns the lettering toward the viewer: " + tool.readout.text)
	tool.box_fields[0].value = 60.0
	check(is_equal_approx(swarm.state.width, 60.0), "exact width applies")
	tool.undo()
	check(is_equal_approx(swarm.state.width, 40.0), "undo restores the width")

	await ticks(3)
	var edge: Vector2 = camera.unproject_position(box.to_global(Vector3(20, 0, 0)))
	var wider: Vector2 = camera.unproject_position(box.to_global(Vector3(30, 0, 0)))
	button(edge, true)
	mouse(wider, wider - edge)
	button(wider, false)
	await ticks(2)
	check(absf(swarm.state.width - 60.0) < 1.0 and is_equal_approx(swarm.state.height, 20.0), "dragging an edge square resizes one side: %.2f %s" % [swarm.state.width, tool.readout.text])
	var picked: Dictionary = tool.targets.pick(camera.global_position, (box.global_position - camera.global_position).normalized())
	check(picked.get("kind") in ["word_box", "island_object", "cloud", "instrument"], "clicking inside the box selects something: " + str(picked.get("kind")))

	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0])
	scene.ensemble_preview_active = true
	box.sync()
	check(not box.visible, "the box is hidden while the scene is previewed or captured")
	scene.ensemble_preview_active = false
	panel.box_toggle.button_pressed = false
	await ticks(3)
	check(not box.visible and tool.selected.is_empty(), "turning the box off deselects it")

	print("Swarm word box: " + ("PASS" if failures == 0 else "FAIL"))
	quit(1 if failures else 0)
