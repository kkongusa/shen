extends Node3D

signal collided(stone: RigidBody3D, receiver: Node3D, note: int)

const PreferencesFile = preload("res://preferences_file.gd")
const RECEIVER_LAYER := 1 << 8
const HAIL_LAYER := 1 << 9
const RADIUS := 0.09
const MAX_HAIL := 192
const LIFETIME := 8.0
const HIT_LINGER := 0.15
const MAX_FLIGHT := 6.0
const MAX_SIDEWAYS_SPEED := 20.0
const TAIL_FADE_SECONDS := 0.05
const COMET_METERS_PER_SECOND := 2.0
const MAX_COMET_DURATION := 86400.0
const APPEARANCE_DEFAULTS := {
	"color": PreferencesFile.DEFAULTS.hail_color,
	"brightness": PreferencesFile.DEFAULTS.hail_brightness,
	"size": PreferencesFile.DEFAULTS.hail_size,
}

@onready var water: Node3D = $"../Ocean/Water"
@onready var clouds = $"../Clouds"

var bodies: Array[RigidBody3D] = []
var available: Array[RigidBody3D] = []
var allocated := 0
var next_launch_id := 0
var ice_mesh: SphereMesh
var ice_material: StandardMaterial3D
var ice_shape: SphereShape3D
var ice_physics: PhysicsMaterial
var comet_mesh: CylinderMesh
var comet_material: StandardMaterial3D
var comets: Dictionary = {}
var replay_comets: Dictionary = {}
var preview_paused := false
var replaying := false
# Each stone stops colliding after its first hit, so it cannot bounce back onto a key.
var single_hit := false
var full_ring_out: bool = PreferencesFile.DEFAULTS.full_ring_out
var respect_note_length: bool = PreferencesFile.DEFAULTS.respect_note_length
var quiet_threshold_db: float = PreferencesFile.DEFAULTS.quiet_threshold_db
var quiet_hold_seconds: float = PreferencesFile.DEFAULTS.quiet_hold_seconds
var appearance: Dictionary = APPEARANCE_DEFAULTS.duplicate(true)


static func appearance_from_preferences(values: Dictionary) -> Dictionary:
	var result := {"color": values.hail_color.duplicate(), "brightness": values.hail_brightness, "size": values.hail_size}
	if values.get("hail_comet", false):
		result.comet = true
	return result


static func validate_appearance(data: Variant) -> String:
	if not data is Dictionary or not PreferencesFile.valid_color(data.get("color")):
		return "Invalid hail appearance color."
	if not data.get("comet", false) is bool:
		return "Invalid MIDI comet appearance."
	for key in ["brightness", "size"]:
		var value: Variant = data.get(key)
		var bounds: Array = PreferencesFile.RANGES["hail_" + key]
		if not (value is float or value is int) or not is_finite(float(value)):
			return "Invalid hail " + key + "."
		if value < bounds[0] or value > bounds[1] or not is_equal_approx(float(value), snappedf(float(value), bounds[2])):
			return "Hail %s is outside its supported range or step." % key
	return ""


func apply_appearance(data: Dictionary) -> String:
	var error := validate_appearance(data)
	if not error.is_empty():
		return error
	appearance = data.duplicate(true)
	if not appearance.get("comet", false):
		_clear_comets()
	_update_appearance()
	return ""


func _update_appearance() -> void:
	if comet_material != null:
		var color := Color(appearance.color[0], appearance.color[1], appearance.color[2])
		comet_material.albedo_color = Color(color.r, color.g, color.b, 0.7)
		comet_material.emission = color
	if ice_material == null:
		return
	var color := Color(appearance.color[0], appearance.color[1], appearance.color[2])
	ice_material.albedo_color = color
	ice_material.emission_enabled = appearance.brightness > 0.0
	ice_material.emission = color
	ice_material.emission_energy_multiplier = appearance.brightness
	ice_mesh.radius = RADIUS * appearance.size
	ice_mesh.height = RADIUS * appearance.size * 2.0


func _new_comet_mesh() -> MeshInstance3D:
	if comet_mesh == null:
		comet_mesh = CylinderMesh.new()
		comet_mesh.top_radius = 0.0
		comet_mesh.bottom_radius = 1.0
		comet_mesh.height = 1.0
		comet_mesh.radial_segments = 12
		comet_material = StandardMaterial3D.new()
		comet_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		comet_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		comet_material.emission_enabled = true
		comet_material.emission_energy_multiplier = 1.0
		_update_appearance()
	var visual := MeshInstance3D.new()
	visual.mesh = comet_mesh
	visual.material_override = comet_material
	add_child(visual)
	return visual


func _position_comet(visual: MeshInstance3D, position: Vector3, direction: Vector3, length: float) -> void:
	var basis := Basis(Quaternion(Vector3.UP, direction))
	basis = basis * Basis.from_scale(Vector3(RADIUS * float(appearance.size), length, RADIUS * float(appearance.size)))
	visual.global_transform = Transform3D(basis, position + direction * length * 0.5)


func start_comet(stone: RigidBody3D, duration: float, direction: Vector3) -> void:
	if not appearance.get("comet", false) or duration <= 0.0:
		return
	var id: String = stone.get_meta("launch_id")
	var visual := _new_comet_mesh()
	var unit := direction.normalized() if direction.length_squared() > 0.000001 else Vector3.UP
	comets[id] = {"visual": visual, "stone": stone, "emitter": owner_of(stone),
		"position": stone.global_position, "direction": unit, "remaining": duration, "hit": false}
	_position_comet(visual, stone.global_position, unit, duration * COMET_METERS_PER_SECOND)


func _clear_comets(emitter: Node = null) -> void:
	for id in comets.keys():
		if emitter == null or comets[id].emitter == emitter:
			comets[id].visual.queue_free()
			comets.erase(id)
	if emitter == null:
		for visual in replay_comets.values():
			visual.queue_free()
		replay_comets.clear()


func comet_snapshot() -> Array:
	var result := []
	for id in comets:
		var comet: Dictionary = comets[id]
		var position: Vector3 = comet.position
		var direction: Vector3 = comet.direction
		result.append([id, position.x, position.y, position.z, direction.x, direction.y, direction.z,
			float(comet.remaining) * COMET_METERS_PER_SECOND])
	return result


func replay_comet_snapshot(items: Array) -> void:
	var keep := {}
	for item in items:
		var id: String = item[0]
		keep[id] = true
		if not replay_comets.has(id):
			replay_comets[id] = _new_comet_mesh()
		_position_comet(replay_comets[id], Vector3(item[1], item[2], item[3]),
			Vector3(item[4], item[5], item[6]), float(item[7]))
	for id in replay_comets.keys():
		if not keep.has(id):
			replay_comets[id].queue_free()
			replay_comets.erase(id)


static func owner_of(node: Node) -> Node:
	return node.get_meta("emitter") if node.has_meta("emitter") else null


func receivers() -> Array[Node]:
	var result: Array[Node] = []
	for receiver in get_tree().get_nodes_in_group("hail_receivers"):
		if receiver.get_parent() == get_parent():
			result.append(receiver)
	return result


func reserved(except: Node = null) -> int:
	var count := 0
	for emitter in clouds.emitters + clouds.canopy_lanes:
		if emitter != except and emitter.active:
			count += emitter.hail_budget
	for stone in bodies:
		var emitter := owner_of(stone)
		if (except == null or emitter != except) and (not is_instance_valid(emitter) or not emitter.active):
			count += 1
	return count


func plan(points: Dictionary, cloud: Node3D, step: float, gravity: float, origin: Vector3, aimed: bool = false, pattern_basis: Basis = Basis.IDENTITY, vertical_world: bool = false, fitted: Dictionary = {}) -> Dictionary:
	var direction: Vector3 = ProjectSettings.get_setting("physics/3d/default_gravity_vector", Vector3.DOWN)
	if points.is_empty():
		return {"error": "Calibrate a launch map before playing MIDI."}
	if gravity <= 0 or not is_finite(gravity) or not direction.is_equal_approx(Vector3.DOWN) or not is_equal_approx(Engine.time_scale, 1.0):
		return {"error": "Hail choreography requires downward gravity and normal simulation speed."}
	var size: Vector3 = fitted.get("size", cloud.get_node("Volume").mesh.size)
	var transform := Transform3D(fitted.get("basis", Basis.IDENTITY), fitted.position) if not fitted.is_empty() else cloud.global_transform
	if vertical_world:
		aimed = false
	var paths := {}
	var height := INF
	var water_height := INF
	var inverse_basis := pattern_basis.inverse()
	for note in points:
		var target: Vector3 = points[note]
		var local := inverse_basis * (target - origin) - Vector3.UP * size.y * 0.12
		if vertical_world:
			local = transform.affine_inverse() * target
			local.y = -size.y * 0.12
		if aimed:
			local = cloud.to_local(target)
			local = Vector3(clampf(local.x, -size.x * 0.25, size.x * 0.25), -size.y * 0.12, clampf(local.z, -size.z * 0.25, size.z * 0.25))
		elif absf(local.x) > size.x * 0.5 or absf(local.y) > size.y * 0.5 or absf(local.z) > size.z * 0.5:
			return {"error": "The drop pattern does not fit inside this cloud. Enlarge it or enable aimed trajectories."}
		var start := transform * local
		if vertical_world:
			start.x = target.x
			start.z = target.z
		height = minf(height, start.y - target.y)
		water_height = minf(water_height, start.y - water.global_position.y - RADIUS)
		paths[note] = {"position": start, "target": target}
	if not aimed:
		if water_height < 0.5:
			return {"error": "The cloud's emission region must be at least 0.5 m above water."}
		if height < 0.5:
			height = water_height
	if height < 0.5:
		return {"error": "The cloud's emission region must be at least 0.5 m above its launch map. Place the cloud above its instrument or water reference."}
	var fall_steps := (sqrt(1.0 + 8.0 * height / (gravity * step * step)) - 1.0) * 0.5
	var steps := maxi(4, floori(fall_steps) if aimed else ceili(fall_steps))
	if (steps + 1) * step > MAX_FLIGHT:
		return {"error": "Cloud hail flight exceeds 6 seconds. Lower the cloud before playing."}
	var fall := 0.5 * gravity * step * step * steps * (steps + 1)
	var airtime := (steps + 1) * step
	for note in paths:
		var path: Dictionary = paths[note]
		path.velocity = (path.target - path.position + Vector3.UP * fall) / (steps * step) if aimed else Vector3.ZERO
		if not aimed:
			var distance: float = path.position.y - path.target.y
			if vertical_world and distance < 0.5:
				return {"error": "Rain Canopy emission must be above every assigned instrument."}
			if distance < 0.5:
				distance = path.position.y - water.global_position.y - RADIUS + 0.01
			path.fall_steps = (sqrt(1.0 + 8.0 * distance / (gravity * step * step)) - 1.0) * 0.5
			if vertical_world and (ceili(path.fall_steps) + 1) * step > MAX_FLIGHT:
				return {"error": "Rain Canopy hail exceeds 6 seconds of flight for an assigned instrument."}
		var velocity: Vector3 = path.velocity
		if Vector2(velocity.x, velocity.z).length() > MAX_SIDEWAYS_SPEED:
			return {"error": "The cloud is too far sideways for its launch map. Place it above its instrument or water reference to recalibrate."}
		var distance := maxf(0.0, path.position.y - water.global_position.y - RADIUS)
		var water_time := (velocity.y + sqrt(velocity.y * velocity.y + 2.0 * gravity * distance)) / gravity
		airtime = maxf(airtime, minf(LIFETIME, water_time + step * 2.0))
	return {"paths": paths, "steps": steps, "time": (steps + 1) * step, "step": step, "gravity": gravity, "airtime": airtime, "aimed": aimed}


func _new_stone() -> RigidBody3D:
	if ice_mesh == null:
		ice_mesh = SphereMesh.new()
		ice_mesh.radius = RADIUS
		ice_mesh.height = RADIUS * 2.0
		ice_material = StandardMaterial3D.new()
		ice_material.roughness = 0.18
		ice_material.metallic = 0.15
		_update_appearance()
		ice_shape = SphereShape3D.new()
		ice_shape.radius = RADIUS
		ice_physics = PhysicsMaterial.new()
		ice_physics.bounce = 0.08
		ice_physics.friction = 0.6
	var stone := RigidBody3D.new()
	stone.freeze = true
	stone.collision_layer = 0
	stone.collision_mask = 0
	stone.continuous_cd = true
	stone.contact_monitor = true
	stone.max_contacts_reported = 4
	stone.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	stone.linear_damp = 0.0
	stone.physics_material_override = ice_physics
	var collision := CollisionShape3D.new()
	collision.shape = ice_shape
	stone.add_child(collision)
	var ice := MeshInstance3D.new()
	ice.mesh = ice_mesh
	ice.material_override = ice_material
	stone.add_child(ice)
	stone.body_entered.connect(_contact.bind(stone))
	add_child(stone)
	allocated += 1
	return stone


func spawn(location: Vector3, velocity: Vector3 = Vector3.ZERO, midi_velocity: int = 0, emitter: Node = null) -> RigidBody3D:
	if bodies.size() >= MAX_HAIL:
		var error := "Hail pool exhausted (%d active stones)." % MAX_HAIL
		push_error(error)
		get_parent().status.text = error
		return null
	var stone: RigidBody3D = available.pop_back() if not available.is_empty() else _new_stone()
	next_launch_id += 1
	stone.set_meta("launch_id", str(next_launch_id))
	stone.mass = 2.8 * (float(midi_velocity) / 127.0 if midi_velocity > 0 else 1.0)
	if midi_velocity > 0:
		stone.set_meta("midi_velocity", midi_velocity)
	if emitter != null:
		stone.set_meta("emitter", emitter)
	stone.set_meta("age", 0.0)
	stone.set_meta("incoming_speed", velocity.length())
	stone.set_meta("sounded", false)
	stone.global_transform = Transform3D(Basis.IDENTITY, location)
	stone.contact_monitor = true
	stone.collision_layer = 0 if replaying else HAIL_LAYER
	stone.collision_mask = 0 if replaying else RECEIVER_LAYER
	stone.freeze = replaying
	stone.sleeping = false
	stone.linear_velocity = velocity
	stone.angular_velocity = Vector3.ZERO
	stone.show()
	bodies.append(stone)
	return stone


func release(stone: RigidBody3D) -> void:
	if not bodies.has(stone):
		return
	var id: String = stone.get_meta("launch_id")
	if comets.has(id) and not comets[id].hit:
		comets[id].visual.queue_free()
		comets.erase(id)
	bodies.erase(stone)
	stone.freeze = true
	stone.collision_layer = 0
	stone.collision_mask = 0
	# Reset overlap bookkeeping so an immediate relaunch can hit the same bar.
	stone.contact_monitor = false
	stone.hide()
	stone.linear_velocity = Vector3.ZERO
	stone.angular_velocity = Vector3.ZERO
	for key in stone.get_meta_list():
		stone.remove_meta(key)
	available.append(stone)


func drop(locations: Array[Vector3]) -> String:
	if preview_paused:
		return "Resume the preview before dropping hail."
	if locations.is_empty():
		return "Choose at least one drop location."
	if reserved() + locations.size() > MAX_HAIL:
		return "Hail limit reached (%d). Clear hail or wait for old stones to disappear." % MAX_HAIL
	for location in locations:
		spawn(location)
	return ""


func launch(note: int, plan_data: Dictionary, elapsed: int, velocity: int, emitter: Node) -> RigidBody3D:
	var path: Dictionary = plan_data.paths[note]
	# A zero custom lead-in may start at contact, but never beyond the first fall.
	var advanced := minf(elapsed, path.fall_steps) if not plan_data.aimed else float(elapsed)
	var fall: float = 0.5 * plan_data.gravity * plan_data.step * plan_data.step * advanced * (advanced + 1)
	var location: Vector3 = path.position + path.velocity * (advanced * plan_data.step) + Vector3.DOWN * fall
	var motion: Vector3 = path.velocity + Vector3.DOWN * (plan_data.gravity * plan_data.step * advanced)
	return spawn(location, motion, velocity, emitter)


func _contact(body: Node, stone: RigidBody3D) -> void:
	if replaying or not bodies.has(stone) or stone.get_meta("sounded") or not body.has_meta("hail_receiver"):
		return
	var receiver: Node3D = body.get_meta("hail_receiver")
	var speed: float = stone.get_meta("incoming_speed")
	if not is_instance_valid(receiver) or not receiver.enabled or speed < 0.2:
		return
	stone.set_meta("sounded", true)
	stone.set_meta("hit_age", stone.get_meta("age"))
	var id: String = stone.get_meta("launch_id")
	if comets.has(id):
		comets[id].hit = true
		comets[id].position = stone.global_position
		comets[id].stone = null
	var velocity: int = stone.get_meta("midi_velocity", clampi(roundi(speed / 12.0 * 127.0), 1, 127))
	var note: int = receiver.receive_hail(body, stone, speed, velocity)
	var emitter := owner_of(stone)
	var wrong_receiver: bool = stone.has_meta("target_instrument") and not receiver.instrument_id.is_empty() and receiver.instrument_id != stone.get_meta("target_instrument")
	if stone.has_meta("deferred_impact") and not receiver.deferred_impact_resolved.is_connected(_resolve_deferred_impact):
		receiver.deferred_impact_resolved.connect(_resolve_deferred_impact)
	if is_instance_valid(emitter) and (wrong_receiver or not stone.has_meta("deferred_impact")):
		emitter.on_impact(stone, -1 if wrong_receiver else note, velocity)
	collided.emit(stone, receiver, note)


func _resolve_deferred_impact(emitter: Node, launch_id: String, note: int, velocity: int, played: bool) -> void:
	if not is_instance_valid(emitter):
		return
	if played:
		emitter.on_impact_id(launch_id, note, velocity)
	else:
		emitter.on_expired_id(launch_id)


func _physics_process(delta: float) -> void:
	if preview_paused:
		return
	for id in comets.keys():
		var comet: Dictionary = comets[id]
		if not is_instance_valid(comet.emitter):
			comet.visual.queue_free()
			comets.erase(id)
			continue
		if comet.emitter.paused:
			continue
		if comet.hit:
			comet.remaining = maxf(0.0, float(comet.remaining) - delta)
			if comet.remaining <= 0.0:
				comet.visual.queue_free()
				comets.erase(id)
				continue
		else:
			comet.position = comet.stone.global_position
		_position_comet(comet.visual, comet.position, comet.direction, float(comet.remaining) * COMET_METERS_PER_SECOND)
	for receiver in receivers():
		receiver.update_fades(delta)
	for index in range(bodies.size() - 1, -1, -1):
		var stone := bodies[index]
		if stone.freeze:
			continue
		var age: float = stone.get_meta("age") + delta
		stone.set_meta("age", age)
		if single_hit and stone.has_meta("hit_age"):
			stone.collision_layer = 0
			stone.collision_mask = 0
		if not stone.get_meta("sounded"):
			stone.set_meta("incoming_speed", maxf(stone.get_meta("incoming_speed"), stone.linear_velocity.length()))
		var spent := stone.has_meta("hit_age") and age >= float(stone.get_meta("hit_age")) + HIT_LINGER
		if spent or age >= LIFETIME or stone.global_position.y < water.global_position.y - 5.0:
			var emitter := owner_of(stone)
			if is_instance_valid(emitter):
				emitter.on_expired(stone)
			release(stone)


func set_paused(value: bool) -> void:
	preview_paused = value
	refresh_pause()


func refresh_pause() -> void:
	if replaying:
		return
	for stone in bodies:
		var emitter := owner_of(stone)
		var value: bool = preview_paused or (is_instance_valid(emitter) and emitter.paused)
		if value == stone.freeze:
			continue
		if value:
			stone.set_meta("paused_linear", stone.linear_velocity)
			stone.set_meta("paused_angular", stone.angular_velocity)
			stone.freeze = true
		else:
			stone.freeze = false
			stone.linear_velocity = stone.get_meta("paused_linear")
			stone.angular_velocity = stone.get_meta("paused_angular")
	for receiver in receivers():
		receiver.refresh_pause()


func begin_replay() -> void:
	clear()
	replaying = true
	set_physics_process(false)


func clear_emitter(emitter: Node, clear_tails: bool = true) -> void:
	if clear_tails:
		_clear_comets(emitter)
	for index in range(bodies.size() - 1, -1, -1):
		var stone := bodies[index]
		if owner_of(stone) == emitter:
			release(stone)
	for receiver in receivers():
		receiver.clear_emitter(emitter)


func has_ringing(emitter: Node) -> bool:
	for receiver in receivers():
		if receiver.has_ringing(emitter):
			return true
	return false


func ringing_peak(emitter: Node) -> float:
	var peak := 0.0
	for receiver in receivers():
		peak += receiver.ringing_peak(emitter)
	return peak


func quiet_tail_state(emitter: Node) -> Dictionary:
	var level := 0.0
	var hold := 0.0
	for receiver in receivers():
		if not receiver.has_ringing(emitter):
			continue
		var threshold: float = receiver.quiet_threshold_db if receiver.quiet_tail_override else quiet_threshold_db
		var seconds: float = receiver.quiet_hold_seconds if receiver.quiet_tail_override else quiet_hold_seconds
		level += receiver.ringing_peak(emitter) / db_to_linear(threshold)
		hold = maxf(hold, seconds)
	return {"level": level, "hold": hold}


func fade_emitter(emitter: Node) -> void:
	for receiver in receivers():
		receiver.fade_emitter(emitter, TAIL_FADE_SECONDS)


func clear() -> void:
	clouds.stop_all()
	_clear_comets()
	for stone in bodies.duplicate():
		release(stone)
	for receiver in receivers():
		receiver.cancel_pending_impacts()
		receiver.fades.clear()
		receiver.releases.clear()
		for voice in receiver.voices:
			voice.stop()
