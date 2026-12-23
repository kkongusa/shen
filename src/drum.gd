extends "res://impact_receiver.gd"

signal struck(speed: float)

const ImpactSounds = preload("res://impact_sounds.gd")
var body: StaticBody3D
var sample: AudioStreamWAV
var pad_bounds := AABB(Vector3(-17, 0.3, -18), Vector3(34, 0.2, 19))


func fit_to(instrument: Node3D) -> void:
	global_transform = instrument.global_transform
	var bounds: AABB = instrument.bar_bounds[0]
	for bar in instrument.bar_bounds:
		bounds = bounds.merge(bar)
	pad_bounds = AABB(Vector3(bounds.position.x - 0.5, bounds.end.y - 0.2, bounds.position.z - 0.5), Vector3(bounds.size.x + 1.0, 0.2, bounds.size.z + 1.0))
	_rebuild()


func set_enabled(value: bool) -> String:
	if take_capture.active:
		return "Stop offline take capture before changing receivers."
	if value and body == null:
		_rebuild()
	enabled = value
	visible = value
	if body != null:
		body.collision_layer = HailSystem.RECEIVER_LAYER if value else 0
	return ""


func _rebuild() -> void:
	if body != null:
		remove_child(body)
		body.queue_free()
	body = StaticBody3D.new()
	body.collision_layer = HailSystem.RECEIVER_LAYER if enabled else 0
	body.collision_mask = HailSystem.HAIL_LAYER
	body.set_meta("hail_receiver", self)
	add_child(body)
	body.position = pad_bounds.get_center()
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = pad_bounds.size
	body.add_child(collision)
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = pad_bounds.size
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.13, 0.18, 0.22)
	material.roughness = 0.85
	mesh.material_override = material
	body.add_child(mesh)


func receive_hail(_body: Node, stone: RigidBody3D, speed: float, velocity: int) -> int:
	if sample == null:
		sample = ImpactSounds.synthesize(false)
		build_audio("ShenDrum", 64)
	play_impact({"stream": sample}, stone.global_position, stone, speed, velocity)
	struck.emit(speed)
	return 35
