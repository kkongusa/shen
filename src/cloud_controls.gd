extends Button

@onready var app = get_node("../../../../..")
@onready var clouds = app.get_node("Clouds")
@onready var take_capture = app.get_node("TakeCapture")
@onready var instrument = app.get_node("Xylophone")

var dialog: AcceptDialog
var choices: OptionButton
var create_button: Button
var delete_button: Button
var place_button: Button
var move_button: Button
var position_inputs: Array[SpinBox] = []
var size_inputs: Array[SpinBox] = []
var density: SpinBox
var brightness: SpinBox
var light_range: SpinBox
var color: ColorPickerButton
var selected := -1
var moving := false
var dragging := false
var drag_plane: Plane
var drag_offset := Vector3.ZERO
var hint: Label


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Cloud objects"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var layout := VBoxContainer.new()
	dialog.add_child(layout)
	var actions := HBoxContainer.new()
	layout.add_child(actions)
	choices = OptionButton.new()
	choices.custom_minimum_size.x = 160
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(choices)
	choices.item_selected.connect(_select)
	create_button = _button(actions, "Create", _create)
	delete_button = _button(actions, "Delete", _delete)
	var placement := HBoxContainer.new()
	layout.add_child(placement)
	place_button = _button(placement, "Place ahead of camera", _place)
	move_button = _button(placement, "Move in view...", _start_moving)
	position_inputs = _vector_row(layout, "Position (m)", -1000000.0, 1000000.0, 0.1, "position")
	size_inputs = _vector_row(layout, "Size (m)", 2.0, 80.0, 0.5, "size")
	for axis in [0, 2]:
		size_inputs[axis].step = 0.001
		size_inputs[axis].custom_arrow_step = 0.5
	density = _number_row(layout, "Cloud density", 0.05, 3.0, 0.05, "density")
	brightness = _number_row(layout, "Core light brightness", 0.0, 16.0, 0.1, "light_energy")
	light_range = _number_row(layout, "Core light range (m)", 1.0, 120.0, 1.0, "light_range")
	var colors := _row(layout, "Core light color")
	color = ColorPickerButton.new()
	color.custom_minimum_size = Vector2(100, 28)
	color.edit_alpha = false
	colors.add_child(color)
	color.color_changed.connect(func(_value): _edit("light_color"))
	hint = Label.new()
	layout.add_child(hint)
	pressed.connect(func(): _stop_moving(); dialog.popup_centered())
	clouds.changed.connect(func():
		selected = mini(selected, clouds.objects.size() - 1)
		_refresh()
	)
	_refresh()


func _button(parent: Node, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _number(parent: Node, minimum: float, maximum: float, increment: float, field: String, axis: int = -1) -> SpinBox:
	var input := SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = increment
	input.custom_minimum_size.x = 100
	parent.add_child(input)
	input.value_changed.connect(func(_value): _edit(field, axis))
	return input


func _number_row(parent: Node, title: String, minimum: float, maximum: float, increment: float, field: String) -> SpinBox:
	return _number(_row(parent, title), minimum, maximum, increment, field)


func _vector_row(parent: Node, title: String, minimum: float, maximum: float, increment: float, field: String) -> Array[SpinBox]:
	var row := _row(parent, title)
	var inputs: Array[SpinBox] = []
	for axis in 3:
		var input := _number(row, minimum, maximum, increment, field, axis)
		input.prefix = ["X", "Y", "Z"][axis]
		input.custom_minimum_size.x = 115
		inputs.append(input)
	return inputs


func _locked() -> bool:
	return take_capture.active or (instrument.score.active and is_instance_valid(instrument.source_cloud))


func _create() -> void:
	if _locked():
		return
	selected = clouds.create_cloud()
	if selected == -1:
		app.status.text = "Cloud limit reached (%d). Delete a cloud before creating another." % clouds.MAX_CLOUDS
		selected = clouds.objects.size() - 1
	_refresh()


func _delete() -> void:
	if selected < 0 or _locked():
		return
	clouds.delete_cloud(selected)
	selected = mini(selected, clouds.objects.size() - 1)
	_refresh()


func _select(index: int) -> void:
	selected = index
	_refresh()


func _place() -> void:
	if selected < 0 or _locked():
		return
	var camera: Camera3D = app.ocean.get_node("Camera")
	var location := camera.global_position - camera.global_basis.z * 30.0
	location.y = maxf(location.y, app.ocean.get_node("Water").global_position.y + 8.0)
	clouds.move_cloud(selected, location)
	_refresh()


func _edit(field: String, axis: int = -1) -> void:
	if selected < 0 or _locked():
		return
	var data: Dictionary = clouds.configurations[selected]
	match field:
		"position":
			data.position[axis] = position_inputs[axis].value
		"size":
			data.size[axis] = size_inputs[axis].value
		"density":
			data.density = density.value
		"light_energy":
			data.light_energy = brightness.value
		"light_range":
			data.light_range = light_range.value
		"light_color":
			data.light_color = [color.color.r, color.color.g, color.color.b]
	clouds.update_cloud(selected)


func _refresh() -> void:
	choices.clear()
	for index in clouds.objects.size():
		choices.add_item("Cloud %d" % (index + 1))
	if selected >= 0:
		choices.select(selected)
		var data: Dictionary = clouds.configurations[selected]
		for axis in 3:
			position_inputs[axis].set_value_no_signal(data.position[axis])
			size_inputs[axis].set_value_no_signal(data.size[axis])
		density.set_value_no_signal(data.density)
		brightness.set_value_no_signal(data.light_energy)
		light_range.set_value_no_signal(data.light_range)
		color.color = Color(data.light_color[0], data.light_color[1], data.light_color[2])
	update_controls()


func update_controls() -> void:
	var locked := _locked()
	if locked:
		_stop_moving()
	var editable := selected >= 0 and not locked
	create_button.disabled = locked or clouds.objects.size() >= clouds.MAX_CLOUDS
	delete_button.disabled = not editable
	place_button.disabled = not editable
	move_button.disabled = not editable
	choices.disabled = clouds.objects.is_empty()
	for input in position_inputs + size_inputs + [density, brightness, light_range]:
		input.editable = editable
	color.disabled = not editable
	hint.modulate = Color(1, 0.8, 0.5) if locked else Color.WHITE
	hint.text = "Stop cloud MIDI playback or offline take capture to edit clouds." if locked else "Create a cloud near the camera, then drag it or edit X/Y/Z.\nX/Z: ground position; Y: altitude. Size: width/height/depth."


func apply_settings(data: Array) -> void:
	_stop_moving()
	clouds.apply_settings(data)
	selected = 0 if not clouds.objects.is_empty() else -1
	_refresh()


func _start_moving() -> void:
	if selected < 0 or _locked():
		return
	app.auto_flight.stop("Flight stopped: moving clouds.")
	dialog.hide()
	moving = true
	app.status.text = "Cloud move: left-drag a cloud in the view plane. Right mouse still flies. Esc finishes."


func _stop_moving() -> void:
	moving = false
	dragging = false


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		dragging = false


func _unhandled_input(event: InputEvent) -> void:
	if not moving or _locked():
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_stop_moving()
		app.status.text = "Cloud move finished."
		get_viewport().set_input_as_handled()
		return
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		dragging = false
		return
	var camera: Camera3D = app.ocean.get_node("Camera")
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = false
		if event.pressed:
			var hit: Dictionary = clouds.pick(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
			if not hit.is_empty():
				_select(hit.index)
				drag_plane = Plane(camera.global_basis.z, hit.position)
				drag_offset = clouds.objects[selected].global_position - hit.position
				dragging = true
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and dragging:
		var hit: Variant = drag_plane.intersects_ray(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
		if hit != null:
			clouds.move_cloud(selected, hit + drag_offset)
			_refresh()
		get_viewport().set_input_as_handled()
