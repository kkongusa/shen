extends "res://ensemble_flight_path.gd"

const Stage = preload("res://ensemble_stage.gd")
const CONDUCTOR_AIM_ABOVE_CLOUD := 2.0
const TERRAIN_LOOKAHEAD_SECONDS := 2.0
const DEFAULT_EPIC := {"duration": 60.0, "approach": 120.0, "skim": 2.0, "standoff": 8.0,
	"climb": 30.0, "hover": 1.5, "rise": 5.0, "lower": 5.0, "emergence": true}
const LIMITS := {"duration": [30.0, 600.0], "approach": [30.0, 600.0], "skim": [1.0, 15.0],
	"standoff": [3.0, 40.0], "climb": [12.0, 120.0], "hover": [0.5, 8.0], "rise": [1.0, 15.0], "lower": [1.0, 15.0]}

var surface_heights := {}
var calibrations := {}
var obstacle_labels: Array[String] = []
var rise_at := 0.0
var lower_at := 0.0
var rise_seconds := 0.0
var lower_seconds := 0.0
var times := PackedFloat64Array()
var anchors := PackedVector3Array()
var aims := PackedVector3Array()
var water_y := 0.0
var choreograph := true


static func validate_epic(settings: Variant) -> String:
	if not settings is Dictionary:
		return "Invalid epic flight settings."
	if not settings.get("emergence", true) is bool:
		return "Invalid epic flight emergence option."
	for key in LIMITS:
		var value: Variant = settings.get(key)
		if not (value is float or value is int) or not is_finite(float(value)) or value < LIMITS[key][0] or value > LIMITS[key][1]:
			return "Epic flight %s must be between %s and %s." % [key, LIMITS[key][0], LIMITS[key][1]]
	return ""


func build_epic(scene: Node, settings: Dictionary, clearance: float, ignore_obstructions: bool = false) -> String:
	var error := validate_epic(settings)
	if not error.is_empty():
		return error
	if scene.ensemble_preview_active or scene.preview_paused or scene.take_capture.paused or scene.offline_export.active or scene.recorder.state != scene.recorder.State.IDLE:
		return "Resume the preview and stop recording/export or close the arrangement preview before epic flight."
	var clouds = scene.get_node("Clouds")
	if clouds.any_active():
		return "Stop existing cloud playback before starting the epic flight."
	var camera_position: Vector3 = scene.ocean.get_node("Camera").global_position
	var nearest := INF
	var items: Array = []
	for candidate in clouds.conductors:
		if not candidate.enabled or candidate.routes.is_empty():
			continue
		var group := Stage.members(scene, candidate, true)
		if group.has("error"):
			continue
		var distance := INF
		for item in group.items:
			var offset: Vector3 = item.instrument.global_position - camera_position
			distance = minf(distance, Vector2(offset.x, offset.z).length_squared())
		if distance < nearest:
			nearest = distance
			conductor = candidate
			items = group.items
	if not is_instance_valid(conductor):
		return "No ensemble with enabled, stationary instruments was found."
	if not conductor.looping or conductor.path.is_empty() or conductor.duration <= 0.0:
		return "The nearest ensemble needs a loaded MIDI score and Loop enabled. Configure it before Capture take."
	if scene.take_capture.active and scene.take_capture.score_conductor != conductor:
		return "Deterministic capture requires the nearest ensemble to be the only enabled conductor."
	water_y = scene.ocean.get_node("Water").global_position.y
	var canopy: Dictionary = conductor.canopy_plan()
	if canopy.has("error"):
		return canopy.error
	var timing: Dictionary = conductor.canopy_timing(canopy, conductor.source_notes)
	if timing.has("error"):
		return timing.error
	lead = timing.lead
	choreograph = settings.get("emergence", true)
	var boxes := {}
	for item in items:
		var instrument: Node3D = item.instrument
		var emergence: Node = instrument.emergence
		error = emergence._guard()
		if not error.is_empty():
			return error
		emergence._measure()
		var bottom: float = emergence._submerged_height()
		var surface: float = emergence.surface_y if emergence.state == "submerged" else instrument.global_position.y
		if surface <= bottom:
			return "Raise and calibrate %s before preparing the flight." % instrument.instrument_label
		if not choreograph and not emergence.is_playable():
			return "Raise %s before flying without instrument emergence." % instrument.instrument_label
		var box: AABB = _bounds(instrument)
		box.position.y += surface - instrument.global_position.y
		boxes[instrument] = box
		surface_heights[instrument] = surface
		instruments.append(instrument)
		for musician in item.musicians:
			var calibration: Dictionary = musician.calibration_at_height(surface)
			if calibration.has("error"):
				return "%s: %s" % [instrument.instrument_label, calibration.error]
			var previous: Dictionary = musician.launch_map
			var points: Dictionary = calibration.map
			var stale: bool = points.size() != previous.size() or points.keys().any(func(note):
				return not previous.has(note) or points[note].distance_to(previous[note]) > 0.1)
			if stale:
				calibrations[musician] = calibration
			else:
				calibration = {"map": previous, "origin": musician.launch_origin, "basis": musician.launch_basis}
			var route: Dictionary = conductor.route_for(clouds.configurations[clouds.emitters.find(musician)].id)
			var routed := {}
			for event in conductor.source_notes:
				if (route.channels.is_empty() or int(event.channel) in route.channels) and (route.tracks.is_empty() or int(event.track) in route.tracks):
					if not calibration.map.has(int(event.note)):
						return "%s has a routed MIDI note outside its launch map." % instrument.instrument_label
					routed[int(event.note)] = calibration.map[int(event.note)]
			var model: Dictionary = musician.physics.plan(routed, musician.cloud, 1.0 / Engine.physics_ticks_per_second,
				ProjectSettings.get_setting("physics/3d/default_gravity", 9.8), calibration.origin, musician.aimed_trajectories, calibration.basis)
			if model.has("error"):
				return model.error
			lead = maxf(lead, float(model.time) + absf(float(route.offset_ms)) / 1000.0)
	var cluster: AABB = boxes[instruments[0]]
	for instrument in scene.get_node("Instruments").objects:
		if instrument.enabled:
			var box: AABB = boxes.get(instrument, _bounds(instrument))
			obstacles.append(box.grow(clearance))
			obstacle_labels.append(instrument.instrument_label)
			if boxes.has(instrument):
				cluster = cluster.merge(box)
	var volume: MeshInstance3D = conductor.cloud.get_node("Volume")
	var hero := volume.global_transform * volume.mesh.get_aabb()
	var aim_height := hero.end.y + CONDUCTOR_AIM_ABOVE_CLOUD
	var figurine: Node3D = conductor.cloud.get_node_or_null("Figurine")
	if figurine != null and figurine.is_visible_in_tree():
		hero = _bounds(figurine)
	for cloud in clouds.objects:
		volume = cloud.get_node("Volume")
		var cloud_index: int = clouds.objects.find(cloud)
		var cloud_box: AABB = volume.global_transform * volume.mesh.get_aabb()
		if canopy.groups.has(cloud_index):
			var group: Dictionary = canopy.groups[cloud_index]
			cloud_box = AABB(group.position - group.size * 0.5, group.size)
		obstacles.append(cloud_box.grow(clearance))
		var label := "Cloud %d" % (cloud_index + 1)
		obstacle_labels.append(label)
		figurine = cloud.get_node_or_null("Figurine")
		if figurine != null and figurine.is_visible_in_tree():
			obstacles.append(_bounds(figurine).grow(clearance))
			obstacle_labels.append(label + " figurine")
	var center := cluster.get_center()
	var heading := camera_position - center
	heading.y = 0.0
	heading = heading.normalized() if heading.length_squared() > 1.0 else Vector3.BACK
	duration = settings.duration
	rise_seconds = settings.rise
	lower_seconds = settings.lower
	rise_at = maxf(6.0, lead + 2.0)
	lower_at = duration - (lower_seconds if choreograph else 2.0) - 7.0
	var tour_start := rise_at + (rise_seconds if choreograph else 2.0) + 1.0
	var tour_end := lower_at - 3.0
	if (tour_end - tour_start - 6.0) * 0.68 / instruments.size() < settings.hover + 1.0:
		return "Allow more flight time for each instrument pass, conductor shot and emergence, or shorten the hovers."
	var original_heading := heading
	var opening_error := ""
	var pass_error := ""
	var route_error := ""
	for offset in [0, 1, -1, 2, -2, 3, -3, 4]:
		heading = original_heading.rotated(Vector3.UP, float(offset) * PI / 4.0)
		var opening: Vector3 = center + heading * (_extent(cluster, heading) + settings.approach)
		opening.y = water_y + settings.skim
		var obstruction := _floor_obstruction(scene, opening, clearance)
		if not ignore_obstructions and not obstruction.is_empty():
			if opening_error.is_empty():
				opening_error = "%s blocks the water-level opening near %s. Try increasing skim height or approach distance." % [obstruction, opening]
			continue
		var blocked := _build_shots(scene, settings, clearance, cluster, boxes, hero, aim_height, heading, opening, tour_start, tour_end, ignore_obstructions)
		if not blocked.is_empty():
			if pass_error.is_empty():
				pass_error = blocked
			continue
		var detoured := _bake(scene, clearance, ignore_obstructions)
		if not ignore_obstructions or obstruction.is_empty():
			blocked = _baked_blocker(scene, clearance, ignore_obstructions)
		if detoured and (not blocked.is_empty() or positions[0].y > opening.y + 0.05):
			_bake(scene, clearance, false, false)
			blocked = _baked_blocker(scene, clearance)
		if ignore_obstructions or (positions[0].y <= opening.y + 0.05 and blocked.is_empty()):
			summary = "Epic ensemble: %.1f seconds, %d instruments. %s MIDI keeps looping after the pullaway." % [
				duration, instruments.size(), "Rise at %.1f s; lower at %.1f s." % [rise_at, lower_at] if choreograph else "Instruments stay surfaced."]
			if ignore_obstructions:
				summary = "Diagnostic flight: camera clearance disabled. " + summary
				if not obstruction.is_empty():
					summary += " %s blocks the opening near %s." % [obstruction, opening]
				elif not blocked.is_empty():
					summary += " " + blocked
			return ""
		if route_error.is_empty():
			route_error = blocked if not blocked.is_empty() else "The approach climbs immediately to clear an obstacle. Increase skim height or approach distance."
	var detail := route_error if not route_error.is_empty() else (pass_error if not pass_error.is_empty() else opening_error)
	return "No clear epic route after trying eight headings. " + detail


func _build_shots(scene: Node, settings: Dictionary, clearance: float, cluster: AABB, boxes: Dictionary,
		hero: AABB, aim_height: float, heading: Vector3, opening: Vector3, tour_start: float, tour_end: float, ignore_obstructions: bool) -> String:
	times.clear()
	anchors.clear()
	aims.clear()
	var center := cluster.get_center()
	var side := Vector3.UP.cross(heading)
	var water_target := Vector3(center.x, water_y, center.z)
	var edge := _extent(cluster, heading)
	var reveal: Vector3 = center + heading * (edge + settings.standoff * 2.0 + clearance)
	reveal.y = water_y + settings.skim + 2.0
	_shot(0.0, opening, water_target)
	_shot(2.0, opening.lerp(reveal, 0.08), water_target)
	_shot(rise_at, opening.lerp(reveal, 0.78), water_target)
	_shot(tour_start, reveal + Vector3.UP * 5.0, center)
	var order := instruments.duplicate()
	order.sort_custom(func(a, b): return boxes[a].get_center().dot(side) < boxes[b].get_center().dot(side))
	var slot: float = (tour_end - tour_start - 6.0) / order.size()
	for i in order.size():
		var instrument: Node3D = order[i]
		var box: AABB = boxes[instrument]
		var axis := instrument.global_basis.x
		if instrument.emergence.bounds.size.z > instrument.emergence.bounds.size.x:
			axis = instrument.global_basis.z
		axis.y = 0.0
		axis = axis.normalized() if axis.length_squared() > 0.001 else side
		if axis.dot(side) < 0.0:
			axis = -axis
		var normal := axis.cross(Vector3.UP)
		if normal.dot(heading) < 0.0:
			normal = -normal
		var target := box.get_center()
		var half := _extent(box, axis)
		var near := Vector3.ZERO
		var found := false
		var blockers := PackedStringArray()
		for direction in [normal, -normal]:
			var offset: Vector3 = direction * (_extent(box, normal) + settings.standoff + clearance)
			for height in [target.y, box.end.y + 1.0]:
				near = target + offset
				near.y = maxf(water_y + settings.skim, float(height))
				var blocker := "" if ignore_obstructions else _pass_blocker(scene, near - axis * half, near + axis * half, clearance)
				if blocker.is_empty():
					found = true
					break
				if blocker not in blockers:
					blockers.append(blocker)
			if found:
				break
		if not found:
			return "Close pass along %s is blocked by %s. Try increasing close-pass standoff or moving the named obstruction." % [instrument.instrument_label, ", ".join(blockers)]
		var t := tour_start + slot * i
		_shot(t + slot * 0.12, near - axis * half + Vector3.UP * settings.climb * 0.35, target - axis * half * 0.65)
		_shot(t + slot * 0.32, near - axis * half, target - axis * half * 0.65)
		_shot(t + slot - settings.hover, near + axis * half, target + axis * half * 0.65)
		_shot(t + slot, near + axis * half, target)
	var focus := hero.get_center()
	var aim := focus
	aim.y = maxf(focus.y, aim_height)
	var hero_distance := maxf(8.0, hero.size.length() * 0.75) + clearance
	_shot(tour_end - 4.0, focus + heading * hero_distance + Vector3.UP * settings.climb, aim)
	_shot(tour_end, focus + (heading + side * 0.6).normalized() * hero_distance + Vector3.UP * hero.size.y * 0.1, aim)
	_shot(lower_at, reveal + side * settings.standoff + Vector3.UP * 5.0, center)
	var closing_target := water_target if choreograph else center
	_shot(duration - 6.0, reveal - side * settings.standoff + Vector3.UP * 2.0, closing_target)
	_shot(duration, opening - side * settings.standoff + Vector3.UP * settings.climb, closing_target)
	return ""


func _shot(time: float, position: Vector3, target: Vector3) -> void:
	times.append(time)
	anchors.append(position)
	aims.append(target)


func _bake(scene: Node, clearance: float, ignore_obstructions: bool, allow_detours: bool = true) -> bool:
	positions.resize(SAMPLES + 1)
	rotations.clear()
	var lifts := PackedFloat32Array()
	lifts.resize(SAMPLES + 1)
	var targets := PackedVector3Array()
	var detours: Array[Vector3] = []
	var detoured := false
	for i in range(1, anchors.size()):
		var detour := Vector3.ZERO if ignore_obstructions or not allow_detours else _choose_detour(anchors[i - 1], anchors[i])
		detours.append(detour)
		detoured = detoured or detour.z != 0.0
	var segment := 0
	for i in range(SAMPLES + 1):
		var t := duration * float(i) / SAMPLES
		while segment < times.size() - 2 and t > times[segment + 1]:
			segment += 1
		var w := smoothstep(times[segment], times[segment + 1], t)
		positions[i] = _leg_position(anchors[segment], anchors[segment + 1], w, detours[segment])
		targets.append(aims[segment].lerp(aims[segment + 1], w))
	if not ignore_obstructions:
		for i in range(SAMPLES + 1):
			for j in range(5):
				var point := positions[i].lerp(positions[mini(i + 1, SAMPLES)], float(j) / 4.0)
				var lift := maxf(0.0, _floor(scene, point, clearance) - point.y)
				lifts[i] = maxf(lifts[i], lift)
				lifts[mini(i + 1, SAMPLES)] = maxf(lifts[mini(i + 1, SAMPLES)], lift)
	var lookahead := ceili(TERRAIN_LOOKAHEAD_SECONDS * SAMPLES / duration)
	for i in range(SAMPLES + 1):
		if not ignore_obstructions:
			var lift := lifts[i]
			var blend := smoothstep(0.0, float(lookahead), float(i))
			for j in range(maxi(0, i - lookahead), mini(SAMPLES, i + lookahead) + 1):
				lift = maxf(lift, lifts[j] * (1.0 - smoothstep(0.0, float(lookahead), absf(i - j))) * blend)
			positions[i].y += lift
		var direction := targets[i] - positions[i]
		if direction.length_squared() < 0.001:
			direction = Vector3.FORWARD
		var up := Vector3.FORWARD if absf(direction.normalized().dot(Vector3.UP)) > 0.999 else Vector3.UP
		rotations.append(Basis.looking_at(direction, up).get_rotation_quaternion())
	return detoured


func _choose_detour(start: Vector3, end: Vector3) -> Vector3:
	var forward := Vector3(end.x - start.x, 0.0, end.z - start.z)
	var length := forward.length()
	if length < 1.0:
		return Vector3.ZERO
	var side := Vector3.UP.cross(forward / length)
	var best := Vector3.ZERO
	for obstacle in obstacles:
		if obstacle.intersects_segment(start, end) == null:
			continue
		var center := obstacle.get_center() - start
		var along := forward / length
		var span := _extent(obstacle, along) + 1.0
		var enter := (center.dot(along) - span) / length
		var exit := (center.dot(along) + span) / length
		if enter <= 0.0 or exit >= 1.0:
			continue
		var lateral := center.dot(side)
		var width := _extent(obstacle, side) + 1.0
		for offset in [lateral + width, lateral - width]:
			var candidate := Vector3(enter, exit, offset)
			if (best.z == 0.0 or absf(offset) < absf(best.z)) and _detour_clears_objects(start, end, candidate):
				best = candidate
	return best


func _detour_clears_objects(start: Vector3, end: Vector3, detour: Vector3) -> bool:
	var steps := maxi(32, ceili(start.distance_to(end) + 2.0 * absf(detour.z)))
	var previous := start
	for i in range(1, steps + 1):
		var point := _leg_position(start, end, float(i) / steps, detour)
		for obstacle in obstacles:
			if obstacle.intersects_segment(previous, point) != null:
				return false
		previous = point
	return true


static func _leg_position(start: Vector3, end: Vector3, t: float, detour: Vector3) -> Vector3:
	var position := start.lerp(end, t)
	if detour.z != 0.0:
		var side := Vector3.UP.cross(Vector3(end.x - start.x, 0.0, end.z - start.z)).normalized()
		# Reach full lateral clearance before entering the obstacle's projected span.
		var weight := smoothstep(0.0, detour.x, t) * (1.0 - smoothstep(detour.y, 1.0, t))
		position += side * detour.z * weight
	return position


func _obstacle_floor(box: AABB, point: Vector3) -> float:
	if point.x >= box.position.x and point.x <= box.end.x and point.z >= box.position.z and point.z <= box.end.z:
		if point.y >= box.position.y - 0.25:
			return box.end.y + 0.25
	return -INF


func _floor(scene: Node, point: Vector3, clearance: float) -> float:
	var floor_height := maxf(water_y + 0.5, Stage._terrain_ground(scene, point) + clearance)
	for box in obstacles:
		floor_height = maxf(floor_height, _obstacle_floor(box, point))
	return floor_height


func _floor_obstruction(scene: Node, point: Vector3, clearance: float) -> String:
	for i in obstacles.size():
		if _obstacle_floor(obstacles[i], point) > point.y:
			return obstacle_labels[i]
	if Stage._terrain_ground(scene, point) + clearance > point.y:
		return "Island terrain"
	return "Water clearance" if water_y + 0.5 > point.y else ""


func _baked_blocker(scene: Node, clearance: float, ignore_obstructions: bool = false) -> String:
	for i in range(1, positions.size()):
		var blocker := _pass_blocker(scene, positions[i - 1], positions[i], clearance)
		if not blocker.is_empty():
			var detail := "%s blocks a camera transition at %.1f s near %s." % [blocker, duration * float(i) / SAMPLES, positions[i]]
			return detail if ignore_obstructions else detail + " Try changing standoff or climb height, or moving the obstruction."
	return ""


func _pass_blocker(scene: Node, start: Vector3, end: Vector3, clearance: float) -> String:
	for i in obstacles.size():
		if obstacles[i].intersects_segment(start, end) != null:
			return obstacle_labels[i]
	var steps := maxi(4, ceili(start.distance_to(end)))
	for j in range(steps + 1):
		var point := start.lerp(end, float(j) / steps)
		if point.y < Stage._terrain_ground(scene, point) + clearance - 0.01:
			return "Island terrain"
		if point.y < water_y + 0.49:
			return "Water clearance"
	return ""


static func _extent(box: AABB, axis: Vector3) -> float:
	return box.size.dot(axis.abs()) * 0.5


func pose_at(seconds: float) -> Transform3D:
	var sample := clampf(seconds / duration, 0.0, 1.0) * SAMPLES
	var index := mini(floori(sample), SAMPLES - 1)
	var weight := sample - index
	return Transform3D(Basis(rotations[index].slerp(rotations[index + 1], weight)), positions[index].lerp(positions[index + 1], weight))
