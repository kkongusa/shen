extends "res://impact_receiver.gd"

signal struck(speed: float)

const ImpactSounds = preload("res://impact_sounds.gd")
const FIRST_NOTE := 0
const LAST_NOTE := 127
var body: AnimatableBody3D
var sample: AudioStreamWAV
var pad_bounds := AABB(Vector3(-17, 0.3, -18), Vector3(34, 0.2, 19))


func set_enabled(value: bool) -> String:
	if not value and emergence != null:
		emergence.cancel("Instrument disabled.")
	if value and body == null:
		_rebuild()
	enabled = value
	visible = value
	if body != null:
		body.collision_layer = HailSystem.RECEIVER_LAYER if value else 0
	refresh_hail_collisions()
	return ""


func _rebuild() -> void:
	if body != null:
		remove_child(body)
		body.queue_free()
	body = AnimatableBody3D.new()
	body.sync_to_physics = false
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


func launch_points() -> Dictionary:
	var points := {}
	var point := pad_bounds.get_center()
	point.y = pad_bounds.end.y + HailSystem.RADIUS - 0.01
	for note in 128:
		points[note] = to_global(point)
	return points


func playable_surfaces() -> Dictionary:
	var surfaces := {}
	for note in 128:
		surfaces[note] = body
	return surfaces


func hail_placement(clearance: float) -> Vector3:
	return to_global(Vector3(pad_bounds.get_center().x, pad_bounds.end.y + HailSystem.RADIUS + clearance, pad_bounds.get_center().z))


func drop(_indices: Array[int] = []) -> String:
	if not enabled:
		return "Enable this drum pad before dropping hail."
	if emergence != null and not emergence.is_playable():
		return "Finish raising the instrument before dropping hail."
	var locations: Array[Vector3] = [hail_placement(drop_height)]
	return hail_system.drop(locations)


func focus_camera(_index: int = -1, _source_cloud: Node3D = null) -> void:
	var target := to_global(pad_bounds.get_center())
	var distance := pad_bounds.size.length() / sin(deg_to_rad(camera.fov) * 0.5)
	camera.global_position = target + global_basis * Vector3(0, 0.8, 1).normalized() * distance
	camera.look_at(target, Vector3.UP)


func receive_hail(_body: Node, stone: RigidBody3D, speed: float, velocity: int) -> int:
	if sample == null:
		sample = ImpactSounds.synthesize(false)
		build_audio("ShenDrum", 64)
	play_impact({"stream": sample}, stone.global_position, stone, speed, velocity)
	struck.emit(speed)
	impact_played.emit(35, speed)
	return 35
