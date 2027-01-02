extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func _tone() -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 8000
	var data := PackedByteArray()
	data.resize(8000 * 2)
	for frame in 8000:
		data.encode_s16(frame * 2, roundi(sin(TAU * 200.0 * frame / 8000.0) * 16384.0))
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = 8000
	return stream


func _run() -> void:
	var initial_buses := AudioServer.bus_count
	var initial_effects := AudioServer.get_bus_effect_count(0)
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	scene.ocean.get_node("Water").map_size = 128
	scene.ambient_volume_slider.value = 0.0
	var monitor = scene.audio_monitor
	check(monitor.get_parent().get_child(monitor.get_index() - 1).name == &"Buttons",
		"the compact meter is immediately below playback controls")
	var player := AudioStreamPlayer.new()
	player.stream = _tone()
	player.volume_db = -12.0
	scene.get_node("Fireworks").add_child(player)
	check(player.bus == monitor.source_buses.Fireworks, "dynamically created fireworks audio is routed to its source meter")
	player.play()
	await create_timer(0.7).timeout
	monitor.reset_peaks()
	await create_timer(0.3).timeout
	var source_bus: String = monitor.source_buses.Fireworks
	check(monitor.master_peak > -20.0 and monitor.master_peak < -16.0 and not monitor.clipped,
		"master measures a safe tone near -18 dBFS without a clip warning (%.1f)" % monitor.master_peak)
	check(monitor.rows[source_bus].peak > -20.0 and monitor.rows[source_bus].peak < -16.0,
		"the source meter identifies the fireworks contribution")
	player.volume_db = 12.0
	await create_timer(0.3).timeout
	check(monitor.clipped and monitor.master_peak > 5.0 and monitor.warning.text == "CLIPPED",
		"an actual over-range mix latches the red master warning")
	check(monitor.rows[source_bus].clipped, "the over-range source is identified")
	player.stop()
	await create_timer(0.3).timeout
	check(monitor.clipped and monitor.warning.text == "CLIPPED", "silence does not clear a clipping warning")
	monitor.reset_peaks()
	await create_timer(0.2).timeout
	check(not monitor.clipped and monitor.master_peak < -50.0 and not monitor.rows[source_bus].clipped,
		"reset clears master and source peak history after the signal stops")
	player.volume_db = 12.0
	AudioServer.set_bus_mute(AudioServer.get_bus_index(source_bus), true)
	player.play()
	await create_timer(0.3).timeout
	check(not monitor.clipped, "a muted source does not cause a master clip warning")
	player.stop()
	AudioServer.set_bus_mute(AudioServer.get_bus_index(source_bus), false)
	var rain_player := AudioStreamPlayer.new()
	rain_player.stream = player.stream
	rain_player.volume_db = 3.0
	scene.get_node("Clouds").add_child(rain_player)
	check(rain_player.bus == monitor.source_buses.Rain, "rain ambience has its own meter bus")
	player.volume_db = 3.0
	monitor.reset_peaks()
	player.play()
	rain_player.play()
	await create_timer(0.2).timeout
	monitor.reset_peaks()
	await create_timer(0.3).timeout
	check(monitor.clipped and monitor.master_peak > 0.0, "safe individual sources can still overload their summed master mix")
	check(not monitor.rows[source_bus].clipped and not monitor.rows[monitor.source_buses.Rain].clipped,
		"source meters distinguish sum overload from individually clipping sources")
	player.stop()
	rain_player.stop()
	await create_timer(0.2).timeout
	monitor.reset_peaks()
	monitor.set_process(false)
	player.volume_db = 12.0
	player.play()
	await create_timer(0.08).timeout
	player.stop()
	await create_timer(0.08).timeout
	monitor.set_process(true)
	await create_timer(0.1).timeout
	check(monitor.clipped, "buffered master monitoring catches a burst between UI updates")
	var created: Dictionary = scene.instruments.create_instrument("mallet")
	check(created.has("instrument"), "create an instrument for dynamic source discovery")
	if created.has("instrument"):
		check(created.instrument.set_enabled(true).is_empty(), "enable the dynamic instrument")
		await create_timer(0.4).timeout
		var bus: String = created.instrument.audio_bus
		check(monitor.rows.has(bus), "new instruments receive individually named source meters")
		check(monitor.instrument_captures.has(bus), "instrument input is monitored before its limiter")
		var clouds = scene.get_node("Clouds")
		var cloud_index: int = clouds.create_cloud()
		var emitter = clouds.emitters[cloud_index]
		var conductor = clouds.conductors[cloud_index]
		check(emitter.set_target(created.instrument.instrument_id).is_empty(), "route ensemble impact audio to the instrument")
		emitter.conductor_owner = conductor
		conductor.master_gain_db = 12.0
		conductor.instrument_gains_db[created.instrument.instrument_id] = 12.0
		var instrument = created.instrument
		var camera: Camera3D = scene.ocean.get_node("Camera")
		var instrument_tone := _tone()
		instrument_tone.loop_mode = AudioStreamWAV.LOOP_DISABLED
		monitor.reset_peaks()
		check(instrument.play_impact_event({"stream": instrument_tone}, camera.global_position, emitter, true, 9.0, 127),
			"play an actual instrument voice through the combined ensemble gains")
		await create_timer(0.3).timeout
		check(monitor.rows[bus].limited and monitor.rows[bus].input_peak > 0.0
			and monitor.warning.text == "Source limited" and not monitor.clipped and monitor.master_peak < 0.0,
			"ensemble limiter distortion is identified even though the post-limiter master never clips")
		check(monitor.rows[bus].value.text.contains("LIMITED"), "the affected instrument is identified in the source window")
		instrument.clear_emitter(emitter)
		await create_timer(0.2).timeout
		check(monitor.source_limited and monitor.warning.text == "Source limited", "silence retains the source-limiter warning")
		monitor.reset_peaks()
		conductor.master_gain_db = -24.0
		conductor.instrument_gains_db.clear()
		check(instrument.play_impact_event({"stream": instrument_tone}, camera.global_position, emitter, true, 9.0, 127),
			"play a reduced-gain ensemble voice")
		await create_timer(0.3).timeout
		check(not monitor.source_limited and not monitor.rows[bus].limited and not monitor.clipped,
			"reset and reduced ensemble gain clear the warning without changing the limiter")
		instrument.clear_emitter(emitter)
		await create_timer(0.2).timeout
		monitor.reset_peaks()
		conductor.master_gain_db = 12.0
		conductor.instrument_gains_db[instrument.instrument_id] = 12.0
		monitor.set_process(false)
		check(instrument.play_impact_event({"stream": instrument_tone}, camera.global_position, emitter, true, 9.0, 127),
			"play a short ensemble burst between monitoring updates")
		await create_timer(0.08).timeout
		instrument.clear_emitter(emitter)
		await create_timer(0.08).timeout
		monitor.set_process(true)
		await create_timer(0.1).timeout
		check(monitor.source_limited and not monitor.clipped, "buffered instrument input catches limiting between UI updates")
		monitor.reset_peaks()
		AudioServer.set_bus_mute(AudioServer.get_bus_index(bus), true)
		check(instrument.play_impact_event({"stream": instrument_tone}, camera.global_position, emitter, true, 9.0, 127),
			"play a muted ensemble voice")
		await create_timer(0.2).timeout
		check(not monitor.source_limited and not monitor.clipped, "muted instrument input does not report audible limiting")
		instrument.clear_emitter(emitter)
		AudioServer.set_bus_mute(AudioServer.get_bus_index(bus), false)
		emitter.conductor_owner = null
		clouds.delete_cloud(cloud_index)
		check(scene.instruments.remove_instrument(created.instrument.instrument_id).is_empty(), "remove the dynamic instrument")
		await create_timer(0.4).timeout
		check(not monitor.rows.has(bus), "removed instruments do not leave stale meters")
		check(not monitor.instrument_captures.has(bus), "removed instruments do not leave stale input captures")
	monitor.dialog.popup_centered_clamped(Vector2i(640, 480))
	await create_timer(0.2).timeout
	check(monitor.dialog.size.x <= root.size.x and monitor.dialog.size.y <= root.size.y,
		"source meters fit within the viewport (%s within %s)" % [monitor.dialog.size, root.size])
	scene.queue_free()
	await process_frame
	await process_frame
	check(AudioServer.bus_count == initial_buses and AudioServer.get_bus_effect_count(0) == initial_effects,
		"closing the scene removes monitor buses and capture without disturbing existing effects")
	print("Audio monitor: ", "PASS" if failures == 0 else "FAIL")
	quit(1 if failures else 0)
