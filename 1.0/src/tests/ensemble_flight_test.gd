extends SceneTree

const EnsemblePath = preload("res://ensemble_flight_path.gd")
var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func _variable(number: int) -> PackedByteArray:
	var bytes := PackedByteArray([number & 127])
	number >>= 7
	while number > 0:
		bytes.insert(0, (number & 127) | 128)
		number >>= 7
	return bytes


func _midi(path: String, seconds: int) -> void:
	var track := PackedByteArray([0, 255, 81, 3, 7, 161, 32, 0, 144, 60, 100, 0, 153, 36, 100])
	track.append_array(_variable(960))
	track.append_array(PackedByteArray([144, 64, 100]))
	track.append_array(_variable(seconds * 960 - 960))
	track.append_array(PackedByteArray([255, 47, 0]))
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(PackedByteArray([77, 84, 104, 100, 0, 0, 0, 6, 0, 0, 0, 1, 1, 224, 77, 84, 114, 107]))
	file.store_32(0)
	file.seek(18)
	for shift in [24, 16, 8, 0]:
		file.store_8((track.size() >> shift) & 255)
	file.store_buffer(track)
	file.close()


func _run() -> void:
	var prefix := ProjectSettings.globalize_path("user://ensemble-flight-test-%d" % OS.get_process_id())
	var midi_path := prefix + ".mid"
	var short_path := prefix + "-short.mid"
	var take_path := prefix + ".json"
	_midi(midi_path, 300)
	_midi(short_path, 3)
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.island_controls.enabled.button_pressed = false
	scene.ocean.get_node("Water").map_size = 128
	var manager = scene.get_node("Instruments")
	var mallet = manager.get_instrument("xylophone")
	check(mallet.set_enabled(true).is_empty(), "enable musician")
	mallet.global_position = Vector3(-40, 8, 0)
	var created: Dictionary = manager.create_instrument("drum_kit")
	check(not created.has("error"), "create second instrument")
	if created.has("error"):
		quit(1)
		return
	created.instrument.global_position = Vector3(40, 8, 0)
	var clouds = scene.get_node("Clouds")
	var ci: int = clouds.create_cloud()
	var mi: int = clouds.create_cloud()
	var di: int = clouds.create_cloud()
	var conductor = clouds.conductors[ci]
	var melody = clouds.emitters[mi]
	var drums = clouds.emitters[di]
	check(melody.set_target(mallet.instrument_id).is_empty() and melody.fit_above_instrument().is_empty(), "fit and calibrate mallet cloud")
	check(drums.set_target(created.instrument.instrument_id).is_empty() and drums.fit_above_instrument().is_empty(), "fit and calibrate drum cloud")
	check(conductor.set_enabled(true).is_empty() and conductor.load_file(midi_path).is_empty(), "configure conductor")
	check(conductor.set_route(clouds.configurations[mi].id, [0], [], true).is_empty(), "route melody")
	check(conductor.set_route(clouds.configurations[di].id, [9], [], true).is_empty(), "route drums")
	check(conductor.set_loop(false).is_empty(), "one score pass")
	var settings := EnsemblePath.DEFAULTS.duplicate(true)
	settings.conductor_id = clouds.configurations[ci].id
	settings.midi_file = midi_path
	settings.max_speed = 120.0
	var path := EnsemblePath.new()
	var error := path.build(scene, settings, 3.0)
	check(error.is_empty(), "build multi-instrument flight: " + error)
	if not error.is_empty():
		quit(1)
		return
	print("Ensemble flight summary: ", path.summary)
	check(path.instruments.size() == 2, "cluster contains each routed instrument once")
	check(path.recommendation.is_empty(), "long score accommodates cinematic shots")
	check(absf(path.duration - 360.0) < 0.001 and absf(path.intro - 30.0) < 0.001, "120 percent adds equal ten-percent intro and outro")
	var safe := true
	var smooth := true
	var previous := path.pose_at(0.0)
	var closest := {mallet.instrument_id: INF, created.instrument.instrument_id: INF}
	for i in range(1, 4097):
		var pose := path.pose_at(path.duration * float(i) / 4096.0)
		if pose.origin.y < path._safe_height(scene, pose.origin, 3.0) - 0.2:
			safe = false
		if pose.origin.distance_to(previous.origin) / (path.duration / 4096.0) > settings.max_speed + 0.1 or previous.basis.get_rotation_quaternion().angle_to(pose.basis.get_rotation_quaternion()) / (path.duration / 4096.0) > EnsemblePath.MAX_TURN_SPEED + 0.02:
			smooth = false
		for instrument in path.instruments:
			closest[instrument.instrument_id] = minf(closest[instrument.instrument_id], pose.origin.distance_to(EnsemblePath._bounds(instrument).get_center()))
		previous = pose
	check(safe, "flight clears water and instrument/cloud geometry between samples")
	check(smooth, "flight stays within speed and turn-rate limits")
	for instrument in path.instruments:
		check(closest[instrument.instrument_id] < EnsemblePath._bounds(instrument).size.length() + 20.0, "close pass visits " + instrument.instrument_label)
	var custom := settings.duplicate(true)
	custom.start_mode = "custom"
	custom.start_position = [mallet.global_position.x, -10.0, mallet.global_position.z]
	var conflict := EnsemblePath.new()
	check(conflict.build(scene, custom, 3.0).is_empty() and conflict.recommendation.get("start_mode") == "auto", "unsafe custom endpoint recommends Auto rather than silently changing it")
	custom = settings.duplicate(true)
	var peak_speed := 0.0
	for i in range(1, path.positions.size()):
		peak_speed = maxf(peak_speed, path.positions[i].distance_to(path.positions[i - 1]) * EnsemblePath.SAMPLES / path.duration)
	custom.max_speed = maxf(1.0, peak_speed * 0.4)
	check(conflict.build(scene, custom, 3.0).is_empty() and conflict.recommendation.get("duration_percent", 0) > custom.duration_percent, "speed conflict recommends a longer duration")
	custom = settings.duplicate(true)
	custom.midi_file = short_path
	check(conflict.build(scene, custom, 3.0).is_empty() and conflict.recommendation.get("duration_percent", 0) > 1000.0,
		"short score offers a longer flight rather than an arbitrary percentage ceiling")
	custom.merge(conflict.recommendation, true)
	check(conflict.build(scene, custom, 3.0).is_empty() and conflict.recommendation.is_empty(), "short-score duration recommendation satisfies the constraints")
	var with_figurine := settings.duplicate(true)
	var decoration: Dictionary = clouds.FIGURINE_DEFAULTS.duplicate()
	decoration.asset = "buddha_conductor"
	decoration.height = 30.0
	check(clouds.set_figurine(ci, decoration).is_empty(), "decorate conductor cloud")
	var decorated := EnsemblePath.new()
	check(decorated.build(scene, with_figurine, 3.0).is_empty(), "build flight with conductor figurine")
	var decoration_safe := true
	for i in range(4097):
		var pose := decorated.pose_at(decorated.duration * float(i) / 4096.0)
		if pose.origin.y < decorated._safe_height(scene, pose.origin, 3.0) - 0.2:
			decoration_safe = false
	check(decorated.obstacles.size() == path.obstacles.size() + 1 and decoration_safe, "cinematic clearance includes the figurine above its cloud")
	check(clouds.set_figurine(ci, clouds.FIGURINE_DEFAULTS).is_empty(), "remove conductor decoration for original timing checks")
	custom = settings.duplicate(true)
	custom.start_mode = "custom"
	custom.end_mode = "custom"
	var start := path.pose_at(0.0)
	var finish := path.pose_at(path.duration)
	custom.start_position = [start.origin.x, start.origin.y, start.origin.z]
	custom.end_position = [finish.origin.x, finish.origin.y, finish.origin.z]
	custom.start_rotation = [0.0, 15.0, 0.0]
	custom.end_rotation = [0.0, -15.0, 0.0]
	check(conflict.build(scene, custom, 3.0).is_empty(), "build safe custom endpoints")
	check(conflict.pose_at(0.0).origin.distance_to(start.origin) < 0.01 and conflict.pose_at(conflict.duration).origin.distance_to(finish.origin) < 0.01, "preserve approved endpoint positions")
	check(conflict.pose_at(0.0).basis.get_rotation_quaternion().angle_to(Basis.from_euler(Vector3(0, deg_to_rad(15), 0)).get_rotation_quaternion()) < 0.001, "preserve custom starting view")
	var controls = scene.flight_controls
	controls.preset.select(5)
	controls.ensemble_settings = settings
	controls._refresh_ensemble_fields()
	controls._update_preset()
	check(not controls.duration.editable and not controls.speed.editable and controls.smooth_dome.disabled, "ensemble duration replaces island speed and duration controls")
	var snapshot: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	check(scene.SettingsFile.new()._validate(snapshot, scene).is_empty(), "ensemble settings validate")
	check(snapshot.flight.ensemble == settings, "ensemble fields persist")
	var invalid := snapshot.duplicate(true)
	invalid.flight.ensemble.duration_percent = 99
	check(not scene.SettingsFile.new()._validate(invalid, scene).is_empty(), "reject shorter-than-score flight")
	controls.ensemble_button.pressed.emit()
	controls.ensemble_settings = settings.duplicate(true)
	controls.ensemble_settings.midi_file = prefix + "-absent.mid"
	controls._refresh_ensemble_fields()
	controls.prepare_button.pressed.emit()
	check(controls.ensemble_preparing and controls.prepare_button.disabled and controls.start_button.disabled
		and controls.prepare_button.text == "Preparing flight..." and controls.ensemble_status.text.begins_with("Preparing flight:"),
		"Prepare immediately displays busy feedback and blocks duplicate preparation")
	var busy_message: String = controls.ensemble_status.text
	controls.prepare_button.pressed.emit()
	check(controls.ensemble_status.text == busy_message, "duplicate preparation preserves busy feedback")
	while controls.ensemble_preparing:
		await process_frame
	check(not controls.approval.visible and controls.ensemble_status.is_visible_in_tree()
		and controls.ensemble_status.text.begins_with("Ensemble flight:")
		and controls.ensemble_status.text == controls.status.text and not controls.prepare_button.disabled,
		"failed preparation shows its error inside the open ensemble dialog and permits retry")
	check(not controls.ensemble_status.get_global_rect().intersects(controls.prepare_button.get_parent().get_parent().get_global_rect()),
		"ensemble feedback has dedicated space outside the scrolling settings")
	controls.ensemble_settings = settings
	controls._refresh_ensemble_fields()
	await controls._start()
	check(controls.approval.visible and not scene.auto_flight.active, "preflight summary requires approval before flight or MIDI starts")
	controls.approval.hide()
	controls.ensemble_settings = settings.duplicate(true)
	controls.ensemble_settings.start_mode = "custom"
	controls.ensemble_settings.start_position = [mallet.global_position.x, -10.0, mallet.global_position.z]
	controls._refresh_ensemble_fields()
	await controls._start()
	check(controls.approval.visible and controls.approval.get_ok_button().disabled and controls.recommendation_button.visible, "conflicting endpoints block Start and offer recommendation approval")
	controls.approval.custom_action.emit("recommend")
	while controls.ensemble_preparing:
		await process_frame
	check(controls.ensemble_settings.start_mode == "auto" and not controls.approval.get_ok_button().disabled and not scene.auto_flight.active, "applying a valid recommendation still waits for Start approval")
	controls.approval.hide()
	controls.ensemble_options.hide()
	controls.ensemble_settings = settings
	controls._refresh_ensemble_fields()
	_check_ensemble_window(controls)
	var flight = scene.auto_flight
	flight.set_physics_process(false)
	check(flight.start_ensemble(path).is_empty() and not conductor.active, "start flight with delayed score cue")
	for i in 120:
		flight._physics_process(1.0 / 60.0)
	check(not conductor.active and flight.ensemble_time > 1.9, "camera flies before the scheduled score start")
	while flight.ensemble_time < path.intro - path.lead + 0.02 and flight.active:
		flight._physics_process(1.0 / 60.0)
	check(conductor.active and flight.ensemble_started, "conductor starts early enough for hail to reach the score downbeat")
	flight.stop()
	check(not conductor.active, "manual flight stop also stops the owned score")
	settings.duration_percent = 100.0
	var exact := EnsemblePath.new()
	check(exact.build(scene, settings, 3.0).is_empty() and exact.recommendation.is_empty(), "100 percent score fits")
	check(absf(exact.duration - 300.0) < 0.001 and exact.intro == 0.0 and absf(exact.preparation - exact.lead) < 0.001, "100 percent separates hail preparation from flight duration")
	check(scene.take_capture.start(take_path, scene).is_empty(), "capture ensemble flight")
	check(flight.start_ensemble(exact).is_empty(), "start ensemble during capture")
	flight.set_physics_process(true)
	var deadline := Time.get_ticks_msec() + 30000
	while flight.ensemble_time < exact.preparation + 2.0 and Time.get_ticks_msec() < deadline:
		await process_frame
		OS.delay_msec(30)
	check(flight.ensemble_time >= exact.preparation + 2.0, "capture moving flight beyond hail preparation under preview load")
	var held: float = flight.ensemble_time
	scene._toggle_preview_pause()
	await create_timer(0.15).timeout
	check(is_equal_approx(flight.ensemble_time, held), "preview pause holds simulation-time flight")
	scene._toggle_preview_pause()
	for i in 12:
		await process_frame
	scene.take_capture.stop()
	flight.stop()
	var take = preload("res://take_file.gd").new()
	error = take.load_take(take_path, scene)
	check(error.is_empty(), "load captured ensemble flight: " + error)
	if error.is_empty():
		check(take.score_camera_error().is_empty() and take.data.score_camera.samples.size() > 5, "ensemble camera is captured on score time under preview load")
		var maximum_error := 0.0
		for sample in take.data.score_camera.samples:
			var pose := exact.pose_at(maxf(0.0, float(sample.time) - float(take.data.score_camera.start) - exact.preparation))
			maximum_error = maxf(maximum_error, pose.origin.distance_to(Vector3(sample.position[0], sample.position[1], sample.position[2])))
		check(maximum_error < 0.2, "captured camera agrees with analytic ensemble flight on score time")
		if FileAccess.file_exists(take.audio_path):
			check(DirAccess.remove_absolute(take.audio_path) == OK, "remove capture audio")
		await _check_export(scene, take, midi_path, take_path, prefix, exact)
	for file in [midi_path, short_path, take_path]:
		if FileAccess.file_exists(file):
			check(DirAccess.remove_absolute(file) == OK, "remove test artifact")
	print("Ensemble flight tests: %d failure(s)" % failures)
	scene.queue_free()
	quit(1 if failures else 0)


func _check_ensemble_window(controls: Node) -> void:
	controls.ensemble_button.pressed.emit()
	check(controls.ensemble_options.visible, "ensemble settings open from flight settings")
	controls.ensemble_options.hide()


func _check_export(scene: Node, take: RefCounted, midi_path: String, take_path: String, prefix: String, path: RefCounted) -> void:
	# Trim only the fixture's trailing silence to keep this export bounded.
	_midi(midi_path, 3)
	var output := prefix + ".mp4"
	var exporter = scene.offline_export
	var messages: Array[String] = []
	exporter.status_changed.connect(func(message): messages.append(message))
	var error: String = exporter.start(take_path, output, 320, 240, 30, scene, true, true)
	check(error.is_empty(), "start deterministic ensemble camera export: " + error)
	var debug_path: String = exporter.job.get("debug_log", "")
	var watchdog_path: String = exporter.job.get("watchdog_log", "")
	if error.is_empty():
		var deadline := Time.get_ticks_msec() + 180000
		while exporter.active and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not exporter.active, "ensemble camera export finishes before timeout")
		if exporter.active:
			exporter.cancel()
			while exporter.active:
				await process_frame
		check(not messages.is_empty() and messages[-1].begins_with("Saved ") and FileAccess.file_exists(output),
			"deterministic ensemble MP4 is published: " + (messages[-1] if not messages.is_empty() else "no status"))
		var report: Dictionary = {}
		if FileAccess.file_exists(debug_path):
			for line in FileAccess.get_file_as_string(debug_path).split("\n", false):
				var entry: Variant = JSON.parse_string(line)
				if entry is Dictionary and entry.get("event") == "score_renderer_finished":
					report = entry.get("score", {})
		var frames: Array = report.get("camera", [])
		check(frames.size() > 2, "ensemble export records its moving camera")
		var maximum_error := 0.0
		for frame in frames:
			var time := minf(float(frame.time), float(take.data.score_camera.samples[-1].time))
			var expected: Transform3D = path.pose_at(maxf(0.0, time - float(take.data.score_camera.start) - path.preparation))
			maximum_error = maxf(maximum_error, expected.origin.distance_to(Vector3(frame.position[0], frame.position[1], frame.position[2])))
		check(maximum_error < 0.2, "deterministic MP4 camera follows the captured ensemble path")
		var impacts: Array = report.get("impacts", [])
		check(impacts.size() == 3, "ensemble MP4 plays all routed notes without captured WAV")
		if impacts.size() == 3:
			var first := INF
			var last := -INF
			for impact in impacts:
				first = minf(first, float(impact.actual))
				last = maxf(last, float(impact.actual))
			check(absf(last - first - 1.0) <= 2.0 / 60.0, "ensemble MP4 preserves original MIDI tempo")
	for file in [output, debug_path, watchdog_path]:
		if not file.is_empty() and FileAccess.file_exists(file):
			check(DirAccess.remove_absolute(file) == OK, "remove ensemble export artifact")
