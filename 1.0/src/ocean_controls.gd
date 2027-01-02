extends Button

const SettingsFile = preload("res://settings_file.gd")
const MenuWindow = preload("res://menu_window.gd")
const BUSY_MESSAGE := "Stop recording, take capture and offline rendering before applying or saving ocean settings."
const LABELS := {
	"displacement_scale": ["Displacement scale", "Base wave height before music modulation."],
	"normal_scale": ["Normal scale", "Strength of fine surface shading."],
	"wind_speed": ["Wind speed (m/s)", "Higher wind speeds make waves steeper and more chaotic."],
	"wind_direction": ["Wind direction (degrees)", "Direction of the wind for this wave layer."],
	"fetch_length": ["Fetch length (km)", "Distance over which wind builds waves. Larger values reduce choppiness."],
	"swell": ["Swell", "Makes waves more elongated and parallel."],
	"spread": ["Directional spread", "Controls how wind and swell distribute wave directions."],
	"detail": ["High-frequency detail", "Controls small, high-frequency waves."],
	"whitecap": ["Whitecap threshold", "Controls the steepness needed for foam to accumulate."],
	"foam_amount": ["Foam amount", "Base foam amount before music modulation."],
}

@onready var app = get_node("../../../../..")
@onready var water = app.get_node("Ocean/Water")

var settings := SettingsFile.new()
var dialog: AcceptDialog
var tabs: TabContainer
var cascades: TabContainer
var cascade_fields: Array[Dictionary] = []
var resolution: OptionButton
var mesh_quality: OptionButton
var updates: SpinBox
var sea_spray: CheckBox
var underwater_visibility: CheckBox
var water_clarity: SpinBox
var refraction_strength: SpinBox
var apply_button: Button
var reset_button: Button
var message: Label
var standard_settings: Dictionary = {}
var draft: Dictionary = {}


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Ocean settings"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var layout := VBoxContainer.new()
	dialog.add_child(layout)
	tabs = TabContainer.new()
	tabs.custom_minimum_size = Vector2(660, 500)
	layout.add_child(tabs)
	var waves := _tab(tabs, "Waves")
	_note(waves, "Cascades are overlapping wave layers. Edits are staged until Apply.\nSave as default stores staged values for the next launch without applying.\nWater and foam colors remain in the main mood controls.")
	_note(waves, "When shared weather wind is enabled, Weather... controls wind speed and direction.\nCascade wind settings are retained for legacy mode; swell, fetch and other controls still apply.")
	cascades = TabContainer.new()
	cascades.custom_minimum_size.y = 380
	cascades.size_flags_vertical = Control.SIZE_EXPAND_FILL
	waves.add_child(cascades)
	for index in water.parameters.size():
		var page := _tab(cascades, "Cascade %d" % (index + 1))
		var fields := {"tile_length": []}
		for axis in 2:
			var field := _number(page, "Tile length %s (m)" % ["X", "Z"][axis], 0.0001, 1000000.0, 0.0001, 1.0)
			field.tooltip_text = "World-space distance covered by this wave layer."
			field.value_changed.connect(func(value): draft.cascades[index].tile_length[axis] = value)
			fields.tile_length.append(field)
		for key in SettingsFile.CASCADE_FIELDS:
			var bounds: Array = SettingsFile.CASCADE_RANGES[key]
			var field := _number(page, LABELS[key][0], bounds[0], bounds[1], 0.0001, 0.05)
			field.tooltip_text = LABELS[key][1]
			field.value_changed.connect(func(value): draft.cascades[index][key] = value)
			fields[key] = field
		cascade_fields.append(fields)
	var visibility := _tab(tabs, "Water")
	_note(visibility, "Shallow submerged instruments remain visible through the surface.\nDeeper objects lose contrast and red light; foam and grazing reflections obscure them.")
	underwater_visibility = CheckBox.new()
	underwater_visibility.text = "Show submerged objects through water"
	visibility.add_child(underwater_visibility)
	water_clarity = _number(visibility, "Water clarity (m)", 0.5, 100.0, 0.1, 0.5)
	water_clarity.tooltip_text = "Underwater viewing distance with 10% green light remaining. Higher values make clearer water."
	water_clarity.value_changed.connect(func(value): draft.water_clarity = value)
	refraction_strength = _number(visibility, "Wave refraction (pixels)", 0.0, 24.0, 0.1, 1.0)
	refraction_strength.tooltip_text = "Maximum scale of surface-normal distortion. Zero disables distortion, not underwater visibility."
	refraction_strength.value_changed.connect(func(value): draft.refraction_strength = value)
	underwater_visibility.toggled.connect(func(value):
		draft.underwater_visibility = value
		_update_visibility_fields()
	)
	_note(visibility, "Uses the existing opaque scene and depth buffers, not another scene render.\nIf foam conceals shallow objects, reduce Foam amount in the Waves tabs.\nThis models viewing from above, not a submerged-camera effect.")
	var quality := _tab(tabs, "Quality")
	_note(quality, "Resolution changes rebuild GPU wave maps only when you click Apply.\nHigher resolution and mesh quality increase GPU cost.")
	resolution = _choice(quality, "Wave map / FFT resolution")
	for size in SettingsFile.OCEAN_RESOLUTIONS:
		resolution.add_item("%d x %d" % [size, size], size)
	mesh_quality = _choice(quality, "Wave mesh quality")
	mesh_quality.add_item("Low")
	mesh_quality.add_item("High")
	updates = _number(quality, "Wave updates per second (0 = uncapped)", 0, 60, 0.1, 1.0)
	updates.value_changed.connect(func(value): draft.updates_per_second = value)
	sea_spray = CheckBox.new()
	sea_spray.text = "Enable sea spray"
	quality.add_child(sea_spray)
	_note(quality, "Save as default stores these staged settings for the next launch;\nit does not apply them or change music, instruments, lighting or camera.\nClose discards unapplied edits. Ctrl+H opens this menu.")
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 640
	layout.add_child(message)
	apply_button = dialog.add_button("Apply", true, "apply")
	reset_button = dialog.add_button("Restore standard defaults", true, "reset")
	dialog.custom_action.connect(func(action):
		if action == "apply":
			_apply()
		elif action == "reset":
			_fill(standard_settings)
			message.text = "Standard ocean settings selected. Apply now or Save as default for the next launch."
	)
	pressed.connect(func():
		if dialog.visible:
			MenuWindow.open(dialog)
			return
		refresh()
		message.text = ""
		update_controls()
		MenuWindow.open(dialog, Vector2i(720, 660))
	)


func initialize() -> void:
	standard_settings = settings.ocean_snapshot(app)
	_fill(standard_settings)


func refresh() -> void:
	_fill(settings.ocean_snapshot(app))


func _tab(parent: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box


func _note(parent: Node, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 600
	parent.add_child(label)


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _number(parent: Node, title: String, minimum: float, maximum: float, step: float, arrow_step: float) -> SpinBox:
	var field := SpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.step = step
	field.custom_arrow_step = arrow_step
	field.custom_minimum_size.x = 130
	_row(parent, title).add_child(field)
	return field


func _choice(parent: Node, title: String) -> OptionButton:
	var field := OptionButton.new()
	_row(parent, title).add_child(field)
	return field


func _fill(data: Dictionary) -> void:
	draft = data.duplicate(true)
	for field in SettingsFile.OCEAN_OPTICS_DEFAULTS:
		draft[field] = data.get(field, SettingsFile.OCEAN_OPTICS_DEFAULTS[field])
	for index in cascade_fields.size():
		var fields: Dictionary = cascade_fields[index]
		for axis in 2:
			fields.tile_length[axis].set_value_no_signal(data.cascades[index].tile_length[axis])
		for key in SettingsFile.CASCADE_FIELDS:
			fields[key].set_value_no_signal(data.cascades[index][key])
	resolution.select(resolution.get_item_index(int(data.map_size)))
	mesh_quality.select(int(data.mesh_quality))
	updates.set_value_no_signal(data.updates_per_second)
	sea_spray.set_pressed_no_signal(data.sea_spray)
	underwater_visibility.set_pressed_no_signal(draft.underwater_visibility)
	water_clarity.set_value_no_signal(draft.water_clarity)
	refraction_strength.set_value_no_signal(draft.refraction_strength)
	_update_visibility_fields()


func _update_visibility_fields() -> void:
	water_clarity.editable = underwater_visibility.button_pressed
	refraction_strength.editable = underwater_visibility.button_pressed


func defaults_snapshot() -> Dictionary:
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit and focus.get_parent() is SpinBox:
		focus.get_parent().apply()
	var data := draft.duplicate(true)
	data.map_size = resolution.get_selected_id()
	data.mesh_quality = mesh_quality.selected
	data.sea_spray = sea_spray.button_pressed
	return data


func update_controls() -> void:
	for fields in cascade_fields:
		fields.wind_speed.editable = not app.weather.controls_ocean_wind()
		fields.wind_direction.editable = not app.weather.controls_ocean_wind()
	var busy: bool = app.take_capture.active or app.offline_export.active or app.recorder.state != app.recorder.State.IDLE
	apply_button.disabled = busy
	if busy:
		message.text = BUSY_MESSAGE
	elif message.text == BUSY_MESSAGE:
		message.text = ""


func _process(_delta: float) -> void:
	if dialog.visible:
		update_controls()


func _apply() -> void:
	update_controls()
	if apply_button.disabled:
		return
	var data := defaults_snapshot()
	var error := settings.validate_ocean(data, app)
	if not error.is_empty():
		message.text = error
		app.status.text = "Ocean settings failed: " + error
		return
	settings.apply_ocean(app, data)
	refresh()
	message.text = "Ocean settings applied. Save as default to use them on the next launch."
	app.status.text = "Ocean settings applied."
