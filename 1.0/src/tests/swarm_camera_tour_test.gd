extends SceneTree

const Tour = preload("res://swarm_camera_tour.gd")
const Show = preload("res://swarm_show.gd")
const EpicPath = preload("res://epic_flight_path.gd")
var failures := 0


class TestEmergence:
	extends RefCounted
	var bounds := AABB()


class TestInstrument:
	extends Node3D
	var emergence := TestEmergence.new()
	var instrument_label := "test instrument"


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func _check_cinematic_route(camera: Camera3D, home: Transform3D) -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var island := Node3D.new()
	island.name = "Island"
	island.visible = false
	scene.add_child(island)
	var instrument := TestInstrument.new()
	scene.add_child(instrument)
	var geometry := Tour.new()
	geometry.camera = camera
	geometry.speed = 12.0
	geometry.poses.append(home)
	var collision := EpicPath.new()
	collision.water_y = 0.0
	var box := AABB(Vector3(-10, 4, -2), Vector3(20, 2, 4))
	instrument.emergence.bounds = box
	var alternate := Tour.new()
	alternate.poses.append(home)
	var obstacles := EpicPath.new()
	obstacles.water_y = 0.0
	obstacles.obstacles.assign([
		AABB(Vector3(-100, -100, -100), Vector3(200, 200, 99)),
		AABB(Vector3(-5, 10.5, 18.5), Vector3(2.5, 3, 2)),
		AABB(Vector3(2.5, 10.5, 18.5), Vector3(2.5, 3, 2)),
	])
	obstacles.obstacle_labels.assign(["opposite side", "high approach", "high approach"])
	var alternate_error := alternate._append_instrument_pass(scene, obstacles, instrument, box, 2.0, 5.0, true)
	check(alternate_error.is_empty() and alternate.poses.size() == 3
		and alternate.poses[2].origin.y > alternate.poses[1].origin.y,
		"an obstructed high approach can use a safe climbing pass: " + alternate_error)
	var error := geometry._append_instrument_pass(scene, collision, instrument, box, 2.0, 5.0, true)
	check(error.is_empty(), "a width-dominant instrument gets a safe pass: " + error)
	if error.is_empty():
		var span: Vector3 = geometry.poses[2].origin - geometry.poses[1].origin
		check(absf(span.normalized().dot(Vector3.RIGHT)) > 0.7 and span.y <= -5.0,
			"the pass dives along the width of a wide instrument")
	instrument.rotation.y = PI / 3.0
	instrument.emergence.bounds = AABB(Vector3(-2, 0, -10), Vector3(4, 2, 20))
	box = AABB(Vector3(25, 4, -10), Vector3(20, 2, 20))
	error = geometry._append_instrument_pass(scene, collision, instrument, box, 2.0, 5.0, false)
	check(error.is_empty(), "a rotated length-dominant instrument gets a safe pass: " + error)
	if error.is_empty() and geometry.poses.size() >= 5:
		var span: Vector3 = geometry.poses[4].origin - geometry.poses[3].origin
		var horizontal := Vector3(span.x, 0, span.z).normalized()
		var axis := instrument.global_basis.z
		axis.y = 0.0
		check(absf(horizontal.dot(axis.normalized())) > 0.999 and span.y >= 5.0,
			"the pass climbs along the rotated instrument's length")
	var cluster := AABB(Vector3(-10, 4, -10), Vector3(55, 2, 20))
	error = geometry._append_orbit(scene, collision, cluster, 2.0, 5.0)
	check(error.is_empty(), "the ensemble can be circled safely: " + error)
	if error.is_empty():
		geometry.current = geometry.orbit_first
		camera.global_transform = geometry.poses[geometry.current]
		geometry.travelling = true
		geometry._start_leg(camera.global_transform, geometry.current + 1)
		var previous := camera.global_transform
		var swept := 0.0
		var speed_ok := true
		var turn_ok := true
		var radius_ok := true
		while geometry.current < geometry.orbit_last:
			geometry.advance(0.02)
			var pose := camera.global_transform
			var a := atan2(previous.origin.z - geometry.orbit_center.z, previous.origin.x - geometry.orbit_center.x)
			var b := atan2(pose.origin.z - geometry.orbit_center.z, pose.origin.x - geometry.orbit_center.x)
			swept += wrapf(b - a, -PI, PI)
			speed_ok = speed_ok and pose.origin.distance_to(previous.origin) <= geometry.speed * 0.02 + 0.002
			turn_ok = turn_ok and pose.basis.get_rotation_quaternion().angle_to(previous.basis.get_rotation_quaternion()) <= Tour.MAX_TURN_SPEED * 0.02 + 0.002
			radius_ok = radius_ok and absf(Vector2(pose.origin.x - geometry.orbit_center.x, pose.origin.z - geometry.orbit_center.z).length() - geometry.orbit_radius) < 0.01
			previous = pose
		check(absf(swept - TAU) < 0.01 and radius_ok
			and geometry.orbit_radius > Vector2(cluster.size.x, cluster.size.z).length() * 0.5,
			"the route makes a complete circular orbit around the ensemble")
		check(speed_ok and turn_ok, "the orbit respects camera speed and turning limits")
		geometry.current = geometry.orbit_first + 3
		geometry.direction = 1
		camera.global_transform = geometry.poses[geometry.current]
		geometry._start_leg(camera.global_transform, geometry.current + 1)
		geometry.advance(geometry.duration - 0.01)
		var before_waypoint := camera.global_position
		geometry.advance(0.01)
		var waypoint := camera.global_position
		geometry.advance(0.01)
		check(before_waypoint.distance_to(waypoint) > 0.03 and waypoint.distance_to(camera.global_position) > 0.03,
			"the orbit does not stop at intermediate waypoints")
		geometry.advance(geometry.duration * 0.5)
		var before := camera.global_transform
		geometry.return_home()
		check(camera.global_transform.is_equal_approx(before), "returning mid-orbit does not jump")
		geometry.advance(geometry.duration)
		check(geometry.direction == 1, "returning during a forward orbit continues smoothly to its exit")
		while not geometry.finished:
			geometry.advance(1.0)
		check(camera.global_transform.is_equal_approx(home), "returning mid-orbit reaches the original view")
		var backwards := Tour.new()
		backwards.camera = camera
		backwards.poses.assign(geometry.poses)
		backwards.orbit_first = geometry.orbit_first
		backwards.orbit_last = geometry.orbit_last
		backwards.orbit_center = geometry.orbit_center
		backwards.orbit_radius = geometry.orbit_radius
		backwards.current = backwards.orbit_first + 5
		backwards.direction = -1
		backwards.travelling = true
		camera.global_transform = backwards.poses[backwards.current]
		backwards._start_leg(camera.global_transform, backwards.current - 1)
		backwards.advance(backwards.duration * 0.5)
		backwards.return_home()
		backwards.advance(backwards.duration)
		check(backwards.direction == -1, "returning during a reverse orbit continues in the same direction")
		while not backwards.finished:
			backwards.advance(1.0)
		check(camera.global_transform.is_equal_approx(home), "a reverse orbit also returns to the original view")
	var blocked := Tour.new()
	blocked.poses.append(home)
	collision.obstacles.append(AABB(Vector3(-1000, -1000, -1000), Vector3(2000, 2000, 2000)))
	collision.obstacle_labels.append("obstruction")
	check(not blocked._append_orbit(scene, collision, cluster, 2.0, 5.0).is_empty() and blocked.poses.size() == 1,
		"an obstructed orbit is rejected instead of silently omitted")
	scene.queue_free()


func _run() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	var home := Transform3D(Basis.from_euler(Vector3(0.0, 0.4, 0.0)), Vector3(0.0, 5.0, 30.0))
	var first := Transform3D(Basis.from_euler(Vector3(0.0, -0.5, 0.0)), Vector3(10.0, 5.0, 10.0))
	var second := Transform3D(Basis.from_euler(Vector3(0.0, 0.8, 0.0)), Vector3(-10.0, 5.0, 10.0))
	var tour := Tour.new()
	tour.camera = camera
	tour.poses.assign([home, first, second])
	tour.speed = 10.0
	camera.global_transform = home
	camera.set_process(true)
	camera.set_process_input(true)
	tour.lock_camera()
	check(not camera.is_processing() and not camera.is_processing_input(), "manual camera controls are disabled during the tour")
	tour.begin()
	tour.advance(tour.duration)
	check(camera.global_transform.is_equal_approx(first), "the tour reaches the first instrument")
	tour.advance(tour.duration)
	check(camera.global_transform.is_equal_approx(second), "the tour continues to the second instrument")
	tour.advance(tour.duration)
	check(camera.global_transform.is_equal_approx(first) and not tour.finished, "the tour repeats without returning home between songs")
	tour.advance(tour.duration * 0.5)
	var before := camera.global_transform
	tour.return_home()
	check(camera.global_transform.is_equal_approx(before), "returning does not jump the camera")
	while not tour.finished:
		tour.advance(1.0)
	check(camera.global_transform.is_equal_approx(home), "the tour finishes at the original position and view")
	tour.unlock_camera()
	check(camera.is_processing() and camera.is_processing_input(), "manual camera controls are restored after the show")
	var one := Tour.new()
	one.camera = camera
	one.poses.assign([home, first])
	one.lock_camera()
	one.begin()
	one.advance(one.duration)
	one.begin()
	check(camera.global_transform.is_equal_approx(first), "a one-instrument tour holds its close view")
	one.return_home()
	while not one.finished:
		one.advance(1.0)
	check(camera.global_transform.is_equal_approx(home), "a one-instrument tour returns from its held view")
	one.unlock_camera()
	_check_cinematic_route(camera, home)
	var config: Dictionary = Show.DEFAULTS.duplicate(true)
	config.tour_speed = 0.0
	check(not Show.validate(config).is_empty(), "invalid tour speeds are rejected")
	config = Show.DEFAULTS.duplicate(true)
	config.erase("tour_enabled")
	config.erase("tour_speed")
	config.erase("tour_standoff")
	config.erase("tour_clearance")
	check(Show.validate(config).is_empty(), "older settings without tour fields remain valid")
	camera.queue_free()
	print("Swarm camera tour: ", "PASS" if failures == 0 else "FAIL")
	quit(1 if failures else 0)
