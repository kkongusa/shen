extends Button

const Catalog = preload("res://island_asset_catalog.gd")
const MenuWindow = preload("res://menu_window.gd")

@onready var app = get_node("../../../../..")
@onready var objects = app.get_node("IslandObjects")
var dialog: AcceptDialog
var choices: OptionButton
var assets: OptionButton
var surface: OptionButton
var label_input: LineEdit
var height_offset: SpinBox
var model_scale: SpinBox
var details: Label
var message: Label
var actions: Array[Button] = []
var selected_actions: Array[Button] = []
var selected := ""
var placing := false
var creating := false
var placement_mode := "land"
var copy_id := ""
var placement_asset := ""
var refreshing := false
var last_locked := false


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Scenery - huts, palms, plants and rocks"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(620, 425)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	choices = OptionButton.new()
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row(layout, "Existing object").add_child(choices)
	choices.item_selected.connect(func(index):
		selected = choices.get_item_metadata(index)
		surface.select(0 if objects.states[selected].placement == "land" else 1)
		_refresh()
	)
	assets = OptionButton.new()
	for kind in Catalog.KINDS:
		for item in Catalog.entries(kind):
			assets.add_item("%s / %s" % [Catalog.KINDS[kind], item.name])
			assets.set_item_metadata(assets.item_count - 1, item.id)
	_row(layout, "New object model").add_child(assets)
	var row := HBoxContainer.new()
	layout.add_child(row)
	_button(row, "Add on land...", func(): _start(true, "land"))
	_button(row, "Add on water...", func(): _start(true, "water"))
	_button(row, "Duplicate and place...", func(): _start(true, _mode(), true), true)
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "Move / rotate...", func(): app.transform_tool.open_object("island_object", selected), true)
	_button(row, "Remove", func(): _report(objects.remove_object(selected)), true)
	surface = OptionButton.new()
	surface.add_item("Land")
	surface.add_item("Water")
	_row(layout, "Placement surface").add_child(surface)
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "Place selected...", func(): _start(false, _mode()), true)
	_button(row, "Snap / change surface", func():
		var object: Node3D = objects.get_object(selected)
		if object != null:
			_report(objects.place_at(selected, object.global_position, _mode()))
	, true)
	label_input = LineEdit.new()
	label_input.custom_minimum_size.x = 280
	_row(layout, "Name").add_child(label_input)
	label_input.text_submitted.connect(func(_value): _edit_label())
	label_input.focus_exited.connect(_edit_label)
	height_offset = _number(layout, "Height offset from surface (m)", -1000.0, 1000.0)
	height_offset.value_changed.connect(func(value):
		if not refreshing:
			_report(objects.set_parameter(selected, "height_offset", value))
	)
	model_scale = _number(layout, "Model scale", 0.01, 20.0)
	model_scale.value_changed.connect(func(value):
		if not refreshing:
			_report(objects.set_parameter(selected, "scale", value))
	)
	details = Label.new()
	layout.add_child(details)
	var note := Label.new()
	note.text = "Existing scenery is already selectable here and in Move / rotate.\nMoved, renamed or resized objects survive Generate island; removed ones stay removed.\nUntouched objects still follow island density and asset selections.\nLand follows terrain; water placement is fixed at mean water level (no wave bobbing).\nUse Height offset to raise or submerge a model. Save defaults or export the scene to keep edits."
	layout.add_child(note)
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 590
	layout.add_child(message)
	pressed.connect(func(): placing = false; _refresh(); MenuWindow.open(dialog))
	objects.changed.connect(_refresh)
	_refresh()


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _number(parent: Node, title: String, low: float, high: float) -> SpinBox:
	var field := SpinBox.new()
	field.min_value = low
	field.max_value = high
	field.step = 0.01
	field.custom_minimum_size.x = 150
	_row(parent, title).add_child(field)
	field.get_line_edit().focus_exited.connect(field.apply)
	return field


func _button(parent: Node, title: String, action: Callable, needs_selection: bool = false) -> void:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	actions.append(button)
	if needs_selection:
		selected_actions.append(button)


func _mode() -> String:
	return "land" if surface.selected == 0 else "water"


func _process(_delta: float) -> void:
	var locked: bool = not objects._guard().is_empty()
	if locked:
		placing = false
	if locked != last_locked:
		_refresh()
	last_locked = locked


func _refresh() -> void:
	refreshing = true
	var object: Node3D = objects.get_object(selected)
	if object == null and not objects.objects.is_empty():
		object = objects.objects[0]
		selected = object.get_meta("scenery_id")
		surface.select(0 if objects.states[selected].placement == "land" else 1)
	choices.clear()
	for item in objects.objects:
		var id: String = item.get_meta("scenery_id")
		choices.add_item(objects.states[id].label)
		choices.set_item_metadata(choices.item_count - 1, id)
		if item == object:
			choices.select(choices.item_count - 1)
	var locked: bool = not objects._guard().is_empty()
	var disabled := locked or object == null
	for button in actions:
		button.disabled = locked or (button in selected_actions and object == null)
	label_input.editable = not disabled
	height_offset.editable = not disabled
	model_scale.editable = not disabled
	assets.disabled = locked
	choices.disabled = locked
	surface.disabled = locked
	if not label_input.has_focus():
		label_input.text = objects.states[selected].label if object != null else ""
	if object != null:
		if not height_offset.get_line_edit().has_focus():
			height_offset.set_value_no_signal(objects.states[selected].height_offset)
		if not model_scale.get_line_edit().has_focus():
			model_scale.set_value_no_signal(object.global_basis.get_scale().x)
		details.text = "%s | %s | X %.2f / Y %.2f / Z %.2f" % [
			Catalog.display_name(objects.states[selected].asset_id), objects.states[selected].placement,
			object.global_position.x, object.global_position.y, object.global_position.z]
	else:
		details.text = "No scenery objects. Choose a model above to add one."
	refreshing = false


func _edit_label() -> void:
	if not refreshing and objects.get_object(selected) != null and objects._guard().is_empty():
		_report(objects.set_parameter(selected, "label", label_input.text))


func _report(error: String) -> void:
	message.text = error
	if not error.is_empty():
		app.status.text = "Scenery: " + error
	_refresh()


func _start(create: bool, mode: String, duplicate: bool = false) -> void:
	var error: String = objects._guard()
	if not error.is_empty():
		_report(error)
		return
	copy_id = selected if duplicate else ""
	placement_asset = assets.get_item_metadata(assets.selected)
	if not copy_id.is_empty():
		placement_asset = objects.states[copy_id].asset_id
	if app.transform_tool != null:
		app.transform_tool.close_tool()
	app.torch_controls.placing = false
	app.bonfire_controls.placing = false
	app.sign_controls.placing = false
	app.windmill_controls.placing = false
	app.xylophone_controls.placing = false
	app.cloud_controls._stop_moving()
	creating = create
	placement_mode = mode
	placing = true
	dialog.hide()
	app.status.text = "Scenery: left-click %s to %s. Esc cancels; right mouse still flies." % [mode, "add" if create else "move"]


func _unhandled_input(event: InputEvent) -> void:
	if not placing or not objects._guard().is_empty():
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		placing = false
		app.status.text = "Scenery placement cancelled."
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		var camera: Camera3D = app.ocean.get_node("Camera")
		var hit: Dictionary = objects.ray_hit(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position), placement_mode)
		var error := str(hit.get("error", ""))
		if error.is_empty():
			if creating:
				var result: Dictionary = objects.create_object(placement_asset, hit.position, placement_mode, copy_id)
				error = str(result.get("error", ""))
				if error.is_empty():
					selected = result.id
			else:
				error = objects.place_at(selected, hit.position, placement_mode)
		_report(error)
		if error.is_empty():
			placing = false
			surface.select(0 if placement_mode == "land" else 1)
			app.status.text = "Scenery placed. Open Scenery to adjust, duplicate or move / rotate it."
		get_viewport().set_input_as_handled()
