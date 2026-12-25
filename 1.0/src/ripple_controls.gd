extends Button

const MenuWindow = preload("res://menu_window.gd")

@onready var app = get_node("../../../../..")
@onready var ripples = get_node("../../../../../Ripples")
@onready var take_capture = get_node("../../../../../TakeCapture")
@onready var dialog: AcceptDialog = $Options
@onready var enabled: CheckBox = $Options/Layout/Enabled
@onready var automatic: CheckBox = $Options/Layout/Diagnostics/Automatic
@onready var drop_button: Button = $Options/Layout/Diagnostics/Actions/Drop
@onready var place_button: Button = $Options/Layout/Diagnostics/Actions/Place
@onready var clear_button: Button = $Options/Layout/Clear
@onready var strength: SpinBox = $Options/Layout/Diagnostics/Strength/Value
@onready var radius: SpinBox = $Options/Layout/Diagnostics/Radius/Value
@onready var normal: SpinBox = $Options/Layout/Normal/Value
@onready var location: Label = $Options/Layout/Diagnostics/Location
@onready var activity: Label = $Options/Layout/Activity


func _ready() -> void:
	pressed.connect(func(): MenuWindow.open(dialog))
	dialog.about_to_popup.connect(update_controls)
	ripples.enabled_changed.connect(update_controls)
	enabled.toggled.connect(_toggle)
	automatic.toggled.connect(func(value): ripples.auto_drop = value)
	drop_button.pressed.connect(_drop)
	place_button.pressed.connect(_place)
	clear_button.pressed.connect(func():
		ripples.clear()
		app.status.text = "All ripples cleared."
		_update_activity())
	strength.value_changed.connect(func(value): ripples.strength = value)
	radius.value_changed.connect(func(value): ripples.radius = value)
	normal.value_changed.connect(func(value): ripples.set_normal_strength(value))
	update_controls()


func _toggle(value: bool) -> void:
	if value:
		ripples.place_ahead()
	var error: String = ripples.set_enabled(value)
	if not error.is_empty():
		enabled.set_pressed_no_signal(false)
		app.status.text = error
	update_controls()


func _drop() -> void:
	if app.preview_paused:
		app.status.text = "Resume the preview before dropping an object."
		return
	ripples.drop()


func _place() -> void:
	ripples.place_ahead()
	update_controls()


func _process(_delta: float) -> void:
	if dialog.visible:
		_update_activity()


func _update_activity() -> void:
	activity.text = "Active ripple tiles: %d / %d" % [ripples.simulation.tiles.size() if ripples.enabled else 0, ripples.RippleSim.MAX_TILES]
	if ripples.enabled and ripples.simulation.capacity_limited:
		activity.text += "\nAt capacity: existing waves continue; new spreading is limited."


func update_controls() -> void:
	var capture_active: bool = take_capture.active
	enabled.set_pressed_no_signal(ripples.enabled)
	enabled.disabled = capture_active
	automatic.disabled = capture_active or not ripples.enabled
	place_button.disabled = capture_active or not ripples.enabled
	clear_button.disabled = capture_active or not ripples.enabled
	strength.editable = not capture_active and ripples.enabled
	radius.editable = not capture_active and ripples.enabled
	normal.editable = not capture_active and ripples.enabled
	drop_button.disabled = not ripples.enabled or app.preview_paused
	location.text = "Drop position: %.1f, %.1f" % [ripples.center.x, ripples.center.y]
	_update_activity()


func settings_snapshot() -> Dictionary:
	return {
		"enabled": ripples.enabled, "auto_drop": automatic.button_pressed,
		"strength": strength.value, "radius": radius.value, "normal_strength": normal.value,
		"center": [ripples.center.x, ripples.center.y],
	}


func apply_settings(data: Dictionary) -> String:
	ripples.set_enabled(false)
	enabled.set_pressed_no_signal(data.get("enabled", false))
	automatic.set_pressed_no_signal(data.get("auto_drop", false))
	strength.set_value_no_signal(data.get("strength", 0.4))
	radius.set_value_no_signal(data.get("radius", 1.0))
	normal.set_value_no_signal(data.get("normal_strength", 1.5))
	ripples.auto_drop = automatic.button_pressed
	ripples.strength = strength.value
	ripples.radius = radius.value
	ripples.set_normal_strength(normal.value)
	var coordinates: Array = data.get("center", [0.0, 0.0])
	ripples.set_center(Vector2(coordinates[0], coordinates[1]))
	var error: String = ripples.set_enabled(enabled.button_pressed)
	if not error.is_empty():
		enabled.set_pressed_no_signal(false)
	update_controls()
	return error
