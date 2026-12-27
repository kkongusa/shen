extends RefCounted

const MidiFile = preload("res://midi_file.gd")
const DEFAULTS := {
	"conductor_id": "", "midi_file": "", "duration_percent": 120.0,
	"max_speed": 40.0, "start_mode": "auto", "end_mode": "auto",
	"start_position": [0.0, 40.0, 100.0], "end_position": [0.0, 40.0, 100.0],
	"start_rotation": [0.0, 0.0, 0.0], "end_rotation": [0.0, 0.0, 0.0],
}
const SAMPLES := 1024
const MAX_TURN_SPEED := PI / 4.0

var positions := PackedVector3Array()
var rotations: Array[Quaternion] = []
var duration := 0.0
var score_duration := 0.0
var intro := 0.0
var lead := 0.0
var preparation := 0.0
var conductor: Node
var midi: Dictionary
var midi_path := ""
var instruments: Array[Node3D] = []
var musician_clouds: Array[Node3D] = []
var summary := ""
var recommendation: Dictionary = {}
var obstacles: Array[AABB] = []
var fitted_canopy: Dictionary = {}


static func validate(value: Variant) -> String:
	if not value is Dictionary:
		return "Invalid ensemble flight settings."
	for key in DEFAULTS:
		if not value.has(key):
			return "Missing ensemble flight setting: " + key
	for key in ["conductor_id", "midi_file"]:
		if not value[key] is String or "\n" in value[key] or "\r" in value[key]:
			return "Invalid ensemble flight " + key
	if value.conductor_id.length() > 64:
		return "Invalid ensemble conductor identity."
	if not value.midi_file.is_empty() and (not value.midi_file.is_absolute_path() or value.midi_file.get_extension().to_lower() not in ["mid", "midi"]):
		return "Choose an absolute .mid or .midi path."
	if not (value.duration_percent is float or value.duration_percent is int) or not is_finite(float(value.duration_percent)) or value.duration_percent < 100.0:
		return "Ensemble duration must be at least 100%."
	if not (value.max_speed is float or value.max_speed is int) or not is_finite(float(value.max_speed)) or value.max_speed < 1.0 or value.max_speed > 120.0:
		return "Ensemble maximum speed must be between 1 and 120 m/s."
	for endpoint in ["start", "end"]:
		if value[endpoint + "_mode"] not in ["auto", "current", "custom"]:
			return "Invalid ensemble endpoint mode."
		for field in ["position", "rotation"]:
			var vector: Variant = value[endpoint + "_" + field]
			if not vector is Array or vector.size() != 3:
				return "Invalid ensemble endpoint " + field
			for number in vector:
				if not (number is float or number is int) or not is_finite(float(number)) or absf(float(number)) > 1000000.0:
					return "Invalid ensemble endpoint " + field
	return ""


func build(scene: Node, settings: Dictionary, clearance: float) -> String:
	var error := validate(settings)
	if not error.is_empty():
		return error
	var clouds = scene.get_node("Clouds")
	var index: int = clouds.find_cloud_index(settings.conductor_id)
	if index < 0 or not clouds.conductors[index].enabled:
		return "Select an enabled conductor in Flight settings."
	conductor = clouds.conductors[index]
	midi_path = settings.midi_file
	if conductor.active:
		return "Stop the conductor before preparing an ensemble flight."
	midi = MidiFile.new().load_file(settings.midi_file)
	if midi.has("error"):
		return midi.error
	score_duration = float(midi.duration)
	if midi.notes.is_empty() or score_duration <= 0.0:
		return "Choose a MIDI score with notes and a positive duration."
	if conductor.routes.is_empty():
		return "Assign musician clouds in the conductor's settings first."
	lead = 0.0
	var canopy: Dictionary = conductor.canopy_plan()
	if canopy.has("error"):
		return canopy.error
	fitted_canopy = canopy
	var timing: Dictionary = conductor.canopy_timing(canopy, midi.notes)
	if timing.has("error"):
		return timing.error
	lead = timing.lead
	instruments.clear()
	musician_clouds.clear()
	for route in conductor.routes:
		index = clouds.find_cloud_index(route.cloud_id)
		if index < 0 or clouds.conductors[index].enabled:
			return "A musician cloud is missing or is another conductor."
		var musician = clouds.emitters[index]
		var instrument: Node3D = conductor.route_instrument(route)
		if not is_instance_valid(instrument) or not scene.get_node("Instruments").objects.has(instrument) or not instrument.enabled or not instrument.emergence.is_playable():
			return "Enable and finish raising each participating instrument before preparing the flight."
		if musician.active or is_instance_valid(musician.conductor_owner):
			return "A musician cloud is busy. Stop it before preparing the flight."
		if not instruments.has(instrument):
			instruments.append(instrument)
		if not musician_clouds.has(musician.cloud):
			musician_clouds.append(musician.cloud)
		if not route.get("instrument_id", "").is_empty():
			continue
		if musician.launch_map.is_empty():
			return "Calibrate each musician cloud before preparing the flight."
		var points := {}
		for note in midi.notes:
			if (route.channels.is_empty() or int(note.channel) in route.channels) and (route.tracks.is_empty() or int(note.track) in route.tracks):
				if not musician.launch_map.has(int(note.note)):
					return "A routed MIDI note is outside an instrument's launch map. Adjust its route or instrument."
				points[int(note.note)] = musician.launch_map[int(note.note)]
		if points.is_empty():
			return "A musician route has no notes in this MIDI. Adjust its channels or tracks."
		var plan: Dictionary = musician.physics.plan(points, musician.cloud, 1.0 / Engine.physics_ticks_per_second,
			ProjectSettings.get_setting("physics/3d/default_gravity", 9.8), musician.launch_origin, musician.aimed_trajectories, musician.launch_basis)
		if plan.has("error"):
			return plan.error
		lead = maxf(lead, float(plan.time) - float(route.offset_ms) / 1000.0)
	var cluster := _bounds(instruments[0])
	obstacles.clear()
	for instrument in scene.get_node("Instruments").objects:
		if instrument.enabled:
			var box := _bounds(instrument)
			obstacles.append(box.grow(clearance))
			if instruments.has(instrument):
				cluster = cluster.merge(box)
	for cloud in clouds.objects:
		var volume: MeshInstance3D = cloud.get_node("Volume")
		var box: AABB = volume.global_transform * volume.mesh.get_aabb()
		var index_in_manager: int = clouds.objects.find(cloud)
		if canopy.groups.has(index_in_manager):
			var group: Dictionary = canopy.groups[index_in_manager]
			box = AABB(group.position - group.size * 0.5, group.size)
		obstacles.append(box.grow(clearance))
		if cloud == conductor.cloud:
			cluster = cluster.merge(box)
		var figurine: Node3D = cloud.get_node_or_null("Figurine")
		if figurine != null:
			var figurine_box := _bounds(figurine)
			obstacles.append(figurine_box.grow(clearance))
			if cloud == conductor.cloud or musician_clouds.has(cloud):
				cluster = cluster.merge(figurine_box)
	var center := cluster.get_center()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var half_fov := deg_to_rad(camera.fov) * 0.5
	var aspect := root_aspect(scene)
	half_fov = minf(half_fov, atan(tan(half_fov) * aspect))
	var radius := maxf(20.0, cluster.size.length() * 0.6 / sin(half_fov) + clearance)
	var anchors := PackedVector3Array()
	var targets := PackedVector3Array()
	var opening := center + Vector3(radius, radius * 0.35, radius)
	var closing := center + Vector3(-radius, radius * 0.45, radius)
	anchors.append(_endpoint(settings, "start", camera, opening))
	targets.append(center)
	for instrument in instruments:
		var box := _bounds(instrument)
		var target := box.get_center()
		var forward := instrument.global_basis.z.normalized()
		forward.y = 0.0
		forward = forward.normalized() if forward.length_squared() > 0.001 else Vector3.BACK
		var right := Vector3.UP.cross(forward)
		var approach := target + forward * (box.size.length() * 0.4 + clearance + 4.0)
		approach.y = maxf(approach.y, box.end.y + clearance + 2.0)
		for side in [-0.6, 0.0, 0.6]:
			anchors.append(approach + right * maxf(8.0, box.size.x) * side)
			targets.append(target)
		anchors.append(approach)
		targets.append(target)
		anchors.append(approach + Vector3.UP * 0.8)
		targets.append(target)
	anchors.append(center + Vector3(radius, radius * 0.5, 0.0))
	targets.append(center)
	for i in range(1, 9):
		var angle := TAU * float(i) / 8.0
		anchors.append(center + Vector3(cos(angle) * radius, radius * 0.5, sin(angle) * radius))
		targets.append(center)
	anchors.append(_endpoint(settings, "end", camera, closing))
	targets.append(center)
	positions.resize(SAMPLES + 1)
	rotations.clear()
	var lifts := PackedFloat32Array()
	lifts.resize(SAMPLES + 1)
	for i in range(SAMPLES + 1):
		var t := float(i) * (anchors.size() - 1) / SAMPLES
		var segment := mini(floori(t), anchors.size() - 2)
		var weight := t - segment
		var point := _curve(anchors, segment, weight)
		positions[i] = point
	for i in range(SAMPLES + 1):
		var minimum := _safe_height(scene, positions[i], clearance)
		for neighbor in [maxi(0, i - 1), mini(SAMPLES, i + 1)]:
			for step in range(1, 9):
				var point := positions[i].lerp(positions[neighbor], float(step) / 8.0)
				minimum = maxf(minimum, _safe_height(scene, point, clearance))
		lifts[i] = maxf(0.0, minimum - positions[i].y)
	for i in range(SAMPLES + 1):
		var lift := 0.0
		for j in range(maxi(0, i - 32), mini(SAMPLES, i + 32) + 1):
			lift = maxf(lift, lifts[j] * (1.0 - smoothstep(0.0, 33.0, absf(i - j))))
		positions[i].y += lift
		var t := float(i) * (anchors.size() - 1) / SAMPLES
		var segment := mini(floori(t), anchors.size() - 2)
		var target := _curve(targets, segment, t - segment)
		var direction := target - positions[i]
		if direction.length_squared() < 0.001:
			direction = Vector3.FORWARD
		var up := Vector3.FORWARD if absf(direction.normalized().dot(Vector3.UP)) > 0.999 else Vector3.UP
		rotations.append(Transform3D(Basis.IDENTITY, positions[i]).looking_at(positions[i] + direction, up).basis.get_rotation_quaternion())
	recommendation.clear()
	for endpoint in ["start", "end"]:
		var at := 0 if endpoint == "start" else SAMPLES
		var original := anchors[0] if endpoint == "start" else anchors[-1]
		if settings[endpoint + "_mode"] != "auto" and positions[at].distance_to(original) > 0.01:
			recommendation[endpoint + "_mode"] = "auto"
		elif settings[endpoint + "_mode"] != "auto":
			var endpoint_rotation := camera.global_basis.get_rotation_quaternion() if settings[endpoint + "_mode"] == "current" else Basis.from_euler(_vector(settings[endpoint + "_rotation"]) * PI / 180.0).get_rotation_quaternion()
			for i in range(65):
				var at_index := i if endpoint == "start" else SAMPLES - i
				rotations[at_index] = endpoint_rotation.slerp(rotations[at_index], smoothstep(0.0, 64.0, i))
	var minimum := 0.0
	for i in range(1, SAMPLES + 1):
		minimum = maxf(minimum, positions[i].distance_to(positions[i - 1]) * SAMPLES / float(settings.max_speed))
		minimum = maxf(minimum, rotations[i].angle_to(rotations[i - 1]) * SAMPLES / MAX_TURN_SPEED)
	# Allow for the speed-up of the eased entry and exit.
	minimum *= 1.5
	duration = score_duration * (float(settings.duration_percent) / 100.0)
	if not is_finite(duration):
		return "The requested flight duration is too large."
	if minimum > duration + 0.0001:
		var percent := ceili(minimum / score_duration * 100.0)
		recommendation["duration_percent"] = float(percent)
	intro = (duration - score_duration) * 0.5
	preparation = maxf(0.0, lead - intro)
	summary = "%d instruments; MIDI %.2f s; flight %.2f s (%.1f%%).\nScore starts %.2f s into the flight; closing flight %.2f s.\nHail preparation before flight: %.2f s. Ringing after the flight is retained with the final camera held.\nOpening reveal, instrument flybys/hovering, full cluster orbit, closing pullback." % [
		instruments.size(), score_duration, duration, settings.duration_percent, intro, intro, preparation]
	var labels := PackedStringArray()
	for instrument in instruments:
		labels.append(instrument.instrument_label)
	summary += "\nInstruments: %s.\nStart (%s): %s; end (%s): %s.\nMaximum speed %.1f m/s; clearance %.1f m." % [
		", ".join(labels), settings.start_mode, anchors[0], settings.end_mode, anchors[-1], settings.max_speed, clearance]
	if not recommendation.is_empty():
		summary += "\n\nRequested constraints conflict:"
		for endpoint in ["start", "end"]:
			if recommendation.has(endpoint + "_mode"):
				summary += "\nThe %s position is below clearance or inside geometry. Recommend Auto %s." % [endpoint, endpoint]
		if recommendation.has("duration_percent"):
			summary += "\nThe path exceeds the speed/turn limit. Recommend duration %.1f%%." % recommendation.duration_percent
	return ""


static func root_aspect(scene: Node) -> float:
	var size := scene.get_viewport().get_visible_rect().size
	return maxf(0.1, size.x / maxf(1.0, size.y))


func pose_at(seconds: float) -> Transform3D:
	var progress := clampf(seconds / duration, 0.0, 1.0)
	if progress < 0.1:
		progress = 0.1 * (10.0 * progress) ** 2 * (2.0 - 10.0 * progress)
	elif progress > 0.9:
		var remaining := 10.0 * (1.0 - progress)
		progress = 1.0 - 0.1 * remaining ** 2 * (2.0 - remaining)
	var sample := progress * SAMPLES
	var index := mini(floori(sample), SAMPLES - 1)
	var weight := sample - index
	return Transform3D(Basis(rotations[index].slerp(rotations[index + 1], weight)), positions[index].lerp(positions[index + 1], weight))


func _safe_height(scene: Node, point: Vector3, clearance: float) -> float:
	var minimum: float = scene.ocean.get_node("Water").global_position.y + clearance
	var island = scene.get_node("Island")
	if island.is_visible_in_tree():
		var local: Vector3 = island.to_local(point)
		var ground: Vector2 = island.ground_at(Vector2(local.x, local.z))
		if is_finite(ground.x):
			minimum = maxf(minimum, island.to_global(Vector3(local.x, ground.x, local.z)).y + clearance)
	for box in obstacles:
		if point.x >= box.position.x and point.x <= box.end.x and point.z >= box.position.z and point.z <= box.end.z:
			minimum = maxf(minimum, box.end.y + 0.1)
	return minimum


static func _bounds(instrument: Node3D) -> AABB:
	var result := AABB(instrument.global_position, Vector3.ONE)
	for mesh in instrument.find_children("*", "MeshInstance3D", true, false):
		if mesh.is_visible_in_tree():
			result = result.merge(mesh.global_transform * mesh.get_aabb())
	return result


static func _endpoint(settings: Dictionary, key: String, camera: Camera3D, automatic: Vector3) -> Vector3:
	if settings[key + "_mode"] == "current":
		return camera.global_position
	if settings[key + "_mode"] == "custom":
		return _vector(settings[key + "_position"])
	return automatic


static func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


static func _curve(points: PackedVector3Array, index: int, weight: float) -> Vector3:
	return points[index].cubic_interpolate(points[index + 1], points[maxi(0, index - 1)], points[mini(points.size() - 1, index + 2)], weight)
