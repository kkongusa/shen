extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var ripples = scene.ripples
	var controls = scene.ripple_controls
	var water = scene.ocean.get_node("Water")
	water.map_size = 128
	water.get_node("WaterSprayEmitter").visible = false
	scene.island_controls.enabled.button_pressed = false
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = Vector3(0, 10, 23)
	camera.look_at(Vector3.ZERO)
	check(not ripples.enabled and ripples.simulation == null, "ripples default off without a GPU simulation")
	check(not water.material_override.get_shader_parameter("ripple_enabled"), "ocean shader defaults to its original path")
	check(ripples.hail_impact(Vector2.ZERO, 0.12, 0.65).is_empty(), "an emergence-style splash automatically enables ripples")
	check(controls.enabled.button_pressed and not controls.clear_button.disabled and not controls.automatic.disabled, "automatic enable immediately refreshes recovery controls without toggling or reopening")
	controls.pressed.emit()
	await process_frame
	check(controls.activity.text.contains("1 / 128"), "the ripple dialog exposes actual active GPU tile usage")
	check(controls.automatic.get_parent().name == "Diagnostics" and controls.drop_button.get_parent().get_parent().name == "Diagnostics" and controls.clear_button.get_parent().name == "Layout", "test-object controls are grouped separately from shared ripple controls")
	check(controls.radius.get_global_rect().end.y <= controls.dialog.get_ok_button().get_global_rect().position.y, "ripple diagnostics fit above the dialog close button")
	controls.dialog.hide()
	root.content_scale_factor = 1.4
	controls.pressed.emit()
	await process_frame
	check(controls.radius.get_global_rect().end.y <= controls.dialog.get_ok_button().get_global_rect().position.y, "ripple diagnostics fit at maximum UI scale")
	root.content_scale_factor = 1.0
	controls.clear_button.pressed.emit()
	check(ripples.simulation.tiles.is_empty() and ripples.simulation.pending.is_empty(), "the visible Clear all ripples button clears an automatically enabled simulation")
	controls.dialog.hide()
	controls.enabled.button_pressed = false
	controls.enabled.button_pressed = true
	check(ripples.enabled and ripples.simulation != null, "enabling creates the simulation")
	if ripples.simulation == null:
		quit(1)
		return
	var sim = ripples.simulation
	check(water.material_override.get_shader_parameter("ripple_enabled"), "enabling connects the ocean shader")
	sim.set_process(false)
	water.set_process(false)
	water.wave_generator.set_process(false)
	water.wave_generator.pass_num_cascades_remaining = 0
	sim.clear()
	await RenderingServer.frame_post_draw
	var device: RenderingDevice = RenderingServer.get_rendering_device()
	var blank: PackedByteArray = device.texture_get_data(sim.textures[sim.current].rid, 0)
	sim.impact(ripples.center, 0.4, 1.0)
	for i in 26:
		sim.step()
	await RenderingServer.frame_post_draw
	var disturbed: PackedByteArray = device.texture_get_data(sim.textures[sim.current].rid, 0)
	check(disturbed.size() == blank.size() and disturbed != blank, "impact modifies the GPU height field")
	var initial_field: Dictionary = sim.capture_state()
	var invalid_field := initial_field.duplicate(true)
	invalid_field.quiet_height = NAN
	check(not sim.validate_state(invalid_field).is_empty(), "saved ripple retirement thresholds reject non-finite values")
	for i in 8:
		sim.step()
	var continued: PackedByteArray = device.texture_get_data(sim.textures[sim.current].rid, 0)
	check(sim.restore_state(initial_field).is_empty(), "restore compressed numerical ripple state")
	check(device.texture_get_data(sim.textures[sim.current].rid, 0) == disturbed, "restored initial ripple field is byte-identical")
	for i in 8:
		sim.step()
	check(device.texture_get_data(sim.textures[sim.current].rid, 0) == continued, "restored ripples evolve identically through tile activity updates")
	var legacy_field := initial_field.duplicate(true)
	legacy_field.erase("quiet_height")
	check(sim.restore_state(legacy_field).is_empty() and sim.quiet_height == sim.LEGACY_QUIET_HEIGHT, "older captured fields retain their original numerical retirement threshold")
	check(sim.restore_state(initial_field).is_empty(), "return to the original ripple field")
	var original_center: Vector2 = ripples.center
	check(ripples.hail_impact(original_center + Vector2(96, 96), 0.4, 1.0).is_empty(), "a distant physical water impact succeeds")
	await RenderingServer.frame_post_draw
	check(ripples.center == original_center and device.texture_get_data(sim.textures[sim.current].rid, 0) == disturbed, "distant hail neither recenters nor clears existing waves")
	ripples.set_center(original_center + Vector2(64, 0))
	await RenderingServer.frame_post_draw
	check(device.texture_get_data(sim.textures[sim.current].rid, 0) == disturbed, "moving the demo drop position preserves existing waves")
	ripples.set_center(original_center)
	sim.clear()
	sim.step()
	await RenderingServer.frame_post_draw
	check(device.texture_get_data(sim.textures[sim.current].rid, 0) == blank, "clear resets both height-field buffers")
	controls.automatic.button_pressed = true
	ripples.auto_time = ripples.AUTO_INTERVAL - 0.01
	ripples._process(0.02)
	check(ripples.falling and ripples.ball.visible, "automatic mode starts a drop")
	controls.automatic.button_pressed = false
	ripples.clear()
	sim.set_process(true)
	water.set_process(true)
	water.wave_generator.set_process(true)

	scene.preview_pause.pressed.emit()
	check(scene.preview_paused and not ripples.can_process() and not sim.can_process(), "preview pause stops ripple simulation")
	check(controls.drop_button.disabled, "drop is unavailable while paused")
	scene.preview_pause.pressed.emit()
	check(ripples.can_process() and sim.can_process(), "preview resume restores ripple processing")

	var settings = preload("res://settings_file.gd").new()
	controls.strength.value = 0.7
	var snapshot: Dictionary = settings._snapshot(scene)
	check(snapshot.ripples.enabled and is_equal_approx(snapshot.ripples.strength, 0.7), "settings include ripple controls")
	check(settings._validate(snapshot, scene).is_empty(), "ripple settings validate")
	var invalid: Dictionary = snapshot.duplicate(true)
	invalid.ripples.radius = -1
	check(not settings._validate(invalid, scene).is_empty(), "invalid ripple settings are rejected")
	var legacy: Dictionary = snapshot.duplicate(true)
	legacy.erase("ripples")
	check(settings._validate(legacy, scene).is_empty(), "older settings remain valid")
	check(settings._apply(scene, legacy, {}, {}).is_empty() and not ripples.enabled, "older settings disable ripples")
	check(settings._apply(scene, snapshot, {}, {}).is_empty() and ripples.enabled, "settings restore ripple controls")

	var prefix := ProjectSettings.globalize_path("user://waves1-ripple-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var take_path := prefix + ".json"
	var no_ripple_path := prefix + "-without-events.json"
	var invalid_path := prefix + "-invalid.json"
	var output := prefix + ".mp4"
	var output_without := prefix + "-without-events.mp4"
	var image_path := prefix + ".png"
	var image_without_path := prefix + "-without-events.png"
	var error: String = scene.take_capture.start(take_path, scene)
	check(error.is_empty(), "take capture starts: " + error)
	if not error.is_empty():
		scene.queue_free()
		quit(1)
		return
	check(controls.enabled.disabled and controls.place_button.disabled and not controls.drop_button.disabled, "take locks ripple settings but allows drops")
	ripples.drop()
	var impact_deadline := Time.get_ticks_msec() + 10000
	while ripples.falling and Time.get_ticks_msec() < impact_deadline:
		await process_frame
	check(not ripples.falling, "the recorded demo drop physically reaches water")
	var tail_deadline := Time.get_ticks_msec() + 400
	while Time.get_ticks_msec() < tail_deadline:
		await process_frame
	scene.take_capture.stop()
	var take = preload("res://take_file.gd").new()
	error = take.load_take(take_path, scene)
	check(error.is_empty(), "captured take loads: " + error)
	if not error.is_empty():
		scene.queue_free()
		quit(1)
		return
	check(take.data.ripple_events.size() == 2, "take records drop and impact events")
	if take.data.ripple_events.size() == 2:
		check(take.data.ripple_events[0].kind == "drop" and take.data.ripple_events[1].kind == "impact", "take preserves event order")
	var impact_time: float = take.data.ripple_events.back().time
	var comparison_time := minf(impact_time + 0.2, float(take.data.duration) - 0.1)
	check(not controls.enabled.disabled and not controls.place_button.disabled, "take restores ripple settings controls")
	var bad_take: Dictionary = take.data.duplicate(true)
	bad_take.ripple_events[0].position = [999999.0, 999999.0]
	var invalid_file := FileAccess.open(invalid_path, FileAccess.WRITE)
	invalid_file.store_string(JSON.stringify(bad_take))
	invalid_file.close()
	check(preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "take permits finite ripple positions beyond the old patch")
	bad_take.ripple_events[0].position = [1000001.0, 0.0]
	invalid_file = FileAccess.open(invalid_path, FileAccess.WRITE)
	invalid_file.store_string(JSON.stringify(bad_take))
	invalid_file.close()
	check(not preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "take still rejects positions outside supported world coordinates")
	bad_take = take.data.duplicate(true)
	bad_take.erase("ripple_events")
	invalid_file = FileAccess.open(invalid_path, FileAccess.WRITE)
	invalid_file.store_string(JSON.stringify(bad_take))
	invalid_file.close()
	check(preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "older takes without ripple events remain valid")

	ripples.begin_replay(take.data.ripple_events)
	ripples.replay_to(impact_time * 0.5)
	check(ripples.falling and ripples.ball.visible, "offline replay shows the falling object")
	ripples.replay_to(comparison_time)
	await RenderingServer.frame_post_draw
	sim = ripples.simulation
	disturbed = device.texture_get_data(sim.textures[sim.current].rid, 0)
	check(not ripples.falling and disturbed != blank, "offline replay applies the impact")

	var without: Dictionary = take.data.duplicate(true)
	without.ripple_events = []
	var file := FileAccess.open(no_ripple_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(without))
	file.close()
	var exporter = scene.offline_export
	var messages := [""]
	exporter.status_changed.connect(func(message): messages[0] = message)
	error = exporter.start(take_path, output, 854, 480, 24, scene)
	check(error.is_empty(), "ripple offline export starts: " + error)
	if error.is_empty():
		await _wait_export(exporter)
		check(messages[0].begins_with("Saved ") and FileAccess.file_exists(output), "ripple offline export succeeds: " + messages[0])
	error = exporter.start(no_ripple_path, output_without, 854, 480, 24, scene)
	check(error.is_empty(), "comparison export starts: " + error)
	if error.is_empty():
		await _wait_export(exporter)
		check(messages[0].begins_with("Saved ") and FileAccess.file_exists(output_without), "comparison export succeeds: " + messages[0])
	if FileAccess.file_exists(output) and FileAccess.file_exists(output_without):
		var first := _extract_frame(output, image_path, comparison_time)
		var second := _extract_frame(output_without, image_without_path, comparison_time)
		check(first and second, "offline frames decode")
		if first and second:
			var a := Image.load_from_file(image_path)
			var b := Image.load_from_file(image_without_path)
			var difference := 0.0
			var count := 0
			for y in range(100, 400, 4):
				for x in range(250, 700, 4):
					var ca := a.get_pixel(x, y)
					var cb := b.get_pixel(x, y)
					difference += absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
					count += 1
			check(difference / count > 0.0005, "recorded impact changes offline-rendered pixels")
	var audio_path: String = take.audio_path
	scene.queue_free()
	await process_frame
	for path in [take_path, no_ripple_path, invalid_path, output, output_without, image_path, image_without_path, audio_path]:
		if FileAccess.file_exists(path):
			var result := DirAccess.remove_absolute(path)
			check(result == OK, "remove temporary test file: " + path)
	print("Main ripple integration: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)


func _wait_export(exporter: Node) -> void:
	var deadline := Time.get_ticks_msec() + 180000
	while exporter.active and Time.get_ticks_msec() < deadline:
		await create_timer(0.1).timeout
	check(not exporter.active, "offline export finishes before timeout")
	if exporter.active:
		exporter.cancel()


func _extract_frame(video: String, image: String, time: float) -> bool:
	var output := []
	var code := OS.execute("/usr/bin/flatpak-spawn", PackedStringArray([
		"--host", "ffmpeg", "-v", "error", "-n", "-ss", "%.6f" % time, "-i", video,
		"-frames:v", "1", image,
	]), output, true)
	return code == 0 and FileAccess.file_exists(image)
