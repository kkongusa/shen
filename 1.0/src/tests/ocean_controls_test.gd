extends SceneTree

const SettingsFile = preload("res://settings_file.gd")
const PreferencesFile = preload("res://preferences_file.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func equivalent(a: Variant, b: Variant) -> bool:
	if a is Dictionary and b is Dictionary:
		if a.size() != b.size():
			return false
		for key in a:
			if not b.has(key) or not equivalent(a[key], b[key]):
				return false
		return true
	if a is Array and b is Array:
		if a.size() != b.size():
			return false
		for i in a.size():
			if not equivalent(a[i], b[i]):
				return false
		return true
	if (a is float or a is int) and (b is float or b is int):
		return absf(float(a) - float(b)) < 0.0000000001
	return a == b


func _run() -> void:
	var folder := ProjectSettings.globalize_path("user://ocean-controls-%d" % Time.get_ticks_usec())
	check(DirAccess.make_dir_recursive_absolute(folder) == OK, "create isolated ocean fixtures")
	var config_path := folder.path_join("preferences.cfg")
	var scene_path := folder.path_join("scene.json")
	var packed = load("res://waves1.tscn")
	var scene = packed.instantiate()
	scene.use_preferences = false
	scene.preferences_path = config_path
	root.add_child(scene)
	await process_frame
	scene.island_controls.enabled.button_pressed = false
	var settings := SettingsFile.new()
	var preferences := PreferencesFile.new()
	var controls = scene.ocean_controls
	var water = scene.ocean.get_node("Water")
	var standard: Dictionary = controls.standard_settings.duplicate(true)
	water.map_size = 128
	water.get_node("WaterSprayEmitter").visible = false
	await process_frame
	var shortcut := InputEventKey.new()
	shortcut.keycode = KEY_H
	shortcut.ctrl_pressed = true
	shortcut.pressed = true
	root.push_input(shortcut)
	await process_frame
	check(controls.dialog.visible and not scene.ocean.should_render_imgui and not scene.ocean.legacy_controls_enabled, "Ctrl+H opens native ocean controls without enabling the legacy panel")
	scene.ocean._input(shortcut)
	check(not scene.ocean.should_render_imgui, "the legacy shortcut cannot bypass its developer-only gate")
	check(controls.cascade_fields.size() == water.parameters.size() and controls.cascades.get_tab_count() == water.parameters.size(), "every wave cascade is editable in the native menu")

	var before: Dictionary = settings._snapshot(scene)
	var generator: Node = water.wave_generator
	controls.resolution.select(controls.resolution.get_item_index(256))
	controls.mesh_quality.select(0)
	controls.updates.value = 23.5
	controls.sea_spray.button_pressed = false
	controls.cascade_fields[0].tile_length[0].value = 77.0
	controls.cascade_fields[0].tile_length[1].value = 81.0
	controls.cascade_fields[0].wind_speed.value = 12.5
	controls.cascade_fields[0].displacement_scale.value = 0.5
	controls.cascade_fields[0].foam_amount.value = 2.25
	controls.cascade_fields[1].wind_direction.value = -40.0
	controls.underwater_visibility.button_pressed = false
	check(not controls.water_clarity.editable and not controls.refraction_strength.editable, "opaque water disables unused optical controls")
	controls.underwater_visibility.button_pressed = true
	controls.water_clarity.value = 24.5
	controls.refraction_strength.value = 5.5
	var saved_ocean: Dictionary = controls.defaults_snapshot()
	check(settings.ocean_snapshot(scene) == before.ocean and water.wave_generator == generator, "editing fields does not rebuild or change the running ocean")
	scene.general_settings.default_buttons.ocean.pressed.emit()
	var saved: Dictionary = preferences.load_preferences(config_path)
	check(saved.menus.keys() == ["ocean"] and equivalent(saved.menus.ocean, saved_ocean), "Save as default persists the staged ocean independently")
	check(settings.ocean_snapshot(scene) == before.ocean and water.wave_generator == generator, "saving defaults does not implicitly apply expensive settings")
	controls.dialog.custom_action.emit("apply")
	check(equivalent(settings.ocean_snapshot(scene), saved_ocean) and water.wave_generator != generator, "Apply updates every selected cascade and rebuilds changed wave resolution")
	check(scene.ocean.clipmap_tile_size == 4.0, "mesh quality also updates the ocean clipmap")
	var after: Dictionary = settings._snapshot(scene)
	for key in before:
		if key != "ocean":
			check(after[key] == before[key], "ocean-only Apply preserves " + key)
	generator = water.wave_generator
	controls.dialog.custom_action.emit("apply")
	check(water.wave_generator == generator, "applying unchanged settings does not rebuild the GPU generator")

	var precise := 12.345678
	water.parameters[0].wind_speed = precise
	controls.refresh()
	controls.cascade_fields[0].normal_scale.value = 0.55
	controls.dialog.custom_action.emit("apply")
	check(water.parameters[0].wind_speed == precise, "editing another field preserves imported precision instead of rounding untouched values")
	controls.draft.cascades[0].wind_speed = NAN
	controls.dialog.custom_action.emit("apply")
	check(controls.message.text.contains("invalid") and water.parameters[0].wind_speed == precise and water.wave_generator == generator, "invalid staged settings fail explicitly without partial application")
	controls.refresh()

	var applied_ocean: Dictionary = settings.ocean_snapshot(scene)
	for change in [{"underwater_visibility": 1}, {"water_clarity": NAN}, {"water_clarity": 0.0}, {"refraction_strength": 25.0}]:
		var invalid: Dictionary = applied_ocean.duplicate(true)
		invalid.merge(change, true)
		check(not settings.validate_ocean(invalid, scene).is_empty(), "invalid optical settings are rejected: " + str(change))
	var legacy_ocean: Dictionary = applied_ocean.duplicate(true)
	for field in SettingsFile.OCEAN_OPTICS_DEFAULTS:
		legacy_ocean.erase(field)
	check(settings.validate_ocean(legacy_ocean, scene).is_empty(), "older ocean scenes and takes without optical fields remain valid")
	settings.apply_ocean(scene, legacy_ocean)
	for field in SettingsFile.OCEAN_OPTICS_DEFAULTS:
		check(water.get(field) == SettingsFile.OCEAN_OPTICS_DEFAULTS[field] and water.material_override.get_shader_parameter(field) == water.get(field), "older ocean settings restore standard optics in the shader: " + field)
	settings.apply_ocean(scene, applied_ocean)
	controls.refresh()

	check(scene.xylophone.set_enabled(true).is_empty(), "enable a physical receiver")
	scene.cloud_controls._create()
	var score = scene.cloud_controls.emitter()
	check(score.place_above_target().is_empty(), "calibrate a cloud for the live-edit test")
	score.source_notes = [{"time": 0.1, "note": 108, "velocity": 100, "channel": 0}]
	score.duration = 0.5
	score._filter_notes()
	check(score.set_playback_options(true, false, 0, 0).is_empty() and score.play().is_empty(), "start a real looping MIDI cloud")
	var clock: float = score.clock
	var pending: Dictionary = score.pending.duplicate(true)
	var camera_pose: Transform3D = scene.ocean.get_node("Camera").global_transform
	controls.cascade_fields[0].spread.value = 0.35
	controls.dialog.custom_action.emit("apply")
	check(score.active and score.clock == clock and score.pending == pending and scene.ocean.get_node("Camera").global_transform == camera_pose, "ocean Apply leaves live MIDI, airborne hail and camera untouched")
	score.stop()
	scene._play()
	scene.energy = 0.5
	scene._apply_energy()
	controls.refresh()
	check(controls.draft.cascades[0].displacement_scale == 0.5 and controls.draft.cascades[0].foam_amount == 2.25, "music modulation never becomes the editable ocean baseline")
	controls.cascade_fields[0].displacement_scale.value = 0.75
	controls.cascade_fields[0].foam_amount.value = 1.5
	var playback_position: float = scene.music.get_playback_position()
	controls.dialog.custom_action.emit("apply")
	check(scene.music.playing and scene.music.get_playback_position() >= playback_position and scene.energy == 0.5, "ocean Apply preserves active music and its envelope")
	check(is_equal_approx(water.parameters[0].displacement_scale, 0.75 * (1.0 + scene.strength_slider.value * 0.5)), "music modulation uses the newly applied base height immediately")
	check(settings.ocean_snapshot(scene).cascades[0].displacement_scale == 0.75, "exports retain the new baseline rather than the boosted height")
	scene._stop()
	check(water.parameters[0].displacement_scale == 0.75 and water.parameters[0].foam_amount == 1.5, "stopping music restores the newly applied baselines")

	var disk := FileAccess.get_file_as_bytes(config_path)
	generator = water.wave_generator
	for operation in ["take", "render", "record"]:
		scene.take_capture.active = operation == "take"
		scene.offline_export.active = operation == "render"
		scene.recorder.state = scene.recorder.State.PREPARING if operation == "record" else scene.recorder.State.IDLE
		scene._update_recording_controls()
		controls.resolution.select(controls.resolution.get_item_index(512))
		controls.dialog.custom_action.emit("apply")
		scene.general_settings.default_buttons.ocean.pressed.emit()
		check(controls.apply_button.disabled and controls.message.text.contains("Stop") and water.wave_generator == generator and water.map_size == 256 and FileAccess.get_file_as_bytes(config_path) == disk, "active %s prevents applying or saving ocean changes" % operation)
	scene.take_capture.active = false
	scene.offline_export.active = false
	scene.recorder.state = scene.recorder.State.IDLE
	scene._update_recording_controls()
	controls.refresh()
	check(not controls.apply_button.disabled, "ocean Apply becomes available after capture/rendering ends")
	controls.dialog.hide()
	controls.pressed.emit()
	check(controls.defaults_snapshot() == settings.ocean_snapshot(scene), "reopening the menu discards unapplied drafts")
	check(settings.export_settings(scene, scene_path).is_empty(), "export a scene containing the applied ocean")
	water.parameters[0].wind_speed = 31.0
	var import_error: String = settings.import_settings(scene, scene_path)
	check(import_error.is_empty(), "full scene imports still restore the ocean: " + import_error)
	check(controls.draft.cascades[0].wind_speed == precise, "scene import refreshes the native fields")
	scene.general_settings.default_buttons.main.pressed.emit()
	saved = preferences.load_preferences(config_path)
	check(saved.menus.keys() == ["scene"] and equivalent(saved.menus.scene.ocean, settings.ocean_snapshot(scene)), "main scene defaults capture the applied ocean instead of stale independent ocean defaults")
	# Older main-menu ocean snapshots remain a fallback, below explicit ocean defaults.
	saved.menus = {"main": {"playback": saved.menus.scene.playback, "ocean": settings.ocean_snapshot(scene)}, "ocean": saved_ocean}
	saved.menus.main.ocean.cascades[0].wind_speed = 33.0
	saved.values.scene_file = scene_path
	saved.values.load_scene_on_start = true
	check(preferences.save_preferences(config_path, saved.values, saved.menus).is_empty(), "prepare startup-scene and older-main precedence")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		controls.pressed.emit()
		for tab in controls.tabs.get_tab_count():
			controls.tabs.current_tab = tab
			await process_frame
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(args[0].path_join("ocean-settings-%d.png" % tab)) == OK, "capture the actual native ocean menu")
	controls.dialog.hide()
	scene.queue_free()
	await process_frame

	var restarted = packed.instantiate()
	restarted.preferences_path = config_path
	root.add_child(restarted)
	await process_frame
	var restored: Dictionary = settings.ocean_snapshot(restarted)
	check(equivalent(restored, saved_ocean), "independent ocean defaults override both startup JSON and older main-menu ocean values")
	check(restarted.ocean_controls.standard_settings == standard, "scene-local wave resources keep standard defaults pristine across launches")
	check(not restarted.music.playing and not restarted.get_node("Clouds").any_active(), "restoring ocean defaults does not start playback")
	var restart_controls = restarted.ocean_controls
	restart_controls.pressed.emit()
	restart_controls.dialog.custom_action.emit("reset")
	check(restart_controls.defaults_snapshot() == standard and settings.ocean_snapshot(restarted) == restored, "Restore standard defaults stages the original settings without changing the ocean")
	restart_controls.dialog.custom_action.emit("apply")
	check(settings.ocean_snapshot(restarted) == standard, "Apply restores the original ocean configuration")
	restarted.general_settings.default_buttons.ocean.pressed.emit()
	check(preferences.load_preferences(config_path).menus.ocean == standard, "standard ocean settings can also be saved as defaults")
	restarted.queue_free()
	await process_frame
	saved.menus.erase("ocean")
	check(preferences.save_preferences(config_path, saved.values, saved.menus).is_empty(), "prepare older defaults without an independent ocean scope")
	var legacy = packed.instantiate()
	legacy.preferences_path = config_path
	root.add_child(legacy)
	await process_frame
	check(equivalent(settings.ocean_snapshot(legacy), saved.menus.main.ocean), "older main-menu ocean defaults still restore as a fallback")
	legacy.general_settings.default_buttons.main.pressed.emit()
	var migrated: Dictionary = preferences.load_preferences(config_path)
	check(migrated.menus.keys() == ["scene"] and equivalent(migrated.menus.scene.ocean, saved.menus.main.ocean), "resaving older main defaults preserves their restored ocean in the complete scene")
	legacy.queue_free()
	await process_frame
	for filename in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(filename))
	DirAccess.remove_absolute(folder)
	print("Native ocean controls: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
