extends "res://impact_receiver.gd"

const FIRST_NOTE := 36
const LAST_NOTE := 51
const DISPLAY_SCALE := 3.3
const PIECES := {
	36: {"name": "kick", "position": Vector3(0, 0.35, 1.9), "radius": 0.42},
	38: {"name": "snare", "position": Vector3(-2.2, 2.2, 1.45), "radius": 0.75},
	41: {"name": "tom_floor", "position": Vector3(2.3, 2.0, 1.45), "radius": 0.9},
	42: {"name": "hihat", "position": Vector3(-4.2, 3.0, 1.1), "radius": 0.75},
	45: {"name": "tom_mid", "position": Vector3(1.25, 2.85, -1.65), "radius": 0.75},
	48: {"name": "tom_high", "position": Vector3(-1.25, 2.95, -1.65), "radius": 0.7},
	49: {"name": "crash", "position": Vector3(-4.0, 3.7, -2.0), "radius": 0.95},
	51: {"name": "ride", "position": Vector3(4.0, 3.6, -2.0), "radius": 1.0},
}

var samples := {}
var targets := {}


func _init() -> void:
	scale = Vector3.ONE * DISPLAY_SCALE


func load_samples() -> String:
	if not samples.is_empty():
		return ""
	var loaded := {}
	for note in PIECES:
		var path: String = "res://drum_kit_samples/" + PIECES[note].name + ".wav"
		if not ResourceLoader.exists(path):
			return "Drum kit recording is missing: " + path
		var stream := load(path) as AudioStreamWAV
		if stream == null:
			return "Invalid drum kit recording: " + path
		var error := AudioTail.prepare(stream)
		if not error.is_empty():
			return path + ": " + error
		loaded[note] = stream
	samples = loaded
	return ""


func set_enabled(value: bool) -> String:
	if value:
		var error := load_samples()
		if not error.is_empty():
			return error
		if targets.is_empty():
			_build()
		build_audio("ShenDrumKit", 64)
	elif emergence != null:
		emergence.cancel("Instrument disabled.")
	enabled = value
	visible = value
	refresh_hail_collisions()
	return ""


func _material(color: Color, metallic: float = 0.0, roughness: float = 0.5) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material


func _cylinder(parent: Node3D, radius: float, height: float, center: Vector3, material: Material, rotation_x: float = 0.0) -> void:
	var mesh := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = height
	cylinder.radial_segments = 32
	mesh.mesh = cylinder
	mesh.material_override = material
	mesh.position = center
	mesh.rotation.x = rotation_x
	parent.add_child(mesh)


func _build() -> void:
	var shell := _material(Color(0.20, 0.055, 0.025), 0.25, 0.3)
	var metal := _material(Color(0.62, 0.65, 0.68), 0.8, 0.25)
	var head := _material(Color(0.91, 0.88, 0.80), 0.05, 0.6)
	var brass := _material(Color(0.72, 0.52, 0.18), 0.75, 0.3)
	# Bass drum faces the player; the footplate is its hail target.
	_cylinder(self, 1.12, 1.55, Vector3(0, 1.2, -0.15), shell, PI * 0.5)
	for z in [-0.95, 0.65]:
		_cylinder(self, 1.15, 0.08, Vector3(0, 1.2, z), metal, PI * 0.5)
		_cylinder(self, 1.06, 0.025, Vector3(0, 1.2, z + 0.045), head, PI * 0.5)
	for note in PIECES:
		var piece: Dictionary = PIECES[note]
		var center: Vector3 = piece.position
		var radius: float = piece.radius
		var body := StaticBody3D.new()
		body.collision_mask = HailSystem.HAIL_LAYER
		body.position = center
		body.set_meta("hail_receiver", self)
		body.set_meta("bar_index", note)
		body.set_meta("kit_note", note)
		add_child(body)
		var shape := CollisionShape3D.new()
		var disk := CylinderShape3D.new()
		disk.radius = radius
		disk.height = 0.1
		shape.shape = disk
		body.add_child(shape)
		targets[note] = body
		if note == 36:
			_cylinder(body, radius, 0.1, Vector3.ZERO, metal)
		elif note in [42, 49, 51]:
			_cylinder(body, radius, 0.08, Vector3.ZERO, brass)
			_cylinder(body, radius * 0.18, 0.12, Vector3(0, 0.08, 0), brass)
			_cylinder(self, 0.045, center.y - 0.1, Vector3(center.x, center.y * 0.5, center.z), metal)
		else:
			var depth := 0.8 if note == 41 else 0.55
			_cylinder(body, radius, depth, Vector3(0, -depth * 0.5, 0), shell)
			_cylinder(body, radius + 0.04, 0.10, Vector3.ZERO, metal)
			_cylinder(body, radius - 0.04, 0.11, Vector3(0, 0.01, 0), head)
			if note in [38, 41]:
				_cylinder(self, 0.055, center.y - depth, Vector3(center.x, (center.y - depth) * 0.5, center.z), metal)


func launch_points() -> Dictionary:
	var points := {}
	for note in PIECES:
		var point: Vector3 = PIECES[note].position
		point.y += 0.05
		points[note] = to_global(point) + Vector3.UP * (HailSystem.RADIUS - 0.01)
	return points


func playable_surfaces() -> Dictionary:
	return targets.duplicate()


func hail_placement(clearance: float) -> Vector3:
	return to_global(Vector3(0, 3.85, 0)) + Vector3.UP * (HailSystem.RADIUS + clearance)


func drop(indices: Array[int] = []) -> String:
	if not enabled:
		return "Enable this drum kit before dropping hail."
	if emergence != null and not emergence.is_playable():
		return "Finish raising the instrument before dropping hail."
	var note := indices[0] if not indices.is_empty() and PIECES.has(indices[0]) else 36
	var location: Vector3 = launch_points()[note] + Vector3.UP * drop_height
	var locations: Array[Vector3] = [location]
	return hail_system.drop(locations)


func focus_camera(_index: int = -1, _source_cloud: Node3D = null) -> void:
	var target := to_global(Vector3(0, 1.8, 0))
	camera.global_position = target + global_basis * Vector3(0, 0.8, 1).normalized() * 18.0
	camera.look_at(target, Vector3.UP)


func receive_hail(body: Node, stone: RigidBody3D, speed: float, velocity: int) -> int:
	var note: int = body.get_meta("kit_note")
	play_impact({"stream": samples[note]}, stone.global_position, stone, speed, velocity)
	impact_played.emit(note, speed)
	return note
