extends Button

const MenuWindow = preload("res://menu_window.gd")

@onready var app = get_node("../../../../..")
@onready var mill = app.get_node("Windmill")
var dialog: AcceptDialog
var fields := {}
var positions: Array[SpinBox] = []
var place_button: Button
var remove_button: Button
var pressure: ProgressBar
var reading: Label
var message: Label
var placing := false
var refreshing := false
var sail_lock: CheckBox
var outlet_rows: VBoxContainer
var outlet_buttons := {}


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Windmill and bellows"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 500)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var buttons := HBoxContainer.new()
	layout.add_child(buttons)
	place_button = Button.new()
	place_button.text = "Place / move on beach..."
	buttons.add_child(place_button)
	place_button.pressed.connect(_place)
	remove_button = Button.new()
	remove_button.text = "Remove"
	buttons.add_child(remove_button)
	remove_button.pressed.connect(func(): _report(mill.set_parameter("enabled", false)))
	var note := Label.new()
	note.text = "Reservoir -> manifold -> instrument hoses. Each outlet has a shutoff valve.\nLock the sails to stop pumping while instruments consume stored air."
	layout.add_child(note)
	sail_lock = CheckBox.new()
	sail_lock.text = "Master lever: lock sails (stop pumping)"
	layout.add_child(sail_lock)
	sail_lock.toggled.connect(func(value):
		if not refreshing:
			_report(mill.set_parameter("sails_locked", value))
	)
	var position_row := _row(layout, "Position X / Y / Z (m)")
	for axis in 3:
		var number := SpinBox.new()
		number.min_value = -1000000.0
		number.max_value = 1000000.0
		number.step = 0.1
		number.custom_minimum_size.x = 100
		position_row.add_child(number)
		positions.append(number)
		number.value_changed.connect(func(_value):
			if not refreshing:
				_report(mill.set_parameter("position", [positions[0].value, positions[1].value, positions[2].value]))
		)
	for item in [
		{"key": "size_multiplier", "label": "Size multiplier (visual only)", "min": mill.MIN_SIZE, "max": mill.MAX_SIZE, "step": 0.1},
		{"key": "heading", "label": "Rotation (degrees)", "max": 360.0, "step": 1.0},
		{"key": "wind_multiplier", "label": "Weather wind multiplier (0 = calm)", "max": 3.0, "step": 0.1},
		{"key": "air_release", "label": "Test air valve (0 = closed)", "max": 1.0, "step": 0.05},
	]:
		var key: String = item.key
		var number := SpinBox.new()
		number.min_value = item.get("min", 0.0)
		number.max_value = item.max
		number.step = item.step
		number.custom_minimum_size.x = 120
		_row(layout, item.label).add_child(number)
		fields[key] = number
		number.value_changed.connect(func(value):
			if not refreshing:
				_report(mill.set_parameter(key, value))
		)
	pressure = ProgressBar.new()
	pressure.min_value = 0.0
	pressure.max_value = 100.0
	pressure.show_percentage = false
	pressure.custom_minimum_size.x = 180
	_row(layout, "Reservoir pressure").add_child(pressure)
	reading = Label.new()
	layout.add_child(reading)
	var outlet_label := Label.new()
	outlet_label.text = "Manifold outlets (checked = open)"
	layout.add_child(outlet_label)
	outlet_rows = VBoxContainer.new()
	layout.add_child(outlet_rows)
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(message)
	pressed.connect(func(): placing = false; _refresh(); MenuWindow.open(dialog))
	mill.changed.connect(_refresh)
	app.get_node("Instruments").changed.connect(_refresh)
	call_deferred("_refresh")


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _locked() -> bool:
	return app.preview_paused or app.get_node("OfflineExport").active or mill.replaying


func _process(_delta: float) -> void:
	if placing and _locked():
		placing = false
	if dialog.visible:
		_refresh()


func _refresh() -> void:
	refreshing = true
	var locked := _locked()
	for key in fields:
		var field: SpinBox = fields[key]
		field.editable = not locked
		if not field.get_line_edit().has_focus():
			field.set_value_no_signal(mill.state[key])
	for axis in 3:
		positions[axis].editable = not locked
		if not positions[axis].get_line_edit().has_focus():
			positions[axis].set_value_no_signal(mill.state.position[axis])
	place_button.disabled = locked
	remove_button.disabled = locked or not mill.state.enabled
	sail_lock.disabled = locked
	sail_lock.set_pressed_no_signal(mill.state.sails_locked)
	pressure.value = float(mill.state.pressure) * 100.0
	var speed: float = mill.rotor_speed(mill.wind_strength()) if mill.state.enabled else 0.0
	reading.text = "Pressure: %.1f%%    Wind: %.2f    Sails: %.2f rad/s\nPump: %.1f%%/s    Instrument demand: %.1f%%/s" % [pressure.value, mill.wind_strength(), speed, speed / mill.ROTATION_RATE * mill.PUMP_RATE * 100.0, mill.air_demand() * 100.0]
	_refresh_outlets(locked)
	refreshing = false


func _refresh_outlets(locked: bool) -> void:
	var present := {}
	for receiver in app.get_node("Instruments").objects:
		if receiver.instrument_type != "saxophone":
			continue
		var id: String = receiver.instrument_id
		present[id] = true
		if not outlet_buttons.has(id):
			var button := CheckBox.new()
			button.tooltip_text = "Closed outlets stop sound and air consumption; hail can still move the instrument key."
			outlet_rows.add_child(button)
			button.toggled.connect(func(value):
				if not refreshing:
					_report(mill.set_outlet_open(id, value))
			)
			outlet_buttons[id] = button
		var button: CheckBox = outlet_buttons[id]
		button.text = receiver.instrument_label + ("" if receiver.enabled else " (instrument off)")
		button.disabled = locked or not mill.state.enabled
		button.set_pressed_no_signal(not mill.state.closed_outlets.has(id))
	for id in outlet_buttons.keys():
		if not present.has(id):
			outlet_buttons[id].queue_free()
			outlet_buttons.erase(id)


func _report(error: String) -> void:
	message.text = error
	if not error.is_empty():
		app.status.text = "Windmill: " + error
	_refresh()


func _place() -> void:
	if _locked():
		_report("Resume the preview and stop offline rendering before placing the windmill.")
		return
	if app.transform_tool != null:
		app.transform_tool.close_tool()
	app.bonfire_controls.placing = false
	app.xylophone_controls.placing = false
	app.torch_controls.placing = false
	app.island_object_controls.placing = false
	app.sign_controls.placing = false
	app.cloud_controls._stop_moving()
	dialog.hide()
	placing = true
	app.status.text = "Windmill: left-click dry beach ground to place or move. Esc cancels."


func _unhandled_input(event: InputEvent) -> void:
	if not placing or _locked():
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		placing = false
		app.status.text = "Windmill placement cancelled."
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		var camera: Camera3D = app.ocean.get_node("Camera")
		var error: String = mill.place_ray(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
		_report(error)
		if error.is_empty():
			placing = false
			app.status.text = "Windmill placed. Open Windmill... to test its air supply."
		get_viewport().set_input_as_handled()
