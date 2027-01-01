extends SceneTree

var failures := 0
var notes: Array[int] = []
var key_contacts: Array[int] = []
var timing: Array[Vector3] = []
var impact_order: Array[String] = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func mesh_intersects_segment(mesh_instance: MeshInstance3D, start: Vector3, end: Vector3) -> bool:
	var faces := mesh_instance.mesh.get_faces()
	for index in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.segment_intersects_triangle(start, end,
			mesh_instance.transform * faces[index], mesh_instance.transform * faces[index + 1], mesh_instance.transform * faces[index + 2])
		if hit != null:
			return true
	return false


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
	var result: Dictionary = manager.create_instrument("piano")
	check(not result.has("error"), "create the upright piano: " + str(result.get("error", "")))
	if result.has("error"):
		scene.queue_free()
		quit(1)
		return
	var piano = result.instrument
	check(piano.actions.size() == 88 and piano.DIMENSIONS == Vector3(15.2, 13.1, 6.5), "the piano has 88 keys and ten-times YUS5 exterior proportions")
	for action in piano.actions:
		var half_length := 0.65 if action.sharp else 1.0
		for offset in [-half_length + 0.05, 0.0, half_length - 0.05]:
			var start: Vector3 = Vector3(action.position.x, 14.0, action.position.z + offset)
			var end: Vector3 = Vector3(start.x, action.position.y + 0.06, start.z)
			for child in piano.get_children():
				if child is MeshInstance3D:
					check(not mesh_intersects_segment(child, start, end), "cabinet leaves key %d open to vertical hail at z %.2f" % [action.key.get_meta("bar_index") + 21, start.z])
	for name in ["CabinetLeftSide", "CabinetRightSide"]:
		var panel: MeshInstance3D = piano.get_node(name)
		var side := signf(panel.position.x)
		check(mesh_intersects_segment(panel, Vector3(side * 7.0, 5.0, 2.5), Vector3(side * 8.0, 5.0, 2.5)), name + " supports the projecting keybed")
		check(not mesh_intersects_segment(panel, Vector3(side * 7.0, 10.0, 2.5), Vector3(side * 8.0, 10.0, 2.5)), name + " recedes above the keyboard")
		check(is_equal_approx(panel.mesh.get_aabb().size.x, 0.3), name + " has 0.3 m thickness")
		var arrays := panel.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var outside_faces := {"left": false, "right": false, "lower_front": false, "upper_front": false, "keybed_top": false}
		for index in range(0, vertices.size(), 3):
			var center := (vertices[index] + vertices[index + 1] + vertices[index + 2]) / 3.0
			var normal := (normals[index] + normals[index + 1] + normals[index + 2]).normalized()
			if is_equal_approx(center.x, -0.15) and normal.x < -0.99:
				outside_faces.left = true
			elif is_equal_approx(center.x, 0.15) and normal.x > 0.99:
				outside_faces.right = true
			elif is_equal_approx(center.z, 3.25) and normal.z > 0.8:
				outside_faces.lower_front = true
			elif is_equal_approx(center.z, 1.0) and normal.z > 0.8:
				outside_faces.upper_front = true
			elif is_equal_approx(center.y, 6.85) and normal.y > 0.8:
				outside_faces.keybed_top = true
		check(not outside_faces.values().has(false), name + " has outward-facing sides and visible edges: " + str(outside_faces))
	var keybed: MeshInstance3D = piano.get_node("KeyboardKeybed")
	var keybed_bounds := keybed.mesh.get_aabb()
	check(keybed_bounds.size.y >= 0.7, "the keyboard has a substantial supporting keybed")
	check(is_equal_approx(keybed.position.y + keybed_bounds.end.y, piano.actions[0].position.y - 0.05), "the keybed remains aligned under the white keys")
	var rounded_edge := false
	for child in piano.get_children():
		if child is MeshInstance3D:
			check(not mesh_intersects_segment(child, Vector3(0, 7.2, 3.08), Vector3(0, 7.04, 3.08)), "the keybed's upper front corner is rounded")
			rounded_edge = rounded_edge or mesh_intersects_segment(child, Vector3(0, 7.2, 3.08), Vector3(0, 6.6, 3.08))
	check(rounded_edge, "the rounded keybed still supports the keyboard front")
	for x in [-2.0, 0.0, 2.0]:
		for height in [0.8, 3.0, 6.0]:
			for child in piano.get_children():
				if child is MeshInstance3D:
					check(not mesh_intersects_segment(child, Vector3(x, height, 3.3), Vector3(x, height, 0.3)), "the recessed cabinet leaves leg and foot room")
	var lower_panel: MeshInstance3D = piano.get_node("CabinetLowerPanel")
	var wood := lower_panel.material_override as StandardMaterial3D
	check(wood != null and wood.albedo_texture != null and wood.clearcoat_enabled and wood.roughness < 0.3, "the cabinet uses a polished wood-grain texture")
	var panel_front: float = lower_panel.position.z + lower_panel.mesh.get_aabb().end.z
	for index in 3:
		var pedal: MeshInstance3D = piano.get_node("Pedal%d" % index)
		var bounds := pedal.mesh.get_aabb()
		check(pedal.position.z + bounds.position.z <= panel_front and pedal.position.z + bounds.end.z > panel_front + 0.75, "pedal %d projects from the recessed cabinet" % index)
		check(not mesh_intersects_segment(pedal, pedal.position + Vector3(0.1, 0.2, 0.68), pedal.position + Vector3(0.1, -0.2, 0.68)), "pedal %d has a rounded toe" % index)
	var c_key: MeshInstance3D = piano.actions[39].key.get_node("KeySurface")
	var e_key: MeshInstance3D = piano.actions[43].key.get_node("KeySurface")
	var sharp_key: MeshInstance3D = piano.actions[40].key.get_node("KeySurface")
	check(c_key.mesh.get_aabb().size.x > 0.22 and c_key.mesh.get_aabb().size.x < piano.KEY_SPACING, "white keys have narrow, visible gaps without overlapping")
	check(not mesh_intersects_segment(c_key, Vector3(0.08, 0.2, -0.6), Vector3(0.08, -0.2, -0.6)) and mesh_intersects_segment(c_key, Vector3(-0.08, 0.2, -0.6), Vector3(-0.08, -0.2, -0.6)), "C key is notched on the C-sharp side")
	check(not mesh_intersects_segment(e_key, Vector3(-0.08, 0.2, -0.6), Vector3(-0.08, -0.2, -0.6)) and mesh_intersects_segment(e_key, Vector3(0.08, 0.2, -0.6), Vector3(0.08, -0.2, -0.6)), "E key is notched on the D-sharp side")
	check(mesh_intersects_segment(c_key, Vector3(0.08, 0.2, 0.8), Vector3(0.08, -0.2, 0.8)), "white keys retain a full-width front")
	check(mesh_intersects_segment(sharp_key, Vector3(0.06, 0.2, -0.5), Vector3(0.06, -0.2, -0.5)) and not mesh_intersects_segment(sharp_key, Vector3(0.06, 0.2, 0.62), Vector3(0.06, -0.2, 0.62)), "black keys taper toward their rounded fronts")
	var controls = scene.xylophone_controls
	controls.select_instance(piano.instrument_id)
	check(not controls.notes.disabled and not controls.chord_button.disabled and controls.sound.disabled, "piano note and chord controls are enabled without mallet sound selection")
	manager.struck.connect(func(id: String, note: int, _speed: float):
		if id == piano.instrument_id:
			notes.append(note)
			impact_order.append("string:%d" % note)
	)
	scene.get_node("Hail").collided.connect(func(_stone: RigidBody3D, receiver: Node3D, note: int):
		if receiver == piano:
			key_contacts.append(note)
			impact_order.append("key:%d" % note)
	)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 5.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index(piano.audio_bus), capture)
	capture.clear_buffer()
	var chord: Array[int] = [39, 40, 41]
	check(piano.drop(chord).is_empty(), "drop a chromatic chord")
	check(notes.is_empty() and key_contacts.is_empty(), "dropping hail does not play sound before physical contact")
	var deadline := Time.get_ticks_msec() + 20000
	while notes.size() < 3 and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	notes.sort()
	key_contacts.sort()
	check(key_contacts == [60, 61, 62], "actual hail contacts select all three adjacent keys: " + str(key_contacts))
	check(notes == [60, 61, 62], "physical hammers strike all three strings: " + str(notes))
	for note in [60, 61, 62]:
		check(impact_order.find("key:%d" % note) >= 0 and impact_order.find("key:%d" % note) < impact_order.find("string:%d" % note), "sound follows the actual key and hammer impacts for MIDI %d" % note)
	var playing := 0
	for voice in piano.voices:
		if voice.playing:
			playing += 1
	check(playing > 0, "hammer-string impacts play recorded piano audio")
	for index in 18:
		await physics_frame
		await process_frame
	var peak := 0.0
	for frame in capture.get_buffer(capture.get_frames_available()):
		peak = maxf(peak, frame.length())
	check(peak > 0.00001, "physical hammer impacts produce mixed piano audio")
	AudioServer.remove_bus_effect(AudioServer.get_bus_index(piano.audio_bus), 1)
	for index in 180:
		await physics_frame
		await process_frame
	notes.clear()
	key_contacts.clear()
	var clouds = scene.get_node("Clouds")
	var cloud_index: int = clouds.create_cloud()
	var score = clouds.emitters[cloud_index]
	score.impact.connect(func(expected: float, actual: float, note: int, velocity: int):
		timing.append(Vector3(velocity, actual - expected, note))
	)
	check(score.set_target(piano.instrument_id).is_empty() and score.place_above_target().is_empty(), "calibrate a cloud for the piano")
	score.source_notes = [
		{"time": 0.2, "note": 60, "velocity": 100, "channel": 0},
		{"time": 0.325, "note": 60, "velocity": 100, "channel": 0},
		{"time": 0.45, "note": 60, "velocity": 100, "channel": 0},
	]
	score.duration = 0.7
	score._filter_notes()
	var playback_error: String = score.play()
	check(playback_error.is_empty(), "play repeated MIDI notes: " + playback_error)
	deadline = Time.get_ticks_msec() + 20000
	while notes.size() < 3 and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(notes == [60, 60, 60], "repeated MIDI strikes each reach the string: " + str(notes))
	score.stop()
	for index in 180:
		await physics_frame
		await process_frame
	notes.clear()
	key_contacts.clear()
	score.source_notes = []
	for index in 5:
		score.source_notes.append({"time": 0.2 + index * 0.3, "note": 60 + index, "velocity": [1, 20, 40, 80, 127][index], "channel": 0})
	score.duration = 1.8
	score._filter_notes()
	playback_error = score.play()
	check(playback_error.is_empty(), "play the full MIDI velocity range: " + playback_error)
	deadline = Time.get_ticks_msec() + 20000
	while notes.size() < 5 and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	notes.sort()
	check(notes == [60, 61, 62, 63, 64], "every MIDI velocity reaches its string: " + str(notes))
	print("Piano MIDI impact delays (velocity, seconds, note): ", timing)
	for impact in timing:
		check(impact.y >= -0.0001 and impact.y <= 0.1, "MIDI hammer impact is within 100 ms of its scheduled note: " + str(impact))
	score.stop()
	for index in 180:
		await physics_frame
		await process_frame
	# 480 ticks per quarter at 120 BPM: one tick is 1/960 s. Key 60 is let go after
	# 0.25 s; key 62 is let go at once but the pedal holds it until 1.5 s.
	var track := PackedByteArray([0, 0x90, 60, 100, 0x81, 0x70, 0x80, 60, 0,
		0, 0xb0, 64, 127, 0, 0x90, 62, 100, 0x81, 0x70, 0x90, 62, 0,
		0x89, 0x30, 0xb0, 64, 0, 0, 0x90, 64, 100, 0, 0xff, 0x2f, 0])
	var midi := "MThd".to_ascii_buffer()
	midi.append_array(PackedByteArray([0, 0, 0, 6, 0, 0, 0, 1, 1, 0xe0]))
	midi.append_array("MTrk".to_ascii_buffer())
	midi.append_array(PackedByteArray([0, 0, 0, track.size()]))
	midi.append_array(track)
	var midi_path := ProjectSettings.globalize_path("user://piano-length-%d.mid" % OS.get_process_id())
	FileAccess.open(midi_path, FileAccess.WRITE).store_buffer(midi)
	var parsed: Array = preload("res://midi_file.gd").new().load_file(midi_path).get("notes", [])
	DirAccess.remove_absolute(midi_path)
	check(parsed.size() == 3 and is_equal_approx(parsed[0].get("duration", -1.0), 0.25) and is_equal_approx(parsed[1].get("duration", -1.0), 1.5) and not parsed[2].has("duration"),
		"note length follows the key release and sustain pedal; an unreleased note has none: " + str(parsed))
	check(parsed.size() == 3 and is_equal_approx(parsed[0].get("key_duration", -1.0), 0.25)
		and is_equal_approx(parsed[1].get("key_duration", -1.0), 0.25) and not parsed[2].has("key_duration"),
		"key duration ends on note-off independently of the sustain pedal: " + str(parsed))
	var sounding := func(key: int) -> int:
		return piano.voices.filter(func(voice): return voice.playing and voice.get_meta("key", -1) == key).size()
	for respect in [true, false]:
		scene.get_node("Hail").respect_note_length = respect
		notes.clear()
		score.source_notes = [{"time": 0.2, "note": 60, "velocity": 100, "channel": 0, "duration": 0.25},
			{"time": 0.2, "note": 62, "velocity": 100, "channel": 0},
			{"time": 1.2, "note": 62, "velocity": 100, "channel": 0}]
		score.duration = 1.4
		score._filter_notes()
		check(score.play().is_empty(), "play notes with written lengths")
		deadline = Time.get_ticks_msec() + 20000
		while notes.size() < 3 and Time.get_ticks_msec() < deadline:
			await physics_frame
			await process_frame
		for index in 60:
			await physics_frame
			await process_frame
		check(sounding.call(39) == (0 if respect else 1), "a released key is damped only when note length is respected")
		check(sounding.call(41) == (1 if respect else 2), "a restruck string replaces its earlier sound only when note length is respected")
		score.stop()
		for index in 180:
			await physics_frame
			await process_frame
	scene.get_node("Hail").respect_note_length = true
	var take_path := ProjectSettings.globalize_path("user://piano-take-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()])
	var recorder = scene.take_capture
	piano.focus_camera()
	var take_error: String = recorder.start(take_path, scene)
	check(take_error.is_empty(), "start a take containing the piano: " + take_error)
	var take_note: Array[int] = [39]
	check(piano.drop(take_note).is_empty(), "play the piano during take capture")
	for index in 150:
		await physics_frame
		await process_frame
	recorder.stop()
	var take = preload("res://take_file.gd").new()
	take_error = take.load_take(take_path, scene)
	check(take_error.is_empty(), "load the captured piano take: " + take_error)
	if take_error.is_empty():
		var found_impact := false
		var found_pose := false
		for event in take.data.impact_events:
			if event.type == "piano" and event.receiver == piano.instrument_id and event.note == 60:
				found_impact = true
		for frame in take.data.performance:
			if not frame.get("pianos", {}).get(piano.instrument_id, []).is_empty():
				found_pose = true
		check(found_impact and found_pose, "the take records piano contacts and physical action poses")
		var invalid_impacts: Array = take.data.impact_events.duplicate(true)
		for event in invalid_impacts:
			if event.type == "piano":
				event.note = 109
				break
		check(not preload("res://performance_take.gd").validate_impacts(invalid_impacts, take.data.duration, take.data.performance).is_empty(), "take validation rejects out-of-range piano notes")
		var audio := FileAccess.get_file_as_bytes(take.audio_path)
		var take_peak := 0.0
		for offset in range(44, audio.size(), 4):
			take_peak = maxf(take_peak, absf(audio.decode_float(offset)))
		check(take_peak > 0.00001, "the take includes piano audio")
		var output := take_path.get_basename() + ".mp4"
		var exporter = scene.offline_export
		var export_status := [""]
		exporter.status_changed.connect(func(message: String): export_status[0] = message)
		var export_error: String = exporter.start(take_path, output, 320, 180, 30, scene)
		check(export_error.is_empty(), "start offline rendering of the piano take: " + export_error)
		if export_error.is_empty():
			deadline = Time.get_ticks_msec() + 180000
			while exporter.active and Time.get_ticks_msec() < deadline:
				await process_frame
			if exporter.active:
				exporter.cancel()
				for index in 300:
					if not exporter.active:
						break
					await process_frame
			check(not exporter.active and export_status[0].begins_with("Saved ") and FileAccess.file_exists(output), "offline piano take renders: " + export_status[0])
			if FileAccess.file_exists(output):
				var probe := []
				var code := OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffprobe", "-v", "error", "-show_entries", "stream=codec_type", "-of", "csv=p=0", output]), probe, true)
				check(code == 0 and not probe.is_empty() and str(probe[0]).contains("video") and str(probe[0]).contains("audio"), "offline piano video contains video and audio")
				check(DirAccess.remove_absolute(output) == OK, "remove the piano render fixture")
		check(DirAccess.remove_absolute(take.audio_path) == OK, "remove the piano take audio fixture")
	if FileAccess.file_exists(take_path):
		check(DirAccess.remove_absolute(take_path) == OK, "remove the piano take fixture")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		clouds.objects[cloud_index].hide()
		piano.focus_camera()
		scene.get_node("Controls").hide()
		for index in 10:
			await physics_frame
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("upright-piano.png")) == OK, "capture the upright piano")
		piano.camera.global_position = piano.to_global(Vector3(18, 14, 20))
		piano.camera.look_at(piano.to_global(Vector3(0, 6.6, 0)), Vector3.UP)
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("upright-piano-side.png")) == OK, "capture the piano side profile")
		piano.camera.global_position = piano.to_global(Vector3(7, 10.2, 10))
		piano.camera.look_at(piano.to_global(Vector3(0, 7.3, 1.8)), Vector3.UP)
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("upright-piano-keys.png")) == OK, "capture the piano keyboard")
		piano.camera.global_position = piano.to_global(Vector3(2.2, 2.4, 5.2))
		piano.camera.look_at(piano.to_global(Vector3(0, 0.6, 0.3)), Vector3.UP)
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("upright-piano-pedals.png")) == OK, "capture the piano pedals")
	for index in 180:
		await physics_frame
		await process_frame
	notes.clear()
	piano.move_receiver(Vector3(60, 12, 0))
	piano.global_rotation.y = PI / 3.0
	for index in 10:
		await physics_frame
		await process_frame
	check(piano.actions[39].key.global_position.distance_to(piano.actions[39].global_position) < 0.1, "moving and rotating the piano keeps its key at the hinge")
	var moved_note: Array[int] = [39]
	check(piano.drop(moved_note).is_empty(), "drop hail on the moved piano")
	deadline = Time.get_ticks_msec() + 10000
	while notes.is_empty() and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(notes == [60], "the moved and rotated piano remains playable: " + str(notes))
	piano.emergence.droplet_amount = 0.0
	check(piano.emergence.prepare_submerged().is_empty(), "prepare the piano below the ocean")
	check(piano.actions[39].key.collision_layer == 0, "submerged piano keys cannot intercept hail")
	check(piano.emergence.rise(0.2).is_empty(), "raise the piano")
	for index in 60:
		await physics_frame
		await process_frame
	check(piano.emergence.state == "surface", "the piano reaches the surface")
	check(piano.actions[39].key.global_position.distance_to(piano.actions[39].global_position) < 0.1, "emergence keeps the piano key attached to its hinge")
	notes.clear()
	check(piano.drop(moved_note).is_empty(), "drop hail on the raised piano")
	deadline = Time.get_ticks_msec() + 10000
	while notes.is_empty() and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(notes == [60], "the raised piano remains playable: " + str(notes))
	var performance = preload("res://performance_take.gd").new()
	var settings: Dictionary = preload("res://settings_file.gd").new()._snapshot(scene)
	performance.capture(0.0, scene)
	var one_note: Array[int] = [39]
	check(piano.drop(one_note).is_empty(), "drop a key during performance capture")
	var movement_time := -1.0
	var key_angle := 0.0
	for index in range(1, 121):
		await physics_frame
		await process_frame
		performance.capture(float(index) / 60.0, scene)
		for pose in performance.frames.back().pianos.get(piano.instrument_id, []):
			if int(pose[0]) == 39 and absf(pose[1]) > 0.005:
				movement_time = float(index) / 60.0
				key_angle = pose[1]
	check(movement_time >= 0.0, "performance capture records physical piano key movement")
	check(performance.validate(performance.frames, 2.0, scene, settings).is_empty(), "captured piano poses validate")
	var saved: Array = manager.settings_snapshot()
	check(manager.validate_settings(saved).is_empty(), "piano settings validate")
	check(manager.apply_settings(saved).is_empty(), "piano settings restore")
	check(manager.get_instrument(piano.instrument_id) != null, "restored piano keeps its identity")
	if movement_time >= 0.0:
		check(performance.apply_at(movement_time, scene).is_empty(), "replay captured piano movement")
		check(piano.actions[39].key.freeze and is_equal_approx(piano.actions[39].key.rotation.x, key_angle), "replay restores the captured key pose without running live physics")
	scene.queue_free()
	await process_frame
	print("Upright piano: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
