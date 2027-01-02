extends SceneTree

var failures := 0
var contacts := 0
var contact_notes: Array[int] = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func ticks(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame


func wait_contacts(count: int) -> void:
	var deadline := Time.get_ticks_msec() + 15000
	while contacts < count and Time.get_ticks_msec() < deadline:
		await ticks(1)
	check(contacts >= count, "the hailstone physically reaches the saxophone")


func spectral_power(samples: PackedVector2Array, frequency: float) -> float:
	var real := 0.0
	var imaginary := 0.0
	for index in samples.size():
		var phase := TAU * frequency * index / AudioServer.get_mix_rate()
		real += samples[index].x * cos(phase)
		imaginary += samples[index].x * sin(phase)
	return real * real + imaginary * imaginary


func check_brass_shell(visual: MeshInstance3D) -> void:
	var arrays := visual.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var edges := {}
	var neighbors := {}
	var valid_faces := true
	var valid_normals := true
	var open_bell := true
	var bell_faces := 0
	var stride: int = preload("res://saxophone_detailed_model.gd").RADIAL_SEGMENTS + 1
	var ring_count := (vertices.size() / stride - 4) / 2
	var bell_direction := normals[vertices.size() - 2 * stride]
	var bell_center := Vector3.ZERO
	for segment in stride - 1:
		bell_center += vertices[(ring_count - 1) * stride + segment] / (stride - 1)
	for normal in normals:
		valid_normals = valid_normals and normal.is_finite() and is_equal_approx(normal.length(), 1.0)
	for triangle in range(0, indices.size(), 3):
		var a := vertices[indices[triangle]]
		var b := vertices[indices[triangle + 1]]
		var c := vertices[indices[triangle + 2]]
		var cross := (b - a).cross(c - a)
		var normal := normals[indices[triangle]] + normals[indices[triangle + 1]] + normals[indices[triangle + 2]]
		valid_faces = valid_faces and cross.length_squared() > 0.0000000001 and cross.dot(normal) < 0.0
		if absf((a - bell_center).dot(bell_direction)) < 0.00001 \
			and absf((b - bell_center).dot(bell_direction)) < 0.00001 \
			and absf((c - bell_center).dot(bell_direction)) < 0.00001:
			bell_faces += 1
			for vertex in [a, b, c]:
				open_bell = open_bell and vertex.distance_to(bell_center) > 0.76
		for side in 3:
			var from := Vector3i((vertices[indices[triangle + side]] * 100000.0).round())
			var to := Vector3i((vertices[indices[triangle + (side + 1) % 3]] * 100000.0).round())
			var key := "%s:%s" % [from, to] if str(from) < str(to) else "%s:%s" % [to, from]
			edges[key] = edges.get(key, 0) + 1
			if not neighbors.has(from):
				neighbors[from] = {}
			neighbors[from][to] = true
			if not neighbors.has(to):
				neighbors[to] = {}
			neighbors[to][from] = true
	var queue: Array = [neighbors.keys()[0]]
	var visited := {queue[0]: true}
	var cursor := 0
	while cursor < queue.size():
		for neighbor in neighbors[queue[cursor]]:
			if not visited.has(neighbor):
				visited[neighbor] = true
				queue.append(neighbor)
		cursor += 1
	check(edges.values().all(func(count): return count == 2) and visited.size() == neighbors.size(),
		"the brass shell is a single welded surface with no open seams or disconnected cone sections")
	check(valid_faces and valid_normals,
		"the shell has nondegenerate, outward-facing triangles and smooth unit normals")
	check(open_bell and bell_faces > 0, "the inclined bell opening contains only an annular rim, not a solid disk")
	check(bell_direction.x > 0.35 and bell_direction.y > 0.8 and absf(bell_direction.z) < 0.001,
		"the actual bell opening leans away from the player on the mouthpiece side")
	var rim: MeshInstance3D = visual.get_parent().get_node("RolledBellRim")
	check(rim.position.distance_to(bell_center) < 0.001 and (rim.basis * Vector3.UP).distance_to(bell_direction) < 0.001,
		"the rolled rim follows the inclined bell's actual center and opening plane")
	var body_rings: Array[Dictionary] = []
	var bell_rings: Array[Dictionary] = []
	var lowest_center := INF
	for ring in ring_count:
		var center := Vector3.ZERO
		for segment in stride - 1:
			center += vertices[ring * stride + segment] / (stride - 1)
		var radius := vertices[ring * stride].distance_to(center)
		lowest_center = minf(lowest_center, center.y)
		if absf(center.x) < 0.0001 and center.y <= 5.4001:
			body_rings.append({"center": center, "radius": radius})
		elif center.x > 0.75 and center.y >= 1.2999:
			bell_rings.append({"center": center, "radius": radius, "index": ring})
	body_rings.sort_custom(func(a, b): return a.center.y < b.center.y)
	bell_rings.sort_custom(func(a, b): return a.center.y < b.center.y)
	var lower_body: Dictionary = body_rings[0]
	var upper_body: Dictionary = body_rings[-1]
	var gap: float = bell_rings[0].center.x - bell_rings[0].radius - lower_body.radius
	check(lower_body.radius < 0.4 and lower_body.center.y - lowest_center < 0.5 and gap > 0.12 and gap < 0.22,
		"actual body and bow geometry is slimmer, turns more sharply and leaves a small clear gap between the legs")
	var clearance := INF
	for ring in bell_rings:
		for segment in stride - 1:
			var vertex := vertices[int(ring.index) * stride + segment]
			var fraction := clampf((vertex.y - lower_body.center.y) / (upper_body.center.y - lower_body.center.y), 0.0, 1.0)
			var body_radius := lerpf(lower_body.radius, upper_body.radius, fraction)
			clearance = minf(clearance, vertex.x - body_radius)
	check(clearance > 0.12, "every flared-bell mesh vertex clears the tapered body by more than 12 cm in model space")
	var brass: StandardMaterial3D = visual.material_override
	check(brass.metallic > 0.9 and brass.clearcoat_enabled and brass.roughness_texture != null,
		"the continuous shell has polished textured brass and lacquer-like clearcoat")


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.ocean.get_node("Water").map_size = 128
	scene.island_controls.enabled.button_pressed = false
	scene.ambient_volume_slider.value = 0.0
	var manager = scene.get_node("Instruments")
	var controls = scene.xylophone_controls
	for index in controls.type_choice.item_count:
		if controls.type_choice.get_item_metadata(index) == "saxophone":
			controls.type_choice.select(index)
	var original_count: int = manager.objects.size()
	controls._create()
	check(controls.placing and manager.objects.size() == original_count, "adding a saxophone waits for a ground click without creating it")
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	controls._unhandled_input(escape)
	check(not controls.placing and manager.objects.size() == original_count, "Esc cancels without adding a saxophone")
	controls._create()
	scene.windmill_controls._place()
	check(not controls.placing and scene.windmill_controls.placing, "windmill placement cancels pending saxophone placement")
	scene.windmill_controls.placing = false
	scene._toggle_preview_pause()
	controls._create()
	check(not controls.placing and manager.objects.size() == original_count, "paused preview blocks saxophone placement")
	scene._toggle_preview_pause()
	controls._create()
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = root.get_visible_rect().size * 0.5
	controls._unhandled_input(click)
	check(controls.placing and manager.objects.size() == original_count and not scene.status.text.is_empty(), "clicking with no visible island reports an error and allows retry")
	scene.island_controls.enabled.button_pressed = true
	scene.island_controls.populate_input.button_pressed = false
	scene.island_controls._generate()
	var island = scene.get_node("Island")
	var beach := Vector3.INF
	for z in range(-60, 61, 2):
		for x in range(-60, 61, 2):
			var ground: Vector2 = island.ground_at(Vector2(x, z))
			var candidate: Vector3 = island.to_global(Vector3(x, ground.x, z))
			if ground.is_finite() and preload("res://bonfire.gd").ground_position(scene, candidate).has("position"):
				beach = candidate
				break
		if beach.is_finite():
			break
	check(beach.is_finite(), "find dry island ground for click placement")
	if not beach.is_finite():
		quit(1)
		return
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = beach + Vector3.UP * 30.0
	camera.look_at(beach, Vector3.FORWARD)
	controls._unhandled_input(click)
	check(not controls.placing and manager.objects.size() == original_count + 1, "a ground click creates exactly one saxophone")
	if manager.objects.size() != original_count + 1:
		quit(1)
		return
	var sax = controls.instrument
	var expected: Vector3 = preload("res://bonfire.gd").ground_position(scene, beach).position
	check(sax.global_position.distance_to(expected) < 0.01, "the saxophone is placed at the clicked ground location")
	var mill = scene.windmill
	mill.set_process(false)
	check(mill.place_at(beach).is_empty(), "place the shared windmill reservoir")
	mill.advance(3.0, 3.0)
	check(mill.set_parameter("sails_locked", true).is_empty(), "lock the sails after charging")
	scene.island_controls.enabled.button_pressed = false
	sax.move_receiver(Vector3(0, 6, 0))
	sax.global_rotation = Vector3.ZERO
	sax.focus_camera()
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		scene.get_node("Controls").hide()
		for frame in 5:
			await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0]) == OK, "save saxophone rendering for inspection")
		scene.get_node("Controls").show()
	var hail = scene.get_node("Hail")
	var manual: Array[int] = []
	hail.collided.connect(func(_stone, receiver, note):
		if receiver == sax:
			contacts += 1
			contact_notes.append(note)
	)
	controls.select_instance(sax.instrument_id)
	check(controls.pressure_row.visible and controls.sax_pressure is ProgressBar and not controls.drop_button.disabled, "instrument controls show read-only reservoir supply and manual hail")
	mill.render_frame()
	check(mill.hoses.has(sax.instrument_id), "the saxophone is visibly connected to the shared reservoir")
	var hose: Node3D = mill.hoses[sax.instrument_id]
	var first_segment: MeshInstance3D = hose.get_child(0)
	var start: Vector3 = first_segment.to_global(Vector3(0, -0.5, 0))
	check(start.distance_to(mill.outlets[sax.instrument_id].to_global(Vector3(0, 0, 0.35))) < 0.001, "the instrument hose starts at its manifold outlet")
	var last_segment: MeshInstance3D = hose.get_child(15)
	var end: Vector3 = last_segment.to_global(Vector3(0, 0.5, 0))
	check(end.distance_to(sax.to_global(Vector3(-0.9, 6.0, 0))) < 0.001, "the hose reaches the saxophone mouthpiece")
	sax.move_receiver(sax.global_position + Vector3(3, 0, 0))
	mill.render_frame()
	end = last_segment.to_global(Vector3(0, 0.5, 0))
	check(end.distance_to(sax.to_global(Vector3(-0.9, 6.0, 0))) < 0.001, "the hose follows saxophone movement")
	sax.move_receiver(sax.global_position - Vector3(3, 0, 0))
	mill.render_frame()
	check(sax.launch_points().size() == 13 and sax.launch_points().has(60) and sax.launch_points().has(72), "all chromatic concert C4-C5 levers are mapped")
	var profile: Dictionary = sax.cloud_fit_profile(Transform3D(sax.global_basis.orthonormalized(), sax.hail_placement(0.0)))
	check(not profile.has("error") and profile.targets.size() == 13 and profile.bounds.size.x >= 19.0, "cloud fitting includes the complete lever rack and all note surfaces")
	check(controls.notes.item_count == 13 and not controls.notes.disabled and controls.chord_button.disabled, "manual controls offer all 13 notes without a chord action")
	check(not sax.key_pressed and not sax.voices[0].playing, "no sound or key action occurs before impact")
	var audio := AudioEffectCapture.new()
	audio.buffer_length = 4.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index(sax.audio_bus), audio)
	audio.clear_buffer()
	check(sax.drop(manual).is_empty(), "drop a real hailstone onto the saxophone key")
	await wait_contacts(1)
	check(sax.key_pressed and sax.voices[0].playing and sax.remaining > 0.0, "physical contact opens the key and starts a sustained tone")
	check(sax.voices[0].global_position.distance_to(sax.to_global(Vector3(1.4, 3.5, 0))) < 0.001, "sound comes from the saxophone bell rather than the remote lever")
	await ticks(10)
	var peak := 0.0
	for frame in audio.get_buffer(audio.get_frames_available()):
		peak = maxf(peak, frame.length())
	check(peak > 0.0001, "the synthesized saxophone produces actual audio")
	check(mill.set_outlet_open(sax.instrument_id, false).is_empty(), "close the outlet during a real held note")
	await ticks(3)
	check(sax.key_pressed and sax.voices[0].stream_paused and sax.air_demand() == 0.0, "closing the outlet silences the tone and air use without releasing the key")
	check(mill.set_outlet_open(sax.instrument_id, true).is_empty(), "reopen the outlet during the held note")
	await ticks(3)
	check(sax.key_pressed and not sax.voices[0].stream_paused and sax.air_demand() > 0.0, "reopening the outlet resumes a still-held note")
	var filled: float = mill.state.pressure
	mill.advance(0.25, mill.wind_strength())
	check(mill.state.pressure < filled - 0.02, "a real held note draws air from the locked reservoir")
	mill.advance(20.0, mill.wind_strength())
	await ticks(5)
	check(mill.state.pressure == 0.0 and sax.voices[0].stream_paused and sax.key_pressed, "depleting the reservoir silences a held note without releasing its key")
	scene._toggle_preview_pause()
	var held: float = sax.remaining
	await ticks(3)
	check(sax.remaining == held and sax.voices[0].stream_paused, "preview pause freezes the held note and audio")
	scene._toggle_preview_pause()
	check(mill.set_parameter("sails_locked", false).is_empty(), "unlock the sails to recharge")
	mill.advance(3.0, 3.0)
	check(mill.set_parameter("sails_locked", true).is_empty(), "lock the recharged reservoir")
	await ticks(3)
	check(sax.voices[0].volume_db > -50.0 and sax.key_pressed, "recharging the reservoir resumes the held tone")
	hail.clear()
	check(not sax.key_pressed and not sax.voices[0].playing, "clearing hail releases the key and stops sound")
	check(mill.set_parameter("enabled", false).is_empty() and sax.drop(manual).is_empty(), "drop hail with the windmill removed")
	await wait_contacts(2)
	check(sax.key_pressed and not sax.voices[0].playing and sax.pressure == 0.0, "an impact without a windmill moves the key but produces no sound")
	check(mill.set_parameter("enabled", true).is_empty(), "reconnect the reservoir while the key is held")
	await ticks(3)
	check(not sax.voices[0].stream_paused and sax.voices[0].volume_db > -50.0, "air entering an already-held note starts the tone")
	hail.clear()
	var cloud_index: int = scene.get_node("Clouds").create_cloud()
	var score = scene.get_node("Clouds").emitters[cloud_index]
	check(score.set_target(sax.instrument_id).is_empty() and score.place_above_target().is_empty(), "a cloud calibrates to the saxophone's full launch map")
	score.source_notes = [
		{"time": 0.2, "note": 60, "velocity": 100, "channel": 0, "key_duration": 1.0, "duration": 2.0},
		{"time": 0.3, "note": 74, "velocity": 100, "channel": 0, "key_duration": 1.0},
	]
	score.duration = 2.5
	score._filter_notes()
	check(score.notes.size() == 1 and score.skipped_range == 1, "MIDI notes outside C4-C5 are skipped")
	check(score.play().is_empty(), "start MIDI-directed saxophone hail")
	await wait_contacts(3)
	check(sax.key_pressed and sax.remaining > 0.9 and sax.remaining <= 1.0, "MIDI impact uses key-held duration, not pedal-extended duration")
	mill.set_process(true)
	var before_note: float = mill.state.pressure
	score.set_paused(true)
	held = sax.remaining
	await ticks(3)
	check(sax.remaining == held and sax.voices[0].stream_paused, "cloud pause freezes the saxophone note")
	check(sax.air_demand() == 0.0, "a paused cloud does not consume reservoir air")
	score.set_paused(false)
	var impact_clock: float = score.clock
	var deadline := Time.get_ticks_msec() + 10000
	while sax.key_pressed and Time.get_ticks_msec() < deadline:
		await ticks(1)
	check(not sax.key_pressed and score.clock - impact_clock < 1.2 and score.clock - impact_clock > 0.8, "the key releases after its MIDI key-held duration")
	check(mill.state.pressure < before_note - 0.05, "live MIDI playback depletes the locked reservoir")
	score.stop()
	mill.set_process(false)
	score.source_notes = [{"time": 0.2, "note": 60, "velocity": 100, "channel": 0, "key_duration": 0.0}]
	score.duration = 0.4
	score._filter_notes()
	check(score.play().is_empty(), "start a zero-length MIDI note")
	await wait_contacts(4)
	check(not sax.key_pressed and not sax.voices[0].playing, "zero-length MIDI notes do not hold the key or start sound")
	score.stop()
	score.source_notes = [{"time": 0.2, "note": 60, "velocity": 100, "channel": 0}]
	score.duration = 0.4
	score._filter_notes()
	check(score.play().is_empty(), "start a MIDI note with no note-off")
	await wait_contacts(5)
	check(sax.key_pressed and sax.remaining > 0.7 and sax.remaining <= sax.MANUAL_HOLD, "missing note-offs use the bounded manual hold")
	score.stop()
	score.source_notes = [
		{"time": 0.2, "note": 60, "velocity": 100, "channel": 0, "key_duration": 1.0},
		{"time": 0.45, "note": 64, "velocity": 100, "channel": 0, "key_duration": 0.6},
		{"time": 0.7, "note": 72, "velocity": 100, "channel": 0, "key_duration": 0.3},
		{"time": 0.8, "note": 59, "velocity": 100, "channel": 0, "key_duration": 0.3},
		{"time": 0.9, "note": 73, "velocity": 100, "channel": 0, "key_duration": 0.3},
	]
	score.duration = 1.5
	score._filter_notes()
	check(score.notes.size() == 3 and score.skipped_range == 2, "MIDI accepts low, middle and high notes but skips both range boundaries")
	var next_contact := contacts + 1
	check(score.play().is_empty(), "play a chromatic-range MIDI melody")
	await wait_contacts(next_contact)
	check(sax.active_note == 60 and sax.key_pressed, "MIDI C4 strikes its own lever")
	await wait_contacts(next_contact + 1)
	check(sax.active_note == 64 and sax.remaining > 0.5 and sax.remaining <= 0.6 and sax.model.levers[0].rotation.x == 0.0, "a later MIDI E4 takes over and releases the earlier lever")
	await wait_contacts(next_contact + 2)
	check(sax.active_note == 72 and sax.remaining > 0.2 and sax.remaining <= 0.3 and sax.voices.size() == 1, "MIDI C5 takes over with its own duration and only one voice")
	score.stop()
	var below_range: Array[int] = [-1]
	var above_range: Array[int] = [13]
	var chord: Array[int] = [0, 4]
	var low_lever: Array[int] = [0]
	var high_lever: Array[int] = [12]
	check(not sax.drop(below_range).is_empty() and not sax.drop(above_range).is_empty() and not sax.drop(chord).is_empty(), "manual hail rejects invalid levers and chords")
	for note in range(60, 73):
		hail.clear()
		audio.clear_buffer()
		var index := note - 60
		controls.notes.select(index)
		controls.notes.item_selected.emit(index)
		next_contact = contacts + 1
		controls.drop_button.pressed.emit()
		await wait_contacts(next_contact)
		check(contact_notes.back() == note and sax.active_note == note and sax.key_pressed, "selected test hail physically strikes note %d" % note)
		check(is_equal_approx(sax.model.levers[index].rotation.x, 0.25) and sax.voices.size() == 1, "the selected hinged lever and single voice are active")
		await ticks(10)
		check(is_equal_approx(sax.air_demand(), sax.AIR_USE_RATE), "playing note %d uses one voice worth of air" % note)
		var samples := audio.get_buffer(audio.get_frames_available())
		if note == 60 or note == 72:
			var frequency := 261.625565 if note == 60 else 523.251131
			var other_frequency := 523.251131 if note == 60 else 261.625565
			check(not samples.is_empty() and spectral_power(samples, frequency) > spectral_power(samples, other_frequency) * 3.0, "actual audio has the correct octave for note %d" % note)
	hail.clear()
	var original_model: Transform3D = sax.model.transform
	var original_strike: Vector3 = sax.model.strike_points[12].position
	var original_inlet: Vector3 = sax.model.air_inlet.position
	var original_sound: Vector3 = sax.model.sound_origin.position
	sax.model.transform = Transform3D(Basis(Vector3.UP, 0.2), Vector3(0.8, 0.4, -0.6))
	sax.model.strike_points[12].position += Vector3(0.15, 0, 0.1)
	sax.model.air_inlet.position += Vector3(0.4, 0.1, 0)
	sax.model.sound_origin.position += Vector3(0.3, 0.2, 0)
	mill.render_frame()
	last_segment = mill.hoses[sax.instrument_id].get_child(15)
	end = last_segment.to_global(Vector3(0, 0.5, 0))
	check(end.distance_to(sax.model.air_inlet.global_position) < 0.001, "the hose uses the model's relocated inlet rather than a fixed controller offset")
	check(score.calibrate().is_empty() and score.launch_map[72].distance_to(sax.model.strike_points[12].global_position) < 0.001, "cloud calibration uses the model's transformed strike marker")
	next_contact = contacts + 1
	check(sax.drop(high_lever).is_empty(), "drop hail on the shifted model's C5 lever")
	await wait_contacts(next_contact)
	check(contact_notes.back() == 72 and sax.key_pressed and sax.model.levers[12].rotation.x > 0.0, "model-owned collisions still report the musical controller and animate the correct lever")
	check(sax.voices[0].global_position.distance_to(sax.model.sound_origin.global_position) < 0.001, "sound uses the model's relocated bell anchor")
	hail.clear()
	sax.model.transform = original_model
	sax.model.strike_points[12].position = original_strike
	sax.model.air_inlet.position = original_inlet
	sax.model.sound_origin.position = original_sound
	mill.render_frame()
	check(score.calibrate().is_empty(), "restore the original launch layout before persistence checks")
	check(sax.set_enabled(false).is_empty() and sax.model.keys.all(func(key): return key.collision_layer == 0), "disabling the controller disables all model-owned collision surfaces")
	check(sax.set_enabled(true).is_empty() and sax.model.keys.all(func(key): return key.collision_layer == hail.RECEIVER_LAYER), "reenabling restores the model's playable surfaces")
	sax.global_rotation.y = 0.37
	var prototype_points: Dictionary = sax.launch_points()
	var prototype_model = sax.model
	var placement: Transform3D = sax.global_transform
	check(not sax.set_model("missing").is_empty() and sax.model == prototype_model, "unknown models do not replace the prototype")
	scene._toggle_preview_pause()
	check(not sax.set_model("detailed-v1").is_empty() and sax.model == prototype_model, "preview pause blocks model changes")
	scene._toggle_preview_pause()
	var volume_mesh: BoxMesh = score.cloud.get_node("Volume").mesh
	var cloud_size := volume_mesh.size
	var keep_size: bool = score.keep_current_size
	score.keep_current_size = true
	volume_mesh.size = Vector3(2, cloud_size.y, 2)
	var old_map: Dictionary = score.launch_map.duplicate()
	check(not sax.set_model("detailed-v1").is_empty() and sax.model == prototype_model and score.launch_map == old_map, "an undersized linked cloud rejects the model swap without changing geometry or calibration")
	score.keep_current_size = keep_size
	volume_mesh.size = cloud_size
	var auto_adjust: bool = scene.general_settings.values.auto_adjust_instrument_clouds
	scene.general_settings.values.auto_adjust_instrument_clouds = false
	for index in controls.model_choice.item_count:
		if controls.model_choice.get_item_metadata(index) == "detailed-v1":
			controls.model_choice.select(index)
			controls.model_choice.item_selected.emit(index)
	check(sax.model_id == "detailed-v1" and sax.global_transform.is_equal_approx(placement), "the UI selects the larger detailed model without replacing the instrument or its placement")
	check_brass_shell(sax.model.get_node("ContinuousBrassBody"))
	check(score.launch_map == sax.launch_points(), "a model swap recalibrates linked clouds even when ordinary movement auto-adjust is off")
	var proposed: Dictionary = score.instrument_fit_plan(false, 1.2, false)
	var trajectories: Dictionary = hail.plan(sax.launch_points(), score.cloud, 1.0 / Engine.physics_ticks_per_second, 9.8,
		proposed.calibration_origin, false, proposed.transform.basis, false,
		{"size": proposed.size, "position": proposed.transform.origin, "basis": proposed.transform.basis})
	check(not trajectories.has("error"), "proposed rotated-cloud trajectories validate")
	if not trajectories.has("error"):
		for path_data in trajectories.paths.values():
			check(Vector2(path_data.position.x, path_data.position.z).distance_to(Vector2(path_data.target.x, path_data.target.z)) < 0.001,
				"proposed rotated-cloud hail falls vertically onto the new strike location")
	var detailed_profile: Dictionary = sax.cloud_fit_profile(Transform3D(sax.global_basis.orthonormalized(), sax.hail_placement(0.0)))
	check(detailed_profile.bounds.size.x > profile.bounds.size.x * 1.19, "the detailed model has a measurably larger footprint")
	for note in prototype_points:
		check(sax.launch_points()[note].distance_to(prototype_points[note]) > 1.0, "the detailed model changes the physical strike location for note %d" % note)
	mill.render_frame()
	last_segment = mill.hoses[sax.instrument_id].get_child(15)
	check(last_segment.to_global(Vector3(0, 0.5, 0)).distance_to(sax.air_inlet_position()) < 0.001, "the hose follows the detailed model's larger mouthpiece")
	for note in range(60, 73):
		hail.clear()
		audio.clear_buffer()
		var lever: Array[int] = [note - 60]
		next_contact = contacts + 1
		check(sax.drop(lever).is_empty(), "drop hail onto detailed note %d" % note)
		check(not sax.set_model("prototype-v1").is_empty(), "in-flight hail prevents replacing its strike surface")
		await wait_contacts(next_contact)
		check(contact_notes.back() == note and sax.key_pressed and sax.voices[0].playing, "real hail plays detailed note %d at its new location" % note)
		check(sax.voices[0].global_position.distance_to(sax.sound_origin_position()) < 0.001, "detailed audio comes from its own bell")
		await ticks(6)
		check(is_equal_approx(sax.air_demand(), sax.AIR_USE_RATE), "the larger model retains single-voice air consumption")
		if note == 60 or note == 72:
			var samples := audio.get_buffer(audio.get_frames_available())
			var frequency := 261.625565 if note == 60 else 523.251131
			var other_frequency := 523.251131 if note == 60 else 261.625565
			check(not samples.is_empty() and spectral_power(samples, frequency) > spectral_power(samples, other_frequency) * 3.0, "the detailed model preserves the actual audio pitch for note %d" % note)
	hail.clear()
	var clouds = scene.get_node("Clouds")
	var conductor_index: int = clouds.create_cloud()
	var musician_index: int = clouds.create_cloud()
	var conductor = clouds.conductors[conductor_index]
	var musician_id: String = clouds.configurations[musician_index].id
	check(conductor.set_enabled(true).is_empty()
		and conductor.set_route(musician_id, [0], [], true, 0, sax.instrument_id).is_empty(), "assign the detailed saxophone to a Rain Canopy")
	check(sax.set_model("prototype-v1").is_empty() and sax.set_model("detailed-v1").is_empty(), "model changes safely refit ordinary and Rain Canopy routes together")
	conductor.path = "synthetic.mid"
	conductor.source_notes = [{"time": 0.2, "note": 64, "velocity": 100, "channel": 0, "track": 0, "duration": 0.6, "key_duration": 0.6}]
	conductor.duration = 1.2
	next_contact = contacts + 1
	check(conductor.play().is_empty(), "play the detailed saxophone through the ensemble Rain Canopy")
	check(not sax.set_model("prototype-v1").is_empty(), "ensemble playback locks model selection")
	await wait_contacts(next_contact)
	await ticks(6)
	check(contact_notes.back() == 64 and sax.key_pressed and sax.voices[0].playing and sax.voices[0].volume_db > -50.0, "actual ensemble hail plays the detailed saxophone with manifold air")
	conductor.stop()
	hail.clear()
	clouds.delete_cloud(musician_index)
	clouds.delete_cloud(conductor_index)
	scene.general_settings.values.auto_adjust_instrument_clouds = auto_adjust
	if not args.is_empty():
		sax.focus_camera()
		scene.get_node("Controls").hide()
		await ticks(5)
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].get_basename() + "-detailed.png") == OK, "save the detailed saxophone for visual inspection")
		var full_view: Transform3D = camera.global_transform
		var views := {"detail-close": Vector3(4, 4, 8), "detail-profile": Vector3(0.7, 3.4, 8),
			"detail-rear": Vector3(-4, 4, -8), "detail-bell": Vector3(3, 7, 4)}
		for title in views:
			camera.global_position = sax.model.to_global(views[title])
			camera.look_at(sax.model.to_global(Vector3(0.4, 3.4, 0)), Vector3.UP)
			await ticks(3)
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(args[0].get_basename() + "-" + title + ".png") == OK, "save the detailed model view: " + title)
		camera.global_transform = full_view
		scene.get_node("Controls").show()
	sax.set_note_labels_visible(false)
	check(sax.model.note_labels.all(func(label): return not label.visible), "saxophone note labels can be hidden")
	var settings = preload("res://settings_file.gd").new()
	check(mill.set_outlet_open(sax.instrument_id, false).is_empty(), "close the outlet before saving")
	var saved: Dictionary = settings._snapshot(scene)
	check(settings._validate(saved, scene).is_empty(), "saxophone and shared reservoir are valid scene settings")
	var bad: Dictionary = saved.duplicate(true)
	for item in bad.instruments:
		if item.id == sax.instrument_id:
			item.pressure = INF
	check(not settings._validate(bad, scene).is_empty(), "invalid saved pressure is rejected")
	bad = saved.duplicate(true)
	for item in bad.instruments:
		if item.id == sax.instrument_id:
			item.manual_note = 73
	check(not settings._validate(bad, scene).is_empty(), "saved manual notes outside the saxophone range are rejected")
	bad = saved.duplicate(true)
	for item in bad.instruments:
		if item.id == sax.instrument_id:
			item.model = "missing"
	check(not settings._validate(bad, scene).is_empty(), "unknown saved model IDs are rejected")
	var legacy: Dictionary = saved.duplicate(true)
	for item in legacy.instruments:
		if item.id == sax.instrument_id:
			check(not item.has("pressure"), "new settings do not store a temporary saxophone supply")
			item.pressure = 0.35
			item.erase("manual_note")
			item.erase("note_labels")
			item.erase("model")
	check(settings._apply(scene, legacy, {}, {}).is_empty(), "older saxophone settings still load")
	sax = manager.get_instrument(sax.instrument_id)
	check(sax.manual_note == 60 and sax.note_labels_visible and sax.model_id == "prototype-v1", "older saxophone settings default to the original model, C4 and visible labels")
	check(sax.pressure == 0.0 and mill.state.closed_outlets.has(sax.instrument_id) and mill.state.sails_locked, "scene settings restore the closed manifold valve and sail lock while ignoring old temporary pressure")
	check(settings._apply(scene, saved, {}, {}).is_empty() and sax.manual_note == 72 and not sax.note_labels_visible and sax.model_id == "detailed-v1", "scene settings restore the detailed model, selected C5 and hidden labels")
	check(mill.set_outlet_open(sax.instrument_id, true).is_empty(), "open the restored outlet before capture")
	hail.clear()
	var prefix := ProjectSettings.globalize_path("user://sax-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var path := prefix + ".json"
	var capture = scene.take_capture
	sax.drop_height = 0.5
	mill.set_process(true)
	var before_capture: float = mill.state.pressure
	check(capture.start(path, scene).is_empty(), "start a saxophone performance take")
	check(not sax.set_model("prototype-v1").is_empty() and sax.model_id == "detailed-v1", "capture locks the recorded model selection")
	next_contact = contacts + 1
	check(sax.drop(low_lever).is_empty(), "play C4 during capture")
	await wait_contacts(next_contact)
	await ticks(5)
	check(sax.drop(high_lever).is_empty(), "play C5 during capture")
	await wait_contacts(next_contact + 1)
	check(mill.set_outlet_open(sax.instrument_id, false).is_empty(), "record closing the outlet")
	await ticks(10)
	check(mill.set_outlet_open(sax.instrument_id, true).is_empty(), "record reopening the outlet")
	await ticks(60)
	capture.stop()
	mill.set_process(false)
	var take = preload("res://take_file.gd").new()
	var error: String = take.load_take(path, scene)
	check(error.is_empty(), "a take with saxophone impacts loads: " + error)
	if error.is_empty():
		check(mill.state.pressure < before_capture - 0.05 and take.data.performance[0].windmill.sails_locked, "the take captures the locked reservoir while live playing drains it")
		var pressed_time := -1.0
		var released_time := -1.0
		var closed_time := -1.0
		var reopened_time := -1.0
		var low_time := -1.0
		var high_time := -1.0
		for frame in take.data.performance:
			var note: Variant = frame.get("saxophones", {}).get(sax.instrument_id, false)
			if note is float or note is int:
				if int(note) == 60:
					low_time = float(frame.time)
				elif int(note) == 72:
					high_time = float(frame.time)
			if frame.has("windmill"):
				if frame.windmill.get("closed_outlets", []).has(sax.instrument_id):
					closed_time = float(frame.time)
				elif closed_time >= 0.0 and reopened_time < 0.0:
					reopened_time = float(frame.time)
			if frame.get("saxophones", {}).get(sax.instrument_id, false):
				pressed_time = float(frame.time)
			elif pressed_time >= 0.0 and released_time < 0.0:
				released_time = float(frame.time)
		check(pressed_time >= 0.0 and released_time > pressed_time, "the take records the pressed and released key")
		check(take.data.impact_events.any(func(event): return event.type == "saxophone" and event.note == 60), "the take records the actual saxophone impact")
		check(take.data.impact_events.any(func(event): return event.type == "saxophone" and event.note == 72), "the take records the upper-octave saxophone impact")
		var malformed: Array = take.data.performance.duplicate(true)
		malformed[0].saxophones = {sax.instrument_id: 1}
		check(not preload("res://performance_take.gd").validate(malformed, take.data.duration, scene, take.data.settings).is_empty(), "take validation rejects invalid saxophone key state")
		malformed[0].saxophones = {sax.instrument_id: 73}
		check(not preload("res://performance_take.gd").validate(malformed, take.data.duration, scene, take.data.settings).is_empty(), "take validation rejects out-of-range saxophone notes")
		check(low_time >= 0.0 and high_time > low_time, "the take preserves the selected pitch across note changes")
		if low_time >= 0.0 and high_time > low_time:
			check(take.apply_at(low_time, scene).is_empty() and sax.key_pressed and sax.active_note == 60 and sax.model_id == "detailed-v1", "replay restores the detailed model and C4 lever")
			check(take.apply_at(high_time, scene).is_empty() and sax.key_pressed and sax.active_note == 72 and sax.model.levers[0].rotation.x == 0.0 and not sax.voices[0].playing, "replay restores only the C5 lever without retriggering sound")
			check(take.apply_at(low_time, scene).is_empty() and sax.key_pressed and sax.active_note == 60, "backward seeking restores the earlier pitch")
			var old_frames: Array = take.data.performance.duplicate(true)
			for frame in old_frames:
				if frame.get("saxophones", {}).has(sax.instrument_id):
					frame.saxophones[sax.instrument_id] = true
				for item in frame.get("instruments", []):
					if item.id == sax.instrument_id:
						item.erase("model")
			var performance = preload("res://performance_take.gd").new()
			check(preload("res://performance_take.gd").validate(old_frames, take.data.duration, scene, take.data.settings).is_empty(), "older boolean saxophone takes remain valid")
			performance.frames = old_frames
			check(performance.apply_at(high_time, scene).is_empty() and sax.key_pressed and sax.active_note == 60 and sax.model_id == "prototype-v1", "older takes restore the original model and boolean key poses replay as concert C4")
			check(take.apply_at(0.0, scene).is_empty() and sax.model_id == "detailed-v1", "return to the detailed take's original model")
		if pressed_time >= 0.0 and released_time > pressed_time:
			check(take.apply_at(pressed_time, scene).is_empty() and sax.key_pressed and not sax.voices[0].playing, "replay restores the pressed key without retriggering audio")
			check(take.apply_at(released_time, scene).is_empty() and not sax.key_pressed, "replay restores key release")
			check(take.apply_at(pressed_time, scene).is_empty() and sax.key_pressed, "backward seeking restores the saxophone key")
		check(closed_time >= 0.0 and reopened_time > closed_time, "the take records outlet closing and reopening")
		if closed_time >= 0.0 and reopened_time > closed_time:
			check(take.apply_at(closed_time, scene).is_empty() and not mill.outlet_open(sax.instrument_id), "take replay restores the closed valve")
			check(take.apply_at(reopened_time, scene).is_empty() and mill.outlet_open(sax.instrument_id), "take replay restores the reopened valve")
			check(take.apply_at(closed_time, scene).is_empty() and not mill.outlet_open(sax.instrument_id), "backward seeking restores manifold isolation")
		var changing = preload("res://performance_take.gd").new()
		check(sax.restore_model("prototype-v1").is_empty(), "prepare an original-model replay sample")
		changing.capture(0.0, scene)
		check(sax.restore_model("detailed-v1").is_empty(), "prepare a detailed-model replay sample")
		changing.capture(1.0, scene)
		check(preload("res://performance_take.gd").validate(changing.frames, 1.0, scene, saved).is_empty(), "performance snapshots validate changes between known model IDs")
		check(changing.apply_at(0.0, scene).is_empty() and sax.model_id == "prototype-v1", "replay restores the original model sample")
		check(changing.apply_at(1.0, scene).is_empty() and sax.model_id == "detailed-v1", "replay restores the detailed model sample")
		check(changing.apply_at(0.0, scene).is_empty() and sax.model_id == "prototype-v1", "backward seeking restores the earlier model geometry")
		for file in [path, take.audio_path]:
			if FileAccess.file_exists(file):
				check(DirAccess.remove_absolute(file) == OK, "clean up saxophone take output")
	AudioServer.remove_bus_effect(AudioServer.get_bus_index(sax.audio_bus), 1)
	scene.queue_free()
	await process_frame
	print("Chromatic saxophone: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
