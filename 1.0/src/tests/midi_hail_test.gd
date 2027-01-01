extends SceneTree

const AudioTail = preload("res://audio_tail.gd")
var failures := 0
var impacts: Array[Dictionary] = []
var directory := ""


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func ticks(count: int) -> void:
	for index in count:
		await physics_frame


func variable(value: int) -> PackedByteArray:
	var result := PackedByteArray([value & 127])
	value >>= 7
	while value > 0:
		result.insert(0, (value & 127) | 128)
		value >>= 7
	return result


func event(delta: int, data: Array[int]) -> PackedByteArray:
	var result := variable(delta)
	result.append_array(PackedByteArray(data))
	return result


func integer(value: int, size: int) -> PackedByteArray:
	var result := PackedByteArray()
	for index in range(size - 1, -1, -1):
		result.append((value >> (index * 8)) & 255)
	return result


func write_midi(name: String, tracks: Array[PackedByteArray], division: int = 480) -> String:
	var bytes := "MThd".to_ascii_buffer()
	bytes.append_array(integer(6, 4))
	bytes.append_array(integer(1 if tracks.size() > 1 else 0, 2))
	bytes.append_array(integer(tracks.size(), 2))
	bytes.append_array(integer(division, 2))
	for track in tracks:
		bytes.append_array("MTrk".to_ascii_buffer())
		bytes.append_array(integer(track.size(), 4))
		bytes.append_array(track)
	var path := directory.path_join(name)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	return path


func wait_finished(score: Node) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while score.active and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(not score.active, "the MIDI transport finishes or reports a failure without hanging")


func check_timing(score: Node, expected_count: int) -> void:
	check(impacts.size() == expected_count, "every scheduled MIDI note produces exactly one real impact")
	var maximum := 0.0
	for hit in impacts:
		maximum = maxf(maximum, absf(hit.actual - hit.expected))
		check(absf(hit.actual - hit.expected) <= score.step + 0.0001, "MIDI note %d impacts within one physics step (error %.6f s)" % [hit.note, hit.actual - hit.expected])
	print("MIDI timing: ", impacts.size(), " impacts, maximum error ", maximum, " s; physics step ", score.step)


func wait_hits(count: int) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while impacts.size() < count and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(impacts.size() >= count, "loop playback reaches %d actual impacts" % count)


func wait_ring_end(score: Node) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while score.active and score.ring_end < 0 and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(score.ring_end >= 0, "custom playback waits for the actual mallet ring-out to end")


func test_loops(scene: Node, capture: AudioEffectCapture) -> void:
	scene.get_node("Hail").full_ring_out = true
	var instrument = scene.xylophone
	var controls = scene.cloud_controls
	var score = controls.emitter()
	var completed: Array[float] = []
	var on_finished := func(): completed.append(score.clock)
	score.finished.connect(on_finished)
	scene.xylophone_controls.sound.select(0)
	scene.xylophone_controls.sound.item_selected.emit(0)
	var padded := event(0, [153, 60, 90])
	padded.append_array(event(240, [144, 12, 100]))
	padded.append_array(event(240, [96, 100]))
	padded.append_array(event(233, [108, 110]))
	padded.append_array(event(240, [153, 60, 90]))
	padded.append_array(event(240, [144, 120, 100]))
	padded.append_array(event(9600, [255, 47, 0]))
	var path := write_midi("padded score.mid", [padded])
	check(score.load_file(path).is_empty() and score.duration > 10 and score.skipped_drums == 2 and score.skipped_range == 2, "load padded MIDI with ignored notes before and after the playable phrase")
	controls.midi_custom_silence.button_pressed = true
	controls.midi_before.value = 0.2
	controls.midi_after.value = 0.3
	check(score.custom_silence and is_equal_approx(score.silence_before, 0.2), "custom silence controls update the actual score")
	impacts.clear()
	capture.clear_buffer()
	controls.midi_play.pressed.emit()
	check(is_zero_approx(score.clock) and not scene.xylophone_controls.sound.disabled and not controls.midi_before.editable, "custom timing starts at Play without hidden pre-roll; timing locks but live receiver sound remains editable")
	check(not score.set_playback_options(true, false, 0, 0).is_empty(), "active playback cannot silently change its loop plan")
	await ticks(5)
	check(impacts.is_empty(), "the custom leading interval is silent")
	await wait_hits(2)
	check_timing(score, 2)
	if impacts.size() >= 2:
		check(is_equal_approx(impacts[0].expected, 0.2) and is_equal_approx(impacts[1].expected, 0.2 + 233.0 / 960.0), "MIDI edge rests are replaced while off-grid interior note spacing is preserved")
	check(score.active, "the last impact does not truncate its ringing")
	await wait_ring_end(score)
	capture.clear_buffer()
	await ticks(5)
	var peak := 0.0
	var quiet_frames := capture.get_frames_available()
	check(quiet_frames > 0, "capture actual audio frames during the requested quiet interval")
	for sample in capture.get_buffer(quiet_frames):
		peak = maxf(peak, sample.length())
	check(peak < 0.000001 and score.active and completed.is_empty(), "the requested trailing gap is genuinely quiet and does not complete the piece early")
	await wait_finished(score)
	check(absf(score.clock - score.ring_end - 0.3) <= score.step + 0.0001 and score.clock < score.duration, "custom playback replaces, rather than adds to, the file's trailing rest")
	check(completed.size() == 1 and completed[0] + 0.000001 >= score.ring_end + 0.3, "piece completion is emitted only after the configured quiet gap, ready for a future playlist")

	controls.midi_loop.button_pressed = true
	impacts.clear()
	check(score.play().is_empty(), "custom-silence looping starts")
	await wait_hits(2)
	await wait_ring_end(score)
	var end: float = score.ring_end
	controls.midi_pause.pressed.emit()
	var paused_clock: float = score.clock
	await ticks(12)
	check(score.paused and score.clock == paused_clock and score.ring_end == end, "pause freezes a custom quiet interval")
	controls.midi_pause.pressed.emit()
	await wait_hits(4)
	if impacts.size() >= 4:
		check(is_equal_approx(impacts[2].expected, end + 0.3 + 0.2), "a loop adds exactly the requested ending and beginning silences without another pre-roll")
	check_timing(score, impacts.size())
	score.stop()

	var single := event(0, [144, 108, 110])
	single.append_array(event(0, [255, 47, 0]))
	var single_path := write_midi("zero duration.mid", [single])
	check(score.load_file(single_path).is_empty() and score.set_playback_options(true, true, 0, 0).is_empty(), "zero-silence single-note looping is configurable")
	impacts.clear()
	check(score.play().is_empty(), "zero leading silence needs no artificial flight delay")
	await wait_hits(3)
	check_timing(score, impacts.size())
	if not impacts.is_empty():
		check(is_zero_approx(impacts[0].expected), "the first custom-zero note is scheduled at time zero")
	score.stop()
	var count := impacts.size()
	await ticks(65)
	check(impacts.size() == count and instrument.hail_system.bodies.is_empty(), "Stop cancels future loop iterations")
	check(completed.size() == 1, "loops and manual Stop do not signal a completed piece")
	check(score.set_playback_options(false, true, 0, 0).is_empty(), "configure zero-delay one-shot playback")
	for height in [0.5, 8.0]:
		score.drop_height = height
		check(score.place_above_target().is_empty(), "place the cloud at the chosen emission clearance")
		impacts.clear()
		check(score.play().is_empty(), "custom-zero playback starts at drop height %.1f" % height)
		await wait_finished(score)
		check_timing(score, 1)
	score.drop_height = 4.0
	check(score.place_above_target().is_empty(), "restore normal cloud placement")
	var completed_pieces := completed.size()
	check(not score.set_playback_options(false, true, -0.1, 0).is_empty(), "negative silence durations fail explicitly")
	check(score.set_playback_options(true, false, 0, 0).is_empty() and score.play().contains("duration"), "a zero-duration untrimmed loop is rejected instead of hanging")

	var short := event(0, [144, 108, 100])
	short.append_array(event(192, [103, 110]))
	short.append_array(event(96, [255, 47, 0]))
	check(score.load_file(write_midi("short loop.mid", [short])).is_empty(), "load a loop shorter than hail flight time")
	impacts.clear()
	check(score.play().is_empty(), "an ordinary loop preserves the MIDI timeline")
	await wait_hits(6)
	check_timing(score, impacts.size())
	if impacts.size() >= 6:
		check(is_equal_approx(impacts[2].expected - impacts[0].expected, 0.3) and is_equal_approx(impacts[4].expected - impacts[0].expected, 0.6), "untrimmed loops schedule across boundaries without added pre-roll or timing drift")
	score.stop()
	var dense := PackedByteArray()
	for note in range(21, 109):
		dense.append_array(event(0, [144, note, 100]))
	dense.append_array(event(96, [255, 47, 0]))
	check(score.load_file(write_midi("dense repeats.mid", [dense])).is_empty() and score.play().contains("budget"), "flight-budget checks include overlapping loop iterations")
	check(score.set_playback_options(false, false, 0, 0).is_empty(), "restore ordinary one-shot playback options")
	check(score.load_file(single_path).is_empty() and score.play().is_empty(), "start a score to verify failed impacts do not advance a future playlist")
	await ticks(2)
	if not instrument.hail_system.bodies.is_empty():
		var stone: RigidBody3D = instrument.hail_system.bodies[0]
		stone.global_position = instrument.bars[96 - instrument.FIRST_NOTE].global_position + Vector3(0, instrument.HAIL_RADIUS + 0.12, 0)
		stone.linear_velocity = Vector3.DOWN * 4.0
		stone.set_meta("incoming_speed", 4.0)
	await wait_finished(score)
	await process_frame
	check(score.status.begins_with("Finished") and completed.size() == completed_pieces + 1 and not impacts.is_empty() and impacts.back().note == 96, "a different actual bar is a valid physical outcome and the piece still completes")
	score.finished.disconnect(on_finished)
	scene.get_node("Hail").full_ring_out = false


func tail_sample(late_burst: bool = false, sustained: bool = false) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 8000
	var data := PackedByteArray()
	data.resize(32000)
	for frame in 16000:
		var seconds := float(frame) / stream.mix_rate
		var amplitude := 0.5 if sustained or seconds < 0.08 or (late_burst and seconds >= 0.6 and seconds < 0.65) else 0.001
		data.encode_s16(frame * 2, int(amplitude * sin(TAU * 200.0 * seconds) * 32767.0))
	stream.data = data
	check(AudioTail.prepare(stream).is_empty(), "prepare a deterministic PCM tail fixture")
	return stream


func test_quiet_boundaries(scene: Node) -> void:
	var instrument = scene.xylophone
	var score = scene.cloud_controls.emitter()
	var hail = scene.get_node("Hail")
	var clouds = scene.get_node("Clouds")
	var banks: Dictionary = instrument.samples.banks
	var volume: float = instrument.volume
	var single := event(0, [144, 60, 127])
	single.append_array(event(0, [255, 47, 0]))
	check(score.load_file(write_midi("quiet tail.mid", [single])).is_empty() and score.set_playback_options(false, true, 0, 0).is_empty(), "prepare a real custom-zero MIDI collision")
	var sample := tail_sample()
	var streams: Array[AudioStreamWAV] = [sample]
	# Transpose down an octave to exercise source-time, not wall-time, envelopes.
	instrument.samples.banks = {"xylophone": [{"root": 72, "lovel": 1, "hivel": 127, "streams": streams, "next": 0}]}
	var other_index: int = clouds.create_cloud()
	var other = clouds.emitters[other_index]
	var stone := RigidBody3D.new()
	stone.set_meta("emitter", other)
	stone.set_meta("midi_velocity", 127)
	instrument.play_impact({"stream": tail_sample(false, true)}, instrument.global_position, stone, 9.0, 127)
	var other_voice: AudioStreamPlayer3D = instrument.voices[(instrument.next_voice - 1 + instrument.VOICES) % instrument.VOICES]
	instrument.set_volume(0.0)
	impacts.clear()
	check(score.play().is_empty(), "quiet-tail playback starts even with the instrument muted")
	await wait_hits(1)
	var voice: AudioStreamPlayer3D = instrument.voices[(instrument.next_voice - 1 + instrument.VOICES) % instrument.VOICES]
	check(hail.ringing_peak(score) > db_to_linear(-60.0), "muting the instrument does not make the attack count as quiet")
	var deadline := Time.get_ticks_msec() + 5000
	while score.active and score.quiet_since < 0 and Time.get_ticks_msec() < deadline:
		await physics_frame
	var quiet_start: float = score.quiet_since
	check(quiet_start >= 0 and voice.playing, "detect the quiet part while the pitched sample is still playing")
	score.set_paused(true)
	var paused_clock: float = score.clock
	await ticks(12)
	check(score.clock == paused_clock and score.quiet_since == quiet_start and voice.stream_paused, "cloud pause freezes the quiet hold and sample together")
	score.set_paused(false)
	while score.active and not score.tail_fading and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(score.tail_fading and instrument.fades.has(voice), "the hold starts a fade instead of abruptly stopping the sample")
	score.set_paused(true)
	var fade_remaining: float = instrument.fades[voice].remaining if instrument.fades.has(voice) else -1.0
	await ticks(6)
	check(instrument.fades.has(voice) and instrument.fades[voice].remaining == fade_remaining, "cloud pause also freezes a boundary fade")
	score.set_paused(false)
	await wait_finished(score)
	check(score.clock < 0.8 and score.clock + score.step >= quiet_start + hail.quiet_hold_seconds + hail.TAIL_FADE_SECONDS, "a pitched four-second sample ends after its quiet hold and fade, not its silent tail")
	check(not voice.playing and other_voice.playing, "retiring one cloud leaves the other cloud on the same instrument playing")

	instrument.clear_emitter(other)
	var quiet_voices: Array[AudioStreamPlayer3D] = []
	for index in 2:
		instrument.play_impact({"stream": sample}, instrument.global_position, stone, 9.0, 127)
		var quiet_voice: AudioStreamPlayer3D = instrument.voices[(instrument.next_voice - 1 + instrument.VOICES) % instrument.VOICES]
		quiet_voice.volume_db = -3.0
		quiet_voice.seek(0.4)
		quiet_voices.append(quiet_voice)
	await ticks(3)
	var individual := AudioTail.peak_after(sample, 0.4) * db_to_linear(-3.0)
	check(individual < db_to_linear(-60.0) and hail.ringing_peak(other) > db_to_linear(-60.0), "quiet detection sums simultaneous voice bounds instead of discarding individually quiet voices")
	instrument.fade_emitter(other, hail.TAIL_FADE_SECONDS)
	instrument.next_voice = instrument.voices.find(quiet_voices[0])
	instrument.play_impact({"stream": sample}, instrument.global_position, stone, 9.0, 127)
	var fresh: AudioStreamPlayer3D = instrument.voices[(instrument.next_voice - 1 + instrument.VOICES) % instrument.VOICES]
	var reused_gain: float = fresh.volume_db
	await ticks(6)
	check(not quiet_voices.has(fresh) and fresh.playing and is_equal_approx(fresh.volume_db, reused_gain) and not quiet_voices[0].playing and not quiet_voices[1].playing, "idle-first voice reuse leaves old fades intact without stopping or attenuating the new strike")
	instrument.clear_emitter(other)
	check(instrument.fades.is_empty(), "clearing an emitter cancels its fades")
	stone.free()
	clouds.delete_cloud(other_index)

	for full in [false, true]:
		hail.full_ring_out = full
		hail.quiet_threshold_db = -90.0
		check(score.play().is_empty(), "start the strict-threshold or full-ring-out comparison")
		await wait_finished(score)
		check(score.clock >= 3.9, "a stricter threshold or full-ring-out setting preserves the full pitched decay")
	hail.full_ring_out = false
	hail.quiet_threshold_db = -60.0
	streams = [tail_sample(true)]
	instrument.samples.banks.xylophone[0].streams = streams
	check(score.play().is_empty(), "start a sample containing a quiet gap before a late transient")
	await wait_finished(score)
	check(score.clock >= 1.3 and score.clock < 2.0, "a late transient prevents early completion, but its final quiet tail is still shortened")
	score.stop()
	instrument.samples.banks = banks
	instrument.set_volume(volume)
	check(score.set_playback_options(false, false, 0, 0).is_empty(), "restore ordinary MIDI options after quiet-boundary checks")


func test_instance_tail_overrides(scene: Node) -> void:
	var score = scene.cloud_controls.emitter()
	var hail = scene.get_node("Hail")
	var manager = scene.get_node("Instruments")
	var reference = score.instrument
	var global_threshold: float = hail.quiet_threshold_db
	var global_hold: float = hail.quiet_hold_seconds
	var reference_threshold: float = reference.quiet_threshold_db
	var reference_hold: float = reference.quiet_hold_seconds
	var reference_override: bool = reference.quiet_tail_override
	var result: Dictionary = manager.create_instrument("drum")
	check(not result.has("error"), "create an actual receiver distinct from the cloud reference")
	if result.has("error"):
		return
	var receiver: Node3D = result.instrument
	receiver.build_audio("ShenDrum", 64)
	score.stop()
	hail.quiet_threshold_db = -90.0
	hail.quiet_hold_seconds = 0.8
	reference.quiet_tail_override = true
	reference.quiet_threshold_db = -90.0
	reference.quiet_hold_seconds = 2.0
	receiver.quiet_tail_override = true
	receiver.quiet_threshold_db = -50.0
	receiver.quiet_hold_seconds = 0.1
	var stone := RigidBody3D.new()
	stone.set_meta("emitter", score)
	stone.set_meta("midi_velocity", 127)
	var sample := tail_sample()
	receiver.play_impact({"stream": sample}, receiver.global_position, stone, 9.0, 127)
	var voice: AudioStreamPlayer3D = receiver.voices[0]
	voice.seek(0.3)
	await ticks(3)
	var tail: Dictionary = hail.quiet_tail_state(score)
	check(tail.level < 1.0 and is_equal_approx(tail.hold, 0.1), "only the actual struck instance supplies its threshold and hold, not the unstruck reference")
	score.clock = 10.0
	check(not score._ringing_finished() and score.quiet_since == 10.0, "an instance override permits a quiet hold despite stricter global and reference thresholds")
	score.clock = 10.05
	check(not score._ringing_finished() and not score.tail_fading, "an instance's custom hold is not skipped")
	score.clock = 10.1
	check(not score._ringing_finished() and score.tail_fading and receiver.fades.has(voice), "the instance's shorter hold starts its fade without waiting for the global hold")
	await ticks(6)
	check(score._ringing_finished(), "instance-tail retirement completes after the fade")
	score.stop()
	receiver.play_impact({"stream": sample}, receiver.global_position, stone, 9.0, 127)
	receiver.voices[1].seek(0.3)
	await ticks(3)
	receiver.quiet_tail_override = false
	tail = hail.quiet_tail_state(score)
	check(tail.level > 1.0 and is_equal_approx(tail.hold, 0.8) and not score._ringing_finished() and score.quiet_since < 0, "disabling an override immediately restores global threshold and hold behavior")
	receiver.quiet_tail_override = true
	hail.full_ring_out = true
	check(not score._ringing_finished() and not score.tail_fading, "global full ring-out takes precedence over instance overrides")
	hail.full_ring_out = false
	reference.quiet_threshold_db = -60.0
	reference.play_impact({"stream": sample}, reference.global_position, stone, 9.0, 127)
	var reference_voice: AudioStreamPlayer3D = reference.voices[(reference.next_voice - 1 + reference.VOICES) % reference.VOICES]
	reference_voice.seek(0.3)
	await ticks(3)
	tail = hail.quiet_tail_state(score)
	var expected_level: float = reference.ringing_peak(score) / db_to_linear(-60.0) + receiver.ringing_peak(score) / db_to_linear(-50.0)
	check(is_equal_approx(tail.level, expected_level) and is_equal_approx(tail.hold, 2.0), "mixed receiving instances combine their own thresholds and retain the longest applicable hold")
	score.stop()
	stone.free()
	check(manager.remove_instrument(receiver.instrument_id).is_empty(), "remove the temporary receiving instance")
	reference.quiet_tail_override = reference_override
	reference.quiet_threshold_db = reference_threshold
	reference.quiet_hold_seconds = reference_hold
	hail.quiet_threshold_db = global_threshold
	hail.quiet_hold_seconds = global_hold


func test_vertical_plan(scene: Node) -> void:
	var score = scene.cloud_controls.emitter()
	var cloud: Node3D = score.cloud
	var location := cloud.global_position
	var step := 1.0 / Engine.physics_ticks_per_second
	var first: Dictionary = score.physics.plan(score.launch_map, cloud, step, 9.8, score.launch_origin, false, score.launch_basis)
	scene.get_node("Clouds").move_cloud(0, location + Vector3(4, 0, 3))
	var moved: Dictionary = score.physics.plan(score.launch_map, cloud, step, 9.8, score.launch_origin, false, score.launch_basis)
	check(not first.has("error") and not moved.has("error"), "vertical drop plans allow a horizontally translated cloud")
	if not first.has("error") and not moved.has("error"):
		var at_rest := true
		var follows_cloud := true
		for note in first.paths:
			at_rest = at_rest and first.paths[note].velocity.is_zero_approx() and moved.paths[note].velocity.is_zero_approx()
			follows_cloud = follows_cloud and (moved.paths[note].position - first.paths[note].position).is_equal_approx(Vector3(4, 0, 3))
		check(at_rest, "default hail releases from rest instead of launching sideways toward MIDI notes")
		check(follows_cloud, "moving the cloud translates its release pattern instead of preserving world-space targets")
	scene.get_node("Clouds").move_cloud(0, location)


func test_clouds(scene: Node, capture: AudioEffectCapture) -> void:
	var instrument = scene.xylophone
	var clouds = scene.get_node("Clouds")
	var editor = scene.cloud_controls
	var score = editor.emitter()
	var chosen: Node3D = score.cloud
	var original: Dictionary = clouds.settings_snapshot()[0].duplicate(true)
	editor.keep_cloud_size.button_pressed = true
	editor.place_target.pressed.emit()
	editor.keep_cloud_size.button_pressed = false
	var fitted: Vector3 = chosen.global_position
	for field in ["size", "density", "seed", "light_color", "light_energy", "light_range"]:
		check(clouds.configurations[0][field] == original[field], "placing the actual cloud preserves " + field)
	var plan: Dictionary = score.physics.plan(score.launch_map, chosen, 1.0 / Engine.physics_ticks_per_second, 9.8, score.launch_origin, false, score.launch_basis)
	check(not plan.has("error"), "the cloud placement helper provides safe trajectories to all 88 bars: " + str(plan.get("error", "")))
	if plan.has("error"):
		return
	var chord := PackedByteArray()
	for note in range(21, 109):
		chord.append_array(event(0, [144, note, 100]))
	chord.append_array(event(480, [255, 47, 0]))
	check(score.load_file(write_midi("cloud all 88.mid", [chord])).is_empty(), "load an all-note cloud chord")
	impacts.clear()
	capture.clear_buffer()
	check(score.play().is_empty(), "the cloud can choreograph an 88-note chord")
	check(not editor.create_button.disabled and not editor.position_inputs[0].editable and editor.midi_target.disabled, "the playing cloud's geometry locks without preventing new performers")
	await ticks(1)
	for stone in instrument.hail_system.bodies:
		var local: Vector3 = chosen.to_local(stone.global_position)
		var size: Vector3 = chosen.get_node("Volume").mesh.size
		check(absf(local.x) <= size.x * 0.5 and absf(local.z) <= size.z * 0.5 and absf(local.y) <= size.y * 0.5, "MIDI hail starts inside its cloud's volume")
	await ticks(3)
	var before: Array = clouds.settings_snapshot()
	editor._place()
	editor._delete()
	check(clouds.settings_snapshot() == before and not instrument.hail_system.bodies.is_empty(), "disabled cloud editor actions do not move or remove an active emitter")
	var first_position: Vector3 = instrument.hail_system.bodies[0].global_position
	score.set_paused(true)
	await ticks(10)
	check(instrument.hail_system.bodies[0].global_position.is_equal_approx(first_position), "cloud-launched ballistic hail freezes on score pause")
	score.set_paused(false)
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		instrument.focus_camera(-1, chosen)
		await ticks(35)
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("cloud-hail-in-flight.png")) == OK, "capture real airborne cloud hail")
	await wait_finished(score)
	check_timing(score, 88)
	var pitches := {}
	for hit in impacts:
		pitches[hit.note] = true
	check(pitches.size() == 88, "every natural and accidental receives its own physical impact")
	var sounding := false
	for frame in capture.get_buffer(capture.get_frames_available()):
		sounding = sounding or frame.length() > 0.001
	check(sounding and not editor.create_button.disabled, "cloud collisions produce mixed sampled sound and release the editor after completion")
	editor.midi_aimed.button_pressed = true
	check(score.aimed_trajectories, "the previous world-targeted behavior requires explicit opt-in")

	var sequence := event(0, [144, 97, 100])
	sequence.append_array(event(233, [96, 110]))
	sequence.append_array(event(240, [108, 100]))
	sequence.append_array(event(480, [255, 47, 0]))
	check(score.load_file(write_midi("cloud off grid.mid", [sequence])).is_empty(), "load an off-grid cloud score")
	var old_flight: float = score.flight_time
	clouds.move_cloud(0, chosen.global_position + Vector3.UP * 7.0 + instrument.global_basis.x * 3.0)
	var dense_cloud := PackedByteArray()
	for group in 3:
		for note in range(21, 109):
			dense_cloud.append_array(event(672 if group > 0 and note == 21 else 0, [144, note, 100]))
	dense_cloud.append_array(event(480, [255, 47, 0]))
	check(score.load_file(write_midi("cloud density.mid", [dense_cloud])).is_empty() and score.play().contains("budget") and not score.active, "cloud altitude is included in density preflight rather than overrunning the body budget later")
	check(score.load_file(write_midi("cloud off grid.mid", [sequence])).is_empty(), "restore the cloud timing phrase after a density rejection")
	for before_seconds in [0.0, 0.2, 2.0]:
		check(score.set_playback_options(false, true, before_seconds, 0).is_empty(), "configure custom cloud lead-in")
		impacts.clear()
		check(score.play().is_empty() and score.flight_time > old_flight, "actual cloud altitude, not the disabled Drop height, determines flight time")
		await wait_finished(score)
		check_timing(score, 3)
		if not impacts.is_empty():
			check(is_equal_approx(impacts[0].expected, before_seconds), "cloud hail preserves the explicit first-note delay")
	check(score.set_playback_options(true, true, 0.2, 0.1).is_empty(), "configure a cloud MIDI loop")
	impacts.clear()
	check(score.play().is_empty(), "cloud custom-silence loops start")
	await wait_hits(6)
	check_timing(score, impacts.size())
	score.stop()
	check(score.set_playback_options(false, false, 0, 0).is_empty() and score.play().is_empty(), "restart before a direct cloud geometry edit")
	clouds.move_cloud(0, chosen.global_position + Vector3.UP)
	check(not score.active and instrument.hail_system.bodies.is_empty() and score.status.contains("geometry changed"), "programmatic source motion stops safely instead of drifting impacts")
	check(score.play().is_empty(), "cloud playback restarts after repositioning")
	clouds.configurations[0].light_energy = 4.0
	clouds.update_cloud(0)
	check(score.active, "lighting-only changes do not invalidate ballistic trajectories")
	score.stop()

	if not args.is_empty():
		instrument.focus_camera(-1, chosen)
		editor.dialog.hide()
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("cloud-instrument.png")) == OK, "capture the actual cloud and instrument together")
		editor.pressed.emit()
		editor.tabs.current_tab = 1
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("cloud-instrument-controls.png")) == OK, "capture cloud source controls")
		editor.dialog.hide()
		await process_frame

	var location: Vector3 = chosen.global_position
	clouds.move_cloud(0, fitted - instrument.global_basis.z * 10.0)
	var altered: Dictionary = score.physics.plan({98: score.launch_map[98]}, chosen, 1.0 / Engine.physics_ticks_per_second, 9.8, score.launch_origin, true, score.launch_basis)
	check(not altered.has("error"), "moderately displaced aimed paths remain physically valid: " + str(altered.get("error", "")))
	clouds.move_cloud(0, Vector3(location.x, instrument.global_position.y, location.z))
	check(not score.play().is_empty() and not score.active, "a cloud below the strike region fails before launching hail")
	clouds.move_cloud(0, location + Vector3(1000, 0, 0))
	check(score.play().contains("sideways") and not score.active, "an excessively distant cloud gives a safe aiming error")
	clouds.move_cloud(0, location + Vector3.UP * 1000)
	check(score.play().contains("6 seconds") and not score.active, "cloud flight cannot exceed the physical stone lifetime")
	clouds.move_cloud(0, location)
	editor.midi_aimed.button_pressed = false


func has_audio(capture: AudioEffectCapture) -> bool:
	for frame in capture.get_buffer(capture.get_frames_available()):
		if frame.length() > 0.00001:
			return true
	return false


func test_cloud_translation(scene: Node) -> void:
	var score = scene.cloud_controls.emitter()
	var clouds = scene.get_node("Clouds")
	var hail = scene.get_node("Hail")
	var single := event(0, [144, 60, 100])
	single.append_array(event(480, [255, 47, 0]))
	check(score.load_file(write_midi("vertical C4.mid", [single])).is_empty() and score.set_playback_options(false, false, 0, 0).is_empty() and score.place_above_target().is_empty(), "prepare a calibrated gravity-only C4 drop")
	var location: Vector3 = score.cloud.global_position
	var shift: Vector3 = score.launch_map[62] - score.launch_map[60]
	clouds.move_cloud(0, location + shift)
	impacts.clear()
	check(score.play().is_empty() and not score.aimed_trajectories, "moving the default cloud does not enable aiming")
	await ticks(3)
	var stone: RigidBody3D = hail.bodies[0]
	var released := stone.global_position
	await ticks(8)
	check(is_zero_approx(stone.linear_velocity.x) and is_zero_approx(stone.linear_velocity.z) and is_equal_approx(stone.global_position.x, released.x) and is_equal_approx(stone.global_position.z, released.z) and stone.global_position.y < released.y, "airborne default hail falls vertically under gravity without bending toward C4")
	check(not score.set_aimed_trajectories(true).is_empty() and not score.aimed_trajectories, "trajectory mode cannot silently change during a performance")
	await wait_finished(score)
	check(impacts.size() == 1 and impacts[0].note == 62, "shifting the cloud over D4 changes the actual sound instead of reproducing C4")

	clouds.move_cloud(0, location + Vector3(80, 0, 0))
	impacts.clear()
	check(score.play().is_empty(), "a cloud far from the instrument can still drop hail without a sideways-speed aiming error")
	await wait_finished(score)
	check(impacts.size() == 1 and impacts[0].note == -1, "moving the cloud away produces a real water splash, not the same MIDI pitch")

	clouds.move_cloud(0, location + Vector3(4, 0, 0))
	scene.cloud_controls.midi_aimed.button_pressed = true
	impacts.clear()
	check(score.play().is_empty(), "explicitly aimed playback remains available")
	await wait_finished(score)
	check(impacts.size() == 1 and impacts[0].note == 60, "the optional aimed mode can preserve the original C4 despite moving its cloud")
	scene.cloud_controls.midi_aimed.button_pressed = false

	var high := event(0, [144, 108, 100])
	high.append_array(event(480, [255, 47, 0]))
	check(score.load_file(write_midi("high vertical C8.mid", [high])).is_empty(), "load a high-altitude vertical timing check")
	score.drop_height = 40.0
	check(score.place_above_target().is_empty(), "place a high cloud without adding launch velocity")
	for before in [0.0, 0.2]:
		impacts.clear()
		check(score.set_playback_options(false, true, before, 0).is_empty() and score.play().is_empty(), "short custom lead-ins can advance a high vertical fall without spawning below its contact")
		await wait_finished(score)
		check_timing(score, 1)
	score.drop_height = 4.0
	check(score.place_above_target().is_empty() and score.set_playback_options(false, false, 0, 0).is_empty(), "restore ordinary vertical cloud placement")


func test_physical_receivers(scene: Node) -> void:
	var auto_adjust: bool = scene.general_settings.values.auto_adjust_instrument_clouds
	scene.general_settings.values.auto_adjust_instrument_clouds = false
	var instrument = scene.xylophone
	var hail = scene.get_node("Hail")
	var pad = scene.get_node("Drum")
	var score = scene.cloud_controls.emitter()
	var original: Transform3D = instrument.global_transform
	var single := event(0, [144, 60, 100])
	single.append_array(event(480, [255, 47, 0]))
	check(score.load_file(write_midi("physical C4.mid", [single])).is_empty() and score.set_playback_options(false, false, 0, 0).is_empty() and score.place_above_target().is_empty(), "calibrate a stationary reference for a physical C4 performance")
	var map: Dictionary = score.launch_map.duplicate()
	impacts.clear()
	check(score.play().is_empty(), "start the unchanged launch map")
	await ticks(4)
	var stone: RigidBody3D = hail.bodies[0]
	var location := stone.global_position
	var velocity := stone.linear_velocity
	var displacement: float = instrument.bars[60 - 21].position.x - instrument.bars[62 - 21].position.x
	instrument.move_receiver(original.origin + original.basis.x * displacement)
	check(stone.get_parent() == hail and stone.global_position.is_equal_approx(location) and stone.linear_velocity.is_equal_approx(velocity) and score.active and score.launch_map == map, "moving the receiver leaves world-owned airborne hail and the calibrated map untouched")
	await wait_finished(score)
	check(impacts.size() == 1 and impacts[0].note == 62 and score.status.begins_with("Finished"), "physically shifting D4 under the C4 trajectory sounds D4 without a MIDI pitch remap")
	instrument.global_transform = original

	pad.build_audio("ShenDrum", 64)
	var drum_bus := AudioServer.get_bus_index(pad.audio_bus)
	var drum_capture := AudioEffectCapture.new()
	drum_capture.buffer_length = 2.0
	AudioServer.add_bus_effect(drum_bus, drum_capture)
	impacts.clear()
	check(score.play().is_empty(), "launch another C4 stone before replacing the receiver")
	await ticks(4)
	stone = hail.bodies[0]
	pad.global_transform = instrument.global_transform
	check(instrument.set_enabled(false).is_empty() and pad.set_enabled(true).is_empty() and score.active and hail.bodies.has(stone), "independently enabling a drum below airborne hail keeps the active transport and existing stone")
	await wait_finished(score)
	check(impacts.size() == 1 and impacts[0].note == 35 and pad.sample != null and not pad.voices.is_empty() and pad.voices[(pad.next_voice - 1 + pad.voices.size()) % pad.voices.size()].stream == pad.sample, "the actual drum collider, not the scheduled C4 note, selects synthesized drum audio")
	check(has_audio(drum_capture), "a real drum collision produces non-silent audio on its receiver bus")
	AudioServer.remove_bus_effect(drum_bus, 1)
	check(pad.set_enabled(false).is_empty() and instrument.set_enabled(true).is_empty(), "restore bars without recalibrating the cloud")
	instrument.global_transform = original

	var splashes: Array[Vector2] = []
	var contacts: Array[Vector3] = []
	var water = scene.get_node("WaterReceiver")
	water.build_audio("ShenSplash", 32)
	var water_bus := AudioServer.get_bus_index(water.audio_bus)
	var water_capture := AudioEffectCapture.new()
	water_capture.buffer_length = 2.0
	AudioServer.add_bus_effect(water_bus, water_capture)
	scene.ripple_controls.enabled.button_pressed = false
	var on_ripple := func(kind, position, _strength, _radius):
		if kind == "splash":
			splashes.append(position)
	var on_contact := func(body, receiver, _note):
		if receiver == scene.get_node("WaterReceiver"):
			contacts.append(body.global_position)
	scene.get_node("Ripples").event_occurred.connect(on_ripple)
	hail.collided.connect(on_contact)
	impacts.clear()
	check(score.set_playback_options(false, true, 0.4, 0.2).is_empty() and score.play().is_empty(), "launch a physical water experiment with custom silence")
	await ticks(3)
	var count: int = hail.bodies.size()
	check(instrument.set_enabled(false).is_empty() and score.active and hail.bodies.size() == count and splashes.is_empty(), "removing bars does not synthesize a splash or clear hail before contact")
	await wait_finished(score)
	check(impacts.size() == 1 and impacts[0].note == -1 and impacts[0].actual > impacts[0].expected and splashes.size() == 1 and contacts.size() == 1, "an unobstructed stone reaches real water collision later than its original bar time")
	if not contacts.is_empty() and not splashes.is_empty():
		check(splashes[0].distance_to(Vector2(contacts[0].x, contacts[0].z)) < 0.01, "the ripple is created at the actual water contact, not at a scheduled note position")
	check(water.sample != null and not water.voices.is_empty() and scene.get_node("Ripples").enabled and score.ring_end >= 0 and score.clock >= score.ring_end + 0.2 - score.step, "water collision produces splash audio and enables ripples; custom ending waits for its own splash tail")
	check(water.sample.resource_path == "res://water_samples/stone-water-02-soft.wav" and not water.sample.stereo and water.sample.mix_rate == 48000, "physical water impacts use the imported mono stone-in-water recording")
	var splash_peak: float = linear_to_db(AudioTail.peak_after(water.sample, 0.0))
	check(absf(splash_peak + 18.0) < 0.1 and water.sample.get_length() > 1.95 and water.sample.get_length() < 2.04, "the imported splash retains its natural tail and quiet -18 dBFS peak instead of being normalized back up")
	check(has_audio(water_capture), "a real water collision produces non-silent splash audio")
	AudioServer.remove_bus_effect(water_bus, 1)
	await RenderingServer.frame_post_draw
	var simulation = scene.get_node("Ripples").simulation
	var device := RenderingServer.get_rendering_device()
	var peak := 0.0
	for layer in simulation.tiles.values():
		var field := device.texture_get_data(simulation.textures[simulation.current].rid, layer)
		for index in range(0, field.size(), 8):
			peak = maxf(peak, absf(field.decode_float(index)))
	check(peak > 0.000001, "the physical water contact measurably changes the GPU ripple height field")
	impacts.clear()
	check(score.launch_map == map and score.play().is_empty(), "a calibrated cloud can play again with its reference receiver disabled")
	await ticks(3)
	hail.bodies[0].set_meta("age", hail.LIFETIME)
	await wait_finished(score)
	check(impacts.is_empty() and score.missed == 1 and score.status.begins_with("Finished"), "an expired physical stone resolves the performance without a fabricated note")
	impacts.clear()
	check(score.set_target("water").is_empty() and score.place_above_target().is_empty() and score.launch_map.size() == 128 and score.play().is_empty(), "a cloud can calibrate and perform directly over water without any enabled mallet instrument")
	await wait_finished(score)
	check(impacts.size() == 1 and impacts[0].note == -1, "the water-reference performance still sounds only its real splash")
	scene.get_node("Ripples").event_occurred.disconnect(on_ripple)
	hail.collided.disconnect(on_contact)
	check(instrument.set_enabled(true).is_empty(), "restore the mallet receiver after the physical experiments")
	instrument.global_transform = original
	check(score.set_target("xylophone").is_empty() and score.place_above_target().is_empty() and score.set_playback_options(false, false, 0, 0).is_empty(), "restore the mallet reference and ordinary timing after physical receiver tests")
	scene.general_settings.values.auto_adjust_instrument_clouds = auto_adjust


func test_water_mix(scene: Node) -> void:
	var hail = scene.get_node("Hail")
	var water = scene.get_node("WaterReceiver")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var pose := camera.global_transform
	var previous_volume: float = water.volume
	water.set_volume(1.0)
	hail.clear()
	camera.global_position = Vector3(70, water.global_position.y + 8, 40)
	camera.look_at(Vector3(70, water.global_position.y, 30))
	var bus := AudioServer.get_bus_index(water.audio_bus)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 6.0
	AudioServer.add_bus_effect(bus, capture)
	var contacts: Array = []
	var on_contact := func(_stone, receiver, _note):
		if receiver == water:
			contacts.append(receiver)
	hail.collided.connect(on_contact)
	var locations: Array[Vector3] = []
	for index in 32:
		locations.append(Vector3(70 + (index % 8 - 3.5) * 0.8, water.global_position.y + 4, 30 + (index / 8 - 1.5) * 0.8))
	check(hail.drop(locations).is_empty(), "drop a full splash-voice bank onto real water")
	await ticks(210)
	var peak := 0.0
	for frame in capture.get_buffer(capture.get_frames_available()):
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	check(contacts.size() == 32, "all overlapping stones produce actual water contacts")
	check(peak > 0.0001 and peak < 0.95 and capture.get_discarded_frames() == 0, "32 overlapping boosted splashes at maximum volume remain audible without clipping the water bus")
	print("32-splash post-limiter peak: %.2f dBFS" % linear_to_db(peak))
	hail.collided.disconnect(on_contact)
	AudioServer.remove_bus_effect(bus, 1)
	hail.clear()
	water.set_volume(previous_volume)
	camera.global_transform = pose


func test_concurrent_clouds(scene: Node) -> void:
	var clouds = scene.get_node("Clouds")
	var editor = scene.cloud_controls
	var instrument = scene.xylophone
	var first = editor.emitter()
	var phrase := event(0, [144, 96, 32])
	phrase.append_array(event(480, [108, 110]))
	phrase.append_array(event(480, [255, 47, 0]))
	var path := write_midi("independent performers.mid", [phrase])
	check(first.load_file(path).is_empty() and first.set_playback_options(true, false, 0, 0).is_empty(), "configure the first cloud's independent loop")
	first.ignore_velocity = false
	editor._create()
	var second = editor.emitter()
	second.ignore_velocity = true
	check(second.load_file(path).is_empty() and second.place_above_target().is_empty() and second.set_playback_options(true, false, 0, 0).is_empty(), "configure a second cloud targeting the same instrument")
	var first_hits: Array[float] = []
	var second_hits: Array[float] = []
	first.impact.connect(func(_expected, actual, _note, _velocity): first_hits.append(actual))
	second.impact.connect(func(_expected, actual, _note, _velocity): second_hits.append(actual))
	editor._select(0)
	editor.midi_play.pressed.emit()
	editor._select(1)
	var crowded := PackedByteArray()
	for index in 191:
		crowded.append_array(event(0, [144, 96, 100]))
	crowded.append_array(event(4800, [255, 47, 0]))
	check(second.load_file(write_midi("shared budget.mid", [crowded])).is_empty() and second.play().contains("shared") and first.active and not second.active, "preflight reserves the shared body budget across concurrent clouds without stopping the first")
	check(second.load_file(path).is_empty(), "restore the second cloud's ordinary phrase")
	editor.midi_play.pressed.emit()
	check(first.active and second.active, "starting another cloud does not stop the first")
	var manual_burst: Array[int] = []
	for index in 191:
		manual_burst.append(0)
	check(instrument.drop(manual_burst).contains("limit") and first.active and second.active, "manual drops respect active clouds' reserved body budget instead of disrupting their future notes")
	await ticks(8)
	var first_stone: RigidBody3D
	var second_stone: RigidBody3D
	for stone in instrument.hail_system.bodies:
		if clouds.MidiHail.owner_of(stone) == first:
			first_stone = stone
		elif clouds.MidiHail.owner_of(stone) == second:
			second_stone = stone
	check(is_instance_valid(first_stone) and is_instance_valid(second_stone), "concurrent clouds own separate real hail bodies")
	if not is_instance_valid(first_stone) or not is_instance_valid(second_stone):
		clouds.stop_all()
		return
	first.set_paused(true)
	check(not instrument.paused and not second_stone.freeze, "per-cloud pause does not globally pause the instrument")
	var position := first_stone.global_position
	var second_clock: float = second.clock
	var age: float = first_stone.get_meta("age")
	await ticks(100)
	check(first_stone.freeze and first_stone.global_position.is_equal_approx(position) and first_stone.get_meta("age") == age and second.clock > second_clock and not second_hits.is_empty() and first_hits.is_empty(), "pausing one cloud freezes only its clock, hail and lifetime while another continues to sound")
	first.set_paused(false)
	await ticks(125)
	check(not first_hits.is_empty() and second_hits.size() >= 3, "both clouds deliver real impacts independently after resuming: first=%s (%s), second=%s (%s)" % [first_hits, first.status, second_hits, second.status])
	first.stop()
	var before := second_hits.size()
	check(second.active, "stopping one cloud leaves the other playing")
	for stone in instrument.hail_system.bodies:
		check(clouds.MidiHail.owner_of(stone) != first, "stop clears only the stopped cloud's hail")
	await ticks(65)
	check(second_hits.size() > before, "the other cloud keeps sounding after the first stops")
	var one := event(0, [144, 108, 100])
	one.append_array(event(0, [255, 47, 0]))
	check(first.load_file(write_midi("isolated ringout.mid", [one])).is_empty() and first.set_playback_options(false, true, 0, 0.2).is_empty() and first.play().is_empty(), "start a short custom piece beside a continuously sounding cloud")
	await wait_finished(first)
	check(first.status.begins_with("Finished") and second.active, "one cloud's ring-out and ending gap finish without waiting for another cloud's voices")
	clouds.delete_cloud(0)
	check(clouds.emitters[0] == second and second.active, "deleting an earlier cloud preserves the remaining performer's identity and playback")
	editor._select(0)
	var saved: Dictionary = second.settings_snapshot()
	second.stop()
	check(second.settings_snapshot() == saved and second.ignore_velocity, "stopping preserves each cloud's independent MIDI options")
	check(second.set_playback_options(false, true, 0, 0.2).is_empty() and second.play().is_empty(), "custom ending can run on a remaining cloud")
	await wait_finished(second)
	check(second.status.begins_with("Finished") and second.clock >= second.ring_end + 0.2 - second.step, "custom ring-out belongs to the cloud rather than the whole instrument")
	check(second.set_target("").is_empty() and second.play().contains("reference instrument") and second.set_target("xylophone").is_empty(), "an uncalibrated decorative cloud needs a launch-map reference")
	check(second.set_playback_options(true, false, 0, 0).is_empty() and second.play().is_empty(), "restart before deleting an active emitter")
	clouds.delete_cloud(0)
	check(instrument.hail_system.bodies.is_empty() and clouds.emitters.is_empty(), "deleting an active cloud removes its transport, stones and voices")
	await process_frame


func _run() -> void:
	directory = ProjectSettings.globalize_path("user://external MIDI scores %d" % Time.get_ticks_usec())
	check(DirAccess.make_dir_recursive_absolute(directory) == OK, "create a score folder outside the generated project")
	var conductor := event(0, [255, 81, 3, 7, 161, 32])
	conductor.append_array(event(480, [255, 81, 3, 15, 66, 64]))
	conductor.append_array(event(960, [255, 47, 0]))
	var track := event(0, [144, 21, 24])
	for data in [[60, 40], [61, 90]]:
		track.append_array(event(0, [int(data[0]), int(data[1])]))
	track.append_array(event(233, [60, 110]))
	track.append_array(event(247, [108, 127]))
	track.append_array(event(241, [65, 64]))
	track.append_array(event(239, [67, 100]))
	track.append_array(event(0, [0, 100]))
	track.append_array(event(0, [127, 100]))
	track.append_array(event(0, [60, 0]))
	track.append_array(event(0, [153, 36, 127]))
	track.append_array(event(480, [255, 47, 0]))
	var path := write_midi("tempo changes and chords.midi", [conductor, track])
	var parser = load("res://midi_file.gd").new()
	var parsed: Dictionary = parser.load_file(path)
	check(not parsed.has("error") and parsed.notes.size() == 10 and is_equal_approx(parsed.duration, 2.5), "format 1 tempo maps, running status, note-off and trailing rests parse")
	var lengths := event(0, [144, 60, 100])
	lengths.append_array(event(480, [144, 61, 100]))
	lengths.append_array(event(240, [128, 60, 0]))
	lengths.append_array(event(240, [144, 61, 0]))
	lengths.append_array(event(0, [144, 62, 100]))
	lengths.append_array(event(0, [144, 62, 0]))
	lengths.append_array(event(0, [144, 63, 100]))
	lengths.append_array(event(0, [255, 47, 0]))
	var length_path := write_midi("key lengths across tempo.mid", [conductor, lengths])
	var timed: Dictionary = parser.load_file(length_path)
	check(not timed.has("error") and timed.notes.size() == 4
		and is_equal_approx(timed.notes[0].key_duration, 1.0)
		and is_equal_approx(timed.notes[1].key_duration, 1.0)
		and is_zero_approx(timed.notes[2].key_duration)
		and not timed.notes[3].has("key_duration"),
		"key lengths follow tempo changes and zero-velocity note-off, including zero and missing lengths")
	var repeated_track := event(0, [144, 60, 100])
	repeated_track.append_array(event(120, [144, 60, 100]))
	repeated_track.append_array(event(120, [128, 60, 0]))
	repeated_track.append_array(event(120, [128, 60, 0]))
	repeated_track.append_array(event(0, [255, 47, 0]))
	var repeated_path := write_midi("overlapping key lengths.mid", [repeated_track])
	var repeated_notes: Dictionary = parser.load_file(repeated_path)
	check(not repeated_notes.has("error") and repeated_notes.notes.size() == 2
		and is_equal_approx(repeated_notes.notes[0].key_duration, 0.25)
		and is_equal_approx(repeated_notes.notes[1].key_duration, 0.25),
		"overlapping same-pitch notes retain separate key lengths")
	var smpte := event(0, [255, 81, 3, 15, 66, 64])
	smpte.append_array(event(0, [144, 60, 100]))
	smpte.append_array(event(1000, [64, 100]))
	smpte.append_array(event(1000, [255, 47, 0]))
	smpte.append_array(PackedByteArray([0, 0, 0, 0]))
	var smpte_path := write_midi("SMPTE.mid", [smpte], 0xe728)
	parsed = parser.load_file(smpte_path)
	check(not parsed.has("error") and is_equal_approx(parsed.notes[1].time, 1.0) and is_equal_approx(parsed.duration, 2.0), "SMPTE timing ignores tempo changes and end-of-track padding")
	var drop_frame := write_midi("drop frame.mid", [smpte], 0xe328)
	parsed = parser.load_file(drop_frame)
	check(not parsed.has("error") and is_equal_approx(parsed.notes[1].time, 1000.0 / ((30000.0 / 1001.0) * 40.0)), "29.97 drop-frame SMPTE timing is supported")
	var malformed := write_midi("bad tempo.mid", [event(0, [255, 81, 2, 1, 2])])
	check(parser.load_file(malformed).has("error"), "malformed tempo metadata is rejected explicitly")

	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var instrument = scene.xylophone
	var mallet = scene.xylophone_controls
	var controls = scene.cloud_controls
	controls._create()
	var score = controls.emitter()
	scene._load_audio(path)
	check(scene.audio_path.is_empty() and scene.music.stream == null, "the score fixture has no matching WAV")
	controls.pressed.emit()
	# Flatpak forces a portal dialog even with use_native_dialog=false.
	var native_picker: bool = DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE) and (controls.midi_dialog.use_native_dialog or OS.is_sandboxed())
	if not native_picker:
		controls.midi_choose.pressed.emit()
		await process_frame
		check(controls.midi_dialog.visible, "the Choose MIDI button opens the file picker")
	check(controls.midi_dialog.access == FileDialog.ACCESS_FILESYSTEM and controls.midi_dialog.root_subfolder.is_empty(), "the MIDI chooser can browse arbitrary local files, not just project assets")
	controls.midi_dialog.current_path = path
	controls.midi_dialog.confirmed.emit()
	controls.midi_dialog.hide()
	check(score.path == path and score.notes.size() == 7 and score.skipped_drums == 1 and score.skipped_range == 2, "external .midi selection reports filtered percussion and out-of-range notes")
	check(not mallet.enabled.button_pressed and controls.midi_play.disabled, "loading a score does not secretly enable the instrument")
	mallet.enabled.button_pressed = true
	check(score.place_above_target().is_empty(), "place the MIDI performer above its enabled target")
	mallet.sound.select(1)
	mallet.sound.item_selected.emit(1)
	instrument.focus_camera(60 - 21)
	controls.dialog.hide()
	scene.get_node("Controls/Panel").hide()
	score.impact.connect(func(expected, actual, note, velocity): impacts.append({"expected": expected, "actual": actual, "note": note, "velocity": velocity}))
	test_vertical_plan(scene)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 8.0
	var bus := AudioServer.get_bus_index(instrument.audio_bus)
	AudioServer.add_bus_effect(bus, capture)
	controls.midi_play.pressed.emit()
	check(score.active and score.clock < 0 and not scene.music.playing, "MIDI starts with lookahead pre-roll and needs no matching WAV")
	check(not score.set_percussion(true).is_empty() and not score.include_percussion, "playback cannot silently change its note filter mid-score")
	check(not mallet.drop_button.disabled and mallet.height.editable and not controls.drop_height.editable, "manual instrument controls stay available while the cloud locks its own trajectory settings")
	await ticks(5)
	check(not instrument.hail_system.bodies.is_empty() and instrument.hail_system.bodies[0] is RigidBody3D, "MIDI notes launch real gravity-driven rigid bodies")
	var deadline := Time.get_ticks_msec() + 5000
	while score.active and score.clock < -score.step * 3 and Time.get_ticks_msec() < deadline:
		await physics_frame
	var early := capture.get_buffer(capture.get_frames_available())
	var early_peak := 0.0
	for sample in early:
		early_peak = maxf(early_peak, maxf(absf(sample.x), absf(sample.y)))
	check(impacts.is_empty() and early_peak < 0.000001, "pre-roll does not pre-trigger mallet audio")
	await wait_finished(score)
	check_timing(score, 7)
	check(score.status.begins_with("Finished"), "the score finishes after its trailing rest")
	var expected := {21: 24, 61: 90, 108: 127, 65: 64, 67: 100}
	var repeated := 0
	for hit in impacts:
		if hit.note == 60:
			repeated += 1
			check(hit.velocity == (40 if hit.expected < 0.1 else 110), "repeated same-bar notes retain their separate MIDI velocities")
		else:
			check(expected.get(hit.note) == hit.velocity, "MIDI velocity reaches the physical impact's sampler")
	check(repeated == 2, "same-bar repeated notes are not lost")
	var audio := capture.get_buffer(capture.get_frames_available())
	var sounding := false
	for sample in audio:
		if sample.length() > 0.001:
			sounding = true
			break
	check(sounding, "physical MIDI impacts produce actual mixed sampled audio")

	impacts.clear()
	controls.midi_play.pressed.emit()
	await ticks(8)
	controls.midi_pause.pressed.emit()
	var stopped_clock: float = score.clock
	var position: Vector3 = instrument.hail_system.bodies[0].global_position
	await ticks(20)
	check(score.paused and not instrument.paused and score.clock == stopped_clock and instrument.hail_system.bodies[0].global_position.is_equal_approx(position), "cloud pause freezes its transport and hail without pausing the instrument")
	scene.preview_pause.pressed.emit()
	await ticks(3)
	scene.preview_pause.pressed.emit()
	check(score.paused and not instrument.paused and instrument.hail_system.bodies[0].global_position.is_equal_approx(position), "preview resume does not override an independently paused MIDI score")
	controls.midi_pause.pressed.emit()
	await wait_finished(score)
	check_timing(score, 7)

	var single := event(0, [144, 61, 100])
	single.append_array(event(480, [255, 47, 0]))
	var single_path := write_midi("single.mid", [single])
	check(score.load_file(single_path).is_empty(), "another arbitrary score can be loaded after playback")
	for height in [0.5, 8.0]:
		score.drop_height = height
		check(score.place_above_target().is_empty(), "place the cloud at the chosen emission clearance")
		impacts.clear()
		check(score.play().is_empty(), "score starts at drop height %.1f" % height)
		await wait_finished(score)
		check_timing(score, 1)
	score.drop_height = 4.0
	check(score.place_above_target().is_empty(), "restore normal cloud placement")
	impacts.clear()
	check(score.play().is_empty(), "score restarts")
	await ticks(5)
	mallet.clear_button.pressed.emit()
	check(not score.active and instrument.hail_system.bodies.is_empty(), "Clear hail stops future MIDI launches and all ringing")
	await ticks(70)
	check(impacts.is_empty(), "stopped MIDI produces no delayed notes")
	check(score.play().is_empty(), "score restarts after stop")
	await ticks(3)
	scene._stop()
	check(not score.active and instrument.hail_system.bodies.is_empty(), "the main Stop control also stops MIDI hail")
	scene._load_audio(ProjectSettings.globalize_path("res://demo.wav"))
	check(score.play().is_empty(), "MIDI can restart while a WAV is selected but not playing")
	scene._play()
	check(not score.active and scene.music.playing, "the main WAV Play control takes over rather than playing two scores at once")
	scene._stop()
	check(score.play().is_empty(), "score restarts before disabling")
	await ticks(3)
	mallet.enabled.button_pressed = false
	check(score.active and not instrument.hail_system.bodies.is_empty(), "disabling a receiver preserves the MIDI transport and airborne hail")
	await wait_finished(score)
	check(score.status.begins_with("Finished"), "the physical performance completes even with the instrument removed")
	mallet.enabled.button_pressed = true

	impacts.clear()
	check(score.play().is_empty(), "score starts before a physical miss")
	await ticks(3)
	instrument.hail_system.bodies[0].global_position.x += 100
	await wait_finished(score)
	check(impacts.size() == 1 and impacts[0].note == -1 and score.status.begins_with("Finished"), "a missed instrument falls into the water rather than synthesizing the requested MIDI note")
	await test_loops(scene, capture)
	await test_quiet_boundaries(scene)
	await test_instance_tail_overrides(scene)
	await test_clouds(scene, capture)
	var dense := PackedByteArray()
	for index in instrument.HailSystem.MAX_HAIL + 1:
		dense.append_array(event(0, [144, 60, 100]))
	dense.append_array(event(480, [255, 47, 0]))
	var dense_path := write_midi("too dense.mid", [dense])
	check(score.load_file(dense_path).is_empty() and score.play().contains("budget") and not score.active, "scores beyond the live-body budget are rejected before playback, never silently truncated")
	check(score.load_file(path).is_empty(), "normal score remains loadable after a density error")
	controls.midi_drums.button_pressed = true
	check(score.notes.size() == 8 and score.skipped_drums == 0, "the percussion option includes channel 10 explicitly")
	controls._load_midi(directory.path_join("missing.mid"))
	check(score.path.is_empty() and controls.midi_play.disabled and scene.status.text.contains("not found"), "invalid selection clears the old score and displays an actionable error")
	await test_cloud_translation(scene)
	await test_physical_receivers(scene)
	await test_water_mix(scene)
	await test_concurrent_clouds(scene)
	AudioServer.remove_bus_effect(bus, 1)
	scene.queue_free()
	await process_frame
	for filename in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(filename))
	DirAccess.remove_absolute(directory)
	print("MIDI hail choreography: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
