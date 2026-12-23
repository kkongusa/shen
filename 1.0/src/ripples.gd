extends Node3D

signal event_occurred(kind: String, position: Vector2, strength: float, radius: float)
signal enabled_changed

const RippleSim = preload("res://ripple_sim.gd")
const DROP_HEIGHT := 8.0
const GRAVITY := 9.81
const AUTO_INTERVAL := 4.0

@onready var water = $"../Ocean/Water"
@onready var camera: Camera3D = $"../Ocean/Camera"

var simulation
var material: ShaderMaterial
var ball: MeshInstance3D
var center := Vector2.ZERO
var enabled := false
var auto_drop := false
var strength := 0.4
var radius := 1.0
var normal_strength := 1.5
var falling := false
var fall_time := 0.0
var auto_time := 0.0
var replay_events: Array = []
var replay_cursor := 0
var replay_time := 0.0
var replay_drop_time := 0.0


func _ready() -> void:
	material = water.material_override
	ball = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	ball.mesh = sphere
	var ball_material := StandardMaterial3D.new()
	ball_material.albedo_color = Color(0.9, 0.25, 0.06)
	ball_material.roughness = 0.25
	ball.material_override = ball_material
	ball.visible = false
	add_child(ball)


func set_enabled(value: bool) -> String:
	if value == enabled:
		return ""
	if not value:
		material.set_shader_parameter("ripple_enabled", false)
		enabled = false
		falling = false
		ball.visible = false
		if simulation != null:
			simulation.queue_free()
			simulation = null
		enabled_changed.emit()
		return ""
	simulation = RippleSim.new()
	add_child(simulation)
	if not simulation.initialization_error.is_empty():
		var error: String = simulation.initialization_error
		simulation.queue_free()
		simulation = null
		return error
	simulation.failed.connect(func(message: String): get_parent().status.text = message)
	simulation.capacity_changed.connect(_capacity_changed)
	material.set_shader_parameter("ripple_height", simulation.output)
	material.set_shader_parameter("ripple_lookup", simulation.lookup)
	material.set_shader_parameter("ripple_origin", simulation.GRID_ORIGIN)
	material.set_shader_parameter("ripple_size", simulation.PATCH_SIZE)
	material.set_shader_parameter("ripple_normal_strength", normal_strength)
	material.set_shader_parameter("ripple_enabled", true)
	enabled = true
	auto_time = 0.0
	enabled_changed.emit()
	return ""


func _capacity_changed(limited: bool) -> void:
	if limited:
		get_parent().status.text = RippleSim.CAPACITY_ERROR
	elif get_parent().status.text.ends_with(RippleSim.CAPACITY_ERROR):
		get_parent().status.text = "Ripple capacity available again."


func set_center(value: Vector2) -> void:
	center = value
	if enabled:
		falling = false
		ball.visible = false


func place_ahead() -> void:
	var forward := -camera.global_basis.z
	var horizontal := Vector2(forward.x, forward.z)
	if horizontal.length_squared() < 0.0001:
		horizontal = Vector2(0, 1)
	set_center(Vector2(camera.global_position.x, camera.global_position.z) + horizontal.normalized() * 12.0)


func set_normal_strength(value: float) -> void:
	normal_strength = value
	if enabled:
		material.set_shader_parameter("ripple_normal_strength", value)


func clear() -> void:
	if enabled:
		simulation.clear()
		falling = false
		ball.visible = false
		auto_time = 0.0


func drop() -> void:
	if not enabled:
		return
	falling = true
	fall_time = 0.0
	ball.global_position = Vector3(center.x, water.global_position.y + DROP_HEIGHT, center.y)
	ball.visible = true
	event_occurred.emit("drop", center, strength, radius)


func hail_impact(position: Vector2, impact_strength: float, impact_radius: float) -> String:
	if not enabled:
		set_center(position)
		var error := set_enabled(true)
		if not error.is_empty():
			return error
	var error: String = simulation.impact(position, impact_strength, impact_radius)
	if not error.is_empty():
		return error
	event_occurred.emit("splash", position, impact_strength, impact_radius)
	return ""


func _process(delta: float) -> void:
	if not enabled:
		return
	if auto_drop:
		auto_time += delta
		if auto_time >= AUTO_INTERVAL:
			auto_time = 0.0
			drop()
	else:
		auto_time = 0.0
	if falling:
		fall_time += delta
		ball.global_position.y = water.global_position.y + DROP_HEIGHT - 0.5 * GRAVITY * fall_time * fall_time
		if ball.global_position.y <= water.global_position.y:
			falling = false
			ball.visible = false
			var error: String = simulation.impact(center, strength, radius)
			if not error.is_empty():
				get_parent().status.text = error
			event_occurred.emit("impact", center, strength, radius)


func capture_state() -> Dictionary:
	var position := ball.global_position
	var data := {"enabled": enabled, "falling": falling, "fall_time": fall_time,
		"ball": [position.x, position.y, position.z]}
	if enabled:
		data.simulation = simulation.capture_state()
		if data.simulation.has("error"):
			return {"error": data.simulation.error}
	return data


static func validate_state(data: Variant) -> String:
	if not data is Dictionary or not data.get("enabled") is bool or not data.get("falling") is bool:
		return "Invalid initial ripple state."
	if not RippleSim._number(data.get("fall_time"), 0, 86400) or not data.get("ball") is Array or data.ball.size() != 3:
		return "Invalid initial ripple drop."
	for value in data.ball:
		if not RippleSim._number(value, -1000000, 1000000):
			return "Invalid initial ripple drop position."
	return RippleSim.validate_state(data.get("simulation")) if data.enabled else ""


func begin_replay(events: Array, initial: Dictionary = {}) -> String:
	set_process(false)
	replay_events = events
	replay_cursor = 0
	replay_time = 0.0
	if not initial.is_empty():
		var error := validate_state(initial)
		if not error.is_empty():
			return error
	if not enabled and (not events.is_empty() or initial.get("enabled", false)):
		var error := set_enabled(true)
		if not error.is_empty():
			return error
	if enabled:
		simulation.set_process(false)
		clear()
		if initial.get("enabled", false):
			var error: String = simulation.restore_state(initial.simulation)
			if not error.is_empty():
				return error
			replay_time = -float(initial.simulation.accumulator)
	if not initial.is_empty():
		falling = initial.falling
		fall_time = initial.fall_time
		replay_drop_time = -fall_time
		ball.global_position = Vector3(initial.ball[0], initial.ball[1], initial.ball[2])
		ball.visible = falling
	return ""


func replay_to(time: float) -> String:
	if not enabled:
		return ""
	while replay_time + simulation.STEP <= time + 0.000001:
		var next_time: float = replay_time + simulation.STEP
		_replay_events_until(next_time)
		simulation.step()
		if not simulation.runtime_error.is_empty():
			return simulation.runtime_error
		replay_time = next_time
	_replay_events_until(time)
	if falling:
		var elapsed := maxf(0.0, time - replay_drop_time)
		ball.global_position.y = water.global_position.y + DROP_HEIGHT - 0.5 * GRAVITY * elapsed * elapsed
	return simulation.runtime_error


func _replay_events_until(time: float) -> void:
	while replay_cursor < replay_events.size() and float(replay_events[replay_cursor].time) <= time:
		var event: Dictionary = replay_events[replay_cursor]
		var position := Vector2(event.position[0], event.position[1])
		if event.kind == "drop":
			falling = true
			replay_drop_time = event.time
			ball.global_position = Vector3(position.x, water.global_position.y + DROP_HEIGHT, position.y)
			ball.visible = true
		else:
			if event.kind == "impact":
				falling = false
				ball.visible = false
			simulation.impact(position, event.strength, event.radius)
		replay_cursor += 1


func _exit_tree() -> void:
	if material != null:
		material.set_shader_parameter("ripple_enabled", false)
