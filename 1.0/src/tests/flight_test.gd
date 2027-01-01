extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var island = scene.get_node("Island")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var flight = scene.auto_flight
	scene.flight_controls.get_node("Actions/Options").pressed.emit()
	await process_frame
	check(is_equal_approx(scene.flight_controls.camera_fov.value, camera.fov), "opening flight settings shows the current camera field of view")
	check(is_equal_approx(scene.flight_controls.camera_speed.value, camera._velocity), "opening flight settings shows the current manual camera speed")
	check(scene.flight_controls.camera_info.get_global_rect().end.y <= scene.flight_controls.options.get_ok_button().get_global_rect().position.y, "camera settings and diagnostics fit above the dialog close button")
	scene.flight_controls.camera_fov.value = 67.0
	check(is_equal_approx(camera.fov, 67.0), "camera field of view changes immediately from flight settings")
	scene.flight_controls.camera_speed.value = 0.7
	check(is_equal_approx(camera._velocity, 0.7), "manual camera speed changes immediately from flight settings")
	scene.flight_controls.camera_speed_reset.pressed.emit()
	check(is_equal_approx(camera._velocity, camera.default_velocity), "reset restores default manual camera speed")
	camera._velocity = 0.4
	await process_frame
	check(is_equal_approx(scene.flight_controls.camera_speed.value, 0.4), "manual camera speed control reflects mouse-wheel speed changes")
	camera.fov = 72.0
	await process_frame
	check(is_equal_approx(scene.flight_controls.camera_fov.value, 72.0) and scene.flight_controls.camera_info.text.contains("FPS:"), "camera controls refresh after an external field-of-view change and show diagnostics")
	scene.flight_controls.options.hide()
	root.content_scale_factor = 1.4
	scene.flight_controls.get_node("Actions/Options").pressed.emit()
	await process_frame
	check(scene.flight_controls.camera_info.get_global_rect().end.y <= scene.flight_controls.options.get_ok_button().get_global_rect().position.y, "camera settings fit at maximum UI scale")
	scene.flight_controls.options.hide()
	root.content_scale_factor = 1.0
	var water: Node3D = scene.ocean.get_node("Water")
	island.visible = true
	camera.global_position = island.global_position + Vector3(0, 60, -85)
	camera.look_at(island.global_position + Vector3(0, 10, 0), Vector3.UP)
	var initial := camera.global_transform
	var FlightPath = load("res://flight_path.gd")
	for seed in [42, 789]:
		island.width_scale = 1.5 if seed == 789 else 1.0
		island.length_scale = 0.6 if seed == 789 else 1.0
		island.coastline = 2.0 if seed == 789 else 1.0
		island.roughness = 2.0 if seed == 789 else 1.0
		island.fine_detail = 2.0 if seed == 789 else 0.0
		island.generate(seed, 55.0, 38.0)
		var image: Image = island.height_texture.get_image()
		for preset in FlightPath.PRESETS:
			var path = FlightPath.new()
			var error: String = path.build(island, water.global_position.y, initial, preset, 60.0, 1.0, 3.0)
			check(error.is_empty(), "%s path builds: %s" % [preset, error])
			if not error.is_empty():
				continue
			check(path.pose_at(0.0).basis.get_rotation_quaternion().is_equal_approx(initial.basis.get_rotation_quaternion()), "%s preserves starting view" % preset)
			var safe := true
			var continuous := true
			var previous: Vector3 = path.pose_at(0.0).origin
			for i in range(1, 1025):
				var point: Vector3 = path.pose_at(60.0 * i / 1024.0).origin
				var ground: float = path._ground_world(image, island, point)
				if point.y < maxf(water.global_position.y, ground) + 2.99:
					safe = false
				if point.distance_to(previous) > 10.0:
					continuous = false
				previous = point
			check(safe, "%s sampled path clears terrain and sea, seed %d" % [preset, seed])
			check(continuous, "%s path moves continuously, seed %d" % [preset, seed])
			var smooth = FlightPath.new()
			error = smooth.build(island, water.global_position.y, initial, preset, 60.0, 1.0, 3.0, true)
			check(error.is_empty(), "%s smooth dome builds: %s" % [preset, error])
			if not error.is_empty():
				continue
			var smooth_safe := true
			var smooth_motion := true
			var outside_dome := true
			var previous_pose: Transform3D = smooth.pose_at(0.0)
			var previous_delta := Vector3.ZERO
			for i in range(1, 1025):
				var progress := float(i) / 1024.0
				var pose: Transform3D = smooth.pose_at(progress * 60.0)
				var ground: float = smooth._ground_world(image, island, pose.origin)
				if pose.origin.y < maxf(water.global_position.y, ground) + 2.99:
					smooth_safe = false
				var delta: Vector3 = pose.origin - previous_pose.origin
				if i > 1 and (delta - previous_delta).length() > 0.2:
					smooth_motion = false
				if previous_pose.basis.get_rotation_quaternion().angle_to(pose.basis.get_rotation_quaternion()) > 0.12:
					smooth_motion = false
				if progress >= smooth.dome_entry:
					var relative: Vector3 = (pose.origin - smooth.dome_center) / smooth.dome_radii
					if relative.length() < 0.999:
						outside_dome = false
				previous_pose = pose
				previous_delta = delta
			check(smooth_safe, "%s dome path clears terrain and sea, seed %d" % [preset, seed])
			check(smooth_motion, "%s dome path and view move smoothly, seed %d" % [preset, seed])
			check(outside_dome, "%s path stays outside its dome after entry, seed %d" % [preset, seed])
			if preset == "orbit":
				var first: Vector3 = smooth.pose_at(30.0).origin
				var second: Vector3 = smooth.pose_at(45.0).origin
				check(absf(first.y - second.y) < 0.001, "dome orbit keeps a steady height instead of following terrain")
				var a: Vector3 = (first - smooth.dome_center) / smooth.dome_radii
				var b: Vector3 = (second - smooth.dome_center) / smooth.dome_radii
				check(absf(Vector2(a.x, a.z).length() - Vector2(b.x, b.z).length()) < 0.0001, "dome orbit keeps a steady elliptical radius")
				var encloses_terrain := true
				for z in range(0, image.get_height(), 4):
					for x in range(0, image.get_width(), 4):
						var height: float = image.get_pixel(x, z).r
						if height < water.global_position.y - island.global_position.y:
							continue
						var local := Vector3(
							lerpf(-island.terrain_extent.x, island.terrain_extent.x, float(x) / (image.get_width() - 1)),
							height + 3.0,
							lerpf(-island.terrain_extent.y, island.terrain_extent.y, float(z) / (image.get_height() - 1))
						)
						var relative: Vector3 = (island.to_global(local) - smooth.dome_center) / smooth.dome_radii
						if relative.length() > 1.0:
							encloses_terrain = false
				check(encloses_terrain, "dome encloses sampled land with clearance, seed %d" % seed)

	var high_start := initial
	high_start.origin = island.global_position + Vector3(0, island.mesh.get_aabb().end.y + 6.0, 0)
	var overhead = FlightPath.new()
	check(overhead.build(island, water.global_position.y, high_start, "orbit", 60, 1, 3, true).is_empty(), "dome supports a start directly above the island")
	check(overhead.dome_entry > 0.0, "inside-dome start rises to the boundary")
	var last_rotation: Quaternion = overhead.pose_at(0.0).basis.get_rotation_quaternion()
	var smooth_overhead := true
	for i in range(1, 1025):
		var rotation: Quaternion = overhead.pose_at(60.0 * i / 1024.0).basis.get_rotation_quaternion()
		if last_rotation.angle_to(rotation) > 0.12:
			smooth_overhead = false
		last_rotation = rotation
	check(smooth_overhead, "view does not roll abruptly when departing directly overhead")

	var controls = scene.flight_controls
	var control_rect: Rect2 = controls.get_global_rect()
	check(control_rect.end.y <= root.get_visible_rect().size.y, "flight controls are visible in the preview: %s vs %s" % [control_rect, root.get_visible_rect()])
	var island_rect: Rect2 = scene.island_controls.get_global_rect()
	check(island_rect.end.y <= root.get_visible_rect().size.y, "island controls remain visible: %s vs %s" % [island_rect, root.get_visible_rect()])
	var settings = scene.SettingsFile.new()
	controls.preset.select(2)
	controls.duration.value = 80
	controls.speed.value = 1.5
	controls.clearance.value = 5
	controls.smooth_dome.button_pressed = true
	var snapshot: Dictionary = settings._snapshot(scene)
	check(settings._validate(snapshot, scene).is_empty(), "flight settings validate")
	check(snapshot.flight.smooth_dome, "smooth dome choice is saved")
	var invalid: Dictionary = snapshot.duplicate(true)
	invalid.flight.speed = 1.1
	check(not settings._validate(invalid, scene).is_empty(), "invalid flight increments are rejected")
	invalid = snapshot.duplicate(true)
	invalid.flight.smooth_dome = "yes"
	check(not settings._validate(invalid, scene).is_empty(), "invalid dome mode is rejected")
	var legacy: Dictionary = snapshot.duplicate(true)
	legacy.erase("flight")
	check(settings._validate(legacy, scene).is_empty(), "old settings remain valid")
	legacy = snapshot.duplicate(true)
	legacy.flight.erase("smooth_dome")
	check(settings._validate(legacy, scene).is_empty(), "older flight settings remain valid")
	settings._apply(scene, legacy, {}, {})
	check(not controls.smooth_dome.button_pressed, "older flight settings restore terrain-following mode")
	controls.duration.value = 60
	controls.smooth_dome.button_pressed = false
	settings._apply(scene, snapshot, {}, {})
	check(controls.duration.value == 80 and controls.smooth_dome.button_pressed and not flight.active, "settings restore configuration without starting flight")

	var previous_processing := camera.is_processing()
	var previous_input := camera.is_processing_input()
	controls.start_button.pressed.emit()
	check(flight.active and flight.path.smooth_dome and not camera.is_processing() and not camera.is_processing_input(), "flight starts in dome mode and takes camera control")
	await create_timer(0.15).timeout
	scene._toggle_preview_pause()
	var paused_pose: Transform3D = flight.pose_at_usec(flight.paused_usec)
	await create_timer(0.2).timeout
	check(camera.global_transform.origin.distance_to(paused_pose.origin) < 1.0, "flight remains paused")
	scene._toggle_preview_pause()
	check(flight.pose_at_usec(Time.get_ticks_usec()).origin.distance_to(paused_pose.origin) < 1.0, "resume excludes paused time")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_W
	flight._unhandled_input(key)
	check(not flight.active and camera.is_processing() == previous_processing and camera.is_processing_input() == previous_input, "manual input restores camera processing")
	controls.start_button.pressed.emit()
	island.visible = false
	check(not flight.active, "hiding island stops flight")
	check(not flight.start("orbit", 60, 1, 3).is_empty(), "hidden island cannot start flight")
	island.visible = true
	check(flight.start("orbit", 60, 1, 3).is_empty(), "flight restarts")
	island.generate(1, 55.0, 38.0)
	check(not flight.active, "regenerating island stops flight")

	var capture = scene.take_capture
	var token := "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var held_path := ProjectSettings.globalize_path("user://flight-held-" + token + ".json")
	scene.general_settings.values.pause_capture = false
	check(capture.start(held_path, scene).is_empty(), "start a take that continues while paused")
	check(flight.start("orbit", 30, 1, 3).is_empty(), "start flight for the continuing take")
	await create_timer(0.15).timeout
	scene._toggle_preview_pause()
	var held_position: Vector3 = camera.global_position
	await create_timer(0.25).timeout
	var held_sample: Dictionary = capture.samples.back()
	check(Vector3(held_sample.position[0], held_sample.position[1], held_sample.position[2]).distance_to(held_position) < 0.1, "continuing take records the held flight position during pause")
	scene._toggle_preview_pause()
	flight.stop()
	capture.stop()
	var held_take = load("res://take_file.gd").new()
	check(held_take.load_take(held_path, scene).is_empty(), "continuing take remains valid")
	if not held_take.audio_path.is_empty():
		DirAccess.remove_absolute(held_take.audio_path)
	DirAccess.remove_absolute(held_path)
	scene.general_settings.values.pause_capture = true
	var stopped_path := ProjectSettings.globalize_path("user://flight-stopped-" + token + ".json")
	check(capture.start(stopped_path, scene).is_empty(), "start a take for stop-while-paused test")
	await create_timer(0.2).timeout
	scene._toggle_preview_pause()
	check(capture.paused, "take capture pauses")
	capture.stop()
	check(scene.preview_paused and FileAccess.file_exists(stopped_path), "a take can be saved while paused")
	scene._toggle_preview_pause()
	var stopped_take = load("res://take_file.gd").new()
	check(stopped_take.load_take(stopped_path, scene).is_empty(), "take stopped while paused remains valid")
	if not stopped_take.audio_path.is_empty():
		DirAccess.remove_absolute(stopped_take.audio_path)
	DirAccess.remove_absolute(stopped_path)
	var take_path := ProjectSettings.globalize_path("user://flight-test-" + token + ".json")
	check(capture.start(take_path, scene).is_empty(), "take starts")
	capture.set_process(false)
	check(flight.start("beach", 10, 1, 3, true).is_empty(), "smooth dome flight starts during take")
	flight.set_process(false)
	var gap_until := Time.get_ticks_usec() + 400000
	while Time.get_ticks_usec() < gap_until:
		await process_frame
	capture._capture_until(Time.get_ticks_usec())
	var end_flight_time: float = capture.samples.back().time
	var expected_time: float = float(flight.started_usec - capture.start_usec) / 1000000.0 + 0.2
	var expected: Transform3D = flight.pose_at_usec(flight.started_usec + 200000)
	flight.stop()
	var flight_samples: Array = capture.samples.duplicate(true)
	camera.global_position += Vector3(4, 0, 0)
	await create_timer(0.15).timeout
	capture._capture_until(Time.get_ticks_usec())
	capture.stop()
	capture.set_process(true)
	flight.set_process(true)
	check(flight_samples.size() >= 20, "low-preview-rate flight synthesizes 60 Hz samples")
	check(FileAccess.file_exists(take_path), "flight take saved")
	var take = load("res://take_file.gd").new()
	var load_error: String = take.load_take(take_path, scene)
	check(load_error.is_empty(), "flight take loads: " + load_error)
	if load_error.is_empty():
		take.apply_at(expected_time, scene)
		check(camera.global_position.distance_to(expected.origin) < 0.1, "offline interpolation follows the flight path")
		take.apply_at(float(take.data.duration), scene)
		check(camera.global_position.x > float(flight_samples.back().position[0]) + 3.0, "manual motion after flight is retained")
		check(end_flight_time > 0.3, "test covers a preview gap")
		var output_path := take_path.get_basename() + ".mp4"
		var export_status := [""]
		scene.offline_export.status_changed.connect(func(message): export_status[0] = message)
		var export_error: String = scene.offline_export.start(take_path, output_path, 854, 480, 24, scene)
		check(export_error.is_empty(), "flight take export starts: " + export_error)
		if export_error.is_empty():
			var deadline := Time.get_ticks_msec() + 180000
			while scene.offline_export.active and Time.get_ticks_msec() < deadline:
				await process_frame
			if scene.offline_export.active:
				scene.offline_export.cancel()
				check(false, "flight take export timed out")
			else:
				check(export_status[0].begins_with("Saved ") and FileAccess.file_exists(output_path), "flight take renders to MP4: " + export_status[0])
		if FileAccess.file_exists(output_path):
			DirAccess.remove_absolute(output_path)
		DirAccess.remove_absolute(take.audio_path)
	DirAccess.remove_absolute(take_path)
	scene.queue_free()
	await process_frame
	print("Flight tests: %d failure(s)" % failures)
	quit(1 if failures else 0)
