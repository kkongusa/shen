extends AcceptDialog

signal selection_changed

const Catalog = preload("res://island_asset_catalog.gd")

var selections := Catalog.defaults()
var category: OptionButton
var grid: GridContainer
var summary: Label
var hint: Label
var cards: Dictionary = {}
var images: Dictionary = {}
var thumbnails: Dictionary = {}
var pending: Array[String] = []
var preview: SubViewport
var stage: Node3D
var rendering_id := ""
var frames_left := 0
var locked := false


func _ready() -> void:
	title = "Island population assets"
	ok_button_text = "Done"
	min_size = Vector2i(640, 480)
	var layout := VBoxContainer.new()
	add_child(layout)
	category = OptionButton.new()
	for kind in Catalog.KINDS:
		category.add_item(Catalog.KINDS[kind])
	layout.add_child(category)
	category.item_selected.connect(_show_category)
	summary = Label.new()
	layout.add_child(summary)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	grid = GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	hint = Label.new()
	layout.add_child(hint)
	preview = SubViewport.new()
	preview.size = Vector2i(256, 192)
	preview.own_world_3d = true
	preview.msaa_3d = Viewport.MSAA_2X
	preview.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(preview)
	visibility_changed.connect(func():
		if not visible:
			_stop_preview()
	)


func open() -> void:
	_show_category(category.selected)
	popup_centered_clamped(Vector2i(700, 570), 0.9)


func set_selections(values: Dictionary) -> void:
	selections = values.duplicate()
	if is_node_ready() and visible:
		_show_category(category.selected)


func set_locked(value: bool) -> void:
	locked = value
	for card in cards.values():
		card.disabled = value
	if value:
		hide()


func _kind() -> String:
	return Catalog.KINDS.keys()[category.selected]


func _show_category(index: int) -> void:
	_stop_preview()
	category.select(index)
	pending.clear()
	cards.clear()
	images.clear()
	for child in grid.get_children():
		child.free()
	var group := ButtonGroup.new()
	_add_card("mix", "Original mix", "The original random variants; existing island appearance is preserved.", group)
	for item in Catalog.entries(_kind()):
		var details := "%s\n%s" % [item.name, Catalog.source_name(item)]
		if item.source == "shen":
			details += "\nDetailed model (~50k triangles); fewer copies are recommended."
		_add_card(item.id, item.name, details, group)
		if not thumbnails.has(item.id):
			pending.append(item.id)
	_update_summary()


func _add_card(asset_id: String, caption: String, details: String, group: ButtonGroup) -> void:
	var button := Button.new()
	button.custom_minimum_size = Vector2(192, 184)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.toggle_mode = true
	button.button_group = group
	button.button_pressed = selections[_kind()] == asset_id
	button.disabled = locked
	button.tooltip_text = details
	var selected_style := StyleBoxFlat.new()
	selected_style.bg_color = Color(0.12, 0.20, 0.26)
	selected_style.border_color = Color(0.42, 0.74, 0.94)
	selected_style.set_border_width_all(2)
	selected_style.set_corner_radius_all(4)
	button.add_theme_stylebox_override("pressed", selected_style)
	button.add_theme_stylebox_override("hover_pressed", selected_style)
	button.pressed.connect(_choose.bind(asset_id))
	grid.add_child(button)
	cards[asset_id] = button
	var layout := VBoxContainer.new()
	button.add_child(layout)
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout.offset_left = 8
	layout.offset_top = 8
	layout.offset_right = -8
	layout.offset_bottom = -8
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if asset_id == "mix":
		var mix := Label.new()
		mix.text = "MIX"
		mix.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mix.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		mix.size_flags_vertical = Control.SIZE_EXPAND_FILL
		mix.add_theme_font_size_override("font_size", 28)
		mix.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layout.add_child(mix)
	else:
		var image := TextureRect.new()
		image.custom_minimum_size = Vector2(0, 120)
		image.size_flags_vertical = Control.SIZE_EXPAND_FILL
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		image.texture = thumbnails.get(asset_id)
		layout.add_child(image)
		images[asset_id] = image
	var label := Label.new()
	label.text = caption
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 14)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(label)
	if asset_id != "mix":
		var source := Label.new()
		source.text = Catalog.source_name(Catalog.entry(asset_id))
		source.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		source.add_theme_font_size_override("font_size", 12)
		source.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layout.add_child(source)


func _choose(asset_id: String) -> void:
	if locked:
		return
	selections[_kind()] = asset_id
	cards[asset_id].button_pressed = true
	_update_summary()
	selection_changed.emit()


func _update_summary() -> void:
	summary.text = "%s: %s" % [Catalog.KINDS[_kind()], Catalog.display_name(selections[_kind()])]
	hint.text = "Click a model, then Generate island to apply.\nOther categories keep their choices."
	if not pending.is_empty() or not rendering_id.is_empty():
		hint.text += " Rendering previews..."


func _process(_delta: float) -> void:
	if not visible:
		return
	if stage != null:
		if frames_left > 0:
			frames_left -= 1
			return
		var image := preview.get_texture().get_image()
		if image == null or image.is_empty():
			hint.text = "Could not render the asset preview: " + rendering_id
			push_error(hint.text)
			_stop_preview()
			pending.clear()
			return
		var texture := ImageTexture.create_from_image(image)
		thumbnails[rendering_id] = texture
		if images.has(rendering_id):
			images[rendering_id].texture = texture
		_stop_preview()
		_update_summary()
	elif not pending.is_empty():
		_start_preview(pending.pop_front())


func _stop_preview() -> void:
	if stage != null:
		stage.free()
		stage = null
	rendering_id = ""
	if preview != null:
		preview.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _start_preview(asset_id: String) -> void:
	rendering_id = asset_id
	stage = Node3D.new()
	preview.add_child(stage)
	var holder := Node3D.new()
	stage.add_child(holder)
	var item := Catalog.entry(asset_id)
	var instance: Node3D = Catalog.scene_for(item).instantiate()
	holder.add_child(instance)
	instance.rotation.x = deg_to_rad(float(item.get("pitch_degrees", 0.0)))
	instance.scale = Vector3.ONE * float(item.scale[0])
	var bounds := Catalog.model_bounds(holder)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.13, 0.17, 0.20)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.78, 0.84, 0.95)
	environment.environment.ambient_light_energy = 0.8
	stage.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 135, 0)
	sun.light_energy = 1.4
	stage.add_child(sun)
	var camera := Camera3D.new()
	stage.add_child(camera)
	var center := bounds.get_center()
	var distance := maxf(bounds.size.length() * 0.5, 0.1) / sin(deg_to_rad(20.0)) * 1.08
	camera.position = center + Vector3(1.0, 0.65, -1.2).normalized() * distance
	camera.near = 0.01
	camera.far = maxf(distance * 5.0, 100.0)
	camera.fov = 40
	camera.look_at(center)
	camera.current = true
	frames_left = 4
	preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS
