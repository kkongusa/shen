extends Button

const MenuWindow = preload("res://menu_window.gd")

@onready var app = get_node("../../../../..")
@onready var weather = app.get_node("Weather")

var dialog: AcceptDialog
var presets: OptionButton
var seconds: SpinBox
var fields := {}
var colors := {}
var actions := {}
var reading: Label
var message: Label
var refreshing := false
var ocean_wind: CheckBox


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Weather"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(570, 480)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var row := _row(layout, "Weather preset")
	presets = OptionButton.new()
	for title in weather.PRESET_NAMES:
		presets.add_item(title)
	presets.tooltip_text = "Preset for the next Apply. The active weather is shown below."
	row.add_child(presets)
	seconds = SpinBox.new()
	seconds.min_value = 0.0
	seconds.max_value = 3600.0
	seconds.value = 10.0
	seconds.suffix = "s"
	row.add_child(seconds)
	_button(row, "apply", "Apply", func():
		seconds.apply()
		_report(weather.set_preset(weather.PRESETS[presets.selected], seconds.value))
	)
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "hold", "Hold weather", func(): weather.cancel(); _refresh())
	_button(row, "off", "Weather off", func(): _report(weather.disable()))
	var note := Label.new()
	note.text = "Apply a preset to enable weather. Direct edits are immediate;\napplying another preset transitions to its settings.\nShared wind drives the sails; waves respond gradually."
	layout.add_child(note)
	ocean_wind = CheckBox.new()
	ocean_wind.text = "Use shared weather wind for ocean waves"
	layout.add_child(ocean_wind)
	ocean_wind.toggled.connect(func(value):
		if not refreshing:
			_report(weather.set_ocean_wind_enabled(value))
	)
	_number(layout, "wind_speed", "Wind speed (m/s)", 50.0, 0.1)
	_number(layout, "wind_heading", "Wind travel heading (degrees)", 360.0, 1.0)
	fields.wind_heading.tooltip_text = "0 = toward world -Z; 90 = +X. This is the direction wind travels, not where it comes from."
	for key in ["wind_speed", "wind_heading"]:
		fields[key].value_changed.connect(func(_value):
			if not refreshing:
				_report(weather.set_wind(fields.wind_speed.value, fields.wind_heading.value))
		)
	_number(layout, "coverage", "Cloud coverage (%)", 100.0, 1.0)
	_number(layout, "snow", "Snowfall (%)", 100.0, 1.0)
	_number(layout, "snow_strength", "Snow strength multiplier (%)", 100.0, 1.0)
	_number(layout, "fog_density", "Fog density", 0.1, 0.0001)
	for key in ["coverage", "snow", "fog_density"]:
		fields[key].value_changed.connect(func(value):
			if not refreshing:
				_report(weather.set_look_parameter(key, value if key == "fog_density" else value / 100.0))
		)
	fields.snow_strength.value_changed.connect(func(value):
		if not refreshing:
			_report(weather.set_snow_strength(value / 100.0))
	)
	for item in [["sky_top", "Upper sky"], ["sky_horizon", "Horizon"], ["cloud_color", "Cloud color"]]:
		var key: String = item[0]
		var picker := ColorPickerButton.new()
		picker.edit_alpha = false
		picker.custom_minimum_size = Vector2(100, 26)
		_row(layout, item[1]).add_child(picker)
		colors[key] = picker
		picker.color_changed.connect(func(value):
			if not refreshing:
				_report(weather.set_look_parameter(key, [value.r, value.g, value.b]))
		)
	reading = Label.new()
	layout.add_child(reading)
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(message)
	pressed.connect(func(): _refresh(); MenuWindow.open(dialog))
	weather.changed.connect(_refresh)
	call_deferred("_refresh")


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _number(parent: Node, key: String, title: String, maximum: float, step: float) -> void:
	var field := SpinBox.new()
	field.min_value = 0.0
	field.max_value = maximum
	field.step = step
	field.custom_minimum_size.x = 130
	_row(parent, title).add_child(field)
	fields[key] = field


func _button(parent: Node, key: String, title: String, action: Callable) -> void:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	actions[key] = button


func _process(_delta: float) -> void:
	if dialog.visible:
		_refresh()


func _refresh() -> void:
	refreshing = true
	var locked: bool = weather.replaying or app.preview_paused or app.get_node("OfflineExport").active
	for button in actions.values():
		button.disabled = locked
	presets.disabled = locked
	seconds.editable = not locked
	ocean_wind.disabled = locked
	ocean_wind.set_pressed_no_signal(weather.ocean_wind_enabled)
	var look: Dictionary = weather.current_look()
	var values := {
		"wind_speed": weather.wind_velocity_mps().length(),
		"wind_heading": weather.wind_heading_degrees(),
		"coverage": float(look.coverage) * 100.0,
		"snow": float(look.snow) * 100.0,
		"snow_strength": weather.snow_strength * 100.0,
		"fog_density": look.fog_density,
	}
	for key in fields:
		var field: SpinBox = fields[key]
		field.editable = not locked and weather.enabled
		if not field.get_line_edit().has_focus():
			field.set_value_no_signal(values[key])
	for key in colors:
		var picker: ColorPickerButton = colors[key]
		picker.disabled = locked or not weather.enabled
		if not picker.get_popup().visible:
			var value: Array = look[key]
			picker.color = Color(value[0], value[1], value[2])
	reading.text = "%s    Wind: %.1f m/s toward %.0f degrees\nEffective snowfall: %.0f%%" % [
		weather.PRESET_NAMES[weather.PRESETS.find(weather.preset)] if weather.enabled else "Weather off",
		values.wind_speed, values.wind_heading, float(look.snow) * weather.snow_strength * 100.0,
	]
	refreshing = false


func _report(error: String) -> void:
	message.text = error
	if not error.is_empty():
		app.status.text = "Weather: " + error
	_refresh()
