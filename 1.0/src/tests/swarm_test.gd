extends SceneTree

var failures := 0
var evidence := ""


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func image(title: String = "") -> Image:
	for index in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	if not evidence.is_empty() and not title.is_empty():
		check(frame.save_png(evidence.path_join("swarm-" + title + ".png")) == OK, "save swarm evidence")
	return frame


func red_pixels(frame: Image, region := Rect2i()) -> int:
	if not region.has_area():
		region = Rect2i(Vector2i.ZERO, frame.get_size())
	var count := 0
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			var color := frame.get_pixel(x, y)
			if color.r > 0.15 and color.r > color.g * 1.5 and color.r > color.b * 1.5:
				count += 1
	return count


func gpu_ms() -> float:
	var total := 0.0
	for index in 16:
		await process_frame
		await RenderingServer.frame_post_draw
		if index >= 8:
			total += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
	return total / 8.0


func check_speed(swarm: Node, start: float, duration: float, title: String) -> void:
	var peak := 0.0
	for fraction in [0.0, 0.02, 0.1, 0.25, 0.5, 0.75, 0.9, 0.98]:
		var time: float = start + duration * fraction
		var before: PackedVector3Array = swarm.positions_at(time)
		var after: PackedVector3Array = swarm.positions_at(time + 0.001)
		for index in before.size():
			peak = maxf(peak, before[index].distance_to(after[index]) / 0.001)
	check(peak <= float(swarm.state.speed) * 1.01 + 0.005, "%s respects the speed limit (peak %.3f m/s)" % [title, peak])


func glow_grid(swarm: Node) -> PackedVector3Array:
	var points := PackedVector3Array()
	for index in int(swarm.state.count):
		var point := Vector3((index % 25 - 12) * 2.0, 55.0 + (index / 25 - 9.5) * 2.0, 0.0)
		points.append(point)
		swarm.lights.multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.4), point))
	swarm.lights.custom_aabb = AABB(Vector3(-30, 30, -2), Vector3(60, 50, 4))
	swarm.body.hide()
	return points


func glow_samples(swarm: Node, camera: Camera3D, points: PackedVector3Array, time: float) -> PackedFloat32Array:
	swarm.material.set_shader_parameter("clock", time)
	var frame := await image()
	var samples := PackedFloat32Array()
	for point in points:
		var pixel := Vector2i(camera.unproject_position(point))
		var value := 0.0
		for y in range(pixel.y - 1, pixel.y + 2):
			for x in range(pixel.x - 1, pixel.x + 2):
				value = maxf(value, frame.get_pixel(x, y).r)
		samples.append(value)
	return samples


func sample_difference(first: PackedFloat32Array, second: PackedFloat32Array) -> float:
	var difference := 0.0
	for index in first.size():
		difference = maxf(difference, absf(first[index] - second[index]))
	return difference


func check_blinking(swarm: Node, camera: Camera3D) -> void:
	var saved: Dictionary = swarm.settings_snapshot()
	var positions: PackedVector3Array = swarm.positions_at(swarm.state.elapsed)
	swarm.set_process(false)
	check(swarm.set_parameter("blink_rate", 0.35).is_empty() and swarm.positions_at(swarm.state.elapsed) == positions, "changing flash rate preserves the choreography and playhead")
	var points := glow_grid(swarm)
	var minima := PackedFloat32Array()
	var maxima := PackedFloat32Array()
	minima.resize(points.size())
	minima.fill(1.0)
	maxima.resize(points.size())
	var fewest_bright := points.size()
	var most_bright := 0
	var flashes := 0
	var previous := PackedByteArray()
	previous.resize(points.size())
	for step in 41:
		var values := await glow_samples(swarm, camera, points, step * 0.15)
		var bright := 0
		for index in values.size():
			minima[index] = minf(minima[index], values[index])
			maxima[index] = maxf(maxima[index], values[index])
			if values[index] > 0.75:
				bright += 1
				if previous[index] == 0:
					flashes += 1
				previous[index] = 1
			else:
				previous[index] = 0
		fewest_bright = mini(fewest_bright, bright)
		most_bright = maxi(most_bright, bright)
	var flashing := 0
	for index in points.size():
		if maxima[index] - minima[index] > 0.25:
			flashing += 1
	print("Rendered firefly flashes over 6 seconds: ", flashing, "/", points.size(), " varied; simultaneous bright members ", fewest_bright, "-", most_bright)
	check(flashing > points.size() * 0.6, "most actual fireflies visibly flash rather than remaining steadily lit")
	check(fewest_bright > 0 and most_bright < points.size() * 0.4, "brief individual flashes stay asynchronous instead of blinking the entire swarm")
	check(swarm.set_parameter("blink_rate", 0.7).is_empty(), "increase the flash rate without restarting")
	points = glow_grid(swarm)
	previous.fill(0)
	var faster_flashes := 0
	for step in 41:
		var values := await glow_samples(swarm, camera, points, step * 0.15)
		for index in values.size():
			var bright := values[index] > 0.75
			if bright and previous[index] == 0:
				faster_flashes += 1
			previous[index] = 1 if bright else 0
	print("Rendered flashes at 0.35/s versus 0.7/s: ", flashes, " / ", faster_flashes)
	check(faster_flashes > flashes * 1.4, "increasing the positive rate measurably produces more actual flashes")
	var first := await glow_samples(swarm, camera, points, 0.75)
	await glow_samples(swarm, camera, points, 13.0)
	var repeated := await glow_samples(swarm, camera, points, 0.75)
	check(sample_difference(first, repeated) < 0.01, "rendered random flashes reproduce after seeking backward")
	check(swarm.set_parameter("blink_rate", 0.0).is_empty(), "zero rate enables steady firefly lights")
	points = glow_grid(swarm)
	first = await glow_samples(swarm, camera, points, 0.75)
	repeated = await glow_samples(swarm, camera, points, 3.0)
	check(sample_difference(first, repeated) < 0.01 and first[0] > 0.75, "zero rate keeps actual firefly lights bright and steady")
	check(swarm.set_parameter("profile", "drone").is_empty() and swarm.set_parameter("blink_rate", 1.2).is_empty(), "select drones with a nonzero flash rate")
	points = glow_grid(swarm)
	first = await glow_samples(swarm, camera, points, 0.75)
	repeated = await glow_samples(swarm, camera, points, 3.0)
	check(sample_difference(first, repeated) < 0.01 and first[0] > 0.75, "drones stay steadily lit regardless of firefly flash rate")
	check(swarm.apply_settings(saved).is_empty(), "restore composition after flash-render tests")
	swarm.body.show()
	swarm.set_process(true)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	evidence = args[0] if not args.is_empty() else ""
	var prefix := ProjectSettings.globalize_path("user://swarm-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	var swarm = scene.swarm
	var panel = scene.swarm_controls
	scene.island_controls.enabled.button_pressed = false
	scene.ambient_volume_slider.value = 0.0
	scene.ocean.get_node("Water").map_size = 128
	scene.ocean.get_node("Water/WaterSprayEmitter").hide()
	check(not swarm.visible and swarm.body == null, "disabled swarm allocates no rendering resources")
	for change in [{"count": 1001}, {"count": 42.5}, {"words": [""]}, {"words": ["lowercase"]}, {"words": ["\u2603"]}, {"profile": "missing"}, {"speed": NAN}, {"bounds": [2, -1, 2]}, {"mode": "return"}, {"motion_version": 3}, {"motion_version": 1.5}, {"blink_rate": -0.1}, {"blink_rate": 3.1}, {"blink_rate": NAN}, {"blink_version": 1.5}]:
		var invalid: Dictionary = swarm.DEFAULTS.duplicate(true)
		invalid.merge(change, true)
		check(not swarm.validate(invalid).is_empty(), "invalid configuration fails explicitly: " + str(change))
	var phrases: Array = []
	var cues: Array = []
	for index in 100:
		phrases.append("I")
		cues.append({"song": 2, "time": float(index)})
	var many: Dictionary = swarm.DEFAULTS.duplicate(true)
	many.words = phrases.duplicate()
	many.show.word_cues = cues.duplicate()
	check(swarm.validate(many).is_empty(), "100 phrases with matching musical cues are accepted")
	many.show.word_cues.append({"song": 2, "time": 100.0})
	check(not swarm.Show.validate(many.show).is_empty(), "101 musical cues are rejected")
	many.show.word_cues = []
	many.words.append("I")
	check(swarm.validate(many).contains("100"), "101 phrases are rejected with the current limit")
	panel._load()
	panel.fields.count.value = 32
	panel.words.text = "\n".join(phrases)
	panel.words.text_changed.emit()
	check(not panel.lint_label.text.contains("at most"), "the UI accepts 100 phrases without a count warning")
	panel.actions.apply.pressed.emit()
	check(swarm.state.words.size() == 100 and swarm.word_targets.size() == 100,
		"Apply builds the complete 100-phrase show")
	panel.words.text += "\nI"
	panel.words.text_changed.emit()
	check(panel.lint_label.text.contains("at most 100"), "the UI warns when more than 100 phrases are entered")
	panel.actions.apply.pressed.emit()
	check(swarm.state.words.size() == 100, "an over-limit Apply preserves the previous show")
	check(swarm.configure({
		"words": ["HI", "JOY"], "count": 500, "profile": "drone",
		"center": [0.0, 55.0, 0.0], "home": [0.0, 4.0, 0.0],
		"bounds": [80.0, 20.0, 25.0], "width": 65.0, "height": 18.0,
		"speed": 100.0, "launch": 0.25, "formation": 0.25, "hold": 4.0,
		"wander": 0.5, "return": 0.25, "color": [1.0, 0.02, 0.01], "color2": [1.0, 0.02, 0.01],
	}).is_empty(), "configure a real two-word show")
	panel.pressed.emit()
	panel.words.text = "hi|yo\nJOY"
	panel.fields.blink_rate.value = 0.5
	panel.actions.apply.pressed.emit()
	check(swarm.state.words == ["HI|YO", "JOY"], "native Apply normalizes typed words and applies the show")
	swarm._prepare()
	var low := INF
	var high := -INF
	for target in swarm.word_targets[0]:
		low = minf(low, target.y)
		high = maxf(high, target.y)
	# Two lines span 16 rows of the 18 m box; one line of this width spans under 12 m.
	check(high - low > 14.0 and swarm._word_text(0) == "HI YO", "a | splits a phrase into two lines")
	panel.words.text = "hi\nJOY"
	panel.actions.apply.pressed.emit()
	check(is_equal_approx(swarm.state.blink_rate, 0.5), "native flash-rate control applies its staged value")
	check(swarm.set_parameter("blink_rate", 0.35).is_empty(), "restore natural default blinking")
	panel.actions.start.pressed.emit()
	check(not swarm.state.running and not panel.message.text.is_empty(), "native Start reports the missing show conductor and playlist")
	check(swarm.command("start").is_empty() and swarm.state.running, "legacy choreography remains available for replay regression coverage")
	panel.actions.pause.pressed.emit()
	check(not swarm.state.running, "native Hold stops the show clock")
	panel.actions.hide.pressed.emit()
	panel.actions.pause.pressed.emit()
	check(not swarm.visible and not swarm.state.enabled, "Hold never unhides a hidden swarm")
	check(swarm.command("start").is_empty(), "restart legacy choreography for replay coverage")
	panel.actions.pause.pressed.emit()
	panel.dialog.hide()
	var cloud_radius := 0.0
	var central_members := 0
	for sample_time in [0.0, 5.0, 50.0, 10000.0]:
		for point in swarm._wander_positions(sample_time):
			var normalized: Vector3 = (point - Vector3(0, 55, 0)) / Vector3(40, 10, 12.5)
			cloud_radius = maxf(cloud_radius, normalized.length())
			if sample_time == 0.0 and normalized.length() < 0.5:
				central_members += 1
	check(cloud_radius <= 1.0, "wandering occupies a soft ellipsoidal cloud, not rectangular corners (radius %.3f)" % cloud_radius)
	check(central_members > 125, "cloud members gather toward a soft center rather than piling up at boundary faces")
	var departure: PackedVector3Array = swarm.positions_at(swarm.launch_stage.duration * 0.3)
	var departure_bend := 0.0
	for index in departure.size():
		var straight: Vector3 = swarm.homes[index].lerp(swarm.wander_start[index], swarm._ease(0.3))
		departure_bend += departure[index].distance_to(straight) / departure.size()
	check(departure_bend > 0.5, "departures follow curved, varied paths instead of a synchronized straight-line fan")
	var new_motion: Dictionary = swarm.settings_snapshot()
	var legacy_motion: Dictionary = new_motion.duplicate(true)
	legacy_motion.erase("motion_version")
	legacy_motion.erase("blink_rate")
	legacy_motion.erase("blink_version")
	check(swarm.apply_settings(legacy_motion, true).is_empty() and swarm.state.motion_version == 1 and swarm.state.blink_version == 1 and swarm.material.get_shader_parameter("legacy_blink"), "unversioned recorded swarms retain original choreography and glow pulsing")
	var legacy_departure: PackedVector3Array = swarm.positions_at(swarm.launch_stage.duration * 0.3)
	var legacy_drift := 0.0
	for index in legacy_departure.size():
		var expected: Vector3 = swarm.homes[index].lerp(swarm.wander_start[index], swarm._ease(0.3))
		legacy_drift = maxf(legacy_drift, legacy_departure[index].distance_to(expected))
	check(legacy_drift < 0.000001, "legacy takes preserve their original flight paths and timing")
	check(swarm.apply_settings(legacy_motion).is_empty() and swarm.state.motion_version == 2 and swarm.state.blink_version == 2 and is_equal_approx(swarm.state.blink_rate, 0.35), "ordinary unversioned scene settings upgrade to natural motion and blinking")
	var span: float = swarm.preview_span()
	var hold_time: float = swarm.launch_stage.duration + swarm.state.wander + swarm.cycle[1].duration + 1.0
	check(swarm.positions_at(0.0) == swarm.homes, "home start places every member at its own launch slot")
	check(swarm.preview(hold_time).is_empty() and swarm.phase_at(hold_time).word == "HI", "preview actual word formation")
	var formed: PackedVector3Array = swarm.positions_at(hold_time)
	for point in formed:
		check(absf(point.z) < 0.0001 and absf(point.y - 55.0) <= 9.0, "word targets lie in the configured world-space text plane")
	var boundary: float = swarm.launch_stage.duration
	check_speed(swarm, 0.0, boundary, "curved staggered launch")
	for stage in swarm.cycle:
		var before: PackedVector3Array = swarm.positions_at(boundary - 0.00001)
		var after: PackedVector3Array = swarm.positions_at(boundary + 0.00001)
		for index in 500:
			check(before[index].distance_to(after[index]) < 0.005, "stage transitions never teleport members")
		if stage.kind in ["form", "disperse"]:
			var middle: float = boundary + float(stage.duration) * 0.5
			before = swarm.positions_at(middle)
			after = swarm.positions_at(middle + 0.001)
			for index in 500:
				check(before[index].distance_to(after[index]) / 0.001 <= 101.0, "formation trajectories obey the configured speed limit")
		check_speed(swarm, boundary, stage.duration, stage.kind)
		boundary += float(stage.duration)
	check_speed(swarm, boundary, swarm.return_stage.duration, "curved scheduled return")
	var cycle_end := boundary
	var last_cloud: PackedVector3Array = swarm.positions_at(cycle_end - 0.00001)
	var return_cloud: PackedVector3Array = swarm.positions_at(cycle_end + 0.00001)
	for index in last_cloud.size():
		check(last_cloud[index].distance_to(return_cloud[index]) < 0.005, "the evolving cloud joins the return route without a jump")
	var returning: PackedVector3Array = swarm.positions_at(cycle_end + swarm.return_stage.duration * 0.3)
	var return_bend := 0.0
	for index in returning.size():
		var straight: Vector3 = swarm.wander_start[index].lerp(swarm.homes[index], swarm._ease(0.3))
		return_bend += returning[index].distance_to(straight) / returning.size()
	check(return_bend > 0.5, "returns use a curved traveling cluster instead of a synchronized straight-line fan")
	check(swarm.phase_at(span).kind == "complete" and swarm.positions_at(span) == swarm.homes, "finite sequence eventually returns everyone home")
	var saved: Dictionary = swarm.settings_snapshot()
	saved.loops = 0
	check(swarm.apply_settings(saved).is_empty() and swarm.phase_at(span * 20.0).kind != "complete", "zero repeats loops until Return home")
	saved.loops = 1
	saved.start = "airborne"
	check(swarm.apply_settings(saved).is_empty() and swarm.positions_at(0.0) == swarm.wander_start, "airborne start skips launch without stacking members")
	saved.start = "home"
	check(swarm.apply_settings(saved).is_empty() and swarm.preview(hold_time).is_empty(), "restore held show")
	var at_return: PackedVector3Array = swarm.positions_at(swarm.state.elapsed)
	check(swarm.command("return").is_empty(), "interrupt formation with Return home")
	check(swarm.positions_at(0.0) == at_return, "return starts at actual current positions")
	check_speed(swarm, 0.0, swarm.phase_at(0.0).duration, "interrupted return")
	check(swarm.command("pause").is_empty(), "hold an interrupted return")
	at_return = swarm.positions_at(swarm.state.elapsed)
	check(swarm.command("disperse").is_empty(), "interrupt return with Disperse")
	check(swarm.positions_at(0.0) == at_return, "repeated interruption also preserves positions")
	check(swarm.phase_at(10000.0).kind == "free", "dispersed members keep wandering rather than restarting lettering")
	var free_start: float = swarm.phase_at(0.0).duration
	var early_cloud: PackedVector3Array = swarm.positions_at(free_start + swarm.state.wander * 0.3)
	var later_cloud: PackedVector3Array = swarm.positions_at(free_start + swarm.state.wander * 1.7)
	var cloud_movement := 0.0
	for index in early_cloud.size():
		cloud_movement += early_cloud[index].distance_to(later_cloud[index]) / early_cloud.size()
	check(cloud_movement > 0.05, "free flight evolves instead of rewinding the same cloud motion")
	check_speed(swarm, free_start, swarm.state.wander * 10.0, "free cloud flight")
	check(swarm.command("pause").is_empty(), "hold an interrupted dispersal")
	var anchored: PackedVector3Array = swarm.positions_at(swarm.state.elapsed)
	scene.general_settings.default_buttons.swarm.pressed.emit()
	var anchored_defaults: Dictionary = scene.general_settings.preferences.load_preferences(scene.preferences_path)
	var anchor_error: String = swarm.apply_settings(anchored_defaults.menus.swarm)
	var restored_anchors: PackedVector3Array = swarm.positions_at(swarm.state.elapsed)
	var anchor_drift := 0.0
	for index in anchored.size():
		anchor_drift = maxf(anchor_drift, anchored[index].distance_to(restored_anchors[index]))
	check(anchor_error.is_empty() and anchor_drift < 0.000001, "independent defaults restore interrupted-flight anchors within one micrometer (maximum drift: %.12f m; %s)" % [anchor_drift, anchor_error])
	check(swarm.preview(hold_time).is_empty(), "scrub back into the show")
	scene._toggle_preview_pause()
	var held: float = swarm.state.elapsed
	await create_timer(0.08).timeout
	check(swarm.state.elapsed == held and not swarm.command("start").is_empty(), "preview pause freezes the swarm and guards transport")
	scene._toggle_preview_pause()
	check(scene.weather.set_preset("moonlit_night", 0.0).is_empty() and scene.weather.moon.set_enabled(false).is_empty(), "isolate nighttime swarm")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = Vector3(0, 55, 140)
	camera.look_at(Vector3(0, 55, 0), Vector3.UP)
	camera.fov = 50.0
	scene.get_node("Controls").hide()
	var drone := await image("drones-HI")
	check(red_pixels(drone) > 200, "actual instanced drone lights render visibly")
	var center := Vector2i(root.size / 2)
	check(red_pixels(drone, Rect2i(center + Vector2i(-3, -45), Vector2i(6, 90))) < 5, "rendered lettering retains the dark space between H and I")
	check(swarm.set_parameter("profile", "firefly").is_empty(), "replace drones with fireflies without replacing choreography")
	var fireflies := await image("fireflies-HI")
	check(red_pixels(fireflies) > 100 and swarm.body.multimesh.mesh is SphereMesh, "firefly profile changes actual geometry and emissive rendering")
	await check_blinking(swarm, camera)
	var original_state: Dictionary = swarm.settings_snapshot()
	for sample in [["launch-cloud", swarm.launch_stage.duration * 0.4], ["destination-cloud", swarm.launch_stage.duration + swarm.state.wander * 0.5], ["return-cloud", span - swarm.return_stage.duration * 0.5]]:
		check(swarm.preview(sample[1]).is_empty(), "preview natural " + sample[0])
		var cloud_frame := await image(sample[0])
		check(red_pixels(cloud_frame) > 40, "actual " + sample[0] + " renders a visible cluster")
	check(swarm.apply_settings(original_state).is_empty(), "restore lettering after cloud previews")
	check(swarm.configure({"count": 128, "bounds": [500.0, 1.0, 1.0], "speed": 1.0}).is_empty(), "configure a slow, extremely elongated cloud")
	check_speed(swarm, 0.0, swarm.launch_stage.duration, "elongated cloud launch")
	check_speed(swarm, swarm.launch_stage.duration, swarm.state.wander, "elongated live cloud")
	check_speed(swarm, swarm.preview_span() - swarm.return_stage.duration, swarm.return_stage.duration, "elongated cloud return")
	check(swarm.apply_settings(original_state).is_empty(), "restore original show after extreme speed checks")
	var original_custom: Color = swarm.lights.multimesh.get_instance_custom_data(0)
	check(swarm.configure({"seed": 9753}).is_empty() and swarm.lights.multimesh.get_instance_custom_data(0) != original_custom, "changing the seed refreshes per-member GPU blink phases")
	check(swarm.apply_settings(original_state).is_empty() and swarm.lights.multimesh.get_instance_custom_data(0) == original_custom, "restoring a seed restores GPU variation as well as positions")
	panel.pressed.emit()
	await image("controls")
	check(panel.dialog.visible and scene.general_settings.default_buttons.has("swarm"), "native Swarm panel and independent save action are wired")
	panel.dialog.hide()
	scene.general_settings.default_buttons.swarm.pressed.emit()
	var preferences: Dictionary = scene.general_settings.preferences.load_preferences(scene.preferences_path)
	check(preferences.menus.has("swarm") and preferences.menus.swarm.words == ["HI", "JOY"] and is_equal_approx(preferences.menus.swarm.blink_rate, 0.35), "independent menu saves applied show configuration and flash rate")
	check(swarm.command("resume").is_empty(), "save an actively running show as the startup composition")
	scene.general_settings.default_buttons.main.pressed.emit()
	preferences = scene.general_settings.preferences.load_preferences(scene.preferences_path)
	var restore_positions: PackedVector3Array = swarm.positions_at(preferences.menus.scene.swarm.elapsed)
	scene.queue_free()
	await process_frame
	scene = load("res://waves1.tscn").instantiate()
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	swarm = scene.swarm
	panel = scene.swarm_controls
	check(swarm.state.enabled and not swarm.state.running and swarm.state.profile == "firefly" and swarm.state.words == ["HI", "JOY"], "main defaults restore the held composition without restarting the show")
	check(is_equal_approx(swarm.state.blink_rate, 0.35) and swarm.state.blink_version == 2, "main defaults restore natural blinking")
	check(swarm.positions_at(swarm.state.elapsed) == restore_positions, "restart exactly restores every deterministic member position")
	var settings = scene.SettingsFile.new()
	var legacy: Dictionary = settings._snapshot(scene)
	legacy.erase("swarm")
	var current: Dictionary = swarm.settings_snapshot()
	check(settings._apply(scene, legacy, {}, {}).is_empty() and not swarm.state.enabled, "older compatible scenes without swarm data switch it off")
	check(swarm.apply_settings(current).is_empty(), "restore current composition")
	scene.get_node("Controls").hide()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var swarm_ms := await gpu_ms()
	swarm.set_parameter("enabled", false)
	var base_ms := await gpu_ms()
	print("500-member swarm GPU ms at ", root.size, ": baseline ", base_ms, ", with fireflies ", swarm_ms)
	check(swarm.set_parameter("enabled", true).is_empty() and swarm.preview(swarm.launch_stage.duration * 0.4).is_empty() and swarm.command("resume").is_empty(), "capture actual curved cloud flight, not just stationary lettering")
	var take_path := prefix + ".json"
	check(scene.take_capture.start(take_path, scene).is_empty(), "start actual swarm take")
	await create_timer(0.2).timeout
	check(swarm.set_parameter("blink_rate", 0.8).is_empty(), "record changing the flash rate without restarting choreography")
	check(swarm.set_parameter("profile", "drone").is_empty(), "record a member-profile change without restarting choreography")
	await create_timer(0.2).timeout
	check(swarm.set_parameter("enabled", false).is_empty(), "record hiding the swarm")
	await create_timer(0.35).timeout
	scene.take_capture.stop()
	var take = preload("res://take_file.gd").new()
	var error: String = take.load_take(take_path, scene)
	check(error.is_empty(), "load swarm take: " + error)
	var outputs: Array[String] = []
	if error.is_empty():
		check(take.apply_at(0.15, scene).is_empty() and swarm.state.enabled and is_equal_approx(swarm.state.blink_rate, 0.35), "seek to visible swarm with its recorded flash rate")
		var first: PackedVector3Array = swarm.positions_at(swarm.state.elapsed)
		check(take.apply_at(0.3, scene).is_empty() and swarm.state.profile == "drone" and swarm.body.multimesh.mesh is ArrayMesh, "recorded profile changes reconstruct actual drone geometry")
		check(is_equal_approx(swarm.state.blink_rate, 0.8), "recorded flash-rate changes replay")
		check(take.apply_at(0.6, scene).is_empty() and not swarm.state.enabled, "seek to hidden swarm")
		check(take.apply_at(0.15, scene).is_empty() and swarm.positions_at(swarm.state.elapsed) == first, "backward seeking reproduces exact member positions")
		var output := prefix + ".mp4"
		outputs.append(output)
		var status := [""]
		scene.offline_export.status_changed.connect(func(text): status[0] = text)
		error = scene.offline_export.start(take_path, output, 640, 360, 30, scene)
		check(error.is_empty(), "start actual swarm MP4: " + error)
		if error.is_empty():
			root.disable_3d = true
			var deadline := Time.get_ticks_msec() + 150000
			while scene.offline_export.active and Time.get_ticks_msec() < deadline:
				await process_frame
			root.disable_3d = false
			check(not scene.offline_export.active and status[0].begins_with("Saved "), "swarm export completes: " + status[0])
			var decoded: Array[Image] = []
			for time in [0.15, 0.6]:
				var path := prefix + "-%s.png" % time
				outputs.append(path)
				var ignored := []
				var arguments := PackedStringArray(["-v", "error", "-n", "-ss", str(time), "-i", output, "-frames:v", "1", path])
				var executable := "ffmpeg"
				if OS.has_environment("FLATPAK_ID"):
					executable = "/usr/bin/flatpak-spawn"
					arguments = PackedStringArray(["--host", "ffmpeg"]) + arguments
				check(OS.execute(executable, arguments, ignored, true) == 0, "decode actual swarm MP4")
				if FileAccess.file_exists(path):
					decoded.append(Image.load_from_file(path))
			if decoded.size() == 2:
				print("Exported swarm red pixels: visible ", red_pixels(decoded[0]), ", hidden ", red_pixels(decoded[1]))
				check(red_pixels(decoded[0]) > red_pixels(decoded[1]) + 50, "actual MP4 reproduces visible then hidden swarm")
		var legacy_performance = preload("res://performance_take.gd").new()
		legacy_performance.frames = take.data.performance.duplicate(true)
		for frame in legacy_performance.frames:
			if frame.has("swarm"):
				frame.swarm.erase("motion_version")
				frame.swarm.erase("blink_rate")
				frame.swarm.erase("blink_version")
		check(legacy_performance.validate(legacy_performance.frames, take.data.duration, scene, take.data.settings).is_empty(), "pre-cloud recorded performance frames remain valid")
		check(legacy_performance.apply_at(0.15, scene).is_empty() and swarm.state.motion_version == 1 and swarm.state.blink_version == 1, "actual performance replay selects legacy motion and pulsing for unversioned frames")
		var legacy_first: PackedVector3Array = swarm.positions_at(swarm.state.elapsed)
		check(legacy_performance.apply_at(0.6, scene).is_empty() and legacy_performance.apply_at(0.15, scene).is_empty() and swarm.positions_at(swarm.state.elapsed) == legacy_first, "legacy performance frames remain deterministic across backward seeks")
		check(swarm.apply_settings(swarm.settings_snapshot()).is_empty() and swarm.state.motion_version == 1 and swarm.configure({}).is_empty() and swarm.state.motion_version == 2 and swarm.state.blink_version == 2, "applying a configuration upgrades an explicitly legacy show")
	scene.queue_free()
	await process_frame
	if failures == 0:
		for path in [prefix + ".cfg", take_path, take.audio_path] + outputs:
			if FileAccess.file_exists(path):
				check(DirAccess.remove_absolute(path) == OK, "clean swarm fixture")
	else:
		print("TEST OUTPUT ", prefix)
	print("Swarm choreography, profiles, native controls, defaults and reproducible export: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
