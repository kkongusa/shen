extends SceneTree

const PreferencesFile = preload("res://preferences_file.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func _test_scene_defaults(folder: String) -> void:
	var path := folder.path_join("scene-preferences.cfg")
	var scene_path := folder.path_join("scene-baseline.json")
	var model := PreferencesFile.new()
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = path
	root.add_child(scene)
	await process_frame
	var settings = scene.general_settings
	check(scene.SettingsFile.new().export_settings(scene, scene_path).is_empty(), "prepare a different optional startup scene")
	settings.values.scene_file = scene_path
	settings.values.load_scene_on_start = true
	scene.flight_controls.duration.value = 91
	settings.default_buttons.flight.pressed.emit()
	settings.default_buttons.mood.pressed.emit()

	var camera = scene.ocean.get_node("Camera")
	var position := Vector3(23.512345, 12.001234, -31.123456)
	var rotation := Vector3(-0.2, 1.1, 0.0)
	camera.position = position
	camera.rotation = rotation
	scene.flight_controls.camera_fov.value = 67.0
	check(is_equal_approx(camera.fov, 67.0), "camera FOV control updates the scene before saving")
	camera._velocity = 8.0
	scene.island_controls.enabled.button_pressed = true
	scene.island_controls.radius_input.value = 73
	scene.island_controls.populate_input.button_pressed = false
	scene.island_controls.resolution_input.select(0)
	scene.island_controls._generate()
	scene.island_controls.radius_input.value = 90
	scene.flight_controls.duration.value = 45
	scene.record_mode.select(1)
	scene.resolution_choice.select(0)
	scene.fps_choice.select(1)
	scene.ambient_volume_slider.value = 0.17
	scene.get_node("WaterReceiver").set_volume(0.34)
	check(scene.weather.set_preset("winter_snow", 0.0).is_empty(), "select the saved weather")
	check(scene.weather.set_sun_direction(137.0).is_empty() and scene.weather.set_sun_elevation(8.0).is_empty(), "compose the saved sun")
	var moon = scene.weather.moon
	check(moon.set_enabled(true).is_empty() and moon.set_parameter("phase", 0.25).is_empty() and moon.set_parameter("direction", 77.0).is_empty(), "compose the saved Moon")
	check(moon.set_palette("Blood red").is_empty() and moon.set_parameter("softness", 2.0).is_empty(), "configure the saved lunar appearance")
	check(moon.start_motion("rise", 90.0, 0.4, true).is_empty(), "hold the Moon at the saved rise progress")
	var moon_elevation: float = moon.state.elevation
	var camera_settings: Dictionary = scene.SettingsFile.new()._snapshot(scene).camera
	settings.default_buttons.main.pressed.emit()
	var saved: Dictionary = model.load_preferences(path)
	check(saved.menus.keys() == ["scene"], "main Save as default replaces older menu overrides with a complete scene")
	check(is_equal_approx(saved.values.hail_water_volume, 0.34) and is_equal_approx(saved.menus.scene.playback.hail_water_volume, 0.34),
		"main scene defaults retain the current global splash volume")
	for field in ["position", "rotation"]:
		for i in 3:
			check(absf(float(saved.menus.scene.camera[field][i]) - float(camera_settings[field][i])) < 1e-10, "saved camera %s[%d] retains numeric precision" % [field, i])
	check(camera.position.is_equal_approx(position) and scene.get_node("Island").radius == 73, "saving leaves the current view intact and does not apply staged island edits")
	var original := FileAccess.get_file_as_bytes(path)
	camera.position.x = NAN
	settings.default_buttons.main.pressed.emit()
	check(scene.status.text.contains("Cannot save") and FileAccess.get_file_as_bytes(path) == original, "invalid scene state cannot overwrite the saved startup scene")
	camera.position = position
	var cached: Dictionary = settings.menu_defaults.duplicate(true)
	scene.preferences_path = folder.path_join("missing/scene-preferences.cfg")
	settings.default_buttons.main.pressed.emit()
	check(scene.status.text.contains("Cannot save") and FileAccess.get_file_as_bytes(path) == original and settings.menu_defaults == cached, "failed full-scene writes preserve both disk and cached defaults")
	scene.queue_free()
	await process_frame

	var restarted = load("res://waves1.tscn").instantiate()
	restarted.preferences_path = path
	root.add_child(restarted)
	await process_frame
	var restored_camera = restarted.ocean.get_node("Camera")
	check(restored_camera.position.is_equal_approx(position) and restored_camera.rotation.is_equal_approx(rotation) and is_equal_approx(restored_camera.fov, 67.0) and is_equal_approx(restored_camera._velocity, 8.0), "main defaults restore the manually composed camera position, orientation, FOV and speed on restart")
	check(restarted.get_node("Island").visible and restarted.get_node("Island").radius == 73 and restarted.flight_controls.duration.value == 45, "main defaults restore the visible island and replace stale per-menu choices")
	check(restarted.weather.enabled and restarted.weather.preset == "winter_snow" and is_equal_approx(restarted.weather.sun_heading(), 137.0) and is_equal_approx(restarted.weather.current_look().elevation, 8.0), "main defaults restore weather and sun composition over a different startup JSON")
	var restored_moon = restarted.weather.moon
	check(restored_moon.state.enabled and is_equal_approx(restored_moon.state.phase, 0.25) and is_equal_approx(restored_moon.state.direction, 77.0) and is_equal_approx(restored_moon.state.elevation, moon_elevation), "main defaults restore lunar phase and position")
	check(restored_moon.state.held and is_equal_approx(restored_moon.state.elapsed, 36.0) and is_equal_approx(restored_moon.state.softness, 2.0) and restored_moon.color_for("color").is_equal_approx(restored_moon.PALETTES["Blood red"]), "main defaults restore Moon appearance and held motion progress")
	check(restarted.record_mode.selected == 1 and restarted.resolution_choice.selected == 0 and restarted.fps_choice.selected == 1, "main defaults also retain recording configuration")
	check(is_equal_approx(restarted.get_node("WaterReceiver").volume, 0.34), "main scene defaults restore splash volume")
	check(not restarted.music.playing and not restarted.get_node("Clouds").any_active() and not restarted.auto_flight.active and restarted.recorder.state == restarted.recorder.State.IDLE, "complete scene defaults never restart music, MIDI, camera flight or recording")
	restarted.flight_controls.duration.value = 64
	restarted.general_settings.default_buttons.flight.pressed.emit()
	restarted.general_settings.pressed.emit()
	restarted.general_settings.fields.ambient_volume.value = 0.21
	restarted.general_settings.fields.hail_water_volume.value = 0.62
	restarted.general_settings.dialog.confirmed.emit()
	saved = model.load_preferences(path)
	restarted.queue_free()
	await process_frame
	var overridden = load("res://waves1.tscn").instantiate()
	overridden.preferences_path = path
	root.add_child(overridden)
	await process_frame
	check(overridden.flight_controls.duration.value == 64 and overridden.ocean.get_node("Camera").position.is_equal_approx(position) and overridden.weather.enabled and is_equal_approx(overridden.ambient_volume_slider.value, 0.21), "later menu and general-volume saves override only their portion of the startup scene")
	check(is_equal_approx(overridden.get_node("WaterReceiver").volume, 0.62),
		"later general splash defaults update the saved startup scene")
	overridden.queue_free()
	await process_frame
	saved.menus.scene.playback.midi_path = folder.path_join("unavailable.mid")
	saved.menus.scene.playback.audio_path = folder.path_join("unavailable.wav")
	check(model.save_preferences(path, saved.values, saved.menus).is_empty(), "prepare a startup scene whose selected media have moved")
	var missing = load("res://waves1.tscn").instantiate()
	missing.preferences_path = path
	root.add_child(missing)
	await process_frame
	check(missing.status.text.contains("Cannot load saved scene MIDI") and missing.status.text.contains("Cannot load saved scene WAV") and missing.ocean.get_node("Camera").position.is_equal_approx(position) and missing.weather.enabled, "unavailable media warn explicitly without losing the saved view or weather")
	missing.queue_free()
	await process_frame
	var broken := ConfigFile.new()
	check(broken.load(path) == OK, "read the saved startup scene fixture")
	broken.set_value("general", "menus", {"scene": "{broken"})
	check(broken.save(path) == OK and model.load_preferences(path).get("error", "").contains("Invalid saved scene JSON"), "malformed startup scene JSON produces an explicit preferences error")


func _run() -> void:
	var folder := ProjectSettings.globalize_path("user://menu defaults %d" % Time.get_ticks_usec())
	check(DirAccess.make_dir_recursive_absolute(folder) == OK, "create isolated menu fixtures")
	await _test_scene_defaults(folder)
	var path := folder.path_join("preferences.cfg")
	var scene_path := folder.path_join("startup.json")
	var model := PreferencesFile.new()
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = path
	root.add_child(scene)
	await process_frame
	var settings = scene.general_settings
	check(settings.default_buttons.size() == 13, "key menus each offer a Save as default button")

	scene.flight_controls.duration.value = 91
	scene.flight_controls.speed.value = 1.25
	scene.flight_controls.clearance.value = 5
	scene.flight_controls.smooth_dome.button_pressed = true
	scene.flight_controls.preset.select(3)
	settings.default_buttons.flight.pressed.emit()
	check(model.load_preferences(path).menus.has("flight") and not model.load_preferences(path).menus.has("mood"), "flight saves only its own menu and the custom button is wired correctly")

	var controls = scene.xylophone_controls
	controls.enabled.button_pressed = true
	controls.sound.select(1)
	controls.sound.item_selected.emit(1)
	controls.height.value = 5
	controls.volume.value = 0.4
	controls.show_labels.button_pressed = false
	var cloud_controls = scene.cloud_controls
	scene.xylophone.global_rotation.y = deg_to_rad(-37.0)
	cloud_controls._create()
	check(cloud_controls.emitter().place_above_target().is_empty(), "calibrate the cloud's independent spatial launch map")
	cloud_controls.midi_aimed.button_pressed = true
	cloud_controls.ignore_velocity.button_pressed = true
	cloud_controls.midi_drums.button_pressed = true
	cloud_controls.midi_loop.button_pressed = true
	cloud_controls.midi_custom_silence.button_pressed = true
	cloud_controls.midi_before.value = 0.3
	cloud_controls.midi_after.value = 0.4
	cloud_controls.drop_height.value = 6.5
	controls.octaves.select(5)
	controls.octaves.item_selected.emit(5)
	controls.notes.select(controls.notes.get_item_index(79 - scene.xylophone.FIRST_NOTE))
	controls.notes.item_selected.emit(controls.notes.selected)
	var score_path := ProjectSettings.globalize_path("res://demo.mid")
	check(cloud_controls.emitter().load_file(score_path).is_empty(), "load a cloud score without starting it")
	settings.default_buttons.instrument.pressed.emit()
	var saved: Dictionary = model.load_preferences(path)
	check(saved.menus.instruments[0].enabled and saved.menus.instruments[0].sound == 1 and saved.menus.flight.duration == 91, "instrument collection defaults preserve sound settings without claiming cloud MIDI settings")

	scene.record_mode.select(1)
	scene.resolution_choice.select(0)
	scene.fps_choice.select(1)
	settings.default_buttons.recording.pressed.emit()
	scene.mood.preset.select(1)
	scene.mood.preset.item_selected.emit(1)
	settings.default_buttons.mood.pressed.emit()
	scene.island_controls.radius_input.value = 73
	scene.island_controls.height_input.value = 46
	scene.island_controls.ridges_input.value = 0.65
	scene.island_controls.resolution_input.select(0)
	scene.island_controls.populate_input.button_pressed = false
	var old_radius: float = scene.get_node("Island").radius
	settings.default_buttons.island_assets.pressed.emit()
	saved = model.load_preferences(path)
	check(saved.menus.island.radius == 73 and is_equal_approx(saved.menus.island.ridges, 0.65) and scene.get_node("Island").radius == old_radius, "island saves edited terrain and asset choices without requiring or triggering Generate")
	scene.ripple_controls.strength.value = 0.9
	scene.ripple_controls.radius.value = 1.4
	settings.default_buttons.ripples.pressed.emit()
	scene.cloud_controls.size_inputs[0].value = 16
	scene.cloud_controls.brightness.value = 3.4
	settings.default_buttons.clouds.pressed.emit()
	settings.default_buttons.instrument.pressed.emit()
	scene.smoothing_slider.value = 2.7
	scene.strength_slider.value = 1.4
	scene.ambient_volume_slider.value = 0.17
	scene.music_volume_slider.value = 0.65
	# Older Shen versions saved playback only from the main header.
	settings.menu_defaults.main = {"playback": scene.SettingsFile.new()._snapshot(scene).playback}
	settings.values.ambient_volume = scene.ambient_volume_slider.value
	settings.values.music_volume = scene.music_volume_slider.value
	check(model.save_preferences(path, settings.values, settings.menu_defaults).is_empty(), "prepare legacy playback-only main defaults")
	saved = model.load_preferences(path)
	check(saved.menus.size() == 7 and saved.menus.island.radius == 73 and saved.menus.clouds.size() == 1, "legacy main defaults coexist with independent menu snapshots")
	settings.pressed.emit()
	settings.fields.midi_directory.text = folder
	settings.fields.ambient_volume.value = 0.21
	await process_frame
	settings.dialog.confirmed.emit()
	await process_frame
	saved = model.load_preferences(path)
	check(saved.menus.flight.duration == 91 and saved.menus.main.playback.ambient_volume == 0.21, "general settings preserve menu defaults and keep shared volume defaults synchronized")

	var original := FileAccess.get_file_as_bytes(path)
	scene.preferences_path = folder.path_join("missing/preferences.cfg")
	scene.flight_controls.duration.value = 95
	settings.default_buttons.flight.pressed.emit()
	check(scene.status.text.contains("Cannot save") and settings.menu_defaults.flight.duration == 91 and FileAccess.get_file_as_bytes(path) == original, "write failure preserves both existing disk defaults and cached menu defaults")
	scene.preferences_path = path
	scene.take_capture.active = true
	settings.default_buttons.flight.pressed.emit()
	check(scene.status.text.contains("Stop recording") and FileAccess.get_file_as_bytes(path) == original, "capture guards prevent saving an unstable scene")
	scene.take_capture.active = false

	scene.smoothing_slider.value = 7
	scene.mood.preset.select(0)
	scene.mood.preset.item_selected.emit(0)
	scene.cloud_controls.brightness.value = 8
	check(scene.SettingsFile.new().export_settings(scene, scene_path).is_empty(), "create a deliberately different startup scene")
	var values: Dictionary = saved.values
	values.scene_file = scene_path
	values.load_scene_on_start = true
	check(model.save_preferences(path, values, saved.menus).is_empty(), "save startup JSON alongside menu-specific overrides")
	scene.queue_free()
	await process_frame

	var restarted = load("res://waves1.tscn").instantiate()
	restarted.preferences_path = path
	root.add_child(restarted)
	await process_frame
	check(is_equal_approx(restarted.smoothing_slider.value, 2.7) and is_equal_approx(restarted.ambient_volume_slider.value, 0.21), "saved main defaults override a startup JSON's different values")
	check(restarted.mood.preset.selected == 1, "saved lighting restores independently")
	check(restarted.get_node("Island").radius == 73 and is_equal_approx(restarted.get_node("Island").ridges, 0.65) and not restarted.get_node("Island").populate_enabled, "pending island settings become the actual generated island on restart")
	check(restarted.flight_controls.duration.value == 91 and restarted.flight_controls.preset.selected == 3 and restarted.flight_controls.smooth_dome.button_pressed, "flight settings restore without starting a flight")
	check(is_equal_approx(restarted.ripple_controls.strength.value, 0.9) and is_equal_approx(restarted.ripple_controls.radius.value, 1.4), "ripple settings restore")
	check(restarted.get_node("Clouds").objects.size() == 1 and is_equal_approx(restarted.get_node("Clouds").configurations[0].light_energy, 3.4), "saved cloud objects and their lights return")
	var restored: Node = restarted.get_node("Clouds").emitters[0]
	check(restored.cloud.global_basis.is_equal_approx(restarted.xylophone.global_basis) and restored.launch_basis.is_equal_approx(restored.cloud.global_basis), "cloud defaults restore the aligned cloud orientation and its calibrated frame")
	check(restored.cloud == restarted.get_node("Clouds").objects[0] and restored.instrument == restarted.xylophone, "saved cloud MIDI reconnects to its target instrument")
	check(restored.launch_map.size() == 88 and restored.launch_map[60].is_equal_approx(restarted.xylophone.launch_points()[60]), "saved cloud calibration and receiver pose restore as independent matching geometry")
	check(restored.aimed_trajectories and restarted.cloud_controls.midi_aimed.button_pressed, "an explicitly chosen trajectory mode persists in cloud defaults and its checkbox")
	check(restarted.xylophone.enabled and restarted.xylophone.sound_bank == 1 and restarted.xylophone.drop_height == 5 and not restarted.xylophone.note_labels_visible, "instrument enabled state, timbre, height and labels restore")
	check(restored.ignore_velocity and restarted.cloud_controls.ignore_velocity.button_pressed and restored.drop_height == 6.5, "cloud velocity override and drop clearance restore")
	check(restored.path == score_path and restored.include_percussion and restarted.xylophone_controls.notes.get_selected_id() == 79 - restarted.xylophone.FIRST_NOTE, "cloud MIDI selection, percussion and instrument note picker restore")
	check(restored.loop_enabled and restored.custom_silence and is_equal_approx(restored.silence_before, 0.3) and is_equal_approx(restored.silence_after, 0.4), "saved cloud loop and silence choices restore without starting playback")
	check(restarted.record_mode.selected == 1 and restarted.resolution_choice.selected == 0 and restarted.fps_choice.selected == 1, "recording defaults restore")
	check(not restarted.music.playing and not restarted.get_node("Clouds").any_active() and restarted.get_node("Hail").bodies.is_empty() and not restarted.auto_flight.active and restarted.recorder.state == restarted.recorder.State.IDLE, "restart does not resume music, hail, camera flight or recording")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		restarted.xylophone_controls.pressed.emit()
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0].path_join("save-menu-defaults.png")) == OK, "capture menu save button evidence")
		restarted.xylophone_controls.dialog.hide()
		await process_frame

	var saved_pad = restarted.get_node("Drum")
	saved_pad.global_transform = restarted.xylophone.global_transform
	check(saved_pad.set_enabled(true).is_empty() and restarted.xylophone.set_enabled(false).is_empty(), "enable a separate drum instance for saved defaults")
	var saved_receiver_position: Vector3 = restarted.xylophone.global_position + Vector3(1, 0.3, 2)
	restarted.xylophone.move_receiver(saved_receiver_position)
	saved_pad.move_receiver(saved_receiver_position)
	restarted.general_settings.default_buttons.instrument.pressed.emit()
	saved = model.load_preferences(path)
	saved.menus.flight.duration = -20
	check(model.save_preferences(path, saved.values, saved.menus).is_empty(), "prepare a malformed saved menu")
	restarted.queue_free()
	await process_frame
	var invalid = load("res://waves1.tscn").instantiate()
	invalid.preferences_path = path
	root.add_child(invalid)
	await process_frame
	check(invalid.status.text.contains("Cannot restore flight") and invalid.flight_controls.duration.value == 95 and invalid.mood.preset.selected == 1, "an invalid menu warns and leaves that menu at its scene baseline without blocking valid defaults")
	check(invalid.get_node("Drum").enabled and not invalid.xylophone.enabled and invalid.get_node("Drum").global_position.is_equal_approx(saved_receiver_position) and not invalid.get_node("Clouds").emitters[0].launch_map[60].is_equal_approx(invalid.xylophone.launch_points()[60]), "receiver mode and moved pose restore without dragging the saved cloud launch map along")
	invalid.general_settings.pressed.emit()
	invalid.general_settings.reset_button.pressed.emit()
	await process_frame
	invalid.general_settings.dialog.confirmed.emit()
	await process_frame
	check(model.load_preferences(path).menus.is_empty(), "restoring standard defaults clears saved menu overrides")
	invalid.queue_free()
	await process_frame
	var standard = load("res://waves1.tscn").instantiate()
	standard.preferences_path = path
	root.add_child(standard)
	await process_frame
	check(not standard.xylophone.enabled and standard.mood.preset.selected == 0 and standard.general_settings.menu_defaults.is_empty(), "cleared defaults remain cleared on the next restart")
	standard.queue_free()
	await process_frame
	var missing_score: Array = saved.menus.clouds.duplicate(true)
	missing_score[0].midi.file = folder.path_join("unavailable.mid")
	check(model.save_preferences(path, PreferencesFile.DEFAULTS, {"clouds": missing_score}).is_empty(), "prepare a cloud whose external MIDI has moved")
	var missing = load("res://waves1.tscn").instantiate()
	missing.preferences_path = path
	root.add_child(missing)
	await process_frame
	check(missing.status.text.contains("not found") and missing.get_node("Clouds").objects.size() == 1 and missing.get_node("Clouds").emitters[0].path.is_empty() and missing.get_node("Clouds").emitters[0].selected_path == missing_score[0].midi.file and not missing.get_node("Clouds").any_active(), "missing external scores warn while preserving the cloud and requested path without playback")
	missing.queue_free()
	await process_frame
	root.content_scale_factor = 1.0
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)
	print("Saved menu defaults: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
