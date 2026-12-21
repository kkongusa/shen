extends SceneTree

var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var midi = load("res://midi_file.gd").new()
	var result: Dictionary = midi.load_file(ProjectSettings.globalize_path("res://demo.mid"))
	check(not result.has("error"), "demo MIDI loads: " + str(result.get("error", "")))
	if not result.has("error"):
		check(result.notes.size() == 16, "demo has 16 note-on events")
		check(is_equal_approx(result.notes[0].time, 0.0), "first note occurs at time zero")
		check(is_equal_approx(result.notes[1].time, 1.0), "second note occurs at one second")
		check(result.notes[0].note == 36 and result.notes[0].velocity == 110, "note and velocity preserved")

	var fixture := PackedByteArray([
		77,84,104,100, 0,0,0,6, 0,1, 0,2, 1,224,
		77,84,114,107, 0,0,0,19,
		0,255,81,3,7,161,32,
		131,96,255,81,3,15,66,64,
		0,255,47,0,
		77,84,114,107, 0,0,0,21,
		0,144,36,100, 131,96,36,0, 0,144,38,127,
		131,96,144,40,64, 0,255,47,0
	])
	var path := "user://waves1-test.mid"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(fixture)
	file.close()
	result = midi.load_file(path)
	check(not result.has("error"), "format 1 and running status parse: " + str(result.get("error", "")))
	if not result.has("error"):
		check(result.notes.size() == 3, "velocity zero is not a note-on")
		check(is_equal_approx(result.notes[1].time, 0.5), "cross-track tempo change at first beat")
		check(is_equal_approx(result.notes[2].time, 1.5), "later note uses changed tempo")
	fixture.resize(fixture.size() - 3)
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(fixture)
	file.close()
	check(midi.load_file(path).has("error"), "truncated MIDI is rejected")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	var wav = load("res://wav_file.gd").new()
	var audio: Dictionary = wav.load_file(ProjectSettings.globalize_path("res://demo.wav"))
	check(audio.has("stream"), "demo WAV loads: " + str(audio.get("error", "")))
	if audio.has("stream"):
		check(is_equal_approx(audio.stream.get_length(), 16.0), "demo audio lasts 16 seconds")
	check(wav.load_file(ProjectSettings.globalize_path("res://demo.mid")).has("error"), "non-WAV is rejected")

	var level_script = load("res://audio_level.gd")
	var sample_stream := AudioStreamWAV.new()
	sample_stream.format = AudioStreamWAV.FORMAT_16_BITS
	sample_stream.mix_rate = 100
	sample_stream.stereo = true
	sample_stream.data = PackedByteArray([0, 64, 0, 192, 0, 64, 0, 192, 0, 64, 0, 192, 0, 64, 0, 192])
	var level = level_script.new(sample_stream)
	check(is_equal_approx(level.rms_at(0.04), 0.5), "stereo RMS measures both channels without cancellation")
	check(is_equal_approx(level.rms_at(0.0), 0.0), "empty window is silent")
	sample_stream.format = AudioStreamWAV.FORMAT_8_BITS
	sample_stream.stereo = false
	sample_stream.data = PackedByteArray([128, 128, 128, 128])
	level = level_script.new(sample_stream)
	check(is_equal_approx(level.rms_at(0.04), 1.0), "8-bit signed PCM RMS is correct")
	sample_stream.data = PackedByteArray([0, 0, 0, 0])
	level = level_script.new(sample_stream)
	check(is_zero_approx(level.rms_at(0.04)), "silence produces zero RMS")

	var scene = load("res://waves1.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	check(scene.notes.size() == 16 and scene.music.stream != null, "scene loads demo assets")
	var ambient_index := AudioServer.get_bus_index(scene.ambient_bus)
	var music_index := AudioServer.get_bus_index(scene.music_bus)
	var ocean_audio: AudioStreamPlayer = scene.ocean.get_node("OceanAudioPlayer")
	var wind_audio: AudioStreamPlayer = scene.ocean.get_node("WindAudioPlayer")
	check(ambient_index > 0 and music_index > 0 and ambient_index != music_index, "ambient and music use separate buses")
	check(ocean_audio.bus == scene.ambient_bus and wind_audio.bus == scene.ambient_bus and scene.music.bus == scene.music_bus, "sources are routed to their respective buses")
	check(ocean_audio.playing and wind_audio.playing, "original ocean and wind sounds play")
	check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(ambient_index)), 0.1), "ambient volume starts at 10%")
	scene.ambient_volume_slider.value = 0.0
	check(AudioServer.is_bus_mute(ambient_index) and not AudioServer.is_bus_mute(music_index), "ambient mute does not mute music")
	scene.ambient_volume_slider.value = 0.4
	scene.music_volume_slider.value = 0.0
	check(not AudioServer.is_bus_mute(ambient_index) and AudioServer.is_bus_mute(music_index), "music mute does not mute ambient")
	check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(ambient_index)), 0.4), "ambient volume can be adjusted independently")
	var baseline: float = scene.ocean.get_node("Water").parameters[0].displacement_scale
	var foam_baseline: float = scene.ocean.get_node("Water").parameters[0].foam_amount
	var smoothed: float = scene._smoothed(0.0, 1.0, 1.5, 1.5)
	check(absf(smoothed - (1.0 - exp(-1.0))) < 0.0001, "smoothing time reaches about 63% in one time constant")
	check(scene._smoothed(0.0, 1.0, 0.01, 1.5) < 0.01, "a new note does not cause an abrupt jump")
	check(is_equal_approx(scene._smoothed(0.2, 1.0, 0.01, 0.0), 1.0), "zero smoothing is immediate")
	check(is_equal_approx(scene._smoothed(1.0, 0.0, 1.5, 1.5), exp(-1.0)), "smoothing also slows the fall")
	var split_step: float = scene._smoothed(scene._smoothed(0.0, 1.0, 0.7, 1.5), 1.0, 0.8, 1.5)
	check(absf(split_step - smoothed) < 0.0001, "smoothing is independent of frame duration")
	scene.energy = 1.0
	scene.strength_slider.value = 0.0
	scene._apply_energy()
	check(is_equal_approx(scene.ocean.get_node("Water").parameters[0].displacement_scale, baseline), "zero strength disables the musical effect")
	scene.strength_slider.value = 5.0
	scene._apply_energy()
	check(is_equal_approx(scene.ocean.get_node("Water").parameters[0].displacement_scale, baseline * 6.0), "strength controls peak wave height")
	check(scene.ocean.get_node("Water").parameters[0].foam_amount <= 10.0, "foam remains within its supported range")
	scene.strength_slider.value = 0.8
	scene._reset()
	scene._play()
	var reacted := false
	for i in 50:
		await create_timer(0.05).timeout
		if scene.energy > 0.05 and scene.ocean.get_node("Water").parameters[0].displacement_scale > baseline:
			reacted = true
			break
	check(scene.music.playing, "music starts")
	check(reacted, "muted music still drives MIDI wave displacement")
	check(scene.ocean.get_node("Water").parameters[0].foam_amount > foam_baseline, "playing a bass note increases foam")
	scene._stop()
	check(ocean_audio.playing and wind_audio.playing, "stopping music leaves ambient sounds playing")
	scene.music_volume_slider.value = 0.6
	check(not AudioServer.is_bus_mute(music_index) and is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(music_index)), 0.6), "music can be unmuted at an independent volume")
	check(is_equal_approx(scene.ocean.get_node("Water").parameters[0].displacement_scale, baseline), "stop restores baseline")
	check(is_equal_approx(scene.ocean.get_node("Water").parameters[0].foam_amount, foam_baseline), "stop restores foam")
	scene._load_midi("user://missing-waves1.mid")
	check(scene.midi_path.is_empty(), "invalid MIDI selection clears the old selection")
	scene.mode_selector.select(1)
	scene.mode_selector.item_selected.emit(1)
	check(scene.mode == scene.Mode.AUDIO and scene.midi_button.disabled, "mode selector enables audio-only mode")
	scene._play()
	reacted = false
	for i in 80:
		await create_timer(0.05).timeout
		if scene.energy > 0.05 and scene.ocean.get_node("Water").parameters[0].displacement_scale > baseline:
			reacted = true
			break
	check(scene.music.playing, "audio mode plays without MIDI")
	check(reacted, "WAV loudness drives wave displacement without MIDI")
	scene._set_mode(scene.Mode.MIDI)
	check(not scene.music.playing and is_zero_approx(scene.energy), "switching mode stops playback and resets the waves")
	scene._play()
	check(not scene.music.playing, "MIDI mode requires MIDI")
	scene._load_audio("user://missing-waves1.wav")
	check(scene.audio_path.is_empty() and scene.music.stream == null, "invalid WAV selection clears the old selection")
	scene._set_mode(scene.Mode.AUDIO)
	scene._play()
	check(not scene.music.playing, "audio mode requires a WAV")
	var ambient_name: String = scene.ambient_bus
	var music_name: String = scene.music_bus
	scene.queue_free()
	await process_frame
	check(AudioServer.get_bus_index(ambient_name) == -1 and AudioServer.get_bus_index(music_name) == -1, "audio buses are removed when the scene closes")
	print("WAV/MIDI and live ocean integration: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
