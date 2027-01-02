extends "res://saxophone_model.gd"

const DISPLAY_SCALE := 1.2
const RADIAL_SEGMENTS := 48
const BOW_RADIUS := 0.42
const BOW_HEIGHT := 1.3
const BELL_STEPS := 32

var brass_texture: NoiseTexture2D


func _material(color: Color, metallic: float) -> StandardMaterial3D:
	var material := super._material(color, metallic)
	if metallic > 0.5:
		if brass_texture == null:
			var noise := FastNoiseLite.new()
			noise.seed = 731
			noise.frequency = 0.08
			brass_texture = NoiseTexture2D.new()
			brass_texture.width = 256
			brass_texture.height = 256
			brass_texture.seamless = true
			brass_texture.noise = noise
		material.albedo_color = Color(0.76, 0.54, 0.24)
		material.metallic = 0.95
		material.roughness = 0.32
		material.roughness_texture = brass_texture
		material.clearcoat_enabled = true
		material.clearcoat = 0.45
		material.clearcoat_roughness = 0.16
	return material


func _body_radius(y: float) -> float:
	return lerpf(0.36, 0.28, clampf((y - BOW_HEIGHT) / (5.4 - BOW_HEIGHT), 0.0, 1.0))


func _bell_center(t: float) -> Vector3:
	# The mouthpiece/player is on -X; curve the bell toward +X.
	return Vector3(2.0 * BOW_RADIUS + 0.56 * t * t, lerpf(BOW_HEIGHT, 3.5, t), 0)


func _bell_radius(t: float) -> float:
	return 0.30 + 0.52 * pow(t, 2.4)


func _bell_basis(t: float) -> Basis:
	var step := 1.0 / BELL_STEPS
	var tangent := (_bell_center(minf(1.0, t + step)) - _bell_center(maxf(0.0, t - step))).normalized()
	return Basis(Quaternion(Vector3.UP, tangent))


func _pad_position(index: int) -> Vector3:
	var y := 1.8 + index * 0.28
	var radius := _body_radius(y)
	return Vector3(0.05, y, sqrt(radius * radius - 0.05 * 0.05) + 0.16)


func _quad(indices: PackedInt32Array, a: int, b: int, c: int, d: int, reverse: bool = false) -> void:
	if reverse:
		indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	else:
		indices.append_array(PackedInt32Array([a, b, c, b, d, c]))


func _shell(title: String, centers: PackedVector3Array, radii: PackedFloat32Array, thickness: float, material: Material) -> MeshInstance3D:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var stride := RADIAL_SEGMENTS + 1
	var layer_size := centers.size() * stride
	# Duplicate the UV seam, but share its exact position and smooth normal.
	for layer in 2:
		for ring in centers.size():
			var before := maxi(0, ring - 1)
			var after := mini(centers.size() - 1, ring + 1)
			var tangent := (centers[after] - centers[before]).normalized()
			var side := Vector3(tangent.y, -tangent.x, 0)
			var radius := radii[ring] - layer * thickness
			for segment in stride:
				var angle := TAU * (segment % RADIAL_SEGMENTS) / RADIAL_SEGMENTS
				var radial := side * cos(angle) + Vector3.BACK * sin(angle)
				vertices.append(centers[ring] + radial * radius)
				normals.append(Vector3.ZERO)
				uvs.append(Vector2(float(segment) / RADIAL_SEGMENTS, float(ring) / (centers.size() - 1)))
		for ring in centers.size():
			var before := maxi(0, ring - 1)
			var after := mini(centers.size() - 1, ring + 1)
			var tangent := (centers[after] - centers[before]).normalized()
			var side := Vector3(tangent.y, -tangent.x, 0)
			for segment in stride:
				var angle := TAU * (segment % RADIAL_SEGMENTS) / RADIAL_SEGMENTS
				var around := -side * sin(angle) + Vector3.BACK * cos(angle)
				var along := vertices[layer * layer_size + after * stride + segment] - vertices[layer * layer_size + before * stride + segment]
				normals[layer * layer_size + ring * stride + segment] = along.cross(around).normalized() * (1.0 if layer == 0 else -1.0)
				if ring < centers.size() - 1 and segment < RADIAL_SEGMENTS:
					var a := layer * layer_size + ring * stride + segment
					_quad(indices, a, a + 1, a + stride, a + stride + 1, layer == 1)
	# Annular end faces join the inner and outer walls without filling the bore.
	for ring in [0, centers.size() - 1]:
		var offset := vertices.size()
		var tangent := (centers[1] - centers[0]).normalized() if ring == 0 else (centers[-1] - centers[-2]).normalized()
		for layer in 2:
			for segment in stride:
				vertices.append(vertices[layer * layer_size + ring * stride + segment])
				normals.append(tangent * (-1.0 if ring == 0 else 1.0))
				uvs.append(Vector2(float(segment) / RADIAL_SEGMENTS, float(layer)))
		for segment in RADIAL_SEGMENTS:
			var a := offset + segment
			_quad(indices, a, a + 1, a + stride, a + stride + 1, ring == 0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var visual := MeshInstance3D.new()
	visual.name = title
	visual.mesh = mesh
	visual.material_override = material
	add_child(visual)
	return visual


func _build_body(brass: Material, dark: Material) -> void:
	var centers := PackedVector3Array()
	var radii := PackedFloat32Array()
	for index in range(25):
		var t := float(index) / 24.0
		centers.append(Vector3(-0.65, 6, 0).bezier_interpolate(Vector3(-0.25, 6, 0), Vector3(0, 5.8, 0), Vector3(0, 5.4, 0), t))
		radii.append(lerpf(0.19, 0.28, smoothstep(0.0, 1.0, t)))
	for index in range(1, 41):
		var y := lerpf(5.4, BOW_HEIGHT, float(index) / 40.0)
		centers.append(Vector3(0, y, 0))
		radii.append(_body_radius(y))
	for index in range(1, 49):
		var t := float(index) / 48.0
		var angle := PI + PI * t
		centers.append(Vector3(BOW_RADIUS + BOW_RADIUS * cos(angle), BOW_HEIGHT + BOW_RADIUS * sin(angle), 0))
		radii.append(lerpf(0.36, 0.30, smoothstep(0.0, 1.0, t)))
	for index in range(1, BELL_STEPS + 1):
		var t := float(index) / BELL_STEPS
		centers.append(_bell_center(t))
		radii.append(_bell_radius(t))
	_shell("ContinuousBrassBody", centers, radii, 0.045, brass)
	_tube(self, Vector3(-0.94, 6, 0), Vector3(-0.65, 6, 0), 0.14, 0.19, dark).name = "Mouthpiece"


func _ring(title: String, at: Vector3, radius: float, thickness: float, material: Material) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = title
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius - thickness
	mesh.outer_radius = radius + thickness
	mesh.rings = 48
	mesh.ring_segments = 12
	visual.mesh = mesh
	visual.material_override = material
	visual.position = at
	add_child(visual)
	return visual


func build(receiver: Node3D, labels_visible: bool) -> void:
	super.build(receiver, labels_visible)
	scale = Vector3.ONE * DISPLAY_SCALE
	# Hail radius is in world metres, unlike the enlarged playing surfaces.
	for point in strike_points:
		point.position.y = 0.1 + (HailSystem.RADIUS - 0.01) / DISPLAY_SCALE
	var brass := _material(Color(0.74, 0.49, 0.17), 0.88)
	var pearl := _material(Color(0.95, 0.91, 0.78), 0.0)
	_ring("RolledBellRim", _bell_center(1.0), _bell_radius(1.0) - 0.022, 0.033, brass).basis = _bell_basis(1.0)
	_ring("BellThroatBand", _bell_center(0.625), _bell_radius(0.625), 0.025, brass).basis = _bell_basis(0.625)
	_ring("BodyBraceBand", Vector3(0, 1.4, 0), _body_radius(1.4), 0.02, brass)
	var brace_t := (1.5 - BOW_HEIGHT) / (3.5 - BOW_HEIGHT)
	_tube(self, Vector3(_body_radius(1.5) * 0.9, 1.5, 0),
		_bell_center(brace_t) - Vector3(_bell_radius(brace_t) * 0.9, 0, 0), 0.035, 0.035, brass).name = "BellBrace"
	_ring("NeckSocket", Vector3(0, 5.35, 0), 0.285, 0.025, brass)
	_ring("MouthpieceLigature", Vector3(-0.65, 6, 0), 0.195, 0.025, brass).rotation.z = PI / 2.0
	_tube(self, Vector3(0.31, 1.7, 0.5), Vector3(0.31, 5.3, 0.5), 0.035, 0.035, brass).name = "KeyMechanismRod"
	for index in NOTE_COUNT:
		var pad := _pad_position(index)
		_tube(self, pad - Vector3(0, 0, 0.17), pad - Vector3(0, 0, 0.1), 0.115, 0.115, brass).name = "ToneHole%d" % (FIRST_NOTE + index)
		_tube(self, pad - Vector3(0, 0, 0.02), pad + Vector3(0, 0, 0.02), 0.14, 0.14, brass).name = "KeyCup%d" % (FIRST_NOTE + index)
		var cup := _ring("PadCup%d" % (FIRST_NOTE + index), pad + Vector3(0, 0, 0.02), 0.14, 0.02, brass)
		cup.rotation.x = PI / 2.0
		_tube(self, Vector3(0.31, pad.y, 0.5), pad + Vector3(0, 0, 0.02), 0.026, 0.026, brass)
		_tube(self, Vector3(0.31, pad.y - 0.045, 0.5), Vector3(0.31, pad.y + 0.045, 0.5), 0.065, 0.065, brass)
		_tube(self, Vector3(0.31, pad.y, 0.5), Vector3(0.2, pad.y, sqrt(pow(_body_radius(pad.y), 2.0) - 0.2 * 0.2)), 0.035, 0.035, brass)
		_tube(self, pad + Vector3(0, 0, 0.04), pad + Vector3(0, 0, 0.07), 0.08, 0.08, pearl)
	for index in 3:
		var y := 3.2 + index * 0.36
		var z := sqrt(pow(_body_radius(y), 2.0) - 0.2 * 0.2)
		_tube(self, Vector3(-0.2, y, z), Vector3(-0.2, y, z + 0.13), 0.06, 0.06, brass)
		_tube(self, Vector3(-0.2, y, z + 0.13), Vector3(-0.2, y, z + 0.17), 0.1, 0.1, pearl)
	var guard_centers := PackedVector3Array()
	var guard_radii := PackedFloat32Array()
	for index in range(33):
		var angle := PI + PI * index / 32.0
		guard_centers.append(Vector3(BOW_RADIUS + (BOW_RADIUS + 0.04) * cos(angle),
			BOW_HEIGHT + (BOW_RADIUS + 0.04) * sin(angle), 0.4))
		guard_radii.append(0.03)
	_shell("LowerBowGuard", guard_centers, guard_radii, 0.01, brass)
	for x in [-0.04, 2.0 * BOW_RADIUS + 0.04]:
		_tube(self, Vector3(x, BOW_HEIGHT, 0.4), Vector3(x, BOW_HEIGHT, 0.25), 0.035, 0.035, brass)
