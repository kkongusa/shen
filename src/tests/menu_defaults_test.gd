extends SceneTree

const PreferencesFile = preload("res://preferences_file.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var folder := ProjectSettings.globalize_path("user://menu defaults %d" % Time.get_ticks_usec())
	check(DirAccess.make_dir_recursive_absolute(folder) == OK, "create isolated menu fixtures")
	var path := folder.path_join("preferences.cfg")
	var scene_path := folder.path_join("startup.json")
	var model := PreferencesFile.new()
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = path
	root.add_child(scene)
	await process_frame
	var settings = scene.general_settings
	check(settings.default_buttons.size() == 9, "key menus each offer a Save as default button")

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
	var score_path := ProjectSettings.globalize_path("res://demo.mid")
	check(cloud_controls.emitter().load_file(score_path).is_empty(), "load a cloud score without starting it")
	settings.default_buttons.instrument.pressed.emit()
	var saved: Dictionary = model.load_preferences(path)
	check(saved.values.instrument_enabled and saved.values.sound_bank == 1 and saved.values.score_file.is_empty() and saved.menus.flight.duration == 91, "instrument defaults preserve sound settings without claiming cloud MIDI settings")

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
	settings.default_buttons.main.pressed.emit()
	saved = model.load_preferences(path)
	check(saved.menus.size() == 6 and saved.menus.island.radius == 73 and saved.menus.clouds.size() == 1, "saving main defaults preserves all independent menu snapshots")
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

	check(restarted.xylophone.set_receiver_kind(true).is_empty(), "choose the drum receiver for saved defaults")
	var saved_receiver_position: Vector3 = restarted.xylophone.global_position + Vector3(1, 0.3, 2)
	restarted.xylophone.move_receiver(saved_receiver_position)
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
	check(model.load_preferences(path).menus.is_empty() and not model.load_preferences(path).values.instrument_enabled, "restoring standard defaults clears saved menu overrides")
	invalid.queue_free()
	await process_frame
	var standard = load("res://waves1.tscn").instantiate()
	standard.preferences_path = path
	root.add_child(standard)
	await process_frame
	check(not standard.xylophone.enabled and standard.mood.preset.selected == 0 and standard.general_settings.menu_defaults.is_empty(), "cleared defaults remain cleared on the next restart")
	standard.queue_free()
	await process_frame
	var missing_cloud := PreferencesFile.DEFAULTS.duplicate()
	missing_cloud.hail_cloud = "missing-cloud"
	check(model.save_preferences(path, missing_cloud).is_empty(), "prepare a saved cloud choice whose scene clouds are missing")
	var unavailable = load("res://waves1.tscn").instantiate()
	unavailable.preferences_path = path
	root.add_child(unavailable)
	await process_frame
	check(unavailable.status.text.contains("Default cloud MIDI") and unavailable.status.text.contains("unavailable") and unavailable.get_node("Clouds").objects.is_empty() and not unavailable.get_node("Clouds").any_active(), "missing saved clouds warn without secretly creating an emitter or starting playback")
	unavailable.queue_free()
	await process_frame
	var legacy := PreferencesFile.DEFAULTS.duplicate()
	legacy.score_file = score_path
	legacy.instrument_enabled = true
	legacy.ignore_midi_velocity = true
	legacy.midi_loop = true
	legacy.silence_before = 0.3
	check(model.save_preferences(path, legacy).is_empty(), "prepare pre-cloud instrument MIDI defaults")
	var migrated = load("res://waves1.tscn").instantiate()
	migrated.preferences_path = path
	root.add_child(migrated)
	await process_frame
	var migrated_clouds = migrated.get_node("Clouds")
	check(migrated_clouds.emitters.size() == 1 and migrated_clouds.emitters[0].path == score_path and migrated_clouds.emitters[0].ignore_velocity and migrated_clouds.emitters[0].loop_enabled and not migrated_clouds.any_active(), "legacy Above bars MIDI settings migrate to a real cloud without starting playback")
	migrated.general_settings.default_buttons.clouds.pressed.emit()
	check(model.load_preferences(path).menus.clouds[0].midi.file == score_path and model.load_preferences(path).values.score_file.is_empty(), "saving migrated cloud defaults replaces legacy instrument MIDI ownership")
	var migrated_snapshot: Array = migrated_clouds.settings_snapshot()
	migrated_snapshot[0].erase("midi")
	legacy.hail_cloud = migrated_snapshot[0].id
	check(model.save_preferences(path, legacy, {"clouds": migrated_snapshot}).is_empty(), "prepare a legacy selected cloud and instrument-owned MIDI defaults")
	migrated.queue_free()
	await process_frame
	var rebound = load("res://waves1.tscn").instantiate()
	rebound.preferences_path = path
	root.add_child(rebound)
	await process_frame
	check(rebound.get_node("Clouds").objects.size() == 1 and rebound.get_node("Clouds").emitters[0].path == score_path and rebound.get_node("Clouds").emitters[0].ignore_velocity, "legacy MIDI migrates to the matching saved cloud rather than creating a duplicate")
	var missing_score: Array = rebound.get_node("Clouds").settings_snapshot()
	missing_score[0].midi.file = folder.path_join("unavailable.mid")
	check(model.save_preferences(path, PreferencesFile.DEFAULTS, {"clouds": missing_score}).is_empty(), "prepare a cloud whose external MIDI has moved")
	rebound.queue_free()
	await process_frame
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
