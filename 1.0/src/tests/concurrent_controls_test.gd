extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func ticks(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame


func click(button: BaseButton) -> void:
	check(button.is_visible_in_tree() and not button.disabled, "requested UI button is available: " + button.text)
	if not button.is_visible_in_tree() or button.disabled:
		return
	var window := button.get_window()
	window.grab_focus()
	await process_frame
	var position := button.get_global_rect().get_center()
	if window != root:
		position += Vector2(window.position)
	await click_position(position)


func click_position(position: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = position
	move.global_position = position
	root.push_input(move, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		event.global_position = position
		root.push_input(event, true)
	await process_frame


func screenshot(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join(name + ".png")) == OK, "capture simultaneous live control menus")


func key(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_W
	event.physical_keycode = KEY_W
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func wait_motion(motion: Node) -> void:
	for frame in 360:
		if not motion.is_active():
			return
		await ticks(1)
	check(false, "emergence completes within the bounded wait")


func flight(scene: Node, action: String) -> float:
	var receiver = scene.get_node("Instruments").get_instrument("drum")
	var motion = receiver.emergence
	var hail = scene.get_node("Hail")
	hail.clear()
	check(receiver.set_enabled(true).is_empty(), "enable the physical timing receiver")
	receiver.move_receiver(Vector3(60, 8, 0))
	motion.surface_y = 14.0 if action == "rise" else 8.0
	var playing_offset: float = receiver.launch_points()[60].y - receiver.global_position.y
	motion.clearance = motion.surface_y + playing_offset
	motion.state = "stopped" if action == "rise" else "surface"
	receiver.refresh_hail_collisions()
	var contacts: Array[float] = []
	var on_contact := func(stone, actual, _note):
		if actual == receiver:
			contacts.append(float(stone.get_meta("age")))
	hail.collided.connect(on_contact)
	var stone: RigidBody3D = hail.spawn(receiver.hail_placement(14.0))
	if action != "stationary":
		check(motion.call(action, 2.4 if action == "rise" else 4.0).is_empty(), "start the actual " + action + " timing experiment")
	for frame in 240:
		if not contacts.is_empty() or not is_instance_valid(stone):
			break
		await ticks(1)
	check(contacts.size() == 1, "falling hail physically strikes the " + action + " receiver")
	hail.collided.disconnect(on_contact)
	motion.cancel()
	hail.clear()
	return contacts[0] if not contacts.is_empty() else NAN


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.island_controls.enabled.button_pressed = false
	scene.ocean.get_node("Water").map_size = 128
	scene.ocean.get_node("Water/WaterSprayEmitter").hide()
	scene.ambient_volume_slider.value = 0.0
	var manager = scene.get_node("Instruments")
	var receiver = manager.get_instrument("xylophone")
	var motion = receiver.emergence
	var hail = scene.get_node("Hail")
	check(receiver.set_enabled(true).is_empty(), "enable the MIDI receiver")
	receiver.move_receiver(Vector3(0, 8, 0))
	var clouds = scene.cloud_controls
	var instruments = scene.xylophone_controls
	clouds._create()
	var score = clouds.emitter()
	score.drop_height = 12.0
	check(score.set_target(receiver.instrument_id).is_empty() and score.place_above_target().is_empty(), "calibrate at the intended surface pose before submerging")
	score.source_notes = [
		{"time": 0.2, "note": 60, "velocity": 100, "channel": 0},
		{"time": 0.6, "note": 64, "velocity": 100, "channel": 0},
	]
	score.duration = 1.0
	score._filter_notes()
	check(score.set_playback_options(true, false, 0, 0).is_empty() and motion.prepare_submerged().is_empty(), "prepare a submerged reference and a continuous MIDI loop")
	var launch_map: Dictionary = score.launch_map.duplicate()
	var cloud_pose: Transform3D = score.cloud.global_transform
	var contacts: Array[Dictionary] = []
	hail.collided.connect(func(_stone, actual, note):
		contacts.append({"receiver": actual, "note": note, "state": motion.state})
	)
	await click(clouds)
	check(clouds.dialog.visible and not clouds.dialog.exclusive, "the native cloud menu opens as a non-modal tool")
	clouds.tabs.current_tab = 1
	clouds.update_controls()
	await process_frame
	check(not clouds.midi_play.disabled and clouds.calibrate_button.disabled and clouds.place_target.disabled, "a calibrated submerged reference permits Play but not recalibration or replacement")
	await click(clouds.midi_play)
	check(score.active, "the actual Play button starts looping with the reference submerged")
	var plan: Dictionary = score.trajectory_plan.duplicate(true)
	await click(instruments)
	check(clouds.dialog.visible and instruments.dialog.visible and not instruments.dialog.exclusive, "a real click opens Instruments without closing Clouds")
	check(clouds.dialog.position != instruments.dialog.position, "simultaneous tool windows do not open directly on top of each other")
	check(scene.general_settings.dialog.exclusive and scene.offline_options.exclusive and clouds.midi_dialog.exclusive, "global settings, export confirmations and file pickers remain modal")
	await ticks(140)
	var water_hit := false
	for contact in contacts:
		water_hit = water_hit or contact.receiver == scene.get_node("WaterReceiver")
	check(water_hit and receiver.next_voice == 0 and score.active, "the initial submerged loop makes real water splashes, not instrument notes")
	var clock: float = score.clock
	instruments.emergence_inputs.duration.value = 2.4
	instruments.dialog.find_children("*", "ScrollContainer", true, false)[0].ensure_control_visible(instruments.emergence_buttons.rise)
	await process_frame
	await click(instruments.emergence_buttons.rise)
	check(motion.is_active() and score.active, "the actual Rise button accepts an already-running MIDI loop")
	check(not score.calibrate().is_empty() and not score.place_above_target().is_empty(), "live calibration and cloud geometry remain protected")
	await ticks(70)
	await screenshot("concurrent-midi-emergence")
	await wait_motion(motion)
	var rising_hit := false
	for contact in contacts:
		rising_hit = rising_hit or (contact.receiver == receiver and contact.state == "rising")
	check(rising_hit and receiver.next_voice > 0, "the rising instrument plays from real collisions before reaching its final pose")
	check(score.active and score.clock > clock and score.launch_map == launch_map and score.trajectory_plan == plan and score.cloud.global_transform == cloud_pose, "emergence never resets MIDI time, recalibrates the pattern or steers the cloud")
	await click(instruments.emergence_buttons.lower)
	check(motion.is_active() and score.active, "the actual Lower button also works during the loop")
	await wait_motion(motion)
	var lowering_hit := false
	for contact in contacts:
		lowering_hit = lowering_hit or (contact.receiver == receiver and contact.state == "lowering")
	check(lowering_hit and motion.state == "submerged" and score.active, "physical notes continue during lowering and transport survives full submersion")

	await click(scene.ocean_controls)
	scene.ocean_controls.water_clarity.value = 31.5
	await click(scene.ocean_controls)
	check(clouds.dialog.visible and instruments.dialog.visible and scene.ocean_controls.dialog.visible and scene.ocean_controls.draft.water_clarity == 31.5, "a third live editor can open and refocusing it preserves unapplied edits")
	scene.ocean_controls.dialog.hide()
	instruments.dialog.grab_focus()
	instruments.label_input.grab_focus()
	await ticks(2)
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var camera_pose := camera.global_transform
	var label: String = instruments.label_input.text
	key(true)
	check(Input.is_physical_key_pressed(KEY_W), "exercise actual held navigation-key state")
	await ticks(8)
	key(false)
	check(camera.global_transform == camera_pose, "typing navigation letters in a non-modal menu does not move the camera")
	instruments.label_input.text = label
	instruments.label_input.release_focus()
	await click_position(Vector2(root.size) - Vector2(24, 24))
	await ticks(3)
	key(true)
	await ticks(8)
	key(false)
	check(not camera.global_transform.is_equal_approx(camera_pose), "camera navigation resumes when the scene regains focus")
	var speed: float = camera._velocity
	var hover := InputEventMouseMotion.new()
	hover.position = clouds.get_global_rect().get_center()
	hover.global_position = hover.position
	root.push_input(hover, true)
	var wheel := InputEventMouseButton.new()
	wheel.position = hover.position
	wheel.global_position = hover.position
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	root.push_input(wheel, true)
	check(camera._velocity == speed, "scrolling over the main UI does not change camera speed")
	var saved_position: Vector2i = instruments.dialog.position + Vector2i(-12, 0)
	instruments.dialog.position = saved_position
	await click(instruments.dialog.get_ok_button())
	check(not instruments.dialog.visible and clouds.dialog.visible and score.active, "closing one editor leaves the other menu and MIDI loop running")
	await click(instruments)
	check(instruments.dialog.visible and instruments.dialog.position == saved_position, "reopening a tool retains its user-arranged position")
	await click(clouds.midi_stop)
	check(not score.active and instruments.dialog.visible and clouds.dialog.visible, "the other live menu's Stop button remains usable")
	instruments.dialog.hide()
	clouds.dialog.hide()

	var stationary: float = await flight(scene, "stationary")
	var rising: float = await flight(scene, "rise")
	var lowering: float = await flight(scene, "lower")
	check(is_finite(stationary) and rising < stationary - 0.1 and lowering > stationary + 0.1, "identical falling trajectories strike rising receivers earlier and lowering receivers later")
	print("Physical hail flight seconds: stationary %.3f, rising %.3f, lowering %.3f" % [stationary, rising, lowering])
	scene.queue_free()
	await process_frame
	print("Concurrent controls and live emergence: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
