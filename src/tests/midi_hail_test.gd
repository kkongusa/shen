extends SceneTree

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
	var instrument = scene.xylophone
	var controls = scene.xylophone_controls
	var score = instrument.score
	var completed: Array[float] = []
	var on_finished := func(): completed.append(score.clock)
	score.finished.connect(on_finished)
	controls.sound.select(0)
	controls.sound.item_selected.emit(0)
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
	check(is_zero_approx(score.clock) and controls.sound.disabled and not controls.midi_before.editable, "custom timing starts at Play without hidden pre-roll and locks timing/timbre edits")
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
	check(impacts.size() == count and instrument.hail.is_empty(), "Stop cancels future loop iterations")
	check(completed.size() == 1, "loops and manual Stop do not signal a completed piece")
	check(score.set_playback_options(false, true, 0, 0).is_empty(), "configure zero-delay one-shot playback")
	for height in [0.5, 8.0]:
		instrument.drop_height = height
		impacts.clear()
		check(score.play().is_empty(), "custom-zero playback starts at drop height %.1f" % height)
		await wait_finished(score)
		check_timing(score, 1)
	instrument.drop_height = 4.0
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
	if not instrument.hail.is_empty():
		var stone: RigidBody3D = instrument.hail[0]
		stone.global_position.x = instrument.bars[96 - instrument.FIRST_NOTE].global_position.x
		stone.global_position.z = instrument.bars[96 - instrument.FIRST_NOTE].global_position.z
	await wait_finished(score)
	await process_frame
	check(score.status.contains("different bar") and completed.size() == completed_pieces, "wrong-bar errors do not emit natural completion")
	score.finished.disconnect(on_finished)


func test_clouds(scene: Node, capture: AudioEffectCapture) -> void:
	var instrument = scene.xylophone
	var controls = scene.xylophone_controls
	var clouds = scene.get_node("Clouds")
	var editor = scene.cloud_controls
	var score = instrument.score
	editor._create()
	editor._create()
	controls.source.select(2)
	controls.source.item_selected.emit(2)
	var chosen: Node3D = clouds.objects[1]
	var saved_id: String = instrument.cloud_source_id()
	editor._select(0)
	editor._delete()
	check(instrument.source_cloud == chosen and controls.source.selected == 1, "deleting an earlier cloud preserves the chosen source object rather than silently switching clouds")
	check(instrument.set_cloud_source(-1).is_empty() and instrument.restore_cloud_source(saved_id).is_empty() and instrument.source_cloud == chosen, "saved source identities survive cloud list renumbering")
	var original: Dictionary = clouds.settings_snapshot()[0].duplicate(true)
	controls.place_cloud.pressed.emit()
	var fitted: Vector3 = chosen.global_position
	for field in ["size", "density", "seed", "light_color", "light_energy", "light_range"]:
		check(clouds.configurations[0][field] == original[field], "placing the actual cloud preserves " + field)
	var all: Array[int] = []
	for index in instrument.NOTE_COUNT:
		all.append(index)
	var plan: Dictionary = instrument.plan_hail(all, 1.0 / Engine.physics_ticks_per_second, 9.8)
	check(not plan.has("error"), "the cloud placement helper provides safe trajectories to all 88 bars: " + str(plan.get("error", "")))
	if plan.has("error"):
		instrument.set_cloud_source(-1)
		editor.apply_settings([])
		return
	var manual: Array[int] = []
	var on_strike := func(_index, note, _speed): manual.append(note)
	instrument.struck.connect(on_strike)
	var manual_indices: Array[int] = [0, 39, 40, 87]
	check(instrument.drop(manual_indices).is_empty(), "manual hail can launch from the same existing cloud")
	for stone in instrument.hail:
		var local: Vector3 = chosen.to_local(stone.global_position)
		var size: Vector3 = chosen.get_node("Volume").mesh.size
		check(absf(local.x) <= size.x * 0.5 and absf(local.z) <= size.z * 0.5 and absf(local.y + size.y * 0.12) < 0.001, "hail originates inside the actual cloud volume")
	var deadline := Time.get_ticks_msec() + 5000
	while manual.size() < 4 and Time.get_ticks_msec() < deadline:
		await physics_frame
	for note in [21, 60, 61, 108]:
		check(manual.count(note) == 1, "manual cloud hail physically strikes intended MIDI note %d once" % note)
	instrument.clear_hail()
	instrument.struck.disconnect(on_strike)

	var chord := PackedByteArray()
	for note in range(21, 109):
		chord.append_array(event(0, [144, note, 100]))
	chord.append_array(event(480, [255, 47, 0]))
	check(score.load_file(write_midi("cloud all 88.mid", [chord])).is_empty(), "load an all-note cloud chord")
	impacts.clear()
	capture.clear_buffer()
	check(score.play().is_empty(), "the cloud can choreograph an 88-note chord")
	check(editor.create_button.disabled and not editor.position_inputs[0].editable and controls.source.disabled, "cloud geometry and source selection lock during cloud MIDI")
	await ticks(3)
	var before: Array = clouds.settings_snapshot()
	editor._place()
	editor._delete()
	check(clouds.settings_snapshot() == before and not instrument.hail.is_empty(), "disabled cloud editor actions do not move or remove an active emitter")
	var first_position: Vector3 = instrument.hail[0].global_position
	score.set_paused(true)
	await ticks(10)
	check(instrument.hail[0].global_position.is_equal_approx(first_position), "cloud-launched ballistic hail freezes on score pause")
	score.set_paused(false)
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		instrument.focus_camera()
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
	check(not score.active and instrument.hail.is_empty() and score.status.contains("geometry changed"), "programmatic source motion stops safely instead of drifting impacts")
	check(score.play().is_empty(), "cloud playback restarts after repositioning")
	clouds.configurations[0].light_energy = 4.0
	clouds.update_cloud(0)
	check(score.active, "lighting-only changes do not invalidate ballistic trajectories")
	score.stop()

	if not args.is_empty():
		instrument.focus_camera()
		controls.dialog.hide()
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("cloud-instrument.png")) == OK, "capture the actual cloud and instrument together")
		controls.pressed.emit()
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("cloud-instrument-controls.png")) == OK, "capture cloud source controls")
		controls.dialog.hide()
		await process_frame

	var location: Vector3 = chosen.global_position
	clouds.move_cloud(0, fitted - instrument.global_basis.z * 20.0)
	var unsafe_indices: Array[int] = [98 - instrument.FIRST_NOTE]
	var unsafe: Dictionary = instrument.plan_hail(unsafe_indices, 1.0 / Engine.physics_ticks_per_second, 9.8)
	check(str(unsafe.get("error", "")).contains("crosses"), "a ballistic path blocked by a raised neighboring bar is rejected before hail is launched")
	clouds.move_cloud(0, Vector3(location.x, instrument.global_position.y, location.z))
	check(not score.play().is_empty() and not score.active, "a cloud below the strike region fails before launching hail")
	clouds.move_cloud(0, location + Vector3(1000, 0, 0))
	check(score.play().contains("sideways") and not score.active, "an excessively distant cloud gives a safe aiming error")
	clouds.move_cloud(0, location + Vector3.UP * 1000)
	check(score.play().contains("6 seconds") and not score.active, "cloud flight cannot exceed the physical stone lifetime")
	clouds.move_cloud(0, location)
	check(score.play().is_empty(), "restart before removing the source cloud")
	clouds.delete_cloud(0)
	check(not score.active and instrument.source_cloud == null and instrument.hail.is_empty() and scene.status.text.contains("removed"), "removing the actual source stops MIDI, clears hail and explicitly reports its reset")
	check(clouds.objects.is_empty() and controls.source.item_count == 1, "removed clouds disappear from the source picker")
	check(not instrument.set_cloud_source(0).is_empty(), "unavailable saved cloud selections report an error")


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
	var controls = scene.xylophone_controls
	var score = instrument.score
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
	check(not controls.enabled.button_pressed and controls.midi_play.disabled, "loading a score does not secretly enable the instrument")
	controls.enabled.button_pressed = true
	controls.sound.select(1)
	controls.sound.item_selected.emit(1)
	instrument.focus_camera(60 - 21)
	controls.dialog.hide()
	scene.get_node("Controls/Panel").hide()
	score.impact.connect(func(expected, actual, note, velocity): impacts.append({"expected": expected, "actual": actual, "note": note, "velocity": velocity}))
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 8.0
	var bus := AudioServer.get_bus_index(instrument.audio_bus)
	AudioServer.add_bus_effect(bus, capture)
	controls.midi_play.pressed.emit()
	check(score.active and score.clock < 0 and not scene.music.playing, "MIDI starts with lookahead pre-roll and needs no matching WAV")
	check(not score.set_percussion(true).is_empty() and not score.include_percussion, "playback cannot silently change its note filter mid-score")
	check(controls.drop_button.disabled and not controls.height.editable, "manual drops and trajectory edits are locked while the score runs")
	await ticks(5)
	check(not instrument.hail.is_empty() and instrument.hail[0] is RigidBody3D, "MIDI notes launch real gravity-driven rigid bodies")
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
	var position: Vector3 = instrument.hail[0].global_position
	await ticks(20)
	check(score.paused and instrument.paused and score.clock == stopped_clock and instrument.hail[0].global_position.is_equal_approx(position), "score pause freezes both the transport and airborne hail")
	scene.preview_pause.pressed.emit()
	await ticks(3)
	scene.preview_pause.pressed.emit()
	check(score.paused and instrument.paused and instrument.hail[0].global_position.is_equal_approx(position), "preview resume does not override an independently paused MIDI score")
	controls.midi_pause.pressed.emit()
	await wait_finished(score)
	check_timing(score, 7)

	var single := event(0, [144, 61, 100])
	single.append_array(event(480, [255, 47, 0]))
	var single_path := write_midi("single.mid", [single])
	check(score.load_file(single_path).is_empty(), "another arbitrary score can be loaded after playback")
	for height in [0.5, 8.0]:
		instrument.drop_height = height
		impacts.clear()
		check(score.play().is_empty(), "score starts at drop height %.1f" % height)
		await wait_finished(score)
		check_timing(score, 1)
	instrument.drop_height = 4.0
	impacts.clear()
	check(score.play().is_empty(), "score restarts")
	await ticks(5)
	controls.clear_button.pressed.emit()
	check(not score.active and instrument.hail.is_empty(), "Clear hail stops future MIDI launches and all ringing")
	await ticks(70)
	check(impacts.is_empty(), "stopped MIDI produces no delayed notes")
	check(score.play().is_empty(), "score restarts after stop")
	await ticks(3)
	scene._stop()
	check(not score.active and instrument.hail.is_empty(), "the main Stop control also stops MIDI hail")
	scene._load_audio(ProjectSettings.globalize_path("res://demo.wav"))
	check(score.play().is_empty(), "MIDI can restart while a WAV is selected but not playing")
	scene._play()
	check(not score.active and scene.music.playing, "the main WAV Play control takes over rather than playing two scores at once")
	scene._stop()
	check(score.play().is_empty(), "score restarts before disabling")
	await ticks(3)
	controls.enabled.button_pressed = false
	check(not score.active and instrument.hail.is_empty(), "disabling the instrument cancels the MIDI transport")
	controls.enabled.button_pressed = true

	impacts.clear()
	check(score.play().is_empty(), "score starts before a physical miss")
	await ticks(3)
	instrument.hail[0].global_position.x += 100
	await wait_finished(score)
	check(impacts.is_empty() and score.status.contains("missed"), "a missed bar stops explicitly instead of synthesizing a fake on-time impact")
	await test_loops(scene, capture)
	await test_clouds(scene, capture)
	var dense := PackedByteArray()
	for index in instrument.MAX_HAIL + 1:
		dense.append_array(event(0, [144, 60, 100]))
	dense.append_array(event(480, [255, 47, 0]))
	var dense_path := write_midi("too dense.mid", [dense])
	check(score.load_file(dense_path).is_empty() and score.play().contains("budget") and not score.active, "scores beyond the live-body budget are rejected before playback, never silently truncated")
	check(score.load_file(path).is_empty(), "normal score remains loadable after a density error")
	controls.midi_drums.button_pressed = true
	check(score.notes.size() == 8 and score.skipped_drums == 0, "the percussion option includes channel 10 explicitly")
	controls._load_midi(directory.path_join("missing.mid"))
	check(score.path.is_empty() and controls.midi_play.disabled and scene.status.text.contains("not found"), "invalid selection clears the old score and displays an actionable error")
	AudioServer.remove_bus_effect(bus, 1)
	scene.queue_free()
	await process_frame
	for filename in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(filename))
	DirAccess.remove_absolute(directory)
	print("MIDI hail choreography: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
