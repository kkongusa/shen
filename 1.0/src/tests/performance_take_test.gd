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
	scene.island_controls.enabled.button_pressed = false
	scene.ambient_volume_slider.value = 0.0
	var water = scene.ocean.get_node("Water")
	water.map_size = 128
	water.get_node("WaterSprayEmitter").visible = false
	var manager = scene.get_node("Instruments")
	var hail = scene.get_node("Hail")
	var appearance := {"color": [0.2, 0.8, 1.0], "brightness": 2.0, "size": 3.0, "comet": true}
	check(hail.apply_appearance(appearance).is_empty(), "configure visible hail before the actual MIDI performance")
	var actual_hits: Array = []
	hail.collided.connect(func(body, receiver, note):
		actual_hits.append({"hail": body.get_meta("launch_id"), "receiver": receiver.instrument_id, "note": note, "position": body.global_position})
	)
	var clouds = scene.get_node("Clouds")
	var mallet = manager.get_instrument("xylophone")
	check(mallet.set_enabled(true).is_empty(), "enable mallet")
	mallet.global_position = Vector3(0, 6, 0)
	mallet.global_rotation = Vector3(0, deg_to_rad(-37.0), 0)
	mallet.quiet_tail_override = true
	mallet.quiet_threshold_db = -55.0
	mallet.quiet_hold_seconds = 0.2
	var index: int = clouds.create_cloud()
	var score = clouds.emitters[index]
	var no_comets := appearance.duplicate()
	no_comets.erase("comet")
	check(hail.apply_appearance(no_comets).is_empty(), "comet visuals can be disabled")
	var probe: RigidBody3D = hail.spawn(Vector3(0, 40, 0), Vector3.ZERO, 100, score)
	hail.start_comet(probe, 1.0, Vector3.UP)
	check(hail.comets.is_empty(), "comets are absent when disabled")
	check(hail.apply_appearance(appearance).is_empty(), "enable comets")
	hail.start_comet(probe, 0.0, Vector3.UP)
	hail.start_comet(probe, -1.0, Vector3.UP)
	check(hail.comets.is_empty(), "zero or missing key duration has no visual tail")
	hail.start_comet(probe, 0.5, Vector3.UP)
	var other: RigidBody3D = hail.spawn(Vector3(1, 40, 0), Vector3.ZERO, 100, score)
	hail.start_comet(other, 1.0, Vector3.UP)
	check(hail.comets.size() == 2 and is_equal_approx(hail.comets[other.get_meta("launch_id")].visual.global_basis.y.length(), 2.0)
		and is_equal_approx(hail.comets[probe.get_meta("launch_id")].visual.global_basis.y.length(), 1.0), "overlapping notes have independent proportional visual tails")
	hail.release(probe)
	check(hail.comets.size() == 1, "an expired hailstone removes its unstruck tail")
	var reused: RigidBody3D = hail.spawn(Vector3(2, 40, 0), Vector3.ZERO, 100, score)
	hail.start_comet(reused, 0.25, Vector3.UP)
	check(reused == probe and hail.comets.size() == 2, "reusing a hailstone gives it a new comet identity")
	var hit_id: String = other.get_meta("launch_id")
	hail.comets[hit_id].hit = true
	hail.comets[hit_id].stone = null
	hail.clear_emitter(score, false)
	check(hail.comets.size() == 1 and hail.comets.has(hit_id) and hail.bodies.is_empty(), "custom-silence cleanup preserves an impacted tail while removing remaining hail")
	score.stop()
	check(hail.comets.is_empty() and hail.bodies.is_empty(), "stopping clears this emitter's comet visuals and hail")
	check(score.set_target(mallet.instrument_id).is_empty() and score.place_above_target().is_empty(), "calibrate live cloud")
	score.source_notes = [{"time": 0.2, "note": 60, "velocity": 120, "channel": 0, "key_duration": 86401.0}]
	score.duration = 1.0
	score._filter_notes()
	check(score.play().contains("comet note lengths"), "unsupported comet lengths fail before launching")
	score.source_notes = [{"time": 0.2, "note": 60, "velocity": 120, "channel": 0, "key_duration": 1.5, "duration": 2.0}]
	score.duration = 2.2
	score._filter_notes()
	scene.cloud_controls._select(index)
	var target: Vector3 = mallet.bars[39].global_position
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_position = target + Vector3(0, 5, 11)
	camera.look_at(target + Vector3.UP)
	check(scene.ripples.set_enabled(true).is_empty(), "enable existing water ripples")
	scene.ripples.auto_drop = false
	check(scene.ripples.hail_impact(Vector2(50, 50), 0.4, 1.0).is_empty(), "start ripple before capture")
	await ticks(8)
	scene.ripples.drop()
	check(score.play().is_empty(), "start performance before capture")
	var deadline := Time.get_ticks_msec() + 5000
	while hail.bodies.is_empty() and Time.get_ticks_msec() < deadline:
		await ticks(1)
	check(not hail.bodies.is_empty(), "MIDI launches real airborne hail")
	if hail.bodies.is_empty():
		quit(1)
		return
	var stone: RigidBody3D = hail.bodies[0]
	check(hail.comets.size() == 1 and is_equal_approx(hail.comet_snapshot()[0][7], 3.0), "the tail length reflects key duration, not pedal-adjusted duration")
	score.set_paused(true)
	var paused_tail: Array = hail.comet_snapshot().duplicate(true)
	await ticks(3)
	check(hail.comet_snapshot() == paused_tail, "pausing the MIDI cloud freezes the airborne comet")
	score.set_paused(false)
	var original_position := stone.global_position
	var original_velocity := stone.linear_velocity
	var steps: int = scene.ripples.simulation.steps
	var falling: bool = scene.ripples.falling
	var prefix := ProjectSettings.globalize_path("user://performance-take-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var path := prefix + ".json"
	var capture = scene.take_capture
	scene.get_node("WaterReceiver").set_volume(0.32)
	scene._toggle_preview_pause()
	check(not capture.start(path, scene).is_empty() and not capture.active and not FileAccess.file_exists(path), "paused preview rejects capture before creating files")
	scene._toggle_preview_pause()
	var error: String = capture.start(path, scene)
	check(error.is_empty() and capture.active, "capture starts during active MIDI and airborne hail: " + error)
	if not capture.active:
		quit(1)
		return
	check(stone.global_position == original_position and stone.linear_velocity == original_velocity and score.active, "capture does not reset or redirect the performance")
	check(scene.ripples.simulation.steps == steps and scene.ripples.falling == falling, "capture preserves existing water waves and a falling ripple demo ball")
	check(not scene.xylophone_controls.drop_button.disabled and not scene.cloud_controls.midi_stop.disabled, "manual hail and cloud transport remain available")
	check(not scene.xylophone_controls.enabled.disabled and not scene.cloud_controls.create_button.disabled, "live instrument and cloud editing stay available")
	await ticks(8)
	var result: Dictionary = manager.create_instrument("drum")
	mallet.quiet_threshold_db = -48.0
	mallet.quiet_hold_seconds = 0.35
	check(not result.has("error"), "create another instrument during capture")
	var drum = result.instrument
	var drum_id: String = drum.instrument_id
	drum.global_position = Vector3(50, 6, 0)
	var drop_error: String = drum.drop()
	check(drop_error.is_empty(), "manually play a drum during capture: " + drop_error)
	deadline = Time.get_ticks_msec() + 5000
	while not actual_hits.any(func(hit): return hit.receiver == mallet.instrument_id) and Time.get_ticks_msec() < deadline:
		await ticks(1)
	await ticks(12)
	check(hail.comets.size() == 1 and hail.comets.values()[0].hit
		and float(hail.comet_snapshot()[0][7]) < 3.0, "the tail stays at the actual impact and retracts after the hailstone is recycled")
	score.set_paused(true)
	paused_tail = hail.comet_snapshot().duplicate(true)
	await ticks(3)
	check(hail.comet_snapshot() == paused_tail, "pausing also freezes a retracting tail")
	score.set_paused(false)
	await ticks(70)
	check(mallet.next_voice > 0 and drum.next_voice > 0, "both live receivers produce impact audio while capturing")
	mallet.global_position.x += 2.0
	var moved_position: Vector3 = mallet.global_position
	var extra_cloud: int = clouds.create_cloud()
	clouds.move_cloud(extra_cloud, Vector3(70, 20, 0))
	await ticks(3)
	check(manager.remove_instrument(drum_id).is_empty(), "delete a receiver during capture")
	clouds.delete_cloud(extra_cloud)
	var water_drops: Array[Vector3] = [Vector3(70, 2, 0)]
	check(hail.drop(water_drops).is_empty(), "hail may hit water during capture")
	await ticks(45)
	capture.stop()
	var take = preload("res://take_file.gd").new()
	error = take.load_take(path, scene)
	check(error.is_empty(), "captured live performance loads: " + error)
	if not error.is_empty():
		quit(1)
		return
	check(take.data.performance[0].hail.size() == 1, "take begins with the already-airborne stone")
	check(take.data.performance[0].get("comets", []).size() == 1, "the take captures an airborne comet")
	check(is_equal_approx(take.data.settings.playback.hail_water_volume, 0.32), "take records the global splash volume")
	check(take.data.settings.hail_appearance == appearance, "take captures the exact hail color, brightness and visual size")
	check(take.data.version == 4 and take.data.impact_events.size() == actual_hits.size() and actual_hits.size() >= 3, "current takes record every actual contact, including drum and water impacts")
	for index_hit in mini(actual_hits.size(), take.data.impact_events.size()):
		var actual: Dictionary = actual_hits[index_hit]
		var event: Dictionary = take.data.impact_events[index_hit]
		var event_position := Vector3(event.position[0], event.position[1], event.position[2])
		check(event.hail == actual.hail and event.note == actual.note and event.receiver == ("water" if actual.receiver.is_empty() else actual.receiver) and event_position.is_equal_approx(actual.position), "impact events retain the actual launch identity, receiver, note and contact position")
	check(take.data.initial_ripples.enabled and not take.data.initial_ripples.simulation.tiles.is_empty(), "take includes the existing numerical ripple field")
	var flash_time := -1.0
	var moved_time := -1.0
	var added_time := -1.0
	var removed_time := -1.0
	var tail_time := -1.0
	var tail_end := -1.0
	for frame in take.data.performance:
		if not frame.get("comets", []).is_empty() and frame.hail.is_empty():
			tail_time = float(frame.time)
		if tail_time >= 0.0 and frame.get("comets", []).is_empty():
			tail_end = float(frame.time)
		if frame.flashes.has(mallet.instrument_id):
			flash_time = float(frame.time)
		if frame.has("instruments"):
			var has_drum := false
			for item in frame.instruments:
				if item.id == drum_id:
					has_drum = true
					added_time = float(frame.time)
				if item.id == mallet.instrument_id and is_equal_approx(float(item.position[0]), moved_position.x):
					moved_time = float(frame.time)
			if not has_drum and added_time >= 0:
				removed_time = float(frame.time)
	check(flash_time >= 0 and moved_time >= 0 and added_time >= 0 and removed_time > added_time, "take records actual impact flashes, movement, creation and deletion")
	check(tail_time >= 0.0 and tail_end > tail_time, "the take records the post-impact tail until it disappears")
	var audio := FileAccess.get_file_as_bytes(take.audio_path)
	var peak := 0.0
	for offset in range(44, audio.size(), 4):
		peak = maxf(peak, absf(audio.decode_float(offset)))
	check(peak > 0.0001, "take WAV contains actual instrument collision audio with ambient audio muted")
	var replay = load("res://waves1.tscn").instantiate()
	replay.use_preferences = false
	root.add_child(replay)
	await process_frame
	var settings: Dictionary = take.data.settings.duplicate(true)
	for cloud in settings.clouds:
		cloud.erase("midi")
	check(preload("res://settings_file.gd").new()._apply(replay, settings, {}, {}).is_empty(), "restore independent replay scene")
	check(is_equal_approx(replay.get_node("WaterReceiver").volume, 0.32), "take settings restore splash volume for offline rendering")
	var replay_take = preload("res://take_file.gd").new()
	check(replay_take.load_take(path, replay).is_empty(), "load take for independent replay")
	check(replay_take.apply_at(0.0, replay).is_empty(), "replay initial state")
	check(replay.get_node("Clouds").objects[0].global_basis.is_equal_approx(score.cloud.global_basis), "take replay restores the rotated performance cloud")
	var replay_mallet = replay.get_node("Instruments").get_instrument(mallet.instrument_id)
	check(replay_mallet.quiet_tail_override and replay_mallet.quiet_threshold_db == -55.0 and is_equal_approx(replay_mallet.quiet_hold_seconds, 0.2), "replay restores the initial per-instance tail override")
	check(replay.get_node("Hail").bodies.size() == 1 and replay.get_node("Hail").bodies[0].global_position.is_equal_approx(original_position), "replay restores exact initial airborne position")
	var replay_hail = replay.get_node("Hail")
	check(replay_hail.appearance == appearance and replay_hail.ice_material.emission_enabled
		and is_equal_approx(replay_hail.ice_mesh.radius, replay_hail.RADIUS * 3.0), "offline hail uses the captured emissive material and visual size")
	check(replay_hail.replay_comets.size() == 1, "offline replay restores the recorded comet")
	if tail_time >= 0.0 and tail_end > tail_time:
		check(replay_take.apply_at(tail_time, replay).is_empty() and replay_hail.replay_comets.size() == 1, "seek to the retracting tail")
		check(replay_take.apply_at(tail_end, replay).is_empty() and replay_hail.replay_comets.is_empty(), "seek past the end of the tail")
		check(replay_take.apply_at(0.0, replay).is_empty() and replay_hail.replay_comets.size() == 1, "backward seeks restore the comet")
		check(replay_take.apply_at(0.0, replay).is_empty() and replay_hail.replay_comets.size() == 1, "repeated seeks do not duplicate the comet")
	var before: Vector3 = replay.get_node("Hail").bodies[0].global_position
	await ticks(3)
	check(replay.get_node("Hail").bodies[0].global_position == before, "offline hail never advances with wall-clock physics")
	if flash_time >= 0:
		check(replay_take.apply_at(flash_time, replay).is_empty(), "replay physical mallet impact")
		var receiver = replay.get_node("Instruments").get_instrument(mallet.instrument_id)
		check(receiver.materials[39].emission_energy_multiplier > 0.0 and receiver.next_voice == 0, "replay displays the real hit without retriggering duplicate audio")
	for event in take.data.impact_events:
		if event.type != "mallet":
			continue
		var instant: float = event.time
		check(replay_take.apply_at(maxf(0.0, instant - 0.0001), replay).is_empty(), "seek immediately before the recorded contact")
		var receiver = replay.get_node("Instruments").get_instrument(event.receiver)
		check(receiver.materials[event.note - 21].emission_energy_multiplier == 0.0, "an explicit contact flash does not start before its recorded event")
		check(replay_take.apply_at(instant, replay).is_empty() and receiver.materials[event.note - 21].emission_energy_multiplier > 0.8 and receiver.next_voice == 0, "the exact contact time restores the impact flash without rerunning physics or audio")
		check(replay_take.apply_at(instant, replay).is_empty() and receiver.materials[event.note - 21].emission_energy_multiplier > 0.8, "repeated contact-time seeks are idempotent")
		break
	if added_time >= 0:
		check(replay_take.apply_at(added_time, replay).is_empty() and replay.get_node("Instruments").get_instrument(drum_id) != null, "replay seeks back and restores a newly created drum")
	if removed_time >= 0:
		check(replay_take.apply_at(removed_time, replay).is_empty() and replay.get_node("Instruments").get_instrument(drum_id) == null, "replay removes the drum at the recorded time")
		check(replay.get_node("Instruments").get_instrument(mallet.instrument_id).global_position.is_equal_approx(moved_position), "replay restores independent receiver movement")
		check(replay_mallet.quiet_tail_override and replay_mallet.quiet_threshold_db == -48.0 and is_equal_approx(replay_mallet.quiet_hold_seconds, 0.35), "replay restores tail overrides edited during capture")
	var invalid: Dictionary = take.data.duplicate(true)
	replay_take.data.settings.erase("hail_appearance")
	check(replay_take.apply_at(0.0, replay).is_empty() and replay_hail.appearance == replay_hail.APPEARANCE_DEFAULTS,
		"older takes restore the original hail appearance rather than inheriting live preferences")
	invalid.settings.hail_appearance.color = "bad"
	var invalid_path := prefix + "-invalid.json"
	_write(invalid_path, invalid)
	check(not preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "malformed captured hail appearance fails explicitly")
	invalid = take.data.duplicate(true)
	invalid.performance[0].hail[0][1] = "bad"
	_write(invalid_path, invalid)
	check(not preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "malformed performance positions fail explicitly")
	invalid = take.data.duplicate(true)
	invalid.performance[0].comets[0][7] = -1.0
	_write(invalid_path, invalid)
	check(not preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "malformed comet lengths fail explicitly")
	invalid = take.data.duplicate(true)
	for frame in invalid.performance:
		frame.erase("comets")
	invalid.settings.hail_appearance.erase("comet")
	_write(invalid_path, invalid)
	check(preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "older takes without comet samples remain compatible")
	invalid = take.data.duplicate(true)
	invalid.impact_events[0].note = 999
	_write(invalid_path, invalid)
	check(not preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "invalid impact notes fail explicitly")
	invalid = take.data.duplicate(true)
	invalid.impact_events.append(invalid.impact_events.back().duplicate())
	_write(invalid_path, invalid)
	check(not preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "duplicate impact identities fail explicitly")
	invalid = take.data.duplicate(true)
	invalid.erase("impact_events")
	_write(invalid_path, invalid)
	check(not preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "v3 takes require their impact event stream")
	invalid.version = 2
	_write(invalid_path, invalid)
	check(preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "v2 sampled-performance takes remain compatible without explicit impacts")
	invalid = take.data.duplicate(true)
	invalid.initial_ripples.simulation.tiles[0].data = ""
	_write(invalid_path, invalid)
	check(not preload("res://take_file.gd").new().load_take(invalid_path, scene).is_empty(), "malformed initial ripple fields fail explicitly")
	replay.queue_free()
	await process_frame
	var exporter = scene.offline_export
	var status := [""]
	exporter.status_changed.connect(func(message): status[0] = message)
	var output := prefix + ".mp4"
	# Offline playback must not reload source MIDI or depend on the edited live scene.
	var export_data: Dictionary = take.data.duplicate(true)
	export_data.settings.clouds[0].midi.file = prefix + "-removed.mid"
	_write(path, export_data)
	for receiver in manager.objects.duplicate():
		manager.remove_instrument(receiver.instrument_id)
	error = exporter.start(path, output, 320, 180, 30, scene)
	check(error.is_empty(), "render live-instrument take: " + error)
	if error.is_empty():
		deadline = Time.get_ticks_msec() + 180000
		while exporter.active and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not exporter.active and status[0].begins_with("Saved ") and FileAccess.file_exists(output), "offline MP4 renders the captured performance after live instruments and MIDI are gone: " + status[0])
	var decoded_path := prefix + ".f32"
	var image_path := prefix + ".png"
	if FileAccess.file_exists(output):
		var ignored := []
		var code := OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-i", output, "-f", "f32le", "-ac", "2", "-ar", str(audio.decode_u32(24)), decoded_path]), ignored, true)
		check(code == 0, "offline instrument audio decodes")
		if code == 0:
			var decoded := FileAccess.get_file_as_bytes(decoded_path)
			var cross := 0.0
			var source_energy := 0.0
			var rendered_energy := 0.0
			for index_audio in mini((audio.size() - 44) / 4, decoded.size() / 4):
				var a := audio.decode_float(44 + index_audio * 4)
				var b := decoded.decode_float(index_audio * 4)
				cross += a * b
				source_energy += a * a
				rendered_energy += b * b
			check(source_energy > 0.0 and rendered_energy > 0.0 and cross / sqrt(source_energy * rendered_energy) > 0.95, "exported collision audio matches the take without replay duplication or timing shift")
		code = OS.execute("/usr/bin/flatpak-spawn", PackedStringArray(["--host", "ffmpeg", "-v", "error", "-n", "-i", output, "-frames:v", "1", image_path]), ignored, true)
		check(code == 0, "exported instrument frame decodes")
		if code == 0:
			var image := Image.load_from_file(image_path)
			var wood_pixels := 0
			for y in range(30, 180):
				for x in 320:
					var color := image.get_pixel(x, y)
					if color.r > 0.15 and color.r > color.g * 1.25 and color.g > color.b * 1.2:
						wood_pixels += 1
			check(wood_pixels > 100, "offline MP4 visibly contains the mallet bars, not just ocean and audio")
	hail.clear()
	check(scene.ripples.set_enabled(false).is_empty(), "start a second take without existing ripples")
	var water_path := prefix + "-water.json"
	check(capture.start(water_path, scene).is_empty(), "capture may start before water ripples are enabled")
	var water_locations: Array[Vector3] = [Vector3(90, 0.5, 0)]
	check(hail.drop(water_locations).is_empty(), "drop water-bound hail during capture")
	await ticks(30)
	capture.stop()
	var water_take = preload("res://take_file.gd").new()
	check(water_take.load_take(water_path, scene).is_empty(), "take with newly enabled water ripples loads")
	check(not water_take.data.initial_ripples.enabled and not water_take.data.ripple_events.is_empty() and water_take.data.ripple_events[0].kind == "splash", "first real water contact enables and records ripples mid-take")
	check(scene.ripples.set_enabled(false).is_empty(), "reset ripple preview before replay")
	check(scene.ripples.begin_replay(water_take.data.ripple_events, water_take.data.initial_ripples).is_empty(), "replay initializes a simulation for ripples enabled mid-take")
	check(scene.ripples.replay_to(water_take.data.duration).is_empty() and not scene.ripples.simulation.tiles.is_empty(), "replay applies the recorded water impact")
	scene.queue_free()
	await process_frame
	if failures == 0:
		for file in [path, take.audio_path, invalid_path, output, decoded_path, image_path, water_path, water_take.audio_path]:
			if FileAccess.file_exists(file):
				check(DirAccess.remove_absolute(file) == OK, "clean up take test output")
	else:
		print("TEST OUTPUT ", prefix)
	print("Live instrument offline takes: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)


func _write(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
