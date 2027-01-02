extends Button

const Signs = preload("res://signs.gd")
const MenuWindow = preload("res://menu_window.gd")

@onready var app = get_node("../../../../..")
@onready var signs = app.get_node("Signs")
var dialog: AcceptDialog
var picker: FileDialog
var choices: OptionButton
var text_field: TextEdit
var size_field: SpinBox
var glow_field: SpinBox
var picture_label: Label
var message: Label
var place_button: Button
var add_buttons: Array[Button] = []
var edit_buttons: Array[Button] = []
var selected := ""
var placing := false
var new_style := ""
var refreshing := false


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Beach signs"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var layout := VBoxContainer.new()
	layout.custom_minimum_size.x = 540
	dialog.add_child(layout)
	var row := _row(layout)
	for style in Signs.STYLES:
		add_buttons.append(_button(row, "Add %s..." % Signs.STYLES[style].to_lower(), func(): _place(style)))
	choices = OptionButton.new()
	choices.item_selected.connect(func(index): selected = choices.get_item_metadata(index); _refresh())
	layout.add_child(choices)
	row = _row(layout)
	place_button = _button(row, "Move on beach...", func(): _place(""))
	edit_buttons.append(place_button)
	edit_buttons.append(_button(row, "Face camera", _face_camera))
	edit_buttons.append(_button(row, "Remove", func(): _report(signs.remove_sign(selected))))
	var label := Label.new()
	label.text = "Message (leave empty for a photo only):"
	layout.add_child(label)
	text_field = TextEdit.new()
	text_field.custom_minimum_size.y = 80
	text_field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	text_field.text_changed.connect(_text_changed)
	layout.add_child(text_field)
	row = _row(layout)
	edit_buttons.append(_button(row, "Choose photo...", func(): picker.popup_centered(Vector2i(720, 520))))
	edit_buttons.append(_button(row, "Turn photo 90°", func():
		_report(signs.set_parameter(selected, "turn", (int(signs.record(selected).get("turn", 0)) + 1) % 4))))
	edit_buttons.append(_button(row, "Remove photo", func(): _report(signs.set_parameter(selected, "image", ""))))
	picture_label = Label.new()
	layout.add_child(picture_label)
	size_field = _spin(layout, "Sign scale", "size")
	glow_field = _spin(layout, "Photo / text brightness", "glow")
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 520
	message.text = "Signs stand on dry, fairly level beach. Use Move / rotate for fine adjustments,\nand the main Save as default to keep them."
	layout.add_child(message)
	picker = FileDialog.new()
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog = true
	picker.title = "Choose a photo"
	picker.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Pictures"])
	picker.file_selected.connect(choose_photo)
	add_child(picker)
	pressed.connect(func(): placing = false; _refresh(); MenuWindow.open(dialog))
	signs.changed.connect(_refresh)
	call_deferred("_refresh")


func _button(parent: Node, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _row(parent: Node) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	return row


func _spin(layout: Node, title: String, key: String) -> SpinBox:
	var row := _row(layout)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var number := SpinBox.new()
	number.min_value = Signs.RANGES[key][0]
	number.max_value = Signs.RANGES[key][1]
	number.step = 0.05
	number.custom_minimum_size.x = 150
	row.add_child(number)
	number.value_changed.connect(func(value):
		if not refreshing:
			_report(signs.set_parameter(selected, key, value))
	)
	return number


func choose_photo(path: String) -> void:
	var result: Dictionary = Signs.import_image(path)
	_report(result.error if result.has("error") else signs.set_parameter(selected, "image", result.image))


func _text_changed() -> void:
	if refreshing:
		return
	if text_field.text.length() > Signs.MAX_TEXT:
		_report("Use a sign message of at most %d characters." % Signs.MAX_TEXT)
		return
	_report(signs.set_parameter(selected, "text", text_field.text))


func _locked() -> bool:
	return app.preview_paused or app.get_node("OfflineExport").active


func _process(_delta: float) -> void:
	if placing and _locked():
		placing = false
	if dialog.visible:
		_refresh()


func _refresh() -> void:
	refreshing = true
	var ids: Array = signs.records.map(func(item): return item.id)
	if selected not in ids:
		selected = "" if ids.is_empty() else ids[0]
	var listed := []
	for index in choices.item_count:
		listed.append(choices.get_item_metadata(index))
	if listed != ids:
		choices.clear()
		for item in signs.records:
			choices.add_item("%s (%s)" % [Signs.STYLES[item.style], item.id])
			choices.set_item_metadata(choices.item_count - 1, item.id)
	if not ids.is_empty():
		choices.select(ids.find(selected))
	var locked := _locked()
	var item: Dictionary = signs.record(selected)
	var editable := not locked and not item.is_empty()
	for button in add_buttons:
		button.disabled = locked or ids.size() >= Signs.MAX_SIGNS
	for button in edit_buttons:
		button.disabled = not editable
	text_field.editable = editable
	size_field.editable = editable
	glow_field.editable = editable
	# Rewriting focused text would move the caret while the user types.
	if text_field.text != item.get("text", "") and not text_field.has_focus():
		text_field.text = item.get("text", "")
	if not item.is_empty():
		for pair in [[size_field, "size"], [glow_field, "glow"]]:
			if not pair[0].get_line_edit().has_focus():
				pair[0].set_value_no_signal(item[pair[1]])
	picture_label.text = "No sign selected." if item.is_empty() else ("No photo." if item.image.is_empty() else "Photo added.")
	refreshing = false


func _report(error: String) -> void:
	message.text = error
	if not error.is_empty():
		app.status.text = "Signs: " + error
	_refresh()


func _heading_to_camera(point: Vector3) -> float:
	var offset: Vector3 = app.ocean.get_node("Camera").global_position - point
	return rad_to_deg(atan2(offset.x, offset.z))


func _face_camera() -> void:
	if not signs.nodes.has(selected):
		return
	_report(signs.set_parameter(selected, "heading", _heading_to_camera(signs.nodes[selected].global_position)))


func _place(style: String) -> void:
	if _locked():
		_report("Resume the preview and stop offline rendering before placing a sign.")
		return
	if app.transform_tool != null:
		app.transform_tool.close_tool()
	app.island_object_controls.placing = false
	app.bonfire_controls.placing = false
	app.torch_controls.placing = false
	app.windmill_controls.placing = false
	app.xylophone_controls.placing = false
	app.cloud_controls._stop_moving()
	text_field.release_focus()
	dialog.hide()
	new_style = style
	placing = true
	app.status.text = "Signs: left-click dry beach ground. Esc cancels; right mouse still flies."


func place_ray(origin: Vector3, direction: Vector3) -> String:
	var hit := Signs.Bonfire.ground_hit(app, origin, direction)
	if hit.has("error"):
		return hit.error
	if new_style.is_empty():
		return signs.place_at(selected, hit.position)
	var result: Dictionary = signs.create_sign(new_style, hit.position, _heading_to_camera(hit.position))
	if result.has("error"):
		return result.error
	selected = result.id
	return ""


func _unhandled_input(event: InputEvent) -> void:
	if not placing or _locked():
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		placing = false
		app.status.text = "Sign placement cancelled."
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		var camera: Camera3D = app.ocean.get_node("Camera")
		var error := place_ray(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
		_report(error)
		if error.is_empty():
			placing = false
			_refresh()
			MenuWindow.open(dialog)
			app.status.text = "Sign placed. Add its message and photo."
		get_viewport().set_input_as_handled()
