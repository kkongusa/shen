extends Button

const Bonfire = preload("res://bonfire.gd")
const MenuWindow = preload("res://menu_window.gd")
const LABELS := {
	"heading": "Rotation (deg)", "size": "Overall scale", "height": "Flame height (m)",
	"brightness": "Light brightness", "range": "Light range (m)", "flicker": "Flicker strength",
	"embers": "Ember amount", "smoke": "Smoke amount", "wind": "Weather wind influence",
	"volume": "Crackle volume", "seed": "Variation seed",
}

@onready var app = get_node("../../../../..")
@onready var bonfire = app.get_node("Bonfire")
var dialog: AcceptDialog
var fields: Dictionary = {}
var positions: Array[SpinBox] = []
var color: ColorPickerButton
var place_button: Button
var snap_button: Button
var remove_button: Button
var message: Label
var placing := false
var refreshing := false


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Beach bonfire"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(550, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var row := HBoxContainer.new()
	layout.add_child(row)
	place_button = _button(row, "Place / move on beach...", _place)
	snap_button = _button(row, "Snap to ground", _snap)
	remove_button = _button(row, "Remove", func(): _report(bonfire.set_parameter("enabled", false)))
	var note := Label.new()
	note.text = "One reusable bonfire. Place on visible, dry, fairly level ground.\nClick the main Save as default to retain the whole scene."
	layout.add_child(note)
	row = _row(layout, "Position X / Y / Z (m)")
	for axis in 3:
		var number := SpinBox.new()
		number.min_value = -1000000.0
		number.max_value = 1000000.0
		number.step = 0.01
		number.custom_minimum_size.x = 100
		row.add_child(number)
		positions.append(number)
		number.value_changed.connect(func(_value): _position())
	for key in LABELS:
		var number := SpinBox.new()
		number.min_value = Bonfire.RANGES[key][0]
		number.max_value = Bonfire.RANGES[key][1]
		number.step = 1.0 if key in ["seed", "heading"] else 0.01
		number.custom_minimum_size.x = 150
		_row(layout, LABELS[key]).add_child(number)
		fields[key] = number
		number.value_changed.connect(func(value):
			if not refreshing:
				_report(bonfire.set_parameter(key, value))
		)
	for key in ["shadows", "sound"]:
		var toggle := CheckBox.new()
		toggle.text = "Cast firelight shadows" if key == "shadows" else "Play spatial crackle audio"
		layout.add_child(toggle)
		fields[key] = toggle
		toggle.toggled.connect(func(value):
			if not refreshing:
				_report(bonfire.set_parameter(key, value))
		)
	color = ColorPickerButton.new()
	color.edit_alpha = false
	color.custom_minimum_size = Vector2(150, 28)
	_row(layout, "Fire / light color").add_child(color)
	color.color_changed.connect(func(value): _report(bonfire.set_parameter("color", [value.r, value.g, value.b])))
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 510
	layout.add_child(message)
	pressed.connect(func(): placing = false; _refresh(); MenuWindow.open(dialog))
	bonfire.changed.connect(_refresh)
	call_deferred("_refresh")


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


func _locked() -> bool:
	return app.preview_paused or app.get_node("OfflineExport").active or bonfire.replaying


func _process(_delta: float) -> void:
	if placing and _locked():
		placing = false
	if dialog.visible:
		_refresh()


func _refresh() -> void:
	refreshing = true
	var locked := _locked()
	for key in fields:
		var field: Control = fields[key]
		if field is SpinBox:
			field.editable = not locked
			if not field.get_line_edit().has_focus():
				field.set_value_no_signal(bonfire.state[key])
		else:
			field.disabled = locked
			field.set_pressed_no_signal(bonfire.state[key])
	for axis in 3:
		positions[axis].editable = not locked
		if not positions[axis].get_line_edit().has_focus():
			positions[axis].set_value_no_signal(bonfire.state.position[axis])
	color.disabled = locked
	if not color.get_popup().visible:
		color.color = Color(bonfire.state.color[0], bonfire.state.color[1], bonfire.state.color[2])
	place_button.disabled = locked
	snap_button.disabled = locked or not bonfire.state.enabled
	remove_button.disabled = locked or not bonfire.state.enabled
	refreshing = false


func _report(error: String) -> void:
	message.text = error
	if not error.is_empty():
		app.status.text = "Bonfire: " + error
	_refresh()


func _position() -> void:
	if not refreshing:
		_report(bonfire.set_parameter("position", [positions[0].value, positions[1].value, positions[2].value]))


func _snap() -> void:
	_report(bonfire.place_at(bonfire.global_position))


func _place() -> void:
	if _locked():
		_report("Resume the preview and stop offline rendering before placing a bonfire.")
		return
	if app.transform_tool != null:
		app.transform_tool.close_tool()
	app.island_object_controls.placing = false
	app.sign_controls.placing = false
	app.windmill_controls.placing = false
	app.xylophone_controls.placing = false
	dialog.hide()
	placing = true
	app.status.text = "Bonfire: left-click dry beach ground to place or move. Esc cancels; right mouse still flies."


func _unhandled_input(event: InputEvent) -> void:
	if not placing or _locked():
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		placing = false
		app.status.text = "Bonfire placement cancelled."
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		var camera: Camera3D = app.ocean.get_node("Camera")
		var error: String = bonfire.place_ray(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
		_report(error)
		if error.is_empty():
			placing = false
			app.status.text = "Bonfire placed. Open Bonfire... to adjust its appearance, light and audio."
		get_viewport().set_input_as_handled()
