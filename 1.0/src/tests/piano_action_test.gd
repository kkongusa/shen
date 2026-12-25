extends SceneTree

var failures := 0
var strikes := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func make_stone(world: Node3D, action: Node3D, height: float = 2.0) -> RigidBody3D:
	var stone := RigidBody3D.new()
	stone.mass = 2.8
	stone.collision_layer = action.HAIL_LAYER
	stone.collision_mask = action.KEY_LAYER
	stone.position = Vector3(0, height, 0.8)
	stone.continuous_cd = true
	var collider := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.09
	collider.shape = sphere
	stone.add_child(collider)
	world.add_child(stone)
	return stone


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var action = preload("res://piano_action.gd").new()
	world.add_child(action)
	action.string_struck.connect(func(_speed: float): strikes += 1)
	action.key.contact_monitor = true
	action.key.max_contacts_reported = 4
	action.key.body_entered.connect(func(body: Node):
		if body is RigidBody3D and not body.has_meta("armed"):
			body.set_meta("armed", true)
			action.arm()
	)
	for index in 10:
		await physics_frame
	check(strikes == 0, "an untouched action is silent")

	var stone := make_stone(world, action)
	var key_moved := false
	var hammer_moved := false
	for index in 120:
		await physics_frame
		key_moved = key_moved or absf(action.key.rotation.x) > 0.005
		hammer_moved = hammer_moved or absf(action.hammer.rotation.x) > 0.005
		if index == 60:
			stone.queue_free()
	check(key_moved, "a falling rigid body physically moves the key")
	check(hammer_moved, "the moving key drives the hinged hammer")
	check(strikes == 1, "one key press produces one hammer-string impact")
	for index in 120:
		await physics_frame
	stone = make_stone(world, action)
	for index in 120:
		await physics_frame
		if index == 60:
			stone.queue_free()
	check(strikes == 2, "a second physical press produces another impact")
	for index in 120:
		await physics_frame
	stone = make_stone(world, action, 8.0)
	for index in 180:
		await physics_frame
		if index == 120:
			stone.queue_free()
	check(strikes == 3, "a high drop produces one impact rather than tunneling or retriggering (got %d)" % strikes)
	for index in 180:
		await physics_frame
	stone = make_stone(world, action, 0.6)
	for index in 120:
		await physics_frame
		if index == 60:
			stone.queue_free()
	check(strikes == 4, "a low drop also produces an impact (got %d)" % strikes)
	world.queue_free()
	print("Piano action: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
