extends Node3D

signal event_occurred(kind: String, position: Vector2, strength: float, radius: float)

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
		return ""
	simulation = RippleSim.new()
	add_child(simulation)
	if not simulation.initialization_error.is_empty():
		var error: String = simulation.initialization_error
		simulation.queue_free()
		simulation = null
		return error
	simulation.origin = center - Vector2.ONE * simulation.PATCH_SIZE / 2.0
	material.set_shader_parameter("ripple_height", simulation.output)
	material.set_shader_parameter("ripple_origin", simulation.origin)
	material.set_shader_parameter("ripple_size", simulation.PATCH_SIZE)
	material.set_shader_parameter("ripple_normal_strength", normal_strength)
	material.set_shader_parameter("ripple_enabled", true)
	enabled = true
	auto_time = 0.0
	return ""


func set_center(value: Vector2) -> void:
	center = value
	if enabled:
		simulation.clear()
		simulation.origin = center - Vector2.ONE * simulation.PATCH_SIZE / 2.0
		material.set_shader_parameter("ripple_origin", simulation.origin)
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
		get_parent().get_node("Controls/Panel/Layout/SettingsButtons/Ripples").enabled.set_pressed_no_signal(true)
	var uv: Vector2 = (position - simulation.origin) / simulation.PATCH_SIZE
	if uv.x <= 0.02 or uv.x >= 0.98 or uv.y <= 0.02 or uv.y >= 0.98:
		set_center(position)
	simulation.impact(position, impact_strength, impact_radius)
	event_occurred.emit("impact", position, impact_strength, impact_radius)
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
			simulation.impact(center, strength, radius)
			event_occurred.emit("impact", center, strength, radius)


func begin_replay(events: Array) -> void:
	set_process(false)
	replay_events = events
	replay_cursor = 0
	replay_time = 0.0
	if enabled:
		simulation.set_process(false)
		clear()


func replay_to(time: float) -> void:
	if not enabled:
		return
	while replay_time + simulation.STEP <= time + 0.000001:
		var next_time: float = replay_time + simulation.STEP
		_replay_events_until(next_time)
		simulation.step()
		replay_time = next_time
	_replay_events_until(time)
	if falling:
		var elapsed := maxf(0.0, time - replay_drop_time)
		ball.global_position.y = water.global_position.y + DROP_HEIGHT - 0.5 * GRAVITY * elapsed * elapsed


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
			falling = false
			ball.visible = false
			simulation.impact(position, event.strength, event.radius)
		replay_cursor += 1


func _exit_tree() -> void:
	if material != null:
		material.set_shader_parameter("ripple_enabled", false)
