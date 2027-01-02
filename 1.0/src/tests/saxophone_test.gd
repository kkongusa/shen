extends SceneTree

var failures := 0
var contacts := 0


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
		if receiver == sax and note == 60:
			contacts += 1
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
	check(sax.launch_points().size() == 1 and sax.launch_points().has(60), "only concert C4 is mapped")
	check(not sax.key_pressed and not sax.voices[0].playing, "no sound or key action occurs before impact")
	var audio := AudioEffectCapture.new()
	audio.buffer_length = 4.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index(sax.audio_bus), audio)
	audio.clear_buffer()
	check(sax.drop(manual).is_empty(), "drop a real hailstone onto the saxophone key")
	await wait_contacts(1)
	check(sax.key_pressed and sax.voices[0].playing and sax.remaining > 0.0, "physical contact opens the key and starts a sustained tone")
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
	check(score.set_target(sax.instrument_id).is_empty() and score.place_above_target().is_empty(), "a cloud calibrates to the saxophone's one-note launch map")
	score.source_notes = [
		{"time": 0.2, "note": 60, "velocity": 100, "channel": 0, "key_duration": 1.0, "duration": 2.0},
		{"time": 0.3, "note": 62, "velocity": 100, "channel": 0, "key_duration": 1.0},
	]
	score.duration = 2.5
	score._filter_notes()
	check(score.notes.size() == 1 and score.skipped_range == 1, "MIDI notes outside C4 are skipped")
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
	var settings = preload("res://settings_file.gd").new()
	check(mill.set_outlet_open(sax.instrument_id, false).is_empty(), "close the outlet before saving")
	var saved: Dictionary = settings._snapshot(scene)
	check(settings._validate(saved, scene).is_empty(), "saxophone and shared reservoir are valid scene settings")
	var bad: Dictionary = saved.duplicate(true)
	for item in bad.instruments:
		if item.id == sax.instrument_id:
			item.pressure = INF
	check(not settings._validate(bad, scene).is_empty(), "invalid saved pressure is rejected")
	var legacy: Dictionary = saved.duplicate(true)
	for item in legacy.instruments:
		if item.id == sax.instrument_id:
			check(not item.has("pressure"), "new settings do not store a temporary saxophone supply")
			item.pressure = 0.35
	check(settings._apply(scene, legacy, {}, {}).is_empty(), "older saxophone settings still load")
	sax = manager.get_instrument(sax.instrument_id)
	check(sax.pressure == 0.0 and mill.state.closed_outlets.has(sax.instrument_id) and mill.state.sails_locked, "scene settings restore the closed manifold valve and sail lock while ignoring old temporary pressure")
	check(mill.set_outlet_open(sax.instrument_id, true).is_empty(), "open the restored outlet before capture")
	hail.clear()
	var prefix := ProjectSettings.globalize_path("user://sax-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var path := prefix + ".json"
	var capture = scene.take_capture
	mill.set_process(true)
	var before_capture: float = mill.state.pressure
	check(capture.start(path, scene).is_empty(), "start a saxophone performance take")
	check(sax.drop(manual).is_empty(), "play the saxophone during capture")
	await wait_contacts(6)
	await ticks(5)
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
		for frame in take.data.performance:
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
		var malformed: Array = take.data.performance.duplicate(true)
		malformed[0].saxophones = {sax.instrument_id: 1}
		check(not preload("res://performance_take.gd").validate(malformed, take.data.duration, scene, take.data.settings).is_empty(), "take validation rejects invalid saxophone key state")
		if pressed_time >= 0.0 and released_time > pressed_time:
			check(take.apply_at(pressed_time, scene).is_empty() and sax.key_pressed and not sax.voices[0].playing, "replay restores the pressed key without retriggering audio")
			check(take.apply_at(released_time, scene).is_empty() and not sax.key_pressed, "replay restores key release")
			check(take.apply_at(pressed_time, scene).is_empty() and sax.key_pressed, "backward seeking restores the saxophone key")
		check(closed_time >= 0.0 and reopened_time > closed_time, "the take records outlet closing and reopening")
		if closed_time >= 0.0 and reopened_time > closed_time:
			check(take.apply_at(closed_time, scene).is_empty() and not mill.outlet_open(sax.instrument_id), "take replay restores the closed valve")
			check(take.apply_at(reopened_time, scene).is_empty() and mill.outlet_open(sax.instrument_id), "take replay restores the reopened valve")
			check(take.apply_at(closed_time, scene).is_empty() and not mill.outlet_open(sax.instrument_id), "backward seeking restores manifold isolation")
		for file in [path, take.audio_path]:
			if FileAccess.file_exists(file):
				check(DirAccess.remove_absolute(file) == OK, "clean up saxophone take output")
	AudioServer.remove_bus_effect(AudioServer.get_bus_index(sax.audio_bus), 1)
	scene.queue_free()
	await process_frame
	print("One-note saxophone: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
