extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func advance_to(swarm: Node, time: float) -> void:
	swarm.state.elapsed = time
	swarm.last_usec = Time.get_ticks_usec()
	swarm._process(0.0)


func _run() -> void:
	var prefix := ProjectSettings.globalize_path("user://swarm-midi-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	scene.ambient_volume_slider.value = 0.0
	scene.ocean.get_node("Water").map_size = 128
	scene.ocean.get_node("Water/WaterSprayEmitter").hide()
	check(scene.xylophone.set_enabled(true).is_empty(), "enable a real MIDI impact instrument")
	var clouds = scene.get_node("Clouds")
	var index: int = clouds.create_cloud()
	var score = clouds.emitters[index]
	var id: String = clouds.configurations[index].id
	check(score.load_file(ProjectSettings.globalize_path("res://demo.mid")).is_empty(), "load actual MIDI into the selected cloud")
	check(score.place_above_target().is_empty(), "calibrate the cloud to the xylophone")
	check(score.set_playback_options(false, true, 0.0, 0.0).is_empty(), "use an immediate first impact for the fixture")
	var impacts := [0]
	score.impact.connect(func(_expected, _actual, _note, _velocity): impacts[0] += 1)
	var swarm = scene.swarm
	var panel = scene.swarm_controls
	swarm.set_process(false)
	check(swarm.configure({
		"count": 64, "words": ["HI"], "home": [0.0, 10.0, 100.0],
		"center": [0.0, 40.0, 0.0], "bounds": [10.0, 10.0, 10.0],
		"speed": 100.0, "launch": 0.25, "wander": 0.25,
		"midi_cloud_id": id, "midi_trigger_distance": 20.0,
	}).is_empty(), "configure a cloud-linked swarm with a 20 m trigger")
	panel.pressed.emit()
	check(panel._selected_cloud(panel.midi_cloud) == id and is_equal_approx(panel.fields.midi_trigger_distance.value, 20.0), "native panel selects the linked cloud and threshold")
	panel.fields.midi_trigger_distance.value = 15.0
	panel.actions.apply.pressed.emit()
	check(swarm.state.midi_cloud_id.is_empty() and is_equal_approx(swarm.state.midi_trigger_distance, 15.0), "native Apply uses the new show and saves the staged threshold")
	check(swarm.configure({"midi_cloud_id": id}).is_empty(), "restore the legacy cue for compatibility coverage")
	panel.dialog.hide()
	var settings = scene.SettingsFile.new()
	var saved: Dictionary = settings._snapshot(scene)
	check(settings.export_settings(scene, prefix + ".json").is_empty(), "export linked swarm and cloud scene")
	check(swarm.configure({"midi_cloud_id": "", "midi_trigger_distance": 20.0}).is_empty(), "clear the link temporarily")
	check(settings.import_settings(scene, prefix + ".json").is_empty(), "import linked scene JSON")
	clouds = scene.get_node("Clouds")
	score = clouds.emitters[0]
	score.impact.connect(func(_expected, _actual, _note, _velocity): impacts[0] += 1)
	check(swarm.state.midi_cloud_id == id and swarm.state.midi_trigger_distance == 15.0 and clouds.configurations[0].id == id, "scene import restores the stable cloud association")
	scene.general_settings.default_buttons.main.pressed.emit()
	var defaults: Dictionary = scene.general_settings.preferences.load_preferences(scene.preferences_path)
	check(defaults.menus.scene.swarm.midi_cloud_id == id and defaults.menus.scene.clouds[0].id == id, "whole-scene defaults preserve both sides of the association")
	scene.general_settings.default_buttons.swarm.pressed.emit()
	defaults = scene.general_settings.preferences.load_preferences(scene.preferences_path)
	check(defaults.menus.swarm.midi_cloud_id == id and defaults.menus.swarm.midi_trigger_distance == 15.0, "swarm-only defaults preserve cue settings")
	scene.queue_free()
	await process_frame
	scene = load("res://waves1.tscn").instantiate()
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	clouds = scene.get_node("Clouds")
	swarm = scene.swarm
	panel = scene.swarm_controls
	swarm.set_process(false)
	score = clouds.emitters[0]
	score.impact.connect(func(_expected, _actual, _note, _velocity): impacts[0] += 1)
	check(swarm.state.midi_cloud_id == id and swarm.state.midi_trigger_distance == 15.0 and clouds.configurations[0].id == id and not swarm.state.running and not score.active, "application restart restores the cloud link without starting either transport")
	var legacy: Dictionary = saved.swarm.duplicate(true)
	legacy.erase("midi_cloud_id")
	legacy.erase("midi_trigger_distance")
	check(swarm.validate(legacy).is_empty() and swarm.apply_settings(legacy).is_empty() and swarm.state.midi_cloud_id.is_empty() and swarm.state.midi_trigger_distance == 20.0, "older swarm settings remain unlinked")
	check(swarm.apply_settings(saved.swarm).is_empty(), "restore the configured cloud cue")
	for change in [{"midi_trigger_distance": NAN}, {"midi_trigger_distance": 0.0}, {"midi_trigger_distance": 1001.0}, {"midi_cloud_id": 7}, {"midi_cloud_id": "bad\nid"}]:
		var bad: Dictionary = saved.swarm.duplicate(true)
		bad.merge(change, true)
		check(not swarm.validate(bad).is_empty(), "reject invalid cue settings: " + str(change))
	var action_results: Array = []
	score.show_action_result.connect(func(action, request_id, error): action_results.append([action, request_id, error]))
	score.request_show_action("unknown", "cloud-probe")
	check(action_results.size() == 1 and action_results[0][0] == "unknown" and action_results[0][1] == "cloud-probe" and not action_results[0][2].is_empty() and not score.active, "cloud show actions report unknown requests without starting playback")
	var swarm_results: Array = []
	swarm.show_action_result.connect(func(action, request_id, error): swarm_results.append([action, request_id, error]))
	swarm.request_show_action("unknown", "swarm-probe")
	check(swarm_results.size() == 1 and swarm_results[0][0] == "unknown" and swarm_results[0][1] == "swarm-probe" and not swarm_results[0][2].is_empty(), "swarm show actions use the same explicit result contract")
	var proximity_events := [0]
	swarm.launch_proximity_reached.connect(func(): proximity_events[0] += 1)
	check(swarm.configure({"start": "airborne"}).is_empty(), "configure a linked airborne swarm")
	swarm.request_show_action("start", "swarm-start")
	check(swarm.state.running and swarm_results.back() == ["start", "swarm-start", ""], "a swarm show action starts the show and reports success")
	var cloud_action: Callable = score.request_show_action.bind("play", scene.SwarmMidiCue.REQUEST_ID)
	check(swarm.launch_proximity_reached.is_connected(cloud_action), "coordinator directly connects the cloud show action")
	swarm.launch_proximity_reached.disconnect(cloud_action)
	advance_to(swarm, 0.0)
	check(proximity_events[0] == 1 and not score.active, "the swarm emits proximity without directly starting its linked cloud")
	swarm.launch_proximity_reached.connect(cloud_action)
	scene.status.text = "unchanged"
	check(swarm.configure({"midi_cloud_id": "", "start": "airborne"}).is_empty() and swarm.command("start").is_empty(), "start an unlinked swarm")
	advance_to(swarm, 0.0)
	advance_to(swarm, 0.1)
	check(proximity_events[0] == 2 and not score.active and scene.status.text == "unchanged" and not swarm.launch_proximity_reached.is_connected(cloud_action), "an unlinked swarm emits one reusable proximity event without a MIDI cue")
	var missed_events := [0]
	swarm.launch_proximity_missed.connect(func(): missed_events[0] += 1)
	check(swarm.configure({"start": "home", "home": [0.0, 10.0, 1000.0], "bounds": [500.0, 500.0, 500.0], "midi_trigger_distance": 1.0}).is_empty() and swarm.command("start").is_empty(), "start an unlinked swarm with a narrow proximity threshold")
	advance_to(swarm, swarm.launch_stage.duration)
	advance_to(swarm, swarm.launch_stage.duration + 0.1)
	check(missed_events[0] == 1 and proximity_events[0] == 2 and scene.status.text == "unchanged", "a missed launch emits once without an unrelated MIDI error")
	check(swarm.configure({"midi_cloud_id": id}).is_empty() and swarm.command("start").is_empty(), "start a linked swarm with a narrow proximity threshold")
	advance_to(swarm, swarm.launch_stage.duration)
	advance_to(swarm, swarm.launch_stage.duration + 0.1)
	check(missed_events[0] == 2 and not score.active and scene.status.text.contains("did not reach") and panel.message.text.contains("did not reach"), "a missed linked cue reports once to both status displays")
	check(swarm.apply_settings(saved.swarm).is_empty(), "restore the linked swarm after independent signal tests")
	swarm._prepare()
	var duration: float = swarm.launch_stage.duration
	var before := -1.0
	var within := -1.0
	var center := Vector3(0, 40, 0)
	for step in range(201):
		var time := duration * step / 200.0
		var distance: float = swarm._centroid(swarm.positions_at(time)).distance_to(center)
		if distance > 18.0:
			before = time
		elif distance < 13.0 and within < 0:
			within = time
	check(before >= 0 and within > before, "find actual launch positions outside and inside the configured 15 m radius")
	check(swarm.command("start").is_empty(), "arm the cue by starting the show")
	advance_to(swarm, before)
	check(not score.active and swarm.proximity_armed, "selected MIDI does not start outside the configured distance")
	check(swarm.command("pause").is_empty(), "hold an armed show")
	advance_to(swarm, within)
	check(not score.active and swarm.proximity_armed and proximity_events[0] == 2, "a held show emits no proximity event and cannot start MIDI")
	check(swarm.command("resume").is_empty(), "resume the held show")
	advance_to(swarm, within)
	check(score.active and not swarm.proximity_armed and proximity_events[0] == 3 and action_results.back() == ["play", scene.SwarmMidiCue.REQUEST_ID, ""], "crossing the threshold emits once and the cloud reports a successful show action")
	score.stop()
	advance_to(swarm, within + 0.01)
	check(not score.active and proximity_events[0] == 3, "stopping MIDI does not retrigger the event during the same show")
	check(swarm.command("start").is_empty(), "restart re-arms the show cue")
	advance_to(swarm, within)
	check(score.active, "a delayed frame crossing the threshold still triggers the MIDI")
	score.stop()
	check(swarm.command("start").is_empty() and swarm.preview(within).is_empty() and swarm.command("resume").is_empty(), "preview and resume a held pose")
	advance_to(swarm, within + 0.01)
	check(not score.active and not swarm.proximity_armed, "preview scrubbing and resuming cannot unexpectedly play MIDI")
	check(swarm.command("start").is_empty() and swarm.command("return").is_empty(), "interrupt an armed launch with Return home")
	advance_to(swarm, duration)
	check(not score.active and not swarm.proximity_armed, "returning home cancels the arrival cue")
	var other_index: int = clouds.create_cloud()
	var other = clouds.emitters[other_index]
	check(other.load_file(ProjectSettings.globalize_path("res://demo.mid")).is_empty() and other.place_above_target().is_empty() and other.play().is_empty(), "start a second independent cloud")
	scene.music.stream = load("res://demo.wav")
	scene.music.play()
	check(swarm.configure({"start": "airborne"}).is_empty() and swarm.command("start").is_empty(), "arm an already-airborne show")
	advance_to(swarm, 0.0)
	check(score.active and other.active and not scene.music.playing, "already-airborne cue starts the selected cloud, stops WAV and preserves other clouds")
	score.stop()
	other.stop()
	clouds.delete_cloud(other_index)
	check(swarm.configure({"start": "home", "home": [0.0, 40.0, 0.0]}).is_empty() and swarm.command("start").is_empty(), "start with home already inside the trigger radius")
	advance_to(swarm, 0.0)
	check(score.active, "a home already within the threshold cues MIDI immediately")
	score.stop()
	check(swarm.configure({"midi_cloud_id": "missing-cloud", "start": "airborne"}).is_empty() and swarm.command("start").is_empty(), "arm a missing cloud")
	advance_to(swarm, 0.0)
	check(not swarm.proximity_armed and scene.status.text.contains("no longer exists") and panel.message.text.contains("no longer exists") and swarm.state.running, "missing cloud reports an error without stopping the swarm")
	panel.pressed.emit()
	check(panel._selected_cloud(panel.midi_cloud) == "missing-cloud" and panel.midi_cloud.text.contains("Missing cloud"), "native panel preserves and identifies missing saved links")
	panel.dialog.hide()
	check(swarm.configure({"midi_cloud_id": id}).is_empty(), "restore the existing cloud association")
	scene.music.stream = load("res://demo.wav")
	scene.music.play()
	score.request_show_action("play", "independent-show")
	check(score.active and scene.music.playing and action_results.back() == ["play", "independent-show", ""], "an unrelated show action reports success without applying the swarm cue's WAV policy")
	scene.music.stop()
	check(swarm.command("start").is_empty(), "start the airborne swarm while its linked cloud is already playing")
	advance_to(swarm, 0.0)
	check(score.active and scene.status.text.contains("already playing") and not swarm.proximity_armed, "already-playing cloud is not restarted and reports its error")
	score.stop()
	var blank: int = clouds.create_cloud()
	var blank_id: String = clouds.configurations[blank].id
	scene.music.stream = load("res://demo.wav")
	scene.music.play()
	check(swarm.configure({"midi_cloud_id": blank_id}).is_empty() and swarm.command("start").is_empty(), "arm a cloud without a MIDI file")
	check(not swarm.launch_proximity_reached.is_connected(cloud_action), "changing cloud disconnects the previous cloud action")
	advance_to(swarm, 0.0)
	check(scene.music.playing and scene.status.text.contains("MIDI") and not swarm.proximity_armed and not score.active, "a failed MIDI cue reports the error without starting another cloud or stopping unrelated WAV playback")
	scene.music.stop()
	var blank_settings: Dictionary = clouds.settings_snapshot()[blank]
	check(swarm.command("start").is_empty(), "re-arm the linked cloud before deletion")
	clouds.delete_cloud(blank)
	advance_to(swarm, 0.0)
	check(scene.status.text.contains("no longer exists") and panel.message.text.contains("no longer exists") and not score.active, "deleting an armed target reports the missing cloud when the cue fires")
	var restored_blank: int = clouds._append(blank_settings)
	var restored_action: Callable = clouds.emitters[restored_blank].request_show_action.bind("play", scene.SwarmMidiCue.REQUEST_ID)
	check(swarm.launch_proximity_reached.is_connected(restored_action) and not swarm.launch_proximity_reached.is_connected(cloud_action), "restoring the same cloud identity binds the replacement emitter")
	check(swarm.command("start").is_empty(), "restart with the restored cloud")
	advance_to(swarm, 0.0)
	check(scene.status.text.contains("MIDI") and not score.active, "the restored target receives the cue instead of the previous cloud")
	clouds.delete_cloud(restored_blank)
	check(swarm.configure({
		"midi_cloud_id": id, "start": "home", "home": [0.0, 40.0, 25.0],
		"center": [0.0, 40.0, 0.0], "bounds": [10.0, 10.0, 10.0], "midi_trigger_distance": 20.0,
	}).is_empty(), "prepare a real-time outbound launch just outside the cue radius")
	swarm.set_process(true)
	check(swarm.command("start").is_empty(), "start the real-time outbound launch")
	await process_frame
	check(not score.active and swarm.proximity_armed, "normal frame processing does not start MIDI before the swarm is close")
	var cue_deadline := Time.get_ticks_msec() + 15000
	while not score.active and swarm.proximity_armed and Time.get_ticks_msec() < cue_deadline:
		await process_frame
	var cue_distance: float = swarm._centroid(swarm.positions_at(swarm.state.elapsed)).distance_to(Vector3(0, 40, 0))
	check(score.active and cue_distance <= 20.5, "normal live launch starts the selected MIDI at the configured actual distance (%.2f m)" % cue_distance)
	score.stop()
	swarm.set_process(false)
	await _check_ensemble_cue(scene, index, prefix)
	check(swarm.configure({"start": "airborne"}).is_empty(), "select an airborne start for the take")
	check(swarm.configure({"midi_cloud_id": id}).is_empty(), "prepare the linked airborne take")
	swarm.set_process(true)
	impacts[0] = 0
	var take_path := prefix + "-take.json"
	check(scene.take_capture.start(take_path, scene).is_empty(), "capture the actual triggered cloud and swarm")
	check(swarm.command("start").is_empty(), "start the linked show during take capture")
	var deadline := Time.get_ticks_msec() + 7000
	while impacts[0] == 0 and Time.get_ticks_msec() < deadline:
		await physics_frame
	check(impacts[0] > 0, "automatic cue produces a real MIDI-driven physical impact")
	await create_timer(0.2).timeout
	scene.take_capture.stop()
	check(FileAccess.file_exists(take_path), "save take with triggered MIDI and impact")
	var take = preload("res://take_file.gd").new()
	var error: String = take.load_take(take_path, scene)
	check(error.is_empty(), "load the captured linked performance: " + error)
	if error.is_empty():
		check(not take.data.impact_events.is_empty(), "take records the triggered MIDI's actual impacts")
		var bytes := FileAccess.get_file_as_bytes(take.audio_path)
		var peak := 0.0
		for offset in range(44, bytes.size() - 3, 32):
			peak = maxf(peak, absf(bytes.decode_float(offset)))
		check(peak > 0.001, "take records the triggered MIDI's actual sound")
		score.stop()
		var before_replay: int = proximity_events[0]
		check(take.apply_at(0.0, scene).is_empty() and take.apply_at(float(take.data.duration), scene).is_empty() and take.apply_at(0.0, scene).is_empty(), "seek a linked performance forward and backward")
		swarm._process(0.0)
		check(not clouds.any_active() and not swarm.proximity_armed and proximity_events[0] == before_replay, "take replay emits no live proximity event and never restarts cloud MIDI")
	scene.queue_free()
	await process_frame
	await RenderingServer.frame_post_draw
	if failures == 0:
		for path in [prefix + ".cfg", prefix + ".json", take_path, take.audio_path]:
			if FileAccess.file_exists(path):
				check(DirAccess.remove_absolute(path) == OK, "clean swarm MIDI test fixture")
	else:
		print("TEST OUTPUT ", prefix)
	print("Swarm cloud MIDI association, distance cue, persistence and take replay: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)


func _check_ensemble_cue(scene: Node, musician_index: int, prefix: String) -> void:
	var clouds = scene.get_node("Clouds")
	var swarm: Node = scene.swarm
	var panel = scene.swarm_controls
	var instrument: Node3D = scene.xylophone
	var index: int = clouds.create_cloud()
	var conductor: Node = clouds.conductors[index]
	var id: String = clouds.configurations[index].id
	var musician_id: String = clouds.configurations[musician_index].id
	check(conductor.set_enabled(true).is_empty() and conductor.load_file(ProjectSettings.globalize_path("res://demo.mid")).is_empty()
		and conductor.set_route(musician_id, [], [], true, 0, instrument.instrument_id).is_empty(), "configure a conductor for the ensemble cue")
	check(not swarm.configure({"ensemble_conductor_id": id}).is_empty(), "reject simultaneous MIDI-only and ensemble cues")
	panel._load()
	panel.ensemble_conductor.select(1)
	panel.ensemble_conductor.item_selected.emit(1)
	panel.start_mode.select(1)
	panel._action("apply")
	check(swarm.state.show.conductor == id and swarm.state.ensemble_conductor_id.is_empty() and swarm.state.midi_cloud_id.is_empty(),
		"panel selects the conductor for the new show and clears legacy cues")
	var legacy_show: Dictionary = swarm.state.show.duplicate(true)
	legacy_show.conductor = ""
	check(swarm.configure({"show": legacy_show, "ensemble_conductor_id": id, "start": "airborne"}).is_empty(),
		"restore the legacy ensemble cue for compatibility coverage")
	instrument.emergence.duration = 0.5
	check(instrument.emergence.prepare_submerged().is_empty(), "submerge the ensemble for the arrival cue")
	check(swarm.command("start").is_empty(), "arm Raise then play")
	advance_to(swarm, 0.0)
	check(instrument.emergence.is_active() and not conductor.active, "arrival starts the rise, not MIDI")
	instrument.emergence.cancel("Interrupted for test.")
	await process_frame
	check(not conductor.active and scene.status.text.contains(instrument.instrument_label)
		and scene.status.text.contains("Interrupted for test"), "an interrupted rise reports the instrument and never starts MIDI")
	check(instrument.emergence.prepare_submerged().is_empty(), "reset the ensemble below water")
	var path := prefix + "-ensemble.json"
	check(scene.take_capture.start(path, scene).is_empty(), "start a faithful ensemble take")
	check(swarm.command("start").is_empty(), "arm the cue during capture")
	advance_to(swarm, 0.0)
	check(not conductor.active, "the score waits for emergence during capture")
	var deadline := Time.get_ticks_msec() + 10000
	while (not conductor.active or scene.get_node("Hail").bodies.is_empty()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(conductor.active and instrument.emergence.is_at_surface_target(), "the surfaced instrument starts the score")
	await create_timer(2.0).timeout
	scene.take_capture.stop()
	conductor.stop()
	var take = preload("res://take_file.gd").new()
	var error: String = take.load_take(path, scene)
	check(error.is_empty(), "load the faithful ensemble take: " + error)
	if error.is_empty():
		check(take.data.settings.swarm.ensemble_conductor_id == id and not take.data.impact_events.is_empty()
			and take.data.get("score_emergence", []).size() > 0, "the take captures the conductor target, emergence and physical impacts")
		var replay = load("res://waves1.tscn").instantiate()
		replay.use_preferences = false
		root.add_child(replay)
		await process_frame
		check(scene.SettingsFile.new()._apply(replay, take.data.settings, {}, {}).is_empty()
			and take.apply_at(0.0, replay).is_empty() and take.apply_at(float(take.data.duration), replay).is_empty()
			and not replay.get_node("Clouds").any_active(), "faithful seeking does not re-trigger the ensemble cue")
		replay.queue_free()
		await process_frame
		if "--render-ensemble" in OS.get_cmdline_user_args():
			var output := prefix + "-ensemble.mp4"
			var exporter: Node = scene.offline_export
			var messages: Array[String] = []
			var report := func(message: String): messages.append(message)
			exporter.status_changed.connect(report)
			error = exporter.start(path, output, 320, 180, 30, scene)
			check(error.is_empty(), "start faithful MP4 export: " + error)
			while exporter.active:
				await process_frame
			check(FileAccess.file_exists(output) and FileAccess.get_file_as_bytes(output).size() > 1024,
				"faithful MP4 includes the captured opening: " + (messages.back() if not messages.is_empty() else ""))
			exporter.status_changed.disconnect(report)
			if FileAccess.file_exists(output):
				DirAccess.remove_absolute(output)
		DirAccess.remove_absolute(take.audio_path)
		DirAccess.remove_absolute(path)
	check(swarm.configure({"ensemble_action": "lower"}).is_empty() and swarm.command("start").is_empty(), "arm Lower on arrival")
	advance_to(swarm, 0.0)
	deadline = Time.get_ticks_msec() + 5000
	while instrument.emergence.is_active() and Time.get_ticks_msec() < deadline:
		await process_frame
	check(instrument.emergence.is_at_submerged_target() and not conductor.active, "Lower submerges the instruments without starting MIDI")
	check(swarm.configure({"ensemble_action": "raise"}).is_empty() and swarm.command("start").is_empty(), "arm Raise on arrival")
	advance_to(swarm, 0.0)
	deadline = Time.get_ticks_msec() + 5000
	while instrument.emergence.is_active() and Time.get_ticks_msec() < deadline:
		await process_frame
	check(instrument.emergence.is_at_surface_target() and not conductor.active, "Raise surfaces the instruments without starting MIDI")
	await process_frame
	check(swarm.configure({"ensemble_action": "raise_then_play"}).is_empty() and swarm.command("start").is_empty(), "arm Raise then play when already surfaced")
	advance_to(swarm, 0.0)
	await process_frame
	check(conductor.active and not instrument.emergence.is_active(), "an already surfaced ensemble starts MIDI without moving")
	conductor.stop()
	clouds.delete_cloud(index)
	check(swarm.configure({"midi_cloud_id": musician_id, "ensemble_conductor_id": ""}).is_empty(), "restore the MIDI-only cue")
