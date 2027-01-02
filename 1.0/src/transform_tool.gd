extends Node

const Targets = preload("res://transform_targets.gd")
const FRAMES := ["View-relative", "Object-local", "World", "Movement heading"]
const AXIS_COLORS := [Color(1.0, 0.35, 0.3), Color(0.35, 1.0, 0.45), Color(0.35, 0.65, 1.0)]
const HISTORY_LIMIT := 100
const HOLD_DELAY := 0.25
const KEYS := [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN]

@onready var app = get_parent()
var targets: RefCounted
var active := false
var selected: Dictionary = {}
var gesture: Dictionary = {}
var undo_stack: Array = []
var redo_stack: Array = []
var held := {}
var hold_elapsed := 0.0
var layer: CanvasLayer
var overlay: Control
var panel: PanelContainer
var advanced: VBoxContainer
var details_button: Button
var choices: OptionButton
var mode: OptionButton
var frame: OptionButton
var plane: OptionButton
var heading: SpinBox
var move_step: SpinBox
var turn_step: SpinBox
var travel_speed: SpinBox
var turn_speed: SpinBox
var snap: CheckBox
var snap_angle: SpinBox
var undo_button: Button
var redo_button: Button
var readout: Label
var positions: Array[SpinBox] = []
var rotations: Array[SpinBox] = []
var box_row: HFlowContainer
var box_fields: Array[SpinBox] = []
var handles: Array = []
var catalog: Array = []
var refreshing := false


func _ready() -> void:
	targets = Targets.new(app)
	layer = CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	overlay = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(_draw_overlay)
	_build_panel()
	layer.hide()
	var buttons := app.get_node("Controls/Panel/Layout/SettingsButtons")
	_button(buttons, "Move / rotate...", func(): open_tool())
	_button(app.xylophone_controls.place_button.get_parent(), "Move / rotate...", func():
		open_object("instrument", app.xylophone_controls.selected_id))
	_button(app.cloud_controls.move_button.get_parent(), "Move / rotate...", func():
		var index: int = app.cloud_controls.selected
		if index >= 0:
			open_object("cloud", app.get_node("Clouds").configurations[index].id))
	_button(app.torch_controls.surface.get_parent().get_parent(), "Move / rotate...", func():
		open_object("torch", app.torch_controls.selected))
	_button(app.bonfire_controls.place_button.get_parent(), "Move / rotate...", func(): open_object("bonfire", "bonfire"))
	_button(app.windmill_controls.place_button.get_parent(), "Move / rotate...", func(): open_object("windmill", "windmill"))
	_button(app.sign_controls.place_button.get_parent(), "Move / rotate...", func(): open_object("sign", app.sign_controls.selected))


func _button(parent: Node, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.focus_mode = Control.FOCUS_NONE
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _choice(parent: Node, labels: Array) -> OptionButton:
	var choice := OptionButton.new()
	choice.focus_mode = Control.FOCUS_NONE
	for title in labels:
		choice.add_item(title)
	parent.add_child(choice)
	choice.item_selected.connect(func(_index): finish_edit(); _refresh_fields())
	return choice


func _number(parent: Node, title: String, minimum: float, maximum: float, step: float, value: float) -> SpinBox:
	var group := HBoxContainer.new()
	parent.add_child(group)
	var label := Label.new()
	label.text = title
	group.add_child(label)
	var input := SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = step
	input.value = value
	input.custom_minimum_size.x = 100
	group.add_child(input)
	input.get_line_edit().focus_exited.connect(input.apply)
	return input


func _row(layout: Node) -> HFlowContainer:
	var row := HFlowContainer.new()
	layout.add_child(row)
	return row


func _build_panel() -> void:
	panel = PanelContainer.new()
	layer.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = 12
	panel.offset_right = -12
	panel.offset_bottom = -12
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	panel.add_child(margin)
	var layout := VBoxContainer.new()
	margin.add_child(layout)
	var row := _row(layout)
	choices = _choice(row, [])
	choices.custom_minimum_size.x = 190
	choices.item_selected.connect(func(index): select_object(catalog[index]))
	mode = _choice(row, ["Move", "Rotate"])
	frame = _choice(row, FRAMES)
	plane = _choice(row, ["Horizontal drag", "Screen-plane drag"])
	undo_button = _button(row, "Undo", func(): undo())
	redo_button = _button(row, "Redo", func(): redo())
	details_button = _button(row, "Settings / exact...", _toggle_details)
	_button(row, "Close", close_tool)
	row = _row(layout)
	move_step = _number(row, "Nudge m", 0.001, 100.0, 0.001, 0.1)
	turn_step = _number(row, "Nudge degrees", 0.01, 90.0, 0.01, 1.0)
	box_row = _row(layout)
	for axis in 2:
		var key: String = ["width", "height"][axis]
		var limits: Array = app.get_node("Swarm").RANGES[key]
		var input := _number(box_row, ["Box width m", "Box height m"][axis], limits[0], limits[1], 0.05, limits[0])
		box_fields.append(input)
		input.value_changed.connect(func(_value): _exact_box())
	_button(box_row, "Face camera", face_camera)
	var tip := Label.new()
	tip.text = "Drag the white squares to resize."
	box_row.add_child(tip)
	advanced = VBoxContainer.new()
	layout.add_child(advanced)
	advanced.hide()
	row = _row(advanced)
	travel_speed = _number(row, "Travel m/s", 0.01, 1000.0, 0.01, 10.0)
	turn_speed = _number(row, "Turn deg/s", 0.1, 360.0, 0.1, 45.0)
	row = _row(advanced)
	heading = _number(row, "Movement heading", 0.0, 360.0, 0.1, 0.0)
	snap = CheckBox.new()
	snap.text = "Snap dragging (move = nudge distance)"
	snap.focus_mode = Control.FOCUS_NONE
	row.add_child(snap)
	snap_angle = _number(row, "Angle snap", 0.1, 90.0, 0.1, 5.0)
	row = _row(advanced)
	for axis in 3:
		var input := _number(row, ["X m", "Y m", "Z m"][axis], -1000000.0, 1000000.0, 0.0001, 0.0)
		positions.append(input)
		input.value_changed.connect(func(value): _exact(false, axis, value))
	row = _row(advanced)
	for axis in 3:
		var input := _number(row, ["Pitch deg", "Heading deg", "Roll deg"][axis], -360.0, 360.0, 0.001, 0.0)
		rotations.append(input)
		input.value_changed.connect(func(value): _exact(true, axis, value))
	var hint := Label.new()
	hint.text = "Drag object / handles. Arrows: move or turn; PgUp/PgDn: height or roll. Shift: fine (1/10); Ctrl: coarse (5x).\nRight mouse: camera. Esc: revert current edit, then close. Enter: accept. Ctrl+Z / Ctrl+Shift+Z: Undo / Redo."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(hint)
	readout = Label.new()
	readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(readout)
	frame.item_selected.connect(func(index):
		if index == 3:
			advanced.show()
	)


func _toggle_details() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null:
		focus.release_focus()
	finish_edit()
	advanced.visible = not advanced.visible


func open_object(kind: String, id: String) -> void:
	for target in targets.objects():
		if target.kind == kind and target.id == id:
			open_tool(target)
			return
	_report("Enable/show the selected object before opening Move / rotate.")


func open_tool(target: Dictionary = {}) -> void:
	var error: String = targets.global_error()
	if not error.is_empty():
		_report(error)
		return
	app.auto_flight.stop("Flight stopped: moving objects.")
	finish_edit()
	app.cloud_controls._stop_moving()
	app.torch_controls.placing = false
	app.bonfire_controls.placing = false
	app.windmill_controls.placing = false
	app.xylophone_controls.placing = false
	app.island_object_controls.placing = false
	app.sign_controls.placing = false
	for editor in [app.cloud_controls, app.xylophone_controls, app.torch_controls, app.bonfire_controls, app.windmill_controls, app.island_object_controls, app.swarm_controls, app.sign_controls]:
		var focus: Control = editor.dialog.gui_get_focus_owner()
		if focus != null:
			focus.release_focus()
		editor.dialog.hide()
	active = true
	app.xylophone_controls.update_controls()
	layer.show()
	_refresh_catalog()
	if not target.is_empty():
		select_object(target)
	elif targets.valid(selected):
		select_object(selected)
	elif not catalog.is_empty():
		select_object(catalog[0])
	else:
		selected.clear()
		_refresh_fields()
	var selected_error: String = targets.error(selected)
	_report(selected_error if not selected.is_empty() and not selected_error.is_empty() else "Choose an object or click it in the scene. Right mouse still controls the camera.")


func close_tool() -> void:
	finish_edit()
	held.clear()
	active = false
	app.xylophone_controls.update_controls()
	if layer != null:
		layer.hide()


func select_object(target: Dictionary) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null:
		focus.release_focus()
	finish_edit()
	selected = target
	held.clear()
	_refresh_catalog()
	_refresh_fields()
	overlay.queue_redraw()


func _refresh_catalog() -> void:
	catalog = targets.objects()
	choices.clear()
	var found := false
	for target in catalog:
		choices.add_item(target.label)
		if not selected.is_empty() and target.node == selected.get("node"):
			selected = target
			choices.select(choices.item_count - 1)
			found = true
	if not found:
		choices.select(-1)
		choices.text = "Choose object..."


func _refresh_fields() -> void:
	refreshing = true
	var exists: bool = targets.valid(selected)
	var editable: bool = exists and targets.error(selected).is_empty()
	var grounded: bool = exists and targets.anchored(selected)
	var heading_only: bool = exists and targets.heading_only(selected)
	heading.editable = frame.selected == 3
	plane.disabled = grounded or mode.selected == 1
	if grounded:
		plane.select(0)
	for axis in 3:
		positions[axis].editable = editable and not (grounded and axis == 1)
		rotations[axis].editable = editable and not (heading_only and axis != 1)
		if exists:
			if not positions[axis].get_line_edit().has_focus():
				positions[axis].set_value_no_signal(selected.node.global_position[axis])
			if not rotations[axis].get_line_edit().has_focus():
				rotations[axis].set_value_no_signal(rad_to_deg(selected.node.global_basis.orthonormalized().get_euler()[axis]))
	box_row.visible = exists and selected.kind == "word_box"
	if box_row.visible:
		var size: Vector2 = selected.node.box_size()
		for axis in 2:
			box_fields[axis].editable = editable
			if not box_fields[axis].get_line_edit().has_focus():
				box_fields[axis].set_value_no_signal(size[axis])
	undo_button.disabled = undo_stack.is_empty()
	redo_button.disabled = redo_stack.is_empty()
	refreshing = false


func _report(message: String) -> void:
	readout.text = message
	app.status.text = "Transform: " + message


func _camera() -> Camera3D:
	return app.ocean.get_node("Camera")


func movement_basis() -> Basis:
	match frame.selected:
		1:
			if targets.anchored(selected):
				return Basis(Vector3.UP, selected.node.global_basis.orthonormalized().get_euler().y)
			return selected.node.global_basis.orthonormalized()
		2:
			return Basis.IDENTITY
		3:
			return Basis(Vector3.UP, deg_to_rad(heading.value))
	var forward := -_camera().global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.000001:
		forward = -Vector3(sin(_camera().global_rotation.y), 0.0, cos(_camera().global_rotation.y))
	forward = forward.normalized()
	return Basis(forward.cross(Vector3.UP), Vector3.UP, -forward)


func begin_edit(source: String) -> bool:
	var error: String = targets.error(selected)
	if not error.is_empty():
		_report(error)
		return false
	if gesture.is_empty():
		gesture = {"target": selected, "before": targets.snapshot(selected), "source": source,
			"basis": movement_basis(), "pivot": targets.pivot(selected), "translation": Vector3.ZERO, "angle": 0.0}
		gesture.expected = gesture.before
	return true


func finish_edit() -> void:
	if gesture.is_empty():
		return
	var target: Dictionary = gesture.target
	if targets.valid(target):
		var after: Dictionary = targets.snapshot(target)
		if not targets.same(gesture.expected, after):
			_report("Object changed outside this edit; its newer state was preserved.")
		elif not targets.same(gesture.before, after):
			undo_stack.append({"target": target, "before": gesture.before, "after": after})
			if undo_stack.size() > HISTORY_LIMIT:
				undo_stack.pop_front()
			redo_stack.clear()
	gesture.clear()
	held.clear()
	_refresh_fields()


func cancel_edit() -> void:
	if gesture.is_empty():
		close_tool()
		return
	if not _check_gesture():
		return
	var error: String = targets.apply(gesture.target, gesture.before.pose, gesture.before)
	if not error.is_empty():
		_report(error)
		return
	gesture.clear()
	held.clear()
	_refresh_fields()
	_report("Current edit reverted.")


func _history(from: Array, to: Array, undoing: bool) -> void:
	finish_edit()
	if from.is_empty():
		_report("No transform to undo." if undoing else "No transform to redo.")
		return
	var entry: Dictionary = from.back()
	if not targets.valid(entry.target):
		from.pop_back()
		_refresh_fields()
		_report("Object was removed or replaced; its obsolete history entry was discarded.")
		return
	var error: String = targets.error(entry.target)
	if not error.is_empty():
		_report(error)
		return
	var expected: Dictionary = entry.after if undoing else entry.before
	if not targets.same(targets.snapshot(entry.target), expected):
		undo_stack.clear()
		redo_stack.clear()
		_refresh_fields()
		_report("Object changed outside this tool; transform history cleared to protect those changes.")
		return
	var desired: Dictionary = entry.before if undoing else entry.after
	error = targets.apply(entry.target, desired.pose, desired)
	if not error.is_empty():
		_report(error)
		return
	entry["before" if undoing else "after"] = targets.snapshot(entry.target)
	from.pop_back()
	to.append(entry)
	selected = entry.target
	_refresh_catalog()
	_refresh_fields()
	_report(("Undid " if undoing else "Redid ") + entry.target.label + " transform.")


func undo() -> void:
	_history(undo_stack, redo_stack, true)


func redo() -> void:
	_history(redo_stack, undo_stack, false)


func _factor(shift: bool, ctrl: bool) -> float:
	return 0.1 if shift else (5.0 if ctrl else 1.0)


func _check_gesture() -> bool:
	if gesture.is_empty():
		return false
	if not targets.valid(gesture.target) or not targets.same(targets.snapshot(gesture.target), gesture.expected):
		gesture.clear()
		held.clear()
		_report("Object changed outside this edit; its newer state was preserved.")
		return false
	return true


func translate_by(delta: Vector3, snapping: bool = false) -> bool:
	if not _check_gesture():
		return false
	var translation: Vector3 = gesture.translation + delta
	var applied := translation
	if snapping:
		var local: Vector3 = gesture.basis.inverse() * translation
		applied = gesture.basis * local.snapped(Vector3.ONE * move_step.value)
	var pose: Transform3D = gesture.before.pose
	pose.origin += applied
	if targets.anchored(gesture.target) and absf(applied.y) < 0.000001:
		pose.origin.y = gesture.target.node.global_position.y
	if gesture.source == "drag":
		gesture.translation = translation
	var error: String = targets.apply(gesture.target, pose)
	if not error.is_empty():
		_report(error)
		return false
	gesture.translation = translation
	gesture.expected = targets.snapshot(gesture.target)
	var actual: Vector3 = gesture.target.node.global_position - gesture.before.pose.origin
	_report("Moved %.4f m; %s." % [actual.length(), "height unchanged" if absf(actual.y) < 0.000001 else "height %+.4f m" % actual.y])
	_refresh_fields()
	return true


func rotate_by(axis: Vector3, radians: float, snapping: bool = false) -> bool:
	if not _check_gesture():
		return false
	var angle: float = gesture.angle + radians
	var applied: float = snappedf(angle, deg_to_rad(snap_angle.value)) if snapping else angle
	var rotation := Basis(axis.normalized(), applied)
	var pose: Transform3D = gesture.before.pose
	pose.origin = gesture.pivot + rotation * (pose.origin - gesture.pivot)
	pose.basis = rotation * pose.basis
	if gesture.source == "drag":
		gesture.angle = angle
	var error: String = targets.apply(gesture.target, pose)
	if not error.is_empty():
		_report(error)
		return false
	gesture.angle = angle
	gesture.expected = targets.snapshot(gesture.target)
	_report("Rotated %+.3f degrees about object %s." % [rad_to_deg(applied), "base" if targets.anchored(selected) or selected.kind == "windmill" else "center"])
	_refresh_fields()
	return true


func _exact(rotation: bool, axis: int, value: float) -> void:
	if refreshing:
		return
	finish_edit()
	if not begin_edit("numeric"):
		return
	var pose: Transform3D = gesture.before.pose
	if rotation:
		var angles := pose.basis.orthonormalized().get_euler()
		angles[axis] = deg_to_rad(value)
		pose.basis = Basis.from_euler(angles) * Basis.from_scale(pose.basis.get_scale())
	else:
		pose.origin[axis] = value
	var error: String = targets.apply(selected, pose)
	if error.is_empty():
		finish_edit()
		_report("Exact transform applied.")
	else:
		gesture.clear()
		_refresh_fields()
		_report(error)


func resize_box(size: Vector2) -> bool:
	if not _check_gesture():
		return false
	var limits: Dictionary = app.get_node("Swarm").RANGES
	size.x = clampf(size.x, limits.width[0], limits.width[1])
	size.y = clampf(size.y, limits.height[0], limits.height[1])
	var error: String = targets.apply(gesture.target, gesture.target.node.global_transform, {"box": size})
	if not error.is_empty():
		_report(error)
		return false
	gesture.expected = targets.snapshot(gesture.target)
	_report("Word box %.2f m wide, %.2f m high." % [size.x, size.y])
	_refresh_fields()
	return true


func _exact_box() -> void:
	if refreshing:
		return
	finish_edit()
	if begin_edit("numeric") and resize_box(Vector2(box_fields[0].value, box_fields[1].value)):
		finish_edit()
	else:
		gesture.clear()
		_refresh_fields()


# Turns the word box so its lettering reads head-on from the current viewpoint.
func face_camera() -> void:
	if selected.get("kind") != "word_box":
		return
	finish_edit()
	var direction: Vector3 = targets.pivot(selected) - _camera().global_position
	if direction.length_squared() < 0.000001 or direction.normalized().cross(Vector3.UP).length_squared() < 0.000001:
		_report("Move the camera away from the word box and its vertical axis first.")
		return
	if not begin_edit("numeric"):
		return
	var pose: Transform3D = gesture.before.pose
	pose.basis = Basis.looking_at(direction, Vector3.UP)
	var error: String = targets.apply(selected, pose)
	if error.is_empty():
		finish_edit()
		_report("Word box now faces the camera.")
	else:
		gesture.clear()
		_report(error)


func _gui_blocked() -> bool:
	if not get_window().has_focus():
		return true
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return true
	for window in get_viewport().get_embedded_subwindows():
		if window.visible and (window.exclusive or window.has_focus()):
			return true
	return false


func _key_vector() -> Vector3:
	return Vector3(float(held.has(KEY_RIGHT)) - float(held.has(KEY_LEFT)),
		float(held.has(KEY_PAGEUP)) - float(held.has(KEY_PAGEDOWN)),
		float(held.has(KEY_DOWN)) - float(held.has(KEY_UP)))


func _key_step(key: int, distance: float, degrees: float) -> void:
	if mode.selected == 0:
		var direction: Vector3 = {
			KEY_LEFT: Vector3.LEFT, KEY_RIGHT: Vector3.RIGHT, KEY_UP: Vector3.FORWARD,
			KEY_DOWN: Vector3.BACK, KEY_PAGEUP: Vector3.UP, KEY_PAGEDOWN: Vector3.DOWN,
		}[key]
		translate_by(gesture.basis * direction * distance)
	else:
		var axis := 1 if key in [KEY_LEFT, KEY_RIGHT] else (0 if key in [KEY_UP, KEY_DOWN] else 2)
		if targets.heading_only(selected) and axis != 1:
			_report("This object supports heading rotation only.")
			return
		var sign := 1.0 if key in [KEY_LEFT, KEY_UP, KEY_PAGEUP] else -1.0
		if gesture.has("rotation_axis") and gesture.rotation_axis != axis:
			finish_edit()
			if not begin_edit("keys"):
				return
		gesture.rotation_axis = axis
		rotate_by(gesture.basis[axis], deg_to_rad(degrees * sign))


func _input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		if not gesture.is_empty() and gesture.source == "drag":
			finish_edit()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		finish_edit()
		return
	if not event is InputEventKey:
		return
	if not event.pressed and KEYS.has(event.keycode):
		held.erase(event.keycode)
		if held.is_empty() and not gesture.is_empty() and gesture.source == "keys":
			finish_edit()
		return
	if _gui_blocked() or Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		return
	if not event.pressed:
		return
	if event.keycode == KEY_ESCAPE:
		cancel_edit()
	elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		finish_edit()
	elif event.ctrl_pressed and event.keycode == KEY_Z:
		if not event.echo:
			if event.shift_pressed:
				redo()
			else:
				undo()
	elif KEYS.has(event.keycode):
		if not event.echo:
			if not gesture.is_empty() and (gesture.source != "keys" or (mode.selected == 1 and not held.has(event.keycode))):
				finish_edit()
			if begin_edit("keys"):
				if held.is_empty():
					hold_elapsed = 0.0
				held[event.keycode] = true
				var factor := _factor(event.shift_pressed, event.ctrl_pressed)
				_key_step(event.keycode, move_step.value * factor, turn_step.value * factor)
	else:
		return
	get_viewport().set_input_as_handled()


func _ray_plane(mouse: Vector2, normal: Vector3, point: Vector3) -> Variant:
	var camera := _camera()
	return Plane(normal, point).intersects_ray(camera.project_ray_origin(mouse), camera.project_ray_normal(mouse))


func _angle(mouse: Vector2) -> Variant:
	var hit: Variant = _ray_plane(mouse, gesture.axis, gesture.pivot)
	if hit == null or hit.distance_to(gesture.pivot) < 0.0001:
		return null
	var vector: Vector3 = (hit - gesture.pivot).normalized()
	var reference: Vector3 = gesture.axis.cross(Vector3.RIGHT if absf(gesture.axis.x) < 0.9 else Vector3.UP).normalized()
	return atan2(vector.dot(gesture.axis.cross(reference)), vector.dot(reference))


func _start_drag(mouse: Vector2, handle: Dictionary) -> void:
	finish_edit()
	if not begin_edit("drag"):
		return
	gesture.handle = handle
	if handle.has("resize"):
		return
	if mode.selected == 1:
		gesture.axis = handle.get("axis", Vector3.UP)
		var angle: Variant = _angle(mouse)
		gesture.last_angle = angle
	elif handle.has("axis"):
		gesture.axis = handle.axis
		var start: Vector2 = _camera().unproject_position(gesture.pivot)
		var end: Vector2 = _camera().unproject_position(gesture.pivot + gesture.axis * _handle_scale())
		gesture.screen_axis = (end - start).normalized()
		gesture.units_per_pixel = _handle_scale() / maxf(start.distance_to(end), 1.0)
	else:
		gesture.normal = _camera().global_basis.z if plane.selected == 1 else Vector3.UP
		gesture.last_hit = _ray_plane(mouse, gesture.normal, gesture.pivot)
		if gesture.last_hit == null:
			gesture.clear()
			_report("Aim down toward the movement plane, or choose Screen-plane drag.")


func _drag(event: InputEventMouseMotion) -> void:
	var factor := _factor(event.shift_pressed, event.ctrl_pressed)
	var snapping := snap.button_pressed and not event.shift_pressed
	if gesture.handle.has("resize"):
		var node: Node3D = gesture.target.node
		var point: Variant = _ray_plane(event.position, node.global_basis.z.normalized(), node.global_position)
		if point != null:
			# The box grows about its centre, keeping the lettering in place.
			var axis: int = gesture.handle.resize
			var size: Vector2 = node.box_size()
			size[axis] = absf(node.to_local(point)[axis]) * 2.0
			if snapping:
				size[axis] = snappedf(size[axis], move_step.value)
			resize_box(size)
		return
	if mode.selected == 1:
		var angle: Variant = _angle(event.position)
		var radians := deg_to_rad(event.relative.x * 0.5)
		if angle != null and gesture.last_angle != null:
			radians = wrapf(float(angle) - float(gesture.last_angle), -PI, PI)
		gesture.last_angle = angle
		rotate_by(gesture.axis, radians * factor, snapping)
	elif gesture.has("axis"):
		translate_by(gesture.axis * event.relative.dot(gesture.screen_axis) * gesture.units_per_pixel * factor, snapping)
	else:
		var hit: Variant = _ray_plane(event.position, gesture.normal, gesture.pivot)
		if hit != null:
			var delta: Vector3 = hit - gesture.last_hit
			gesture.last_hit = hit
			translate_by(delta * factor, snapping)


func _unhandled_input(event: InputEvent) -> void:
	if not active or _gui_blocked() or Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion and not gesture.is_empty() and gesture.source == "drag":
		_drag(event)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var handle := _hit_handle(event.position)
		if not handle.is_empty():
			_start_drag(event.position, handle)
		else:
			var camera := _camera()
			var target: Dictionary = targets.pick(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
			if not target.is_empty():
				select_object(target)
				_start_drag(event.position, {})
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active:
		return
	var error: String = targets.global_error()
	if not error.is_empty() or app.auto_flight.active or app.cloud_controls.moving or app.torch_controls.placing or app.bonfire_controls.placing or app.windmill_controls.placing or app.xylophone_controls.placing or app.sign_controls.placing:
		close_tool()
		if not error.is_empty():
			_report(error)
		return
	if not targets.valid(selected) and not selected.is_empty():
		gesture.clear()
		held.clear()
		selected.clear()
		_refresh_catalog()
		_report("Selected object is no longer available. Choose another object.")
	var latest: Array = targets.objects()
	if latest != catalog:
		_refresh_catalog()
	if _gui_blocked() or Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		if not gesture.is_empty():
			finish_edit()
	else:
		if not held.is_empty() and not gesture.is_empty():
			hold_elapsed += delta
			if hold_elapsed > HOLD_DELAY:
				var factor := _factor(Input.is_physical_key_pressed(KEY_SHIFT), Input.is_physical_key_pressed(KEY_CTRL))
				if mode.selected == 0:
					translate_by(gesture.basis * _key_vector().normalized() * travel_speed.value * delta * factor)
				else:
					var key: int = held.keys().back()
					_key_step(key, 0.0, turn_speed.value * delta * factor)
	_refresh_fields()
	overlay.queue_redraw()


func _handle_scale() -> float:
	var camera := _camera()
	return maxf(camera.global_position.distance_to(targets.pivot(selected)), 0.1) \
		* tan(deg_to_rad(camera.fov) * 0.5) * 180.0 / maxf(get_viewport().get_visible_rect().size.y, 1.0)


func _visible_line(a: Vector3, b: Vector3, color: Color, width: float = 2.0) -> void:
	var camera := _camera()
	if not camera.is_position_behind(a) and not camera.is_position_behind(b):
		overlay.draw_line(camera.unproject_position(a), camera.unproject_position(b), color, width, true)


func _draw_overlay() -> void:
	handles.clear()
	if not active or not targets.valid(selected):
		return
	var camera := _camera()
	var node: Node3D = selected.node
	var box: AABB = targets.bounds(selected)
	var points: Array[Vector3] = []
	for index in 8:
		points.append(node.to_global(box.get_endpoint(index)))
	for first in 8:
		for second in range(first + 1, 8):
			var bits := first ^ second
			if bits in [1, 2, 4]:
				_visible_line(points[first], points[second], Color(1.0, 0.8, 0.25, 0.7), 1.5)
	var center: Vector3 = targets.pivot(selected)
	if camera.is_position_behind(center):
		return
	var screen := camera.unproject_position(center)
	overlay.draw_circle(screen, 6, Color(1.0, 0.8, 0.25))
	overlay.draw_string(ThemeDB.fallback_font, screen + Vector2(12, -12), selected.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
	if selected.kind == "word_box":
		var half: Vector2 = node.box_size() * 0.5
		for edge in [Vector3(-half.x, 0, 0), Vector3(half.x, 0, 0), Vector3(0, -half.y, 0), Vector3(0, half.y, 0)]:
			var point: Vector3 = node.to_global(edge)
			if camera.is_position_behind(point):
				continue
			var spot := camera.unproject_position(point)
			overlay.draw_rect(Rect2(spot - Vector2(7, 7), Vector2(14, 14)), Color.WHITE)
			handles.append({"a": spot, "b": spot, "resize": 0 if edge.x != 0.0 else 1})
	var scale := _handle_scale()
	var axes := movement_basis()
	for index in 3:
		if (mode.selected == 0 and targets.anchored(selected) and index == 1) \
				or (mode.selected == 1 and targets.heading_only(selected) and index != 1):
			continue
		var axis: Vector3 = axes[index]
		if mode.selected == 0:
			var tip := center + axis * scale
			if camera.is_position_behind(tip):
				continue
			var end := camera.unproject_position(tip)
			if end.distance_to(screen) < 12:
				continue
			overlay.draw_line(screen, end, AXIS_COLORS[index], 4.0, true)
			overlay.draw_circle(end, 6, AXIS_COLORS[index])
			var title: String = ["Right", "Up", "Back"][index] if frame.selected == 0 else ["X", "Y", "Z"][index]
			overlay.draw_string(ThemeDB.fallback_font, end + Vector2(8, 0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, AXIS_COLORS[index])
			handles.append({"a": screen.lerp(end, 0.2), "b": end, "axis": axis})
		else:
			var reference := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.UP).normalized()
			for segment in 64:
				var a: Vector3 = center + (reference * cos(TAU * segment / 64.0) + axis.cross(reference) * sin(TAU * segment / 64.0)) * scale
				var b: Vector3 = center + (reference * cos(TAU * (segment + 1) / 64.0) + axis.cross(reference) * sin(TAU * (segment + 1) / 64.0)) * scale
				if not camera.is_position_behind(a) and not camera.is_position_behind(b):
					_visible_line(a, b, AXIS_COLORS[index], 3.0 if index == 1 else 2.0)
					handles.append({"a": camera.unproject_position(a), "b": camera.unproject_position(b), "axis": axis})


func _hit_handle(mouse: Vector2) -> Dictionary:
	var closest := 9.0
	var hit := {}
	for handle in handles:
		var point := Geometry2D.get_closest_point_to_segment(mouse, handle.a, handle.b)
		var distance := point.distance_to(mouse)
		if distance < closest:
			closest = distance
			hit = handle
	return hit
