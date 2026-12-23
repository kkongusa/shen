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
	var folder := ProjectSettings.globalize_path("user://preferences test %d" % Time.get_ticks_usec())
	check(DirAccess.make_dir_recursive_absolute(folder.path_join("MIDI files")) == OK, "create isolated preferences fixtures")
	var config_path := folder.path_join("preferences.cfg")
	var json_path := folder.path_join("my scene.json")
	var model := PreferencesFile.new()
	check(model.load_preferences(config_path).values == PreferencesFile.DEFAULTS, "first launch preserves existing application defaults")
	var invalid := PreferencesFile.DEFAULTS.duplicate()
	invalid.ui_scale = 1.05
	check(not model.validate(invalid).is_empty(), "off-step numeric preferences are rejected")
	invalid.ui_scale = 1.0
	invalid.note_labels = "yes"
	check(not model.validate(invalid).is_empty(), "invalid checkbox values are rejected")
	check(not model.save_preferences(folder.path_join("missing/preferences.cfg"), PreferencesFile.DEFAULTS).is_empty(), "write errors are explicit")

	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = config_path
	root.add_child(scene)
	await process_frame
	var settings = scene.general_settings
	settings.pressed.emit()
	await process_frame
	check(settings.dialog.visible and settings.icon != null, "a gear button opens the general settings dialog")
	scene.smoothing_slider.value = 4.2
	check(scene.SettingsFile.new().export_settings(scene, json_path).is_empty(), "create a real scene JSON for the default import")
	scene.smoothing_slider.value = 1.5
	settings.picker_field = "scene_file"
	settings.picker.file_selected.emit(json_path)
	check(settings.fields.scene_file.text == json_path and is_equal_approx(scene.smoothing_slider.value, 1.5), "choosing a default JSON does not import it immediately")
	var data := PreferencesFile.DEFAULTS.duplicate()
	data.merge({
		"midi_directory": folder.path_join("MIDI files"), "audio_directory": folder,
		"output_directory": folder, "scene_file": json_path, "ui_scale": 1.1,
		"ambient_volume": 0.23, "music_volume": 0.45, "sound_bank": 1,
		"instrument_volume": 0.55, "drop_height": 6.0, "note_labels": false,
		"record_mode": 1, "resolution": 0, "frame_rate": 1,
	}, true)
	settings._fill(data)
	await process_frame
	settings.dialog.confirmed.emit()
	await process_frame
	check(not settings.dialog.visible and model.load_preferences(config_path).values == data, "Save and apply atomically persists the whole form")
	check(scene.midi_dialog.current_dir == data.midi_directory and scene.cloud_controls.midi_dialog.current_dir == data.midi_directory, "both MIDI pickers use the configured folder")
	check(scene.audio_dialog.current_dir == folder and scene.import_settings_dialog.current_path == json_path, "WAV and scene import pickers use their configured defaults")
	check(scene.record_dialog.current_dir == folder and scene.record_dialog.current_file == "ocean.mp4" and scene.take_save_dialog.current_file == "ocean-take.json", "output paths apply without losing suggested save filenames")
	check(is_equal_approx(root.content_scale_factor, 1.1) and is_equal_approx(scene.ambient_volume_slider.value, 0.23), "UI and audio defaults apply immediately")
	check(not scene.xylophone.enabled and scene.xylophone.sound_bank == 1 and scene.xylophone.drop_height == 6 and not scene.xylophone.note_labels_visible, "instrument defaults apply without secretly enabling it")
	check(scene.record_mode.selected == 1 and scene.resolution_choice.selected == 0 and scene.fps_choice.selected == 1, "recording defaults update the actual export controls")
	settings.pressed.emit()
	settings.fields.drop_height.value = 8.0
	settings.dialog.get_cancel_button().pressed.emit()
	await process_frame
	check(scene.xylophone.drop_height == 6.0 and model.load_preferences(config_path).values.drop_height == 6.0, "Cancel discards edits without changing live or saved defaults")
	settings.pressed.emit()
	settings.tabs.current_tab = 1
	await process_frame
	var pending_edit: LineEdit = settings.fields.drop_height.get_line_edit()
	pending_edit.grab_focus()
	pending_edit.text = "7.5"
	settings.dialog.confirmed.emit()
	await process_frame
	check(scene.xylophone.drop_height == 7.5, "Save commits an in-progress numeric edit")
	settings.pressed.emit()
	settings._fill(data)
	await process_frame
	settings.dialog.confirmed.emit()
	await process_frame
	settings.pressed.emit()
	settings.fields.midi_directory.text = folder.path_join("not here")
	settings.dialog.confirmed.emit()
	check(settings.dialog.visible and settings.message.text.contains("Folder not found") and model.load_preferences(config_path).values == data, "invalid paths leave the saved configuration and live session unchanged")
	settings._fill(data)
	await process_frame
	scene.cloud_controls._create()
	scene.cloud_controls.emitter().active = true
	settings.dialog.confirmed.emit()
	check(settings.message.text.contains("Stop recording") and model.load_preferences(config_path).values == data, "preferences cannot change an active MIDI trajectory")
	scene.cloud_controls.emitter().active = false
	settings._fill(PreferencesFile.DEFAULTS)
	await process_frame
	settings.dialog.confirmed.emit()
	await process_frame
	check(scene.midi_dialog.current_dir.trim_suffix("/") == ProjectSettings.globalize_path("res://").trim_suffix("/") and scene.import_settings_dialog.current_file.is_empty(), "restoring standard defaults clears configured picker paths")
	data.load_scene_on_start = true
	check(model.save_preferences(config_path, data).is_empty(), "enable explicit startup scene import")
	scene.queue_free()
	await process_frame

	var restarted = load("res://waves1.tscn").instantiate()
	restarted.preferences_path = config_path
	root.add_child(restarted)
	await process_frame
	check(is_equal_approx(restarted.smoothing_slider.value, 4.2), "a new session imports the configured scene JSON only when requested")
	check(restarted.xylophone.drop_height == 6 and restarted.xylophone.sound_bank == 1 and restarted.resolution_choice.selected == 0, "personal defaults survive a new session and scene import")
	check(is_equal_approx(restarted.ambient_volume_slider.value, 0.1), "scene-specific volumes intentionally override startup volume defaults")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		restarted.general_settings.pressed.emit()
		for index in 3:
			restarted.general_settings.tabs.current_tab = index
			await process_frame
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(args[0].path_join("general-settings-%d.png" % index)) == OK, "capture the actual preferences UI")
		restarted.general_settings.dialog.hide()
		await process_frame
	DirAccess.remove_absolute(data.midi_directory)
	restarted.general_settings.initialize()
	check(restarted.status.text.contains("unavailable") and restarted.xylophone.drop_height == 6, "missing removable folders warn without discarding other preferences")
	var file := FileAccess.open(json_path, FileAccess.WRITE)
	file.store_string("{not JSON}")
	file.close()
	restarted.general_settings.initialize()
	check(restarted.status.text.contains("Startup scene import failed"), "startup JSON errors are visible rather than silently ignored")
	var config := ConfigFile.new()
	config.set_value("general", "version", 99)
	check(config.save(config_path) == OK and model.load_preferences(config_path).has("error"), "unsupported preference versions report an error")
	restarted.general_settings.initialize()
	check(restarted.status.text.contains("Unsupported preferences"), "unreadable preferences surface an actionable startup message")
	restarted.queue_free()
	await process_frame
	root.content_scale_factor = 1.0
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)
	print("General preferences: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
