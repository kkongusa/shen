extends SceneTree

var failures := 0
var impacts: Array[Dictionary] = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func ticks(count: int) -> void:
	for index in count:
		await physics_frame


func wait_hits(count: int) -> void:
	var deadline := Time.get_ticks_msec() + 6000
	while impacts.size() < count and Time.get_ticks_msec() < deadline:
		await physics_frame


func drop(instrument: Node, indices: Array[int]) -> String:
	return instrument.drop(indices)


func peak(samples: PackedVector2Array) -> float:
	var result := 0.0
	for sample in samples:
		result = maxf(result, maxf(absf(sample.x), absf(sample.y)))
	return result


func power_at(samples: PackedVector2Array, frequency: float) -> float:
	var real_part := 0.0
	var imaginary := 0.0
	var rate := AudioServer.get_mix_rate()
	for index in samples.size():
		var phase := TAU * frequency * index / rate
		var window := 0.5 - 0.5 * cos(TAU * index / samples.size())
		var value := (samples[index].x + samples[index].y) * window
		real_part += value * cos(phase)
		imaginary += value * sin(phase)
	return real_part * real_part + imaginary * imaginary


func save_frame(title: String) -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join(title + ".png")) == OK, "save prototype visual evidence")


func _run() -> void:
	var original_buses := AudioServer.bus_count
	var scene = load("res://waves1.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var instrument = scene.xylophone
	var controls = scene.xylophone_controls
	check(not instrument.enabled and instrument.bars.is_empty() and instrument.audio_bus.is_empty(), "prototype starts disabled without physics bodies or audio voices")
	controls.pressed.emit()
	await process_frame
	check(controls.dialog.visible, "prototype panel is accessible")
	controls.enabled.button_pressed = true
	check(instrument.enabled and instrument.bars.size() == 12, "enabling creates twelve playable bars")
	instrument.struck.connect(func(index, note, speed): impacts.append({"index": index, "note": note, "speed": speed, "frame": Engine.get_physics_frames()}))
	controls.view_button.pressed.emit()
	await ticks(3)
	check(not controls.dialog.visible and not scene.get_node("Controls/Panel").visible, "view/play exposes the instrument instead of covering it with controls")
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 4.0
	var bus := AudioServer.get_bus_index(instrument.audio_bus)
	AudioServer.add_bus_effect(bus, capture)
	capture.clear_buffer()
	controls.notes.select(0)
	controls.drop_button.pressed.emit()
	check(instrument.hail.size() == 1 and impacts.is_empty(), "drop creates real rigid-body hail without immediately playing a note")
	await ticks(8)
	check(impacts.is_empty() and peak(capture.get_buffer(capture.get_frames_available())) < 0.000001, "there is no instrument sound before physical contact")
	# Redirect a C4 drop onto F4: the collider actually struck, not the requested target, must choose the pitch.
	var stone: RigidBody3D = instrument.hail[0]
	stone.global_position = instrument.bars[5].global_position + Vector3(0, 2, 0)
	stone.linear_velocity = Vector3.ZERO
	await wait_hits(1)
	check(impacts.size() == 1 and impacts[0].index == 5 and impacts[0].note == 65 and impacts[0].speed > 4.0, "actual F4 contact chooses the pitch of a redirected C4 drop")
	capture.clear_buffer()
	await ticks(18)
	var audio := capture.get_buffer(capture.get_frames_available())
	check(audio.size() > 2000 and peak(audio) > 0.005, "the collision produces actual mixed audio")
	var expected_frequency := 440.0 * pow(2.0, (65.0 - 69.0) / 12.0)
	var expected_power := power_at(audio, expected_frequency)
	var wrong_power := power_at(audio, expected_frequency * pow(2.0, 1.0 / 12.0))
	print("Impact audio: peak ", peak(audio), ", F4/neighbor power ratio ", expected_power / maxf(wrong_power, 0.000001))
	check(expected_power > wrong_power * 20.0, "mixed collision audio has the correct F4 pitch, not the neighboring semitone")
	await ticks(90)
	check(impacts.size() == 1, "bounces and resting contacts do not repeatedly retrigger the note")
	instrument.clear_hail()
	capture.clear_buffer()
	impacts.clear()
	controls.chord_button.pressed.emit()
	await wait_hits(3)
	var notes: Array[int] = []
	var first_frame := 2147483647
	var last_frame := 0
	for impact in impacts:
		notes.append(impact.note)
		first_frame = mini(first_frame, impact.frame)
		last_frame = maxi(last_frame, impact.frame)
	notes.sort()
	check(notes == [60, 64, 67] and last_frame - first_frame <= 1, "a simultaneous C/E/G drop produces all three impacts in the same physics step")
	capture.clear_buffer()
	await ticks(14)
	audio = capture.get_buffer(capture.get_frames_available())
	for note in [60, 64, 67]:
		var frequency := 440.0 * pow(2.0, float(note - 69) / 12.0)
		check(power_at(audio, frequency) > power_at(audio, frequency * pow(2.0, 0.5 / 12.0)) * 3.0, "polyphonic mixed audio contains chord note %d" % note)
	await save_frame("xylophone-chord")
	instrument.clear_hail()
	impacts.clear()
	var error := drop(instrument, [2])
	check(error.is_empty(), "second drop starts: " + error)
	await ticks(10)
	stone = instrument.hail[0]
	scene.preview_pause.pressed.emit()
	var location := stone.global_position
	var velocity: Vector3 = stone.get_meta("paused_linear")
	await ticks(20)
	check(stone.global_position.is_equal_approx(location) and impacts.is_empty() and controls.drop_button.disabled, "preview pause freezes hail physics and disables drops")
	check(not drop(instrument, [0]).is_empty(), "paused drops fail explicitly")
	scene.preview_pause.pressed.emit()
	check(stone.linear_velocity.is_equal_approx(velocity), "resume restores the falling stone's velocity")
	await wait_hits(1)
	check(impacts.size() == 1 and impacts[0].note == 62, "resumed hail reaches the bar and sounds once")
	instrument.clear_hail()
	impacts.clear()
	drop(instrument, [0])
	stone = instrument.hail[0]
	stone.global_position.x += 30.0
	await ticks(100)
	check(impacts.is_empty(), "a stone that misses every bar produces no note")
	instrument.clear_hail()
	var all_stones: Array[int] = []
	for index in instrument.MAX_HAIL:
		all_stones.append(0)
	check(instrument.drop(all_stones).is_empty() and not drop(instrument, [1]).is_empty(), "live hail has an enforced limit")
	check(not drop(instrument, [-1]).is_empty(), "invalid bar selection fails explicitly")
	instrument.clear_hail()
	instrument.drop_height = 0.5
	drop(instrument, [0])
	instrument.hail[0].set_meta("age", instrument.HAIL_LIFETIME)
	await ticks(2)
	check(instrument.hail.is_empty(), "expired hail is removed")
	instrument.drop_height = 4.0
	impacts.clear()
	await ticks(3)
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = camera.unproject_position(instrument.bars[9].global_position)
	root.push_input(click, true)
	click.pressed = false
	root.push_input(click, true)
	check(instrument.hail.size() == 1, "clicking a bar in the actual viewport creates hail")
	await wait_hits(1)
	check(impacts.size() == 1 and impacts[0].note == 69, "viewport drop physically strikes the clicked A4 bar")
	var take_path := "user://xylophone-must-not-capture.json"
	error = scene.take_capture.start(take_path, scene)
	check(error.contains("Real time") and not scene.take_capture.active and not FileAccess.file_exists(take_path), "unsupported offline capture is rejected before creating any files")
	scene.take_capture.active = true
	controls.update_controls()
	check(controls.enabled.disabled and not instrument.set_enabled(false).is_empty(), "an existing offline take cannot enable or alter the prototype")
	scene.take_capture.active = false
	controls.update_controls()
	controls.volume.value = 0.0
	check(AudioServer.is_bus_mute(bus), "instrument volume zero fully mutes its dedicated bus")
	controls.volume.value = 0.7
	instrument.clear_hail()
	controls.pressed.emit()
	await process_frame
	await save_frame("xylophone-controls")
	controls.dialog.hide()
	drop(instrument, [0])
	var body_count: int = instrument.bars.size()
	controls.enabled.button_pressed = false
	check(not instrument.enabled and instrument.hail.is_empty(), "disabling clears pending impacts and hides the instrument")
	check(not drop(instrument, [0]).is_empty(), "disabled drops fail explicitly")
	controls.enabled.button_pressed = true
	check(instrument.bars.size() == body_count, "re-enabling reuses bars and cached tones")
	AudioServer.remove_bus_effect(bus, 1)
	scene.queue_free()
	await process_frame
	check(AudioServer.bus_count == original_buses, "prototype audio bus is removed on scene teardown")
	print("Hail xylophone: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
