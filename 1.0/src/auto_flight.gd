extends Node

signal about_to_start
signal about_to_stop
signal state_changed(message: String)

const FlightPath = preload("res://flight_path.gd")

@onready var island = $"../Island"
@onready var water: Node3D = $"../Ocean/Water"
@onready var camera: Camera3D = $"../Ocean/Camera"

var active := false
var path
var started_usec := 0
var paused_usec := 0
var camera_processing := false
var camera_input := false


func _ready() -> void:
	island.terrain_changed.connect(_terrain_changed)
	island.visibility_changed.connect(_visibility_changed)


func start(preset: String, seconds: float, speed: float, clearance: float, smooth_dome: bool = false) -> String:
	if active:
		return "Stop the current flight first."
	if not island.is_visible_in_tree():
		return "Show the island before starting a flight."
	var candidate = FlightPath.new()
	var error: String = candidate.build(island, water.global_position.y, camera.global_transform, preset, seconds, speed, clearance, smooth_dome)
	if not error.is_empty():
		return error
	about_to_start.emit()
	path = candidate
	started_usec = Time.get_ticks_usec()
	paused_usec = 0
	camera_processing = camera.is_processing()
	camera_input = camera.is_processing_input()
	camera.set_process(false)
	camera.set_process_input(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	active = true
	camera.global_transform = path.pose_at(0.0)
	state_changed.emit("Automatic flight running.")
	return ""


func stop(message: String = "Automatic flight stopped.") -> void:
	if not active:
		return
	var now := paused_usec if paused_usec != 0 else Time.get_ticks_usec()
	camera.global_transform = pose_at_usec(now)
	about_to_stop.emit()
	active = false
	paused_usec = 0
	camera.set_process(camera_processing)
	camera.set_process_input(camera_input)
	state_changed.emit(message)


func pause() -> void:
	if active and paused_usec == 0:
		paused_usec = Time.get_ticks_usec()
		camera.global_transform = pose_at_usec(paused_usec)


func resume() -> void:
	if active and paused_usec != 0:
		started_usec += Time.get_ticks_usec() - paused_usec
		paused_usec = 0


func pose_at_usec(timestamp: int) -> Transform3D:
	return path.pose_at(float(maxi(0, timestamp - started_usec)) / 1000000.0)


func _process(_delta: float) -> void:
	if not active or paused_usec != 0:
		return
	var now := Time.get_ticks_usec()
	camera.global_transform = pose_at_usec(now)
	if float(now - started_usec) / 1000000.0 >= path.duration:
		stop("Automatic flight complete.")


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return
		if event.physical_keycode in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E] or event.keycode in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E]:
			stop("Manual camera control.")
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		stop("Manual camera control.")
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _terrain_changed() -> void:
	stop("Flight stopped: the island changed.")


func _visibility_changed() -> void:
	if not island.is_visible_in_tree():
		stop("Flight stopped: the island is hidden.")
