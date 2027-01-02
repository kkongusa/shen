extends Button

const Torches = preload("res://torches.gd")
const Bonfire = preload("res://bonfire.gd")
const MenuWindow = preload("res://menu_window.gd")
const LABELS := {
	"pole_height": "Surface to flame (m)", "burial": "Pole below base (m)",
	"heading": "Rotation (deg)", "height": "Flame height (m)",
	"brightness": "Light brightness", "range": "Light range (m)",
	"flicker": "Flicker strength", "embers": "Ember amount", "smoke": "Smoke amount",
	"wind": "Weather wind influence", "volume": "Crackle volume",
}

@onready var app = get_node("../../../../..")
@onready var torches = app.get_node("Torches")
var dialog: AcceptDialog
var choices: OptionButton
var surface: OptionButton
var label_input: LineEdit
var seed_label: Label
var color: ColorPickerButton
var message: Label
var fields: Dictionary = {}
var positions: Array[SpinBox] = []
var actions: Array[Button] = []
var selected_actions: Array[Button] = []
var selected := ""
var placing := false
var creating := false
var placement_mode := "water"
var copy_id := ""
var refreshing := false
var last_locked := false


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Tiki torches"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(570, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var row := HBoxContainer.new()
	layout.add_child(row)
	choices = OptionButton.new()
	choices.custom_minimum_size.x = 170
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(choices)
	choices.item_selected.connect(func(index):
		selected = choices.get_item_metadata(index)
		var torch = torches.get_torch(selected)
		surface.select(0 if torch.state.placement == "land" else 1)
		_refresh()
	)
	_button(row, "Add on land...", func(): _start(true, "land"))
	_button(row, "Add on water...", func(): _start(true, "water"))
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "Duplicate and place...", func(): _start(true, _mode(), true), true)
	_button(row, "Remove", func(): _report(torches.remove_torch(selected)), true)
	surface = OptionButton.new()
	surface.add_item("Land")
	surface.add_item("Water-mounted")
	surface.select(1)
	_row(layout, "Placement surface").add_child(surface)
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "Move selected...", func(): _start(false, _mode()), true)
	_button(row, "Snap to surface", _snap, true)
	var note := Label.new()
	note.text = "Water-mounted torches are fixed upright pilings, not floating objects.\nPlacement snaps to still-water level; waves move around the pole.\nUse pole height to keep flames above waves. Maximum 16 torches."
	layout.add_child(note)
	label_input = LineEdit.new()
	label_input.custom_minimum_size.x = 220
	_row(layout, "Name").add_child(label_input)
	label_input.text_submitted.connect(func(_value): _edit_label())
	label_input.focus_exited.connect(_edit_label)
	row = _row(layout, "Base X / Y / Z (m)")
	for axis in 3:
		var field := SpinBox.new()
		field.min_value = -1000000.0
		field.max_value = 1000000.0
		field.step = 0.01
		field.custom_minimum_size.x = 105
		row.add_child(field)
		positions.append(field)
		field.value_changed.connect(func(_value):
			if not refreshing:
				_report(torches.set_parameter(selected, "position", [positions[0].value, positions[1].value, positions[2].value]))
		)
	for key in LABELS:
		var field := SpinBox.new()
		var bounds: Array = Torches.RANGES[key] if Torches.RANGES.has(key) else Bonfire.RANGES[key]
		field.min_value = bounds[0]
		field.max_value = bounds[1]
		field.step = 1.0 if key == "heading" else 0.01
		field.custom_minimum_size.x = 150
		_row(layout, LABELS[key]).add_child(field)
		fields[key] = field
		field.value_changed.connect(func(value):
			if not refreshing:
				_report(torches.set_parameter(selected, key, value))
		)
	for key in ["enabled", "shadows", "sound"]:
		var field := CheckBox.new()
		field.text = {"enabled": "Torch enabled", "shadows": "Cast firelight shadows (higher GPU cost)", "sound": "Play spatial crackle audio"}[key]
		layout.add_child(field)
		fields[key] = field
		field.toggled.connect(func(value):
			if not refreshing:
				_report(torches.set_parameter(selected, key, value))
		)
	color = ColorPickerButton.new()
	color.edit_alpha = false
	color.custom_minimum_size = Vector2(150, 28)
	_row(layout, "Fire / light color").add_child(color)
	color.color_changed.connect(func(value):
		if not refreshing:
			_report(torches.set_parameter(selected, "color", [value.r, value.g, value.b]))
	)
	seed_label = Label.new()
	_row(layout, "Independent variation seed").add_child(seed_label)
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 540
	layout.add_child(message)
	pressed.connect(func(): placing = false; _refresh(); MenuWindow.open(dialog))
	torches.changed.connect(_refresh)
	call_deferred("_refresh")


func _button(parent: Node, title: String, action: Callable, needs_selection: bool = false) -> void:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	actions.append(button)
	if needs_selection:
		selected_actions.append(button)


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _mode() -> String:
	return "land" if surface.selected == 0 else "water"


func _locked() -> bool:
	return app.preview_paused or app.offline_export.active or torches.replaying


func _process(_delta: float) -> void:
	var locked := _locked()
	if locked:
		placing = false
	if locked != last_locked:
		_refresh()
	last_locked = locked


func _refresh() -> void:
	refreshing = true
	var torch = torches.get_torch(selected)
	if torch == null and not torches.objects.is_empty():
		torch = torches.objects[0]
		selected = torch.state.id
		surface.select(0 if torch.state.placement == "land" else 1)
	choices.clear()
	for item in torches.objects:
		choices.add_item(item.state.label)
		var index := choices.item_count - 1
		choices.set_item_metadata(index, item.state.id)
		if item == torch:
			choices.select(index)
	var locked := _locked()
	var disabled := locked or torch == null
	for button in actions:
		button.disabled = locked or (button in selected_actions and torch == null)
	label_input.editable = not disabled
	if not label_input.has_focus():
		label_input.text = torch.state.label if torch != null else ""
	for key in fields:
		var field: Control = fields[key]
		if field is SpinBox:
			field.editable = not disabled
			if torch != null and not field.get_line_edit().has_focus():
				field.set_value_no_signal(torch.state[key])
		else:
			field.disabled = disabled
			field.set_pressed_no_signal(torch.state[key] if torch != null else false)
	for axis in 3:
		positions[axis].editable = not disabled
		if torch != null and not positions[axis].get_line_edit().has_focus():
			positions[axis].set_value_no_signal(torch.state.position[axis])
	color.disabled = disabled
	if torch != null and not color.get_popup().visible:
		color.color = Color(torch.state.color[0], torch.state.color[1], torch.state.color[2])
	seed_label.text = str(int(torch.state.seed)) if torch != null else "-"
	surface.disabled = locked
	choices.disabled = locked
	refreshing = false


func _edit_label() -> void:
	if not refreshing and torches.get_torch(selected) != null and not _locked():
		_report(torches.set_parameter(selected, "label", label_input.text))


func _report(error: String) -> void:
	message.text = error
	if not error.is_empty():
		app.status.text = "Torches: " + error
	_refresh()


func _snap() -> void:
	var torch = torches.get_torch(selected)
	if torch != null:
		_report(torches.place_at(selected, torch.position, _mode()))


func _start(create: bool, mode: String, duplicate: bool = false) -> void:
	var error: String = torches._guard()
	if not error.is_empty():
		_report(error)
		return
	if create and torches.objects.size() >= Torches.MAX_TORCHES:
		_report("Torch limit reached (%d)." % Torches.MAX_TORCHES)
		return
	copy_id = selected if duplicate else ""
	if app.transform_tool != null:
		app.transform_tool.close_tool()
	app.island_object_controls.placing = false
	app.sign_controls.placing = false
	app.windmill_controls.placing = false
	app.xylophone_controls.placing = false
	creating = create
	placement_mode = mode
	placing = true
	dialog.hide()
	app.status.text = "Torches: left-click %s to %s. Esc cancels; right mouse still flies." % [mode, "add" if create else "move"]


func _unhandled_input(event: InputEvent) -> void:
	if not placing or _locked():
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		placing = false
		app.status.text = "Torch placement cancelled."
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		var camera: Camera3D = app.ocean.get_node("Camera")
		var hit: Dictionary = torches.ray_hit(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position), placement_mode)
		var error := str(hit.get("error", ""))
		if error.is_empty():
			if creating:
				var result: Dictionary = torches.create_torch(hit.position, placement_mode, copy_id)
				error = str(result.get("error", ""))
				if error.is_empty():
					selected = result.torch.state.id
			else:
				error = torches.place_at(selected, hit.position, placement_mode)
		_report(error)
		if error.is_empty():
			placing = false
			surface.select(0 if placement_mode == "land" else 1)
			app.status.text = "Torch placed. Open Torches... to adjust its height, flame, light and audio."
		get_viewport().set_input_as_handled()
