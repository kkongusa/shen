extends SceneTree

var failures := 0
var preferences_path := "user://performance-controls-%d.cfg" % Time.get_ticks_usec()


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


func navigation_key(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_W
	event.physical_keycode = KEY_W
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func test_hail_brightness(scene: Node) -> void:
	var panel = scene.performance_controls
	var hail = scene.get_node("Hail")
	var general = scene.general_settings
	var saved: Dictionary = hail.appearance.duplicate(true)
	check(hail.apply_appearance({"color": [0.25, 0.5, 1.0], "size": 3.0, "brightness": 0.0}).is_empty(), "configure hail for the shared performance brightness control")
	check(panel.emitter() == null and panel.numbers.hail_brightness.editable, "global brightness is available without a selected cloud")
	panel.numbers.hail_brightness.value = 0.01
	check(is_equal_approx(hail.ice_material.emission_energy_multiplier, 0.01) and hail.ice_material.emission_enabled
		and hail.appearance.color == [0.25, 0.5, 1.0] and hail.appearance.size == 3.0,
		"performance brightness immediately updates the hail material in 0.01 increments without changing color or size")
	general.pressed.emit()
	check(is_equal_approx(general.fields.hail_brightness.value, 0.01), "General settings opens with the Performance hail brightness")
	panel.numbers.hail_brightness.value = 2.0
	check(general.fields.hail_brightness.value == 2.0, "Performance updates an already-open General settings brightness control")
	general.fields.hail_brightness.value = 0.25
	panel._refresh()
	check(panel.numbers.hail_brightness.value == 0.25, "Performance follows brightness changes from General settings")
	general.tabs.current_tab = general.tabs.get_node("Hail").get_index()
	var size_edit: LineEdit = general.fields.hail_size.get_line_edit()
	size_edit.grab_focus()
	await ticks(1)
	size_edit.text = "4.5"
	panel.numbers.hail_brightness.value = 0.5
	check(size_edit.has_focus() and size_edit.text == "4.5", "brightness synchronization preserves an in-progress General settings size edit")
	general.fields.hail_size.apply()
	check(hail.appearance.size == 4.5, "the preserved hail size edit still commits")
	general.dialog.hide()
	panel.dialog.grab_focus()
	var scroll: ScrollContainer = panel.dialog.find_children("*", "ScrollContainer", true, false)[0]
	scroll.ensure_control_visible(panel.numbers.hail_brightness)
	var edit: LineEdit = panel.numbers.hail_brightness.get_line_edit()
	edit.grab_focus()
	await ticks(1)
	edit.text = "0.03"
	panel._refresh()
	check(edit.has_focus() and edit.text == "0.03", "performance refresh preserves a focused typed brightness edit")
	edit.release_focus()
	check(is_equal_approx(hail.appearance.brightness, 0.03), "typed performance brightness commits on focus loss")
	panel.numbers.hail_brightness.value = 0.0
	check(not hail.ice_material.emission_enabled, "zero performance brightness restores naturally lit hail")
	check(hail.apply_appearance(saved).is_empty(), "restore original hail appearance after the brightness checks")
	panel._refresh()
	scroll.scroll_vertical = 0


func test_instrument_glow(scene: Node) -> void:
	var panel = scene.performance_controls
	var manager = scene.get_node("Instruments")
	var mallet = manager.get_instrument("xylophone")
	var other = manager.get_instrument("drum")
	var saved: Dictionary = mallet.glow.settings.duplicate(true)
	var other_saved: Dictionary = other.glow.settings.duplicate(true)
	panel.instrument_glow_mode.item_selected.emit(2)
	panel.instrument_glow_color.color_changed.emit(Color(0.25, 0.5, 1.0))
	panel.numbers.glow_energy.value = 0.01
	panel.numbers.glow_tint.value = 0.5
	panel.numbers.glow_fade_seconds.value = 0.2
	check(mallet.glow.settings.mode == "always" and is_equal_approx(mallet.glow.settings.energy, 0.01)
		and mallet.glow.settings.tint == 0.5 and is_equal_approx(mallet.glow.settings.fade_seconds, 0.2)
		and mallet.glow.settings.color == [0.25, 0.5, 1.0] and not mallet.glow.bindings.is_empty()
		and other.glow.settings == other_saved, "Performance applies faint colored glow only to the selected instrument")
	var editor = scene.xylophone_controls
	editor.select_instance(mallet.instrument_id)
	check(is_equal_approx(editor.glow_inputs.energy.value, 0.01), "advanced Instruments controls follow Performance glow")
	editor.glow_inputs.energy.value = 0.02
	check(is_equal_approx(panel.numbers.glow_energy.value, 0.02), "Performance follows advanced instrument glow changes")
	var scroll: ScrollContainer = panel.dialog.find_children("*", "ScrollContainer", true, false)[0]
	scroll.ensure_control_visible(panel.numbers.glow_energy)
	panel.dialog.grab_focus()
	var edit: LineEdit = panel.numbers.glow_energy.get_line_edit()
	edit.grab_focus()
	await ticks(1)
	edit.text = "0.03"
	panel._refresh()
	check(edit.has_focus() and edit.text == "0.03", "Performance refresh preserves a focused glow brightness edit")
	panel.instrument_choice.select(1)
	panel.instrument_choice.item_selected.emit(1)
	await ticks(1)
	check(is_equal_approx(mallet.glow.settings.energy, 0.03) and other.glow.settings == other_saved
		and panel.numbers.glow_energy.value == other_saved.energy and panel.instrument_glow_mode.selected == 0,
		"switching instruments commits typed glow only to its original instance and displays the new instance")
	panel.instrument_choice.select(0)
	panel.instrument_choice.item_selected.emit(0)
	var before_lock: Dictionary = mallet.glow.settings.duplicate(true)
	for operation in ["capture", "export", "record", "replay", "preview"]:
		match operation:
			"capture": scene.take_capture.active = true
			"export": scene.offline_export.active = true
			"record": scene.recorder.state = scene.recorder.State.RECORDING
			"replay": scene.get_node("Hail").replaying = true
			"preview": scene.ensemble_preview_active = true
		panel._refresh()
		check(panel.instrument_glow_mode.disabled and panel.instrument_glow_color.disabled
			and manager.Glow.RANGES.keys().all(func(key): return not panel.numbers["glow_" + key].editable),
			"all Performance glow controls lock during " + operation)
		panel.numbers.glow_energy.value = 0.9
		panel.instrument_glow_mode.item_selected.emit(0)
		check(mallet.glow.settings == before_lock and is_equal_approx(panel.numbers.glow_energy.value, 0.03)
			and panel.instrument_glow_mode.selected == 2, "locked glow edits are rejected and controls restored during " + operation)
		match operation:
			"capture": scene.take_capture.active = false
			"export": scene.offline_export.active = false
			"record": scene.recorder.state = scene.recorder.State.IDLE
			"replay": scene.get_node("Hail").replaying = false
			"preview": scene.ensemble_preview_active = false
		panel._refresh()
	check(mallet.glow.configure(saved).is_empty(), "restore original instrument glow")
	scroll.scroll_vertical = 0


func test_camera_navigation(scene: Node) -> void:
	var panel = scene.performance_controls
	var camera = scene.ocean.get_node("Camera")
	panel.dialog.grab_focus()
	panel.toggles.camera_navigation.grab_focus()
	await ticks(2)
	var pose: Transform3D = camera.global_transform
	navigation_key(true)
	await ticks(4)
	navigation_key(false)
	check(camera.global_transform.is_equal_approx(pose), "performance focus blocks camera movement by default")
	panel.toggles.camera_navigation.button_pressed = true
	navigation_key(true)
	await ticks(4)
	navigation_key(false)
	check(not camera.global_transform.is_equal_approx(pose), "navigation mode moves the camera while Performance has focus")
	var edit: LineEdit = panel.numbers.duration.get_line_edit()
	edit.grab_focus()
	await ticks(1)
	pose = camera.global_transform
	navigation_key(true)
	await ticks(4)
	navigation_key(false)
	check(camera.global_transform.is_equal_approx(pose), "typing in a Performance field cannot move the camera")
	edit.release_focus()
	panel.toggles.camera_navigation.grab_focus()
	await ticks(1)
	var position := Vector2(panel.dialog.position) + Vector2(50, 125)
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	root.push_input(motion, true)
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	right.position = position
	right.global_position = position
	root.push_input(right, true)
	check(Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED, "right-drag over Performance captures the camera")
	var previous_rotation: Vector3 = camera.rotation
	motion.relative = Vector2(15, -8)
	root.push_input(motion, true)
	check(is_equal_approx(camera.rotation.y, previous_rotation.y - 15.0 / 1000.0 * camera.sensitivity),
		"right-drag over Performance rotates the camera exactly once")
	right.pressed = false
	root.push_input(right, true)
	check(Input.get_mouse_mode() == Input.MOUSE_MODE_VISIBLE, "releasing right mouse restores the pointer")
	var speed: float = camera._velocity
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = position
	wheel.global_position = position
	root.push_input(wheel, true)
	check(is_equal_approx(camera._velocity, speed), "scrolling Performance does not change camera speed")
	scene.cloud_controls.pressed.emit()
	await ticks(2)
	pose = camera.global_transform
	navigation_key(true)
	await ticks(4)
	navigation_key(false)
	check(camera.global_transform.is_equal_approx(pose), "another focused tool window blocks camera navigation")
	scene.cloud_controls.dialog.hide()
	panel.dialog.grab_focus()
	panel.toggles.camera_navigation.grab_focus()
	await ticks(1)
	right.pressed = true
	root.push_input(right, true)
	check(Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED, "camera look can be restarted before opening a dialog")
	scene.general_settings.pressed.emit()
	await ticks(2)
	check(Input.get_mouse_mode() == Input.MOUSE_MODE_VISIBLE, "opening a modal dialog releases camera look")
	pose = camera.global_transform
	navigation_key(true)
	await ticks(4)
	navigation_key(false)
	check(camera.global_transform.is_equal_approx(pose), "a modal settings dialog blocks camera navigation")
	scene.general_settings.dialog.hide()
	panel.dialog.grab_focus()
	panel.toggles.camera_navigation.grab_focus()
	await ticks(1)
	camera.set_process_input(false)
	right.pressed = true
	root.push_input(right, true)
	check(Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED, "navigation respects disabled camera input")
	camera.set_process_input(true)
	panel.dialog.hide()
	check(not panel.toggles.camera_navigation.button_pressed and camera.navigation_window == null,
		"closing Performance disables its navigation mode")
	panel.pressed.emit()
	await ticks(1)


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
	scene.preferences_path = preferences_path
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
	await test_hail_brightness(scene)
	await test_instrument_glow(scene)
	await test_camera_navigation(scene)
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
	var play_error: String = score.play()
	check(play_error.is_empty(), "start MIDI to test live splash adjustment: " + play_error)
	var general = scene.general_settings
	general.pressed.emit()
	check(is_equal_approx(general.fields.hail_water_volume.value, 0.3), "general settings show the performance panel's water volume")
	general.fields.hail_water_volume.value = 0.61
	panel.numbers.hail_brightness.value = 2.0
	check(score.active and general.fields.hail_brightness.value == 2.0 and hail.ice_material.emission_energy_multiplier == 2.0,
		"Performance changes hail visibility during MIDI playback and synchronizes General settings")
	general.fields.hail_brightness.value = 0.01
	var saved_glow: Dictionary = mallet.glow.settings.duplicate(true)
	panel.instrument_glow_mode.item_selected.emit(2)
	panel.numbers.glow_energy.value = 0.01
	check(score.active and is_equal_approx(mallet.glow.settings.energy, 0.01) and not mallet.glow.bindings.is_empty(),
		"individual glow updates live without stopping MIDI playback")
	check(mallet.glow.configure(saved_glow).is_empty(), "restore instrument glow after the playback check")
	panel._refresh()
	check(score.active and is_equal_approx(panel.numbers.water_volume.value, 0.61),
		"performance panel follows live global splash changes during MIDI playback")
	check(is_equal_approx(panel.numbers.hail_brightness.value, 0.01), "Performance follows live global hail brightness during MIDI playback")
	score.stop()
	for operation in ["capture", "export", "record", "replay"]:
		match operation:
			"capture": scene.take_capture.active = true
			"export": scene.offline_export.active = true
			"record": scene.recorder.state = scene.recorder.State.RECORDING
			"replay": hail.replaying = true
		general._process(0.0)
		panel._refresh()
		check(not general.fields.hail_water_volume.editable and not panel.numbers.water_volume.editable,
			"both splash controls lock during " + operation)
		check(not general.fields.hail_brightness.editable and not panel.numbers.hail_brightness.editable, "both hail brightness controls lock during " + operation)
		general.fields.hail_water_volume.value = 0.8
		panel.numbers.water_volume.value = 0.9
		check(is_equal_approx(scene.get_node("WaterReceiver").volume, 0.61), "locked splash controls cannot change volume during " + operation)
		general.fields.hail_brightness.value = 0.8
		panel.numbers.hail_brightness.value = 0.9
		check(is_equal_approx(hail.appearance.brightness, 0.01) and is_equal_approx(panel.numbers.hail_brightness.value, 0.01), "locked brightness changes are rejected and restored during " + operation)
		match operation:
			"capture": scene.take_capture.active = false
			"export": scene.offline_export.active = false
			"record": scene.recorder.state = scene.recorder.State.IDLE
			"replay": hail.replaying = false
		general._process(0.0)
		panel._refresh()
		check(general.fields.hail_water_volume.editable and panel.numbers.water_volume.editable,
			"both splash controls unlock after " + operation)
		check(general.fields.hail_brightness.editable and panel.numbers.hail_brightness.editable, "both hail brightness controls unlock after " + operation)
	general.dialog.get_cancel_button().pressed.emit()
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
	await _test_ensemble()
	if FileAccess.file_exists(preferences_path):
		check(DirAccess.remove_absolute(ProjectSettings.globalize_path(preferences_path)) == OK, "remove isolated performance preferences")
	print("Performance controls and resource pools: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)


func _test_ensemble() -> void:
	var fixture := ProjectSettings.globalize_path("user://performance-ensemble-%d.mid" % Time.get_ticks_usec())
	var midi := FileAccess.open(fixture, FileAccess.WRITE)
	check(midi != null, "create isolated ensemble MIDI")
	if midi == null:
		return
	midi.store_buffer(PackedByteArray([
		77, 84, 104, 100, 0, 0, 0, 6, 0, 0, 0, 1, 1, 224,
		77, 84, 114, 107, 0, 0, 0, 13,
		0, 144, 60, 100, 0, 153, 36, 100, 165, 64, 255, 47, 0,
	]))
	midi.close()
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = preferences_path
	root.add_child(scene)
	await process_frame
	scene.island_controls.enabled.button_pressed = false
	scene.ocean.get_node("Water").map_size = 128
	var clouds = scene.get_node("Clouds")
	var instruments = scene.get_node("Instruments")
	var mallet = instruments.get_instrument("xylophone")
	check(mallet.set_enabled(true).is_empty(), "enable ensemble mallet")
	mallet.global_position = Vector3(-20, 10, 0)
	var created: Dictionary = instruments.create_instrument("drum_kit")
	check(not created.has("error"), "create ensemble drum kit")
	if created.has("error"):
		scene.queue_free()
		DirAccess.remove_absolute(fixture)
		return
	var kit = created.instrument
	kit.global_position = Vector3(20, 10, 0)
	mallet.emergence.duration = 0.2
	kit.emergence.duration = 0.2
	var conductor_index: int = clouds.create_cloud()
	var musician_index: int = clouds.create_cloud()
	var canopy_index: int = clouds.create_cloud()
	var other_index: int = clouds.create_cloud()
	var conductor = clouds.conductors[conductor_index]
	var other = clouds.conductors[other_index]
	var musician = clouds.emitters[musician_index]
	check(musician.set_target(mallet.instrument_id).is_empty() and musician.fit_above_instrument().is_empty(),
		"configure an ordinary musician cloud")
	check(conductor.set_enabled(true).is_empty() and conductor.load_file(fixture).is_empty()
		and conductor.set_route(clouds.configurations[musician_index].id, [0], [], true).is_empty()
		and conductor.set_route(clouds.configurations[canopy_index].id, [9], [], true, 0, kit.instrument_id).is_empty(),
		"configure a conductor with ordinary and Rain Canopy routes")
	check(other.set_enabled(true).is_empty(), "create another selectable conductor")
	var canopy_plan: Dictionary = conductor.canopy_plan()
	check(not canopy_plan.has("error"), "fit the configured Rain Canopy")
	if not canopy_plan.has("error"):
		conductor.fit_canopies(canopy_plan)
	var panel = scene.performance_controls
	panel.pressed.emit()
	await process_frame
	check(panel.ensemble() == conductor and panel.ensemble_choice.item_count == 2, "panel selects a configured ensemble")
	check(panel.ensemble_mix_inputs.has(mallet.instrument_id) and panel.ensemble_mix_inputs.has(kit.instrument_id),
		"ensemble mixer shows each assigned instrument, including canopy routes")
	panel.ensemble_choice.select(1)
	panel.ensemble_choice.item_selected.emit(1)
	check(panel.ensemble() == other and panel.actions.ensemble_play.disabled,
		"switching ensembles does not operate the original conductor")
	check(not panel.numbers.ensemble_duration.editable and panel.actions.ensemble_duration_apply.disabled,
		"ensemble duration requires assigned instruments")
	panel.ensemble_choice.select(0)
	panel.ensemble_choice.item_selected.emit(0)
	kit.emergence.duration = 0.4
	panel._refresh()
	check(panel.ensemble_duration_status.text == "Mixed" and mallet.emergence.duration == 0.2,
		"individual duration differences are shown without changing the ensemble")
	panel.actions.ensemble_duration_apply.pressed.emit()
	check(mallet.emergence.duration == 0.2 and kit.emergence.duration == 0.2 and panel.ensemble_duration_status.text.is_empty(),
		"Apply to all shares even an unchanged displayed duration with ordinary and Rain Canopy players")
	var pose: Transform3D = mallet.global_transform
	panel.numbers.ensemble_duration.value = 0.3
	check(is_equal_approx(mallet.emergence.duration, 0.3) and is_equal_approx(kit.emergence.duration, 0.3)
		and mallet.global_transform == pose, "ensemble duration updates all assigned instruments without moving them")
	scene.get_node("Hail").replaying = true
	panel._refresh()
	panel.numbers.ensemble_duration.value = 0.9
	check(not panel.numbers.ensemble_duration.editable and is_equal_approx(mallet.emergence.duration, 0.3)
		and is_equal_approx(kit.emergence.duration, 0.3), "replay rejects duration edits before any ensemble member changes")
	scene.get_node("Hail").replaying = false
	panel._refresh()
	var duration_edit: LineEdit = panel.numbers.ensemble_duration.get_line_edit()
	duration_edit.grab_focus()
	await process_frame
	duration_edit.text = "1.2"
	check(duration_edit.has_focus() and conductor.set_enabled(false).is_empty(), "disable a conductor with an unfinished duration edit")
	panel._refresh()
	check(panel.ensemble() == other and is_equal_approx(mallet.emergence.duration, 0.3)
		and is_equal_approx(kit.emergence.duration, 0.3), "an unfinished duration edit is discarded when its conductor disappears")
	check(conductor.set_enabled(true).is_empty(), "restore the conductor after the duration edit check")
	panel.ensemble_choice.select(0)
	panel.ensemble_choice.item_selected.emit(0)
	panel.numbers.ensemble_gain.value = -3.0
	panel.ensemble_mix_inputs[kit.instrument_id].value = 6.0
	panel.ensemble_mix_inputs[mallet.instrument_id].value = -2.0
	check(conductor.master_gain_db == -3.0 and conductor.instrument_gains_db.get(kit.instrument_id) == 6.0
		and conductor.instrument_gains_db.get(mallet.instrument_id) == -2.0
		and other.master_gain_db == 0.0, "ensemble master and individual trims affect only the selected conductor")
	panel.actions.ensemble_reset.pressed.emit()
	check(conductor.instrument_gains_db.is_empty(), "panel resets the selected ensemble's trims")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = Vector3(0, 20, 20)
	panel.actions.ensemble_auto.pressed.emit()
	check(conductor.status.contains("Auto level"), "panel runs the existing ensemble auto-level")

	var general = scene.general_settings
	general.pressed.emit()
	panel.toggles.rain_enabled.button_pressed = true
	panel.toggles.rain_sound.button_pressed = true
	panel.toggles.rain_idle.button_pressed = true
	panel.numbers.rain_volume.value = 0.42
	check(clouds.rain.enabled and clouds.rain.sound and clouds.rain.idle_canopy and is_equal_approx(clouds.rain.volume, 0.42)
		and general.fields.cloud_rain_sound.button_pressed and is_equal_approx(general.fields.cloud_rain_volume.value, 0.42),
		"global rain controls synchronize with General settings")
	general.fields.cloud_rain_volume.value = 0.28
	panel._refresh()
	check(is_equal_approx(panel.numbers.rain_volume.value, 0.28), "panel follows rain changes made in General settings")
	general.tabs.current_tab = 5
	var opacity_edit: LineEdit = general.fields.cloud_rain_opacity.get_line_edit()
	opacity_edit.grab_focus()
	await process_frame
	opacity_edit.text = "0.37"
	panel.toggles.rain_idle.button_pressed = false
	check(opacity_edit.has_focus() and opacity_edit.text == "0.37",
		"panel synchronization preserves a focused, uncommitted General settings edit")
	general.fields.cloud_rain_opacity.apply()
	check(is_equal_approx(clouds.rain.opacity, 0.37), "the preserved rain edit can still be committed")
	panel.toggles.rain_idle.button_pressed = true
	panel.numbers.water_volume.value = 0.23
	var water = scene.get_node("WaterReceiver")
	water.build_audio("ShenSplash", 32)
	var water_bus := AudioServer.get_bus_index(water.audio_bus)
	check(is_equal_approx(water.volume, 0.23) and is_equal_approx(AudioServer.get_bus_volume_db(water_bus), linear_to_db(0.23)),
		"the shared splash bus applies the panel's global water volume")
	panel.numbers.water_volume.value = 1.0
	check(is_equal_approx(AudioServer.get_bus_volume_db(water_bus), 0.0), "maximum splash volume leaves the boosted signal at full bus level")
	panel.numbers.water_volume.value = 0.5
	check(is_equal_approx(AudioServer.get_bus_volume_db(water_bus), linear_to_db(0.5)),
		"half splash volume reproduces the previous maximum before limiting")
	panel.numbers.water_volume.value = 0.23
	general.dialog.get_cancel_button().pressed.emit()

	var other_canopy: int = clouds.create_cloud()
	var other_canopy_id: String = clouds.configurations[other_canopy].id
	check(conductor.set_route(other_canopy_id, [0], [], true, 0, mallet.instrument_id).is_empty(),
		"configure a second Rain Canopy")
	await create_timer(0.4).timeout
	var other_canopy_y: float = clouds.objects[other_canopy].global_position.y
	var cloud_ui = scene.cloud_controls
	cloud_ui._select(canopy_index)
	var old_canopy_y: float = clouds.objects[canopy_index].global_position.y
	cloud_ui.position_inputs[1].value = old_canopy_y + 12.0
	var raised_canopy_y: float = clouds.objects[canopy_index].global_position.y
	check(raised_canopy_y > old_canopy_y + 11.9, "manually raise the Rain Canopy in Clouds")
	check(is_equal_approx(clouds.objects[other_canopy].global_position.y, other_canopy_y),
		"manually raising one canopy leaves the other canopy unchanged")
	check(conductor.set_route(other_canopy_id, [0], [], false, 0, mallet.instrument_id).is_empty(),
		"remove the extra canopy route")
	clouds.delete_cloud(other_canopy)
	clouds.move_cloud(canopy_index, clouds.objects[canopy_index].position + Vector3.UP * 2.0)
	raised_canopy_y = clouds.objects[canopy_index].global_position.y
	kit.move_receiver(kit.global_position + Vector3.UP * 2.0)
	await create_timer(0.5).timeout
	raised_canopy_y += 2.0
	check(is_equal_approx(clouds.objects[canopy_index].global_position.y, raised_canopy_y),
		"automatic refitting follows the instrument while retaining manual height edits")
	cloud_ui._select(canopy_index)
	cloud_ui.position_inputs[1].value = old_canopy_y - 100.0
	check(conductor.canopy_plan().get("error", "").contains("too low"),
		"a manually lowered canopy reports unsafe clearance")
	cloud_ui.position_inputs[1].value = raised_canopy_y
	raised_canopy_y = clouds.objects[canopy_index].global_position.y
	var settings = scene.SettingsFile.new()
	var scene_data: Dictionary = settings._snapshot(scene)
	check(scene_data.clouds[canopy_index].has("canopy_manual_height_offset") and settings._validate(scene_data, scene).is_empty(),
		"the per-canopy adjustment is included in valid scene settings")
	var invalid_scene: Dictionary = scene_data.duplicate(true)
	invalid_scene.clouds[canopy_index].canopy_manual_height_offset = INF
	check(not settings._validate(invalid_scene, scene).is_empty(), "non-finite canopy height offsets are rejected")
	invalid_scene.clouds[canopy_index].canopy_manual_height_offset = clouds.MAX_CANOPY_MANUAL_HEIGHT + 1.0
	check(not settings._validate(invalid_scene, scene).is_empty(), "out-of-range canopy height offsets are rejected")
	var legacy_scene: Dictionary = scene_data.duplicate(true)
	legacy_scene.clouds[canopy_index].erase("canopy_manual_height_offset")
	check(settings._validate(legacy_scene, scene).is_empty(), "older scenes without manual offsets remain valid")
	var fitted_plan: Dictionary = conductor.canopy_plan()
	conductor.fit_canopies(fitted_plan)
	raised_canopy_y = clouds.objects[canopy_index].global_position.y
	var capture = scene.take_capture
	capture.settings = legacy_scene.duplicate(true)
	capture.active = true
	conductor.fit_canopies(fitted_plan)
	capture.active = false
	check(is_equal_approx(capture.settings.clouds[canopy_index].canopy_manual_height_offset,
		clouds.configurations[canopy_index].canopy_manual_height_offset),
		"a fitted canopy updates the manual offset in captured scene settings even when its geometry is unchanged")
	panel.toggles.ensemble_loop.button_pressed = true
	check(conductor.looping, "panel enables ensemble looping")
	panel.actions.ensemble_play.pressed.emit()
	check(conductor.active and conductor.members.size() == 2 and not other.active,
		"panel plays both ordinary and canopy routes on the selected conductor")
	check(is_equal_approx(clouds.objects[canopy_index].global_position.y, raised_canopy_y),
		"starting the ensemble preserves the manually raised canopy height")
	check(clouds.objects[musician_index].has_node("Rain") and clouds.objects[canopy_index].has_node("Rain"),
		"decorative rain follows all playing ensemble clouds, including the canopy")
	var canopy_member: Node
	for member in conductor.members:
		if member.cloud == clouds.objects[canopy_index]:
			canopy_member = member
	if canopy_member != null:
		var release_y: float = raised_canopy_y - clouds.objects[canopy_index].get_node("Volume").mesh.size.y * 0.12
		check(canopy_member.trajectory_plan.paths.values().all(func(drop): return is_equal_approx(drop.position.y, release_y)),
			"canopy trajectory timing uses the manually raised launch height")
	var sources := {}
	var hail = scene.get_node("Hail")
	var contact := func(stone, receiver, _note):
		if receiver == water:
			var owner: Node = hail.owner_of(stone)
			if is_instance_valid(owner) and (owner == musician or owner == canopy_member):
				var voice: AudioStreamPlayer3D = water.voices[(water.next_voice - 1 + water.voices.size()) % water.voices.size()]
				var velocity: float = 127.0 if owner.ignore_velocity else float(stone.get_meta("midi_velocity"))
				sources[owner] = is_equal_approx(voice.volume_db, -12.0 + linear_to_db(velocity / 127.0) + linear_to_db(2.0)) \
					and is_equal_approx(voice.max_db, 3.0 + linear_to_db(2.0)) and voice.max_distance == 240.0
	hail.collided.connect(contact)
	if canopy_member != null:
		hail.spawn(Vector3(100, 3, 150), Vector3.ZERO, 100, musician)
		hail.spawn(Vector3(105, 3, 150), Vector3.ZERO, 100, canopy_member)
		var deadline := Time.get_ticks_msec() + 15000
		while sources.size() < 2 and Time.get_ticks_msec() < deadline:
			await ticks(1)
	check(sources.size() == 2 and sources.values().all(func(boosted): return boosted) and water.next_voice >= 2,
		"both ensemble clouds produce real splashes with double the original amplitude and unchanged distance cutoff")
	check(clouds.rain_audio.level > 0.0 and clouds.rain_audio.players.size() == 2
		and clouds.rain_audio.players.all(func(player): return player.playing),
		"the ensemble drives the shared rain ambience")
	hail.collided.disconnect(contact)
	scene.take_capture.active = true
	panel._refresh()
	check(not panel.numbers.ensemble_gain.editable and not panel.numbers.rain_volume.editable
		and not panel.numbers.water_volume.editable and not panel.actions.ensemble_pause.disabled,
		"capture locks mix and shared sound changes while leaving transport available")
	panel.toggles.rain_sound.button_pressed = false
	check(clouds.rain.sound, "rain sound cannot change during capture")
	scene.take_capture.active = false
	panel._refresh()
	hail.replaying = true
	panel._ensemble_action("pause")
	check(not conductor.paused, "transport cannot be changed during replay even before the panel refreshes")
	panel._ensemble_loop(false)
	check(conductor.looping, "ensemble looping cannot be changed during replay")
	hail.replaying = false
	panel._refresh()
	panel.actions.ensemble_lower.pressed.emit()
	check(is_equal_approx(mallet.emergence.motion_duration, 0.3) and is_equal_approx(kit.emergence.motion_duration, 0.3)
		and not panel.numbers.ensemble_duration.editable, "actual ensemble lowering uses the shared duration and locks edits until motion finishes")
	var deadline := Time.get_ticks_msec() + 15000
	while (mallet.emergence.is_active() or kit.emergence.is_active()) and Time.get_ticks_msec() < deadline:
		await ticks(1)
	check(conductor.active and mallet.emergence.is_at_submerged_target() and kit.emergence.is_at_submerged_target(),
		"panel lowers every assigned instrument while the ensemble plays")
	panel.actions.ensemble_rise.pressed.emit()
	check(is_equal_approx(mallet.emergence.motion_duration, 0.3) and is_equal_approx(kit.emergence.motion_duration, 0.3),
		"actual ensemble rising uses the same shared duration")
	deadline = Time.get_ticks_msec() + 15000
	while (mallet.emergence.is_active() or kit.emergence.is_active()) and Time.get_ticks_msec() < deadline:
		await ticks(1)
	check(conductor.active and mallet.emergence.is_at_surface_target() and kit.emergence.is_at_surface_target(),
		"panel raises every assigned instrument while the ensemble plays")
	panel.actions.ensemble_pause.pressed.emit()
	check(conductor.paused and conductor.members.all(func(member): return member.paused), "panel pauses every ensemble member")
	panel.actions.ensemble_pause.pressed.emit()
	check(not conductor.paused and conductor.members.all(func(member): return not member.paused), "panel resumes every ensemble member")
	panel.actions.ensemble_stop.pressed.emit()
	check(not conductor.active and conductor.members.is_empty(), "panel stops the whole ensemble")
	hail.clear()
	await create_timer(0.5).timeout
	var saved_plan: Dictionary = conductor.canopy_plan()
	check(not saved_plan.has("error"), "calculate the stopped ensemble's refitted canopy")
	var saved_canopy_y: float = saved_plan.groups[canopy_index].position.y
	var saved_offset: float = clouds.configurations[canopy_index].canopy_manual_height_offset
	var scene_path := "user://performance-canopy-height-%d.json" % Time.get_ticks_usec()
	check(settings.export_settings(scene, scene_path).is_empty(), "save the adjusted canopy scene")
	var conductor_id: String = clouds.configurations[conductor_index].id
	var canopy_id: String = clouds.configurations[canopy_index].id
	var master_edit: LineEdit = panel.numbers.ensemble_gain.get_line_edit()
	master_edit.grab_focus()
	await process_frame
	master_edit.text = "-9"
	check(master_edit.has_focus() and conductor.set_enabled(false).is_empty(),
		"disable a conductor with an unfinished master edit")
	check(panel.ensemble() == other and other.master_gain_db == 0.0,
		"disabling the selected conductor cannot apply its unfinished master gain to another ensemble")
	check(conductor.set_enabled(true).is_empty(), "re-enable the original conductor")
	panel.ensemble_choice.select(0)
	panel.ensemble_choice.item_selected.emit(0)
	var trim_edit: LineEdit = panel.ensemble_mix_inputs[kit.instrument_id].get_line_edit()
	trim_edit.grab_focus()
	await process_frame
	trim_edit.text = "-11"
	check(trim_edit.has_focus(), "focus an unfinished trim edit before removing its conductor")
	clouds.delete_cloud(conductor_index)
	panel._refresh()
	check(panel.ensemble() == other and other.instrument_gains_db.is_empty(),
		"removing the selected conductor cannot apply its unfinished trim to another ensemble")
	check(other.set_enabled(false).is_empty(), "disable the unused conductor")
	panel._refresh()
	check(panel.ensemble() == null and panel.actions.ensemble_play.disabled, "removed conductors cannot remain selected")
	check(settings.import_settings(scene, scene_path).is_empty(), "restore the adjusted canopy scene")
	await create_timer(0.5).timeout
	var restored_canopy: int = clouds.find_cloud_index(canopy_id)
	var restored_conductor: int = clouds.find_cloud_index(conductor_id)
	check(restored_canopy >= 0 and restored_conductor >= 0, "restored scene retains the conductor and canopy")
	if restored_canopy >= 0 and restored_conductor >= 0:
		check(is_equal_approx(clouds.objects[restored_canopy].global_position.y, saved_canopy_y),
			"saved manual canopy height survives scene restore and automatic refitting")
		check(is_equal_approx(clouds.configurations[restored_canopy].canopy_manual_height_offset, saved_offset),
			"scene restore preserves the per-canopy manual height adjustment")
		var restored = clouds.conductors[restored_conductor]
		check(restored.play().is_empty() and is_equal_approx(clouds.objects[restored_canopy].global_position.y, saved_canopy_y),
			"restored manual canopy height survives ensemble playback")
		restored.stop()
	check(DirAccess.remove_absolute(ProjectSettings.globalize_path(scene_path)) == OK, "remove isolated canopy scene fixture")
	scene.queue_free()
	await process_frame
	check(DirAccess.remove_absolute(fixture) == OK, "remove isolated ensemble MIDI")
