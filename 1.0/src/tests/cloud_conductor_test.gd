extends SceneTree

var failures := 0
var melody_impacts: Array = []
var drum_impacts: Array = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func write_fixture(path: String) -> void:
	var bytes := PackedByteArray([
		77, 84, 104, 100, 0, 0, 0, 6, 0, 1, 0, 2, 1, 224,
		77, 84, 114, 107, 0, 0, 0, 42,
		0, 255, 81, 3, 7, 161, 32,
		0, 144, 60, 100, 0, 153, 36, 100,
		131, 96, 145, 64, 100, 0, 145, 38, 100, 0, 153, 38, 100,
		131, 96, 144, 67, 100, 0, 153, 42, 100,
		131, 96, 255, 47, 0,
		77, 84, 114, 107, 0, 0, 0, 9,
		0, 144, 72, 100, 139, 32, 255, 47, 0,
	])
	var file := FileAccess.open(path, FileAccess.WRITE)
	check(file != null, "create MIDI fixture")
	if file != null:
		file.store_buffer(bytes)


func _run() -> void:
	var fixture := ProjectSettings.globalize_path("user://conductor-fixture-%d.mid" % OS.get_process_id())
	write_fixture(fixture)
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.ocean.get_node("Water").map_size = 128
	scene.island_controls.enabled.button_pressed = false
	var instruments = scene.get_node("Instruments")
	var mallet = instruments.get_instrument("xylophone")
	check(mallet.set_enabled(true).is_empty(), "enable mallet")
	mallet.global_position = Vector3(-50, 15, 0)
	var created: Dictionary = instruments.create_instrument("drum_kit")
	check(not created.has("error"), "create kit")
	if created.has("error"):
		quit(1)
		return
	var kit = created.instrument
	kit.global_position = Vector3(50, 15, 0)
	var clouds = scene.get_node("Clouds")
	var controller_index: int = clouds.create_cloud()
	var melody_index: int = clouds.create_cloud()
	var drum_index: int = clouds.create_cloud()
	var controller = clouds.conductors[controller_index]
	var melody = clouds.emitters[melody_index]
	var drums = clouds.emitters[drum_index]
	var melody_id: String = clouds.configurations[melody_index].id
	var drum_id: String = clouds.configurations[drum_index].id
	if "--canopy-only" in OS.get_cmdline_user_args():
		await _check_canopy(scene, controller, melody_index, mallet, kit, fixture)
		DirAccess.remove_absolute(fixture)
		print("Rain Canopy: %d failure(s)" % failures)
		quit(1 if failures else 0)
		return
	check(melody.set_target(mallet.instrument_id).is_empty() and melody.fit_above_instrument().is_empty(), "fit melody cloud")
	drums.drop_height = 9.0
	check(drums.set_target(kit.instrument_id).is_empty() and drums.fit_above_instrument().is_empty(), "fit drum cloud")
	var ui = scene.cloud_controls
	ui._select(controller_index)
	ui.conductor_enabled.button_pressed = true
	ui.pressed.emit()
	ui.tabs.current_tab = 2
	for tick in 3:
		await process_frame
	check(ui.dialog.size.y <= root.size.y and ui.dialog.size.x <= root.size.x, "conductor tab fits within the viewport")
	ui.dialog.hide()
	check(controller.enabled and ui.midi_play.disabled, "UI enables conductor role rather than solo playback")
	check(ui.conductor_rows.has(melody_id) and ui.conductor_rows.has(drum_id), "UI lists selectable musician clouds")
	ui.conductor_rows[melody_id].selected.button_pressed = true
	ui.conductor_rows[drum_id].selected.button_pressed = true
	check(controller.routes.size() == 2, "UI selections assign both clouds")
	check(controller.route_for(drum_id).channels == [9] and not 9 in controller.route_for(melody_id).channels, "UI defaults percussion to the kit and excludes it from melodic clouds")
	check(controller.load_file(fixture).is_empty(), "load conductor MIDI")
	check(not controller.load_file("user://invalid.mid").is_empty() and controller.path == fixture, "invalid MIDI paths do not replace the loaded score")
	var melody_route: Dictionary = ui.conductor_rows[melody_id]
	melody_route.channels.text = "1,2"
	melody_route.channels.text_submitted.emit("1,2")
	check(controller.route_for(melody_id).channels == [0, 1], "UI accepts multiple channel assignments")
	melody_route = ui.conductor_rows[melody_id]
	melody_route.tracks.text = "1"
	melody_route.tracks.text_submitted.emit("1")
	check(controller.route_for(melody_id).tracks == [0], "UI accepts a track filter")
	melody_route = ui.conductor_rows[melody_id]
	melody_route.offset.text = "-50"
	melody_route.offset.text_submitted.emit("-50")
	check(controller.route_for(melody_id).offset_ms == -50, "UI accepts a negative timing offset")
	melody_route = ui.conductor_rows[melody_id]
	melody_route.tracks.text = "*"
	melody_route.tracks.text_submitted.emit("*")
	check(controller.route_for(melody_id).offset_ms == -50, "editing filters preserves the timing offset")
	melody_route = ui.conductor_rows[melody_id]
	melody_route.tracks.text = "1"
	melody_route.tracks.text_submitted.emit("1")
	melody_route = ui.conductor_rows[melody_id]
	melody_route.offset.text = "1001"
	melody_route.offset.text_submitted.emit("1001")
	check(controller.route_for(melody_id).offset_ms == -50 and ui.conductor_status.text.contains("-1000 to 1000"), "out-of-range timing offsets are reported without changing the route")
	melody_route.offset.text = "0.5"
	melody_route.offset.text_submitted.emit("0.5")
	check(controller.route_for(melody_id).offset_ms == -50, "fractional timing offsets are rejected")
	melody_route = ui.conductor_rows[melody_id]
	melody_route.offset.text = "-50"
	melody_route.channels.text = "17"
	melody_route.channels.text_submitted.emit("17")
	check(controller.route_for(melody_id).channels == [0, 1] and ui.conductor_status.text.contains("1 to 16"), "invalid channels are reported without changing the route")
	melody_route.channels.text = "1,,2"
	melody_route.channels.text_submitted.emit("1,,2")
	check(controller.route_for(melody_id).channels == [0, 1] and ui.conductor_status.text.contains("1 to 16"), "empty list entries cannot silently select all channels")
	melody_route.channels.text = ""
	melody_route.channels.text_submitted.emit("")
	check(controller.route_for(melody_id).channels == [0, 1] and ui.conductor_status.text.contains("1 to 16"), "an empty filter cannot silently select all channels")

	var settings = preload("res://settings_file.gd").new()
	ui._select(drum_index)
	ui.cloud_visible.button_pressed = false
	check(not clouds.objects[drum_index].get_node("Volume").is_visible_in_tree()
		and not clouds.objects[drum_index].get_node("Light").is_visible_in_tree(), "individual visibility hides the cloud and its light")
	ui._select(controller_index)
	ui.conductor_master_gain.value = -3.0
	ui.conductor_gain_inputs[kit.instrument_id].value = 6.0
	var snapshot: Dictionary = settings._snapshot(scene)
	check(settings._validate(snapshot, scene).is_empty(), "conductor settings validate")
	var performance = preload("res://performance_take.gd").new()
	performance.capture(0.0, scene)
	check(not performance.frames[0].clouds[controller_index].has("conductor"), "captured visual frames do not depend on conductor score files")
	var bad := snapshot.duplicate(true)
	bad.clouds[controller_index].conductor.routes[0].channels = [16]
	check(not settings._validate(bad, scene).is_empty(), "invalid saved routes are rejected")
	bad = snapshot.duplicate(true)
	bad.clouds[controller_index].conductor.routes[0].offset_ms = 1001
	check(not settings._validate(bad, scene).is_empty(), "out-of-range saved offsets are rejected")
	bad.clouds[controller_index].conductor.routes[0].offset_ms = 0.5
	check(not settings._validate(bad, scene).is_empty(), "fractional saved offsets are rejected")
	var old_conductor: Dictionary = snapshot.clouds[controller_index].conductor.duplicate(true)
	old_conductor.erase("master_gain_db")
	old_conductor.erase("instrument_gains_db")
	for route in old_conductor.routes:
		route.erase("offset_ms")
	var legacy_controller = preload("res://cloud_conductor.gd").new()
	check(legacy_controller.apply_settings(old_conductor).is_empty() and legacy_controller.route_for(melody_id).offset_ms == 0, "older conductor routes default to zero offset")
	check(legacy_controller.impact_gain_db(kit.instrument_id) == 0.0, "older scenes default to unity gain")
	legacy_controller.free()
	var legacy := snapshot.duplicate(true)
	for cloud in legacy.clouds:
		cloud.erase("conductor")
	check(settings._validate(legacy, scene).is_empty(), "older scenes without conductors remain valid")
	var settings_path := "user://conductor-settings-%d.json" % OS.get_process_id()
	var expected: Array = clouds.settings_snapshot()
	check(settings.export_settings(scene, settings_path).is_empty(), "export conductor settings")
	check(settings.import_settings(scene, settings_path).is_empty() and JSON.stringify(clouds.settings_snapshot()) == JSON.stringify(expected), "restore conductor settings and routes")
	controller = clouds.conductors[controller_index]
	melody = clouds.emitters[melody_index]
	drums = clouds.emitters[drum_index]
	ui._select(controller_index)
	check(controller.enabled and not controller.active and controller.routes.size() == 2, "restored conductor remains stopped")
	check(not drums.cloud.visible and melody.cloud.visible, "hidden clouds stay hidden on scene round-trip and older clouds default to visible")
	check(controller.route_for(melody_id).offset_ms == -50 and ui.conductor_rows[melody_id].offset.text == "-50", "saved timing offset round-trips into the UI")
	check(ui.conductor_master_gain.value == -3.0 and ui.conductor_gain_inputs[kit.instrument_id].value == 6.0
		and ui.conductor_gain_inputs[mallet.instrument_id].value == 0.0, "saved mix round-trips into the UI")
	var melody_map: Dictionary = melody.launch_map.duplicate(true)
	melody.launch_map.clear()
	check(controller.set_route(melody_id, [0, 1], [2], true).is_empty() and controller.play().is_empty()
		and drums.active and not melody.active and melody.launch_map.is_empty() and controller.status.contains(mallet.instrument_label)
		and controller.status.contains("no MIDI notes match"), "an unmatched ordinary route warns while the remaining instrument plays")
	controller.stop()
	melody.launch_map = melody_map
	check(controller.set_route(melody_id, [0], [1], true).is_empty() and controller.play().is_empty() and melody.performance_notes.size() == 1 and melody.performance_notes[0].note == 72, "track filtering isolates one of two tracks on the same channel")
	controller.stop()
	check(controller.set_route(melody_id, [0, 1], [0], true).is_empty(), "restore the matching track route")

	var fitted_size: Array = clouds.configurations[drum_index].size.duplicate()
	clouds.configurations[drum_index].size[0] = 2.0
	clouds.configurations[drum_index].size[2] = 2.0
	clouds.update_cloud(drum_index)
	check(not controller.play().is_empty() and not melody.active and not drums.active and not controller.active and melody.conductor_owner == null, "failed ensemble start rolls back already prepared musicians")
	clouds.configurations[drum_index].size = fitted_size
	clouds.update_cloud(drum_index)
	melody.impact.connect(func(expected_time, actual_time, note, _velocity): melody_impacts.append([expected_time, actual_time, note]))
	drums.impact.connect(func(expected_time, actual_time, note, _velocity): drum_impacts.append([expected_time, actual_time, note]))
	ui.conductor_play.pressed.emit()
	check(controller.active and melody.active and drums.active, "one UI action starts the ensemble: " + ui.conductor_status.text)
	ui.hide_musician_clouds.pressed.emit()
	check(controller.cloud.visible and not melody.cloud.visible and not drums.cloud.visible
		and melody.active and drums.active, "hide all affects musician clouds without stopping MIDI or hiding the conductor")
	var listener := root.get_camera_3d()
	var previous_camera_position := listener.global_position
	var near_trim: SpinBox = ui.conductor_gain_inputs[melody.instrument.instrument_id]
	var far_trim: SpinBox = ui.conductor_gain_inputs[drums.instrument.instrument_id]
	listener.global_position = Vector3(-200.0, 15.0, 0.0)
	ui.conductor_auto_level.pressed.emit()
	check(ui.conductor_status.text.contains("within audio range") and near_trim.value == 0.0 and far_trim.value == 6.0,
		"auto level reports an out-of-range pair without replacing either trim")
	listener.global_position = Vector3(-100.0, 15.0, 0.0)
	check(not ui.conductor_auto_level.disabled, "auto level is available during rehearsal")
	ui.conductor_auto_level.pressed.emit()
	check(near_trim.value == -4.0 and far_trim.value == 12.0 and ui.conductor_master_gain.value == -3.0,
		"auto level offsets the 16 dB distance difference without exceeding the boost limit or changing the master")
	far_trim.value = 6.0
	check(controller.instrument_gains_db[drums.instrument.instrument_id] == 6.0 and near_trim.value == -4.0,
		"individual trim edits still work after leveling")
	check(not ui.conductor_reset_trims.disabled, "reset trims is available during rehearsal")
	ui.conductor_reset_trims.pressed.emit()
	check(near_trim.value == 0.0 and far_trim.value == 0.0 and ui.conductor_master_gain.value == -3.0
		and controller.settings_snapshot().instrument_gains_db.is_empty(), "reset clears all saved trims without changing the master")
	listener.global_position = previous_camera_position
	check(melody.performance_notes.size() == 4 and drums.performance_notes.size() == 3, "channel and track routes select the intended notes")
	for event in drums.performance_notes:
		check(event.channel == 9, "a melodic note in the kit's pitch range is not routed to the kit")
	check(absf(melody.flight_time - drums.flight_time) > 0.1 and is_equal_approx(melody.clock, drums.clock), "different flight times share one pre-roll timeline")
	check(not melody.play().is_empty() and not controller.set_enabled(false).is_empty(), "conducted musicians and the role cannot be changed during playback")
	var performance_ui = scene.performance_controls
	performance_ui.cloud_id = melody_id
	performance_ui._refresh()
	check(performance_ui.actions.pause.disabled and performance_ui.actions.stop.disabled, "standalone performance controls cannot desynchronize a conducted cloud")
	melody.set_paused(true)
	check(controller.paused and melody.paused and drums.paused, "pausing an owned musician pauses the whole ensemble")
	controller.set_paused(false)
	ui.conductor_pause.pressed.emit()
	var held: float = melody.clock
	for tick in 20:
		await physics_frame
	check(controller.paused and melody.paused and drums.paused and is_equal_approx(melody.clock, held) and is_equal_approx(drums.clock, held), "pause freezes every musician on the same timeline")
	ui.conductor_pause.pressed.emit()
	var deadline := Time.get_ticks_msec() + 20000
	while controller.active and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(not controller.active and not melody.active and not drums.active, "ensemble finishes and releases all clouds")
	check(melody_impacts.size() == 4 and drum_impacts.size() == 3, "both instruments receive every routed note")
	if melody_impacts.size() == 4 and drum_impacts.size() == 3:
		for i in 3:
			var melody_index_at_time := i if i < 2 else 3
			check(absf(float(melody_impacts[melody_index_at_time][1]) - float(drum_impacts[i][1])) <= melody.step + 0.0001, "simultaneous notes strike within a physics step")
	check(melody.conductor_owner == null and drums.conductor_owner == null, "finished ensemble releases musician ownership")
	melody_impacts.clear()
	drum_impacts.clear()
	check(controller.set_route(melody_id, [0, 1], [0], true, -1000).is_empty() and controller.play().is_empty(), "start with a one-second musician advance")
	check(is_equal_approx(melody.clock, drums.clock) and -melody.clock >= melody.flight_time + 1.0 - 0.0001, "pre-roll includes the full advance of the first note")
	check(is_equal_approx(melody.performance_notes[0].time, -1.0) and is_equal_approx(controller.source_notes[0].time, 0.0), "offset shifts the routed events without changing the source score")
	deadline = Time.get_ticks_msec() + 20000
	while controller.active and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(not controller.active and melody_impacts.size() == 4 and drum_impacts.size() == 3, "advanced playback delivers every note")
	if not melody_impacts.is_empty() and not drum_impacts.is_empty():
		check(absf(float(melody_impacts[0][1]) - float(drum_impacts[0][1]) + 1.0) <= melody.step * 2.0 + 0.0001, "the first note is advanced by one second")
	melody_impacts.clear()
	drum_impacts.clear()
	check(controller.set_route(melody_id, [0, 1], [0], true, 1000).is_empty() and controller.play().is_empty(), "start with a one-second musician delay")
	deadline = Time.get_ticks_msec() + 20000
	while controller.active and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(not controller.active and melody_impacts.size() == 4 and drum_impacts.size() == 3, "delayed playback delivers every note")
	if not melody_impacts.is_empty() and not drum_impacts.is_empty():
		check(absf(float(melody_impacts[0][1]) - float(drum_impacts[0][1]) - 1.0) <= melody.step * 2.0 + 0.0001, "the first note is delayed by one second")
	check(controller.set_route(melody_id, [0, 1], [0], true).is_empty(), "restore the default timing offset")
	var cue_results := []
	clouds.emitters[controller_index].show_action_result.connect(func(action, request_id, error): cue_results.append([action, request_id, error]))
	clouds.emitters[controller_index].request_show_action("play", "conductor-test")
	check(controller.active and cue_results == [["play", "conductor-test", ""]], "cloud show action starts the conductor ensemble")
	clouds.stop_all()
	check(not controller.active and not melody.active and not drums.active, "global stop ends the entire ensemble")
	melody_impacts.clear()
	drum_impacts.clear()
	check(controller.set_route(melody_id, [0, 1], [0], true, -200).is_empty(), "set the loop timing offset")
	check(controller.set_loop(true).is_empty() and controller.play().is_empty(), "start a synchronized ensemble loop")
	deadline = Time.get_ticks_msec() + 15000
	while controller.active and (melody_impacts.size() < 5 or drum_impacts.size() < 4) and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(melody.launch_cycle >= 1 and drums.launch_cycle >= 1 and is_equal_approx(melody.clock, drums.clock), "all parts repeat on the shared score timeline")
	if melody_impacts.size() >= 5 and drum_impacts.size() >= 4:
		for pair in [[0, 0], [4, 3]]:
			check(absf(float(melody_impacts[pair[0]][1]) - float(drum_impacts[pair[1]][1]) + 0.2) <= melody.step * 2.0 + 0.0001, "timing offset is preserved across loop cycles")
	else:
		check(false, "loop playback produces the next cycle's impacts")
	controller.stop()
	melody_impacts.clear()
	drum_impacts.clear()
	check(controller.play().is_empty(), "start a bounded conductor loop")
	melody.performance_launch_until = 1.75
	drums.performance_launch_until = 1.75
	deadline = Time.get_ticks_msec() + 15000
	while controller.active and Time.get_ticks_msec() < deadline:
		await physics_frame
		await process_frame
	check(not controller.active and melody.missed == 0 and drums.missed == 0, "bounded loop finishes without expiring launched stones")
	for pair in [[melody, melody_impacts], [drums, drum_impacts]]:
		check(pair[1].size() > pair[0].performance_notes.size(), "bounded playback includes repeated notes")
		for event in pair[1]:
			check(float(event[0]) - pair[0].flight_time <= 1.75 + 0.000001, "no notes launch after the loop cutoff")
	check(controller.play().is_empty() and melody.performance_launch_until == INF and drums.performance_launch_until == INF, "the next live loop resets its render-only cutoff")
	clouds.delete_cloud(drum_index)
	check(not controller.active and not melody.active and melody.conductor_owner == null, "removing a musician stops and releases the whole ensemble")
	check(controller.play().contains("missing"), "a missing assigned cloud is reported")
	check(controller.set_route(drum_id, [], [], false).is_empty() and controller.set_loop(false).is_empty(), "remove the missing route and stop looping")
	check(controller.set_route(melody_id, [0, 1], [0], true).is_empty(), "restore the mallet route")
	created = instruments.create_instrument("piano")
	check(not created.has("error"), "create piano")
	if not created.has("error"):
		var piano = created.instrument
		piano.global_position = Vector3(100, 15, 0)
		var piano_index: int = clouds.create_cloud()
		var piano_score = clouds.emitters[piano_index]
		var piano_id: String = clouds.configurations[piano_index].id
		check(piano_score.set_target(piano.instrument_id).is_empty() and piano_score.fit_above_instrument().is_empty(), "fit piano cloud")
		check(controller.set_route(piano_id, [0, 1], [0], true).is_empty(), "route the same notes to the piano")
		var piano_impacts: Array = []
		piano_score.impact.connect(func(expected_time, actual_time, note, _velocity): piano_impacts.append([expected_time, actual_time, note]))
		melody_impacts.clear()
		check(controller.play().is_empty(), "start unadjusted piano and mallet")
		deadline = Time.get_ticks_msec() + 20000
		while controller.active and Time.get_ticks_msec() < deadline:
			await physics_frame
			await process_frame
		check(not controller.active and piano_impacts.size() == 4 and melody_impacts.size() == 4, "unadjusted piano and mallet play every note")
		if piano_impacts.size() == 4 and melody_impacts.size() == 4:
			var baseline: float = piano_impacts[0][1] - melody_impacts[0][1]
			piano_impacts.clear()
			melody_impacts.clear()
			check(controller.set_route(piano_id, [0, 1], [0], true, -50).is_empty() and controller.play().is_empty(), "start piano with a 50 ms advance")
			deadline = Time.get_ticks_msec() + 20000
			while controller.active and Time.get_ticks_msec() < deadline:
				await physics_frame
				await process_frame
			check(not controller.active and piano_impacts.size() == 4 and melody_impacts.size() == 4, "adjusted piano and mallet play every note")
			if piano_impacts.size() == 4 and melody_impacts.size() == 4:
				var adjusted: float = piano_impacts[0][1] - melody_impacts[0][1]
				check(absf((baseline - adjusted) - 0.05) <= melody.step + 0.0001, "50 ms advance shifts the physical piano hammer strike by 50 ms")
	check(DirAccess.remove_absolute(fixture) == OK and DirAccess.remove_absolute(ProjectSettings.globalize_path(settings_path)) == OK, "remove conductor test fixtures")
	scene.queue_free()
	await process_frame
	if failures == 0:
		print("Cloud conductor ensemble: PASS")
	quit(1 if failures else 0)


func _check_canopy(scene: Node, controller: Node, index: int, mallet: Node3D, kit: Node3D, fixture: String) -> void:
	var clouds = scene.get_node("Clouds")
	var id: String = clouds.configurations[index].id
	check(controller.set_enabled(true).is_empty() and controller.load_file(fixture).is_empty(), "configure canopy conductor")
	check(controller.set_route(id, [0], [0], true, 0, mallet.instrument_id).is_empty(), "assign mallet to canopy")
	check(controller.set_route(id, [0, 9], [0], true, 0, kit.instrument_id).is_empty(), "assign kit with an overlapping channel to the same canopy")
	var individual: int = clouds.create_cloud()
	check(clouds.emitters[individual].set_target(kit.instrument_id).is_empty(), "reference the canopy kit from a separate individual cloud")
	var unrelated: int = clouds.create_cloud()
	check(clouds.emitters[unrelated].set_target("water").is_empty(), "create a cloud outside the ensemble")
	var cloud_ui = scene.cloud_controls
	cloud_ui._select(clouds.objects.find(controller.cloud))
	cloud_ui.hide_musician_clouds.pressed.emit()
	check(not clouds.objects[individual].visible and clouds.objects[index].visible
		and clouds.objects[unrelated].visible and controller.cloud.visible, "hide all finds individual canopy musicians but leaves the canopy and unrelated clouds visible")
	cloud_ui.show_musician_clouds.pressed.emit()
	check(clouds.objects[individual].visible, "show all restores an individual canopy musician cloud")
	await create_timer(0.4).timeout
	clouds.apply_rain({"enabled": true, "intensity": 30.0, "clock": 0.0, "sound": true, "idle_canopy": true})
	await physics_frame
	await process_frame
	check(not controller.active and clouds.objects[index].has_node("Rain")
		and not clouds.objects[individual].has_node("Rain") and clouds.rain_audio.level > 0.0,
		"opening rain and ambience can start on the idle canopy without starting MIDI or other clouds")
	clouds.apply_rain(clouds.RAIN_DEFAULTS)
	controller.set_loop(true)
	check(controller.set_route(id, [8], [0], true, 0, kit.instrument_id).is_empty(), "assign a kit route with no matching channel")
	check(controller.play().is_empty() and controller.members.size() == 1
		and controller.member_routes[0].instrument_id == mallet.instrument_id
		and controller.status.contains(kit.instrument_label) and controller.status.contains("no MIDI notes match"),
		"an unmatched kit warns without preventing the mallet from playing")
	controller.stop()
	check(controller.set_route(id, [0], [1], true, 0, kit.instrument_id).is_empty()
		and controller.play().is_empty() and controller.members.size() == 1
		and controller.status.contains("no matching notes are in its playable range"),
		"a kit with only out-of-range notes warns while the mallet plays")
	controller.stop()
	check(controller.set_route(id, [8], [0], true, 0, kit.instrument_id).is_empty(), "restore an unmatched kit route")
	check(controller.set_route(id, [8], [0], true, 0, mallet.instrument_id).is_empty(), "make all canopy routes unmatched")
	check(controller.play().contains("No playable notes") and not controller.active, "an entirely unplayable ensemble fails explicitly")
	check(controller.set_route(id, [0], [0], true, 0, mallet.instrument_id).is_empty()
		and controller.set_route(id, [0, 9], [0], true, 0, kit.instrument_id).is_empty(), "restore playable canopy routes")
	var original: Dictionary = controller.canopy_plan()
	kit.move_receiver(kit.global_position + Vector3(-25.0, -5.0, 12.0))
	await create_timer(0.5).timeout
	var fitted: Dictionary = controller.canopy_plan()
	check(fitted.groups[index].size.x < original.groups[index].size.x and clouds.objects[index].global_position.is_equal_approx(fitted.groups[index].position),
		"idle instrument edits recenter and shrink the canopy")
	var error: String = controller.play()
	check(error.is_empty(), "start canopy: " + error)
	if not error.is_empty():
		return
	check(controller.status.contains("%s: 2" % kit.instrument_label), "kit skips out-of-range melody notes without blocking the mallet")
	var scores: Array = controller.members.duplicate()
	check(scores.size() == 2 and scores.all(func(score): return score.cloud == clouds.objects[index]), "both lanes use one visible cloud")
	for score in scores:
		for drop in score.trajectory_plan.paths.values():
			check(Vector2(drop.position.x, drop.position.z).is_equal_approx(Vector2(drop.target.x, drop.target.z)) and drop.velocity == Vector3.ZERO,
				"hail releases directly above each target with no sideways velocity")
	var deadline := Time.get_ticks_msec() + 20000
	while controller.active and scores.any(func(score): return score.played < 4) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(controller.active and scores.all(func(score): return score.played >= 4 and score.wrong_notes == 0 and score.missed == 0),
		"both instruments receive their own notes across loop boundaries")
	controller.set_paused(true)
	check(scores.all(func(score): return score.paused), "one conductor pauses both lanes")
	controller.stop()

	var created: Dictionary = scene.get_node("Instruments").create_instrument("piano")
	check(not created.has("error"), "create a third canopy instrument")
	if created.has("error"):
		return
	var piano: Node3D = created.instrument
	piano.move_receiver(Vector3(65.0, 12.0, 60.0))
	var volume: MeshInstance3D = clouds.objects[index].get_node("Volume")
	var old_size: Vector3 = volume.mesh.size
	scene.ensemble_preview_active = true
	check(controller.set_route(id, [0], [0], true, 0, piano.instrument_id).is_empty(), "assign piano to the mallet's channel")
	await create_timer(0.5).timeout
	check(volume.mesh.size == old_size, "pending refit leaves preview geometry unchanged")
	scene.ensemble_preview_active = false
	await create_timer(0.5).timeout
	var size: Vector3 = volume.mesh.size
	check(size.x > old_size.x and size.z > old_size.z, "pending refit expands the canopy after preview ends")
	check(volume.material_override.get_shader_parameter("rain_canopy") == true
		and piano.launch_points().values().all(func(point):
			var local := volume.to_local(point)
			return absf(local.x) <= 0.425 * size.x and absf(local.z) <= 0.425 * size.z),
		"piano launch columns are inside the canopy's filled visual footprint")
	var controls = scene.cloud_controls
	controls._select(clouds.objects.find(controller.cloud))
	var instrument_position := piano.global_position
	var compact_position: Vector3 = clouds.objects[index].global_position
	var compact_size: Vector3 = volume.mesh.size
	controls.canopy_profile.select(1)
	controls.canopy_profile.item_selected.emit(1)
	var natural_position: Vector3 = clouds.objects[index].global_position
	check(controller.natural_canopy and natural_position.y > compact_position.y and volume.mesh.size.y > compact_size.y
		and volume.mesh.size.x > compact_size.x and volume.mesh.size.z > compact_size.z, "Conductor tab grows a natural canopy around the fitted core")
	controls.canopy_height.value = 12.0
	check(clouds.objects[index].global_position.is_equal_approx(natural_position + Vector3.UP * 12.0)
		and piano.global_position == instrument_position, "height edit lifts the canopy without moving instruments")
	controls.canopy_height.value = -5.0
	check(clouds.objects[index].global_position.is_equal_approx(natural_position - Vector3.UP * 5.0), "height edit lowers the canopy")
	controls.canopy_profile.select(0)
	controls.canopy_profile.item_selected.emit(0)
	check(not controller.natural_canopy and volume.mesh.size.is_equal_approx(compact_size), "switching back restores the compact shape")
	controls.canopy_profile.select(1)
	controls.canopy_profile.item_selected.emit(1)
	check(controls.conductor_gain_inputs.size() == 3, "the conductor shows a single mix trim per assigned instrument")
	controls.conductor_master_gain.value = -3.0
	controls.conductor_gain_inputs[kit.instrument_id].value = 6.0
	var saved: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	var saved_conductor: Dictionary = saved.clouds[controls.selected].conductor
	check(saved_conductor.master_gain_db == -3.0 and saved_conductor.instrument_gains_db[kit.instrument_id] == 6.0
		and controller.impact_gain_db(piano.instrument_id) == -3.0, "the master and kit trim save separately and do not boost piano")
	var invalid := saved_conductor.duplicate(true)
	invalid.instrument_gains_db[kit.instrument_id] = INF
	check(not controller.validate_settings(invalid).is_empty(), "non-finite instrument gains are rejected")
	check(scene.SettingsFile.new()._validate(saved, scene).is_empty() and saved.clouds[index].natural_canopy
		and saved.clouds[controls.selected].conductor.canopy_height_offset == -5.0, "scene saves the profile and signed height")
	clouds.apply_rain({"enabled": true, "intensity": 100.0, "clock": 0.0})
	var kit_levels: Array[Vector2] = []
	var observe_kit := func(_note: int, _speed: float):
		var voice: AudioStreamPlayer3D = kit.voices[posmod(kit.next_voice - 1, kit.voices.size())]
		kit_levels.append(Vector2(voice.volume_db, voice.max_db))
		if kit_levels.size() == 1:
			var start: Vector2 = kit_levels[0]
			controls.conductor_master_gain.value = -5.0
			check(is_equal_approx(voice.volume_db, start.x - 2.0), "the master changes a ringing strike immediately")
			controls.conductor_gain_inputs[kit.instrument_id].value = 11.0
			check(is_equal_approx(voice.volume_db, start.x + 3.0) and is_equal_approx(voice.max_db, start.y + 3.0),
				"the instrument trim changes the same ringing strike without restarting it")
			check(controller.impact_gain_db(piano.instrument_id) == -5.0, "the live kit trim does not change the piano mix")
	kit.impact_played.connect(observe_kit)
	error = controller.play()
	check(error.is_empty(), "start multicast canopy: " + error)
	if not error.is_empty():
		return
	check(controls.conductor_master_gain.editable and controls.conductor_gain_inputs[kit.instrument_id].editable,
		"master and instrument controls remain editable during playback")
	check(not controller.set_canopy_appearance(false, 0.0).is_empty(), "geometry cannot change in the middle of playback")
	var natural_size: Vector3 = volume.mesh.size
	for score in controller.members:
		for drop in score.trajectory_plan.paths.values():
			var local: Vector3 = volume.to_local(drop.position) / natural_size * 2.0
			check(Vector2(drop.position.x, drop.position.z) == Vector2(drop.target.x, drop.target.z)
				and drop.velocity == Vector3.ZERO and maxf(absf(local.x), absf(local.z)) <= 0.29 and is_equal_approx(local.y, -0.24),
				"all natural-canopy hail drops vertically from the dense lobe, not the rain skirt")
	var rain: MultiMeshInstance3D = clouds.objects[index].get_node("Rain")
	check(rain.material_override.get_shader_parameter("cloud_size") == natural_size
		and rain.material_override.get_shader_parameter("natural_canopy") == true, "natural rain samples the expanded visual cloud")
	var mallet_score: Node = controller.members[0]
	var piano_score: Node = controller.members[2]
	deadline = Time.get_ticks_msec() + 20000
	while controller.active and (mallet_score.played < 4 or piano_score.played < 4) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(mallet_score.played >= 4 and piano_score.played >= 4 and mallet_score.wrong_notes == 0 and piano_score.wrong_notes == 0,
		"same MIDI channel produces correct physical impacts on both the mallet and piano across loops")
	controller.stop()
	kit.impact_played.disconnect(observe_kit)
	var kick: Dictionary = controller.source_notes.filter(func(event): return event.note == 36)[0]
	var untrimmed_gain := -12.0 + linear_to_db(float(kick.velocity) / 127.0)
	check(not kit_levels.is_empty() and is_equal_approx(kit_levels[0].x, untrimmed_gain + 3.0)
		and is_equal_approx(kit_levels[0].y, 6.0), "an actual kit impact adds the master and trim without changing note velocity")
	check(kit_levels.size() > 1 and is_equal_approx(kit_levels[1].x, untrimmed_gain + 6.0)
		and is_equal_approx(kit_levels[1].y, 9.0), "later strikes use the updated mix")
	var updated: Dictionary = controller.settings_snapshot()
	check(updated.master_gain_db == -5.0 and updated.instrument_gains_db[kit.instrument_id] == 11.0,
		"live changes remain in the saved mix after playback")
	check(kit.play_impact_event({"stream": kit.samples[36]}, kit.global_position, null, true, 0.0, int(kick.velocity)),
		"play an unconducted note for comparison")
	var standalone: AudioStreamPlayer3D = kit.voices[posmod(kit.next_voice - 1, kit.voices.size())]
	check(is_equal_approx(standalone.volume_db, untrimmed_gain) and is_equal_approx(standalone.max_db, 3.0),
		"unconducted notes remain unaffected by the ensemble mix")
