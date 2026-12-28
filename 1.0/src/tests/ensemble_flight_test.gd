extends SceneTree

const EnsemblePath = preload("res://ensemble_flight_path.gd")
var failures := 0


class ShallowSeabed:
	extends Node3D

	var footprint: AABB
	var height: float

	func ground_at(point: Vector2) -> Vector2:
		var inside := point.x >= footprint.position.x and point.x <= footprint.end.x \
			and point.y >= footprint.position.z and point.y <= footprint.end.z
		return Vector2(height if inside else -INF, 0.0)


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
	var prefix := ProjectSettings.globalize_path("user://ensemble-flight-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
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
	if "--epic-only" in OS.get_cmdline_user_args():
		if "--canopy" in OS.get_cmdline_user_args():
			var canopy_id: String = clouds.configurations[mi].id
			conductor.set_route(canopy_id, [], [], false)
			conductor.set_route(clouds.configurations[di].id, [], [], false)
			check(conductor.set_route(canopy_id, [0, 9], [], true, 0, mallet.instrument_id).is_empty()
				and conductor.set_route(canopy_id, [0, 9], [], true, 0, created.instrument.instrument_id).is_empty(), "multicast Epic notes through one Rain Canopy")
		await _check_epic(scene, conductor, short_path, take_path, prefix)
		for file in [midi_path, short_path, take_path]:
			if FileAccess.file_exists(file):
				DirAccess.remove_absolute(file)
		print("Epic flight tests: %d failure(s)" % failures)
		scene.queue_free()
		quit(1 if failures else 0)
		return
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


func _check_epic(scene: Node, conductor: Node, midi_path: String, take_path: String, prefix: String) -> void:
	var Epic = preload("res://epic_flight_path.gd")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = Vector3(0, 40, 100)
	check(conductor.load_file(midi_path).is_empty() and conductor.set_loop(true).is_empty(), "configure the existing looping score")
	var clouds = scene.get_node("Clouds")
	var shared := "--canopy" in OS.get_cmdline_user_args()
	if shared:
		check(conductor.set_canopy_appearance(true, 4.0).is_empty(), "set natural canopy and altitude before capture")
		clouds.move_cloud(1, clouds.objects[1].position + Vector3.UP * 3.0)
	var melody: Node = clouds.emitters[1]
	var mallet: Node3D = melody.instrument
	var original_map: Dictionary = melody.launch_map.duplicate()
	var original_cloud: Transform3D = melody.cloud.global_transform
	mallet.global_position.y += 2.0
	var playing_points: Dictionary = mallet.launch_points()
	var island: Node3D = scene.get_node("Island")
	island.name = "OriginalIsland"
	var seabed := ShallowSeabed.new()
	seabed.name = "Island"
	seabed.footprint = EnsemblePath._bounds(scene.get_node("Instruments").get_instrument("xylophone"))
	seabed.height = scene.ocean.get_node("Water").global_position.y - 0.5
	scene.add_child(seabed)
	var shallow_footprint := seabed.footprint
	var shallow_height := seabed.height
	_check_epic_avoidance(scene, seabed)
	seabed.footprint = AABB(Vector3(-1000, 0, -1000), Vector3(2000, 1, 2000))
	seabed.height = scene.ocean.get_node("Water").global_position.y + 4.0
	var blocked: String = Epic.new().build_epic(scene, Epic.DEFAULT_EPIC, 3.0)
	check(blocked.contains("Island terrain") and blocked.contains("water-level opening") and melody.launch_map == original_map,
		"blocked Fly identifies the terrain and shot without changing calibration")
	var diagnostic = Epic.new()
	var diagnostic_error: String = diagnostic.build_epic(scene, Epic.DEFAULT_EPIC, 3.0, true)
	check(diagnostic_error.is_empty(), "diagnostic mode plans the blocked route: " + diagnostic_error)
	if diagnostic_error.is_empty():
		var opening: Vector3 = diagnostic.pose_at(0.0).origin
		check(is_equal_approx(opening.y, diagnostic.water_y + Epic.DEFAULT_EPIC.skim) and opening.y < seabed.height,
			"diagnostic camera stays at its planned height inside terrain instead of lifting")
		check(diagnostic.summary.contains("Diagnostic flight") and diagnostic.summary.contains("Island terrain"),
			"diagnostic status names the obstruction it allowed")
		var volume: MeshInstance3D = conductor.cloud.get_node("Volume")
		var cloud_box := volume.global_transform * volume.mesh.get_aabb()
		var target := cloud_box.get_center()
		target.y = cloud_box.end.y + 2.0
		var hero_pose: Transform3D = diagnostic.pose_at(diagnostic.times[-4])
		check((-hero_pose.basis.z).angle_to(target - hero_pose.origin) < 0.01,
			"hero shot looks two metres above the top of the conductor cloud")
	seabed.footprint = shallow_footprint
	seabed.height = shallow_height
	var path = Epic.new()
	var error: String = path.build_epic(scene, Epic.DEFAULT_EPIC, 3.0)
	check(error.is_empty(), "build a one-minute epic flight with the same shallow-water emergence allowed by the conductor: " + error)
	if error.is_empty():
		check(path._baked_blocker(scene, 3.0).is_empty(), "interpolated flight segments stay clear of terrain, cloud and instrument bounds")
	seabed.free()
	island.name = "Island"
	if not error.is_empty():
		return
	check(path.conductor == conductor and path.instruments.size() == 2 and is_equal_approx(path.duration, 60.0), "select the configured ensemble and visit both instruments")
	check(melody.launch_map == original_map, "preflight does not change live calibration")
	var obstruction: String = path._pass_blocker(scene, mallet.global_position + Vector3.UP * 30.0, mallet.global_position, 3.0)
	check(obstruction == mallet.instrument_label, "camera route diagnostics name the blocking instrument")
	var opening: Vector3 = path.pose_at(0.0).origin
	check(is_equal_approx(opening.y, path.water_y + Epic.DEFAULT_EPIC.skim), "open just above the water")
	for instrument in path.instruments:
		var box := EnsemblePath._bounds(instrument)
		var nearest := INF
		for point in path.positions:
			nearest = minf(nearest, point.distance_to(point.clamp(box.position, box.end)))
		check(nearest < Epic.DEFAULT_EPIC.standoff + 4.0, "passes close to %s (%.1f m)" % [instrument.instrument_label, nearest])
	var controls = scene.flight_controls
	controls.preset.select(6)
	controls._update_preset()
	check(controls.epic_button.visible and not controls.ensemble_button.visible, "epic flight has separate options")
	var settings: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	check(scene.SettingsFile.new()._validate(settings, scene).is_empty() and settings.flight.epic == Epic.DEFAULT_EPIC, "epic settings persist and validate")
	settings.flight.epic.hover = -1.0
	check(not scene.SettingsFile.new()._validate(settings, scene).is_empty(), "invalid epic settings are rejected")
	var flight = scene.auto_flight
	for instrument in path.instruments:
		var glow: Dictionary = instrument.glow.settings.duplicate(true)
		glow.mode = "emergence"
		check(instrument.glow.configure(glow).is_empty(), "enable triggered ensemble glow before capture")
	check(scene.take_capture.start(take_path, scene).is_empty(), "capture the epic flight")
	error = flight.start_epic(path)
	check(error.is_empty(), "start epic flight: " + error)
	if not error.is_empty():
		scene.take_capture.stop()
		return
	check(conductor.active and path.instruments.all(func(i): return i.emergence.state == "submerged"), "loop starts over fully submerged instruments")
	check(path.instruments.all(func(i): return i.glow.strength() == 0.0), "ensemble preparation keeps submerged instruments dark")
	if shared:
		check(conductor.members.size() == 2 and conductor.members[0].launch_map == playing_points
			and conductor.members.all(func(score): return score.cloud == melody.cloud), "Fly calibrates both canopy lanes and uses one visible cloud")
	else:
		check(melody.launch_map == playing_points and melody.cloud.global_transform == original_cloud, "Fly recalibrates at the moved playing height without moving the cloud")
	var impacts := {"water": 0, "instrument": 0, "closing": 0}
	var collision := func(_stone: RigidBody3D, receiver: Node3D, _note: int):
		if receiver.instrument_id.is_empty():
			impacts.water += 1
			if flight.ensemble_time > path.lower_at:
				impacts.closing += 1
		else:
			impacts.instrument += 1
	scene.get_node("Hail").collided.connect(collision)
	var deadline := Time.get_ticks_msec() + 300000
	while flight.active and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not flight.active and conductor.active and flight.ensemble_time >= 60.0, "complete the full flight without interrupting MIDI")
	check(path.instruments.all(func(i): return i.emergence.state == "submerged"), "finish with both instruments under water")
	check(path.instruments.all(func(i): return i.glow.strength() == 0.0 and i.glow.bindings.is_empty()), "ensemble lowering switches every triggered glow off")
	check(impacts.water > 0 and impacts.instrument > 0 and impacts.closing > 0, "hail hits water, then instruments, then water again")
	scene.get_node("Hail").collided.disconnect(collision)
	scene.take_capture.stop()
	flight.stop()
	conductor.stop()
	var take = preload("res://take_file.gd").new()
	error = take.load_take(take_path, scene, false)
	check(error.is_empty(), "load epic take: " + error)
	if not error.is_empty():
		return
	check(take.score_camera_error().is_empty(), "epic take is eligible for deterministic replay")
	check(take.data.settings.instruments.filter(func(i): return i.enabled).all(func(i): return i.glow.mode == "emergence"), "deterministic export receives per-instrument glow settings")
	if shared:
		check(take.data.settings.clouds[0].conductor.routes.size() == 2 and take.data.settings.clouds[1].size[0] > 80.0,
			"take retains shared routes and the fitted canopy footprint")
		check(take.data.settings.clouds[1].natural_canopy and take.data.settings.clouds[0].conductor.canopy_height_offset == 4.0,
			"deterministic export receives the natural profile and height offset")
		check(is_equal_approx(take.data.settings.clouds[1].canopy_manual_height_offset, 3.0),
			"deterministic export receives the individual manual canopy height adjustment")
	else:
		var saved_map: Dictionary = take.data.settings.clouds[1].midi.launch_map
		check(saved_map.size() == playing_points.size() and playing_points.keys().all(func(note):
			var point: Array = saved_map.get(str(note), [])
			return point.size() == 3 and Vector3(point[0], point[1], point[2]).is_equal_approx(playing_points[note])),
			"deterministic export receives the refreshed launch map even when capture began before Fly")
	var events: Array = take.data.score_emergence
	check(events.size() == 6 and events[0].emergence.state == "submerged" and events[2].emergence.state == "rising" and events[4].emergence.state == "lowering", "capture records all three instrument phases")
	if FileAccess.file_exists(take.audio_path):
		DirAccess.remove_absolute(take.audio_path)
	var output := prefix + "-epic.mp4"
	var exporter = scene.offline_export
	var messages: Array[String] = []
	exporter.status_changed.connect(func(message): messages.append(message))
	error = exporter.start(take_path, output, 320, 240, 30, scene, true, true)
	check(error.is_empty(), "start epic deterministic render: " + error)
	var debug: String = exporter.job.get("debug_log", "")
	var watchdog: String = exporter.job.get("watchdog_log", "")
	deadline = Time.get_ticks_msec() + 420000
	while exporter.active and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not exporter.active and FileAccess.file_exists(output), "export epic flight with the looping score: " + str(messages.back() if not messages.is_empty() else error))
	if exporter.active:
		exporter.cancel()
		while exporter.active:
			await process_frame
	var frames: Array = []
	if FileAccess.file_exists(debug):
		for line in FileAccess.get_file_as_string(debug).split("\n", false):
			var entry: Variant = JSON.parse_string(line)
			if entry is Dictionary and entry.get("event") == "score_renderer_finished":
				frames = entry.get("score", {}).get("camera", [])
	var illuminated := {}
	var submerged_dark := true
	for frame in frames:
		for id in frame.instruments:
			var pose: Dictionary = frame.instruments[id]
			if pose.state == "surface" and pose.get("glow", 0.0) > 0.0:
				illuminated[id] = true
			if pose.state == "submerged" and pose.get("glow", -1.0) != 0.0:
				submerged_dark = false
	check(illuminated.size() == path.instruments.size() and submerged_dark, "deterministic renderer lights surfaced instruments and extinguishes submerged ones")
	for file in [output, debug, watchdog]:
		if not file.is_empty() and FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)


func _check_epic_avoidance(scene: Node, ground: ShallowSeabed) -> void:
	var path = preload("res://epic_flight_path.gd").new()
	path.water_y = scene.ocean.get_node("Water").global_position.y
	var y: float = path.water_y + 5.0
	var start := Vector3(-50.0, y, 0.0)
	var finish := Vector3(50.0, y, 0.0)
	path.duration = 10.0
	path._shot(0.0, start, finish + Vector3.RIGHT)
	path._shot(path.duration, finish, finish + Vector3.RIGHT)
	path.obstacles.append(AABB(Vector3(-5.0, y - 3.0, -7.0), Vector3(10.0, 18.0, 14.0)))
	path.obstacle_labels.append("Piano")
	ground.footprint = AABB(Vector3(0.0, 0.0, -100.0), Vector3(10.0, 1.0, 200.0))
	ground.height = y + 8.0
	path._bake(scene, 3.0, true)
	check(path._baked_blocker(scene, 3.0).contains("Piano"), "direct diagnostic leg still intersects the piano")
	path._bake(scene, 3.0, false)
	var middle: Vector3 = path.pose_at(5.0).origin
	check(absf(middle.z) > 7.0 and middle.y < y + 15.0 and path._baked_blocker(scene, 3.0).is_empty(),
		"normal leg bends around the piano and clears the hill without climbing over the piano")
	check(path.pose_at(4.0).origin.y > y + 1.0 and middle.y >= ground.height + 2.99,
		"camera starts its climb before the hill and clears the crest")
	check(path.pose_at(0.0).origin.is_equal_approx(start) and path.pose_at(10.0).origin.is_equal_approx(finish),
		"detours preserve the original shot endpoints")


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
