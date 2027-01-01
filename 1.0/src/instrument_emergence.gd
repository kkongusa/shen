extends Node

signal started(action: String)
signal finished(action: String, completed: bool, message: String)

const STATES := ["unmanaged", "submerged", "rising", "lowering", "surface", "stopped"]
const RANGES := {
	"duration": [0.2, 60.0], "motion_duration": [0.2, 60.0], "clearance": [0.5, 30.0], "submerged_margin": [0.5, 10.0],
	"droplet_amount": [0.0, 200.0],
	"surface_y": [-1000000.0, 1000000.0], "from_y": [-1000000.0, 1000000.0],
	"to_y": [-1000000.0, 1000000.0], "elapsed": [0.0, 60.0],
	"effects_time": [0.0, 86400.0], "activity": [0.0, 1.0],
}
const DROPLETS := 96

@onready var receiver: Node3D = get_parent()
@onready var app = receiver.get_parent()

var state := "unmanaged"
var duration := 4.0
var motion_duration := 4.0
var clearance := 4.0
var submerged_margin := 1.0
var droplet_amount := 100.0
var surface_y := 0.0
var from_y := 0.0
var to_y := 0.0
var elapsed := 0.0
var effects_time := 0.0
var activity := 0.0
var ripple_clock := 0.0
var bounds := AABB()
var droplets: MultiMeshInstance3D
var operation_active := false
var measured_geometry: Array = []
var surface_triangles: Array[PackedVector3Array] = []
var surface_bounds: Array[AABB] = []
var shedding_edges := PackedVector3Array()
var shedding_lengths := PackedFloat32Array()
var waterline_edges := PackedVector3Array()
var waterline_lengths := PackedFloat32Array()
var waterline_transform := Transform3D.IDENTITY
var waterline_height := INF


func is_active() -> bool:
	return state in ["rising", "lowering"]


func is_playable() -> bool:
	return state in ["unmanaged", "surface"]


func accepts_hail() -> bool:
	return state != "submerged"


func is_at_surface_target() -> bool:
	return state == "surface" and is_equal_approx(receiver.global_position.y, _surface_height())


func is_at_submerged_target() -> bool:
	return state == "submerged" and is_equal_approx(receiver.global_position.y, _submerged_height())


func _guard() -> String:
	if app.ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview before ocean emergence."
	for key in ["duration", "clearance", "submerged_margin", "droplet_amount"]:
		var value: float = get(key)
		if not is_finite(value) or value < RANGES[key][0] or value > RANGES[key][1]:
			return "Invalid ocean emergence " + key
	if not receiver.enabled:
		return "Enable the instrument before ocean emergence."
	if app.get_node("Hail").preview_paused:
		return "Resume the preview before ocean emergence."
	if app.get_node("Hail").replaying or app.get_node("OfflineExport").active:
		return "Ocean emergence cannot be changed during offline replay or rendering."
	if is_active():
		return "This instrument is already moving. Cancel its emergence first."
	return ""


func _measure() -> void:
	var first := true
	var geometry: Array = []
	for mesh in receiver.find_children("*", "MeshInstance3D", true, false):
		var transform: Transform3D = mesh.transform
		var ancestor: Node3D = mesh.get_parent()
		while ancestor != receiver:
			transform = ancestor.transform * transform
			ancestor = ancestor.get_parent()
		var local: AABB = transform * mesh.get_aabb()
		bounds = local if first else bounds.merge(local)
		first = false
		geometry.append([mesh.mesh, transform, mesh.get_aabb()])
	bounds = bounds.grow(0.3)
	if geometry != measured_geometry:
		measured_geometry = geometry
		_cache_geometry()


func _cache_geometry() -> void:
	surface_triangles.clear()
	surface_bounds.clear()
	shedding_edges.clear()
	shedding_lengths.clear()
	for item in measured_geometry:
		var faces: PackedVector3Array = item[0].get_faces()
		var transform: Transform3D = item[1]
		var edges := {}
		var triangles := PackedVector3Array()
		for index in range(0, faces.size(), 3):
			var triangle := PackedVector3Array([transform * faces[index], transform * faces[index + 1], transform * faces[index + 2]])
			triangles.append_array(triangle)
			var normal := (triangle[1] - triangle[0]).cross(triangle[2] - triangle[0]).normalized()
			for side in 3:
				var a := triangle[side]
				var b := triangle[(side + 1) % 3]
				var key := [a, b] if a < b else [b, a]
				if edges.has(key):
					# Ignore triangulation diagonals inside a flat mesh face.
					edges[key].shared = true
					edges[key].crease = edges[key].crease or absf(normal.dot(edges[key].normal)) < 0.9999
				else:
					edges[key] = {"normal": normal, "shared": false, "crease": false}
		for edge in edges:
			if not edges[edge].shared or edges[edge].crease:
				_append_segment(shedding_edges, shedding_lengths, edge[0], edge[1])
		surface_triangles.append(triangles)
		surface_bounds.append(transform * item[2])
	waterline_height = INF


func _append_segment(points: PackedVector3Array, lengths: PackedFloat32Array, a: Vector3, b: Vector3) -> void:
	var length := a.distance_to(b)
	if length <= 0.00001:
		return
	points.append(a)
	points.append(b)
	lengths.append(length + (lengths[-1] if not lengths.is_empty() else 0.0))


func _update_waterline() -> void:
	var height: float = app.get_node("Ocean/Water").global_position.y
	if waterline_transform == receiver.global_transform and waterline_height == height:
		return
	waterline_transform = receiver.global_transform
	waterline_height = height
	waterline_edges.clear()
	waterline_lengths.clear()
	var vertical := receiver.global_basis.transposed() * Vector3.UP
	var level := height - receiver.global_position.y
	for part in surface_triangles.size():
		var box := surface_bounds[part]
		if absf(vertical.dot(box.get_center()) - level) > vertical.abs().dot(box.size * 0.5):
			continue
		var triangles := surface_triangles[part]
		for index in range(0, triangles.size(), 3):
			var intersections := PackedVector3Array()
			for side in 3:
				var a := triangles[index + side]
				var b := triangles[index + (side + 1) % 3]
				var da := vertical.dot(a) - level
				var db := vertical.dot(b) - level
				if (da < 0.0) != (db < 0.0):
					intersections.append(a.lerp(b, da / (da - db)))
			if intersections.size() == 2:
				_append_segment(waterline_edges, waterline_lengths, intersections[0], intersections[1])


func _sample_segment(points: PackedVector3Array, lengths: PackedFloat32Array, index: int) -> Vector3:
	var distance := fmod(float(index) * 0.61803398875, 1.0) * lengths[-1]
	var segment := mini(lengths.bsearch(distance), lengths.size() - 1)
	var start := lengths[segment - 1] if segment > 0 else 0.0
	var weight := (distance - start) / (lengths[segment] - start)
	return points[segment * 2].lerp(points[segment * 2 + 1], weight)


func _offset_bounds() -> AABB:
	return Transform3D(receiver.global_basis, Vector3.ZERO) * bounds


func _surface_height() -> float:
	var lowest := INF
	for point in receiver.launch_points().values():
		lowest = minf(lowest, point.y - receiver.global_position.y)
	return app.get_node("Ocean/Water").global_position.y + clearance - lowest


func _submerged_height() -> float:
	return app.get_node("Ocean/Water").global_position.y - submerged_margin - _offset_bounds().end.y


func prepare_submerged(playing_height: float = INF) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	_measure()
	surface_y = _surface_height() if playing_height == INF else playing_height
	receiver.global_position.y = _submerged_height()
	state = "submerged"
	activity = 0.0
	effects_time = 0.0
	receiver.refresh_hail_collisions()
	_update_effects()
	app.get_node("Instruments").changed.emit()
	if playing_height != INF:
		started.emit("submerged")
	return ""


func rise(seconds: float = -1.0, playing_height: float = INF) -> String:
	return _start("rising", seconds, playing_height)


func lower(seconds: float = -1.0, playing_height: float = INF) -> String:
	return _start("lowering", seconds, playing_height)


func _start(action: String, seconds: float, playing_height: float = INF) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var chosen := duration if seconds == -1.0 else seconds
	if not (is_finite(chosen) and chosen >= 0.2 and chosen <= 60.0):
		return "Emergence duration must be between 0.2 and 60 seconds."
	_measure()
	if action == "rising" and playing_height == INF and is_at_surface_target():
		return "The instrument is already at its configured surface clearance."
	if action == "lowering" and is_at_submerged_target():
		return "The instrument is already at its configured submerged depth."
	if state == "unmanaged" and action == "rising":
		error = prepare_submerged()
		if not error.is_empty():
			return error
	surface_y = _surface_height() if playing_height == INF else playing_height
	motion_duration = chosen
	from_y = receiver.global_position.y
	to_y = surface_y if action == "rising" else _submerged_height()
	elapsed = 0.0
	ripple_clock = 0.0
	state = action
	operation_active = true
	if receiver.glow != null:
		receiver.glow.refresh()
	receiver.refresh_hail_collisions()
	app.get_node("Instruments").changed.emit()
	started.emit(action)
	return ""


func cancel(reason: String = "Ocean emergence cancelled.") -> void:
	if not operation_active:
		return
	var action := state
	operation_active = false
	state = "stopped"
	activity = 0.0
	receiver.refresh_hail_collisions()
	_update_effects()
	if app.is_inside_tree() and not app.is_queued_for_deletion() and app.has_node("Instruments"):
		app.get_node("Instruments").changed.emit()
	finished.emit(action, false, reason)


func reset(reason: String) -> void:
	cancel(reason)
	state = "unmanaged"
	activity = 0.0
	receiver.refresh_hail_collisions()
	_update_effects()


func _physics_process(delta: float) -> void:
	if app.get_node("Hail").preview_paused or app.get_node("Hail").replaying:
		return
	if not receiver.enabled:
		return
	if not is_active() and activity <= 0.0:
		return
	effects_time = fmod(effects_time + delta, 86400.0)
	if is_active():
		elapsed = minf(elapsed + delta, motion_duration)
		var weight := elapsed / motion_duration
		receiver.global_position.y = lerpf(from_y, to_y, weight * weight * (3.0 - 2.0 * weight))
		_update_waterline()
		var crossing := not waterline_lengths.is_empty()
		activity = move_toward(activity, 1.0 if crossing else 0.0, delta * 1.5)
		ripple_clock -= delta
		if crossing and ripple_clock <= 0.0:
			ripple_clock = 0.3
			var error := _splash()
			if error == app.get_node("Ripples").RippleSim.CAPACITY_ERROR:
				app.status.text = "Emergence continues. " + error
			elif not error.is_empty():
				cancel("Emergence water effects failed: " + error)
				app.status.text = "Emergence water effects failed: " + error
				return
		if elapsed >= motion_duration:
			var action := state
			operation_active = false
			state = "surface" if action == "rising" else "submerged"
			receiver.refresh_hail_collisions()
			app.get_node("Instruments").changed.emit()
			finished.emit(action, true, "")
	else:
		activity = move_toward(activity, 0.0, delta * 0.5)
	_update_effects()


func _edge(index: int) -> Vector3:
	return _sample_segment(shedding_edges, shedding_lengths, index)


func _splash() -> String:
	for index in 4:
		var point := receiver.to_global(_sample_segment(waterline_edges, waterline_lengths, index + int(effects_time * 4)))
		var error: String = app.get_node("Ripples").hail_impact(Vector2(point.x, point.z), 0.12, 0.65)
		if not error.is_empty():
			return error
	return ""


func _build_effects() -> void:
	droplets = MultiMeshInstance3D.new()
	droplets.name = "EmergenceWater"
	receiver.add_child(droplets)
	droplets.top_level = true
	droplets.global_transform = Transform3D.IDENTITY
	var mesh := SphereMesh.new()
	mesh.radius = 0.018
	mesh.height = 0.1
	mesh.radial_segments = 8
	mesh.rings = 4
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.55, 0.82, 0.92, 0.4)
	material.roughness = 0.1
	mesh.material = material
	droplets.multimesh = MultiMesh.new()
	droplets.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	droplets.multimesh.mesh = mesh
	droplets.multimesh.instance_count = ceili(DROPLETS * RANGES.droplet_amount[1] / 100.0)
	droplets.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _update_effects() -> void:
	if receiver.glow != null:
		receiver.glow.refresh()
	var count := roundi(DROPLETS * droplet_amount / 100.0)
	if droplets != null:
		droplets.multimesh.visible_instance_count = count
	if activity <= 0.0 or count == 0:
		if droplets != null:
			droplets.visible = false
		return
	if droplets == null:
		_build_effects()
		droplets.multimesh.visible_instance_count = count
	droplets.visible = receiver.enabled
	_update_waterline()
	for index in count:
		var age := fmod(effects_time + index * 0.137, 1.2)
		var point: Vector3
		if index % 3 == 0:
			if waterline_lengths.is_empty():
				droplets.multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
				continue
			point = receiver.to_global(_sample_segment(waterline_edges, waterline_lengths, index))
			point.y += 3.0 * age - 4.9 * age * age
		else:
			point = receiver.to_global(_edge(index))
			point.y -= 4.9 * age * age
		var spread := Vector3(sin(index * 2.4), 0, cos(index * 2.4)) * age * 0.7
		var scale := Vector3(1, 2.0, 1) * activity * (1.0 - age / 1.2)
		if point.y < waterline_height:
			scale = Vector3.ZERO
		droplets.multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY.scaled(scale), point + spread))


func settings_snapshot() -> Dictionary:
	return {"state": state, "duration": duration, "motion_duration": motion_duration, "clearance": clearance,
		"submerged_margin": submerged_margin, "droplet_amount": droplet_amount, "surface_y": surface_y,
		"from_y": from_y, "to_y": to_y, "elapsed": elapsed,
		"effects_time": effects_time, "activity": activity}


static func validate_settings(data: Variant) -> String:
	if not data is Dictionary or data.get("state") not in STATES:
		return "Invalid ocean emergence state."
	var defaults := {"droplet_amount": 100.0, "motion_duration": data.get("duration")}
	for key in RANGES:
		var value: Variant = data.get(key, defaults.get(key))
		if not (value is float or value is int) or not is_finite(float(value)) or value < RANGES[key][0] or value > RANGES[key][1]:
			return "Invalid ocean emergence " + key
	if data.state in ["rising", "lowering"] and data.elapsed > data.get("motion_duration", data.duration):
		return "Invalid ocean emergence progress."
	return ""


func restore_settings(data: Dictionary, replay: bool) -> void:
	cancel("Ocean emergence replaced by saved settings.")
	var defaults := {"state": "unmanaged", "duration": 4.0, "motion_duration": data.get("duration", 4.0), "clearance": 4.0,
		"submerged_margin": 1.0, "droplet_amount": 100.0, "surface_y": 0.0, "from_y": 0.0, "to_y": 0.0,
		"elapsed": 0.0, "effects_time": 0.0, "activity": 0.0}
	for key in defaults:
		set(key, data.get(key, defaults[key]))
	if is_active() and not replay:
		state = "stopped"
	if state != "unmanaged":
		_measure()
	# The saved depth goes stale when an instrument's model changes size.
	if state == "submerged" and not replay:
		receiver.global_position.y = _submerged_height()
	receiver.refresh_hail_collisions()
	_update_effects()


func _exit_tree() -> void:
	cancel("Instrument removed.")
