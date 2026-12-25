extends RefCounted


static func _vertex(builder: SurfaceTool, point: Vector2, height: float) -> void:
	builder.set_uv(Vector2(point.x, point.y))
	builder.add_vertex(Vector3(point.x, height, point.y))


static func _extrude(outline: PackedVector2Array, bottom: float, top: float, tip_rise: float = 0.0) -> ArrayMesh:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	builder.set_smooth_group(-1)
	var triangles := Geometry2D.triangulate_polygon(outline)
	for index in range(0, triangles.size(), 3):
		for corner in [0, 1, 2]:
			var point := outline[triangles[index + corner]]
			_vertex(builder, point, top + tip_rise * clampf((point.y + 0.7) / 1.4, 0.0, 1.0))
		for corner in [2, 1, 0]:
			_vertex(builder, outline[triangles[index + corner]], bottom)
	for index in outline.size():
		var a := outline[index]
		var b := outline[(index + 1) % outline.size()]
		var top_a := top + tip_rise * clampf((a.y + 0.7) / 1.4, 0.0, 1.0)
		var top_b := top + tip_rise * clampf((b.y + 0.7) / 1.4, 0.0, 1.0)
		_vertex(builder, a, bottom)
		_vertex(builder, b, bottom)
		_vertex(builder, b, top_b)
		_vertex(builder, a, bottom)
		_vertex(builder, b, top_b)
		_vertex(builder, a, top_a)
	builder.generate_normals()
	return builder.commit()


static func _rounded_front(outline: PackedVector2Array, half_width: float, front: float, radius: float) -> void:
	for index in range(7):
		var angle := PI * 0.5 * float(index) / 6.0
		outline.append(Vector2(half_width - radius + radius * cos(angle), front - radius + radius * sin(angle)))
	for index in range(1, 7):
		var angle := PI * 0.5 + PI * 0.5 * float(index) / 6.0
		outline.append(Vector2(-half_width + radius + radius * cos(angle), front - radius + radius * sin(angle)))


static func white_key(left_notch: bool, right_notch: bool) -> ArrayMesh:
	var half_width := 0.113
	var outline := PackedVector2Array([
		Vector2(-0.05 if left_notch else -half_width, -1.0),
		Vector2(0.05 if right_notch else half_width, -1.0),
	])
	if right_notch:
		outline.append_array(PackedVector2Array([Vector2(0.05, 0.62), Vector2(half_width, 0.62)]))
	_rounded_front(outline, half_width, 1.0, 0.018)
	if left_notch:
		outline.append_array(PackedVector2Array([Vector2(-half_width, 0.62), Vector2(-0.05, 0.62)]))
	return _extrude(outline, -0.05, 0.05)


static func black_key() -> ArrayMesh:
	var outline := PackedVector2Array([Vector2(-0.065, -0.65), Vector2(0.065, -0.65)])
	_rounded_front(outline, 0.055, 0.65, 0.018)
	return _extrude(outline, -0.05, 0.05, -0.015)


static func pedal() -> ArrayMesh:
	var stations := [
		Vector3(-0.7, 0.055, -0.005), Vector3(-0.5, 0.055, 0.0),
		Vector3(-0.3, 0.065, 0.01), Vector3(-0.1, 0.075, 0.02),
		Vector3(0.1, 0.09, 0.035), Vector3(0.3, 0.11, 0.05),
		Vector3(0.45, 0.115, 0.06), Vector3(0.55, 0.105, 0.065),
		Vector3(0.63, 0.08, 0.065), Vector3(0.68, 0.045, 0.06),
		Vector3(0.7, 0.01, 0.055),
	]
	var segments := 16
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	builder.set_smooth_group(0)
	for index in range(stations.size() - 1):
		for segment in segments:
			var a := TAU * float(segment) / segments
			var b := TAU * float(segment + 1) / segments
			for vertex in [[index, a], [index + 1, a], [index + 1, b],
					[index, a], [index + 1, b], [index, b]]:
				var station: Vector3 = stations[vertex[0]]
				var angle: float = vertex[1]
				builder.set_uv(Vector2(angle / TAU, float(vertex[0]) / (stations.size() - 1)))
				builder.add_vertex(Vector3(station.y * cos(angle), station.z + 0.045 * sin(angle), station.x))
	builder.set_smooth_group(-1)
	for end in [0, stations.size() - 1]:
		var station: Vector3 = stations[end]
		for segment in segments:
			var a := TAU * float(segment) / segments
			var b := TAU * float(segment + 1) / segments
			var angles := [a, b] if end == 0 else [b, a]
			builder.add_vertex(Vector3(0, station.z, station.x))
			for angle in angles:
				builder.add_vertex(Vector3(station.y * cos(angle), station.z + 0.045 * sin(angle), station.x))
	builder.generate_normals()
	return builder.commit()
