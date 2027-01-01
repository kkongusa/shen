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


func screenshot(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join(name + ".png")) == OK, "capture emergence visual evidence")


func finish_motion(motion: Node) -> void:
	for index in 180:
		if not motion.is_active():
			return
		await ticks(1)
	check(false, "parameter test motion finishes within its deadline")


func playing_height(receiver: Node3D) -> float:
	var lowest := INF
	for point in receiver.launch_points().values():
		lowest = minf(lowest, point.y)
	return lowest


func click_emergence(button: Button) -> void:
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


func parameter_controls(scene: Node) -> void:
	var manager = scene.get_node("Instruments")
	var editor = scene.xylophone_controls
	var receivers: Array = [manager.get_instrument("xylophone"), manager.get_instrument("drum")]
	for receiver in receivers:
		check(receiver.set_enabled(true).is_empty(), "enable parameter-test receiver")
		receiver.emergence.droplet_amount = 0
		receiver.emergence.duration = 0.2
	for index in receivers.size():
		var receiver = receivers[index]
		var other = receivers[1 - index]
		var motion = receiver.emergence
		receiver.move_receiver(Vector3(index * 60, 6, 0))
		motion.clearance = 4
		check(motion.rise(0.2).is_empty(), "apply exact clearance from a higher initial pose")
		await finish_motion(motion)
		check(absf(playing_height(receiver) - 4.0) < 0.001, "clearance is an exact playing-point target, not a remembered minimum")
		for clearance in [10.0, 2.0]:
			check(motion.lower(0.2).is_empty(), "lower before changing clearance")
			await finish_motion(motion)
			motion.clearance = clearance
			check(motion.rise(0.2).is_empty(), "rise to a changed clearance")
			await finish_motion(motion)
			check(absf(playing_height(receiver) - clearance) < 0.001, "clearance increases and decreases without ratcheting")
		editor.select_instance(receiver.instrument_id)
		editor.pressed.emit()
		await ticks(2)
		var field: SpinBox = editor.emergence_inputs.clearance
		var line := field.get_line_edit()
		editor.dialog.grab_focus()
		line.grab_focus()
		await ticks(1)
		line.text = "7.5"
		await click_emergence(editor.emergence_buttons.rise)
		check(motion.is_active() and motion.clearance == 7.5, "a real click commits typed clearance before adjusting an already surfaced instrument")
		await finish_motion(motion)
		check(absf(playing_height(receiver) - 7.5) < 0.001, "surface reapplication reaches the typed target")
		other.move_receiver(Vector3((1 - index) * 60, 6, 0))
		other.emergence.droplet_amount = 0
		check(other.emergence.rise(0.2).is_empty(), "start an independent instrument while editing")
		line.grab_focus()
		await ticks(1)
		line.text = "5.5"
		await finish_motion(other.emergence)
		check(line.text == "5.5" and line.has_focus() and motion.clearance == 7.5, "another instance's completion preserves pending typed input without prematurely applying it")
		await click_emergence(editor.emergence_buttons.rise)
		await finish_motion(motion)
		check(absf(playing_height(receiver) - 5.5) < 0.001, "preserved typed input applies on the next explicit action")
		check(motion.lower(0.2).is_empty(), "submerge before editing its depth")
		await finish_motion(motion)
		editor.emergence_inputs.submerged_margin.value = 3.0
		motion.duration = 0.2
		editor.update_controls()
		await click_emergence(editor.emergence_buttons.lower)
		check(motion.is_active(), "Lower reapplies a changed margin while already submerged")
		await finish_motion(motion)
		check(absf(receiver.global_position.y + motion._offset_bounds().end.y + 3.0) < 0.001, "the submerged margin changes the conservative model depth")
		receiver.global_position.y += 0.33
		motion.restore_settings(motion.settings_snapshot(), false)
		check(motion.is_at_submerged_target(), "loading a depth saved for an older, differently sized model re-seats the instrument")
		motion.duration = 7
		check(motion.rise(0.2).is_empty(), "start a one-off fast rise")
		check(motion.duration == 7 and motion.motion_duration == 0.2 and motion.settings_snapshot().duration == 7, "an operation duration override never overwrites the saved default")
		await finish_motion(motion)
		check(motion.lower().is_empty() and motion.motion_duration == 7, "the next command without an override uses the retained default")
		motion.cancel()
		var legacy: Dictionary = motion.settings_snapshot()
		legacy.erase("motion_duration")
		check(motion.validate_settings(legacy).is_empty(), "older saved emergence settings remain valid without a separate operation duration")
		motion.restore_settings(legacy, false)
		check(motion.motion_duration == 7, "older settings infer operation timing from their original duration")
		motion.duration = 0.2
		check(motion.rise(1.0).is_empty(), "start an override longer than the configured duration")
		await ticks(20)
		var progress: Dictionary = motion.settings_snapshot()
		check(progress.elapsed > progress.duration and motion.validate_settings(progress).is_empty(), "saved progress validates against operation timing, not the shorter default")
		motion.restore_settings(progress, true)
		check(motion.motion_duration == 1.0 and motion.elapsed == progress.elapsed and motion.duration == 0.2, "replay restores both timing fields and in-progress position metadata")
		motion.restore_settings({}, false)
		editor.update_controls()
		line.grab_focus()
		await ticks(1)
		line.text = "6.5"
		var other_clearance: float = other.emergence.clearance
		editor.select_instance(other.instrument_id)
		await ticks(1)
		check(motion.clearance == 6.5 and other.emergence.clearance == other_clearance, "switching instances commits pending input only to its original instrument")
		motion.restore_settings({}, false)
		editor.dialog.hide()
	editor.select_instance(receivers[0].instrument_id)


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.island_controls.enabled.button_pressed = false
	scene.ocean.get_node("Water").map_size = 128
	scene.ocean.get_node("Water/WaterSprayEmitter").visible = false
	scene.ambient_volume_slider.value = 0.0
	await ticks(60)
	await parameter_controls(scene)
	var manager = scene.get_node("Instruments")
	var mallet = manager.get_instrument("xylophone")
	var drum = manager.get_instrument("drum")
	check(mallet.set_enabled(true).is_empty() and drum.set_enabled(true).is_empty(), "enable both supported emergence types")
	var glow: Dictionary = mallet.glow.settings.duplicate(true)
	glow.mode = "emergence"
	check(mallet.glow.configure(glow).is_empty(), "configure triggered glow before capture and rendering")
	mallet.move_receiver(Vector3(0, 6, 0))
	mallet.global_rotation.y = 0.4
	drum.move_receiver(Vector3(60, 6, 0))
	drum.global_rotation.y = -0.5
	var mallet_pose: Transform3D = mallet.global_transform
	var drum_pose: Transform3D = drum.global_transform
	var motion = mallet.emergence
	var pad_motion = drum.emergence
	var terminal: Array = []
	motion.finished.connect(func(action, completed, message): terminal.append([action, completed, message]))
	var cloud_index: int = scene.get_node("Clouds").create_cloud()
	var score = scene.get_node("Clouds").emitters[cloud_index]
	score.cloud.visible = false
	check(score.set_target(mallet.instrument_id).is_empty(), "reference the emerging mallet")
	scene.xylophone_controls.select_instance(mallet.instrument_id)
	scene.xylophone_controls.emergence_inputs.duration.value = 0.8
	scene.xylophone_controls.emergence_inputs.clearance.value = 4.5
	scene.xylophone_controls.emergence_inputs.droplet_amount.value = 50
	scene.xylophone_controls.select_instance(drum.instrument_id)
	scene.xylophone_controls.emergence_inputs.droplet_amount.value = 0
	scene.xylophone_controls.select_instance(mallet.instrument_id)
	check(motion.droplet_amount == 50 and pad_motion.droplet_amount == 0, "the native droplet control is independent for each instrument")
	scene.xylophone_controls.pressed.emit()
	await screenshot("emergence-droplet-controls")
	scene.xylophone_controls.dialog.hide()
	scene.xylophone_controls.emergence_buttons.prepare_submerged.pressed.emit()
	check(motion.state == "submerged" and mallet.global_position.y + motion._offset_bounds().end.y < -0.5, "native Prepare submerged puts the entire instrument below mean water")
	check(mallet.global_basis.is_equal_approx(mallet_pose.basis) and mallet.global_position.x == mallet_pose.origin.x and mallet.global_position.z == mallet_pose.origin.z, "preparation preserves horizontal placement and rotation")
	var manual_notes: Array[int] = [39]
	check(mallet.bars[0].collision_layer == 0 and not mallet.drop(manual_notes).is_empty(), "submerged instruments cannot produce premature manual impacts")
	check(score.play().contains("raising") and score.calibrate().contains("raising") and score.place_above_target().contains("raising"), "uncalibrated MIDI, cloud placement and calibration require a stable reference")
	check(pad_motion.prepare_submerged().is_empty(), "prepare the drum independently")
	check(pad_motion.droplets == null, "zero droplet amount avoids allocating a spray")
	await _check_geometry(scene, mallet)
	await _check_geometry(scene, drum)
	check(motion.rise(NAN).contains("duration") and motion.state == "submerged", "non-finite command durations fail before changing the submerged pose")
	var prefix := ProjectSettings.globalize_path("user://emergence-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var path := prefix + ".json"
	check(scene.take_capture.start(path, scene).is_empty(), "capture a complete emergence performance")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = mallet_pose.origin + mallet_pose.basis * Vector3(0, 14, 42)
	camera.look_at(mallet_pose.origin + mallet_pose.basis * Vector3(0, -3, -5))
	scene.get_node("Controls").hide()
	scene.xylophone_controls.emergence_buttons.rise.pressed.emit()
	check(motion.is_active() and motion.duration == 0.8 and motion.clearance == 4.5, "native Rise uses the instance's configured duration and clearance")
	check(mallet.bars[0].collision_layer != 0, "rising instruments can intercept physical hail before motion finishes")
	check(scene.xylophone_controls.emergence_inputs.droplet_amount.editable, "droplet amount remains adjustable during animation")
	check(pad_motion.rise(1.2).is_empty(), "scripts can start another instrument concurrently")
	check(not motion.lower().is_empty() and not motion.rise(NAN).is_empty(), "overlapping or invalid commands fail explicitly")
	await ticks(14)
	check(mallet.global_position.y > motion.from_y and mallet.global_position.y < motion.to_y, "rising interpolates rather than teleporting to the surface")
	await screenshot("emergence-crossing")
	var first_result: Array = await motion.finished
	check(first_result[0] == "rising" and first_result[1] and pad_motion.is_active(), "a per-instance await completes without waiting for another instrument")
	var second_result: Array = await pad_motion.finished
	check(second_result[1] and terminal.size() == 1, "each accepted animation completes exactly once")
	check(is_equal_approx(mallet.global_position.y, motion.to_y) and is_equal_approx(drum.global_position.y, pad_motion.to_y) and mallet.bars[0].collision_layer != 0 and drum.body.collision_layer != 0, "both instrument types retain collision surfaces after reaching the surface")
	check(not pad_motion.droplets.visible and pad_motion.droplets.multimesh.visible_instance_count == 0, "zero droplet amount keeps spray hidden while motion and ripple effects still complete")
	var lowest := INF
	for point in mallet.launch_points().values():
		lowest = minf(lowest, point.y)
	check(lowest >= 4.49 and mallet.global_basis.is_equal_approx(mallet_pose.basis) and drum.global_basis.is_equal_approx(drum_pose.basis), "the emerged playing surface has the requested mean-water clearance without changing rotation")
	await screenshot("emergence-surfaced")
	score.cloud.visible = true
	check(score.place_above_target().is_empty(), "cloud alignment can be sequenced after emergence")
	score.source_notes = [{"time": 0.1, "note": 60, "velocity": 100, "channel": 0}]
	score.duration = 0.2
	score._filter_notes()
	check(score.set_playback_options(true, false, 0, 0).is_empty() and score.play().is_empty(), "start a continuous MIDI loop after emergence")
	await ticks(90)
	check(mallet.next_voice > 0, "post-emergence MIDI triggers a real collision and sound")
	check(motion.lower(0.8).is_empty() and pad_motion.lower(0.8).is_empty() and score.active, "scripts can lower multiple instruments without interrupting MIDI")
	await motion.finished
	if pad_motion.is_active():
		await pad_motion.finished
	check(not pad_motion.is_active() and motion.state == "submerged" and pad_motion.state == "submerged", "parallel lowering leaves both instruments fully submerged")
	check(score.active, "the loop remains active after the reference instrument submerges")
	score.stop()
	scene.take_capture.stop()
	scene.preferences_path = prefix + ".cfg"
	scene.general_settings.default_buttons.instrument.pressed.emit()
	var defaults: Dictionary = preload("res://preferences_file.gd").new().load_preferences(scene.preferences_path)
	check(defaults.menus.instruments[0].emergence.clearance == 4.5 and defaults.menus.instruments[0].emergence.state == "submerged", "Save as default retains per-instance emergence configuration and surface destination")
	check(defaults.menus.instruments[0].emergence.droplet_amount == 50 and defaults.menus.instruments[1].emergence.droplet_amount == 0, "Save as default retains each instrument's droplet amount")
	var take = preload("res://take_file.gd").new()
	check(take.load_take(path, scene).is_empty(), "emergence take with dynamic effects and poses validates")
	check(not take.data.ripple_events.is_empty() and scene.ripples.enabled, "water crossings generate captured numerical ripple events")
	var sample_time := -1.0
	var sampled: Dictionary = {}
	for frame in take.data.performance:
		if frame.has("instruments"):
			for item in frame.instruments:
				if item.id == mallet.instrument_id and item.emergence.state == "rising" and item.emergence.activity > 0.05:
					sample_time = float(frame.time)
					sampled = item
					break
		if sample_time >= 0:
			break
	check(sample_time >= 0, "takes retain live emergence progress and water shedding")
	var replay = load("res://waves1.tscn").instantiate()
	replay.use_preferences = false
	root.add_child(replay)
	await process_frame
	check(take.apply_at(sample_time, replay).is_empty(), "offline replay restores an in-progress emergence")
	var replay_mallet = replay.get_node("Instruments").get_instrument(mallet.instrument_id)
	check(replay_mallet.global_position.is_equal_approx(Vector3(sampled.position[0], sampled.position[1], sampled.position[2])) and replay_mallet.emergence.droplets != null and replay_mallet.emergence.droplets.visible, "replay restores both instrument pose and deterministic droplets")
	check(replay_mallet.emergence.droplets.multimesh.visible_instance_count == 48, "captured 50-percent spray replays with half the original droplet count")
	check(replay_mallet.glow.settings.mode == "emergence" and replay_mallet.glow.strength() > 0.0 and not replay_mallet.glow.bindings.is_empty(), "captured rise restores glowing instrument materials during faithful replay")
	var replay_spray := _spray_transforms(replay_mallet.emergence)
	var spray: Dictionary = sampled.emergence.duplicate(true)
	spray.droplet_amount = 0
	replay_mallet.emergence.restore_settings(spray, true)
	check(not replay_mallet.emergence.droplets.visible and replay_mallet.emergence.droplets.multimesh.visible_instance_count == 0, "turning droplet amount off hides an already-created spray")
	spray.droplet_amount = 200
	replay_mallet.emergence.restore_settings(spray, true)
	check(replay_mallet.emergence.droplets.visible and replay_mallet.emergence.droplets.multimesh.visible_instance_count == 192, "maximum droplet amount doubles the rendered density")
	replay_mallet.emergence.restore_settings(sampled.emergence, true)
	var replay_y: float = replay_mallet.global_position.y
	await ticks(4)
	check(replay_mallet.global_position.y == replay_y, "offline replay never independently advances a live animation")
	check(take.apply_at(sample_time, replay).is_empty() and replay_mallet.global_position.y == replay_y, "reapplying a replay time is idempotent")
	check(_spray_transforms(replay_mallet.emergence) == replay_spray, "mesh-attached spray is identical when replaying the same captured instant")
	for index in range(take.data.performance.size() - 1):
		var a: Dictionary = take.data.performance[index]
		var b: Dictionary = take.data.performance[index + 1]
		if not a.has("instruments") or not b.has("instruments"):
			continue
		var first: Dictionary = a.instruments[0]
		var second: Dictionary = b.instruments[0]
		if first.emergence.state != "rising" or second.emergence.state != "rising":
			continue
		var middle: float = (float(a.time) + float(b.time)) * 0.5
		check(take.apply_at(middle, replay).is_empty() and is_equal_approx(replay_mallet.global_position.y, (float(first.position[1]) + float(second.position[1])) * 0.5), "offline emergence interpolates between captured poses")
		var middle_y: float = replay_mallet.global_position.y
		check(take.apply_at(middle, replay).is_empty() and replay_mallet.global_position.y == middle_y, "interpolated replay is repeatable without cumulative pose drift")
		break
	var settings = preload("res://settings_file.gd").new()
	var saved: Dictionary = settings._snapshot(scene)
	var old := saved.duplicate(true)
	for item in old.instruments:
		item.erase("emergence")
	check(settings._validate(old, scene).is_empty(), "older scenes without emergence configuration remain valid")
	var older_emergence := saved.duplicate(true)
	for item in older_emergence.instruments:
		item.emergence.erase("droplet_amount")
	check(settings._validate(older_emergence, scene).is_empty() and settings._apply(scene, older_emergence, {}, {}).is_empty() and motion.droplet_amount == 100 and pad_motion.droplet_amount == 100, "older emergence scenes restore the original droplet amount")
	for value in [-1.0, 201.0, NAN, "lots"]:
		var bad_amount := saved.duplicate(true)
		bad_amount.instruments[0].emergence.droplet_amount = value
		check(not settings._validate(bad_amount, scene).is_empty(), "invalid saved droplet amounts are rejected")
	var invalid := saved.duplicate(true)
	invalid.instruments[0].emergence.duration = NAN
	check(not settings._validate(invalid, scene).is_empty(), "invalid saved emergence parameters are rejected atomically")
	check(settings._apply(scene, saved, {}, {}).is_empty() and motion.state == "submerged" and not motion.is_active(), "saved submerged poses restore without autoplaying")
	check(motion.droplet_amount == 50 and pad_motion.droplet_amount == 0 and scene.xylophone_controls.emergence_inputs.droplet_amount.value == 50, "scene import restores droplet settings and refreshes the selected control")
	check(motion.rise(1.0).is_empty(), "a restored submerged instrument can rise to its saved surface goal")
	await ticks(8)
	scene._toggle_preview_pause()
	var paused_y: float = mallet.global_position.y
	var paused_elapsed: float = motion.elapsed
	await ticks(8)
	check(mallet.global_position.y == paused_y and motion.elapsed == paused_elapsed, "preview pause freezes emergence motion and its timeline")
	scene._toggle_preview_pause()
	var before_cancel := terminal.size()
	motion.cancel("Test cancellation")
	await ticks(4)
	check(terminal.size() == before_cancel + 1 and not terminal.back()[1] and mallet.global_position.y == paused_y and not motion.is_playable(), "cancellation reports a terminal failure once and leaves the partial instrument unplayable")
	check(motion.rise(0.4).is_empty(), "a cancelled rise can resume from its current pose")
	await motion.finished
	check(motion.is_playable(), "resumed emergence becomes playable only on completion")
	check(motion.lower(1.0).is_empty(), "start lowering before disabling the instrument")
	await ticks(4)
	var before_disable := terminal.size()
	check(mallet.set_enabled(false).is_empty() and terminal.size() == before_disable + 1 and not terminal.back()[1], "disabling an instrument cancels the command exactly once")
	check(mallet.set_enabled(true).is_empty() and motion.rise(0.3).is_empty(), "reenabling permits an explicit return to the surface")
	await motion.finished
	check(motion.lower(1.0).is_empty(), "start lowering before a mid-animation scene save")
	await ticks(4)
	var middle_scene: Dictionary = settings._snapshot(scene)
	var middle_position: Vector3 = mallet.global_position
	check(settings._apply(scene, middle_scene, {}, {}).is_empty() and motion.state == "stopped" and mallet.global_position == middle_position, "a mid-animation scene import holds its saved pose without resuming motion")
	await ticks(4)
	check(mallet.global_position == middle_position, "imported motion remains stopped until a new explicit command")
	check(motion.rise(0.3).is_empty(), "a held imported pose can rise again")
	await motion.finished
	check(motion.lower(1.0).is_empty(), "start lowering before removal")
	check(manager.remove_instrument(mallet.instrument_id).is_empty() and not terminal.back()[1], "deleting an animated instrument reports cancellation")
	replay.queue_free()
	await process_frame
	var output := prefix + ".mp4"
	var status := [""]
	scene.offline_export.status_changed.connect(func(message): status[0] = message)
	var export_error: String = scene.offline_export.start(path, output, 320, 180, 30, scene)
	check(export_error.is_empty(), "start an independent offline emergence render: " + export_error)
	if export_error.is_empty():
		check(pad_motion.rise().contains("offline"), "live emergence commands reject changes during offline rendering")
		var deadline := Time.get_ticks_msec() + 120000
		while scene.offline_export.active and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not scene.offline_export.active and status[0].begins_with("Saved ") and FileAccess.file_exists(output), "offline MP4 renders the captured emergence after the live instrument is deleted: " + status[0])
	DirAccess.remove_absolute(output)
	DirAccess.remove_absolute(scene.preferences_path)
	scene.queue_free()
	await process_frame
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(take.audio_path)
	await _repeat_emergence()
	print("Ocean emergence: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))


func _spray_transforms(motion: Node) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for index in motion.droplets.multimesh.visible_instance_count:
		result.append(motion.droplets.multimesh.get_instance_transform(index))
	return result


func _on_geometry(meshes: Array[Node], point: Vector3, edge: bool) -> bool:
	for mesh in meshes:
		var local: Vector3 = mesh.to_local(point)
		var box: AABB = mesh.get_aabb()
		if not box.grow(0.0002).has_point(local):
			continue
		var boundaries := 0
		for axis in 3:
			if minf(absf(local[axis] - box.position[axis]), absf(local[axis] - box.end[axis])) < 0.0002:
				boundaries += 1
		if boundaries >= (2 if edge else 1):
			return true
	return false


func _check_geometry(scene: Node, receiver: Node3D) -> void:
	var motion = receiver.emergence
	var saved_pose := receiver.global_transform
	var saved_amount: float = motion.droplet_amount
	var saved_time: float = motion.effects_time
	var saved_activity: float = motion.activity
	var meshes: Array[Node] = receiver.find_children("*", "MeshInstance3D", true, false)
	var water_y: float = scene.ocean.get_node("Water").global_position.y
	for rotation in [Vector3(0, 0.4, 0), Vector3(0.18, 0.7, -0.12)]:
		receiver.global_rotation = rotation
		receiver.global_position.y = water_y - (meshes[0].to_global(meshes[0].get_aabb().get_center()).y - receiver.global_position.y)
		motion._measure()
		motion._update_waterline()
		check(not motion.waterline_lengths.is_empty(), "real mesh contours intersect water for " + receiver.instrument_id)
		for index in 96:
			check(_on_geometry(meshes, receiver.to_global(motion._edge(index)), true), "shedding origins lie on actual component edges, including rotated tapered bars")
		for index in range(0, motion.waterline_edges.size(), 2):
			var point: Vector3 = receiver.to_global(motion.waterline_edges[index].lerp(motion.waterline_edges[index + 1], 0.5))
			check(absf(point.y - water_y) < 0.0002 and _on_geometry(meshes, point, false), "waterline contours lie on actual mesh surfaces at mean sea level")
		motion.droplet_amount = 200
		motion.activity = 1.0
		motion.effects_time = 0.25
		motion._update_effects()
		var visible := 0
		for index in motion.droplets.multimesh.visible_instance_count:
			var drop: Transform3D = motion.droplets.multimesh.get_instance_transform(index)
			if drop.basis.get_scale().is_zero_approx():
				continue
			visible += 1
			var age := fmod(motion.effects_time + index * 0.137, 1.2)
			var origin := drop.origin - Vector3(sin(index * 2.4), 0, cos(index * 2.4)) * age * 0.7
			origin.y += 4.9 * age * age - (3.0 * age if index % 3 == 0 else 0.0)
			check(drop.origin.y >= water_y - 0.0002 and _on_geometry(meshes, origin, index % 3 != 0), "rendered spray traces back to real geometry and never appears below water")
		check(visible > 0, "geometry-attached spray renders visible droplets")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var saved_camera := camera.global_transform
	var controls: CanvasLayer = scene.get_node("Controls")
	var controls_visible := controls.visible
	var wave_scales: Array[float] = []
	for cascade in scene.ocean.get_node("Water").parameters:
		wave_scales.append(cascade.displacement_scale)
		cascade.displacement_scale = 0.0
	controls.hide()
	var target := receiver.to_global(Vector3(0, 0, -7))
	target.y = water_y
	camera.global_position = target + Vector3(8, 22, 32)
	camera.look_at(target)
	await ticks(3)
	await screenshot("mesh-emission-" + receiver.instrument_id)
	camera.global_transform = saved_camera
	controls.visible = controls_visible
	for index in wave_scales.size():
		scene.ocean.get_node("Water").parameters[index].displacement_scale = wave_scales[index]
	receiver.global_transform = saved_pose
	motion.droplet_amount = saved_amount
	motion.effects_time = saved_time
	motion.activity = saved_activity
	motion._update_effects()


func _repeat_emergence() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.process_mode = Node.PROCESS_MODE_DISABLED
	var instrument = scene.get_node("Instruments").get_instrument("xylophone")
	check(instrument.set_enabled(true).is_empty(), "enable the repeated-emergence receiver")
	instrument.move_receiver(Vector3(0, 6, 0))
	var motion = instrument.emergence
	var completed := [0]
	motion.finished.connect(func(_action, success, _message):
		if success:
			completed[0] += 1)
	var peak_tiles := 0
	for cycle in 20:
		for action in ["rise", "lower"]:
			check(motion.call(action, 4.0).is_empty(), "start repeated emergence cycle %d %s" % [cycle + 1, action])
			for frame in 241:
				motion._physics_process(1.0 / 60.0)
				if scene.ripples.enabled:
					scene.ripples.simulation.step()
					peak_tiles = maxi(peak_tiles, scene.ripples.simulation.tiles.size())
			if cycle == 0 and action == "rise":
				scene.ripple_controls.pressed.emit()
				check(not scene.ripple_controls.clear_button.disabled, "emergence alone makes Clear all ripples immediately available")
				await screenshot("emergence-ripple-controls")
				scene.ripple_controls.dialog.hide()
	check(completed[0] == 40 and motion.state == "submerged", "twenty uninterrupted rise/lower cycles complete without cancelling")
	check(scene.get_node("Hail").bodies.is_empty() and instrument.next_voice == 0, "emergence spray never spawns physical hail or plays notes")
	var sim = scene.ripples.simulation
	check(sim.runtime_error.is_empty() and not sim.capacity_limited and peak_tiles < sim.MAX_TILES, "repeated emergence remains below the unchanged 128-tile budget")
	print("Repeated emergence: 20 cycles, peak ", peak_tiles, " active ripple tiles")
	for frame in 3600:
		sim.step()
	check(sim.tiles.is_empty(), "old emergence waves naturally retire after emission stops")
	check(scene.ripples.hail_impact(Vector2.ZERO, 0.12, 0.65).is_empty(), "new impacts still work after natural retirement")
	scene.ripple_controls.clear_button.pressed.emit()
	check(sim.tiles.is_empty() and sim.pending.is_empty(), "Clear all ripples remains usable after repeated emergence")
	for index in sim.MAX_TILES:
		check(sim.impact(Vector2(1000 + index * 64, 1000), 0.4, 0.5).is_empty(), "reserve the GPU budget away from the emerging instrument")
	check(motion.rise(0.8).is_empty(), "start emergence while unrelated waves fill the GPU budget")
	for frame in 49:
		motion._physics_process(1.0 / 60.0)
		sim.step()
	check(completed[0] == 41 and motion.state == "surface" and sim.runtime_error.is_empty(), "decorative ripple capacity pressure never cancels instrument motion")
	check(scene.status.text.contains("Ripple GPU budget") and sim.capacity_limited, "limited emergence ripples produce an explicit warning")
	var demo_events: Array[String] = []
	scene.ripples.event_occurred.connect(func(kind, _position, _strength, _radius): demo_events.append(kind))
	scene.ripples.drop()
	scene.ripples._process(2.0)
	check(demo_events == ["drop", "impact"] and not scene.ripples.ball.visible, "capacity-limited demo impacts still record the falling object's disappearance")
	scene.ripple_controls.clear_button.pressed.emit()
	check(not sim.capacity_limited and scene.status.text == "All ripples cleared.", "manual recovery clears both capacity pressure and the warning")
	check(motion.lower(1.0).is_empty(), "start lowering to adjust live droplet density")
	scene.xylophone_controls.emergence_inputs.droplet_amount.value = 0
	motion._physics_process(1.0 / 60.0)
	check(motion.is_active() and not motion.droplets.visible and motion.droplets.multimesh.visible_instance_count == 0, "the native control can turn off droplets without interrupting an animation")
	scene.xylophone_controls.emergence_inputs.droplet_amount.value = 200
	motion._physics_process(1.0 / 60.0)
	check(motion.is_active() and motion.droplets.visible and motion.droplets.multimesh.visible_instance_count == 192, "the native control can increase live droplet density without restarting the animation")
	scene.queue_free()
	await process_frame
