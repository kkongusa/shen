extends SceneTree

const PreferencesFile = preload("res://preferences_file.gd")
const TakeFile = preload("res://take_file.gd")

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func image() -> Image:
	for index in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func difference(a: Image, b: Image) -> float:
	var total := 0.0
	for y in range(a.get_height()):
		for x in range(a.get_width()):
			var first := a.get_pixel(x, y)
			var second := b.get_pixel(x, y)
			total += absf(first.r - second.r) + absf(first.g - second.g) + absf(first.b - second.b)
	return total


func oval_coverage(empty: Image, rendered: Image, camera: Camera3D, cloud: Node3D) -> Vector3i:
	var cloud_size: Vector3 = cloud.get_node("Volume").mesh.size
	var center := camera.unproject_position(cloud.to_global(Vector3(0.005 * cloud_size.x, 0, -0.0375 * cloud_size.z)))
	var edge_x := camera.unproject_position(cloud.to_global(Vector3(0.445 * cloud_size.x, 0, -0.0375 * cloud_size.z))) - center
	var edge_z := camera.unproject_position(cloud.to_global(Vector3(0.005 * cloud_size.x, 0, 0.34 * cloud_size.z))) - center
	var counts := Vector3i.ZERO
	for y in range(rendered.get_height()):
		for x in range(rendered.get_width()):
			var before := empty.get_pixel(x, y)
			var after := rendered.get_pixel(x, y)
			if absf(before.r - after.r) + absf(before.g - after.g) + absf(before.b - after.b) < 0.03:
				continue
			var offset := Vector2(x + 0.5, y + 0.5) - center
			var radius_squared := pow(offset.dot(edge_x) / edge_x.length_squared(), 2) + pow(offset.dot(edge_z) / edge_z.length_squared(), 2)
			counts.x += 1
			if radius_squared > 1.1:
				counts.y += 1
			elif radius_squared > 0.5:
				counts.z += 1
	return counts


func angular_counts(empty: Image, rendered: Image, camera: Camera3D, cloud: Node3D) -> Array:
	var cloud_size: Vector3 = cloud.get_node("Volume").mesh.size
	var center := camera.unproject_position(cloud.to_global(Vector3(0.005 * cloud_size.x, 0, -0.0375 * cloud_size.z)))
	var edge_x := camera.unproject_position(cloud.to_global(Vector3(0.445 * cloud_size.x, 0, -0.0375 * cloud_size.z))) - center
	var edge_z := camera.unproject_position(cloud.to_global(Vector3(0.005 * cloud_size.x, 0, 0.34 * cloud_size.z))) - center
	var counts := []
	counts.resize(72)
	counts.fill(0)
	for y in range(rendered.get_height()):
		for x in range(rendered.get_width()):
			var before := empty.get_pixel(x, y)
			var after := rendered.get_pixel(x, y)
			if absf(before.r - after.r) + absf(before.g - after.g) + absf(before.b - after.b) < 0.03:
				continue
			var offset := Vector2(x + 0.5, y + 0.5) - center
			var point := Vector2(offset.dot(edge_x) / edge_x.length_squared(), offset.dot(edge_z) / edge_z.length_squared())
			if point.length_squared() < 0.09 or point.length_squared() > 0.95:
				continue
			var angle := fposmod(point.angle(), TAU)
			counts[mini(int(angle * 72.0 / TAU), 71)] += 1
	return counts


func start_hail(scene: Node, index: int) -> String:
	var score = scene.get_node("Clouds").emitters[index]
	var error: String = score.set_target(scene.xylophone.instrument_id)
	if error.is_empty():
		error = score.place_above_target()
	if not error.is_empty():
		return error
	score.source_notes = [{"time": 0.2, "note": 60, "velocity": 100, "channel": 0}]
	score.duration = 60.0
	score._filter_notes()
	return score.play()


func _run() -> void:
	var path := "user://cloud-rain-preferences-%d.cfg" % Time.get_ticks_usec()
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	scene.preferences_path = path
	root.add_child(scene)
	await process_frame
	var clouds = scene.get_node("Clouds")
	var preferences = scene.general_settings
	var settings = scene.SettingsFile.new()
	check(not clouds.rain.enabled and not PreferencesFile.DEFAULTS.cloud_rain_enabled, "rain is disabled by default")
	clouds.create_cloud()
	clouds.create_cloud()
	check(clouds.objects[0].get_node_or_null("Rain") == null, "disabled rain allocates no drop meshes")
	preferences.pressed.emit()
	check(not preferences.fields.cloud_rain_intensity.editable and not preferences.fields.cloud_rain_max_drops.editable,
		"disabled rain makes intensity and maximum read-only")
	check(preferences.fields.cloud_rain_color.disabled and not preferences.fields.cloud_rain_opacity.editable, "disabled rain locks appearance controls")
	preferences.fields.cloud_rain_enabled.button_pressed = true
	preferences.fields.cloud_rain_intensity.value = 20
	preferences.fields.cloud_rain_max_drops.value = 262144
	preferences.fields.cloud_rain_color.color = Color(0.2, 0.7, 0.9)
	preferences.fields.cloud_rain_opacity.value = 0.7
	preferences.fields.cloud_rain_sound.button_pressed = true
	preferences.fields.cloud_rain_volume.value = 0.55
	check(preferences.fields.cloud_rain_intensity.editable and preferences.fields.cloud_rain_max_drops.editable and not preferences.fields.cloud_rain_color.disabled
		and preferences.fields.cloud_rain_opacity.editable, "enabling rain unlocks appearance and intensity controls")
	preferences.dialog.confirmed.emit()
	check(clouds.rain.enabled and clouds.rain.intensity == 20.0, "gear settings apply rain to the current session")
	check(preferences.preferences.load_preferences(path).values.cloud_rain_enabled, "rain preference is saved")
	check(clouds.rain.sound and clouds.rain.volume == 0.55 and preferences.preferences.load_preferences(path).values.cloud_rain_sound,
		"rain ambience settings apply immediately and are saved")
	var saved_preferences: Dictionary = preferences.preferences.load_preferences(path).values
	check(saved_preferences.cloud_rain_max_drops == 262144 and clouds.rain.max_drops == 262144,
		"rain limit applies and survives preference storage")
	check(Color(clouds.rain.color[0], clouds.rain.color[1], clouds.rain.color[2]).is_equal_approx(Color(0.2, 0.7, 0.9))
		and is_equal_approx(clouds.rain.opacity, 0.7)
		and Color(saved_preferences.cloud_rain_color[0], saved_preferences.cloud_rain_color[1], saved_preferences.cloud_rain_color[2]).is_equal_approx(Color(0.2, 0.7, 0.9))
		and is_equal_approx(saved_preferences.cloud_rain_opacity, 0.7), "rain appearance applies and survives preference storage")
	var invalid_preferences := saved_preferences.duplicate(true)
	invalid_preferences.cloud_rain_color = [1.0, -0.1, 0.5]
	check(not preferences.preferences.validate(invalid_preferences, false).is_empty(), "invalid rain color preferences are rejected")
	for invalid_limit in [0, 262145, 262143.5, INF]:
		invalid_preferences = saved_preferences.duplicate(true)
		invalid_preferences.cloud_rain_max_drops = invalid_limit
		check(not preferences.preferences.validate(invalid_preferences, false).is_empty(), "invalid rain limits are rejected in preferences")
	var legacy_path := "user://legacy-rain-preferences-%d.cfg" % Time.get_ticks_usec()
	var legacy_preferences := ConfigFile.new()
	legacy_preferences.set_value("general", "version", 2)
	check(legacy_preferences.save(legacy_path) == OK, "create legacy preferences fixture")
	var legacy_result: Dictionary = preferences.preferences.load_preferences(legacy_path)
	check(not legacy_result.has("error") and legacy_result.values.cloud_rain_color == PreferencesFile.DEFAULTS.cloud_rain_color
		and legacy_result.values.cloud_rain_opacity == 0.4 and legacy_result.values.cloud_rain_max_drops == 4096,
		"legacy preferences use the original rain appearance and limit")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(legacy_path))
	var saved_scene: Dictionary = settings._snapshot(scene)
	preferences.menu_defaults.scene = saved_scene
	preferences.pressed.emit()
	preferences.fields.cloud_rain_intensity.value = 25
	preferences.dialog.confirmed.emit()
	check(preferences.menu_defaults.scene.cloud_rain.intensity == 25.0, "gear settings update a previously saved scene default")
	var first: Node3D = clouds.objects[0]
	var second: Node3D = clouds.objects[1]
	check(first.get_node_or_null("Rain") == null and second.get_node_or_null("Rain") == null, "global rain does not allocate drops for idle clouds")
	clouds.configurations[0].rain_canopy = true
	preferences.pressed.emit()
	preferences.fields.cloud_rain_idle_canopy.button_pressed = true
	preferences.fields.cloud_rain_opacity.value = 0.6
	preferences.dialog.confirmed.emit()
	check(first.get_node_or_null("Rain") != null and not clouds.any_active()
		and is_equal_approx(first.get_node("Rain").material_override.get_shader_parameter("rain_opacity"), 0.6),
		"appearance can be saved while the idle canopy is raining")
	preferences.pressed.emit()
	preferences.fields.cloud_rain_idle_canopy.button_pressed = false
	preferences.fields.cloud_rain_opacity.value = 0.7
	preferences.dialog.confirmed.emit()
	clouds.configurations[0].rain_canopy = false
	preferences.pressed.emit()
	preferences.fields.cloud_rain_intensity.value = 100
	preferences.dialog.confirmed.emit()
	check(preferences.menu_defaults.scene.cloud_rain.intensity == 100.0, "saved scene and gear defaults remain in sync")
	check(scene.xylophone.set_enabled(true).is_empty(), "enable a reference instrument for real MIDI hail")
	clouds.apply_rain({"enabled": false, "intensity": 20.0, "clock": 0.0})
	var start_error := start_hail(scene, 0)
	check(start_error.is_empty(), "start the first cloud's MIDI hail: " + start_error)
	check(first.get_node_or_null("Rain") == null, "hailing without the global setting never allocates rain")
	preferences.pressed.emit()
	check(not preferences.fields.cloud_rain_enabled.button_pressed and preferences.fields.cloud_rain_intensity.value == 20,
		"opening settings shows the scene's rain rather than saved defaults")
	preferences.fields.cloud_rain_enabled.button_pressed = true
	check(first.get_node_or_null("Rain") != null and clouds.emitters[0].active, "enabling rain applies during MIDI playback")
	var live_drops: MultiMeshInstance3D = first.get_node("Rain")
	var original_count := live_drops.multimesh.instance_count
	preferences.fields.cloud_rain_intensity.value = 80
	preferences.fields.cloud_rain_max_drops.value = 16384
	preferences.fields.cloud_rain_color.color = Color(0.8, 0.3, 0.1)
	preferences.fields.cloud_rain_color.color_changed.emit(preferences.fields.cloud_rain_color.color)
	preferences.fields.cloud_rain_opacity.value = 0.65
	preferences.fields.cloud_rain_sound.button_pressed = true
	preferences.fields.cloud_rain_volume.value = 0.25
	preferences.fields.cloud_rain_idle_canopy.button_pressed = true
	var live_material: ShaderMaterial = live_drops.material_override
	check(live_drops.multimesh.instance_count > original_count and live_material.get_shader_parameter("rain_color").is_equal_approx(Vector3(0.8, 0.3, 0.1))
		and is_equal_approx(live_material.get_shader_parameter("rain_opacity"), 0.65)
		and clouds.rain.sound and clouds.rain.volume == 0.25 and clouds.rain.idle_canopy and clouds.rain.max_drops == 16384,
		"all appearance, intensity, audio and idle controls apply immediately without stopping MIDI")
	check(preferences.preferences.load_preferences(path).values.cloud_rain_intensity == 100.0,
		"live adjustments do not overwrite saved defaults")
	preferences.dialog.get_cancel_button().pressed.emit()
	preferences.pressed.emit()
	check(preferences.fields.cloud_rain_intensity.value == 80 and is_equal_approx(preferences.fields.cloud_rain_opacity.value, 0.65)
		and preferences.fields.cloud_rain_idle_canopy.button_pressed and preferences.fields.cloud_rain_max_drops.value == 16384,
		"closing keeps live rain changes and reopening shows them")
	for operation in ["capture", "export", "record", "replay"]:
		match operation:
			"capture": scene.take_capture.active = true
			"export": scene.offline_export.active = true
			"record": scene.recorder.state = scene.recorder.State.RECORDING
			"replay": scene.get_node("Hail").replaying = true
		preferences._process(0.0)
		check(preferences.fields.cloud_rain_enabled.disabled and not preferences.fields.cloud_rain_opacity.editable
			and not preferences.fields.cloud_rain_max_drops.editable
			and preferences.rain_status.text.contains("locked"), "rain controls lock during " + operation)
		preferences.fields.cloud_rain_opacity.value = 0.9
		check(is_equal_approx(clouds.rain.opacity, 0.65) and is_equal_approx(preferences.fields.cloud_rain_opacity.value, 0.65),
			"rain changes cannot alter " + operation)
		match operation:
			"capture": scene.take_capture.active = false
			"export": scene.offline_export.active = false
			"record": scene.recorder.state = scene.recorder.State.IDLE
			"replay": scene.get_node("Hail").replaying = false
		preferences._process(0.0)
		check(not preferences.fields.cloud_rain_enabled.disabled and preferences.fields.cloud_rain_opacity.editable,
			"rain controls unlock after " + operation)
	preferences.dialog.confirmed.emit()
	check(preferences.dialog.visible and preferences.message.text.contains("Stop recording") and clouds.rain.intensity == 80,
		"saving other defaults remains blocked during playback without undoing live rain")
	preferences.dialog.get_cancel_button().pressed.emit()
	clouds.apply_rain({"enabled": false, "intensity": 20.0, "clock": 0.0})
	clouds.apply_rain({"enabled": true, "intensity": 20.0, "clock": 0.0})
	var drops: MultiMeshInstance3D = first.get_node("Rain")
	check(drops != null and second.get_node_or_null("Rain") == null, "only the hailing cloud produces rain")
	var uncapped_count := drops.multimesh.instance_count
	clouds.apply_rain({"enabled": true, "intensity": 20.0, "clock": 0.0, "max_drops": 32768})
	check(drops.multimesh.instance_count == uncapped_count, "raising the limit does not multiply uncapped rain")
	clouds.apply_rain({"enabled": true, "intensity": 20.0, "clock": 0.0, "max_drops": 1})
	check(drops.multimesh.instance_count == 1, "the minimum limit permits one raindrop")
	clouds.apply_rain({"enabled": true, "intensity": 20.0, "clock": 0.0})
	var light_count := drops.multimesh.instance_count
	clouds.apply_rain({"enabled": false, "intensity": 20.0, "clock": 0.0})
	check(first.get_node_or_null("Rain") == null and clouds.emitters[0].active, "disabling rain frees drops without stopping hail")
	clouds.apply_rain({"enabled": true, "intensity": 20.0, "clock": 0.0})
	drops = first.get_node("Rain")
	clouds.apply_rain({"enabled": true, "intensity": 100.0, "clock": 0.0, "sound": true, "volume": 0.55})
	check(drops.multimesh.instance_count > light_count and drops.multimesh.instance_count <= clouds.RAIN_DEFAULTS.max_drops, "intensity raises the drop rate within the per-cloud budget")
	start_error = start_hail(scene, 1)
	check(start_error.is_empty() and second.get_node_or_null("Rain") != null, "a second cloud rains only after its own hail starts")
	await physics_frame
	await process_frame
	var audio = clouds.rain_audio
	check(audio.players.size() == 2 and audio.players.all(func(player): return player.playing), "multiple raining clouds share one pair of rain layers")
	if audio.players.size() == 2:
		var bus := AudioServer.bus_count
		AudioServer.add_bus()
		AudioServer.set_bus_name(bus, "RainTest")
		var capture := AudioEffectCapture.new()
		AudioServer.add_bus_effect(bus, capture)
		for player in audio.players:
			player.bus = "RainTest"
		await create_timer(0.75).timeout
		var frames := capture.get_buffer(capture.get_frames_available())
		var peak := 0.0
		for sample in frames:
			peak = maxf(peak, sample.length())
		check(peak > 0.002 and peak < 0.25, "rain produces audible, unclipped stereo samples: peak %s" % peak)
		check(audio.players[0].stream.get_length() != audio.players[1].stream.get_length(), "the layers use different loop lengths")
		for player in audio.players:
			player.bus = "Master"
		AudioServer.remove_bus(bus)
	clouds.emitters[0].set_paused(true)
	check(first.get_node_or_null("Rain") == null and second.get_node_or_null("Rain") != null, "pausing one cloud stops only its rain")
	clouds.emitters[0].set_paused(false)
	check(first.get_node_or_null("Rain") != null, "resuming hail restores that cloud's rain")
	clouds.emitters[1].stop()
	check(second.get_node_or_null("Rain") == null and first.get_node_or_null("Rain") != null, "stopping one cloud does not stop another cloud's rain")
	clouds.emitters[0]._finish()
	check(first.get_node_or_null("Rain") == null, "finishing MIDI removes its decorative rain")
	check(audio.level > 0.0, "the ambience does not cut immediately when the last cloud stops")
	await create_timer(0.75).timeout
	check(is_zero_approx(audio.level) and audio.players.all(func(player): return not player.playing), "the final cloud stopping fades out both layers")
	clouds.emitters[0].stop()
	start_error = start_hail(scene, 0)
	check(start_error.is_empty(), "restart hail for geometry checks: " + start_error)
	drops = first.get_node("Rain")
	var material: ShaderMaterial = drops.material_override
	var size: Vector3 = first.get_node("Volume").mesh.size
	check(material.get_shader_parameter("cloud_size") == size, "emission spans the full current cloud width and depth")
	check(is_equal_approx(drops.multimesh.mesh.radius, 0.018) and is_equal_approx(drops.multimesh.mesh.height, 0.1), "rain matches emergence droplet geometry")
	var data: Dictionary = clouds.configurations[0]
	clouds.emitters[0].stop()
	data.size = [clouds.MAX_FOOTPRINT_SIZE, 12.0, clouds.MAX_FOOTPRINT_SIZE]
	clouds.update_cloud(0)
	start_error = start_hail(scene, 0)
	drops = first.get_node("Rain")
	material = drops.material_override
	check(start_error.is_empty() and material.get_shader_parameter("cloud_size") == Vector3(clouds.MAX_FOOTPRINT_SIZE, 12, clouds.MAX_FOOTPRINT_SIZE) and drops.multimesh.instance_count <= clouds.RAIN_DEFAULTS.max_drops, "maximum footprint updates coverage without exceeding the rain budget")
	var large_counts: Array[int] = []
	for intensity in [20.0, 50.0, 100.0]:
		clouds.apply_rain({"enabled": true, "intensity": intensity, "clock": 0.0, "sound": true, "volume": 0.55})
		large_counts.append(drops.multimesh.instance_count)
	check(large_counts[0] < large_counts[1] and large_counts[1] < large_counts[2]
		and large_counts[2] == clouds.RAIN_DEFAULTS.max_drops,
		"large clouds vary their rain count across the slider while retaining the same maximum: " + str(large_counts))
	preferences.pressed.emit()
	preferences.fields.cloud_rain_max_drops.value = 32768
	check(drops.multimesh.instance_count == 32768 and clouds.rain.max_drops == 32768,
		"raising the limit applies immediately to existing large-cloud rain during playback")
	preferences.fields.cloud_rain_intensity.value = 50
	check(drops.multimesh.instance_count > 4096 and drops.multimesh.instance_count < 32768,
		"intensity still scales the larger drop budget")
	preferences.fields.cloud_rain_intensity.value = 100
	var original_position := first.global_position
	clouds.configurations[0].rain_canopy = true
	preferences.fields.cloud_rain_idle_canopy.button_pressed = true
	first.global_position.y = scene.ocean.get_node("Water").global_position.y + 100.0
	preferences.fields.cloud_rain_max_drops.value = 262144
	check(drops.multimesh.instance_count == 262144 and clouds.rain.max_drops == 262144,
		"a large high cloud can reach the new live drop limit")
	await process_frame
	await RenderingServer.frame_post_draw
	check(is_instance_valid(drops) and drops.multimesh.instance_count == 262144,
		"the 256K rain mesh remains active across a rendered frame")
	first.global_position = original_position
	clouds.emitters[0].stop()
	start_error = start_hail(scene, 0)
	check(start_error.is_empty(), "restart MIDI after moving the cloud for the high-limit test: " + start_error)
	clouds.configurations[0].rain_canopy = false
	preferences.fields.cloud_rain_idle_canopy.button_pressed = false
	preferences.fields.cloud_rain_max_drops.value = 16384
	check(drops.multimesh.instance_count == 16384, "lowering the limit immediately reduces the drop count")
	preferences.fields.cloud_rain_max_drops.value = 32768
	preferences.dialog.get_cancel_button().pressed.emit()
	clouds.apply_rain({"enabled": true, "intensity": 100.0, "clock": 0.0, "sound": true, "volume": 0.55,
		"color": [0.2, 0.7, 0.9], "opacity": 0.7, "max_drops": 32768})
	check(material.get_shader_parameter("rain_color").is_equal_approx(Vector3(0.2, 0.7, 0.9))
		and is_equal_approx(material.get_shader_parameter("rain_opacity"), 0.7)
		and drops.multimesh.instance_count == 32768 and clouds.rain.sound and clouds.rain.volume == 0.55,
		"appearance updates existing rain without changing its density or sound")
	clouds.emitters[0].stop()
	var snapshot: Dictionary = settings._snapshot(scene)
	check(settings._validate(snapshot, scene).is_empty() and snapshot.cloud_rain.enabled and snapshot.cloud_rain.intensity == 100.0
		and snapshot.cloud_rain.sound and snapshot.cloud_rain.volume == 0.55 and snapshot.cloud_rain.color == [0.2, 0.7, 0.9]
		and snapshot.cloud_rain.opacity == 0.7 and snapshot.cloud_rain.max_drops == 32768, "scene snapshot includes rain appearance, limit and ambience")
	for change in [{"enabled": 1}, {"intensity": 0.0}, {"intensity": INF}, {"clock": -1.0}, {"sound": 1}, {"volume": INF}, {"idle_canopy": 1},
			{"color": [1.0, 0.0]}, {"color": [1.0, NAN, 0.0]}, {"color": [2.0, 0.0, 0.0]}, {"opacity": -0.1}, {"opacity": INF},
			{"max_drops": 0}, {"max_drops": 262145}, {"max_drops": 262143.5}, {"max_drops": INF}]:
		var invalid: Dictionary = snapshot.duplicate(true)
		invalid.cloud_rain.merge(change, true)
		check(not settings._validate(invalid, scene).is_empty(), "invalid rain settings are rejected: " + str(change))
	var old_scene: Dictionary = snapshot.duplicate(true)
	old_scene.erase("cloud_rain")
	check(settings._validate(old_scene, scene).is_empty(), "older scene files remain valid")
	check(settings._apply(scene, old_scene, {}, {}).is_empty() and clouds.rain.enabled, "older scene files retain the current rain preference")
	var old_rain_scene: Dictionary = snapshot.duplicate(true)
	old_rain_scene.cloud_rain.erase("color")
	old_rain_scene.cloud_rain.erase("opacity")
	old_rain_scene.cloud_rain.erase("max_drops")
	check(settings._validate(old_rain_scene, scene).is_empty() and settings._apply(scene, old_rain_scene, {}, {}).is_empty()
		and clouds.rain.color == clouds.RAIN_DEFAULTS.color and clouds.rain.opacity == clouds.RAIN_DEFAULTS.opacity
		and clouds.rain.max_drops == 4096,
		"older rain settings retain the original appearance")
	check(settings._apply(scene, snapshot, {}, {}).is_empty() and clouds.rain.enabled, "scene settings restore rain")
	check(clouds.rain.color == snapshot.cloud_rain.color and clouds.rain.opacity == snapshot.cloud_rain.opacity
		and clouds.rain.max_drops == 32768, "scene restores rain appearance and limit")
	var high_limit_scene: Dictionary = snapshot.duplicate(true)
	high_limit_scene.cloud_rain.max_drops = 262144
	check(settings._validate(high_limit_scene, scene).is_empty() and settings._apply(scene, high_limit_scene, {}, {}).is_empty()
		and clouds.rain.max_drops == 262144, "scene restores the new maximum drop limit")
	check(settings._apply(scene, snapshot, {}, {}).is_empty(), "restore original rain settings after the high-limit test")
	first = clouds.objects[0]
	check(first.get_node_or_null("Rain") == null, "restoring an idle cloud does not create rain")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var sample := {"time": 0.0, "position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "fov": camera.fov, "waves": []}
	for cascade in scene.ocean.get_node("Water").parameters:
		sample.waves.append([cascade.displacement_scale, cascade.foam_amount])
	var end := sample.duplicate(true)
	end.time = 2.0
	var take := TakeFile.new()
	take.data = {"samples": [sample, end], "settings": snapshot}
	check(take.apply_at(1.0, scene).is_empty(), "replay advances captured rain")
	var expected := fposmod(float(snapshot.cloud_rain.clock) + 1.0, 86400.0)
	check(is_equal_approx(clouds.rain.clock, expected), "offline rain uses the recorded phase and take time")
	take.apply_at(0.25, scene)
	take.apply_at(1.0, scene)
	check(is_equal_approx(clouds.rain.clock, expected), "offline backward and repeated seeks are deterministic")

	var take_path := "user://cloud-rain-take-%d.json" % Time.get_ticks_usec()
	start_error = start_hail(scene, 0)
	check(start_error.is_empty(), "start hail before capture: " + start_error)
	var first_id: String = clouds.configurations[0].id
	var second_id: String = clouds.configurations[1].id
	var capture_error: String = scene.take_capture.start(take_path, scene)
	check(capture_error.is_empty(), "start a real take with rain: " + capture_error)
	if capture_error.is_empty():
		await create_timer(0.3).timeout
		clouds.emitters[0].set_paused(true)
		await create_timer(0.3).timeout
		clouds.emitters[0].set_paused(false)
		await create_timer(0.3).timeout
		start_error = start_hail(scene, 1)
		check(start_error.is_empty(), "start second cloud during capture: " + start_error)
		await create_timer(0.3).timeout
		clouds.delete_cloud(0)
		await create_timer(0.3).timeout
		clouds.emitters[0].stop()
		await create_timer(0.3).timeout
		scene.take_capture.stop()
		var captured := TakeFile.new()
		var load_error := captured.load_take(take_path, scene)
		check(load_error.is_empty(), "load the captured rain take: " + load_error)
		if load_error.is_empty():
			check(captured.data.settings.cloud_rain.enabled and captured.data.settings.cloud_rain.intensity == 100.0
				and captured.data.settings.cloud_rain.color == [0.2, 0.7, 0.9] and captured.data.settings.cloud_rain.opacity == 0.7
				and captured.data.settings.cloud_rain.max_drops == 32768,
				"a real take captures cloud rain appearance")
			var replay = load("res://waves1.tscn").instantiate()
			replay.use_preferences = false
			root.add_child(replay)
			await process_frame
			var apply_error: String = settings._apply(replay, captured.data.settings, {}, {})
			check(apply_error.is_empty(), "restore captured settings in the offline scene: " + apply_error)
			var replay_clouds = replay.get_node("Clouds")
			var changes := []
			for frame in captured.data.performance:
				if frame.has("rain_clouds"):
					changes.append(frame)
			check(changes.size() == 6, "capture records independent clouds, pause, resume, deletion, and stop")
			if changes.size() == 6:
				var expected_ids := [[first_id], [], [first_id], [first_id, second_id], [second_id], []]
				for index in changes.size():
					var instant: float = changes[index].time
					check(captured.apply_at(instant, replay).is_empty(), "replay captured rain transition %d" % index)
					for cloud_index in replay_clouds.objects.size():
						var visible: bool = replay_clouds.objects[cloud_index].get_node_or_null("Rain") != null
						check(visible == expected_ids[index].has(replay_clouds.configurations[cloud_index].id), "replay restores each hailing cloud at transition %d" % index)
					check(is_equal_approx(replay_clouds.rain.clock, fposmod(float(captured.data.settings.cloud_rain.clock) + instant, 86400.0)), "replay preserves the recorded rain phase")
				check(captured.apply_at(0.0, replay).is_empty() and replay_clouds.objects[0].get_node_or_null("Rain") != null, "backward seeking restores the initial rain state")
				var replay_material: ShaderMaterial = replay_clouds.objects[0].get_node("Rain").material_override
				check(replay_material.get_shader_parameter("rain_color").is_equal_approx(Vector3(0.2, 0.7, 0.9))
					and is_equal_approx(replay_material.get_shader_parameter("rain_opacity"), 0.7)
					and replay_clouds.objects[0].get_node("Rain").multimesh.instance_count == 32768,
					"replay renders the captured rain appearance and drop limit")
				var stale: Array = captured.data.performance.duplicate(true)
				for frame in stale:
					if frame.has("clouds") and frame.clouds.size() == 1:
						frame.erase("rain_clouds")
						break
				check(not load("res://performance_take.gd").validate(stale, captured.data.duration, replay, captured.data.settings).is_empty(), "deleted clouds cannot remain in the recorded rain state")
			var legacy: Array = captured.data.performance.duplicate(true)
			for frame in legacy:
				frame.erase("rain_clouds")
			var PerformanceTake = load("res://performance_take.gd")
			check(PerformanceTake.validate(legacy, captured.data.duration, replay, captured.data.settings).is_empty(), "older takes without rain state remain valid")
			var legacy_player = PerformanceTake.new()
			legacy_player.frames = legacy
			check(legacy_player.apply_at(0.0, replay).is_empty() and replay_clouds.objects[0].get_node_or_null("Rain") == null, "older takes do not invent a cloud hail state")
			var invalid: Array = captured.data.performance.duplicate(true)
			invalid[0].rain_clouds = ["unknown-cloud"]
			check(not PerformanceTake.validate(invalid, captured.data.duration, replay, captured.data.settings).is_empty(), "unknown rain cloud IDs are rejected")
			invalid = captured.data.performance.duplicate(true)
			invalid[0].rain_clouds = [invalid[0].rain_clouds[0], invalid[0].rain_clouds[0]]
			check(not PerformanceTake.validate(invalid, captured.data.duration, replay, captured.data.settings).is_empty(), "duplicate rain cloud IDs are rejected")
			invalid = captured.data.performance.duplicate(true)
			invalid[0].rain_clouds = "not an array"
			check(not PerformanceTake.validate(invalid, captured.data.duration, replay, captured.data.settings).is_empty(), "invalid rain state types are rejected")
			replay.queue_free()
			await process_frame
			DirAccess.remove_absolute(ProjectSettings.globalize_path(captured.audio_path))
			DirAccess.remove_absolute(ProjectSettings.globalize_path(take_path))

	# Isolate the rain against a dark background for an actual rendering check.
	clouds.apply_settings([])
	clouds.create_cloud()
	clouds.move_cloud(0, Vector3(0, 15, 20))
	first = clouds.objects[0]
	scene.get_node("Hail").begin_replay()
	clouds.set_replay_rain([clouds.configurations[0].id])
	first.get_node("Volume").hide()
	first.get_node("Light").hide()
	scene.get_node("Controls").hide()
	scene.get_node("Island").hide()
	for instrument in scene.get_node("Instruments").objects:
		instrument.hide()
	scene.ocean.get_node("Water").hide()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 1.0
	scene.mood.world.environment = environment
	camera.global_position = Vector3(0, 12, -30)
	camera.look_at(Vector3(0, 8, 20), Vector3.UP)
	clouds.apply_rain({"enabled": false, "intensity": 100.0, "clock": 0.0})
	var empty := await image()
	clouds.apply_rain({"enabled": true, "intensity": 100.0, "clock": 0.0})
	scene.preview_paused = true
	clouds.set_rain_time(0.2)
	var rendered := await image()
	var delta := difference(empty, rendered)
	print("Cloud rain pixel difference: ", delta)
	check(delta > 1.0, "enabled rain produces visible rendered droplets")
	clouds.apply_rain({"enabled": true, "intensity": 100.0, "clock": 0.2, "color": [1.0, 0.0, 0.0], "opacity": 0.0})
	var invisible := await image()
	clouds.apply_rain({"enabled": true, "intensity": 100.0, "clock": 0.2, "color": [1.0, 0.0, 0.0], "opacity": 1.0})
	var red_rain := await image()
	clouds.apply_rain({"enabled": true, "intensity": 100.0, "clock": 0.2, "color": [0.0, 0.0, 1.0], "opacity": 1.0})
	var blue_rain := await image()
	check(difference(empty, invisible) < 1.0 and difference(invisible, red_rain) > 1.0,
		"rain opacity changes the rendered droplets")
	check(difference(red_rain, blue_rain) > 1.0, "rain color changes the rendered droplets")
	clouds.apply_rain({"enabled": true, "intensity": 100.0, "clock": 0.2})
	var left := 0.0
	var right := 0.0
	for y in range(rendered.get_height()):
		for x in range(rendered.get_width()):
			var before := empty.get_pixel(x, y)
			var after := rendered.get_pixel(x, y)
			var change := absf(before.r - after.r) + absf(before.g - after.g) + absf(before.b - after.b)
			if x < rendered.get_width() / 2:
				left += change
			else:
				right += change
	check(left > 0.5 and right > 0.5, "droplets visibly cover both sides of the cloud footprint")
	check(is_equal_approx(clouds.rain.clock, 0.2), "preview pause freezes the rain clock")
	clouds.set_rain_time(0.7)
	var later := await image()
	check(difference(rendered, later) > 1.0, "droplets move and renew over time")
	clouds.set_rain_time(0.2)
	check(difference(rendered, await image()) < 1.0, "the same rain time reproduces the same droplets")
	clouds.set_rain_time(0.7)
	var saved_camera := camera.global_transform
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 26.0
	camera.global_position = Vector3(0, 60, 20)
	camera.look_at(Vector3(0, 0, 20), Vector3.FORWARD)
	clouds.apply_rain({"enabled": false, "intensity": 100.0, "clock": 0.7})
	var empty_top := await image()
	clouds.apply_rain({"enabled": true, "intensity": 100.0, "clock": 0.7})
	for angle in [0.0, 0.7]:
		clouds.configurations[0].rotation = [0.0, angle, 0.0]
		clouds.update_cloud(0)
		var top := await image()
		var counts := oval_coverage(empty_top, top, camera, first)
		print("Rain footprint pixels at rotation ", angle, ": ", counts)
		check(counts.x > 20 and counts.y < counts.x * 0.02, "rain stays within the cloud's rotated oval footprint")
		check(counts.z > counts.x * 0.1, "rain covers the outer portion of the cloud footprint")
		var sectors := angular_counts(empty_top, top, camera, first)
		var seam: int = sectors[0] + sectors[71]
		var neighbors: int = sectors[1] + sectors[2] + sectors[69] + sectors[70]
		check(seam * 2 < neighbors * 3, "rain has no concentrated zero-angle seam at rotation %.1f" % angle)
	clouds.configurations[0].rotation = [0.0, 0.0, 0.0]
	clouds.update_cloud(0)
	for rain_sample in [[8.0, 12.5], [999999.0, 86399.0]]:
		clouds.configurations[0].seed = rain_sample[0]
		clouds.update_cloud(0)
		clouds.set_rain_time(rain_sample[1])
		var sectors := angular_counts(empty_top, await image(), camera, first)
		var seam: int = sectors[0] + sectors[71]
		var neighbors: int = sectors[1] + sectors[2] + sectors[69] + sectors[70]
		check(seam * 2 < neighbors * 3, "rain has no concentrated zero-angle seam at seed %s and time %s" % rain_sample)
	clouds.configurations[0].seed = 1
	clouds.update_cloud(0)
	clouds.set_rain_time(0.7)
	var natural: Dictionary = clouds.configurations[0]
	natural.rain_canopy = true
	natural.natural_canopy = true
	clouds.update_cloud(0)
	var natural_size: Vector3 = first.get_node("Volume").mesh.size
	camera.size = natural_size.x * 1.2
	var top := await image()
	var center := camera.unproject_position(first.global_position)
	var x_axis := camera.unproject_position(first.to_global(Vector3(natural_size.x * 0.5, 0, 0))) - center
	var z_axis := camera.unproject_position(first.to_global(Vector3(0, 0, natural_size.z * 0.5))) - center
	var rain_levels := Vector3.ZERO
	var sampled_pixels := Vector3.ZERO
	for y in top.get_height():
		for x in top.get_width():
			var offset := Vector2(x + 0.5, y + 0.5) - center
			var nx := absf(offset.dot(x_axis) / x_axis.length_squared())
			var nz := absf(offset.dot(z_axis) / z_axis.length_squared())
			if nz > 0.22:
				continue
			var band := 0 if nx < 0.29 else (1 if nx < 0.60 else (2 if nx < 0.90 else -1))
			if band >= 0:
				rain_levels[band] += top.get_pixel(x, y).g
				sampled_pixels[band] += 1.0
	rain_levels /= sampled_pixels
	print("Natural canopy rain per pixel (core, skirt, edge): ", rain_levels)
	check(rain_levels.y > 0.00001 and rain_levels.y < rain_levels.x and rain_levels.z < rain_levels.y * 0.55,
		"natural rain extends beyond the hail core and tapers toward the edge")
	natural.size = [35.0, 12.0, 35.0]
	clouds.update_cloud(0)
	natural_size = first.get_node("Volume").mesh.size
	camera.size = natural_size.x * 1.2
	var intensity_images: Array[Image] = []
	var canopy_counts: Array[int] = []
	for intensity in [20.0, 50.0, 100.0]:
		clouds.apply_rain({"enabled": true, "intensity": intensity, "clock": 0.7})
		canopy_counts.append(first.get_node("Rain").multimesh.instance_count)
		intensity_images.append(await image())
	var low_pixels := difference(empty_top, intensity_images[0])
	var high_pixels := difference(empty_top, intensity_images[2])
	print("Large natural canopy rain counts: ", canopy_counts, "; visible brightness: ", low_pixels, " -> ", high_pixels)
	check(canopy_counts[0] < canopy_counts[1] and canopy_counts[1] < canopy_counts[2]
		and canopy_counts[2] <= clouds.RAIN_DEFAULTS.max_drops, "large natural canopy responds across the intensity range")
	check(high_pixels > low_pixels * 1.5, "raising intensity visibly increases rain in a large natural canopy")
	natural.size = [size.x, size.y, size.z]
	clouds.update_cloud(0)
	natural_size = first.get_node("Volume").mesh.size
	camera.size = natural_size.x * 1.2
	clouds.apply_rain({"enabled": false, "intensity": 100.0, "clock": 0.7})
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.global_position = first.global_position + Vector3.UP * 85.0
	camera.look_at(first.global_position, Vector3.FORWARD)
	first.get_node("Volume").show()
	var cloud_image := await image()
	var core := Vector2i(camera.unproject_position(first.to_global(natural_size * Vector3(0.145, -0.12, 0.145))))
	var corner := Vector2i(camera.unproject_position(first.to_global(natural_size * Vector3(0.39, -0.12, 0.39))))
	check(cloud_image.get_pixelv(core).get_luminance() > 0.03 and cloud_image.get_pixelv(corner).get_luminance() < 0.01,
		"natural cloud covers the launch core but does not fill its bounding-box corners")
	first.get_node("Volume").hide()
	natural.erase("rain_canopy")
	natural.erase("natural_canopy")
	clouds.update_cloud(0)
	clouds.apply_rain({"enabled": true, "intensity": 100.0, "clock": 0.7})
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.global_transform = saved_camera
	clouds.move_cloud(0, Vector3(200, 15, 20))
	var old_location := await image()
	var remaining := difference(empty, old_location)
	print("Rain remaining at old cloud location: ", remaining)
	check(remaining < 1.0, "moving a cloud clears rain from its old footprint")
	camera.global_position.x += 200.0
	var moved := await image()
	var moved_delta := difference(empty, moved)
	print("Rain at moved cloud location: ", moved_delta)
	check(moved_delta > 1.0, "rain follows the cloud to its new footprint")
	scene.cloud_controls._select(0)
	scene.cloud_controls.position_inputs[0].value = 400.0
	check(is_equal_approx(first.global_position.x, 400.0), "the cloud position editor moves the selected cloud")
	var editor_old := await image()
	check(difference(empty, editor_old) < 1.0, "position editor clears rain from the previous location")
	camera.global_position.x += 200.0
	var editor_new := await image()
	check(difference(empty, editor_new) > 1.0, "rain follows the position editor to the new location")
	var original_mouse_mode := Input.get_mouse_mode()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	scene.cloud_controls._start_moving()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = camera.unproject_position(first.global_position)
	scene.cloud_controls._unhandled_input(click)
	check(scene.cloud_controls.dragging, "move-in-view selects the rain cloud")
	var motion := InputEventMouseMotion.new()
	motion.position = click.position + Vector2(150, 0)
	scene.cloud_controls._unhandled_input(motion)
	var shift: Vector3 = first.global_position - Vector3(400, 15, 20)
	check(shift.length() > 1.0, "move-in-view drags the cloud")
	camera.global_position += shift
	var dragged := await image()
	var drag_delta := difference(editor_new, dragged)
	print("Rain difference after moving cloud and camera together: ", drag_delta)
	check(drag_delta < 10.0, "rain follows the cloud during move-in-view dragging")
	scene.cloud_controls._stop_moving()
	Input.set_mouse_mode(original_mouse_mode)
	scene.preview_paused = false
	check(scene.get_node("Hail").bodies.is_empty(), "decorative rain never consumes hail bodies")
	clouds.apply_rain({"enabled": false, "intensity": 100.0, "clock": 0.0})
	check(first.get_node_or_null("Rain") == null, "turning rain off frees its drop meshes")
	scene.queue_free()
	await process_frame
	var restarted = load("res://waves1.tscn").instantiate()
	restarted.preferences_path = path
	root.add_child(restarted)
	await process_frame
	check(restarted.get_node("Clouds").rain.enabled and restarted.get_node("Clouds").rain.intensity == 100.0
		and restarted.get_node("Clouds").rain.max_drops == 262144, "gear defaults survive restart")
	check(is_equal_approx(restarted.get_node("Clouds").rain.opacity, 0.7)
		and Color(restarted.get_node("Clouds").rain.color[0], restarted.get_node("Clouds").rain.color[1], restarted.get_node("Clouds").rain.color[2]).is_equal_approx(Color(0.2, 0.7, 0.9)),
		"rain appearance defaults survive restart")
	check(restarted.get_node("Clouds").objects[0].get_node_or_null("Rain") == null, "saved rain preference does not make idle clouds rain after restart")
	restarted.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Cloud rain: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
