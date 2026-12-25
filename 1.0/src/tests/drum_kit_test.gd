extends SceneTree

var failures := 0
var hits: Array[int] = []
var timing: Array[float] = []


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
	scene.ocean.get_node("Water").map_size = 128
	scene.island_controls.enabled.button_pressed = false
	var manager = scene.get_node("Instruments")
	var result: Dictionary = manager.create_instrument("drum_kit")
	check(not result.has("error"), "create the drum kit: " + str(result.get("error", "")))
	if result.has("error"):
		scene.queue_free()
		quit(1)
		return
	var kit = result.instrument
	kit.global_position = Vector3(12, 8, -8)
	kit.global_rotation.y = 0.7
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		kit.focus_camera()
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("drum-kit.png")) == OK, "capture kit view")
	var notes := [36, 38, 41, 42, 45, 48, 49, 51]
	check(kit.launch_points().size() == 8 and kit.samples.size() == 8, "eight independently mapped recorded pieces")
	var controls = scene.xylophone_controls
	controls.select_instance(kit.instrument_id)
	controls.notes.select(controls.notes.get_item_index(38))
	controls.drop_button.pressed.emit()
	var hail = scene.get_node("Hail")
	check(hail.bodies.size() == 1 and Vector2(hail.bodies[0].global_position.x, hail.bodies[0].global_position.z).distance_to(Vector2(kit.launch_points()[36].x, kit.launch_points()[36].z)) < 0.001, "manual drop defaults to kick regardless of the previous note picker")
	hail.clear()
	var clouds = scene.get_node("Clouds")
	var index: int = clouds.create_cloud()
	var score = clouds.emitters[index]
	check(score.set_target(kit.instrument_id).is_empty(), "select the kit as cloud reference")
	check(score.fit_above_instrument().is_empty(), "fit the cloud to the complete rotated kit")
	var cloud: Node3D = clouds.objects[index]
	var original_size: Vector3 = cloud.get_node("Volume").mesh.size
	kit.scale = Vector3(1.15, 1.0, 1.15)
	kit.global_position += Vector3(3, 0, 2)
	check(score.fit_above_instrument().is_empty(), "refit the moved and scaled kit")
	check(cloud.get_node("Volume").mesh.size.x > original_size.x and cloud.get_node("Volume").mesh.size.z > original_size.z, "cloud size follows the actual kit scale")
	kit.scale = Vector3.ONE
	check(score.fit_above_instrument().is_empty(), "refit after restoring scale")
	var size: Vector3 = cloud.get_node("Volume").mesh.size
	for mesh in kit.find_children("*", "MeshInstance3D", true, false):
		var bounds: AABB = (cloud.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
		check(bounds.position.x >= -size.x * 0.5 + 0.999 and bounds.end.x <= size.x * 0.5 - 0.999 and bounds.position.z >= -size.z * 0.5 + 0.999 and bounds.end.z <= size.z * 0.5 - 0.999, "full kit geometry has at least one metre of cloud margin")
		var x := 2.0 * (maxf(absf(bounds.position.x), absf(bounds.end.x)) + 1.0) / size.x
		var z := 2.0 * (maxf(absf(bounds.position.z), absf(bounds.end.z)) + 1.0) / size.z
		check(Vector2(x / 0.4, z / 0.34).length() <= 1.001, "padded kit footprint fits inside the central visible cloud puff")
	check(score.launch_map.size() == 8, "fit calibrates all kit pieces")
	var snapshot: Array = manager.settings_snapshot()
	check(manager.validate_settings(snapshot).is_empty() and manager.apply_settings(snapshot).is_empty(), "kit settings round trip")
	kit = manager.get_instrument(kit.instrument_id)
	manager.struck.connect(func(id: String, note: int, _speed: float):
		if id == kit.instrument_id:
			hits.append(note)
	)
	score.impact.connect(func(expected: float, actual: float, _note: int, _velocity: int): timing.append(actual - expected))
	check(score.set_percussion(true).is_empty(), "enable MIDI percussion channel")
	for note in notes:
		score.source_notes.append({"time": 0.3, "note": note, "velocity": 100, "channel": 9})
	score.source_notes.append({"time": 0.3, "note": 46, "velocity": 100, "channel": 9})
	score.duration = 0.6
	score._filter_notes()
	check(score.notes.size() == 8 and score.skipped_range == 1, "unsupported articulations are filtered rather than misrepresented")
	var path := ProjectSettings.globalize_path("user://drum-kit-test-%d.json" % OS.get_process_id())
	var capture = scene.take_capture
	check(capture.start(path, scene).is_empty(), "start recording a kit performance")
	var audio := AudioEffectCapture.new()
	audio.buffer_length = 5.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index(kit.audio_bus), audio)
	var error: String = score.play()
	check(error.is_empty(), "start simultaneous kit MIDI: " + error)
	var deadline := Time.get_ticks_msec() + 20000
	while hits.size() < 8 and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	hits.sort()
	check(hits == notes, "physical hail hits all intended pieces: " + str(hits))
	check(timing.size() == 8, "all impacts are reported to the MIDI scheduler")
	for delta in timing:
		check(absf(delta) < 0.1, "different target heights stay synchronized: " + str(delta))
	for step in 10:
		await process_frame
	var peak := 0.0
	for frame in audio.get_buffer(audio.get_frames_available()):
		peak = maxf(peak, frame.length())
	check(peak > 0.00001, "physical impacts produce audible recorded kit audio")
	AudioServer.remove_bus_effect(AudioServer.get_bus_index(kit.audio_bus), 1)
	score.stop()
	await process_frame
	capture.stop()
	var recorded = preload("res://take_file.gd").new()
	error = recorded.load_take(path, scene)
	check(error.is_empty(), "load recorded kit take: " + error)
	if error.is_empty():
		check(recorded.data.impact_events.size() == 8, "capture records every kit impact")
		check(recorded.apply_at(0.0, scene).is_empty(), "replay initial kit state")
		check(recorded.apply_at(recorded.data.impact_events[0].time, scene).is_empty(), "replay a kit impact")
		check(DirAccess.remove_absolute(recorded.audio_path) == OK, "clean up recorded kit audio")
	check(DirAccess.remove_absolute(path) == OK, "clean up recorded kit take")
	var take = preload("res://performance_take.gd")
	var event := {"time": 0.1, "hail": "1", "receiver": kit.instrument_id, "type": "drum_kit", "note": 36, "velocity": 100, "speed": 5.0, "position": [0.0, 0.0, 0.0]}
	check(take.validate_impacts([event], 1.0, [{"instruments": snapshot}]).is_empty(), "kit impact is accepted in a take")
	event.note = 46
	check(not take.validate_impacts([event], 1.0, [{"instruments": snapshot}]).is_empty(), "unsupported kit impact is rejected")
	kit.set_enabled(false)
	for body in kit.targets.values():
		check(body.collision_layer == 0, "disabled kit no longer receives hail")
	scene.queue_free()
	await process_frame
	if failures == 0:
		print("Drum kit tests passed")
	quit((1 if failures else 0))
