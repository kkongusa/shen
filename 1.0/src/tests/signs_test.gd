extends SceneTree

const SettingsFile = preload("res://settings_file.gd")
const Signs = preload("res://signs.gd")

var failures := 0
var evidence := ""


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func wait(frames: int = 5) -> void:
	for index in frames:
		await process_frame


func save_frame(name: String) -> void:
	await wait(20)
	await RenderingServer.frame_post_draw
	if not evidence.is_empty():
		check(root.get_texture().get_image().save_png(evidence.path_join("signs-" + name + ".png")) == OK, "save evidence")


func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--evidence="):
			evidence = argument.trim_prefix("--evidence=")
	var app = load("res://waves1.tscn").instantiate()
	app.preferences_path = "user://signs_test.cfg"
	DirAccess.remove_absolute(app.preferences_path)
	root.add_child(app)
	await wait(30)
	var signs = app.signs
	var controls = app.sign_controls
	var camera: Camera3D = app.ocean.get_node("Camera")

	# Click-to-place through the same ray path the mouse uses.
	var spots: Array[Vector3] = []
	for radius in range(80, 2, -1):
		for step in 24:
			var offset := Vector3(radius, 0, 0).rotated(Vector3.UP, TAU * step / 24.0)
			var hit: Dictionary = Signs.Bonfire.ground_position(app, app.get_node("Island").global_position + offset)
			if hit.has("position") and spots.all(func(other): return other.distance_to(hit.position) > 6.0) and spots.size() < 2:
				spots.append(hit.position)
	check(spots.size() == 2, "find dry beach ground")
	for index in 2:
		controls._place(["frame", "post"][index])
		check(controls.placing, "placement mode starts")
		var error: String = controls.place_ray(spots[index] + Vector3.UP * 30.0, Vector3.DOWN)
		check(error.is_empty(), "place sign: " + error)
		controls.placing = false
	check(signs.records.size() == 2, "two signs placed")

	var source := Image.create(1600, 1000, false, Image.FORMAT_RGB8)
	source.fill(Color(0.2, 0.5, 0.9))
	source.fill_rect(Rect2i(500, 250, 600, 500), Color(0.95, 0.7, 0.3))
	var source_path := ProjectSettings.globalize_path("user://signs_source.jpg")
	source.save_jpg(source_path)
	for id in ["sign-1", "sign-2"]:
		controls.selected = id
		controls.choose_photo(source_path)
		check(not signs.record(id).image.is_empty(), "photo imported")
	DirAccess.remove_absolute(source_path)
	check(signs.set_parameter("sign-2", "text", "Happy 7th Birthday, Maya!").is_empty(), "set message")
	var photo: MeshInstance3D = signs.nodes["sign-1"].get_node("Photo")
	var texture: Texture2D = photo.material_override.albedo_texture
	check(texture.get_width() == Signs.MAX_IMAGE_SIDE and texture.get_height() == 640, "large photo is scaled down")
	check(signs.set_parameter("sign-1", "turn", 1).is_empty(), "turn photo")
	photo = signs.nodes["sign-1"].get_node("Photo")
	check(photo.mesh.size.y > photo.mesh.size.x, "turned photo becomes portrait")
	signs.set_parameter("sign-1", "turn", 0)
	check(signs.nodes["sign-2"].get_node("Message").text == "Happy 7th Birthday, Maya!", "message shown")
	check(signs.nodes["sign-2"].has_node("Photo"), "post sign holds photo and message")

	var bad := signs.settings_snapshot() as Array
	bad[0].image = "../../outside.png"
	check(not signs.apply_settings(bad).is_empty(), "reject picture paths outside the sign folder")
	check(signs.set_parameter("sign-1", "size", 99.0) != "", "reject oversize scale")

	# Move / rotate: turn, undo and reject leaving the beach.
	app.transform_tool.open_object("sign", "sign-1")
	var targets = app.transform_tool.targets
	var target: Dictionary = app.transform_tool.selected
	check(target.get("kind") == "sign", "sign is selectable in Move / rotate")
	var before: Dictionary = targets.snapshot(target)
	var pose: Transform3D = before.pose
	pose.basis = Basis(Vector3.UP, 0.5) * pose.basis
	check(targets.apply(target, pose).is_empty(), "rotate sign")
	check(not is_equal_approx(signs.record("sign-1").heading, controls._heading_to_camera(spots[0])), "heading changed")
	check(targets.apply(target, before.pose, before).is_empty(), "undo rotation")
	pose = before.pose
	pose.origin.x += 5000.0
	check(not targets.apply(target, pose).is_empty(), "sign cannot move off the beach")
	app.transform_tool.close_tool()

	# Saved scenes and offline renders use the same snapshot.
	var settings := SettingsFile.new()
	var snapshot: Dictionary = settings._snapshot(app)
	check(settings._validate(snapshot, app).is_empty(), "scene with signs validates")
	var saved: Array = signs.settings_snapshot()
	check(signs.remove_sign("sign-1").is_empty() and signs.get_child_count() == 1, "remove sign")
	check(settings._apply(app, JSON.parse_string(JSON.stringify(snapshot, "", true, true)), {}, {}).is_empty(), "restore scene")
	check(signs.records.size() == 2 and signs.nodes["sign-1"].has_node("Photo"), "signs restored with photos")
	controls.selected = "sign-1"
	app.general_settings.save_menu("signs", app.general_settings.default_buttons.signs)
	var loaded: Dictionary = app.general_settings.preferences.load_preferences(app.preferences_path)
	check(loaded.get("menus", {}).get("signs", []).size() == saved.size(), "signs saved as default: " + str(loaded.get("error", "")))

	# Look at both signs from in front for visual review.
	app.get_node("Controls").visible = false
	for index in 2:
		var id: String = "sign-%d" % (index + 1)
		var node: Node3D = signs.nodes[id]
		var eye := node.global_position + node.global_basis.z.normalized() * 6.5 + Vector3.UP * 2.2
		camera.look_at_from_position(eye, node.global_position + Vector3.UP * 1.8)
		await save_frame(signs.record(id).style)
	app.get_node("Controls").visible = true
	controls.pressed.emit()
	await save_frame("window")

	DirAccess.remove_absolute(app.preferences_path)
	app.queue_free()
	await wait()
	if failures == 0:
		print("SIGNS TEST PASSED")
	quit(1 if failures else 0)
