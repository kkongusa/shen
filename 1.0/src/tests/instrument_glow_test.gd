extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func ticks(count: int) -> void:
	for index in count:
		await physics_frame
		await process_frame


func finish_motion(motion: Node) -> void:
	for index in 180:
		if not motion.is_active():
			return
		await ticks(1)
	check(false, "glow test motion finishes")


func same_settings(a: Dictionary, b: Dictionary) -> bool:
	if a.mode != b.mode:
		return false
	for key in ["energy", "tint", "fade_seconds"]:
		if not is_equal_approx(a[key], b[key]):
			return false
	return Color(a.color[0], a.color[1], a.color[2]).is_equal_approx(Color(b.color[0], b.color[1], b.color[2]))


func piano_texture(piano: Node) -> void:
	var panel: MeshInstance3D = piano.get_node("CabinetLowerPanel")
	var original: StandardMaterial3D = panel.material_override
	var saved: Dictionary = piano.glow.settings.duplicate(true)
	var config: Dictionary = saved.duplicate(true)
	config.mode = "always"
	config.color = [1.0, 1.0, 1.0]
	config.energy = 2.0
	var viewport := SubViewport.new()
	viewport.size = Vector2i(256, 128)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	environment.environment.tonemap_mode = Environment.TONE_MAPPER_REINHARDT
	viewport.add_child(environment)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 8.0
	camera.position.z = 20.0
	viewport.add_child(camera)
	var surface := MeshInstance3D.new()
	surface.mesh = panel.mesh
	viewport.add_child(surface)
	for blend in [0.0, 1.0]:
		config.tint = blend
		check(piano.glow.configure(config).is_empty(), "enable textured piano glow")
		var material: StandardMaterial3D = panel.material_override
		check(material.albedo_texture == original.albedo_texture and material.emission_texture == original.albedo_texture and material.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY, "piano emission retains the wood grain at blend " + str(blend))
		surface.material_override = material
		await ticks(3)
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		var darkest := 1.0
		var brightest := 0.0
		for y in range(32, 96):
			for x in range(48, 208):
				var brightness := image.get_pixel(x, y).get_luminance()
				darkest = minf(darkest, brightness)
				brightest = maxf(brightest, brightness)
		print("Piano glow wood-grain contrast (blend %.1f): %.3f (%.3f..%.3f)" % [blend, brightest - darkest, darkest, brightest])
		check(brightest > 0.02 and brightest - darkest > 0.05, "piano wood grain stays visible without external lighting at blend " + str(blend))
	check(piano.glow.configure(saved).is_empty() and panel.material_override == original and original.emission_texture == null, "disabling piano glow restores the untouched original wood material")
	viewport.queue_free()
	await process_frame


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	var prefix := "user://instrument-glow-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	scene.preferences_path = prefix + ".cfg"
	root.add_child(scene)
	await process_frame
	scene.island_controls.enabled.button_pressed = false
	scene.ocean.get_node("Water").map_size = 128
	scene.ocean.get_node("Water/WaterSprayEmitter").hide()
	scene.ambient_volume_slider.value = 0.0
	var manager = scene.get_node("Instruments")
	var editor = scene.xylophone_controls
	var mallet = manager.get_instrument("xylophone")
	check(mallet.set_enabled(true).is_empty(), "build mallet")
	check(mallet.glow.settings.mode == "off" and mallet.glow.bindings.is_empty(), "glow is opt-in without altering original materials")
	var receivers: Array = [mallet, manager.get_instrument("drum")]
	for kind in ["piano", "drum_kit"]:
		var result: Dictionary = manager.create_instrument(kind)
		check(not result.has("error"), "create " + kind + " for glow")
		if result.has("instrument"):
			receivers.append(result.instrument)
	for index in receivers.size():
		var receiver = receivers[index]
		check(receiver.set_enabled(true).is_empty(), "enable " + receiver.instrument_type)
		receiver.move_receiver(Vector3(index * 70, 5, 0))
		receiver.emergence.droplet_amount = 0
		var config: Dictionary = manager.Glow.DEFAULTS.duplicate(true)
		config.mode = "emergence"
		config.fade_seconds = 0.0
		check(receiver.glow.configure(config).is_empty(), "configure automatic glow")
		check(receiver.emergence.prepare_submerged().is_empty() and receiver.glow.bindings.is_empty(), "prepared submerged instruments are dark")
		check(receiver.emergence.rise(0.3).is_empty() and receiver.glow.strength() == 1.0 and not receiver.glow.bindings.is_empty(), "rise immediately illuminates " + receiver.instrument_type)
		for binding in receiver.glow.bindings:
			check(binding.mesh.material_override == binding.material and binding.material != binding.original and binding.material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED, "glow keeps opaque per-instance materials")
		await finish_motion(receiver.emergence)
		check(receiver.glow.strength() == 1.0, "surfaced instruments stay lit")
		if receiver.instrument_type == "drum":
			receiver._rebuild()
			await ticks(1)
			check(receiver.glow.bindings.size() == 1 and receiver.glow.bindings[0].mesh.get_parent() == receiver.body, "rebuilt geometry gets fresh glow materials")
		check(receiver.emergence.lower(0.3).is_empty() and receiver.glow.strength() == 1.0, "lowering retains glow")
		await finish_motion(receiver.emergence)
		check(receiver.glow.strength() == 0.0 and receiver.glow.bindings.is_empty(), "fully lowered instruments restore original materials")
	await piano_texture(receivers[2])
	var data: Dictionary = mallet.glow.settings.duplicate(true)
	data.fade_seconds = 0.5
	check(mallet.glow.configure(data).is_empty() and mallet.emergence.rise(1.0).is_empty(), "start gradual glow")
	await ticks(8)
	var level: float = mallet.glow.strength()
	check(level > 0.0 and level < 1.0, "glow fades in during rise")
	scene._toggle_preview_pause()
	await ticks(4)
	check(mallet.glow.strength() == level, "preview pause freezes glow fade")
	scene._toggle_preview_pause()
	var moving: Array = manager.settings_snapshot()
	mallet.emergence.cancel()
	check(mallet.glow.strength() == 1.0, "cancelled partial emergence remains illuminated")
	scene.get_node("Hail").replaying = true
	check(manager.apply_settings(moving).is_empty() and is_equal_approx(mallet.glow.strength(), level), "replay restores exact glow timing")
	check(not mallet.glow.configure(data).is_empty(), "replay rejects live glow changes")
	scene.get_node("Hail").replaying = false
	check(manager.apply_settings(moving).is_empty() and mallet.glow.strength() == 1.0, "loading a partial emergence holds an illuminated pose")
	check(mallet.emergence.lower(1.0).is_empty(), "lower a glowing instrument with a fade")
	await ticks(8)
	check(mallet.glow.strength() == 1.0, "lowering retains full glow before the final fade")
	await ticks(32)
	check(mallet.glow.strength() > 0.0 and mallet.glow.strength() < 1.0, "glow fades out near the end of lowering")
	await finish_motion(mallet.emergence)
	check(mallet.glow.bindings.is_empty(), "fade completion restores original materials")
	data.mode = "always"
	data.energy = 3.0
	data.tint = 1.0
	data.color = [0.2, 0.5, 1.0]
	check(mallet.glow.configure(data).is_empty(), "always-on glow supports color and energy")
	check(mallet.emergence.state == "submerged" and mallet.glow.strength() == 1.0, "always-on mode illuminates a fully submerged instrument")
	check(receivers[1].glow.bindings.is_empty(), "one instance's glow does not affect another")
	var binding: Dictionary = {}
	for item in mallet.glow.bindings:
		if mallet.materials.has(item.original):
			binding = item
			break
	var source: StandardMaterial3D = binding.original
	source.emission_enabled = true
	source.emission = Color(0.1, 0.2, 0.3)
	source.emission_energy_multiplier = 4.0
	mallet.glow.refresh()
	var expected: Color = (source.emission.srgb_to_linear() * 4.0 + Color(0.2, 0.5, 1.0).srgb_to_linear() * 3.0).linear_to_srgb()
	expected.a = 1.0
	check(binding.material.emission.is_equal_approx(expected) and source.emission_energy_multiplier == 4.0 and mallet.materials.has(source), "glow adds to hit flashes without modifying their source or recorded energy: expected %s, got %s" % [expected, binding.material.emission])
	mallet.clear_hail()
	mallet.glow.refresh()
	expected = (Color(0.2, 0.5, 1.0).srgb_to_linear() * 3.0).linear_to_srgb()
	expected.a = 1.0
	check(binding.material.emission.is_equal_approx(expected), "clearing hit flashes preserves configured glow: " + str(binding.material.emission))
	editor.select_instance(mallet.instrument_id)
	editor.glow_inputs.energy.value = 0.01
	expected = (Color(0.2, 0.5, 1.0).srgb_to_linear() * 0.01).linear_to_srgb()
	expected.a = 1.0
	check(is_equal_approx(mallet.glow.settings.energy, 0.01) and binding.material.emission.is_equal_approx(expected), "brightness control applies 0.01 without rounding away faint emission")
	editor.glow_inputs.energy.value += editor.glow_inputs.energy.step
	check(is_equal_approx(mallet.glow.settings.energy, 0.02), "brightness control increments faint glow by 0.01")
	editor.glow_inputs.energy.value = 4.0
	editor.glow_mode.item_selected.emit(1)
	editor.glow_color.color_changed.emit(Color(0.3, 0.6, 0.9))
	check(mallet.glow.settings.energy == 4.0 and mallet.glow.settings.mode == "emergence" and Color(mallet.glow.settings.color[0], mallet.glow.settings.color[1], mallet.glow.settings.color[2]).is_equal_approx(Color(0.3, 0.6, 0.9)), "native controls edit only the selected instrument")
	editor.dialog.show()
	var field: LineEdit = editor.glow_inputs.energy.get_line_edit()
	field.grab_focus()
	await ticks(1)
	field.text = "6.5"
	editor.select_instance(receivers[1].instrument_id)
	check(mallet.glow.settings.energy == 6.5 and receivers[1].glow.settings.energy == 2.0, "switching instruments commits typed glow only to its original instance")
	editor.dialog.hide()
	editor.select_instance(mallet.instrument_id)
	editor.glow_inputs.energy.value = 0.01
	var saved: Array = manager.settings_snapshot()
	check(manager.validate_settings(saved).is_empty(), "glow snapshot validates")
	check(manager.apply_settings(saved).is_empty() and is_equal_approx(mallet.glow.settings.energy, 0.01), "scene restoration retains faint glow without rounding")
	scene.general_settings.default_buttons.instrument.pressed.emit()
	var defaults: Dictionary = preload("res://preferences_file.gd").new().load_preferences(scene.preferences_path)
	check(same_settings(defaults.menus.instruments[0].glow, mallet.glow.settings), "menu defaults retain glow settings")
	var legacy: Array = saved.duplicate(true)
	for item in legacy:
		item.erase("glow")
	check(manager.apply_settings(legacy).is_empty() and mallet.glow.settings == manager.Glow.DEFAULTS, "old scenes restore unmodified glow-off appearance")
	for key in ["energy", "tint", "fade_seconds"]:
		for value in [NAN, INF, -1.0, 1000.0, "bright"]:
			var invalid: Array = saved.duplicate(true)
			invalid[0].glow[key] = value
			check(not manager.apply_settings(invalid).is_empty() and mallet.glow.settings.mode == "off", "invalid glow settings fail atomically")
	for color in [null, [1.0, 0.0], [1.0, NAN, 0.0], [1.0, -0.1, 0.0], [1.0, "blue", 0.0]]:
		var invalid: Array = saved.duplicate(true)
		invalid[0].glow.color = color
		check(not manager.validate_settings(invalid).is_empty(), "reject malformed glow colors")
	check(manager.apply_settings(saved).is_empty(), "restore glow for lock checks")
	scene.ensemble_preview_active = true
	check(not mallet.glow.configure(data).is_empty(), "preview locks glow configuration")
	scene.ensemble_preview_active = false
	var capture_error: String = scene.take_capture.start(ProjectSettings.globalize_path(prefix + ".json"), scene)
	check(capture_error.is_empty(), "start real capture with glow")
	if capture_error.is_empty():
		check(not mallet.glow.configure(data).is_empty(), "capture locks glow configuration")
		await ticks(4)
		scene.take_capture.stop()
		var take = preload("res://take_file.gd").new()
		check(take.load_take(ProjectSettings.globalize_path(prefix + ".json"), scene).is_empty(), "glow-enabled take validates")
		var replay = load("res://waves1.tscn").instantiate()
		replay.use_preferences = false
		root.add_child(replay)
		await process_frame
		check(take.apply_at(0.0, replay).is_empty() and same_settings(replay.get_node("Instruments").get_instrument(mallet.instrument_id).glow.settings, mallet.glow.settings), "faithful take replay retains glow settings")
		replay.queue_free()
		await process_frame
		DirAccess.remove_absolute(ProjectSettings.globalize_path(prefix + ".json"))
		DirAccess.remove_absolute(take.audio_path)
	DirAccess.remove_absolute(scene.preferences_path)
	scene.queue_free()
	await process_frame
	print("Instrument glow: ", "PASS" if failures == 0 else "%d failures" % failures)
	quit(int(failures != 0))
