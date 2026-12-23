extends SceneTree

var failures := 0
var hits: Dictionary = {}


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func ticks(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame


func _run() -> void:
	var original_buses := AudioServer.bus_count
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.ocean.get_node("Water").map_size = 128
	scene.island_controls.enabled.button_pressed = false
	var manager = scene.get_node("Instruments")
	var controls = scene.xylophone_controls
	var clouds = scene.get_node("Clouds")
	var hail = scene.get_node("Hail")
	manager.struck.connect(func(id: String, _note: int, _speed: float): hits[id] = hits.get(id, 0) + 1)
	var ids: Array[String] = []
	var buses: Dictionary = {}
	for index in 4:
		var kind := "mallet" if index < 2 else "drum"
		var result: Dictionary = manager.create_instrument(kind)
		check(not result.has("error"), "create multiple %s instances: %s" % [kind, result.get("error", "")])
		if result.has("error"):
			scene.queue_free()
			quit(1)
			return
		var receiver: Node3D = result.instrument
		ids.append(receiver.instrument_id)
		receiver.move_receiver(Vector3(index * 60, 6, 0))
		if index == 1:
			receiver.global_rotation.y = PI * 0.5
		receiver.set_volume(0.3 + index * 0.1)
		if kind == "mallet":
			receiver.sound_bank = index
		var cloud_index: int = clouds.create_cloud()
		var score: Node = clouds.emitters[cloud_index]
		check(score.set_target(receiver.instrument_id).is_empty() and score.instrument == receiver, "a cloud references the exact %s instance by persistent ID" % kind)
		check(score.place_above_target().is_empty() and score.load_file(ProjectSettings.globalize_path("res://demo.mid")).is_empty(), "each instrument type provides its own calibration layout")
		# Keep the existing MIDI loader exercised, then isolate one collision per receiver.
		score.source_notes = [{"time": 0.2, "note": 60, "velocity": 100, "channel": 0}]
		score.duration = 0.4
		score._filter_notes()
	controls.select_instance(ids[1])
	controls.volume.value = 0.22
	controls.position_inputs[0].value += 1.0
	check(is_equal_approx(manager.get_instrument(ids[1]).volume, 0.22) and is_equal_approx(manager.get_instrument(ids[0]).volume, 0.3), "volume controls affect only the selected instance")
	check(manager.get_instrument(ids[0]).global_position.x == 0 and manager.get_instrument(ids[1]).global_position.x == 61, "moving one mallet leaves every other instrument in place")
	check(not controls.tail_override.button_pressed and not controls.quiet_threshold.editable and not controls.quiet_hold.editable, "instances inherit global tail settings until overridden")
	controls.tail_override.button_pressed = true
	controls.quiet_threshold.value = -45.0
	controls.quiet_hold.value = 0.35
	check(manager.get_instrument(ids[1]).quiet_tail_override and manager.get_instrument(ids[1]).quiet_threshold_db == -45.0 and is_equal_approx(manager.get_instrument(ids[1]).quiet_hold_seconds, 0.35) and not manager.get_instrument(ids[0]).quiet_tail_override, "tail controls edit only the selected mallet instance")
	controls.select_instance(ids[2])
	controls.tail_override.button_pressed = true
	controls.quiet_threshold.value = -72.0
	controls.quiet_hold.value = 0.4
	check(manager.get_instrument(ids[2]).quiet_threshold_db == -72.0 and is_equal_approx(manager.get_instrument(ids[2]).quiet_hold_seconds, 0.4), "drum instances also have independent tail overrides")
	controls.select_instance(ids[1])
	check(controls.tail_override.button_pressed and controls.quiet_threshold.editable and controls.quiet_threshold.value == -45.0 and is_equal_approx(controls.quiet_hold.value, 0.35), "switching instances restores that instance's override controls")
	check(clouds.emitters[1].place_above_target().is_empty(), "recalibrate only the moved instrument's cloud")
	for score in clouds.emitters:
		check(score.play().is_empty(), "different clouds can play distinct instances concurrently")
	var deadline := Time.get_ticks_msec() + 20000
	while clouds.any_active() and Time.get_ticks_msec() < deadline:
		await ticks(1)
	check(not clouds.any_active(), "all independent MIDI performances finish")
	for id in ids:
		var receiver: Node3D = manager.get_instrument(id)
		check(hits.get(id, 0) == 1, "actual physics strikes the intended instance exactly once: " + id)
		check(not receiver.voices.is_empty() and not receiver.audio_bus.is_empty() and not buses.has(receiver.audio_bus), "each instance owns its audio voices and a unique bus")
		buses[receiver.audio_bus] = true
	var settings = preload("res://settings_file.gd").new()
	var path := "user://instruments-%d.json" % scene.get_instance_id()
	var preferences_path := "user://instruments-%d.cfg" % scene.get_instance_id()
	scene.preferences_path = preferences_path
	var expected: Array = manager.settings_snapshot()
	check(settings.export_settings(scene, path).is_empty(), "export all instruments and cloud-instance associations")
	var bad: Dictionary = settings._snapshot(scene)
	bad.instruments[1].id = bad.instruments[0].id
	check(not settings._validate(bad, scene).is_empty(), "duplicate persistent instrument IDs are rejected")
	bad = settings._snapshot(scene)
	bad.instruments[2].volume = INF
	check(not settings._validate(bad, scene).is_empty(), "non-finite instance properties are rejected")
	for change in [{"quiet_tail_override": 1}, {"quiet_threshold_db": NAN}, {"quiet_threshold_db": -45.5}, {"quiet_hold_seconds": 0.0}, {"quiet_hold_seconds": 0.12}]:
		bad = settings._snapshot(scene)
		bad.instruments[1].merge(change, true)
		check(not settings._validate(bad, scene).is_empty(), "invalid instance tail overrides are rejected: " + str(change))
	check(clouds.emitters[0].play().is_empty(), "start a second performance before removing its receiver")
	deadline = Time.get_ticks_msec() + 5000
	while hail.bodies.is_empty() and Time.get_ticks_msec() < deadline:
		await ticks(1)
	check(not hail.bodies.is_empty(), "the second performance launches a physical stone")
	if hail.bodies.is_empty():
		scene.queue_free()
		quit(1)
		return
	var stone: RigidBody3D = hail.bodies[0]
	var location := stone.global_position
	var velocity := stone.linear_velocity
	var saved_map: Dictionary = clouds.emitters[0].launch_map.duplicate()
	check(manager.remove_instrument(ids[0]).is_empty(), "remove an instrument while hail is airborne")
	check(clouds.emitters[0].instrument == null and clouds.emitters[0].target_id == ids[0] and clouds.emitters[0].launch_map == saved_map, "removal never silently rebinds a cloud to another instance or erases its calibration")
	check(is_instance_valid(stone) and stone.global_position == location and stone.linear_velocity == velocity and clouds.emitters[0].active, "removing a receiver neither redirects nor deletes airborne hail")
	clouds.stop_all()
	await process_frame
	check(settings.import_settings(scene, path).is_empty(), "import restores removed instances before resolving cloud references")
	check(JSON.stringify(manager.settings_snapshot()) == JSON.stringify(expected), "all instrument IDs, types, poses and independent settings round-trip")
	for index in ids.size():
		check(clouds.emitters[index].target_id == ids[index] and clouds.emitters[index].instrument == manager.get_instrument(ids[index]), "restored cloud resolves its own instance, not a canonical reference")
	scene.cloud_controls._select(3)
	var target_choices: OptionButton = scene.cloud_controls.midi_target
	for index in target_choices.item_count:
		if target_choices.get_item_metadata(index) == ids[3]:
			target_choices.select(index)
			target_choices.item_selected.emit(index)
			break
	check(scene.cloud_controls.emitter().instrument == manager.get_instrument(ids[3]), "the actual cloud reference picker resolves a non-default drum instance")
	controls.select_instance(ids[1])
	controls.label_input.text = "Second mallet"
	controls.label_input.text_submitted.emit("Second mallet")
	check(manager.get_instrument(ids[1]).instrument_label == "Second mallet", "instance names can be edited without changing identity")
	expected = manager.settings_snapshot()
	scene.general_settings.default_buttons.instrument.pressed.emit()
	scene.general_settings.default_buttons.clouds.pressed.emit()
	var preferences := preload("res://preferences_file.gd").new().load_preferences(preferences_path)
	check(preferences.menus.has("instruments") and preferences.menus.clouds[3].midi.target == ids[3], "menu defaults save the complete collection and arbitrary cloud associations")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		controls.pressed.emit()
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("multiple-instruments.png")) == OK, "capture the actual instance controls")
		controls.dialog.hide()
	for receiver in manager.objects.duplicate():
		manager.remove_instrument(receiver.instrument_id)
	check(manager.objects.is_empty() and controls.enabled.disabled and controls.delete_button.disabled, "all instances, including the initial pair, can be deleted safely")
	check(not manager.create_instrument("drum").has("error"), "an empty instrument collection can create a fresh receiver")
	check(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK, "clean up instrument settings fixture")
	scene.queue_free()
	await process_frame
	check(AudioServer.bus_count == original_buses, "deleted and remaining instrument buses are all released")
	var restarted = load("res://waves1.tscn").instantiate()
	restarted.preferences_path = preferences_path
	root.add_child(restarted)
	await process_frame
	var actual: Array = restarted.get_node("Instruments").settings_snapshot()
	check(actual.size() == expected.size(), "a new session restores the complete instrument collection")
	for index in mini(actual.size(), expected.size()):
		for key in expected[index]:
			var a: Variant = actual[index][key]
			var b: Variant = expected[index][key]
			var matches: bool
			if key in ["position", "rotation", "size", "offset"]:
				matches = Vector3(a[0], a[1], a[2]).is_equal_approx(Vector3(b[0], b[1], b[2]))
			elif a is float or b is float:
				matches = is_equal_approx(a, b)
			else:
				matches = a == b
			check(matches, "startup restores instrument %d property %s" % [index, key])
	for index in ids.size():
		var score: Node = restarted.get_node("Clouds").emitters[index]
		check(score.instrument == restarted.get_node("Instruments").get_instrument(ids[index]) and not score.active, "startup restores exact cloud-instance links without starting MIDI")
	restarted.queue_free()
	await process_frame
	check(DirAccess.remove_absolute(ProjectSettings.globalize_path(preferences_path)) == OK, "clean up instrument preferences fixture")
	print("Multiple instrument instances: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
