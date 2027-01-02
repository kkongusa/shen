extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func ticks(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.ocean.get_node("Water").map_size = 128
	var weather = scene.weather
	var controls = scene.weather_controls
	weather.fixed_step = true
	weather.set_process(false)
	controls.pressed.emit()
	check(controls.dialog.visible and not controls.fields.wind_speed.editable, "the dedicated weather panel opens and requires enabling weather")
	controls.seconds.value = 0.0
	controls.actions.apply.pressed.emit()
	check(weather.enabled and controls.fields.wind_speed.editable, "applying a preset enables shared weather controls")
	controls.fields.wind_speed.value = 12.0
	controls.fields.wind_heading.value = 90.0
	check(weather.wind_velocity_mps().is_equal_approx(Vector2(12, 0)), "UI edits set authoritative wind speed in m/s and travel direction")
	var sky_before: Vector2 = weather.wind_offset
	weather._advance_time(0.5)
	check((weather.wind_offset - sky_before).is_equal_approx(Vector2(0.6, 0)), "shared wind moves sky and snow continuously in legacy drift units")
	controls.fields.wind_speed.value = 0.0
	controls.fields.wind_heading.value = 270.0
	controls.fields.wind_speed.value = 8.0
	check(weather.wind_velocity_mps().is_equal_approx(Vector2(-8, 0)), "a chosen heading is retained while wind is calm")
	controls.fields.coverage.value = 72.0
	controls.fields.snow.value = 80.0
	controls.fields.snow_strength.value = 50.0
	var color := Color(0.15, 0.3, 0.45)
	controls.colors.sky_top.color_changed.emit(color)
	var look: Dictionary = weather.current_look()
	check(is_equal_approx(look.coverage, 0.72) and is_equal_approx(look.snow, 0.8), "cloud coverage and snowfall can be edited independently of the preset")
	check(weather.snow.visible and is_equal_approx(weather.snow_material.get_shader_parameter("amount"), 0.4), "effective snowfall reaches the renderer and honors existing snow strength")
	check(weather.sky_material.get_shader_parameter("sky_top").is_equal_approx(color), "sky color reaches the existing weather renderer")
	var settings = preload("res://settings_file.gd").new()
	var saved: Dictionary = settings._snapshot(scene)
	check(settings._validate(saved, scene).is_empty(), "shared wind and appearance validate in scene settings")
	check(weather.set_preset("winter_snow", 0.0).is_empty(), "switch to another preset")
	check(weather.current_look().wind == weather._look("winter_snow").wind and weather.current_look().snow == 1.0, "applying a new preset replaces direct edits rather than competing with them")
	check(settings._apply(scene, saved, {}, {}).is_empty(), "scene settings restore direct weather edits")
	check(weather.wind_velocity_mps().is_equal_approx(Vector2(-8, 0)) and is_equal_approx(weather.current_look().coverage, 0.72), "restored weather retains wind and sky state")
	var state: Dictionary = weather.settings_snapshot()
	var invalid: Dictionary = state.duplicate(true)
	invalid.calm_wind_heading = NAN
	check(not weather.validate_settings(invalid).is_empty(), "invalid persisted calm-wind headings are rejected")
	check(not weather.set_wind(NAN, 0.0).is_empty() and not weather.set_wind(51.0, 0.0).is_empty(), "invalid physical wind input is rejected")
	check(not weather.set_look_parameter("sky_top", [0.0, INF, 0.0]).is_empty(), "invalid sky input is rejected")
	check(not weather.set_look_parameter("snow", -0.1).is_empty(), "invalid precipitation is rejected")
	scene._toggle_preview_pause()
	await ticks(1)
	check(not controls.fields.wind_speed.editable and not weather.set_wind(2.0, 0.0).is_empty(), "preview pause locks shared weather edits")
	scene._toggle_preview_pause()
	weather.restore_settings(state, true, 2.0)
	check(weather.wind_velocity_mps().is_equal_approx(Vector2(-8, 0)) and (weather.wind_offset - Vector2(state.wind_offset[0], state.wind_offset[1])).is_equal_approx(Vector2(-1.6, 0)), "replay retains physical wind and advances drift without teleporting")
	check(not weather.set_look_parameter("coverage", 0.2).is_empty(), "replay locks appearance edits")
	weather.restore_settings(state)
	var legacy: Dictionary = state.duplicate(true)
	legacy.erase("calm_wind_heading")
	check(weather.validate_settings(legacy).is_empty() and weather.restore_settings(legacy).is_empty(), "older weather settings remain compatible")
	check(weather.wind_velocity_mps().is_equal_approx(Vector2(-8, 0)), "older vectors retain the same wind after unit conversion")
	check(weather.set_preset("clear_day", 2.0).is_empty(), "start a preset transition")
	check(weather.set_wind(5.0, 180.0).is_empty(), "edit wind during a transition")
	weather._advance_time(0.5)
	check(weather.wind_velocity_mps().is_equal_approx(Vector2(0, 5)) and weather.elapsed > 0.0, "wind edits do not cancel transitions of unrelated weather properties")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		controls.pressed.emit()
		await ticks(3)
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(args[0]) == OK, "save the weather panel for visual inspection")
	controls.actions.off.pressed.emit()
	check(not weather.enabled and not controls.fields.wind_speed.editable, "weather off restores the legacy environment and locks its controls")
	scene.queue_free()
	await process_frame
	print("Shared weather controls: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
