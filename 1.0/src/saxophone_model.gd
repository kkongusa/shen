extends Node3D

const HailSystem = preload("res://hail_system.gd")
const Mallet = preload("res://xylophone.gd")
const FIRST_NOTE := 60
const LAST_NOTE := 72
const NOTE_COUNT := LAST_NOTE - FIRST_NOTE + 1

var keys: Array[AnimatableBody3D] = []
var levers: Array[Node3D] = []
var strike_points: Array[Marker3D] = []
var linkages: Array[MeshInstance3D] = []
var linkage_ends: Array[Vector3] = []
var note_labels: Array[Label3D] = []
var air_inlet: Marker3D
var sound_origin: Marker3D
var view_target: Marker3D


func _material(color: Color, metallic: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = 0.28 if metallic > 0 else 0.8
	return material


func _tube(parent: Node3D, from: Vector3, to: Vector3, bottom: float, top: float, material: Material) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = from.distance_to(to)
	mesh.radial_segments = 24
	visual.mesh = mesh
	visual.material_override = material
	parent.add_child(visual)
	visual.position = (from + to) * 0.5
	visual.basis = Basis(Quaternion(Vector3.UP, (to - from).normalized()))
	return visual


func _anchor(parent: Node3D, title: String, location: Vector3) -> Marker3D:
	var marker := Marker3D.new()
	marker.name = title
	marker.position = location
	parent.add_child(marker)
	return marker


func _build_body(brass: Material, dark: Material) -> void:
	_tube(self, Vector3(0, 1.25, 0), Vector3(0, 5.65, 0), 0.55, 0.28, brass)
	_tube(self, Vector3(0, 1.25, 0), Vector3(0.25, 0.6, 0), 0.55, 0.52, brass)
	_tube(self, Vector3(0.25, 0.6, 0), Vector3(1.05, 0.6, 0), 0.52, 0.48, brass)
	_tube(self, Vector3(1.05, 0.6, 0), Vector3(1.4, 1.25, 0), 0.48, 0.45, brass)
	_tube(self, Vector3(1.4, 1.25, 0), Vector3(1.4, 2.7, 0), 0.45, 0.7, brass)
	_tube(self, Vector3(1.4, 2.7, 0), Vector3(1.4, 3.5, 0), 0.7, 1.1, brass)
	_tube(self, Vector3(1.4, 3.5, 0), Vector3(1.4, 3.52, 0), 0.85, 0.85, dark)
	_tube(self, Vector3(0, 5.65, 0), Vector3(-0.45, 6.0, 0), 0.28, 0.19, brass)
	_tube(self, Vector3(-0.45, 6.0, 0), Vector3(-0.9, 6.0, 0), 0.19, 0.14, dark)


func _pad_position(index: int) -> Vector3:
	return Vector3(0.05, 1.8 + index * 0.28, 0.52)


func build(receiver: Node3D, labels_visible: bool) -> void:
	air_inlet = _anchor(self, "AirInlet", Vector3(-0.9, 6.0, 0))
	sound_origin = _anchor(self, "SoundOrigin", Vector3(1.4, 3.5, 0))
	view_target = _anchor(self, "ViewTarget", Vector3(0.4, 3.4, 0))
	var brass := _material(Color(0.69, 0.42, 0.11), 0.8)
	var dark := _material(Color(0.14, 0.09, 0.045), 0.3)
	var ivory := _material(Color(0.9, 0.85, 0.68), 0.0)
	_build_body(brass, dark)
	var wood := _material(Color(0.38, 0.20, 0.08), 0.0)
	var rail := MeshInstance3D.new()
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(20, 0.25, 0.25)
	rail.mesh = rail_mesh
	rail.material_override = wood
	rail.position = Vector3(0, 6.2, 1.45)
	add_child(rail)
	for x in [-9.5, 9.5]:
		_tube(self, Vector3(x, 0.0, 1.45), Vector3(x, 6.2, 1.45), 0.12, 0.12, wood)
	for index in NOTE_COUNT:
		var note := FIRST_NOTE + index
		var pad := _pad_position(index)
		_tube(self, pad - Vector3(0, 0, 0.12), pad, 0.14, 0.14, ivory)
		var key := AnimatableBody3D.new()
		key.name = "NoteLever%d" % note
		key.sync_to_physics = false
		key.collision_layer = 0
		key.collision_mask = HailSystem.HAIL_LAYER
		key.set_meta("hail_receiver", receiver)
		key.set_meta("note", note)
		key.position = Vector3((index - (NOTE_COUNT - 1) * 0.5) * 1.5, 6.35, 2.0)
		add_child(key)
		strike_points.append(_anchor(key, "StrikePoint", Vector3(0, 0.1 + HailSystem.RADIUS - 0.01, 0)))
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(1.2, 0.2, 1.2)
		collision.shape = shape
		key.add_child(collision)
		var lever := Node3D.new()
		lever.name = "HingedLever"
		lever.position.z = -0.6
		key.add_child(lever)
		var visual := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = shape.size
		visual.mesh = mesh
		visual.material_override = wood if Mallet.note_name(note).contains("#") else ivory
		visual.position.z = 0.6
		lever.add_child(visual)
		_tube(self, key.position + Vector3(-0.5, 0, -0.6), key.position + Vector3(0.5, 0, -0.6), 0.045, 0.045, brass)
		var label := Label3D.new()
		label.text = Mallet.note_name(note)
		label.font_size = 40
		label.pixel_size = 0.006
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position = Vector3(0, 0.25, 0.65)
		label.visible = labels_visible
		key.add_child(label)
		note_labels.append(label)
		keys.append(key)
		levers.append(lever)
		linkage_ends.append(pad)
		linkages.append(_tube(self, key.position + Vector3(0, 0, 0.5), pad, 0.035, 0.035, brass))


func launch_points() -> Dictionary:
	var points := {}
	for index in strike_points.size():
		points[FIRST_NOTE + index] = strike_points[index].global_position
	return points


func playable_surfaces() -> Dictionary:
	var surfaces := {}
	for index in keys.size():
		surfaces[FIRST_NOTE + index] = keys[index]
	return surfaces


func set_hail_enabled(value: bool) -> void:
	for key in keys:
		key.collision_layer = HailSystem.RECEIVER_LAYER if value else 0


func set_note_labels_visible(value: bool) -> void:
	for label in note_labels:
		label.visible = value


func set_key_visual(value: bool, note: int) -> void:
	for index in levers.size():
		var lever := levers[index]
		lever.rotation.x = 0.25 if value and FIRST_NOTE + index == note else 0.0
		var from := keys[index].position + lever.transform * Vector3(0, 0, 1.1)
		var to := linkage_ends[index]
		var mesh: CylinderMesh = linkages[index].mesh
		linkages[index].position = (from + to) * 0.5
		linkages[index].basis = Basis(Quaternion(Vector3.UP, (to - from).normalized())) * Basis.from_scale(Vector3(1, from.distance_to(to) / mesh.height, 1))


func focus_camera(camera: Camera3D) -> void:
	var target := view_target.global_position
	var viewport_size := camera.get_viewport().get_visible_rect().size
	var aspect := viewport_size.x / viewport_size.y
	var half_fov := deg_to_rad(camera.fov) * 0.5
	var horizontal_fov := half_fov if camera.keep_aspect == Camera3D.KEEP_WIDTH else atan(tan(half_fov) * aspect)
	var distance := maxf(18.0, 11.0 / tan(horizontal_fov))
	camera.global_position = target + global_basis * Vector3(0, 0.25, 1).normalized() * distance
	camera.look_at(target, Vector3.UP)
