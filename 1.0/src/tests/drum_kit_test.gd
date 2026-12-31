extends SceneTree

const HailSystem = preload("res://hail_system.gd")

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
	var reference := Transform3D(kit.global_basis.orthonormalized(), kit.global_position)
	var geometry: Dictionary = kit.cloud_fit_profile(reference)
	var kit_bounds: AABB = geometry.bounds
	var mallet = preload("res://xylophone.gd")
	check(kit_bounds.size.x >= mallet.KEYBOARD_WIDTH * 0.9 and kit_bounds.size.x <= mallet.KEYBOARD_WIDTH * 1.1, "kit width is comparable to the xylophone")
	check(kit_bounds.size.z >= mallet.keyboard_depth() * 0.85 and kit_bounds.size.z <= mallet.keyboard_depth() * 1.15, "kit depth is comparable to the xylophone")
	check(is_equal_approx(kit.hail_placement(1.0).y - kit.hail_placement(0.0).y, 1.0), "hail clearance remains in world metres")
	var baseline_scale: Vector3 = kit.scale
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		kit.focus_camera()
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("drum-kit.png")) == OK, "capture kit view")
	var notes := [36, 38, 41, 42, 45, 48, 49, 51]
	check(kit.launch_points().size() == 8 and kit.samples.size() == 8, "eight independently mapped recorded pieces")
	for note in [36, 49]:
		kit.play_impact_event({"stream": kit.samples[note]}, kit.launch_points()[note], null, false, 9.0, 0)
	for step in 4:
		kit._process(0.02)
	check(kit.beater.rotation.x < 0.0 and not kit.cymbals[49].rotation.is_zero_approx(), "hits swing the kick beater and wobble the struck cymbal")
	kit._process(10.0)
	check(is_equal_approx(kit.beater.rotation.x, kit.BEATER_REST) and kit.cymbals[49].rotation.is_zero_approx() and kit.cymbals[51].rotation.is_zero_approx(), "beater and cymbals return to rest")
	for voice in kit.voices:
		voice.stop()
	for note in notes:
		var body: StaticBody3D = kit.targets[note]
		var top := body.to_global(Vector3(0, 0.05, 0))
		check(is_equal_approx(kit.launch_points()[note].y - top.y, HailSystem.RADIUS - 0.01), "launch point keeps the hail radius in world units")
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
	kit.scale = baseline_scale * 1.15
	kit.global_position += Vector3(3, 0, 2)
	check(score.fit_above_instrument().is_empty(), "refit the moved and scaled kit")
	check(cloud.get_node("Volume").mesh.size.x > original_size.x and cloud.get_node("Volume").mesh.size.z > original_size.z, "cloud size follows the actual kit scale")
	kit.scale = baseline_scale
	check(score.fit_above_instrument().is_empty(), "refit after restoring scale")
	var size: Vector3 = cloud.get_node("Volume").mesh.size
	check(size.y > 12.0, "cloud grows vertically to include all kit launch points")
	check(is_equal_approx(size.x, kit_bounds.size.x * 1.2) and is_equal_approx(size.z, kit_bounds.size.z * 1.2), "fitted cloud is exactly 120% of the kit footprint")
	for mesh in kit.find_children("*", "MeshInstance3D", true, false):
		var bounds: AABB = (cloud.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
		check(bounds.position.x >= -size.x * 0.5 + kit_bounds.size.x * 0.1 - 0.001 and bounds.end.x <= size.x * 0.5 - kit_bounds.size.x * 0.1 + 0.001 and bounds.position.z >= -size.z * 0.5 + kit_bounds.size.z * 0.1 - 0.001 and bounds.end.z <= size.z * 0.5 - kit_bounds.size.z * 0.1 + 0.001, "full kit geometry has 10% margin on every side")
	check(score.launch_map.size() == 8, "fit calibrates all kit pieces")
	var fitted_geometry: Dictionary = score.geometry()
	kit.scale = baseline_scale * 2.8
	check(score.fit_above_instrument().contains("height") and score.geometry() == fitted_geometry, "a kit exceeding the height limit leaves the cloud unchanged")
	kit.scale = baseline_scale
	var snapshot: Array = manager.settings_snapshot()
	var kit_id: String = kit.instrument_id
	check(manager.validate_settings(snapshot).is_empty() and manager.remove_instrument(kit_id).is_empty() and manager.apply_settings(snapshot).is_empty(), "kit settings recreate the removed instance")
	kit = manager.get_instrument(kit_id)
	check(kit.scale.is_equal_approx(baseline_scale), "the larger kit size survives instance recreation")
	var original_position: Vector3 = kit.global_position
	check(kit.emergence.prepare_submerged().is_empty(), "prepare the enlarged kit underwater")
	check(kit.global_position.y + kit.emergence._offset_bounds().end.y < scene.ocean.get_node("Water").global_position.y, "the complete enlarged kit is submerged")
	check(kit.emergence.rise(0.2).is_empty(), "raise the enlarged kit")
	var rise_deadline := Time.get_ticks_msec() + 15000
	while kit.emergence.is_active() and Time.get_ticks_msec() < rise_deadline:
		await physics_frame
		await process_frame
	check(kit.emergence.is_at_surface_target(), "enlarged kit reaches the configured clearance")
	kit.move_receiver(original_position)
	check(score.fit_above_instrument().is_empty(), "refit after restoring the kit position")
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
		if not recorded.data.impact_events.is_empty():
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
