extends RefCounted

const POINTS := 256
const COAST_SAMPLES := 48
const CLEARANCE_SAMPLES := 8
const PRESETS := ["sequence", "coast", "beach", "orbit", "reveal"]

var positions := PackedVector3Array()
var targets := PackedVector3Array()
var duration := 0.0
var start_rotation := Quaternion.IDENTITY
var smooth_dome := false
var dome_center := Vector3.ZERO
var dome_radii := Vector3.ONE
var dome_start := Vector3.ZERO
var dome_lift := Vector3.ZERO
var dome_entry := 0.0
var dome_angle := 0.0
var dome_elevation := 0.0
var dome_distance := 1.0
var dome_preset := ""
var dome_target := Vector3.ZERO


func build(island, sea_level: float, start: Transform3D, preset: String, seconds: float, speed: float, clearance: float, use_dome: bool = false) -> String:
	if preset not in PRESETS or seconds <= 0.0 or speed <= 0.0 or clearance <= 0.0:
		return "Invalid flight settings."
	duration = seconds / speed
	start_rotation = start.basis.get_rotation_quaternion()
	smooth_dome = use_dome
	if smooth_dome:
		return _build_dome(island, sea_level, start.origin, preset, clearance)
	var image: Image = island.height_texture.get_image()
	if image == null or image.is_empty():
		return "Cannot read the island height map."
	positions.resize(POINTS + 1)
	targets.resize(POINTS + 1)
	var local_start: Vector3 = island.to_local(start.origin)
	var start_angle := atan2(local_start.z / island.length_scale, local_start.x / island.width_scale)
	var center: Vector3 = island.global_position
	for i in range(POINTS + 1):
		var t := float(i) / POINTS
		var angle := start_angle + TAU * t
		var direction := Vector2(cos(angle) * island.width_scale, sin(angle) * island.length_scale)
		var coast := _coast_radius(image, island, direction)
		var shot := _shot(preset, t)
		var local := Vector3(direction.x * coast * shot.x, 0.0, direction.y * coast * shot.x)
		var position: Vector3 = island.to_global(local)
		position.y = sea_level + shot.y * island.peak_height + clearance
		var target := center + Vector3(0.0, island.peak_height * shot.z, 0.0)
		if preset == "beach" or preset == "coast":
			var ahead := angle + 0.3
			var ahead_direction := Vector2(cos(ahead) * island.width_scale, sin(ahead) * island.length_scale)
			var ahead_coast := _coast_radius(image, island, ahead_direction)
			target = island.to_global(Vector3(ahead_direction.x * ahead_coast, 1.0, ahead_direction.y * ahead_coast))
		var entrance := smoothstep(0.0, 0.12, t)
		positions[i] = start.origin.lerp(position, entrance)
		targets[i] = target
	for i in POINTS:
		var minimum := sea_level + clearance
		for j in range(CLEARANCE_SAMPLES + 1):
			var point := positions[i].lerp(positions[i + 1], float(j) / CLEARANCE_SAMPLES)
			minimum = maxf(minimum, _ground_world(image, island, point) + clearance + 1.0)
		var first := positions[i]
		var second := positions[i + 1]
		first.y = maxf(first.y, minimum)
		second.y = maxf(second.y, minimum)
		positions[i] = first
		positions[i + 1] = second
	return ""


func pose_at(seconds: float) -> Transform3D:
	var progress := clampf(seconds / duration, 0.0, 1.0)
	var position: Vector3
	var target: Vector3
	if smooth_dome:
		position = _dome_position(progress)
		target = dome_target
	else:
		var point := progress * POINTS
		var index := mini(floori(point), POINTS - 1)
		var weight := point - index
		position = positions[index].lerp(positions[index + 1], weight)
		target = targets[index].lerp(targets[index + 1], weight)
	if position.distance_squared_to(target) < 0.0001:
		target.z -= 1.0
	var direction := (target - position).normalized()
	var up := Vector3.FORWARD if absf(direction.dot(Vector3.UP)) > 0.999 else Vector3.UP
	if smooth_dome:
		var radial := Vector2(position.x - dome_center.x, position.z - dome_center.z)
		var angle := atan2(radial.y, radial.x) if radial.length_squared() > 0.000001 else dome_angle
		var right := Vector3(sin(angle), 0.0, -cos(angle))
		if absf(right.dot(direction)) < 0.999:
			up = right.cross(direction).normalized()
	var aimed := Transform3D(Basis.IDENTITY, position).looking_at(target, up)
	var entrance := smoothstep(0.0, 0.12, progress)
	return Transform3D(Basis(start_rotation.slerp(aimed.basis.get_rotation_quaternion(), entrance)), position)


func _build_dome(island, sea_level: float, start: Vector3, preset: String, clearance: float) -> String:
	if island.mesh == null:
		return "Cannot determine the island bounds."
	var land_radius: float = minf(1.3 * sqrt(2.0), 0.88 + 0.22 * island.coastline) * island.radius
	var top: float = maxf(0.0, island.global_position.y + island.mesh.get_aabb().end.y - sea_level)
	dome_center = Vector3(island.global_position.x, sea_level + clearance, island.global_position.z)
	# The dome encloses the radial land bound and the mesh's highest point together.
	dome_radii = Vector3(
		sqrt(2.0) * land_radius * island.width_scale + clearance,
		maxf(1.0, sqrt(2.0) * top + clearance),
		sqrt(2.0) * land_radius * island.length_scale + clearance
	)
	dome_start = start
	var relative := (start - dome_center) / dome_radii
	var horizontal_squared := relative.x * relative.x + relative.z * relative.z
	var safe_y := dome_center.y + dome_radii.y * sqrt(maxf(0.0, 1.0 - horizontal_squared))
	dome_lift = start
	dome_lift.y = maxf(start.y, safe_y)
	dome_entry = 0.12 if dome_lift.y > start.y + 0.001 else 0.0
	relative = (dome_lift - dome_center) / dome_radii
	dome_distance = maxf(relative.length(), 1.0)
	dome_angle = atan2(relative.z, relative.x)
	dome_elevation = atan2(relative.y, Vector2(relative.x, relative.z).length())
	dome_preset = preset
	dome_target = Vector3(dome_center.x, sea_level + top * 0.18, dome_center.z)
	return ""


func _dome_position(progress: float) -> Vector3:
	if dome_entry > 0.0 and progress < dome_entry:
		return dome_start.lerp(dome_lift, smoothstep(0.0, dome_entry, progress))
	var t := (progress - dome_entry) / (1.0 - dome_entry)
	var transition := smoothstep(0.0, 0.15, t)
	var angle := dome_angle + TAU * smoothstep(0.0, 1.0, t)
	var elevation := lerpf(dome_elevation, _dome_shot(dome_preset, t), transition)
	var distance := lerpf(dome_distance, 1.1, transition)
	var horizontal := cos(elevation) * distance
	return dome_center + Vector3(
		dome_radii.x * horizontal * cos(angle),
		dome_radii.y * sin(elevation) * distance,
		dome_radii.z * horizontal * sin(angle)
	)


func _dome_shot(preset: String, t: float) -> float:
	match preset:
		"coast":
			return 0.17
		"beach":
			return 0.08
		"orbit":
			return 0.45
		"reveal":
			return lerpf(0.2, 1.05, smoothstep(0.0, 1.0, t))
		_:
			return 0.33 - 0.2 * cos(TAU * t)


func _shot(preset: String, t: float) -> Vector3:
	match preset:
		"coast":
			return Vector3(1.18, 0.15, 0.08)
		"beach":
			return Vector3(0.98, 0.03, 0.08)
		"orbit":
			return Vector3(1.55, 0.65, 0.25)
		"reveal":
			return Vector3(lerpf(1.7, 0.6, t), lerpf(0.25, 2.0, t), 0.15)
		_:
			var shots := [Vector3(1.55, 0.65, 0.25), Vector3(1.18, 0.15, 0.08), Vector3(0.98, 0.03, 0.08), Vector3(0.7, 1.7, 0.15), Vector3(1.55, 0.65, 0.25)]
			var phase := minf(t * 4.0, 3.999999)
			var index := floori(phase)
			return shots[index].lerp(shots[index + 1], smoothstep(0.0, 1.0, phase - index))


func _coast_radius(image: Image, island, direction: Vector2) -> float:
	for i in range(COAST_SAMPLES + 1):
		var radius: float = island.radius * lerpf(1.3, 0.0, float(i) / COAST_SAMPLES)
		if _height(image, island, Vector2(direction.x * radius, direction.y * radius)) >= 0.0:
			var inner := radius
			var outer: float = minf(island.radius * 1.3, radius + island.radius * 1.3 / COAST_SAMPLES)
			for j in 8:
				var middle := (inner + outer) * 0.5
				if _height(image, island, direction * middle) >= 0.0:
					inner = middle
				else:
					outer = middle
			return inner
	return island.radius * 0.5


func _height(image: Image, island, local: Vector2) -> float:
	var uv: Vector2 = local / (island.terrain_extent * 2.0) + Vector2(0.5, 0.5)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return -island.EDGE_DEPTH
	var x := uv.x * (image.get_width() - 1)
	var z := uv.y * (image.get_height() - 1)
	var x0 := floori(x)
	var z0 := floori(z)
	var x1 := mini(x0 + 1, image.get_width() - 1)
	var z1 := mini(z0 + 1, image.get_height() - 1)
	return lerpf(
		lerpf(image.get_pixel(x0, z0).r, image.get_pixel(x1, z0).r, x - x0),
		lerpf(image.get_pixel(x0, z1).r, image.get_pixel(x1, z1).r, x - x0),
		z - z0
	)


func _ground_world(image: Image, island, world: Vector3) -> float:
	var local: Vector3 = island.to_local(world)
	return island.to_global(Vector3(local.x, _height(image, island, Vector2(local.x, local.z)), local.z)).y
