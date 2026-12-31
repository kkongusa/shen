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
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	check(scene.notes.size() == 16 and scene.music.stream != null, "scene loads demo assets")
	await create_timer(0.2).timeout
	var window_size := DisplayServer.window_get_size()
	var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	if usable.size.x >= 1440 and usable.size.y >= 900:
		check(window_size == Vector2i(1440, 900), "startup window is 1440x900: %s" % window_size)
	var panel_bounds: Rect2 = scene.get_node("Controls/Panel").get_global_rect()
	check(panel_bounds.end.y <= root.get_visible_rect().end.y, "full control panel fits the startup viewport")
	check(scene.get_node("Controls/Panel/Layout/Buttons/Audio").get_global_rect().end.x <= panel_bounds.end.x, "playback controls including pause fit the main panel")
	var resize_key := InputEventKey.new()
	resize_key.pressed = true
	resize_key.ctrl_pressed = true
	resize_key.shift_pressed = true
	resize_key.keycode = KEY_EQUAL
	root.push_input(resize_key)
	await create_timer(0.2).timeout
	if DisplayServer.get_name() == "Wayland":
		check(is_equal_approx(root.content_scale_factor, 1.1) and scene.status.text.contains("Wayland"), "Ctrl+plus scales the UI and explains the Wayland limitation")
	else:
		check(DisplayServer.window_get_size() == window_size + Vector2i(160, 100), "Ctrl+plus enlarges the window")
	resize_key.keycode = KEY_MINUS
	resize_key.shift_pressed = false
	root.push_input(resize_key)
	await create_timer(0.2).timeout
	if DisplayServer.get_name() == "Wayland":
		check(is_equal_approx(root.content_scale_factor, 1.0), "Ctrl+minus shrinks the UI on Wayland")
	else:
		check(DisplayServer.window_get_size() == window_size, "Ctrl+minus shrinks the window")
	var text_input := LineEdit.new()
	scene.get_node("Controls").add_child(text_input)
	text_input.grab_focus()
	await process_frame
	check(root.gui_get_focus_owner() == text_input, "text input receives focus for shortcut test")
	root.push_input(resize_key)
	await create_timer(0.2).timeout
	check(is_equal_approx(root.content_scale_factor, 1.0) and DisplayServer.window_get_size() == window_size, "resize shortcut does not interfere with text editing")
	var launch_size := Vector2i(900, 1000)
	DisplayServer.window_set_size(launch_size)
	await create_timer(0.2).timeout
	scene._set_default_window_size()
	await create_timer(0.2).timeout
	check(DisplayServer.get_name() == "Wayland" or DisplayServer.window_get_size() == launch_size, "startup keeps a requested window size")
	DisplayServer.window_set_size(window_size)
	await create_timer(0.2).timeout
	var focused_pause := InputEventKey.new()
	focused_pause.pressed = true
	focused_pause.ctrl_pressed = true
	focused_pause.keycode = KEY_P
	root.push_input(focused_pause)
	check(not scene.preview_paused, "pause shortcut does not interfere with text editing")
	text_input.queue_free()
	await process_frame
	if DisplayServer.get_name() == "Wayland":
		for i in 12:
			root.push_input(resize_key)
		check(is_equal_approx(root.content_scale_factor, 0.6), "Wayland UI scaling stops at the minimum")
		resize_key.keycode = KEY_KP_ADD
		for i in 12:
			root.push_input(resize_key)
		check(is_equal_approx(root.content_scale_factor, 1.4), "keypad plus works and UI scaling stops at the maximum")
		root.content_scale_factor = 1.0
	var water = scene.ocean.get_node("Water")
	var camera = scene.ocean.get_node("Camera")
	var water_mode: Node.ProcessMode = water.process_mode
	var camera_mode: Node.ProcessMode = camera.process_mode
	var old_disable_3d := root.disable_3d
	var old_max_fps := Engine.max_fps
	var ocean_audio: AudioStreamPlayer = scene.ocean.get_node("OceanAudioPlayer")
	var wind_audio: AudioStreamPlayer = scene.ocean.get_node("WindAudioPlayer")
	wind_audio.stream_paused = true
	scene._play()
	await create_timer(0.2).timeout
	scene.preview_pause.pressed.emit()
	check(scene.preview_paused and root.disable_3d and scene.preview_pause.text == "Resume", "pause disables 3D while keeping its resume control")
	check(not water.can_process() and not water.wave_generator.can_process() and not camera.can_process(), "pause stops wave simulation and camera processing")
	check(Engine.max_fps > 0 and Engine.max_fps <= 15 and scene.record_start.disabled, "pause reduces preview frame rate and prevents recording")
	check(scene.music.stream_paused and ocean_audio.stream_paused and wind_audio.stream_paused, "global pause pauses music and ambient audio")
	var paused_music: float = scene.music.get_playback_position()
	var paused_time: float = water.time
	await create_timer(0.3).timeout
	check(is_equal_approx(water.time, paused_time), "wave simulation stays paused over time")
	check(absf(scene.music.get_playback_position() - paused_music) < 0.05, "music playhead stays paused")
	var pause_key := InputEventKey.new()
	pause_key.pressed = true
	pause_key.ctrl_pressed = true
	pause_key.keycode = KEY_P
	root.push_input(pause_key)
	check(not scene.preview_paused and root.disable_3d == old_disable_3d and Engine.max_fps == old_max_fps, "resume restores 3D and previous frame limit")
	check(water.process_mode == water_mode and camera.process_mode == camera_mode and not scene.record_start.disabled, "resume restores processing and recording")
	check(not scene.music.stream_paused and not ocean_audio.stream_paused and wind_audio.stream_paused, "resume preserves audio that was independently paused")
	await create_timer(0.15).timeout
	check(water.time > paused_time, "wave simulation advances again after resuming")
	wind_audio.stream_paused = false
	scene.general_settings.values.pause_audio = false
	scene.preview_pause.pressed.emit()
	check(not scene.music.stream_paused and not ocean_audio.stream_paused, "audio preference can leave music and ambience playing")
	scene.preview_pause.pressed.emit()
	scene.general_settings.values.pause_audio = true
	scene._stop()
	var island = scene.get_node("Island")
	var island_controls = scene.island_controls
	for resolution in [2048, 4096, 8192]:
		check(island_controls.resolution_input.get_item_index(resolution) >= 0, "island resolution %d is selectable" % resolution)
	var initial_vertices: PackedVector3Array = island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	check(island.visible and initial_vertices.size() > 0, "a generated island is visible at startup")
	check(initial_vertices[0].y < 0.0 and island.mesh.get_aabb().end.y > 0.0, "island extends above and below sea level")
	var water_material: ShaderMaterial = water.material_override
	var height_image: Image = island.height_texture.get_image()
	var side: int = island.resolution + 1
	check(height_image.get_size() == Vector2i(side, side), "shore height map matches island mesh dimensions")
	for index in [0, side * (side / 2) + side / 2, side * side - 1]:
		check(is_equal_approx(height_image.get_pixel(index % side, index / side).r, initial_vertices[index].y), "shore height map matches generated terrain")
	check(water_material.get_shader_parameter("shore_enabled"), "shore effects are enabled while the island is visible")
	island_controls.enabled.button_pressed = false
	check(not island.visible, "island can be hidden")
	await process_frame
	check(not water_material.get_shader_parameter("shore_enabled"), "hiding the island disables shore effects")
	island_controls.enabled.button_pressed = true
	island_controls.seed_input.value = 12345
	island_controls.radius_input.value = 70
	island_controls.height_input.value = 50
	island_controls.get_node("Parameters/Generate").pressed.emit()
	var generated_vertices: PackedVector3Array = island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	check(island.island_seed == 12345 and is_equal_approx(island.radius, 70.0) and is_equal_approx(island.peak_height, 50.0), "Generate applies island parameters")
	check(generated_vertices != initial_vertices, "different island parameters change the terrain")
	check(water_material.get_shader_parameter("shore_heightmap") == island.height_texture and water_material.get_shader_parameter("shore_extent") == island.terrain_extent, "regeneration updates the shore height map and extent")
	await process_frame
	check(water_material.get_shader_parameter("shore_enabled"), "showing the island re-enables shore effects")
	island_controls.get_node("Parameters/Generate").pressed.emit()
	check(island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == generated_vertices, "the same seed and dimensions regenerate the same island")
	island_controls.get_node("Parameters/Randomize").pressed.emit()
	check(island.island_seed != 12345 and island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] != generated_vertices, "Random island selects a different seed and terrain")
	island_controls.resolution_input.select(island_controls.resolution_input.get_item_index(256))
	island_controls.width_input.value = 1.5
	island_controls.length_input.value = 0.75
	island_controls.coastline_input.value = 1.5
	island_controls.roughness_input.value = 1.4
	island_controls.fine_input.value = 1.0
	var pending_island: Dictionary = island_controls.settings_snapshot()
	check(pending_island.resolution == 128 and is_equal_approx(pending_island.width_scale, 1.0), "unapplied terrain edits do not change saved or rendered settings")
	island_controls.get_node("Advanced/Layout/Generate").pressed.emit()
	var detailed_vertices: PackedVector3Array = island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	check(detailed_vertices.size() == 257 * 257 and island.mesh.get_aabb().size.x > island.mesh.get_aabb().size.z * 1.9, "detail controls generate the requested mesh and elongated shape")
	island_controls.fine_input.value = 0.0
	island_controls.get_node("Advanced/Layout/Generate").pressed.emit()
	check(island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] != detailed_vertices, "terrain detail changes the generated shape")
	var unchanged_mesh: Mesh = island.mesh
	var custom_grass := Color(0.7, 0.2, 0.1)
	island_controls.grass_picker.color = custom_grass
	island_controls.grass_picker.color_changed.emit(custom_grass)
	island_controls.surface_input.value = 0.65
	check(island.mesh == unchanged_mesh and island_controls.island_material.get_shader_parameter("grass_color").is_equal_approx(custom_grass) and is_equal_approx(island_controls.island_material.get_shader_parameter("surface_detail"), 0.65), "appearance changes update the preview without regenerating the mesh")
	island_controls.get_node("Parameters/Edit").pressed.emit()
	await process_frame
	check(island_controls.advanced.visible and island_controls.resolution_input.is_visible_in_tree(), "island detail controls open")
	island_controls.advanced.hide()
	var camera_transform: Transform3D = camera.global_transform
	var water_visible: bool = water.visible
	var panel_visible: bool = scene.get_node("Controls/Panel").visible
	water.visible = false
	scene.get_node("Controls/Panel").hide()
	camera.global_position = island.global_position + Vector3(0, 60, -85)
	camera.look_at(island.global_position + Vector3(0, 10, 0), Vector3.UP)
	for picker in [island_controls.sand_picker, island_controls.grass_picker, island_controls.rock_picker]:
		picker.color = Color.RED
		picker.color_changed.emit(picker.color)
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var red_island: Image = root.get_texture().get_image()
	for picker in [island_controls.sand_picker, island_controls.grass_picker, island_controls.rock_picker]:
		picker.color = Color.GREEN
		picker.color_changed.emit(picker.color)
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var green_island: Image = root.get_texture().get_image()
	var green_change := 0.0
	var color_samples := 0
	for y in range(0, red_island.get_height(), 8):
		for x in range(0, red_island.get_width(), 8):
			green_change += green_island.get_pixel(x, y).g - red_island.get_pixel(x, y).g
			color_samples += 1
	check(green_change / color_samples > 0.005, "island colors visibly change in the rendered preview")
	camera.global_position = island.global_position + Vector3(0, 150, 0)
	camera.look_at(island.global_position, Vector3.FORWARD)
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var overhead: Image = root.get_texture().get_image()
	var center := overhead.get_pixel(overhead.get_width() / 2, overhead.get_height() / 2)
	check(center.g > 0.1 and center.g > center.r * 1.5 and center.g > center.b * 1.5, "island surface is visible from above")
	island_controls.sand_picker.color = island.DEFAULT_SAND
	island_controls.sand_picker.color_changed.emit(island.DEFAULT_SAND)
	island_controls.grass_picker.color = custom_grass
	island_controls.grass_picker.color_changed.emit(custom_grass)
	island_controls.rock_picker.color = island.DEFAULT_ROCK
	island_controls.rock_picker.color_changed.emit(island.DEFAULT_ROCK)
	camera.global_transform = camera_transform
	water.visible = water_visible
	scene.get_node("Controls/Panel").visible = panel_visible
	var ambient_index := AudioServer.get_bus_index(scene.ambient_bus)
	var music_index := AudioServer.get_bus_index(scene.music_bus)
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
	scene.strength_slider.value = 20.0
	scene._apply_energy()
	check(is_equal_approx(scene.strength_slider.value, 20.0) and is_equal_approx(scene.ocean.get_node("Water").parameters[0].displacement_scale, baseline * 21.0), "maximum strength applies a 21x musical boost")
	check(is_equal_approx(scene.ocean.get_node("Water").parameters[0].foam_amount, 10.0), "foam remains capped at maximum strength")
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
	scene.preview_pause.pressed.emit()
	await create_timer(0.1).timeout
	check(scene.music.stream_paused and ocean_audio.stream_paused and wind_audio.stream_paused, "pausing the preview also pauses audio")
	scene.preview_pause.pressed.emit()
	var mood = scene.get_node("Controls/Panel/Layout/Mood")
	check(mood.blend_material.shader != null, "mood blend shader is available in the runtime")
	var original_environment: Environment = mood.world.environment
	var original_sky: Sky = original_environment.sky
	var original_fog: Color = original_environment.fog_light_color
	var original_water: Color = mood.water.water_color
	var original_foam: Color = mood.water.foam_color
	var original_sun: Color = mood.sun.light_color
	var original_energy: float = mood.sun.light_energy
	check(original_sky.sky_material is PanoramaSkyMaterial, "default retains the original panoramic sky")
	check(is_zero_approx(mood.blend_slider.value), "mood blend starts at Original")
	mood.blend_slider.value = 0.5
	check(scene.music.playing, "blending moods does not stop music")
	check(mood.preset.selected == mood.Mood.CUSTOM and mood.blend_value.text == "50%", "midpoint shows the blend amount")
	check(mood.world.environment == mood.blend_environment and mood.world.environment.sky.sky_material == mood.blend_material, "midpoint blends the panorama and procedural sky")
	check(is_equal_approx(mood.blend_material.get_shader_parameter("blend"), 0.5), "sky shader receives the blend amount")
	check(mood.water.water_color.is_equal_approx(original_water.lerp(mood.INFERNO_WATER, 0.5)), "midpoint blends water")
	check(mood.water.foam_color.is_equal_approx(original_foam.lerp(mood.INFERNO_FOAM, 0.5)), "midpoint blends foam")
	check(mood.sun.light_color.is_equal_approx(original_sun.lerp(mood.INFERNO_SUN, 0.5)), "midpoint blends sunlight")
	check(mood.world.environment.fog_light_color.is_equal_approx(original_fog.lerp(mood.INFERNO_SKY.lightened(0.1), 0.5)), "midpoint blends fog")
	check(original_environment.sky == original_sky and original_environment.fog_light_color.is_equal_approx(original_fog), "blending does not mutate the original environment")
	mood.blend_slider.value = 0.99
	check(is_equal_approx(mood.blend_material.get_shader_parameter("blend"), 0.99), "blend stays continuous near Inferno")
	mood.blend_slider.value = 1.0
	check(mood.preset.selected == mood.Mood.INFERNO and mood.world.environment.sky.sky_material is ProceduralSkyMaterial, "right endpoint restores the Inferno preset")
	mood.blend_slider.value = 0.01
	check(is_equal_approx(mood.blend_material.get_shader_parameter("blend"), 0.01), "blend stays continuous near Original")
	mood.blend_slider.value = 0.0
	check(mood.preset.selected == mood.Mood.ORIGINAL and mood.world.environment == original_environment, "left endpoint restores the original environment")
	mood.preset.select(mood.Mood.INFERNO)
	mood.preset.item_selected.emit(mood.Mood.INFERNO)
	check(is_equal_approx(mood.blend_slider.value, 1.0), "Inferno preset moves the slider right")
	check(scene.music.playing, "changing mood does not stop music")
	check(mood.world.environment != original_environment and mood.world.environment.sky.sky_material is ProceduralSkyMaterial, "Inferno uses a separate procedural environment")
	check(original_environment.sky == original_sky and original_environment.fog_light_color.is_equal_approx(original_fog), "Inferno does not mutate the original environment")
	check(mood.water.water_color.is_equal_approx(mood.INFERNO_WATER) and mood.water.foam_color.is_equal_approx(mood.INFERNO_FOAM), "Inferno changes water and foam")
	check(mood.sun.light_color.is_equal_approx(mood.INFERNO_SUN), "Inferno changes sunlight")
	var custom_sky := Color(0.1, 0.4, 0.7)
	mood.sky_picker.color = custom_sky
	mood.sky_picker.color_changed.emit(custom_sky)
	check(mood.preset.selected == mood.Mood.CUSTOM, "editing sky selects Custom")
	check(mood.world.environment.sky.sky_material.sky_top_color.is_equal_approx(custom_sky.darkened(0.45)), "sky color changes the procedural sky")
	check(mood.world.environment.fog_light_color.is_equal_approx(custom_sky.lightened(0.1)), "sky color changes the fog")
	mood.preset.select(mood.Mood.ORIGINAL)
	mood.preset.item_selected.emit(mood.Mood.ORIGINAL)
	check(is_zero_approx(mood.blend_slider.value), "Original preset moves the slider left")
	check(mood.world.environment == original_environment and mood.world.environment.sky == original_sky, "Original restores the panoramic environment")
	check(mood.water.water_color.is_equal_approx(original_water) and mood.water.foam_color.is_equal_approx(original_foam), "Original restores water and foam")
	check(mood.sun.light_color.is_equal_approx(original_sun) and is_equal_approx(mood.sun.light_energy, original_energy), "Original restores sunlight")
	var custom_sun := Color(0.4, 0.5, 0.7)
	mood.sun_picker.color = custom_sun
	mood.sun_picker.color_changed.emit(custom_sun)
	check(mood.blend_value.text == "Custom", "manual edits mark the blend as custom")
	mood.brightness.value = 2.0
	check(mood.preset.selected == mood.Mood.CUSTOM and mood.sun.light_color.is_equal_approx(custom_sun) and is_equal_approx(mood.sun.light_energy, 2.0), "sun color and brightness can be customized")
	check(mood.world.environment == original_environment, "changing sunlight preserves the original panorama")
	var custom_water := Color(0.2, 0.4, 0.6)
	var custom_foam := Color(0.7, 0.8, 0.9)
	mood.water_picker.color = custom_water
	mood.water_picker.color_changed.emit(custom_water)
	mood.foam_picker.color = custom_foam
	mood.foam_picker.color_changed.emit(custom_foam)
	check(mood.water.water_color.is_equal_approx(custom_water) and mood.water.foam_color.is_equal_approx(custom_foam), "water and foam colors can be customized")
	check(mood.world.environment == original_environment, "changing water and foam preserves the original panorama")
	mood.blend_slider.value = 0.5
	check(mood.water.water_color.is_equal_approx(original_water.lerp(mood.INFERNO_WATER, 0.5)) and mood.sun.light_color.is_equal_approx(original_sun.lerp(mood.INFERNO_SUN, 0.5)), "moving the slider replaces custom colors with the selected blend")
	mood.preset.select(mood.Mood.ORIGINAL)
	mood.preset.item_selected.emit(mood.Mood.ORIGINAL)
	check(mood.sun.light_color.is_equal_approx(original_sun) and is_equal_approx(mood.sun.light_energy, original_energy), "Original restores customized sunlight")
	check(mood.water.water_color.is_equal_approx(original_water) and mood.water.foam_color.is_equal_approx(original_foam), "Original restores customized water and foam")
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

	var panel: Control = scene.get_node("Controls/Panel")
	var shortcut := InputEventKey.new()
	shortcut.keycode = KEY_U
	shortcut.ctrl_pressed = true
	shortcut.pressed = true
	root.push_input(shortcut)
	check(not panel.visible, "Ctrl+U hides the prototype panel")
	shortcut.echo = true
	root.push_input(shortcut)
	check(not panel.visible, "holding Ctrl+U does not repeatedly toggle the panel")
	shortcut.echo = false
	root.push_input(shortcut)
	check(panel.visible, "Ctrl+U shows the prototype panel again")

	scene._load_midi(ProjectSettings.globalize_path("res://demo.mid"))
	scene._load_audio(ProjectSettings.globalize_path("res://demo.wav"))
	scene.mode_selector.select(scene.Mode.AUDIO)
	scene._set_mode(scene.Mode.AUDIO)
	scene.smoothing_slider.value = 3.2
	scene.strength_slider.value = 20.0
	scene.ambient_volume_slider.value = 0.33
	scene.music_volume_slider.value = 0.62
	mood.blend_slider.value = 0.37
	mood.sun_picker.color = custom_sun
	mood.sun_picker.color_changed.emit(custom_sun)
	island_controls.seed_input.value = 731
	island_controls.radius_input.value = 65
	island_controls.height_input.value = 44
	island_controls.fine_input.value = 0.8
	island_controls.get_node("Parameters/Generate").pressed.emit()
	var saved_island_vertices: PackedVector3Array = island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	island_controls.enabled.button_pressed = false
	var cascade = water.parameters[0]
	cascade.tile_length = Vector2(77.0, 81.0)
	cascade.displacement_scale = 0.7
	cascade.foam_amount = 2.3
	cascade.wind_speed = 12.5
	water.map_size = 128
	await process_frame
	water.mesh_quality = water.MeshQuality.LOW
	water.updates_per_second = 23.0
	water.get_node("WaterSprayEmitter").visible = false
	camera.position = Vector3(3.0, 11.0, -19.0)
	camera.rotation = Vector3(-0.2, 0.3, 0.0)
	camera.fov = 67.0
	camera._velocity = 8.0
	scene._play()
	check(is_equal_approx(scene.baselines[0].displacement, 0.7) and is_equal_approx(scene.baselines[0].foam, 2.3), "playback preserves advanced wave settings as baselines")
	scene.energy = 0.5
	scene._apply_energy()
	var settings_path := "user://waves1-settings-test-%d.json" % scene.get_instance_id()
	var invalid_path := "user://waves1-settings-invalid-%d.json" % scene.get_instance_id()
	scene._export_settings(settings_path)
	check(scene.status.text.begins_with("Settings exported:"), "settings export succeeds")
	var settings_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(settings_path))
	var excessive_strength: Dictionary = settings_data.duplicate(true)
	excessive_strength.playback.strength = 20.1
	check(not scene.SettingsFile.new()._validate(excessive_strength, scene).is_empty(), "wave strength above 20 is rejected")
	var large_settings := settings_data.duplicate(true)
	for resolution in island.RESOLUTIONS:
		for value in [resolution, float(resolution)]:
			large_settings.island.resolution = value
			check(scene.SettingsFile.new()._validate(large_settings, scene).is_empty(), "island resolution %s is accepted in settings" % value)
	large_settings.island.resolution = 2048.5
	check(not scene.SettingsFile.new()._validate(large_settings, scene).is_empty(), "fractional island resolution is rejected")
	large_settings.island.resolution = 16384
	check(not scene.SettingsFile.new()._validate(large_settings, scene).is_empty(), "island resolution above the maximum is rejected")
	check(is_equal_approx(settings_data.ocean.cascades[0].displacement_scale, 0.7) and is_equal_approx(settings_data.ocean.cascades[0].foam_amount, 2.3), "export during playback saves baselines, not transient wave values")
	scene._stop()
	scene.smoothing_slider.value = 1.0
	scene.strength_slider.value = 0.8
	scene.ambient_volume_slider.value = 0.0
	mood.blend_slider.value = 0.0
	island_controls.enabled.button_pressed = true
	island_controls.seed_input.value = 12
	island_controls.get_node("Parameters/Generate").pressed.emit()
	cascade.tile_length = Vector2(50.0, 50.0)
	cascade.wind_speed = 4.0
	water.map_size = 256
	await process_frame
	water.mesh_quality = water.MeshQuality.HIGH
	water.updates_per_second = 50.0
	water.get_node("WaterSprayEmitter").visible = true
	camera.position = Vector3.ZERO
	camera.fov = 90.0
	scene._import_settings(settings_path)
	check(scene.status.text.begins_with("Settings imported:"), "settings import succeeds")
	check(not scene.music.playing and scene.mode == scene.Mode.AUDIO and scene.mode_selector.selected == scene.Mode.AUDIO, "import stops playback and restores the mode")
	check(scene.midi_path == settings_data.playback.midi_path and scene.audio_path == settings_data.playback.audio_path and scene.music.stream != null, "import reloads selected MIDI and WAV")
	check(is_equal_approx(scene.smoothing_slider.value, 3.2) and is_equal_approx(scene.strength_slider.value, 20.0), "import restores music response controls at maximum strength")
	check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(ambient_index)), 0.33) and is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(music_index)), 0.62), "import restores independent audio levels")
	check(mood.world.environment == mood.blend_environment and is_equal_approx(mood.blend_slider.value, 0.37) and mood.blend_value.text == "Custom" and mood.sun.light_color.is_equal_approx(custom_sun), "import restores a blend with custom sunlight")
	check(not island.visible and not island_controls.enabled.button_pressed and island.island_seed == 731 and is_equal_approx(island.radius, 65.0) and is_equal_approx(island.peak_height, 44.0), "import restores island settings and visibility")
	check(island.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == saved_island_vertices, "import regenerates the same island")
	check(island.resolution == 256 and is_equal_approx(island.width_scale, 1.5) and is_equal_approx(island.length_scale, 0.75) and is_equal_approx(island.coastline, 1.5) and is_equal_approx(island.roughness, 1.4) and is_equal_approx(island.fine_detail, 0.8), "import restores island shape and detail")
	check(island_controls.grass_picker.color.is_equal_approx(custom_grass) and is_equal_approx(island_controls.surface_input.value, 0.65), "import restores island appearance")
	check(cascade.tile_length.is_equal_approx(Vector2(77.0, 81.0)) and is_equal_approx(cascade.wind_speed, 12.5), "import restores advanced cascade parameters")
	check(is_equal_approx(cascade.displacement_scale, 0.7) and is_equal_approx(cascade.foam_amount, 2.3) and is_equal_approx(scene.baselines[0].displacement, 0.7), "import restores wave baselines")
	check(water.map_size == 128 and water.mesh_quality == water.MeshQuality.LOW and is_equal_approx(water.updates_per_second, 23.0) and not water.get_node("WaterSprayEmitter").visible, "import restores ocean rendering controls")
	check(is_equal_approx(scene.ocean_controls.draft.updates_per_second, 23.0) and not scene.ocean_controls.draft.sea_spray, "import synchronizes the advanced ocean controls")
	check(camera.position.is_equal_approx(Vector3(3.0, 11.0, -19.0)) and camera.rotation.is_equal_approx(Vector3(-0.2, 0.3, 0.0)) and is_equal_approx(camera.fov, 67.0) and is_equal_approx(camera._velocity, 8.0), "import restores the camera")
	scene.flight_controls.get_node("Actions/Options").pressed.emit()
	await process_frame
	check(is_equal_approx(scene.flight_controls.camera_fov.value, 67.0), "camera field-of-view control reflects an imported scene")
	scene.flight_controls.options.hide()
	scene._play()
	scene._stop()
	check(is_equal_approx(cascade.displacement_scale, 0.7) and is_equal_approx(cascade.foam_amount, 2.3), "imported wave baselines survive playback and stop")

	mood.sky_picker.color = custom_sky
	mood.sky_picker.color_changed.emit(custom_sky)
	scene._export_settings(settings_path)
	mood.blend_slider.value = 0.0
	scene._import_settings(settings_path)
	check(mood.world.environment.sky.sky_material is ProceduralSkyMaterial and mood.sky_picker.color.is_equal_approx(custom_sky), "custom procedural skies survive export and import")
	mood.preset.select(mood.Mood.ORIGINAL)
	mood.preset.item_selected.emit(mood.Mood.ORIGINAL)
	mood.sun_picker.color = custom_sun
	mood.sun_picker.color_changed.emit(custom_sun)
	scene._export_settings(settings_path)
	mood.blend_slider.value = 1.0
	scene._import_settings(settings_path)
	check(mood.world.environment == original_environment and mood.sun.light_color.is_equal_approx(custom_sun), "custom sunlight with the original panorama survives export and import")

	var legacy_data: Dictionary = settings_data.duplicate(true)
	legacy_data.version = 1
	legacy_data.erase("island")
	island_controls.enabled.button_pressed = true
	file = FileAccess.open(invalid_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy_data))
	file.close()
	scene._import_settings(invalid_path)
	check(scene.status.text.begins_with("Settings import failed:") and island.visible and island_controls.enabled.button_pressed, "unsupported old settings are rejected without changing the scene")
	var legacy_island: Dictionary = settings_data.duplicate(true)
	for field in scene.SettingsFile.ISLAND_DETAIL_FIELDS:
		legacy_island.island.erase(field)
	file = FileAccess.open(invalid_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy_island))
	file.close()
	scene._import_settings(invalid_path)
	check(scene.status.text.begins_with("Settings imported:") and island.resolution == 128 and is_equal_approx(island.width_scale, 1.0) and island_controls.grass_picker.color.is_equal_approx(island.DEFAULT_GRASS), "older version 2 island settings use original defaults")
	var before_invalid: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	file = FileAccess.open(invalid_path, FileAccess.WRITE)
	file.store_string("{not JSON")
	file.close()
	scene._import_settings(invalid_path)
	check(scene.status.text.begins_with("Settings import failed:") and scene.SettingsFile.new()._snapshot(scene) == before_invalid, "invalid JSON reports an error without applying settings")
	settings_data.playback.smoothing = 100.0
	file = FileAccess.open(invalid_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(settings_data))
	file.close()
	scene._import_settings(invalid_path)
	check(scene.status.text.begins_with("Settings import failed:") and scene.SettingsFile.new()._snapshot(scene) == before_invalid, "out-of-range settings are rejected atomically")
	settings_data.playback.smoothing = 3.25
	file = FileAccess.open(invalid_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(settings_data))
	file.close()
	scene._import_settings(invalid_path)
	check(scene.status.text.begins_with("Settings import failed:") and scene.SettingsFile.new()._snapshot(scene) == before_invalid, "values between slider increments are rejected rather than rounded")
	settings_data.playback.smoothing = 3.2
	settings_data.island.radius = 101.0
	file = FileAccess.open(invalid_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(settings_data))
	file.close()
	scene._import_settings(invalid_path)
	check(scene.status.text.begins_with("Settings import failed:") and scene.SettingsFile.new()._snapshot(scene) == before_invalid, "invalid island settings are rejected atomically")
	settings_data.island.radius = 65.0
	settings_data.island.resolution = 300
	file = FileAccess.open(invalid_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(settings_data))
	file.close()
	scene._import_settings(invalid_path)
	check(scene.status.text.begins_with("Settings import failed:") and scene.SettingsFile.new()._snapshot(scene) == before_invalid, "invalid island resolution is rejected atomically")
	settings_data.island.resolution = 256
	settings_data.island.erase("rock_color")
	file = FileAccess.open(invalid_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(settings_data))
	file.close()
	scene._import_settings(invalid_path)
	check(scene.status.text.begins_with("Settings import failed:") and scene.SettingsFile.new()._snapshot(scene) == before_invalid, "incomplete island detail settings are rejected atomically")
	settings_data.island.rock_color = [island.DEFAULT_ROCK.r, island.DEFAULT_ROCK.g, island.DEFAULT_ROCK.b]
	settings_data.playback.audio_path = "user://missing-waves1-settings.wav"
	file = FileAccess.open(invalid_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(settings_data))
	file.close()
	scene._import_settings(invalid_path)
	check(scene.status.text.begins_with("Settings import failed:") and scene.SettingsFile.new()._snapshot(scene) == before_invalid, "missing media is rejected without applying settings")
	scene._export_settings("user://missing-settings-directory-%d/settings.json" % scene.get_instance_id())
	check(scene.status.text.begins_with("Settings export failed:"), "export errors are reported")
	check(scene.get_node("Controls/Panel/Layout/SettingsButtons/Import").pressed.get_connections().size() == 1 and scene.import_settings_dialog.file_selected.get_connections().size() == 1, "Import settings button and dialog are connected")
	check(scene.get_node("Controls/Panel/Layout/SettingsButtons/Export").pressed.get_connections().size() == 1 and scene.export_settings_dialog.file_selected.get_connections().size() == 1 and scene.export_settings_dialog.file_mode == FileDialog.FILE_MODE_SAVE_FILE, "Export settings button and save dialog are connected")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(settings_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(invalid_path))
	var ambient_name: String = scene.ambient_bus
	var music_name: String = scene.music_bus
	scene.queue_free()
	await process_frame
	check(AudioServer.get_bus_index(ambient_name) == -1 and AudioServer.get_bus_index(music_name) == -1, "audio buses are removed when the scene closes")
	print("WAV/MIDI and live ocean integration: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
