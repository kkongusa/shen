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


func click(button: Button) -> void:
	check(not button.disabled, "performance action is enabled: " + button.text)
	if button.disabled:
		return
	var window := button.get_window()
	window.grab_focus()
	window.find_children("*", "ScrollContainer", true, false)[0].ensure_control_visible(button)
	await ticks(2)
	var position := button.get_global_rect().get_center() + Vector2(window.position)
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
	await ticks(1)


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.island_controls.enabled.button_pressed = false
	scene.ocean.get_node("Water").map_size = 128
	scene.ocean.get_node("Water/WaterSprayEmitter").hide()
	scene.ambient_volume_slider.value = 0.0
	var hail = scene.get_node("Hail")
	var manager = scene.get_node("Instruments")
	var mallet = manager.get_instrument("xylophone")
	check(mallet.set_enabled(true).is_empty(), "enable the performance receiver")
	mallet.move_receiver(Vector3(0, 6, 0))
	var first: RigidBody3D = hail.spawn(Vector3(100, 8, 0), Vector3(1, 2, 3), 80)
	var first_id: String = first.get_meta("launch_id")
	first.set_meta("sounded", true)
	first.set_meta("hit_age", 0.0)
	first.set_meta("paused_linear", Vector3.ONE)
	first.angular_velocity = Vector3.ONE
	hail.release(first)
	check(first.freeze and not first.visible and first.collision_layer == 0 and first.collision_mask == 0, "inactive pooled hail has no visible or physical presence")
	var reused: RigidBody3D = hail.spawn(Vector3(100, 10, 0))
	check(reused == first and hail.allocated == 1 and reused.get_meta("launch_id") != first_id, "a reused body receives a new per-launch identity without allocating a node")
	check(not reused.has_meta("hit_age") and not reused.has_meta("midi_velocity") and not reused.has_meta("paused_linear") and not reused.has_meta("emitter") and not reused.get_meta("sounded"), "pool checkout resets previous sound, MIDI, emitter and pause metadata")
	check(is_equal_approx(reused.mass, 2.8) and reused.angular_velocity == Vector3.ZERO and reused.linear_velocity == Vector3.ZERO and not reused.freeze, "pool checkout resets physics state")
	hail.clear()
	for cycle in 5:
		for index in hail.MAX_HAIL:
			hail.spawn(Vector3(index, 20, 200))
		check(hail.bodies.size() == hail.MAX_HAIL and hail.allocated == hail.MAX_HAIL, "repeated full-budget bursts reuse a bounded pool")
		var locations: Array[Vector3] = [Vector3(0, 20, 200)]
		check(not hail.drop(locations).is_empty(), "capacity failure is explicit rather than allocating beyond the budget")
		hail.clear()
	check(hail.available.size() == hail.MAX_HAIL and hail.bodies.is_empty(), "clear returns every active stone to the pool")
	var panel = scene.performance_controls
	panel.pressed.emit()
	await ticks(3)
	check(panel.dialog.visible and not panel.dialog.exclusive, "the compact performance panel opens non-modally")
	var scroll: ScrollContainer = panel.dialog.find_children("*", "ScrollContainer", true, false)[0]
	check(scroll.get_child(0).get_combined_minimum_size().x <= scroll.size.x, "compact controls fit without clipping horizontal content")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0]) == OK, "capture performance panel evidence")
	await click(panel.actions.new_cloud)
	var score = panel.emitter()
	check(score != null and panel.cloud_choice.item_count == 1, "create and select a cloud from the panel")
	panel.picker_emitter = score
	panel.midi_dialog.file_selected.emit(ProjectSettings.globalize_path("res://demo.mid"))
	check(not score.notes.is_empty(), "the panel MIDI picker loads an actual score")
	await click(panel.actions.reference)
	panel.numbers.cloud_height.value = 8.0
	await click(panel.actions.place)
	check(not score.launch_map.is_empty() and score.drop_height == 8.0, "cloud placement uses the shared calibrated launch-map API")
	panel.numbers.duration.value = 0.2
	panel.numbers.droplet_amount.value = 0.0
	await click(panel.actions.prepare_submerged)
	check(mallet.emergence.state == "submerged", "panel preparation uses per-instance emergence")
	await click(panel.actions.rise)
	for index in 60:
		if not mallet.emergence.is_active():
			break
		await ticks(1)
	var line: LineEdit = panel.numbers.clearance.get_line_edit()
	line.grab_focus()
	await ticks(1)
	line.text = "5.5"
	await click(panel.actions.rise)
	for index in 60:
		if not mallet.emergence.is_active():
			break
		await ticks(1)
	check(mallet.emergence.clearance == 5.5 and absf(mallet.launch_points()[21].y - 5.5) < 0.001, "a native panel click commits typed clearance and reapplies it at the surface")
	scene.cloud_controls.pressed.emit()
	panel.dialog.grab_focus()
	check(panel.dialog.visible and scene.cloud_controls.dialog.visible, "performance and advanced cloud controls coexist")
	var drum = manager.get_instrument("drum")
	line.grab_focus()
	await ticks(1)
	line.text = "6.5"
	panel.instrument_choice.select(1)
	panel.instrument_choice.item_selected.emit(1)
	await ticks(2)
	check(mallet.emergence.clearance == 6.5 and drum.emergence.clearance == 4.0, "panel instance switching commits a typed edit only to the original instrument")
	panel.instrument_choice.select(0)
	panel.instrument_choice.item_selected.emit(0)
	mallet.emergence.clearance = 5.5
	panel.numbers.volume.value = 0.4
	panel.numbers.water_volume.value = 0.3
	check(mallet.volume == 0.4 and scene.get_node("WaterReceiver").volume == 0.3, "panel sound levels reach the real audio buses")
	mallet.set_volume(0.5)
	await ticks(8)
	check(is_equal_approx(panel.numbers.volume.value, 0.5), "the panel follows live changes made outside its own controls")
	await click(panel.actions.drop)
	check(not hail.bodies.is_empty(), "manual panel hail uses the shared pool")
	await ticks(65)
	check(mallet.next_voice > 0, "pooled manual hail still makes a real instrument contact and sound")
	var voices: Array = mallet.voices.duplicate()
	var current: AudioStreamPlayer3D = voices[(mallet.next_voice - 1 + voices.size()) % voices.size()]
	var stone: RigidBody3D = hail.spawn(Vector3(100, 30, 0))
	mallet.next_voice = mallet.voices.find(current)
	mallet.play_impact({"stream": current.stream}, mallet.global_position, stone, 9.0, 127)
	var chosen: AudioStreamPlayer3D = mallet.voices[(mallet.next_voice - 1 + voices.size()) % voices.size()]
	check(chosen != current and current.playing and mallet.voices == voices, "idle-first audio allocation preserves a ringing voice without creating new players")
	var limited = preload("res://impact_receiver.gd").new()
	scene.add_child(limited)
	limited.build_audio("PoolTest", 2)
	for index in 2:
		limited.play_impact({"stream": current.stream}, mallet.global_position, stone, 9.0, 127)
	limited.fade_emitter(null, 0.05)
	limited.play_impact({"stream": current.stream}, mallet.global_position, stone, 9.0, 127)
	check(limited.voices.size() == 2 and limited.next_voice == 1 and not limited.fades.has(limited.voices[0]) and limited.fades.has(limited.voices[1]), "a saturated voice pool steals deterministically and cancels only the replaced voice's fade")
	limited.queue_free()
	await ticks(1)
	var allocated: int = hail.allocated
	hail.clear()
	var trajectory = preload("res://performance_take.gd").new()
	var launch: RigidBody3D = hail.spawn(Vector3(100, 10, 200))
	trajectory.capture(0.0, scene)
	hail.release(launch)
	var next_launch: RigidBody3D = hail.spawn(Vector3(-100, 10, 200))
	trajectory.capture(1.0, scene)
	check(next_launch == launch and trajectory.frames[0].hail[0][0] != trajectory.frames[1].hail[0][0], "recorded trajectories distinguish different flights of the same pooled body")
	check(trajectory.apply_at(0.5, scene).is_empty(), "replay a frame between reused-body flights")
	var visual: RigidBody3D = hail.bodies[0]
	check(visual.freeze and visual.collision_mask == 0 and hail.allocated == allocated and visual.global_position.is_equal_approx(Vector3(100, 10, 200)), "offline pool reuse never interpolates between unrelated flights or enables collisions")
	check(trajectory.apply_at(1.0, scene).is_empty() and hail.bodies.size() == 1 and hail.bodies[0].global_position.is_equal_approx(Vector3(-100, 10, 200)), "the next pooled flight starts at its own recorded position")
	hail.release(hail.bodies[0])
	check(hail.bodies.is_empty(), "offline replay returns retired visual hail to the pool")
	var contact_path = preload("res://performance_take.gd").new()
	contact_path.frames = trajectory.frames.duplicate(true)
	var id: String = contact_path.frames[0].hail[0][0]
	contact_path.frames[1].hail[0][0] = id
	contact_path.impacts = [{"hail": id, "time": 0.5, "position": [100.0, 1.0, 200.0], "type": "mallet", "receiver": mallet.instrument_id, "note": 60}]
	check(contact_path.apply_at(0.25, scene).is_empty() and hail.bodies[0].global_position.is_equal_approx(Vector3(100, 5.5, 200)), "trajectory interpolation passes through the recorded contact instead of cutting across the collision")
	check(contact_path.apply_at(0.5, scene).is_empty() and hail.bodies[0].global_position.is_equal_approx(Vector3(100, 1, 200)), "replay reaches the exact recorded contact position")
	var full = preload("res://performance_take.gd").new()
	full.frames = trajectory.frames.duplicate(true)
	for frame_index in 2:
		full.frames[frame_index].hail.clear()
		for index in hail.MAX_HAIL:
			full.frames[frame_index].hail.append(["%d-%d" % [frame_index, index], index, 10.0, 200.0])
	check(full.apply_at(0.0, scene).is_empty() and full.apply_at(1.0, scene).is_empty() and hail.bodies.size() == hail.MAX_HAIL and hail.allocated == allocated, "a full-budget replay turnover releases old identities before allocating new ones")
	scene.queue_free()
	await process_frame
	print("Performance controls and resource pools: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
