extends RefCounted
## Accumulates drum hardware geometry and emits one mesh per parent and material.
## Surfaces of revolution use (radius, height) profiles; a segment faces (dy, -dr).

var batches: Dictionary = {}


func _batch(parent: Node3D, material: Material) -> Dictionary:
	var key := [parent, material]
	if not batches.has(key):
		batches[key] = {"vertices": PackedVector3Array(), "normals": PackedVector3Array(), "uvs": PackedVector2Array(), "indices": PackedInt32Array()}
	return batches[key]


func _append(parent: Node3D, material: Material, vertices: PackedVector3Array, normals: PackedVector3Array, uvs: PackedVector2Array, indices: PackedInt32Array, at: Transform3D) -> void:
	var batch := _batch(parent, material)
	var offset: int = batch.vertices.size()
	for i in vertices.size():
		batch.vertices.append(at * vertices[i])
		batch.normals.append((at.basis * normals[i]).normalized())
		batch.uvs.append(uvs[i])
	for index in indices:
		batch.indices.append(offset + index)


func lathe(parent: Node3D, material: Material, profile: Array, at := Transform3D.IDENTITY, smooth := false, segments := 48) -> void:
	var faces: Array[Vector2] = []
	for i in profile.size() - 1:
		var step: Vector2 = profile[i + 1] - profile[i]
		faces.append(Vector2(step.y, -step.x).normalized())
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var widest := 0.0
	for point in profile:
		widest = maxf(widest, point.x)
	for i in faces.size():
		var start := vertices.size()
		for end in 2:
			var point: Vector2 = profile[i + end]
			var normal := faces[i]
			var neighbor := i - 1 if end == 0 else i + 1
			if smooth and neighbor >= 0 and neighbor < faces.size():
				normal = (normal + faces[neighbor]).normalized()
			for s in segments + 1:
				var angle := TAU * s / segments
				vertices.append(Vector3(cos(angle) * point.x, point.y, sin(angle) * point.x))
				normals.append(Vector3(cos(angle) * normal.x, normal.y, sin(angle) * normal.x))
				# Cymbal grooves follow the radius; wraps follow arc length and height.
				uvs.append(Vector2(angle * widest, point.y) if absf(faces[i].x) > 0.7 else Vector2(float(s) / segments, point.x / widest))
		for s in segments:
			var a := start + s
			var c := a + segments + 2
			indices.append_array(PackedInt32Array([a, a + 1, c, a, c, c - 1]))
	_append(parent, material, vertices, normals, uvs, indices, at)


## A closed rectangular ring, such as a drum hoop.
func ring(parent: Node3D, material: Material, inner: float, outer: float, bottom: float, top: float, at := Transform3D.IDENTITY) -> void:
	lathe(parent, material, [Vector2(inner, bottom), Vector2(outer, bottom), Vector2(outer, top), Vector2(inner, top), Vector2(inner, bottom)], at)


## A flat disc facing up, or down when flipped.
func disc(parent: Node3D, material: Material, radius: float, height: float, at := Transform3D.IDENTITY, down := false) -> void:
	var profile := [Vector2(radius, height), Vector2(0, height)]
	if down:
		profile.reverse()
	lathe(parent, material, profile, at)


func _primitive(parent: Node3D, material: Material, mesh: PrimitiveMesh, at: Transform3D) -> void:
	var arrays := mesh.get_mesh_arrays()
	_append(parent, material, arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_NORMAL], arrays[Mesh.ARRAY_TEX_UV], arrays[Mesh.ARRAY_INDEX], at)


func tube(parent: Node3D, material: Material, from: Vector3, to: Vector3, radius: float) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = from.distance_to(to)
	mesh.radial_segments = 10
	mesh.rings = 0
	var basis := Basis(Quaternion(Vector3.UP, (to - from).normalized()))
	_primitive(parent, material, mesh, Transform3D(basis, (from + to) * 0.5))


func box(parent: Node3D, material: Material, size: Vector3, at: Transform3D) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_primitive(parent, material, mesh, at)


func ball(parent: Node3D, material: Material, radius: float, center: Vector3) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	_primitive(parent, material, mesh, Transform3D(Basis(), center))


func commit() -> void:
	for key in batches:
		var batch: Dictionary = batches[key]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = batch.vertices
		arrays[Mesh.ARRAY_NORMAL] = batch.normals
		arrays[Mesh.ARRAY_TEX_UV] = batch.uvs
		arrays[Mesh.ARRAY_INDEX] = batch.indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = key[1]
		key[0].add_child(instance)
	batches.clear()
