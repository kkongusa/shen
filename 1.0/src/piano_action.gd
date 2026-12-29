extends Node3D

signal string_struck(speed: float)

const HailSystem = preload("res://hail_system.gd")
const KEY_LAYER := HailSystem.RECEIVER_LAYER
const HAIL_LAYER := HailSystem.HAIL_LAYER
const ACTION_LAYER := 1 << 10

var key: RigidBody3D
var hammer: RigidBody3D
var string_body: StaticBody3D
var strike_pending := false
var sharp := false
var frozen := false
var saved_key_linear := Vector3.ZERO
var saved_key_angular := Vector3.ZERO
var saved_hammer_linear := Vector3.ZERO
var saved_hammer_angular := Vector3.ZERO


func _ready() -> void:
	var frame := StaticBody3D.new()
	frame.collision_layer = 0
	frame.collision_mask = 0
	add_child(frame)

	key = RigidBody3D.new()
	key.mass = 30.0
	var width := 0.13 if sharp else 0.20
	var length := 1.3 if sharp else 2.0
	var pivot_inertia := key.mass * (0.1 * 0.1 + length * length) / 12.0
	# Stabilize the thin key against roll while preserving its playing-axis inertia.
	key.inertia = Vector3(pivot_inertia, key.mass * (width * width + length * length) / 12.0, pivot_inertia)
	key.can_sleep = false
	key.gravity_scale = 0.0
	key.angular_damp = 8.0
	key.collision_layer = KEY_LAYER
	key.collision_mask = HAIL_LAYER
	add_child(key)
	_add_box(key, Vector3(width, 0.10, length), Vector3.ZERO)
	_add_hinge(frame, key, Vector3.ZERO, -0.1, 0.1)

	hammer = RigidBody3D.new()
	hammer.mass = 0.15
	hammer.can_sleep = false
	hammer.gravity_scale = 0.0
	hammer.angular_damp = 4.0
	hammer.collision_layer = ACTION_LAYER
	hammer.collision_mask = ACTION_LAYER
	hammer.contact_monitor = true
	hammer.max_contacts_reported = 8
	hammer.position = Vector3(0, 0.11, -0.8)
	add_child(hammer)
	_add_box(hammer, Vector3(0.08, 0.08, 0.5), Vector3(0, 0, 0.25))
	_add_box(hammer, Vector3(0.08, 1.0, 0.08), Vector3(0, 0.5, 0))
	_add_box(hammer, Vector3(0.08, 0.15, 0.18), Vector3(0, 1.0, 0))
	_add_hinge(frame, hammer, hammer.position, -0.6, 0.6)

	string_body = StaticBody3D.new()
	string_body.collision_layer = ACTION_LAYER
	string_body.collision_mask = ACTION_LAYER
	string_body.position = Vector3(0, 1.11, -1.02)
	add_child(string_body)
	_add_box(string_body, Vector3(0.10, 0.3, 0.04), Vector3.ZERO)
	hammer.body_entered.connect(_on_hammer_contact)


func _add_box(body: PhysicsBody3D, size: Vector3, location: Vector3) -> void:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	collision.position = location
	body.add_child(collision)


func _add_hinge(frame: StaticBody3D, body: RigidBody3D, location: Vector3, lower: float, upper: float) -> void:
	var joint := HingeJoint3D.new()
	add_child(joint)
	joint.position = location
	joint.rotation.y = PI / 2.0
	joint.node_a = joint.get_path_to(frame)
	joint.node_b = joint.get_path_to(body)
	joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, lower)
	joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, upper)


func _physics_process(_delta: float) -> void:
	var axis := global_basis.x.normalized()
	var key_speed := key.angular_velocity.dot(axis)
	var hammer_speed := hammer.angular_velocity.dot(axis)
	key.apply_torque(axis * (-8000.0 * key.rotation.x))
	# Release the hammer after contact so it can return for a repeated note.
	var drive := clampf(key_speed * 1000.0, 0.0, 15.0) if strike_pending else 0.0
	hammer.apply_torque(axis * (-drive - 20.0 * hammer.rotation.x - hammer_speed))


func arm() -> void:
	strike_pending = true


func disarm() -> void:
	strike_pending = false


func set_frozen(value: bool) -> void:
	if value == frozen:
		return
	frozen = value
	set_physics_process(not value)
	if value:
		saved_key_linear = key.linear_velocity
		saved_key_angular = key.angular_velocity
		saved_hammer_linear = hammer.linear_velocity
		saved_hammer_angular = hammer.angular_velocity
		key.freeze = true
		hammer.freeze = true
	else:
		key.freeze = false
		hammer.freeze = false
		key.linear_velocity = saved_key_linear
		key.angular_velocity = saved_key_angular
		hammer.linear_velocity = saved_hammer_linear
		hammer.angular_velocity = saved_hammer_angular


func _on_hammer_contact(body: Node) -> void:
	if body == string_body and strike_pending:
		strike_pending = false
		string_struck.emit(hammer.angular_velocity.length())
