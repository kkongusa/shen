extends RefCounted

const EpicPath = preload("res://epic_flight_path.gd")
const MAX_TURN_SPEED := PI / 4.0
const ORBIT_SEGMENTS := 12

var camera: Camera3D
var poses: Array[Transform3D] = []
var speed := 12.0
var current := 0
var next := 1
var direction := 1
var returning := false
var finished := false
var started := false
var travelling := false
var elapsed := 0.0
var duration := 0.0
var from := Transform3D.IDENTITY
var saved_processing := {}
var orbit_first := -1
var orbit_last := -1
var orbit_center := Vector3.ZERO
var orbit_radius := 0.0


func prepare(scene: Node, conductor: Node, order: Array, settings: Dictionary, canopy: Dictionary) -> String:
	camera = scene.ocean.get_node("Camera")
	speed = float(settings.get("tour_speed", 12.0))
	var clearance := float(settings.get("tour_clearance", 3.0))
	var standoff := float(settings.get("tour_standoff", 12.0))
	var check := EpicPath.new()
	check.water_y = scene.ocean.get_node("Water").global_position.y
	var projected := {}
	for instrument in scene.instruments.objects:
		if not instrument.enabled:
			continue
		var box: AABB = EpicPath._bounds(instrument)
		if instrument.instrument_id in order:
			var surface_box := box
			surface_box.position.y += instrument.emergence._surface_height() - instrument.global_position.y
			projected[instrument.instrument_id] = surface_box
			box = box.merge(surface_box)
		check.obstacles.append(box.grow(clearance))
		check.obstacle_labels.append(instrument.instrument_label)
	var clouds = scene.get_node("Clouds")
	for i in clouds.objects.size():
		var cloud: Node3D = clouds.objects[i]
		var volume: MeshInstance3D = cloud.get_node("Volume")
		var box: AABB = volume.global_transform * volume.mesh.get_aabb()
		if canopy.groups.has(i):
			box = canopy.groups[i].flight_bounds
		check.obstacles.append(box.grow(clearance))
		check.obstacle_labels.append("Cloud %d" % (i + 1))
		var figurine: Node3D = cloud.get_node_or_null("Figurine")
		if figurine != null and figurine.is_visible_in_tree():
			check.obstacles.append(EpicPath._bounds(figurine).grow(clearance))
			check.obstacle_labels.append("Cloud %d figurine" % (i + 1))
	poses.clear()
	poses.append(camera.global_transform)
	var cluster := AABB()
	for i in order.size():
		var id: String = order[i]
		var instrument: Node3D = scene.instruments.get_instrument(id)
		if not is_instance_valid(instrument) or not projected.has(id):
			return "Camera tour: a selected instrument is unavailable."
		var box: AABB = projected[id]
		cluster = box if i == 0 else cluster.merge(box)
		var error := _append_instrument_pass(scene, check, instrument, box, clearance, standoff, i % 2 == 0)
		if not error.is_empty():
			return error
	if order.is_empty():
		return "Camera tour: no instruments are available."
	return _append_orbit(scene, check, cluster, clearance, standoff)


func _append_instrument_pass(scene: Node, check: RefCounted, instrument: Node3D, box: AABB,
		clearance: float, standoff: float, dive: bool) -> String:
	var x_axis := instrument.global_basis.x
	var z_axis := instrument.global_basis.z
	x_axis.y = 0.0
	z_axis.y = 0.0
	var x_length: float = instrument.emergence.bounds.size.x * x_axis.length()
	var z_length: float = instrument.emergence.bounds.size.z * z_axis.length()
	var along := x_axis if x_length >= z_length else z_axis
	if along.length_squared() < 0.001:
		return "Camera tour: cannot determine the long side of %s." % instrument.instrument_label
	along = along.normalized()
	var normal := along.cross(Vector3.UP).normalized()
	var target := box.get_center()
	var half := maxf(2.0, EpicPath._extent(box, along) * 0.75)
	var distance := EpicPath._extent(box, normal) + clearance + standoff
	var low := maxf(box.end.y + 1.0, check.water_y + clearance + 1.0)
	var blocker := ""
	for extra_distance in [0.0, 6.0, 16.0, 30.0]:
		for extra_height in [12.0, 8.0, 5.0]:
			for side in [1.0, -1.0]:
				for reverse in [1.0, -1.0]:
					for descending in [dive, not dive]:
						var middle: Vector3 = target + normal * (distance + extra_distance) * side
						var first: Vector3 = middle - along * half * reverse
						var last: Vector3 = middle + along * half * reverse
						first.y = low + (extra_height if descending else 0.0)
						last.y = low + (0.0 if descending else extra_height)
						var previous: Vector3 = poses.back().origin
						if previous.distance_to(first) > 10000.0:
							blocker = "The camera is more than 10 km from the ensemble."
							continue
						blocker = check._pass_blocker(scene, previous, first, clearance)
						if blocker.is_empty():
							blocker = check._pass_blocker(scene, first, last, clearance)
						if blocker.is_empty():
							poses.append(Transform3D(Basis.looking_at(target - first, Vector3.UP), first))
							poses.append(Transform3D(Basis.looking_at(target - last, Vector3.UP), last))
							return ""
	return "Camera tour: cannot safely fly along %s (%s). Move the camera or obstruction, or adjust the tour settings." % [instrument.instrument_label, blocker]


func _append_orbit(scene: Node, check: RefCounted, cluster: AABB, clearance: float, standoff: float) -> String:
	orbit_center = cluster.get_center()
	var half := cluster.size * 0.5
	var base_radius := Vector2(half.x, half.z).length() + clearance + standoff + 8.0
	var base_height := maxf(cluster.end.y + clearance + 6.0, check.water_y + clearance + 6.0)
	var heading: Vector3 = poses.back().origin - orbit_center
	var start_angle := atan2(heading.z, heading.x)
	var blocker := ""
	for expansion in [0.0, 10.0, 30.0, 60.0]:
		for height in [0.0, 8.0, 16.0]:
			var radius: float = base_radius + expansion
			var points := PackedVector3Array()
			for i in range(ORBIT_SEGMENTS + 1):
				var angle := start_angle + TAU * float(i) / ORBIT_SEGMENTS
				points.append(Vector3(orbit_center.x + cos(angle) * radius, base_height + height, orbit_center.z + sin(angle) * radius))
			points[ORBIT_SEGMENTS] = points[0]
			blocker = check._pass_blocker(scene, poses.back().origin, points[0], clearance)
			if blocker.is_empty():
				var arc_check := EpicPath.new()
				arc_check.water_y = check.water_y
				var sagitta := radius * (1.0 - cos(TAU / (ORBIT_SEGMENTS * 16.0)))
				for obstacle: AABB in check.obstacles:
					arc_check.obstacles.append(obstacle.grow(sagitta))
				arc_check.obstacle_labels.assign(check.obstacle_labels)
				for i in ORBIT_SEGMENTS:
					var previous := points[i]
					for j in range(1, 9):
						var angle := start_angle + TAU * (float(i) + float(j) / 8.0) / ORBIT_SEGMENTS
						var point := Vector3(orbit_center.x + cos(angle) * radius, base_height + height, orbit_center.z + sin(angle) * radius)
						blocker = arc_check._pass_blocker(scene, previous, point, clearance)
						previous = point
						if not blocker.is_empty():
							break
					if not blocker.is_empty():
						break
			if blocker.is_empty():
				orbit_radius = radius
				orbit_first = poses.size()
				for point in points:
					poses.append(Transform3D(Basis.looking_at(orbit_center - point, Vector3.UP), point))
				orbit_last = poses.size() - 1
				return ""
	return "Camera tour: cannot safely circle the ensemble (%s). Move the camera or obstruction, or adjust the tour settings." % blocker


func lock_camera() -> void:
	saved_processing = {
		"process": camera.is_processing(),
		"physics": camera.is_physics_processing(),
		"input": camera.is_processing_input(),
		"unhandled": camera.is_processing_unhandled_input(),
	}
	camera.set_process(false)
	camera.set_physics_process(false)
	camera.set_process_input(false)
	camera.set_process_unhandled_input(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func begin() -> void:
	if started or finished:
		return
	started = true
	travelling = true
	_start_leg(poses[0], 1)


func return_home() -> void:
	returning = true
	if not travelling:
		if current == 0:
			finished = true
		else:
			travelling = true
			_start_leg(camera.global_transform, current - 1)


func advance(delta: float) -> void:
	if not travelling or finished:
		return
	elapsed = minf(duration, elapsed + delta)
	var progress := elapsed / duration
	var weight := smoothstep(0.0, 1.0, progress)
	var target: Transform3D = poses[next]
	var position := from.origin.lerp(target.origin, weight)
	if _orbit_leg():
		if current == orbit_first or current == orbit_last:
			weight = 2.0 * progress * progress - progress * progress * progress
		elif next == orbit_first or next == orbit_last:
			weight = progress + progress * progress - progress * progress * progress
		else:
			weight = progress
		var start_angle := atan2(from.origin.z - orbit_center.z, from.origin.x - orbit_center.x)
		var end_angle := atan2(target.origin.z - orbit_center.z, target.origin.x - orbit_center.x)
		var angle := start_angle + wrapf(end_angle - start_angle, -PI, PI) * weight
		position = Vector3(orbit_center.x + cos(angle) * orbit_radius, from.origin.y, orbit_center.z + sin(angle) * orbit_radius)
	camera.global_transform = Transform3D(
		Basis(from.basis.get_rotation_quaternion().slerp(target.basis.get_rotation_quaternion(), weight)),
		position)
	if elapsed < duration:
		return
	current = next
	if returning and current == 0:
		finished = true
		travelling = false
		return
	if returning:
		if direction > 0 and current == orbit_last and orbit_first >= 0:
			current = orbit_first
			direction = -1
		elif not (direction > 0 and current > orbit_first and current < orbit_last):
			direction = -1
	elif current == poses.size() - 1:
		direction = -1
	elif current == 1:
		direction = 1
	# A one-instrument tour holds its close view until the return.
	if poses.size() == 2 and not returning:
		travelling = false
		return
	_start_leg(poses[current], current + direction)


func _start_leg(start: Transform3D, destination: int) -> void:
	from = start
	next = destination
	elapsed = 0.0
	var target: Transform3D = poses[next]
	var distance := from.origin.distance_to(target.origin)
	if _orbit_leg():
		distance = orbit_radius * TAU / ORBIT_SEGMENTS
	var angle := from.basis.get_rotation_quaternion().angle_to(target.basis.get_rotation_quaternion())
	duration = maxf(0.25, maxf(1.5 * distance / speed, 1.5 * angle / MAX_TURN_SPEED))


func _orbit_leg() -> bool:
	return orbit_first >= 0 and current >= orbit_first and current <= orbit_last \
		and next >= orbit_first and next <= orbit_last


func unlock_camera() -> void:
	if saved_processing.is_empty() or not is_instance_valid(camera):
		return
	camera.set_process(saved_processing.process)
	camera.set_physics_process(saved_processing.physics)
	camera.set_process_input(saved_processing.input)
	camera.set_process_unhandled_input(saved_processing.unhandled)
	saved_processing.clear()


func stop() -> void:
	travelling = false
	finished = true
	unlock_camera()
