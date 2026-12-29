extends SceneTree

const Action = preload("res://piano_action.gd")
const SHARPS := [1, 3, 6, 8, 10]

var failures := 0
var hits := {}
var targets := {}


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var actions := []
	var white_index := 0
	for note in range(21, 109):
		var sharp := note % 12 in SHARPS
		var action := Action.new()
		action.sharp = sharp
		action.position = Vector3((white_index - (0.5 if sharp else 0.0)) * 0.234, 0.12 if sharp else 0.0, 0)
		if not sharp:
			white_index += 1
		world.add_child(action)
		action.key.contact_monitor = true
		action.key.max_contacts_reported = 8
		action.key.body_entered.connect(func(body: Node):
			if body is RigidBody3D and body.has_meta("target") and not body.has_meta("claimed"):
				body.set_meta("claimed", true)
				targets[int(body.get_meta("target"))] = note
				action.arm()
		)
		action.string_struck.connect(func(_speed: float): hits[note] = int(hits.get(note, 0)) + 1)
		actions.append(action)
	for index in 10:
		await physics_frame
	for index in actions.size():
		var action: Node3D = actions[index]
		var stone := RigidBody3D.new()
		stone.mass = 2.8
		stone.collision_layer = Action.HAIL_LAYER
		stone.collision_mask = Action.KEY_LAYER
		stone.continuous_cd = true
		stone.position = action.position + Vector3(0, 2, 0.3 if action.sharp else 0.8)
		stone.set_meta("target", index + 21)
		var collision := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.09
		collision.shape = sphere
		stone.add_child(collision)
		world.add_child(stone)
	for index in 120:
		await physics_frame
	for note in range(21, 109):
		check(targets.get(note, -1) == note, "hail reaches the intended key %d, got %s" % [note, targets.get(note, "no contact")])
		check(hits.get(note, 0) == 1, "key %d causes exactly one physical hammer impact, got %d" % [note, hits.get(note, 0)])
	world.queue_free()
	await process_frame
	await _check_rotated_key_stability()
	print("Piano keyboard physics: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)


func _check_rotated_key_stability() -> void:
	var world := Node3D.new()
	root.add_child(world)
	world.position = Vector3(-85.973846, -3.23, 143.153686)
	world.rotation.y = 2.61799001693726
	var action := Action.new()
	action.sharp = true
	action.position = Vector3(0, 7.22, 2.1)
	world.add_child(action)
	action.key.contact_monitor = true
	action.key.max_contacts_reported = 8
	var contacts := [0]
	var strikes := [0]
	action.key.body_entered.connect(func(_body): contacts[0] += 1; action.arm())
	action.string_struck.connect(func(_speed: float): strikes[0] += 1)
	for frame in 20:
		await physics_frame
	var stone := RigidBody3D.new()
	stone.mass = 2.0
	stone.collision_layer = Action.HAIL_LAYER
	stone.collision_mask = Action.KEY_LAYER
	stone.continuous_cd = true
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.09
	shape.shape = sphere
	stone.add_child(shape)
	root.add_child(stone)
	stone.global_position = action.to_global(Vector3(0, 3, 0.3))
	stone.linear_velocity = Vector3.DOWN * 40.0
	var contact_frames := 0
	var peak_tilt := 0.0
	var peak_key_motion := 0.0
	for frame in 180:
		await physics_frame
		peak_tilt = maxf(peak_tilt, Vector2(action.key.rotation.y, action.key.rotation.z).length())
		peak_key_motion = maxf(peak_key_motion, absf(action.key.rotation.x))
		if contacts[0] > 0 and is_instance_valid(stone):
			contact_frames += 1
			if contact_frames >= 9:
				stone.queue_free()
	check(contacts[0] > 0 and strikes[0] > 0 and peak_key_motion > 0.005, "fast hail physically moves the rotated key and strikes its string")
	check(peak_tilt < 0.1, "a struck key stays aligned with its hinge at a distant, rotated placement (off-axis tilt %.3f rad)" % peak_tilt)
	if is_instance_valid(stone):
		stone.queue_free()
	world.queue_free()
