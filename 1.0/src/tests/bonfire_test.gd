extends SceneTree

var failures := 0
var evidence := ""


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func image(name: String) -> Image:
	for index in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image()
	if not evidence.is_empty():
		check(result.save_png(evidence.path_join("bonfire-" + name + ".png")) == OK, "save rendered evidence")
	return result


func water_change(lit: Image, dark: Image) -> Color:
	var total := Color(0, 0, 0, 1)
	var count := 0
	for y in range(lit.get_height() * 3 / 4, lit.get_height(), 3):
		for x in range(0, lit.get_width(), 3):
			var a := lit.get_pixel(x, y)
			var b := dark.get_pixel(x, y)
			total.r += maxf(a.r - b.r, 0.0)
			total.g += maxf(a.g - b.g, 0.0)
			total.b += maxf(a.b - b.b, 0.0)
			count += 1
	return Color(total.r / count, total.g / count, total.b / count)


func warm_pixels(frame: Image) -> int:
	var count := 0
	for y in frame.get_height():
		for x in frame.get_width():
			var color := frame.get_pixel(x, y)
			if color.r > 0.15 and color.r > color.g * 1.15 and color.r > color.b * 1.5:
				count += 1
	return count


func distant_water_change(camera: Camera3D, light: OmniLight3D, lit: Image, dark: Image, sea: float) -> float:
	var maximum := 0.0
	var plane := Plane(Vector3.UP, sea)
	for y in range(lit.get_height() / 2, lit.get_height(), 16):
		for x in range(0, lit.get_width(), 16):
			var pixel := Vector2(x, y)
			var hit: Variant = plane.intersects_ray(camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
			if hit != null and hit.distance_to(light.global_position) > light.omni_range + 4.0:
				maximum = maxf(maximum, lit.get_pixel(x, y).r - dark.get_pixel(x, y).r)
	return maximum


func gpu_ms() -> float:
	var total := 0.0
	for index in 12:
		await process_frame
		await RenderingServer.frame_post_draw
		if index >= 6:
			total += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
	return total / 6.0


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	evidence = args[0] if not args.is_empty() else ""
	var prefix := ProjectSettings.globalize_path("user://bonfire-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	var fire = scene.bonfire
	var panel = scene.bonfire_controls
	var settings = scene.SettingsFile.new()
	scene.ambient_volume_slider.value = 0.0
	var water = scene.ocean.get_node("Water")
	water.map_size = 128
	water.get_node("WaterSprayEmitter").hide()
	scene.island_controls.enabled.button_pressed = true
	scene.island_controls.populate_input.button_pressed = false
	scene.island_controls._generate()
	check(not fire.visible and fire.light == null and fire.audio == null and fire.effects.is_empty(), "disabled bonfire does not allocate rendering or audio nodes")
	var island = scene.get_node("Island")
	var beach := Vector3.ZERO
	var found := false
	var sea: float = water.global_position.y
	for z in range(-60, 61, 2):
		for x in range(-60, 61, 2):
			var ground: Vector2 = island.ground_at(Vector2(x, z))
			if is_finite(ground.x) and ground.x > sea + 0.2 and ground.x < sea + 1.0 and ground.y < 0.2:
				beach = island.to_global(Vector3(x, ground.x, z))
				found = true
				break
		if found:
			break
	check(found, "find actual dry beach terrain even with population disabled")
	if not found:
		quit(1)
		return
	check(fire.place_ray(beach + Vector3.UP * 30.0, Vector3.DOWN).is_empty() and fire.state.enabled and absf(fire.position.y - beach.y - 0.02) < 0.001, "ray placement intersects and snaps to actual generated terrain")
	check(not fire.place_at(Vector3(10000, 0, 10000)).is_empty(), "placement rejects water and ground outside the island")
	check(not fire.place_ray(beach, Vector3.ZERO).is_empty() and not fire.place_ray(Vector3(INF, 0, 0), Vector3.DOWN).is_empty(), "placement rejects invalid rays without changing the existing fire")
	for change in [{"size": NAN}, {"seed": 1.5}, {"shadows": 1}, {"color": [1.1, 0, 0]}, {"position": [0, INF, 0]}]:
		var bad: Dictionary = fire.settings_snapshot()
		bad.merge(change, true)
		check(not fire.validate(bad).is_empty(), "reject invalid bonfire data: " + str(change))
	scene.ocean.get_node("Camera").global_position = fire.global_position + Vector3(0, 2, 4)
	check(fire.set_parameter("sound", true).is_empty(), "enable fire audio for global pause")
	await create_timer(0.1).timeout
	scene._toggle_preview_pause()
	var held: float = fire.state.clock
	await create_timer(0.08).timeout
	panel._refresh()
	check(fire.state.clock == held and panel.place_button.disabled and not panel.fields.height.editable and not fire.set_parameter("height", 2.0).is_empty(), "preview pause freezes fire and rejects editing")
	check(fire.audio.stream_paused, "global pause pauses fire audio")
	scene._toggle_preview_pause()
	check(not fire.audio.stream_paused, "global resume restores fire audio")
	fire.set_parameter("sound", false)
	panel.fields.height.value = 2.6
	panel.fields.embers.value = 0.8
	check(is_equal_approx(fire.state.height, 2.6) and is_equal_approx(fire.state.embers, 0.8), "native controls update the actual bonfire")
	check(scene.weather.set_preset("moonlit_night", 0.0).is_empty() and scene.weather.moon.set_enabled(false).is_empty(), "isolate nighttime firelight")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var outward: Vector3 = beach - island.global_position
	outward.y = 0.0
	outward = outward.normalized()
	camera.global_position = beach - outward * 5.0 + Vector3.UP * 2.2
	camera.look_at(beach + outward + Vector3.UP, Vector3.UP)
	scene.get_node("Controls").hide()
	fire.set_paused(true)
	panel.pressed.emit()
	await image("controls")
	check(panel.dialog.visible and scene.general_settings.default_buttons.has("bonfire"), "native panel opens with an independent default-save action")
	panel.dialog.hide()
	scene.general_settings.default_buttons.bonfire.pressed.emit()
	var saved: Dictionary = scene.general_settings.preferences.load_preferences(scene.preferences_path)
	check(saved.menus.has("bonfire") and saved.menus.bonfire.enabled and is_equal_approx(saved.menus.bonfire.height, 2.6), "Bonfire Save as default persists its own configuration")
	var beach_image := await image("beach")
	check(warm_pixels(beach_image) > 100, "logs and warm flame effects render visibly on the beach")
	fire.light.hide()
	fire.effects[1].hide()
	fire.effects[2].hide()
	var flames := await image("flames-unlit")
	fire.effects[0].hide()
	var without_flames := await image("without-flames")
	check(warm_pixels(flames) > warm_pixels(without_flames) + 100, "flames themselves remain visibly emissive without the point light, not just illuminated logs")
	fire.render_frame()
	var beach_state: Dictionary = fire.settings_snapshot()
	scene.general_settings.default_buttons.main.pressed.emit()
	scene.queue_free()
	await process_frame
	scene = load("res://waves1.tscn").instantiate()
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	fire = scene.bonfire
	panel = scene.bonfire_controls
	water = scene.ocean.get_node("Water")
	island = scene.get_node("Island")
	camera = scene.ocean.get_node("Camera")
	check(fire.state.enabled and fire.position.is_equal_approx(beach + Vector3.UP * 0.02) and is_equal_approx(fire.state.height, 2.6), "main Save as default restores the placed fire and appearance on restart")
	scene.get_node("Controls").hide()
	fire.set_paused(true)
	var old: Dictionary = settings._snapshot(scene)
	old.erase("bonfire")
	check(settings._apply(scene, old, {}, {}).is_empty() and not fire.state.enabled, "older scene JSON switches the optional bonfire off")
	check(fire.apply_settings(beach_state).is_empty(), "restore the current fire")
	island.hide()
	check(fire.set_parameter("position", [0.0, sea + 0.5, 0.0]).is_empty(), "isolate nearby water lighting")
	check(fire.set_parameter("brightness", 16.0).is_empty() and fire.set_parameter("shadows", false).is_empty(), "configure diagnostic light")
	camera.global_position = Vector3(0, sea + 3, 7)
	camera.look_at(Vector3(0, sea, 0), Vector3.UP)
	for effect in fire.effects:
		effect.hide()
	fire.light.hide()
	var dark := await image("water-unlit")
	fire.light.show()
	check(fire.set_parameter("color", [1.0, 0.01, 0.005]).is_empty(), "set red firelight")
	for effect in fire.effects:
		effect.hide()
	var red := await image("water-red")
	check(fire.set_parameter("color", [0.005, 1.0, 0.005]).is_empty(), "set green firelight")
	for effect in fire.effects:
		effect.hide()
	var green := await image("water-green")
	var red_change := water_change(red, dark)
	var green_change := water_change(green, dark)
	print("Firelit water RGB change: red ", red_change, ", green ", green_change)
	check(red_change.r > 0.001 and red_change.r > red_change.g * 2.0 and green_change.g > 0.001 and green_change.g > green_change.r * 2.0, "actual rendered water responds to firelight intensity and color")
	var distant_change := distant_water_change(camera, fire.light, red, dark, sea)
	print("Firelight outside its water range: ", distant_change)
	check(distant_change < 0.01, "point-light water illumination falls off outside its range without clipmap-shaped patches")
	check(fire.apply_settings(beach_state).is_empty(), "restore natural fire appearance")
	island.show()
	camera.global_position = beach - outward * 5.0 + Vector3.UP * 2.2
	camera.look_at(beach + outward + Vector3.UP, Vector3.UP)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var lit_ms := await gpu_ms()
	check(fire.set_parameter("enabled", false).is_empty(), "measure the same scene without fire")
	var base_ms := await gpu_ms()
	print("Bonfire GPU ms at ", root.size, ": baseline ", base_ms, ", with shadowed fire ", lit_ms)
	check(fire.set_parameter("enabled", true).is_empty() and fire.set_parameter("sound", true).is_empty() and fire.set_parameter("volume", 0.2).is_empty(), "enable optional spatial crackle")
	check(fire.audio.playing and fire.audio.stream is AudioStreamWAV and fire.audio.max_distance == 40.0, "crackle uses a looping, distance-attenuated spatial voice")
	fire.set_paused(false)
	var take_path := prefix + ".json"
	check(scene.take_capture.start(take_path, scene).is_empty(), "capture a bonfire performance")
	await create_timer(0.4).timeout
	check(fire.set_parameter("enabled", false).is_empty(), "capture extinguishing/removing the fire")
	await create_timer(0.4).timeout
	scene.take_capture.stop()
	var take = preload("res://take_file.gd").new()
	var error: String = take.load_take(take_path, scene)
	check(error.is_empty(), "load captured fire performance: " + error)
	var outputs: Array[String] = []
	if error.is_empty():
		check(take.apply_at(0.2, scene).is_empty() and fire.state.enabled, "seek to the lit bonfire")
		var energy: float = fire.light.light_energy
		var clock: float = fire.state.clock
		check(take.apply_at(0.65, scene).is_empty() and not fire.state.enabled, "seek to the removed fire")
		check(take.apply_at(0.2, scene).is_empty() and fire.state.enabled and is_equal_approx(fire.state.clock, clock) and is_equal_approx(fire.light.light_energy, energy), "backward seeking reproduces the same particle clock and flicker")
		var bytes := FileAccess.get_file_as_bytes(take.audio_path)
		var peak := 0.0
		for offset in range(44, bytes.size() - 3, 32):
			peak = maxf(peak, absf(bytes.decode_float(offset)))
		check(peak > 0.001, "take captures the actual crackle audio")
		var status := [""]
		scene.offline_export.status_changed.connect(func(text): status[0] = text)
		var output := prefix + ".mp4"
		outputs.append(output)
		error = scene.offline_export.start(take_path, output, 640, 360, 30, scene)
		check(error.is_empty(), "start actual bonfire MP4 export: " + error)
		if error.is_empty():
			root.disable_3d = true
			var deadline := Time.get_ticks_msec() + 150000
			while scene.offline_export.active and Time.get_ticks_msec() < deadline:
				await process_frame
			root.disable_3d = false
			check(not scene.offline_export.active and status[0].begins_with("Saved "), "bonfire MP4 export completes: " + status[0])
			var decoded: Array[Image] = []
			for at in [0.2, 0.65]:
				var path := prefix + "-%s.png" % at
				outputs.append(path)
				var arguments := PackedStringArray(["-v", "error", "-n", "-ss", str(at), "-i", output, "-frames:v", "1", path])
				var executable := "ffmpeg"
				if OS.has_environment("FLATPAK_ID"):
					executable = "/usr/bin/flatpak-spawn"
					arguments = PackedStringArray(["--host", "ffmpeg"]) + arguments
				var ignored := []
				check(OS.execute(executable, arguments, ignored, true) == 0, "decode exported fire frame")
				if FileAccess.file_exists(path):
					decoded.append(Image.load_from_file(path))
			if decoded.size() == 2:
				print("Exported warm pixels: fire ", warm_pixels(decoded[0]), ", extinguished ", warm_pixels(decoded[1]))
				check(warm_pixels(decoded[0]) > warm_pixels(decoded[1]) + 50, "actual MP4 reproduces visible fire then its removal")
	scene.queue_free()
	await process_frame
	if failures == 0:
		for path in [prefix + ".cfg", take_path, take.audio_path] + outputs:
			if FileAccess.file_exists(path):
				check(DirAccess.remove_absolute(path) == OK, "clean bonfire fixture")
	else:
		print("TEST OUTPUT ", prefix)
	print("Bonfire placement, lighting, controls, defaults and reproducible export: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
