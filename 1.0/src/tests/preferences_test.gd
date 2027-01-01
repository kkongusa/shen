extends SceneTree

const PreferencesFile = preload("res://preferences_file.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func hail_appearance(scene: Node) -> void:
	var hail = scene.get_node("Hail")
	var ui = scene.general_settings
	var stone: RigidBody3D = hail.spawn(Vector3(0, 40, 0), Vector3(1, -2, 3), 100)
	stone.freeze = true
	var pose := stone.global_transform
	var velocity := stone.linear_velocity
	var mass := stone.mass
	ui.fields.hail_brightness.value = 0.01
	ui.fields.hail_size.value = 10.0
	ui.fields.hail_color.color = Color(0.1, 0.8, 0.2)
	ui.fields.hail_color.color_changed.emit(ui.fields.hail_color.color)
	check(is_equal_approx(hail.ice_material.emission_energy_multiplier, 0.01) and hail.ice_material.emission.is_equal_approx(Color(0.1, 0.8, 0.2)), "hail controls immediately apply faint colored emission")
	check(is_equal_approx(hail.ice_mesh.radius, hail.RADIUS * 10.0) and is_equal_approx(hail.ice_shape.radius, hail.RADIUS)
		and stone.global_transform == pose and stone.linear_velocity == velocity and stone.mass == mass,
		"enlarging hail changes only its mesh, not collision shape, trajectory or impact mass")
	hail.release(stone)
	var reused: RigidBody3D = hail.spawn(Vector3(0, 40, 0))
	reused.freeze = true
	check(reused == stone and reused.get_child(1).material_override == hail.ice_material and reused.get_child(1).mesh == hail.ice_mesh, "reused hail keeps the shared appearance")
	hail.release(reused)
	var before: Dictionary = hail.appearance.duplicate(true)
	for change in [{"brightness": NAN}, {"brightness": INF}, {"brightness": -0.01}, {"brightness": 16.01}, {"brightness": 0.001},
		{"size": 0.0}, {"size": 10.05}, {"size": 1.01}, {"color": [1.0, -0.1, 0.0]}, {"color": [0.0, NAN, 0.0]}, {"color": "white"}]:
		var invalid: Dictionary = before.duplicate(true)
		invalid.merge(change, true)
		check(not hail.apply_appearance(invalid).is_empty() and hail.appearance == before, "invalid hail appearance is rejected without partial changes: " + str(change))
		var defaults := PreferencesFile.DEFAULTS.duplicate(true)
		for key in change:
			defaults["hail_" + key] = change[key]
		check(not PreferencesFile.new().validate(defaults, false).is_empty(), "invalid hail defaults are rejected")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(128, 128)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color.BLACK
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	viewport.add_child(environment)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1.0
	camera.position.z = 3.0
	viewport.add_child(camera)
	var surface := MeshInstance3D.new()
	surface.mesh = hail.ice_mesh
	surface.material_override = hail.ice_material
	viewport.add_child(surface)
	var areas := []
	for sample in [{"brightness": 0.0, "size": 1.0}, {"brightness": 2.0, "size": 1.0}, {"brightness": 2.0, "size": 3.0}]:
		ui.fields.hail_brightness.value = sample.brightness
		ui.fields.hail_size.value = sample.size
		for frame in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		var area := 0
		for y in 128:
			for x in 128:
				if image.get_pixel(x, y).get_luminance() > 0.03:
					area += 1
		areas.append(area)
		if sample.brightness > 0:
			var color := image.get_pixel(64, 64)
			check(color.g > 0.1 and color.g > color.r * 2.0 and color.g > color.b * 2.0, "hail renders its selected glow color without external lighting")
	print("Night hail visible pixels (unlit / glowing / enlarged): ", areas)
	check(areas[0] == 0 and areas[1] > 100 and areas[2] > areas[1] * 4, "glow makes hail visible in darkness and size visibly enlarges it")
	surface.visible = false
	var comet: MeshInstance3D = hail._new_comet_mesh()
	comet.reparent(viewport, false)
	hail._position_comet(comet, Vector3(0, -0.4, 0), Vector3.UP, 0.8)
	for frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var comet_image := viewport.get_texture().get_image()
	var comet_pixels := 0
	for y in 128:
		for x in 128:
			if comet_image.get_pixel(x, y).get_luminance() > 0.03:
				comet_pixels += 1
	check(comet_pixels > 100, "the comet tail actually renders in darkness")
	viewport.queue_free()
	await process_frame
	for operation in ["capture", "export", "record", "replay"]:
		match operation:
			"capture": scene.take_capture.active = true
			"export": scene.offline_export.active = true
			"record": scene.recorder.state = scene.recorder.State.RECORDING
			"replay": hail.replaying = true
		ui._process(0.0)
		check(ui.fields.hail_color.disabled and ui.fields.hail_comet.disabled and not ui.fields.hail_brightness.editable and not ui.fields.hail_size.editable, "hail appearance controls lock during " + operation)
		ui.fields.hail_brightness.value = 4.0
		check(hail.appearance.brightness == 2.0 and ui.fields.hail_brightness.value == 2.0 and ui.message.text.contains("locked"), "locked hail changes are refused and the control is restored")
		match operation:
			"capture": scene.take_capture.active = false
			"export": scene.offline_export.active = false
			"record": scene.recorder.state = scene.recorder.State.IDLE
			"replay": hail.replaying = false
		ui._process(0.0)
	check(not ui.fields.hail_color.disabled and not ui.fields.hail_comet.disabled and ui.fields.hail_brightness.editable and ui.fields.hail_size.editable, "hail controls unlock after capture operations")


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
	invalid.load_scene_on_start = "yes"
	check(not model.validate(invalid).is_empty(), "invalid checkbox values are rejected")
	for change in [{"quiet_threshold_db": -91.0}, {"quiet_threshold_db": NAN}, {"quiet_hold_seconds": 0.01}, {"quiet_hold_seconds": 0.12}, {"full_ring_out": 1}]:
		var invalid_tail := PreferencesFile.DEFAULTS.duplicate()
		invalid_tail.merge(change, true)
		check(not model.validate(invalid_tail).is_empty(), "invalid quiet-tail preferences are rejected: " + str(change))
	for volume in [-0.01, 1.01, INF, 0.123]:
		var invalid_volume := PreferencesFile.DEFAULTS.duplicate()
		invalid_volume.hail_water_volume = volume
		check(not model.validate(invalid_volume, false).is_empty(), "invalid water splash volume preferences are rejected")
	var legacy_path := folder.path_join("legacy.cfg")
	var legacy := ConfigFile.new()
	legacy.set_value("general", "version", 2)
	check(legacy.save(legacy_path) == OK and model.load_preferences(legacy_path).values.hail_water_volume == 0.7,
		"older preferences retain the original water splash volume")
	check(model.load_preferences(legacy_path).values.hail_brightness == 0.0 and model.load_preferences(legacy_path).values.hail_size == 1.0,
		"older preferences retain the original unlit hail size")
	check(model.load_preferences(legacy_path).values.auto_adjust_instrument_clouds,
		"existing preference files enable automatic instrument cloud alignment")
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
	var splash = scene.get_node("WaterReceiver")
	splash.build_audio("ShenSplash", 32)
	var splash_bus := AudioServer.get_bus_index(splash.audio_bus)
	settings.fields.hail_water_volume.value = 0.25
	check(is_equal_approx(splash.volume, 0.25) and is_equal_approx(AudioServer.get_bus_volume_db(splash_bus), linear_to_db(0.25)),
		"the global control immediately changes the real splash audio bus")
	settings.fields.hail_water_volume.value = 0.0
	check(AudioServer.is_bus_mute(splash_bus), "zero splash volume mutes the water bus")
	settings.fields.hail_water_volume.value = 0.25
	await hail_appearance(scene)
	settings.dialog.get_cancel_button().pressed.emit()
	check(is_equal_approx(splash.volume, 0.25) and not FileAccess.file_exists(config_path),
		"closing keeps the live splash change without saving defaults")
	settings.pressed.emit()
	check(settings.fields.hail_brightness.value == 2.0 and settings.fields.hail_size.value == 3.0, "closing keeps hail appearance and reopening shows live values")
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
		"ambient_volume": 0.23, "music_volume": 0.45, "hail_water_volume": 0.35,
		"hail_color": [0.5, 0.25, 1.0], "hail_brightness": 0.01, "hail_size": 2.0,
		"cloud_footprint_percent": 150.0,
		"auto_adjust_instrument_clouds": false,
		"record_mode": 1, "resolution": 0, "frame_rate": 1,
		"pause_audio": false, "pause_capture": false, "pause_export": false,
		"full_ring_out": true, "quiet_threshold_db": -54.0, "quiet_hold_seconds": 0.25,
	}, true)
	splash.set_volume(data.hail_water_volume)
	settings._fill(data)
	check(not settings.fields.quiet_threshold_db.editable and not settings.fields.quiet_hold_seconds.editable, "full ring-out makes the unused quiet controls read-only")
	settings.fields.full_ring_out.button_pressed = false
	check(settings.fields.quiet_threshold_db.editable and settings.fields.quiet_hold_seconds.editable, "unchecking full ring-out enables both quiet-tail controls")
	settings.fields.full_ring_out.button_pressed = true
	await process_frame
	settings.dialog.confirmed.emit()
	await process_frame
	check(not settings.dialog.visible and model.load_preferences(config_path).values == data, "Save and apply atomically persists the whole form")
	check(scene.midi_dialog.current_dir == data.midi_directory and scene.cloud_controls.midi_dialog.current_dir == data.midi_directory, "both MIDI pickers use the configured folder")
	check(scene.audio_dialog.current_dir == folder and scene.import_settings_dialog.current_path == json_path, "WAV and scene import pickers use their configured defaults")
	check(scene.record_dialog.current_dir == folder and scene.record_dialog.current_file == "ocean.mp4" and scene.take_save_dialog.current_file == "ocean-take.json", "output paths apply without losing suggested save filenames")
	check(is_equal_approx(root.content_scale_factor, 1.1) and is_equal_approx(scene.ambient_volume_slider.value, 0.23), "UI and audio defaults apply immediately")
	check(is_equal_approx(splash.volume, 0.35), "the saved splash preference applies to the water receiver")
	check(not scene.xylophone.enabled and scene.xylophone.sound_bank == 0 and scene.xylophone.drop_height == 4, "general settings do not rewrite independent instrument instances")
	check(scene.record_mode.selected == 1 and scene.resolution_choice.selected == 0 and scene.fps_choice.selected == 1, "recording defaults update the actual export controls")
	check(not settings.values.pause_audio and not settings.values.pause_capture and not settings.values.pause_export, "pause options apply and persist")
	check(not scene.get_node("Clouds").auto_adjust_enabled(), "the global auto-adjust checkbox saves and applies the disabled state")
	var hail = scene.get_node("Hail")
	check(hail.full_ring_out and hail.quiet_threshold_db == -54.0 and hail.quiet_hold_seconds == 0.25, "saved MIDI controls update the real cloud boundary policy")
	check(hail.appearance == hail.appearance_from_preferences(data), "saving defaults applies and persists faint hail brightness, color and size")
	settings.save_menu("main", settings.default_buttons.main)
	check(settings.menu_defaults.scene.hail_appearance == hail.appearance, "saving the main scene includes hail appearance")
	settings.pressed.emit()
	settings.fields.hail_brightness.value = 0.02
	settings.dialog.confirmed.emit()
	check(settings.menu_defaults.scene.hail_appearance.brightness == 0.02, "saving global hail defaults updates an existing scene default")
	settings.menu_defaults.clear()
	settings.draft_menus.clear()
	settings._fill(data)
	settings.dialog.confirmed.emit()
	settings.pressed.emit()
	settings.fields.ui_scale.value = 1.4
	settings.fields.full_ring_out.button_pressed = false
	settings.dialog.get_cancel_button().pressed.emit()
	await process_frame
	check(is_equal_approx(root.content_scale_factor, 1.1) and model.load_preferences(config_path).values.ui_scale == 1.1, "Cancel discards edits without changing live or saved defaults")
	check(hail.full_ring_out, "Cancel does not change the live ring-out policy")
	settings.pressed.emit()
	settings.tabs.current_tab = 1
	await process_frame
	var pending_edit: LineEdit = settings.fields.ui_scale.get_line_edit()
	pending_edit.grab_focus()
	pending_edit.text = "1.2"
	settings.dialog.confirmed.emit()
	await process_frame
	check(is_equal_approx(root.content_scale_factor, 1.2), "Save commits an in-progress numeric edit")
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
	check(not hail.full_ring_out and hail.quiet_threshold_db == -60.0 and is_equal_approx(hail.quiet_hold_seconds, 0.15), "restoring standard defaults re-enables quiet-tail completion")
	check(model.save_preferences(config_path, data).is_empty(), "enable explicit startup scene import")
	scene.queue_free()
	await process_frame

	var restarted = load("res://waves1.tscn").instantiate()
	restarted.preferences_path = config_path
	root.add_child(restarted)
	await process_frame
	check(is_equal_approx(restarted.smoothing_slider.value, 4.2), "a new session imports the configured scene JSON only when requested")
	check(is_equal_approx(root.content_scale_factor, 1.1) and restarted.resolution_choice.selected == 0, "personal defaults survive a new session and scene import")
	check(not restarted.general_settings.values.pause_audio and not restarted.general_settings.values.pause_capture and not restarted.general_settings.values.pause_export, "pause options survive restart")
	check(is_equal_approx(restarted.ambient_volume_slider.value, 0.1), "scene-specific volumes intentionally override startup volume defaults")
	check(is_equal_approx(restarted.get_node("WaterReceiver").volume, 0.25),
		"the imported scene restores its saved splash volume over the general default")
	check(restarted.get_node("Hail").appearance.brightness == 2.0 and restarted.get_node("Hail").appearance.size == 3.0,
		"startup scene import restores hail appearance over general defaults")
	var scene_settings = restarted.SettingsFile.new()
	var legacy_scene: Dictionary = scene_settings._snapshot(restarted)
	legacy_scene.playback.erase("hail_water_volume")
	legacy_scene.erase("hail_appearance")
	var malformed: Dictionary = scene_settings._snapshot(restarted)
	malformed.playback.hail_water_volume = 1.01
	check(not scene_settings._validate(malformed, restarted).is_empty(), "invalid scene splash volumes are rejected")
	restarted.get_node("WaterReceiver").set_volume(0.66)
	check(restarted.get_node("Hail").apply_appearance(restarted.get_node("Hail").appearance_from_preferences(data)).is_empty(), "set the current global hail preference before a legacy import")
	check(scene_settings._validate(legacy_scene, restarted).is_empty() and scene_settings._apply(restarted, legacy_scene, {}, {}).is_empty()
		and is_equal_approx(restarted.get_node("WaterReceiver").volume, 0.66),
		"older scenes without splash volume retain the current global value")
	check(restarted.get_node("Hail").appearance == restarted.get_node("Hail").appearance_from_preferences(data),
		"older scenes without hail appearance retain the current global preference")
	var restarted_hail = restarted.get_node("Hail")
	check(restarted_hail.full_ring_out and restarted_hail.quiet_threshold_db == -54.0 and restarted_hail.quiet_hold_seconds == 0.25, "all MIDI boundary preferences survive restart and scene import")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		restarted.general_settings.pressed.emit()
		for index in restarted.general_settings.tabs.get_tab_count():
			restarted.general_settings.tabs.current_tab = index
			await process_frame
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(args[0].path_join("general-settings-%d.png" % index)) == OK, "capture the actual preferences UI")
		restarted.general_settings.dialog.hide()
		await process_frame
	DirAccess.remove_absolute(data.midi_directory)
	restarted.general_settings.initialize()
	check(restarted.status.text.contains("unavailable") and is_equal_approx(root.content_scale_factor, 1.1), "missing removable folders warn without discarding other preferences")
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
