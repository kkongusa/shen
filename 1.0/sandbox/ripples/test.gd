extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var scene = load("res://ripple_prototype/main.tscn").instantiate()
	root.add_child(scene)
	await create_timer(0.5).timeout
	var sim = scene.simulation
	check(sim != null and sim.context != null, "GPU simulation initializes")
	if sim == null or sim.context == null:
		quit(1)
		return
	sim.set_process(false)
	scene.water.set_process(false)
	scene.water.wave_generator.set_process(false)
	scene.water.wave_generator.pass_num_cascades_remaining = 0
	sim.clear()
	await RenderingServer.frame_post_draw
	var device: RenderingDevice = RenderingServer.get_rendering_device()
	var blank: PackedByteArray = device.texture_get_data(sim.textures[sim.current].rid, 0)
	check(blank.size() == sim.RESOLUTION * sim.RESOLUTION * 8, "field has expected dimensions")
	var before: Image = root.get_texture().get_image()

	sim.impact(Vector2.ZERO, 0.4, 1.0)
	check(sim.pending.size() == 1, "impact is queued")
	sim._dispatch(sim.pending.pop_front(), false)
	for i in 25:
		sim._dispatch(Vector4.ZERO, false)
	await RenderingServer.frame_post_draw
	var disturbed: PackedByteArray = device.texture_get_data(sim.textures[sim.current].rid, 0)
	var after: Image = root.get_texture().get_image()
	var max_height := 0.0
	var distant_height := 0.0
	var side: int = sim.RESOLUTION
	if disturbed.size() == side * side * 8:
		for z in side:
			for x in side:
				var value := absf(disturbed.decode_float((z * side + x) * 8))
				max_height = maxf(max_height, value)
				if abs(x - side / 2) >= 20 or abs(z - side / 2) >= 20:
					distant_height = maxf(distant_height, value)
	check(max_height > 0.001, "impact produces nonzero surface heights")
	check(distant_height > 0.00001, "waves propagate beyond the impact")

	var pixel_difference := 0.0
	var samples := 0
	if before != null and after != null and before.get_size() == after.get_size():
		for y in range(int(before.get_height() * 0.3), int(before.get_height() * 0.8), 4):
			for x in range(int(before.get_width() * 0.35), int(before.get_width() * 0.8), 4):
				var a := before.get_pixel(x, y)
				var b := after.get_pixel(x, y)
				pixel_difference += absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
				samples += 1
	check(samples > 0 and pixel_difference / samples > 0.001, "impact visibly changes the ocean")
	print("Ripple peak: %.3f m; image difference: %.4f" % [max_height, pixel_difference / maxi(samples, 1)])

	sim.paused = true
	var current: int = sim.current
	sim._process(0.5)
	check(sim.current == current, "pause prevents simulation steps")
	sim.impact(Vector2(100, 100), 0.8, 1.0)
	check(sim.pending.is_empty(), "impacts outside the patch are rejected")
	sim.clear()
	await RenderingServer.frame_post_draw
	var cleared: PackedByteArray = device.texture_get_data(sim.textures[sim.current].rid, 0)
	check(cleared == blank, "clear removes the ripple field")
	sim._dispatch(Vector4.ZERO, false)
	await RenderingServer.frame_post_draw
	cleared = device.texture_get_data(sim.textures[sim.current].rid, 0)
	check(cleared == blank, "clear also resets the previous state")

	sim.paused = false
	scene._drop()
	check(scene.falling and scene.ball.visible, "drop starts the falling object")
	await create_timer(2.0).timeout
	check(not scene.falling and not scene.ball.visible and sim.pending.size() == 1, "falling object queues an impact")
	sim.clear()
	print("Ripple integration: ", "PASS" if failures == 0 else "FAIL")
	scene.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
