extends "res://impact_receiver.gd"

const SPLASH = preload("res://water_samples/stone-water-02-soft.wav")
const FIRST_NOTE := 0
const LAST_NOTE := 127

@onready var water: Node3D = $"../Ocean/Water"
@onready var ripples = $"../Ripples"
var sample: AudioStreamWAV


func _ready() -> void:
	super()
	enabled = true
	volume = PreferencesFile.DEFAULTS.hail_water_volume
	var body := StaticBody3D.new()
	body.collision_layer = HailSystem.RECEIVER_LAYER
	body.collision_mask = HailSystem.HAIL_LAYER
	body.set_meta("hail_receiver", self)
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	body.add_child(shape)
	add_child(body)
	global_position.y = water.global_position.y


func _physics_process(_delta: float) -> void:
	global_position.y = water.global_position.y


func launch_points() -> Dictionary:
	var points := {}
	for note in 128:
		points[note] = Vector3((note % 16 - 7.5) * 1.5, water.global_position.y + HailSystem.RADIUS - 0.01, (note / 16 - 3.5) * 1.5)
	return points


func hail_placement(clearance: float) -> Vector3:
	return Vector3(0, water.global_position.y + HailSystem.RADIUS + clearance, 0)


func receive_hail(_body: Node, stone: RigidBody3D, speed: float, velocity: int) -> int:
	if sample == null:
		sample = SPLASH
		build_audio("ShenSplash", 32)
	play_impact({"stream": sample, "gain_db": linear_to_db(2.0)}, stone.global_position, stone, speed, velocity)
	var position := Vector2(stone.global_position.x, stone.global_position.z)
	var error: String = ripples.hail_impact(position, clampf(stone.mass * speed * 0.02, 0.05, 0.8), 0.4)
	if not error.is_empty():
		get_parent().status.text = "Hail splash ripples: " + error
	return -1
