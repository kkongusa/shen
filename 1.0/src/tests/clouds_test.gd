extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func image() -> Image:
	for index in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func difference(a: Image, b: Image) -> float:
	var total := 0.0
	for y in range(0, a.get_height(), 4):
		for x in range(0, a.get_width(), 4):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			total += absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
	return total


func save_image(value: Image, title: String) -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		check(value.save_png(args[0].path_join(title + ".png")) == OK, "save cloud visual evidence")


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var controls = scene.cloud_controls
	var clouds = scene.get_node("Clouds")
	var settings = scene.SettingsFile.new()
	check(clouds.objects.is_empty(), "existing scenes start without added clouds")
	controls.pressed.emit()
	await process_frame
	check(controls.dialog.visible and controls.create_button.is_visible_in_tree(), "cloud editor is accessible")
	controls.create_button.pressed.emit()
	check(clouds.objects.size() == 1 and controls.selected == 0, "create selects a new cloud")
	check(scene.xylophone.bars.is_empty(), "creating a keyboard-sized cloud does not build the disabled instrument")
	check(scene.xylophone.set_enabled(true).is_empty(), "build the actual keyboard to measure its full footprint")
	var keyboard: AABB = scene.xylophone.bar_bounds[0]
	for bounds in scene.xylophone.bar_bounds:
		keyboard = keyboard.merge(bounds)
	var default_size: Vector3 = clouds.objects[0].get_node("Volume").mesh.size
	check(is_equal_approx(default_size.x, keyboard.size.x * 1.2) and default_size.y == 12 and is_equal_approx(default_size.z, keyboard.size.z * 1.2), "new clouds are 1.2 times the actual 88-key width and depth, with height unchanged")
	check(is_equal_approx(controls.size_inputs[0].value, default_size.x), "the width editor preserves the exact default instead of rounding it to half metres")
	check(absf(controls.size_inputs[2].value - default_size.z) <= 0.0005, "the depth editor preserves the default to millimetre precision instead of rounding it to half metres")
	check(scene.xylophone.set_enabled(false).is_empty(), "return the instrument to its original disabled state")
	controls.position_inputs[0].value = -12.5
	controls.position_inputs[1].value = 18.0
	controls.size_inputs[0].value = 28.0
	controls.brightness.value = 4.0
	controls.light_range.value = 30.0
	controls.color.color = Color(0.9, 0.1, 0.2)
	controls.color.color_changed.emit(controls.color.color)
	var first: Node3D = clouds.objects[0]
	check(is_equal_approx(first.position.x, -12.5) and is_equal_approx(first.position.y, 18.0), "position controls move the actual volume")
	check(first.get_node("Volume").mesh.size.x == 28 and first.get_node("Light").position == Vector3.ZERO, "cloud size changes while the light stays at its center")
	check(first.get_node("Light").light_energy == 4.0 and first.get_node("Light").omni_range == 30.0 and first.get_node("Light").light_color.is_equal_approx(controls.color.color), "brightness, range and color update the actual point light")
	controls.create_button.pressed.emit()
	check(clouds.objects.size() == 2, "multiple independent clouds can be created")
	controls.brightness.value = 0.0
	check(first.get_node("Light").light_energy == 4.0, "editing one cloud does not alter another")
	controls._select(0)
	controls.delete_button.pressed.emit()
	check(clouds.objects.size() == 1 and controls.selected == 0 and not is_instance_valid(first.get_parent()), "delete detaches only the selected cloud")

	var score: Node = clouds.emitters[0]
	score.ignore_velocity = true
	score.drop_height = 7.3
	check(score.set_playback_options(true, true, 0.3, 0.7).is_empty() and score.load_file(ProjectSettings.globalize_path("res://demo.mid")).is_empty(), "configure this cloud's own MIDI properties before scene export")
	check(scene.xylophone.set_enabled(true).is_empty(), "enable a reference to calibrate a persistent launch map")
	scene.xylophone.global_rotation = Vector3(0, 0.35, 0)
	scene.xylophone.move_receiver(Vector3(-3.2, 6.1, 14.4))
	for angle in [90.0, -37.0, 0.0, rad_to_deg(0.35)]:
		scene.xylophone.global_rotation.y = deg_to_rad(angle)
		controls.place_target.pressed.emit()
		check(score.cloud.global_basis.is_equal_approx(scene.xylophone.global_basis), "Place above instrument aligns the cloud with the rotated keyboard at %.1f degrees" % angle)
		if angle == 90.0:
			var size: Vector3 = score.cloud.get_node("Volume").mesh.size
			var picked: Dictionary = clouds.pick(score.cloud.to_global(Vector3(size.x * 0.4, 0, size.z + 10)), -score.cloud.global_basis.z)
			check(picked.get("index", -1) == 0, "picking follows the rotated cloud's elongated footprint")
		var play_error: String = score.play()
		check(play_error.is_empty(), "the aligned cloud's drop pattern fits after rotation: " + play_error)
		if play_error.is_empty():
			for trajectory in score.trajectory_plan.paths.values():
				check(Vector2(trajectory.position.x, trajectory.position.z).is_equal_approx(Vector2(trajectory.target.x, trajectory.target.z)) and trajectory.velocity.is_zero_approx(), "rotated placement drops from rest directly above the captured bars")
		score.stop()
	check(score.calibrate().is_empty(), "calibrate a specific mallet instance")
	scene.get_node("Drum").global_transform = scene.xylophone.global_transform
	scene.xylophone.set_enabled(false)
	scene.get_node("Drum").set_enabled(true)
	check(score.set_aimed_trajectories(true).is_empty(), "explicitly select optional aimed trajectories for the round-trip check")
	var path := "user://cloud-settings-%d.json" % scene.get_instance_id()
	var expected: Array = clouds.settings_snapshot()
	var error: String = settings.export_settings(scene, path)
	check(error.is_empty(), "export cloud settings: " + error)
	scene.xylophone.move_receiver(Vector3(10, 4, 20))
	check(scene.get_node("Drum").set_enabled(false).is_empty() and scene.xylophone.set_enabled(true).is_empty(), "change the live receiver before importing its saved state")
	controls._delete()
	error = settings.import_settings(scene, path)
	check(error.is_empty() and JSON.stringify(clouds.settings_snapshot()) == JSON.stringify(expected) and not clouds.any_active(), "cloud geometry, MIDI file, target and playback options round-trip without playing: " + error)
	score = clouds.emitters[0]
	check(score.cloud.global_basis.is_equal_approx(scene.xylophone.global_basis) and score.launch_basis.is_equal_approx(score.cloud.global_basis), "scene import restores cloud orientation and its calibrated frame together")
	check(score.set_aimed_trajectories(false).is_empty() and score.play().is_empty(), "a saved rotated calibration still supports gravity-only playback")
	for trajectory in score.trajectory_plan.paths.values():
		check(Vector2(trajectory.position.x, trajectory.position.z).is_equal_approx(Vector2(trajectory.target.x, trajectory.target.z)), "restored rotated patterns remain directly above their saved strike locations")
	score.stop()
	check(scene.get_node("Drum").enabled and not scene.xylophone.enabled and scene.get_node("Drum").global_transform.is_equal_approx(scene.xylophone.global_transform) and scene.xylophone.global_position.is_equal_approx(Vector3(-3.2, 6.1, 14.4)) and is_equal_approx(scene.xylophone.rotation.y, 0.35), "scene import restores the actual receiver's mode and pose independently of the cloud map")
	scene.get_node("Drum").set_enabled(false)
	var snapshot: Dictionary = settings._snapshot(scene)
	var legacy_map := snapshot.duplicate(true)
	legacy_map.clouds[0].midi.erase("launch_origin")
	legacy_map.clouds[0].midi.erase("launch_rotation")
	legacy_map.clouds[0].midi.erase("aimed_trajectories")
	check(settings._validate(legacy_map, scene).is_empty() and clouds.emitters[0].apply_settings(legacy_map.clouds[0].midi).is_empty() and not clouds.emitters[0].aimed_trajectories and clouds.emitters[0].launch_basis == Basis.IDENTITY, "older saved maps retain their original unrotated calibration frame and default to vertical drops")
	for field in ["launch_origin", "launch_rotation", "aimed_trajectories"]:
		var malformed := snapshot.duplicate(true)
		malformed.clouds[0].midi[field] = 1 if field == "aimed_trajectories" else [0, INF, 0]
		check(not settings._validate(malformed, scene).is_empty(), "invalid cloud trajectory configuration is rejected: " + field)
	for field in ["enabled", "position", "rotation", "sound", "volume"]:
		var malformed := snapshot.duplicate(true)
		malformed.instruments[0][field] = {"enabled": 1, "position": [0, INF, 0], "rotation": [], "sound": 0.5, "volume": -1}[field]
		check(not settings._validate(malformed, scene).is_empty(), "malformed physical receiver state is rejected: " + field)
	for launch_map in [{"060": [0, 1, 0]}, {"60": [0, INF, 0]}, {"60": [0, 1]}, {"128": [0, 1, 0]}]:
		var malformed := snapshot.duplicate(true)
		malformed.clouds[0].midi.launch_map = launch_map
		check(not settings._validate(malformed, scene).is_empty(), "malformed spatial launch maps cannot silently replace a calibration")
	var duplicate_ids := snapshot.duplicate(true)
	duplicate_ids.clouds.append(duplicate_ids.clouds[0].duplicate(true))
	check(settings._validate(duplicate_ids, scene).contains("identity"), "duplicate persistent cloud identities cannot redirect a saved hail source")
	var legacy_cloud := snapshot.duplicate(true)
	legacy_cloud.clouds[0].erase("id")
	legacy_cloud.clouds[0].erase("midi")
	legacy_cloud.clouds[0].erase("rotation")
	check(settings._validate(legacy_cloud, scene).is_empty(), "legacy clouds without persistent identities remain importable")
	clouds.apply_settings(legacy_cloud.clouds)
	check(clouds.objects[0].basis == Basis.IDENTITY, "older clouds without rotation remain axis-aligned")
	for invalid_rotation in [null, [], [0, INF, 0], [0, 0, "yaw"]]:
		var malformed := snapshot.duplicate(true)
		malformed.clouds[0].rotation = invalid_rotation
		check(not settings._validate(malformed, scene).is_empty(), "invalid cloud rotations are rejected before scene application")
	for field in ["target", "file", "include_percussion", "silence_before", "drop_height"]:
		var malformed := snapshot.duplicate(true)
		malformed.clouds[0].midi[field] = {"target": "bad\nidentity", "file": "relative.mid", "include_percussion": 1, "silence_before": -0.1, "drop_height": INF}[field]
		check(not settings._validate(malformed, scene).is_empty(), "malformed cloud MIDI setting is rejected: " + field)
	for invalid in [null, {}, "clouds", [null]]:
		var data: Dictionary = snapshot.duplicate(true)
		data.clouds = invalid
		check(not settings._validate(data, scene).is_empty(), "invalid cloud collections are rejected")
	for field in ["density", "light_energy", "light_range", "seed", "position", "size", "light_color"]:
		var data: Dictionary = snapshot.duplicate(true)
		data.clouds[0][field] = -1.0 if field not in ["position", "size", "light_color"] else [0.0, INF, 0.0]
		check(not settings._validate(data, scene).is_empty(), "invalid cloud field is rejected: " + field)
	scene.take_capture.active = true
	controls.update_controls()
	var before: Array = clouds.settings_snapshot()
	controls._create()
	check(clouds.objects.size() == before.size() + 1, "offline capture permits creating a cloud")
	controls._delete()
	check(not controls.create_button.disabled and controls.brightness.editable and clouds.settings_snapshot() == before, "offline capture permits cloud creation, deletion and editing")
	scene.take_capture.active = false
	controls.update_controls()
	var legacy: Dictionary = snapshot.duplicate(true)
	legacy.erase("clouds")
	legacy.erase("receivers")
	check(settings._validate(legacy, scene).is_empty(), "older settings without clouds remain valid")
	error = settings._apply(scene, legacy, {}, {})
	check(error.is_empty() and clouds.objects.is_empty(), "loading older settings removes current clouds")
	for index in clouds.MAX_CLOUDS:
		controls._create()
	check(controls.create_button.disabled and clouds.create_cloud() == -1, "cloud population has an enforced limit")
	var too_many: Dictionary = snapshot.duplicate(true)
	too_many.clouds = []
	for index in clouds.MAX_CLOUDS + 1:
		too_many.clouds.append(expected[0].duplicate(true))
	check(not settings._validate(too_many, scene).is_empty(), "oversized imported cloud populations are rejected")
	controls.apply_settings([])
	controls._create()
	controls._start_moving()
	scene.get_node("Controls/Panel").hide()
	await process_frame
	check(controls.moving and not controls.dialog.visible, "move-in-view mode releases the editor dialog")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var origin: Vector3 = clouds.objects[0].global_position
	var screen := camera.unproject_position(origin)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = screen
	root.push_input(click, true)
	check(controls.dragging, "clicking the cloud selects it for dragging")
	var motion := InputEventMouseMotion.new()
	motion.position = screen + Vector2(70, 25)
	root.push_input(motion, true)
	check(clouds.objects[0].global_position.distance_to(origin) > 1.0, "mouse drag moves the cloud in the camera-facing plane")
	click.pressed = false
	root.push_input(click, true)
	check(not controls.dragging, "releasing the mouse finishes the drag")
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	root.push_input(escape, true)
	check(not controls.moving, "Escape ends move-in-view mode")
	controls._place()
	check(clouds.objects[0].global_position.distance_to(origin) < 0.01, "place-ahead brings a moved cloud back into view")
	clouds.move_cloud(0, Vector3(1.2345, 15.4321, 25.6789))
	controls._refresh()
	var precise: Vector3 = clouds.objects[0].position
	controls.brightness.value = 3.0
	check(clouds.objects[0].position == precise, "lighting edits do not snap the cloud's dragged position to the coordinate control step")

	# Isolate the volume so pixel differences measure cloud rendering, not ocean animation.
	var original_environment: Environment = scene.mood.world.environment
	var original_sun: float = scene.ocean.get_node("Sun").light_energy
	scene.get_node("Controls").hide()
	scene.get_node("Island").hide()
	scene.ocean.get_node("Water").hide()
	scene.ocean.get_node("Sun").light_energy = 0.0
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.025, 0.04, 0.07)
	sky_material.sky_horizon_color = sky_material.sky_top_color
	sky_material.ground_bottom_color = sky_material.sky_top_color
	sky_material.ground_horizon_color = sky_material.sky_top_color
	sky_material.sky_energy_multiplier = 0.5
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.25
	environment.volumetric_fog_enabled = false
	scene.mood.world.environment = environment
	camera.global_position = Vector3(0, 15, 0)
	camera.look_at(Vector3(0, 15, 35), Vector3.UP)
	controls.apply_settings([])
	var empty := await image()
	controls._create()
	clouds.move_cloud(0, Vector3(0, 15, 35))
	controls._refresh()
	controls.brightness.value = 0.0
	var unlit := await image()
	save_image(unlit, "cloud-unlit")
	var shape_delta := difference(empty, unlit)
	print("Cloud shape pixel difference: ", shape_delta)
	check(shape_delta > 100.0, "the cloud renders as a visible three-dimensional volume")
	controls.color.color = Color(1.0, 0.12, 0.03)
	controls.color.color_changed.emit(controls.color.color)
	controls.brightness.value = 6.0
	var red := await image()
	save_image(red, "cloud-red")
	controls.color.color = Color(0.03, 0.18, 1.0)
	controls.color.color_changed.emit(controls.color.color)
	var blue := await image()
	save_image(blue, "cloud-blue")
	print("Cloud light differences: brightness ", difference(unlit, red), ", color ", difference(red, blue))
	check(difference(unlit, red) > 100.0 and difference(red, blue) > 100.0, "core brightness and color visibly affect the rendered cloud")
	var center := Vector2i(root.size / 2)
	check(red.get_pixelv(center).r > red.get_pixelv(center).b and blue.get_pixelv(center).b > blue.get_pixelv(center).r, "core glow follows the selected light color")
	var occluder := MeshInstance3D.new()
	occluder.mesh = BoxMesh.new()
	occluder.mesh.size = Vector3(30, 24, 1)
	var opaque := StandardMaterial3D.new()
	opaque.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	opaque.albedo_color = Color(0.03, 0.25, 0.06)
	occluder.material_override = opaque
	scene.add_child(occluder)
	occluder.position = Vector3(0, 15, 20)
	clouds.objects[0].hide()
	var solid := await image()
	clouds.objects[0].show()
	check(difference(solid, await image()) < 2.0, "opaque objects in front fully occlude the cloud")
	occluder.position.z = 37
	occluder.mesh.size = Vector3(10, 10, 1)
	clouds.objects[0].hide()
	solid = await image()
	clouds.objects[0].show()
	var embedded := await image()
	var solid_center := solid.get_pixelv(center)
	var cloud_center := embedded.get_pixelv(center)
	check(absf(solid_center.g - cloud_center.g) + absf(solid_center.b - cloud_center.b) > 0.1, "cloud remains visible in front of opaque objects embedded inside it")
	occluder.queue_free()
	await process_frame
	camera.global_position.z = 35
	var inside := await image()
	save_image(inside, "cloud-inside")
	check(inside.get_pixelv(center).b > inside.get_pixelv(center).r + 0.1, "cloud rendering works while the camera is inside the volume")
	camera.global_position.z = 0
	var sphere := MeshInstance3D.new()
	sphere.mesh = SphereMesh.new()
	sphere.mesh.radius = 2.0
	sphere.mesh.height = 4.0
	sphere.position = Vector3(0, 10, 39)
	sphere.material_override = StandardMaterial3D.new()
	scene.add_child(sphere)
	clouds.objects[0].get_node("Volume").hide()
	controls.brightness.value = 0.0
	var dark_sphere := await image()
	controls.brightness.value = 6.0
	var lit_sphere := await image()
	var illumination_delta := difference(dark_sphere, lit_sphere)
	print("Cloud point light pixel difference: ", illumination_delta)
	save_image(dark_sphere, "cloud-sphere-dark")
	save_image(lit_sphere, "cloud-sphere-lit")
	check(illumination_delta > 20.0, "the central point light illuminates actual nearby opaque geometry")
	sphere.queue_free()
	await process_frame
	controls._delete()
	var deleted_delta := difference(empty, await image())
	print("Cloud deletion pixel difference: ", deleted_delta)
	check(deleted_delta < 2.0, "deleting the final cloud removes its visible fog and light")
	scene.mood.world.environment = original_environment
	scene.ocean.get_node("Sun").light_energy = original_sun
	scene.get_node("Island").show()
	scene.ocean.get_node("Water").show()
	controls._create()
	var island: Node3D = scene.get_node("Island")
	var location := island.global_position + Vector3(0, 23, -35)
	clouds.move_cloud(0, location)
	camera.global_position = location + Vector3(25, 4, -40)
	camera.look_at(location, Vector3.UP)
	save_image(await image(), "cloud-daylight")
	scene.get_node("Controls").show()
	controls._refresh()
	controls.pressed.emit()
	var editor := await image()
	check(controls.color.get_global_rect().end.y < controls.dialog.get_visible_rect().end.y, "cloud editor keeps light controls within its window")
	save_image(editor, "cloud-editor")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	scene.queue_free()
	await process_frame
	print("Cloud objects: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
