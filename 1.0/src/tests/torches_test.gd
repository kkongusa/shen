extends SceneTree

const Torches = preload("res://torches.gd")
const PerformanceTake = preload("res://performance_take.gd")
var failures := 0
var evidence := ""


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func image(title: String) -> Image:
	for index in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	if not evidence.is_empty():
		check(frame.save_png(evidence.path_join("torch-" + title + ".png")) == OK, "save torch render evidence")
	return frame


func difference(lit: Image, dark: Image, region: Rect2i) -> float:
	var total := 0.0
	var count := 0
	for y in range(region.position.y, region.end.y, 2):
		for x in range(region.position.x, region.end.x, 2):
			var a := lit.get_pixel(x, y)
			var b := dark.get_pixel(x, y)
			total += maxf(a.r - b.r, 0.0) + maxf(a.g - b.g, 0.0) + maxf(a.b - b.b, 0.0)
			count += 1
	return total / maxf(count, 1)


func correlation(a: Node, b: Node) -> float:
	var x := PackedFloat64Array()
	var y := PackedFloat64Array()
	for index in 300:
		x.append(a.flicker_at(float(index) * 0.037))
		y.append(b.flicker_at(float(index) * 0.037))
	var mx := 0.0
	var my := 0.0
	for index in x.size():
		mx += x[index] / x.size()
		my += y[index] / y.size()
	var xy := 0.0
	var xx := 0.0
	var yy := 0.0
	for index in x.size():
		xy += (x[index] - mx) * (y[index] - my)
		xx += pow(x[index] - mx, 2)
		yy += pow(y[index] - my, 2)
	return xy / sqrt(xx * yy)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	evidence = args[0] if not args.is_empty() else ""
	var prefix := ProjectSettings.globalize_path("user://torches-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	var torches = scene.torches
	var panel = scene.torch_controls
	var settings = scene.SettingsFile.new()
	scene.ambient_volume_slider.value = 0.0
	var water = scene.ocean.get_node("Water")
	water.map_size = 128
	water.get_node("WaterSprayEmitter").hide()
	water.set_process(false)
	water.wave_generator.set_process(false)
	var sea: float = water.global_position.y
	check(torches.objects.is_empty() and torches.get_child_count() == 0, "no torches or lights allocated initially")
	check(torches.ray_hit(Vector3(0, sea + 10, 0), Vector3.DOWN, "water").get("position") == Vector3(0, sea, 0), "water ray snaps to mean sea level without an island")
	check(torches.ray_hit(Vector3(0, sea + 10, 0), Vector3.UP, "water").has("error") and torches.ray_hit(Vector3.ZERO, Vector3.ZERO, "water").has("error"), "water placement rejects rays away from water and zero directions")
	for z in [-6.0, 6.0]:
		for x in [-14.0, 0.0, 14.0]:
			var result: Dictionary = torches.create_torch(Vector3(x, sea + 100, z), "water")
			check(not result.has("error"), "create independent water-mounted torch")
	if torches.objects.size() != 6:
		quit(1)
		return
	torches.set_paused(true)
	var first = torches.objects[0]
	var first_id: String = first.state.id
	var seed: int = first.state.seed
	check(first.position.y == sea and is_equal_approx(first.head.global_position.y, sea + 2.2) and first.pole.global_position.y < sea + 1.0, "water-mounted torch keeps its basket above water and extends its pole below")
	var maximum_correlation := 0.0
	var seeds := {}
	var clocks := {}
	for a in torches.objects:
		check(not seeds.has(int(a.state.seed)) and int(a.state.seed) != int(scene.bonfire.state.seed), "automatic seeds are distinct from other torches and the bonfire")
		seeds[int(a.state.seed)] = true
		a.state.clock = 3.25
		a.render_frame()
		clocks[a._effect_clock()] = true
		maximum_correlation = maxf(maximum_correlation, absf(correlation(a, scene.bonfire)))
		for b in torches.objects:
			if a != b:
				maximum_correlation = maxf(maximum_correlation, absf(correlation(a, b)))
	print("Maximum torch/bonfire flicker correlation: ", maximum_correlation)
	check(maximum_correlation < 0.9 and clocks.size() == 6, "torches and bonfire have measurably independent light pulses and particle phases")
	var snapshot: Array = torches.settings_snapshot()
	for change in [{"pole_height": NAN}, {"burial": -1}, {"placement": "floating"}, {"position": [0, INF, 0]}, {"seed": 1.5}]:
		var bad := snapshot.duplicate(true)
		bad[0].merge(change, true)
		check(not Torches.validate(bad).is_empty() and not torches.apply_settings(bad).is_empty() and torches.settings_snapshot() == snapshot, "invalid torch settings leave live instances unchanged: " + str(change))
	var duplicate := snapshot.duplicate(true)
	duplicate[1].seed = duplicate[0].seed
	check(not Torches.validate(duplicate).is_empty(), "import rejects synchronized duplicate seeds")
	duplicate = snapshot.duplicate(true)
	duplicate[1].id = duplicate[0].id
	check(not Torches.validate(duplicate).is_empty(), "import rejects duplicate identities")
	panel.selected = first_id
	panel._refresh()
	var placement_camera: Camera3D = scene.ocean.get_node("Camera")
	placement_camera.global_position = Vector3(5, sea + 8, 18)
	placement_camera.look_at(Vector3(5, sea, 10))
	panel._start(true, "water", true)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(root.size) * 0.5
	panel._unhandled_input(click)
	var copy = torches.get_torch(panel.selected)
	check(torches.objects.size() == 7 and not panel.placing and copy != null and copy.state.seed != seed and copy.state.id != first_id, "native duplicate-and-click placement assigns independent flicker")
	if copy != null and copy.state.id != first_id:
		check(torches.remove_torch(copy.state.id).is_empty(), "remove just the selected torch")
	panel.pressed.emit()
	await process_frame
	check(panel.dialog.visible and scene.general_settings.default_buttons.has("torches"), "native torches panel opens with independent defaults")
	await image("controls")
	panel.selected = first_id
	panel._refresh()
	panel.fields.pole_height.value = 3.1
	check(is_equal_approx(first.head.global_position.y, sea + 3.1), "native height control moves the basket, flame and light")
	scene._toggle_preview_pause()
	var held: float = first.state.clock
	await create_timer(0.06).timeout
	panel._refresh()
	check(first.state.clock == held and not panel.fields.height.editable and not torches.set_parameter(first_id, "height", 0.8).is_empty() and torches.create_torch(Vector3.ZERO, "water").has("error"), "preview pause freezes all torches and blocks editing")
	scene._toggle_preview_pause()
	torches.set_paused(true)
	panel.dialog.hide()
	scene.general_settings.default_buttons.torches.pressed.emit()
	var saved: Dictionary = scene.general_settings.preferences.load_preferences(scene.preferences_path)
	check(saved.menus.torches.size() == 6 and int(saved.menus.torches[0].seed) == seed and is_equal_approx(saved.menus.torches[0].pole_height, 3.1), "independent defaults preserve all instances and seeds")
	check(settings.export_settings(scene, prefix + ".json").is_empty(), "export torch scene JSON")
	check(torches.apply_settings([]).is_empty() and settings.import_settings(scene, prefix + ".json").is_empty() and torches.objects.size() == 6 and int(torches.objects[0].state.seed) == seed, "scene JSON round-trip restores multiple torches")
	scene.general_settings.default_buttons.main.pressed.emit()
	scene.queue_free()
	await process_frame
	await RenderingServer.frame_post_draw
	scene = load("res://waves1.tscn").instantiate()
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	torches = scene.torches
	panel = scene.torch_controls
	water = scene.ocean.get_node("Water")
	water.set_process(false)
	water.wave_generator.set_process(false)
	torches.set_paused(true)
	check(torches.objects.size() == 6 and int(torches.get_torch(first_id).state.seed) == seed, "full startup defaults restore torch identities and independent seeds")
	snapshot = torches.settings_snapshot()
	var old: Dictionary = settings._snapshot(scene)
	old.erase("torches")
	check(settings._validate(old, scene).is_empty() and settings._apply(scene, old, {}, {}).is_empty() and torches.objects.is_empty(), "older scene files load with no torches")
	check(torches.apply_settings(snapshot).is_empty(), "restore current torch arrangement")
	scene.island_controls.enabled.button_pressed = true
	scene.island_controls.populate_input.button_pressed = false
	scene.island_controls._generate()
	var island = scene.get_node("Island")
	var beach := Vector3.ZERO
	var found := false
	for z in range(-60, 61, 2):
		for x in range(-60, 61, 2):
			var ground: Vector2 = island.ground_at(Vector2(x, z))
			if is_finite(ground.x) and ground.x > sea + 0.2 and ground.x < sea + 1.0 and ground.y < 0.2:
				beach = island.to_global(Vector3(x, ground.x, z))
				found = true
				break
		if found:
			break
	check(found, "find actual dry beach for land placement")
	if found:
		var hit: Dictionary = torches.ray_hit(beach + Vector3.UP * 30, Vector3.DOWN, "land")
		check(not hit.has("error") and torches.place_at(first_id, hit.position, "land").is_empty() and torches.get_torch(first_id).position.is_equal_approx(beach + Vector3.UP * 0.02), "land ray snaps the torch base to actual terrain")
		check(torches.create_torch(beach, "water").has("error"), "water mode rejects dry land")
		check(scene.bonfire.place_at(beach).is_empty(), "shared placement preserves existing bonfire behavior")
		var camera: Camera3D = scene.ocean.get_node("Camera")
		camera.global_position = beach + Vector3(3, 3, 6)
		camera.look_at(beach + Vector3.UP * 1.8)
		scene.get_node("Controls").hide()
		await image("land-and-bonfire")
	check(torches.apply_settings(snapshot).is_empty(), "restore water torches after land test")
	scene.bonfire.set_parameter("enabled", false)
	scene.island_controls.enabled.button_pressed = false
	island.hide()
	check(scene.weather.set_preset("moonlit_night", 0.0).is_empty() and scene.weather.moon.set_enabled(false).is_empty(), "isolate nighttime torch illumination")
	check(scene.xylophone.set_enabled(true).is_empty(), "enable real xylophone for torch lighting")
	scene.xylophone.global_position = Vector3(0, sea + 0.8, 0)
	scene.xylophone.set_note_labels_visible(false)
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = Vector3(23, sea + 12, 31)
	camera.look_at(Vector3(0, sea + 1, 0))
	scene.get_node("Controls").hide()
	var lit := await image("xylophone-lit")
	for torch in torches.objects:
		torch.light.hide()
	var dark := await image("xylophone-no-lights")
	var change := difference(lit, dark, Rect2i(0, 0, lit.get_width(), lit.get_height()))
	print("Six-torch scene illumination RGB change: ", change)
	check(change > 0.001, "torch point lights visibly illuminate the real xylophone and surroundings")
	check(scene.xylophone.set_enabled(false).is_empty(), "remove the xylophone from the water-only lighting measurement")
	check(torches.set_parameter(first_id, "brightness", 16.0).is_empty() and torches.set_parameter(first_id, "range", 18.0).is_empty(), "use diagnostic torch light settings for the isolated water measurement")
	torches.render_frame()
	for torch in torches.objects:
		torch.light.show()
	camera.global_position = Vector3(-14, sea + 2.2, 1)
	camera.look_at(Vector3(-14, sea + 0.4, -6))
	for torch in torches.objects:
		torch.light.hide()
	dark = await image("water-unlit")
	torches.render_frame()
	for torch in torches.objects:
		torch.light.show()
	lit = await image("water-lit")
	change = difference(lit, dark, Rect2i(0, lit.get_height() * 3 / 4, lit.get_width(), lit.get_height() / 4))
	print("Torch water illumination RGB change: ", change)
	check(change > 0.001, "actual water wave highlights respond to torch light")
	check(torches.apply_settings(snapshot).is_empty(), "restore natural torch lighting after the diagnostic")
	check(scene.xylophone.set_enabled(true).is_empty(), "restore xylophone for torch export")
	scene.xylophone.global_position = Vector3(0, sea + 0.8, 0)
	camera.global_position = Vector3(-14, sea + 2.7, 0)
	camera.look_at(Vector3(-14, sea + 1.8, -6))
	await image("water-close")
	# Record a short visible-to-empty transition and verify the actual export.
	torches.set_paused(false)
	var take_path := prefix + "-take.json"
	check(scene.take_capture.start(take_path, scene).is_empty(), "capture a multi-torch performance")
	await create_timer(0.35).timeout
	for torch in torches.objects.duplicate():
		check(torches.remove_torch(torch.state.id).is_empty(), "record removing a torch")
	await create_timer(0.35).timeout
	scene.take_capture.stop()
	var take = preload("res://take_file.gd").new()
	var error: String = take.load_take(take_path, scene)
	check(error.is_empty(), "load captured torch performance: " + error)
	var outputs: Array[String] = []
	if error.is_empty():
		check(take.apply_at(0.15, scene).is_empty() and torches.objects.size() == 6, "seek to all six burning torches")
		var energy: float = torches.get_torch(first_id).light.light_energy
		var clock: float = torches.get_torch(first_id).state.clock
		check(take.apply_at(0.55, scene).is_empty() and torches.objects.is_empty(), "seek to removed torches")
		check(take.apply_at(0.15, scene).is_empty() and torches.objects.size() == 6 and is_equal_approx(torches.get_torch(first_id).state.clock, clock) and is_equal_approx(torches.get_torch(first_id).light.light_energy, energy), "backward seeking reproduces per-instance clocks, particles and flicker")
		check(not torches.set_parameter(first_id, "height", 1.0).is_empty(), "take replay blocks torch editing")
		var legacy: Array = take.data.performance.duplicate(true)
		for frame in legacy:
			frame.erase("torches")
		check(PerformanceTake.validate(legacy, take.data.duration, scene, take.data.settings).is_empty(), "older performances without torches remain valid")
		var status := [""]
		scene.offline_export.status_changed.connect(func(text): status[0] = text)
		var output := prefix + ".mp4"
		outputs.append(output)
		error = scene.offline_export.start(take_path, output, 640, 360, 30, scene)
		check(error.is_empty(), "start actual multi-torch MP4 export: " + error)
		if error.is_empty():
			root.disable_3d = true
			var deadline := Time.get_ticks_msec() + 150000
			while scene.offline_export.active and Time.get_ticks_msec() < deadline:
				await process_frame
			root.disable_3d = false
			check(not scene.offline_export.active and status[0].begins_with("Saved "), "torch MP4 export completes: " + status[0])
			var decoded: Array[Image] = []
			for at in [0.15, 0.55]:
				var path := prefix + "-%s.png" % at
				outputs.append(path)
				var arguments := PackedStringArray(["-v", "error", "-n", "-ss", str(at), "-i", output, "-frames:v", "1", path])
				var executable := "ffmpeg"
				if OS.has_environment("FLATPAK_ID"):
					executable = "/usr/bin/flatpak-spawn"
					arguments = PackedStringArray(["--host", "ffmpeg"]) + arguments
				var ignored := []
				check(OS.execute(executable, arguments, ignored, true) == 0, "decode actual torch MP4")
				check(FileAccess.file_exists(path), "decoded torch export contains the requested frame at " + str(at))
				if FileAccess.file_exists(path):
					decoded.append(Image.load_from_file(path))
			check(decoded.size() == 2, "decode both visible and removed torch states")
			if decoded.size() == 2:
				change = difference(decoded[0], decoded[1], Rect2i(0, 0, decoded[0].get_width(), decoded[0].get_height()))
				print("Exported torch visibility RGB change: ", change)
				check(change > 0.005, "actual MP4 reproduces burning torches followed by their removal")
	scene.queue_free()
	await process_frame
	if failures == 0:
		await RenderingServer.frame_post_draw
		for path in [prefix + ".cfg", prefix + ".json", take_path, take.audio_path] + outputs:
			if FileAccess.file_exists(path):
				check(DirAccess.remove_absolute(path) == OK, "clean torch fixture")
	else:
		print("TEST OUTPUT ", prefix)
	print("Tiki torches, land/water placement, independent flicker, defaults and export: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
