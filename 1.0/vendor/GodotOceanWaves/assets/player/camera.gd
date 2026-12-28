#Copyright © 2022 Marc Nahr: https://github.com/MarcPhi/godot-free-look-camera
extends Camera3D

@export_range(0, 10, 0.01) var sensitivity : float = 3
@export_range(0, 1000, 0.1) var default_velocity : float = 5
@export_range(0, 10, 0.01) var speed_scale : float = 1.17
@export_range(1, 100, 0.1) var boost_speed_multiplier : float = 3.0
@export var max_speed : float = 1000
@export var min_speed : float = 0.2

@onready var _velocity = default_velocity

var enable_camera_movement := true
var navigation_window: Window

func set_navigation_window(window: Window) -> void:
	if navigation_window != window and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	navigation_window = window

func _gui_captures_input() -> bool:
	var navigating_window := is_instance_valid(navigation_window) and navigation_window.visible and navigation_window.has_focus()
	if not get_window().has_focus() and not navigating_window:
		return true
	var viewport := get_viewport()
	var focus := navigation_window.gui_get_focus_owner() if navigating_window else viewport.gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return true
	for window in viewport.get_embedded_subwindows():
		if window.visible and window != navigation_window and (window.has_focus() or (navigating_window and window.exclusive)):
			return true
	if navigating_window:
		for window in navigation_window.get_embedded_subwindows():
			if window.visible:
				return true
	return false

func _input(event):
	_camera_input(event, false)

func navigation_window_input(window: Window, event: InputEvent) -> void:
	if window != navigation_window or not window.has_focus() or not is_processing_input():
		return
	if event is InputEventMouseMotion or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT):
		_camera_input(event, true)

func _camera_input(event: InputEvent, from_navigation_window: bool) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		return
	if not current or not enable_camera_movement or _gui_captures_input():
		return

	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseMotion:
			rotation.y -= event.relative.x / 1000 * sensitivity
			rotation.x -= event.relative.y / 1000 * sensitivity
			rotation.x = clamp(rotation.x, PI/-2, PI/2)

	if event is InputEventMouseButton:
		if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
			if from_navigation_window:
				var hovered := navigation_window.gui_get_hovered_control()
				if hovered is LineEdit or hovered is TextEdit:
					return
			elif get_viewport().gui_get_hovered_control() != null:
				return
		match event.button_index:
			MOUSE_BUTTON_RIGHT:
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if event.pressed else Input.MOUSE_MODE_VISIBLE)
			MOUSE_BUTTON_WHEEL_UP: # increase fly velocity
				_velocity = clamp(_velocity * speed_scale, min_speed, max_speed)
			MOUSE_BUTTON_WHEEL_DOWN: # decrease fly velocity
				_velocity = clamp(_velocity / speed_scale, min_speed, max_speed)

func _process(delta):
	if not current or not enable_camera_movement:
		return
	if _gui_captures_input():
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		return

	var direction = Vector3(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	).normalized()

	if Input.is_physical_key_pressed(KEY_SHIFT): # boost
		translate(direction * _velocity * delta * boost_speed_multiplier)
	else:
		translate(direction * _velocity * delta)
