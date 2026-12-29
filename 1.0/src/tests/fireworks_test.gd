extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func _image() -> Image:
	for index in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var fireworks = scene.get_node("Fireworks")
	var swarm = scene.swarm
	var config: Dictionary = fireworks.DEFAULTS.duplicate(true)
	check(fireworks.validate(config).is_empty() and not fireworks.raft.visible, "fireworks are valid and disabled by default")
	check(JSON.parse_string(JSON.stringify(config, "", true, true)) == config,
		"default fireworks configuration survives the settings JSON round trip")
	for change in [{"frequency": 0.0}, {"height_variation": 1.1}, {"count": 1.5}, {"seed": NAN}, {"cue": "missing"}]:
		var invalid := config.duplicate(true)
		invalid.merge(change, true)
		check(not fireworks.validate(invalid).is_empty(), "invalid fireworks setting is rejected: " + str(change))
	config.enabled = true
	config.delay = 1.0
	config.count = 4
	config.volume = 0.0
	var show: Dictionary = swarm.state.show.duplicate(true)
	show.fireworks = config
	check(swarm.configure({"show": show}).is_empty(), "apply fireworks configuration")
	check(fireworks.raft.visible and fireworks.cannon.visible, "raft and cannon are shown after applying settings")
	var panel = scene.swarm_controls
	panel._load()
	panel.fireworks_vectors.cannon_position[0].value = 7.0
	panel._fireworks_action("place")
	check(panel.fireworks_vectors.cannon_position[0].value == 0.0
		and is_equal_approx(panel.fireworks_vectors.cannon_position[1].value, 1.07),
		"place cannon immediately centers it on the raft")
	check(swarm.state.show.fireworks.cannon_position == [0.0, 1.07, 0.0],
		"place cannon persists without applying staged edits")
	var before: Vector3 = fireworks.cannon.global_position
	var pose: Transform3D = fireworks.raft.global_transform
	pose.origin += Vector3(12, 0, 4)
	pose.basis = Basis(Vector3.UP, PI / 2.0)
	scene.transform_tool.open_object("fireworks_raft", "raft")
	check(scene.transform_tool.active and scene.transform_tool.selected.node == fireworks.raft, "select the raft in the move / rotate tool")
	check(scene.transform_tool.targets.apply(scene.transform_tool.selected, pose).is_empty(), "move and rotate raft")
	check(fireworks.cannon.global_position.distance_to(before + Vector3(12, 0, 4)) < 0.001,
		"cannon follows the centered raft when moved and rotated")
	scene.transform_tool.open_object("fireworks_cannon", "cannon")
	check(scene.transform_tool.selected.node == fireworks.cannon, "select the cannon in the move / rotate tool")
	scene.transform_tool.close_tool()
	var settings: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	check(settings.swarm.show.fireworks.raft_position == [12.0, 0.0, -176.0], "raft placement is saved with scene settings")
	fireworks.cue("writing")
	check(not fireworks.running, "an unselected milestone does not fire")
	fireworks.cue("home")
	check(fireworks.running and is_equal_approx(fireworks.clock, -1.0), "selected milestone arms the delay")
	var first: Array = fireworks.shots.duplicate(true)
	check(first[0].launch == first[1].launch and first[1].launch == first[2].launch,
		"shells in a volley launch simultaneously")
	fireworks.advance(0.5)
	check(not fireworks.shots[0].launched, "delay is respected")
	fireworks.advance(3.0)
	var count: int = fireworks.sparks.multimesh.visible_instance_count
	var positions := []
	for index in count:
		positions.append(fireworks.sparks.multimesh.get_instance_transform(index))
	fireworks.start(swarm.state.show.fireworks, false)
	check(fireworks.shots == first, "same seed reconstructs the same salvo")
	for index in 210:
		fireworks.advance(1.0 / 60.0)
	check(fireworks.sparks.multimesh.visible_instance_count == count, "fixed-step replay produces the same visible spark count")
	if fireworks.sparks.multimesh.visible_instance_count == count:
		for index in count:
			check(fireworks.sparks.multimesh.get_instance_transform(index).origin.distance_to(positions[index].origin) < 0.001,
				"fixed-step replay reproduces spark positions")
	var different: Dictionary = swarm.state.show.fireworks.duplicate(true)
	different.seed += 1
	fireworks.start(different, false)
	check(fireworks.shots[0].target != first[0].target, "the seed changes the burst distribution")
	different.volume = 0.5
	different.delay = 0.0
	different.jitter = 0.0
	fireworks.start(different, false)
	fireworks.advance(0.01)
	check(fireworks.sounds.any(func(player): return player.playing and player.stream == fireworks.launch_sound), "launch plays synthesized audio")
	check(fireworks.sounds.any(func(player): return player.playing and player.stream == fireworks.launch_sound and is_equal_approx(player.pitch_scale, 1.5 / float(different.flight))), "launch audio lasts for the configured rise time")
	fireworks.set_audio_paused(true)
	check(fireworks.sounds.any(func(player): return player.stream_paused), "holding the show pauses fireworks audio")
	fireworks.set_audio_paused(false)
	check(fireworks.sounds.all(func(player): return not player.stream_paused), "resuming the show resumes fireworks audio")
	fireworks.advance(different.flight)
	check(fireworks.sounds.any(func(player): return player.playing and player.stream == fireworks.burst_sound), "explosion plays synthesized audio")
	fireworks.stop()
	check(not fireworks.running and fireworks.sparks.multimesh.visible_instance_count == 0, "stop clears the effect")
	var performance = preload("res://performance_take.gd").new()
	performance.capture(0.0, scene)
	fireworks.start(swarm.state.show.fireworks, false)
	fireworks.advance(1.0)
	performance.capture(1.0, scene)
	fireworks.advance(1.0)
	performance.capture(2.0, scene)
	var expected_count: int = fireworks.sparks.multimesh.visible_instance_count
	var expected_position: Vector3 = fireworks.sparks.multimesh.get_instance_transform(0).origin
	fireworks.stop()
	performance.capture(3.0, scene)
	check(preload("res://performance_take.gd").validate(performance.frames, 3.0, scene, settings).is_empty(),
		"captured fireworks performance validates")
	check(performance.apply_at(2.0, scene).is_empty(), "seek a captured fireworks take")
	check(fireworks.sparks.multimesh.visible_instance_count == expected_count
		and fireworks.sparks.multimesh.get_instance_transform(0).origin.distance_to(expected_position) < 0.001,
		"captured take recreates the same fireworks at the recorded time")
	check(performance.apply_at(0.0, scene).is_empty() and not fireworks.running,
		"seeking backward before the cue clears fireworks")
	check(performance.apply_at(2.0, scene).is_empty() and fireworks.sparks.multimesh.visible_instance_count == expected_count,
		"seeking forward reconstructs the fireworks again")
	fireworks.stop()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.set_process(false)
	camera.set_physics_process(false)
	camera.global_position = Vector3(12, 45, 20)
	camera.look_at(Vector3(12, 80, -176))
	camera.current = true
	scene.get_node("Controls").hide()
	var visual: Dictionary = swarm.state.show.fireworks.duplicate(true)
	visual.count = 1
	visual.height_variation = 0.0
	visual.spread = 0.0
	visual.delay = 0.0
	visual.flight = 1.0
	visual.volume = 0.0
	var dark := await _image()
	fireworks.start(visual, false)
	fireworks.advance(1.65)
	var bright := await _image()
	var changed := 0
	for index in fireworks.sparks.multimesh.visible_instance_count:
		var point: Vector3 = fireworks.sparks.multimesh.get_instance_transform(index).origin
		var pixel := Vector2i(camera.unproject_position(point))
		if pixel.x < 0 or pixel.y < 0 or pixel.x >= bright.get_width() or pixel.y >= bright.get_height():
			continue
		var a := dark.get_pixelv(pixel)
		var b := bright.get_pixelv(pixel)
		if b.r + b.g + b.b > a.r + a.g + a.b + 0.08:
			changed += 1
	check(changed >= 10, "fireworks produce visible pixels through the real camera (%d bright spark samples)" % changed)
	fireworks.stop()
	scene.queue_free()
	await process_frame
	if failures == 0:
		print("Fireworks tests passed.")
	quit(1 if failures else 0)
