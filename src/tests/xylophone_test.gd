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


func check_bank_loudness(instrument: Node, capture: AudioEffectCapture) -> void:
	var energies: Array[float] = []
	var previous_marimba_energy := 0.0
	for velocity in [40, 60, 80, 110]:
		energies.clear()
		for bank in 2:
			instrument.sound_bank = bank
			var energy := 0.0
			for note in [60, 67, 72, 79, 84, 91, 96]:
				instrument.clear_hail()
				impacts.clear()
				capture.clear_buffer()
				instrument._spawn_hail(note - instrument.FIRST_NOTE, 0.5, velocity)
				await wait_hits(1)
				check(impacts.size() == 1, "loudness measurement follows a real collision")
				await ticks(30)
				for sample in capture.get_buffer(capture.get_frames_available()):
					energy += sample.length_squared()
			energies.append(energy)
		check(energies[0] > 0.000001 and energies[1] > 0.000001, "both banks produce measurable audio at MIDI velocity %d" % velocity)
		if energies[0] > 0 and energies[1] > 0:
			var difference := linear_to_db(sqrt(energies[1] / energies[0]))
			print("Marimba/xylophone phrase level at velocity ", velocity, ": ", difference, " dB")
			check(absf(difference) < 3.0, "marimba and xylophone phrase loudness is within 3 dB at MIDI velocity %d" % velocity)
		check(energies[1] > previous_marimba_energy, "higher MIDI velocities still make marimba louder")
		previous_marimba_energy = energies[1]
	instrument.clear_hail()
	impacts.clear()


func save_frame(title: String) -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join(title + ".png")) == OK, "save prototype visual evidence")


func check_velocity_override(instrument: Node, controls: Node) -> void:
	controls._create()
	var emitter: Node = controls.emitter()
	for bank in 2:
		instrument.sound_bank = bank
		for ignore in [false, true]:
			controls.ignore_velocity.button_pressed = ignore
			var streams: Array[AudioStream] = []
			var levels: Array[float] = []
			for velocity in [32, 110]:
				instrument.clear_hail()
				impacts.clear()
				var stone: RigidBody3D = instrument._spawn_hail(60 - instrument.FIRST_NOTE, 0.5, velocity)
				stone.set_meta("emitter", emitter)
				await wait_hits(1)
				check(impacts.size() == 1, "velocity override waits for a real collision")
				var voice: AudioStreamPlayer3D = instrument.voices[(instrument.next_voice - 1 + instrument.VOICES) % instrument.VOICES]
				streams.append(voice.stream)
				levels.append(voice.volume_db)
			if ignore:
				check(streams[0] == streams[1] and is_equal_approx(levels[0], levels[1]), "ignoring velocity uses the same sample and gain for soft and hard MIDI notes in bank %d" % bank)
				var sample: Dictionary = instrument.samples.select(bank, 60, 127)
				check(streams[0] == sample.stream and is_equal_approx(levels[0], -12.0 + sample.gain_db), "ignored MIDI velocity uses full strike strength before the volume slider")
			else:
				check(streams[0] != streams[1] and not is_equal_approx(levels[0], levels[1]), "unchecking restores MIDI sample dynamics and gain in bank %d" % bank)
	controls.ignore_velocity.button_pressed = false
	instrument.clear_hail()
	impacts.clear()
	controls._delete()


func _run() -> void:
	var original_buses := AudioServer.bus_count
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var instrument = scene.xylophone
	var controls = scene.xylophone_controls
	check(not instrument.enabled and instrument.bars.is_empty() and instrument.audio_bus.is_empty(), "prototype starts disabled without physics bodies or audio voices")
	controls.pressed.emit()
	await process_frame
	check(controls.dialog.visible, "prototype panel is accessible")
	controls.show_labels.button_pressed = false
	controls.enabled.button_pressed = true
	check(instrument.enabled and instrument.bars.size() == 88, "enabling creates all 88 playable bars from A0 through C8")
	for label in instrument.note_labels:
		check(not label.visible, "labels created after opting out start hidden")
	controls.show_labels.button_pressed = true
	for label in instrument.note_labels:
		check(label.visible, "the note-label toggle restores every bar's label")
	check(controls.notes.get_selected_id() == 39, "note controls start at middle C")
	controls.octaves.select(0)
	controls.octaves.item_selected.emit(0)
	check(controls.notes.item_count == 3 and controls.notes.get_item_text(0) == "A0", "the lowest octave exposes only A0 through B0")
	controls.octaves.select(8)
	controls.octaves.item_selected.emit(8)
	check(controls.notes.item_count == 1 and controls.notes.get_item_text(0) == "C8", "the highest octave exposes only C8")
	controls.octaves.select(4)
	controls.octaves.item_selected.emit(4)
	for index in instrument.bars.size():
		var bar: StaticBody3D = instrument.bars[index]
		var mesh: MeshInstance3D = bar.find_children("*", "MeshInstance3D", false, false)[0]
		var collider: CollisionShape3D = bar.find_children("*", "CollisionShape3D", false, false)[0]
		var physical_size: Vector3 = mesh.mesh.size / 10.0
		var predicted_frequency := pow(4.730040745, 2.0) / (TAU * physical_size.z * physical_size.z) * physical_size.y / sqrt(12.0) * sqrt(16.0e9 / 900.0)
		var note_frequency := 440.0 * pow(2.0, float(21 + index - 69) / 12.0)
		check(absf(predicted_frequency / note_frequency - 1.0) < 0.0001, "bar %d dimensions match its note under the documented wooden-beam model" % index)
		check(collider.shape.size.is_equal_approx(mesh.mesh.size), "bar %d visible and collision dimensions agree" % index)
	instrument.struck.connect(func(index, note, speed): impacts.append({"index": index, "note": note, "speed": speed, "frame": Engine.get_physics_frames()}))
	controls.view_button.pressed.emit()
	await ticks(3)
	check(not controls.dialog.visible and not scene.get_node("Controls/Panel").visible, "view/play exposes the instrument instead of covering it with controls")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	for bounds in instrument.bar_bounds:
		for corner in 8:
			check(camera.is_position_in_frustum(instrument.to_global(bounds.get_endpoint(corner))), "overview fits every bar, including its full length")
	await save_frame("xylophone-all")
	controls.octave_button.pressed.emit()
	await ticks(3)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 4.0
	var bus := AudioServer.get_bus_index(instrument.audio_bus)
	AudioServer.add_bus_effect(bus, capture)
	capture.clear_buffer()
	controls.notes.select(0)
	controls.drop_button.pressed.emit()
	check(instrument.hail_system.bodies.size() == 1 and impacts.is_empty(), "drop creates real rigid-body hail without immediately playing a note")
	await ticks(8)
	check(impacts.is_empty() and peak(capture.get_buffer(capture.get_frames_available())) < 0.000001, "there is no instrument sound before physical contact")
	# Redirect a C4 drop onto F4: the collider actually struck, not the requested target, must choose the pitch.
	var stone: RigidBody3D = instrument.hail_system.bodies[0]
	stone.global_position = instrument.bars[65 - 21].global_position + Vector3(0, 2, 0)
	stone.linear_velocity = Vector3.ZERO
	await wait_hits(1)
	check(impacts.size() == 1 and impacts[0].index == 65 - 21 and impacts[0].note == 65 and impacts[0].speed > 4.0, "actual F4 contact chooses the pitch of a redirected C4 drop")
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
	controls.sound.select(1)
	controls.sound.item_selected.emit(1)
	check(instrument.sound_bank == 1, "the sound picker switches to the sampled marimba")
	var dynamic_streams: Array[AudioStream] = []
	for drop_height in [0.5, 1.5, 8.0]:
		instrument.clear_hail()
		impacts.clear()
		instrument.drop_height = drop_height
		drop(instrument, [65 - 21])
		await wait_hits(1)
		if impacts.size() == 1:
			var voice: AudioStreamPlayer3D = instrument.voices[(instrument.next_voice - 1 + instrument.VOICES) % instrument.VOICES]
			print("Drop ", drop_height, " m: ", impacts[0].speed, " m/s, ", voice.stream.resource_path.get_file())
			check(not dynamic_streams.has(voice.stream), "different impact strengths use distinct recorded marimba dynamics")
			dynamic_streams.append(voice.stream)
	check(dynamic_streams.size() == 3, "soft, medium and hard drops reach all three marimba layers")
	instrument.drop_height = 4.0
	for sound_case in [[1, 21, 72], [1, 108, 12], [0, 21, 96], [0, 108, 12]]:
		instrument.clear_hail()
		impacts.clear()
		instrument.sound_bank = sound_case[0]
		capture.clear_buffer()
		drop(instrument, [int(sound_case[1]) - 21])
		await wait_hits(1)
		capture.clear_buffer()
		await ticks(int(sound_case[2]))
		audio = capture.get_buffer(capture.get_frames_available())
		var frequency := 440.0 * pow(2.0, float(sound_case[1] - 69) / 12.0)
		var correct := power_at(audio, frequency)
		var neighbor := power_at(audio, frequency * pow(2.0, 1.0 / 12.0))
		print("Sampled edge note ", sound_case[1], " bank ", sound_case[0], ": peak ", peak(audio), ", pitch/neighbor ", correct / maxf(neighbor, 0.000001))
		check(peak(audio) > 0.0001 and correct > neighbor * 3.0, "collision audio plays the correct extended-range pitch for bank %d MIDI %d" % [sound_case[0], sound_case[1]])
	await check_bank_loudness(instrument, capture)
	await check_velocity_override(instrument, scene.cloud_controls)
	instrument.sound_bank = 0
	controls.sound.select(0)
	instrument.clear_hail()
	impacts.clear()
	var error := drop(instrument, [62 - 21])
	check(error.is_empty(), "second drop starts: " + error)
	await ticks(10)
	stone = instrument.hail_system.bodies[0]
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
	stone = instrument.hail_system.bodies[0]
	stone.global_position.x += 100.0
	await ticks(100)
	check(impacts.is_empty(), "a stone that misses every bar produces no note")
	instrument.clear_hail()
	var all_stones: Array[int] = []
	for index in instrument.HailSystem.MAX_HAIL:
		all_stones.append(0)
	check(instrument.drop(all_stones).is_empty() and not drop(instrument, [1]).is_empty(), "live hail has an enforced limit")
	check(not drop(instrument, [-1]).is_empty(), "invalid bar selection fails explicitly")
	instrument.clear_hail()
	instrument.drop_height = 0.5
	drop(instrument, [0])
	instrument.hail_system.bodies[0].set_meta("age", instrument.HailSystem.LIFETIME)
	await ticks(2)
	check(instrument.hail_system.bodies.is_empty(), "expired hail is removed")
	instrument.drop_height = 4.0
	impacts.clear()
	controls.show_labels.button_pressed = false
	for label in instrument.note_labels:
		check(not label.visible, "the note-label toggle hides existing labels without disabling the instrument")
	await ticks(3)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = camera.unproject_position(instrument.bars[69 - 21].global_position)
	root.push_input(click, true)
	click.pressed = false
	root.push_input(click, true)
	check(instrument.hail_system.bodies.size() == 1, "clicking a bar in the actual viewport creates hail")
	await wait_hits(1)
	check(impacts.size() == 1 and impacts[0].note == 69, "viewport drop physically strikes the clicked A4 bar")
	instrument.clear_hail()
	impacts.clear()
	var every_bar: Array[int] = []
	for index in 88:
		every_bar.append(index)
	check(instrument.drop(every_bar).is_empty(), "the hail budget accommodates a full-keyboard collision test")
	await wait_hits(88)
	var actual_notes: Array[int] = []
	for impact in impacts:
		actual_notes.append(impact.note)
	actual_notes.sort()
	check(actual_notes.size() == 88, "every natural and accidental bar is reachable by falling hail")
	for index in actual_notes.size():
		check(actual_notes[index] == index + 21, "full-range contact selects MIDI note %d without neighboring-bar interference" % (index + 21))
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
	check(not instrument.enabled and instrument.hail_system.bodies.size() == 1, "disabling hides the receiver but does not delete independently falling hail")
	check(scene.take_capture.start(take_path, scene).contains("Real time") and not scene.take_capture.active, "offline capture also rejects independently falling hail after its instrument is disabled")
	check(not drop(instrument, [0]).is_empty(), "disabled drops fail explicitly")
	controls.enabled.button_pressed = true
	check(instrument.bars.size() == body_count, "re-enabling reuses bars and cached tones")
	for label in instrument.note_labels:
		check(not label.visible, "re-enabling the instrument preserves hidden note labels")
	instrument.clear_hail()
	controls._receiver_kind(true)
	check(scene.take_capture.start(take_path, scene).contains("Real time") and not scene.take_capture.active, "an enabled drum pad cannot silently enter unsupported offline capture")
	await ticks(3)
	var pad = scene.get_node("Drum")
	click.pressed = true
	click.position = camera.unproject_position(pad.body.global_position + Vector3.UP * 0.11)
	root.push_input(click, true)
	click.pressed = false
	root.push_input(click, true)
	check(instrument.hail_system.bodies.size() == 1, "clicking the replacement drum uses shared manual hail physics")
	await ticks(70)
	check(pad.sample != null and pad.next_voice > 0, "the manually dropped stone physically triggers drum audio")
	var moved_position: Vector3 = instrument.global_position + Vector3(0.64, 0.5, 1.28)
	for axis in 3:
		moved_position[axis] = snappedf(moved_position[axis], 0.01)
		controls.position_inputs[axis].value = moved_position[axis]
	check(instrument.global_position.is_equal_approx(moved_position) and pad.global_transform.is_equal_approx(instrument.global_transform), "all three live position controls move the active drum receiver on the correct axes")
	instrument.clear_hail()
	controls._receiver_kind(false)
	AudioServer.remove_bus_effect(bus, 1)
	scene.queue_free()
	await process_frame
	check(AudioServer.bus_count == original_buses, "prototype audio bus is removed on scene teardown")
	print("Hail xylophone: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
