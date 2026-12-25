extends VBoxContainer

const MenuWindow = preload("res://menu_window.gd")

const PRESETS := ["sequence", "coast", "beach", "orbit", "reveal"]
const LABELS := ["Cinematic sequence", "Coastal flyby", "Low beach pass", "Island orbit", "Overhead reveal"]

@onready var app = get_node("../../../..")
@onready var flight = get_node("../../../../AutoFlight")
@onready var preset: OptionButton = $Actions/Preset
@onready var start_button: Button = $Actions/Start
@onready var stop_button: Button = $Actions/Stop
@onready var options: AcceptDialog = $Options
@onready var duration: SpinBox = $Options/Layout/Duration/Value
@onready var speed: SpinBox = $Options/Layout/Speed/Value
@onready var clearance: SpinBox = $Options/Layout/Clearance/Value
@onready var smooth_dome: CheckBox = $Options/Layout/SmoothDome
@onready var camera_fov: SpinBox = $Options/Layout/CameraFov/Value
@onready var camera_info: Label = $Options/Layout/CameraInfo
@onready var status: Label = $"../Status"


func _ready() -> void:
	for label in LABELS:
		preset.add_item(label)
	start_button.pressed.connect(_start)
	stop_button.pressed.connect(func(): flight.stop())
	$Actions/Options.pressed.connect(func(): MenuWindow.open(options))
	options.about_to_popup.connect(_refresh_camera)
	camera_fov.value_changed.connect(func(value): app.ocean.get_node("Camera").fov = value)
	flight.state_changed.connect(_state_changed)
	_update_buttons()

func _process(_delta: float) -> void:
	if options.visible:
		var camera: Camera3D = app.ocean.get_node("Camera")
		if not camera_fov.get_line_edit().has_focus():
			camera_fov.set_value_no_signal(camera.fov)
		var position := camera.global_position
		camera_info.text = "Camera: %.2f, %.2f, %.2f  |  FPS: %d" % [position.x, position.y, position.z, Engine.get_frames_per_second()]


func _refresh_camera() -> void:
	camera_fov.set_value_no_signal(app.ocean.get_node("Camera").fov)


func _start() -> void:
	if app.preview_paused:
		status.text = "Resume the preview before starting a flight."
		return
	status.text = "Preparing automatic flight..."
	var error: String = flight.start(PRESETS[preset.selected], duration.value, speed.value, clearance.value, smooth_dome.button_pressed)
	if not error.is_empty():
		status.text = error
	_update_buttons()


func _state_changed(message: String) -> void:
	status.text = message
	_update_buttons()


func _update_buttons() -> void:
	start_button.disabled = flight.active
	stop_button.disabled = not flight.active


func settings_snapshot() -> Dictionary:
	return {
		"preset": PRESETS[preset.selected],
		"duration": duration.value,
		"speed": speed.value,
		"clearance": clearance.value,
		"smooth_dome": smooth_dome.button_pressed,
	}


func apply_settings(data: Dictionary) -> void:
	preset.select(PRESETS.find(data.get("preset", "sequence")))
	duration.set_value_no_signal(data.get("duration", 60.0))
	speed.set_value_no_signal(data.get("speed", 1.0))
	clearance.set_value_no_signal(data.get("clearance", 3.0))
	smooth_dome.set_pressed_no_signal(data.get("smooth_dome", false))
