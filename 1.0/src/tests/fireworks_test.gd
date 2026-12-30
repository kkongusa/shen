extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	_run.call_deferred()


func _image() -> Image:
	for index in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _positive_crossings(stream: AudioStreamWAV) -> int:
	var bytes := stream.data
	var first := int(stream.mix_rate * 0.25)
	var last := mini(floori(float(bytes.size()) / 2.0), first + int(stream.mix_rate * 0.5))
	var previous := bytes.decode_s16(first * 2)
	var crossings := 0
	for index in range(first + 1, last):
		var current := bytes.decode_s16(index * 2)
		if previous <= 0 and current > 0:
			crossings += 1
		previous = current
	return crossings


func _active_explosion(fireworks: Node) -> AudioStreamPlayer:
	for player in fireworks.sounds:
		if player.playing and player.stream in fireworks.explosion_sounds.values():
			return player
	return null


func _low_frequency_fraction(stream: AudioStreamWAV) -> float:
	var bytes := stream.data
	var filtered := 0.0
	var low_energy := 0.0
	var total_energy := 0.0
	for index in range(int(stream.mix_rate * 0.12), int(stream.mix_rate * 0.9)):
		var sample := float(bytes.decode_s16(index * 2)) / 32768.0
		filtered = lerpf(filtered, sample, 0.04)
		low_energy += filtered * filtered
		total_energy += sample * sample
	return low_energy / maxf(total_energy, 0.000001)


func _run() -> void:
	var scene = load("res://waves1.tscn").instantiate()
	scene.use_preferences = false
	root.add_child(scene)
	await process_frame
	var fireworks = scene.get_node("Fireworks")
	var swarm = scene.swarm
	var config: Dictionary = fireworks.DEFAULTS.duplicate(true)
	check(fireworks.validate(config).is_empty() and not fireworks.raft.visible, "fireworks are valid and disabled by default: " + fireworks.validate(config))
	check(JSON.parse_string(JSON.stringify(config, "", true, true)) == config,
		"default fireworks configuration survives the settings JSON round trip")
	for change in [{"frequency": 0.0}, {"height_variation": 1.1}, {"firing_duration": 0.0}, {"seed": NAN},
			{"cue": "missing"}, {"whistle_pitch": -12.1}, {"whistle_pitch": 12.1}, {"whistle_pitch": NAN},
			{"whistle_volume": -0.1}, {"explosion_volume": 2.1}, {"explosion_depth": 1.1}, {"explosion_tail": 0.4}]:
		var invalid := config.duplicate(true)
		invalid.merge(change, true)
		check(not fireworks.validate(invalid).is_empty(), "invalid fireworks setting is rejected: " + str(change))
	var invalid_count := config.duplicate(true)
	invalid_count.version = 3.0
	invalid_count.count = 1.5
	check(not fireworks.validate(invalid_count).is_empty(), "legacy shell counts must be integers")
	var invalid_pairs := config.duplicate(true)
	invalid_pairs.pairs[1].id = invalid_pairs.pairs[0].id
	check(not fireworks.validate(invalid_pairs).is_empty(), "duplicate pair IDs are rejected")
	invalid_pairs.pairs.clear()
	check(not fireworks.validate(invalid_pairs).is_empty(), "an empty pair list is rejected")
	var legacy := config.duplicate(true)
	for key in fireworks.POSE_KEYS:
		legacy[key] = legacy.pairs[1][key].duplicate()
	legacy.erase("pairs")
	legacy.erase("version")
	legacy.erase("style")
	legacy.erase("palette")
	legacy.erase("whistle_pitch")
	check(fireworks.validate(legacy).is_empty(), "legacy single-raft configuration remains valid")
	var upgraded: Dictionary = fireworks.upgraded(legacy)
	check(upgraded.pairs.size() == 1 and upgraded.pairs[0].raft_position == legacy.raft_position,
		"editing a legacy configuration preserves its single raft")
	config.version = 3.0
	config.enabled = true
	config.delay = 1.0
	config.count = 4
	config.volume = 0.0
	var show: Dictionary = swarm.state.show.duplicate(true)
	show.fireworks = config
	var configure_error: String = swarm.configure({"show": show})
	check(configure_error.is_empty(), "apply fireworks configuration: " + configure_error)
	check(fireworks.raft.visible and fireworks.cannon.visible, "raft and cannon are shown after applying settings")
	var panel = scene.swarm_controls
	panel._load()
	var old_show := show.duplicate(true)
	old_show.fireworks.version = 2.0
	old_show.fireworks.erase("whistle_pitch")
	for key in ["whistle_volume", "explosion_volume", "explosion_depth", "explosion_tail"]:
		old_show.fireworks.erase(key)
	var old_multi: Dictionary = old_show.fireworks.duplicate(true)
	check(swarm.configure({"show": old_show}).is_empty(), "old multi-raft settings without whistle pitch load")
	panel._load()
	check(is_equal_approx(panel.fireworks_fields.firing_duration.value, 1.33),
		"legacy shell counts initialize the editable firing window")
	check(fireworks.center_cannon("pair-1").is_empty() and swarm.state.show.fireworks.version == 2.0,
		"centering a legacy cannon preserves its scheduler and audio version")
	check(panel.fireworks_fields.whistle_pitch.value == 0.0, "old settings default to the original whistle pitch")
	check(panel.fireworks_fields.whistle_volume.value == 1.0 and panel.fireworks_fields.explosion_volume.value == 1.0,
		"old settings default to balanced relative sound levels")
	panel.fireworks_fields.whistle_pitch.value = -4.5
	panel.fireworks_fields.whistle_volume.value = 0.4
	panel.fireworks_fields.explosion_volume.value = 1.3
	panel.fireworks_fields.explosion_depth.value = 0.9
	panel.fireworks_fields.explosion_tail.value = 4.0
	old_show.fireworks = panel._fireworks_config()
	check(swarm.configure({"show": old_show}).is_empty(), "apply the whistle pitch control")
	panel._load()
	check(panel.fireworks_fields.whistle_pitch.value == -4.5, "the whistle pitch control retains its applied value")
	check(panel.fireworks_fields.explosion_tail.value == 4.0 and old_show.fireworks.version == 4.0,
		"applying older settings upgrades the explosion controls and firing window")
	check(panel.actions.apply.text == panel.fireworks_actions.apply.text and panel.duration_button.text == "Set all instrument times",
		"both show apply buttons are distinct from the instrument-time command")
	panel.fireworks_fields.explosion_depth.value = 0.8
	panel.fireworks_fields.firing_duration.value = 2.5
	panel.fireworks_actions.apply.pressed.emit()
	check(is_equal_approx(swarm.state.show.fireworks.explosion_depth, 0.8)
		and is_equal_approx(swarm.state.show.fireworks.firing_duration, 2.5),
		"the fireworks-section apply button applies the show configuration")
	panel.fireworks_fields.explosion_depth.value = 0.9
	panel.fireworks_actions.apply.pressed.emit()
	check(panel.fireworks_draft_pairs.size() == 3, "new fireworks start with three pairs")
	panel._fireworks_action("duplicate")
	check(panel.fireworks_draft_pairs.size() == 4 and panel.fireworks_selected == "pair-4",
		"duplicate stages a uniquely identified pair")
	panel.fireworks_vectors.raft_position[0].value = 123.0
	panel._fireworks_select_pair(0)
	check(panel.fireworks_draft_pairs[3].raft_position[0] == 123.0, "switching selection retains staged placement")
	panel._fireworks_select_pair(3)
	panel._fireworks_action("remove")
	check(panel.fireworks_draft_pairs.size() == 3, "remove stages deletion")
	for index in 5:
		panel._fireworks_action("add")
	check(panel.fireworks_draft_pairs.size() == fireworks.MAX_PAIRS, "pairs can be added up to the supported limit")
	panel._fireworks_action("add")
	check(panel.fireworks_draft_pairs.size() == fireworks.MAX_PAIRS, "adding beyond the pair limit is rejected")
	panel._load()
	panel._fireworks_action("layout")
	check(panel.fireworks_draft_pairs[0].raft_position != panel.fireworks_draft_pairs[2].raft_position,
		"camera-facing layout spreads the staged rafts")
	panel._fireworks_action("frame")
	check(panel.message.text.begins_with("Camera preview:"), "framing check reports projected burst coverage")
	panel._load()
	panel.fireworks_vectors.cannon_position[0].value = 7.0
	panel._fireworks_action("place")
	check(panel.fireworks_vectors.cannon_position[0].value == 0.0
		and is_equal_approx(panel.fireworks_vectors.cannon_position[1].value, 1.07),
		"place cannon immediately centers it on the raft")
	check(swarm.state.show.fireworks.pairs[0].cannon_position == [0.0, 1.07, 0.0],
		"place cannon persists without applying staged edits")
	var before: Vector3 = fireworks.cannon.global_position
	var pose: Transform3D = fireworks.raft.global_transform
	pose.origin += Vector3(12, 0, 4)
	pose.basis = Basis(Vector3.UP, PI / 2.0)
	scene.transform_tool.open_object("fireworks_raft", "pair-1")
	check(scene.transform_tool.active and scene.transform_tool.selected.node == fireworks.raft, "select the raft in the move / rotate tool")
	check(scene.transform_tool.targets.apply(scene.transform_tool.selected, pose).is_empty(), "move and rotate raft")
	check(fireworks.cannon.global_position.distance_to(before + Vector3(12, 0, 4)) < 0.001,
		"cannon follows the centered raft when moved and rotated")
	scene.transform_tool.open_object("fireworks_cannon", "pair-1")
	check(scene.transform_tool.selected.node == fireworks.cannon, "select the cannon in the move / rotate tool")
	scene.transform_tool.close_tool()
	var second_raft: Node3D = fireworks.pairs["pair-2"].raft
	var second_pose: Transform3D = second_raft.global_transform
	second_pose.origin.x += 25.0
	scene.transform_tool.open_object("fireworks_raft", "pair-2")
	check(scene.transform_tool.targets.apply(scene.transform_tool.selected, second_pose).is_empty(),
		"move the second raft independently")
	check(is_equal_approx(fireworks.raft.position.x, -63.0) and is_equal_approx(second_raft.position.x, 25.0),
		"moving one pair leaves the others in place")
	check(is_equal_approx(panel.fireworks_draft_pairs[1].raft_position[0], 25.0),
		"moving an unselected pair updates its staged placement")
	scene.transform_tool.close_tool()
	var saved_show: Dictionary = swarm.state.show.duplicate(true)
	saved_show.fireworks.version = 3.0
	saved_show.fireworks.count = 4
	check(swarm.configure({"show": saved_show}).is_empty(), "restore count-based settings for legacy regression tests")
	var edited_show := saved_show.duplicate(true)
	var added_pair: Dictionary = edited_show.fireworks.pairs[1].duplicate(true)
	added_pair.id = "pair-4"
	edited_show.fireworks.pairs.append(added_pair)
	check(swarm.configure({"show": edited_show}).is_empty() and fireworks.pairs.has("pair-4"),
		"applying a new pair creates its scene objects")
	edited_show.fireworks.pairs.remove_at(1)
	check(swarm.configure({"show": edited_show}).is_empty() and not fireworks.pairs.has("pair-2"),
		"applying pair removal removes its scene objects")
	check(swarm.configure({"show": saved_show}).is_empty(), "restore the original pairs")
	var settings: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	check(settings.swarm.show.fireworks.pairs[0].raft_position == [-63.0, 0.0, -176.0], "raft placement is saved with scene settings")
	check(settings.swarm.show.fireworks.whistle_pitch == -4.5, "whistle pitch is saved with scene settings")
	check(settings.swarm.show.fireworks.whistle_volume == 0.4 and settings.swarm.show.fireworks.explosion_volume == 1.3
		and settings.swarm.show.fireworks.explosion_depth == 0.9 and settings.swarm.show.fireworks.explosion_tail == 4.0,
		"relative levels and explosion character are saved with scene settings")
	fireworks.cue("writing")
	check(not fireworks.running, "an unselected milestone does not fire")
	fireworks.cue("home")
	check(fireworks.running and is_equal_approx(fireworks.clock, -1.0), "selected milestone arms the delay")
	var first: Array = fireworks.shots.duplicate(true)
	check(first.size() == 4 and first[0].pair_id == "pair-1" and first[1].pair_id == "pair-2"
		and first[2].pair_id == "pair-3", "global count and volley are distributed across the three pairs")
	for shot in first:
		check(shot.origin.distance_to(fireworks.pairs[shot.pair_id].cannon.global_transform * Vector3(0, 1.9, 0)) < 0.001,
			"each shell originates at its assigned cannon")
	check(first[0].launch == first[1].launch and first[1].launch == first[2].launch,
		"shells in a volley launch simultaneously")
	fireworks.advance(0.5)
	check(not fireworks.shots[0].launched, "delay is respected")
	fireworks.advance(3.0)
	var count: int = fireworks.sparks.multimesh.visible_instance_count
	var positions := []
	for index in count:
		positions.append(fireworks.sparks.multimesh.get_instance_transform(index))
	fireworks.start(swarm.state.show.fireworks, false)
	check(fireworks.shots == first, "same seed reconstructs the same salvo")
	var reordered: Dictionary = swarm.state.show.fireworks.duplicate(true)
	reordered.pairs.reverse()
	fireworks.start(reordered, false)
	check(fireworks.shots == first, "reordering stable pair IDs does not change the salvo")
	for index in 210:
		fireworks.advance(1.0 / 60.0)
	check(fireworks.sparks.multimesh.visible_instance_count == count, "fixed-step replay produces the same visible spark count")
	if fireworks.sparks.multimesh.visible_instance_count == count:
		for index in count:
			check(fireworks.sparks.multimesh.get_instance_transform(index).origin.distance_to(positions[index].origin) < 0.001,
				"fixed-step replay reproduces spark positions")
	var different: Dictionary = swarm.state.show.fireworks.duplicate(true)
	different.seed += 1
	fireworks.start(different, false)
	check(fireworks.shots[0].target != first[0].target, "the seed changes the burst distribution")
	var ring: Dictionary = different.duplicate(true)
	ring.count = 1
	ring.style = "ring"
	ring.palette = "gold"
	fireworks.start(ring, false)
	var ring_normal: Vector3 = fireworks.pairs["pair-1"].cannon.global_basis.z.normalized()
	check(Array(fireworks.shots[0].directions).all(func(direction): return absf(direction.dot(ring_normal)) <= 0.12),
		"the global ring style flattens burst directions")
	check(fireworks.shots[0].color.h >= 0.09 and fireworks.shots[0].color.h <= 0.14,
		"the global gold palette colors the burst")
	var dense: Dictionary = different.duplicate(true)
	dense.count = 12
	dense.volley_size = 1
	dense.frequency = 10.0
	dense.jitter = 0.0
	dense.volume = 1.0
	fireworks.start(dense, false)
	check(fireworks.mix_gain < 1.0, "dense overlapping volleys receive audio headroom")
	var dense_headroom: float = fireworks.mix_gain
	dense.volume = 0.2
	fireworks.start(dense, false)
	check(is_equal_approx(fireworks.mix_gain, dense_headroom), "master volume does not change automatic headroom")
	var maximum: Dictionary = different.duplicate(true)
	maximum.count = 60
	maximum.volley_size = 12
	maximum.frequency = 10.0
	maximum.jitter = 0.0
	maximum.flight = 0.5
	maximum.delay = 0.0
	maximum.volume = 0.0
	while maximum.pairs.size() < fireworks.MAX_PAIRS:
		var added: Dictionary = maximum.pairs[0].duplicate(true)
		added.id = "pair-%d" % (maximum.pairs.size() + 1)
		maximum.pairs.append(added)
	check(fireworks.validate(maximum).is_empty(), "maximum supported fireworks configuration validates")
	fireworks.start(maximum, false)
	var used := {}
	for shot in fireworks.shots:
		used[shot.pair_id] = true
	check(fireworks.shots.size() == 60 and used.size() == fireworks.MAX_PAIRS,
		"the maximum global shell count is shared across eight pairs")
	var started := Time.get_ticks_msec()
	fireworks.advance(0.95)
	check(fireworks.sparks.multimesh.visible_instance_count == 60 * fireworks.SPARKS * 3,
		"all sixty simultaneous bursts can be rendered")
	print("Eight-pair peak burst update: %d ms" % (Time.get_ticks_msec() - started))
	fireworks.advance(1000.0)
	check(fireworks.explosions == 60, "the maximum show completes every configured explosion")
	different.volume = 0.5
	different.delay = 0.0
	different.jitter = 0.0
	var no_pitch := different.duplicate(true)
	no_pitch.erase("whistle_pitch")
	fireworks.start(no_pitch, false)
	var old_whistle: PackedByteArray = fireworks.whistle_sounds[0].data
	var neutral := different.duplicate(true)
	neutral.whistle_pitch = 0.0
	fireworks.start(neutral, false)
	check(fireworks.whistle_sounds[0].data == old_whistle,
		"old settings reproduce the neutral whistle without a pitch field")
	var lower := different.duplicate(true)
	lower.whistle_pitch = -12.0
	fireworks.start(lower, false)
	var low_whistle: AudioStreamWAV = fireworks.whistle_sounds[0]
	var pitch_shots: Array = fireworks.shots.duplicate(true)
	var higher := different.duplicate(true)
	higher.whistle_pitch = 12.0
	fireworks.start(higher, false)
	var high_whistle: AudioStreamWAV = fireworks.whistle_sounds[0]
	check(_positive_crossings(high_whistle) > _positive_crossings(low_whistle) * 2,
		"raising whistle pitch increases its measured oscillation frequency")
	check(high_whistle.data.size() == low_whistle.data.size() and fireworks.shots == pitch_shots,
		"whistle pitch does not change flight duration or the salvo")
	fireworks.start(higher, false)
	check(fireworks.whistle_sounds[0].data == high_whistle.data, "adjusted whistle pitch is deterministic")
	fireworks.start(different, false)
	fireworks.advance(0.01)
	check(fireworks.sounds.any(func(player): return player.playing and player.stream in fireworks.whistle_sounds), "launch plays synthesized whistle")
	check(fireworks.sounds.any(func(player): return player.playing and player.stream in fireworks.whistle_sounds and is_equal_approx(player.pitch_scale, 1.0)), "launch whistle does not lower pitch to fit the rise time")
	check(is_equal_approx(float(fireworks.whistle_sounds[0].data.size()) / 2.0 / fireworks.RATE, float(different.flight)), "whistle duration follows flight time")
	var whistle: PackedByteArray = fireworks.whistle_sounds[0].data
	fireworks.start(different, false)
	check(fireworks.whistle_sounds[0].data == whistle, "whistle generation is repeatable with the same seed")
	fireworks.advance(0.01)
	fireworks.set_audio_paused(true)
	check(fireworks.sounds.any(func(player): return player.stream_paused), "holding the show pauses fireworks audio")
	fireworks.set_audio_paused(false)
	check(fireworks.sounds.all(func(player): return not player.stream_paused), "resuming the show resumes fireworks audio")
	fireworks.advance(different.flight)
	check(_active_explosion(fireworks) != null, "explosion plays the new synthesized boom")
	fireworks.stop()
	check(not fireworks.running and fireworks.sparks.multimesh.visible_instance_count == 0, "stop clears the effect")
	var audio_config := different.duplicate(true)
	audio_config.count = 1
	audio_config.flight = 0.5
	audio_config.radius_variation = 0.0
	audio_config.radius = 4.0
	audio_config.volume = 0.2
	audio_config.whistle_volume = 0.0
	audio_config.explosion_volume = 1.0
	audio_config.explosion_tail = 2.0
	fireworks.start(audio_config, false)
	fireworks.advance(0.01)
	check(fireworks.sounds.all(func(player): return not player.playing), "whistle level zero mutes the launch")
	fireworks.advance(0.5)
	var small_boom := _active_explosion(fireworks)
	check(small_boom != null, "the small burst produces an explosion")
	var small_level := db_to_linear(small_boom.volume_db) if small_boom != null else 0.0
	var small_stream: AudioStreamWAV = small_boom.stream as AudioStreamWAV if small_boom != null else null
	var small_sample: PackedByteArray = small_stream.data if small_stream != null else PackedByteArray()
	audio_config.radius = 36.0
	fireworks.start(audio_config, false)
	fireworks.advance(0.51)
	var large_boom := _active_explosion(fireworks)
	check(large_boom != null, "the large burst produces an explosion")
	var large_level := db_to_linear(large_boom.volume_db) if large_boom != null else 0.0
	var large_stream: AudioStreamWAV = large_boom.stream as AudioStreamWAV if large_boom != null else null
	check(large_stream != null and large_level > small_level * 1.8 and large_stream.data != small_sample,
		"larger bursts use a louder, different explosion sound")
	audio_config.volume = 0.8
	fireworks.start(audio_config, false)
	fireworks.advance(0.51)
	var louder_boom := _active_explosion(fireworks)
	check(louder_boom != null and is_equal_approx(db_to_linear(louder_boom.volume_db), large_level * 4.0),
		"master volume scales the explosion")
	audio_config.volume = 0.2
	audio_config.radius = 4.0
	audio_config.explosion_volume = 0.5
	fireworks.start(audio_config, false)
	fireworks.advance(0.51)
	var quieter_boom := _active_explosion(fireworks)
	check(quieter_boom != null and is_equal_approx(db_to_linear(quieter_boom.volume_db), small_level * 0.5),
		"the explosion level independently scales the burst")
	audio_config.volume = 0.2
	audio_config.whistle_volume = 1.0
	audio_config.explosion_volume = 0.0
	fireworks.start(audio_config, false)
	fireworks.advance(0.01)
	check(fireworks.sounds.any(func(player): return player.playing and player.stream in fireworks.whistle_sounds),
		"whistle level is independent of the explosion level")
	var quiet_whistles: Array = fireworks.sounds.filter(func(player): return player.playing)
	var quiet_whistle_level := db_to_linear(quiet_whistles[0].volume_db) if not quiet_whistles.is_empty() else 0.0
	audio_config.whistle_volume = 0.5
	fireworks.start(audio_config, false)
	fireworks.advance(0.01)
	var half_whistles: Array = fireworks.sounds.filter(func(player): return player.playing)
	check(not half_whistles.is_empty() and is_equal_approx(db_to_linear(half_whistles[0].volume_db), quiet_whistle_level * 0.5),
		"the whistle level independently scales the launch")
	audio_config.whistle_volume = 1.0
	audio_config.volume = 0.4
	fireworks.start(audio_config, false)
	fireworks.advance(0.01)
	var loud_whistles: Array = fireworks.sounds.filter(func(player): return player.playing)
	check(not loud_whistles.is_empty() and is_equal_approx(db_to_linear(loud_whistles[0].volume_db), quiet_whistle_level * 2.0),
		"master volume also scales the whistle")
	fireworks.advance(0.5)
	check(_active_explosion(fireworks) == null, "explosion level zero mutes the burst")
	audio_config.volume = 0.2
	audio_config.whistle_volume = 0.0
	audio_config.explosion_volume = 1.0
	audio_config.count = 3
	audio_config.radius_variation = 0.8
	fireworks.start(audio_config, false)
	var largest := 0.0
	for shot in fireworks.shots:
		largest = maxf(largest, float(shot.radius))
	fireworks.advance(0.51)
	var volley_boom := _active_explosion(fireworks)
	check(volley_boom != null and is_equal_approx(db_to_linear(volley_boom.volume_db),
		audio_config.volume * fireworks.mix_gain * fireworks._boom_gain(largest)),
		"simultaneous bursts use the largest shell's sound level")
	audio_config.count = 1
	audio_config.radius_variation = 0.0
	audio_config.explosion_depth = 0.1
	fireworks.start(audio_config, false)
	var shallow_sample: PackedByteArray = fireworks.explosion_sounds[fireworks._boom_class(audio_config.radius)].data
	audio_config.explosion_depth = 0.9
	fireworks.start(audio_config, false)
	var deeper_stream: AudioStreamWAV = fireworks.explosion_sounds[fireworks._boom_class(audio_config.radius)]
	check(deeper_stream.data != shallow_sample and deeper_stream.data.size() == shallow_sample.size(),
		"explosion depth changes the sound without changing its duration")
	audio_config.explosion_tail = 4.0
	fireworks.start(audio_config, false)
	var deep_stream: AudioStreamWAV = fireworks.explosion_sounds[fireworks._boom_class(audio_config.radius)]
	check(deep_stream.data.size() == int(4.0 * fireworks.RATE) * 2,
		"rumble length changes the synthesized sound duration")
	var boom_class: int = fireworks._boom_class(audio_config.radius)
	var reproduced: AudioStreamWAV = fireworks._explosion(4.0, 0.9, fireworks.BOOM_SIZES[boom_class],
		int(audio_config.seed) + boom_class * 3571)
	check(deep_stream.data == reproduced.data, "explosion audio is deterministic for offline rendering")
	var legacy_boom: AudioStreamWAV = fireworks._sound(true)
	var deep_boom: AudioStreamWAV = fireworks._explosion(2.0, 0.9, 75.0, 4721)
	var old_bass := _low_frequency_fraction(legacy_boom)
	var new_bass := _low_frequency_fraction(deep_boom)
	check(new_bass > old_bass * 1.15,
		"the new large explosion emphasizes low frequencies (old %.3f, new %.3f)" % [old_bass, new_bass])
	fireworks.advance(4.0)
	check(fireworks.running, "the effect waits for a longer explosion tail")
	fireworks.advance(0.6)
	check(not fireworks.running, "the effect finishes after the explosion tail")
	audio_config.volume = 0.0
	audio_config.explosion_volume = 1.0
	fireworks.start(audio_config, false)
	fireworks.advance(0.51)
	check(fireworks.sounds.all(func(player): return not player.playing), "master volume zero mutes both effects")
	old_multi.volume = 0.5
	old_multi.delay = 0.0
	old_multi.jitter = 0.0
	fireworks.start(old_multi, false)
	fireworks.advance(float(old_multi.flight) + 0.01)
	check(fireworks.sounds.any(func(player): return player.playing and player.stream == fireworks.burst_sound),
		"old multi-raft recordings retain the original explosion sound")
	var legacy_show: Dictionary = swarm.state.show.duplicate(true)
	var current_show := legacy_show.duplicate(true)
	legacy.enabled = true
	legacy.volume = 0.5
	legacy.delay = 0.0
	legacy.jitter = 0.0
	legacy.count = 2
	legacy_show.fireworks = legacy
	check(swarm.configure({"show": legacy_show}).is_empty(), "load legacy fireworks")
	check(fireworks.center_cannon("pair-1").is_empty() and not swarm.state.show.fireworks.has("version"),
		"centering a version-one cannon preserves its legacy configuration")
	fireworks.start(legacy, false)
	var legacy_shots: Array = fireworks.shots.duplicate(true)
	fireworks.advance(0.01)
	check(fireworks.sounds.any(func(player): return player.playing and player.stream == fireworks.launch_sound and is_equal_approx(player.pitch_scale, 1.5 / float(legacy.flight))), "legacy takes keep the original launch audio")
	fireworks.start(legacy, false)
	check(fireworks.shots == legacy_shots and not fireworks.shots[0].has("pair_id"), "legacy scheduler remains reproducible")
	fireworks.stop()
	check(swarm.configure({"show": current_show}).is_empty(), "restore multi-raft show after legacy replay")
	var performance = preload("res://performance_take.gd").new()
	performance.capture(0.0, scene)
	fireworks.start(swarm.state.show.fireworks, false)
	fireworks.advance(1.0)
	performance.capture(1.0, scene)
	fireworks.advance(1.0)
	performance.capture(2.0, scene)
	var expected_count: int = fireworks.sparks.multimesh.visible_instance_count
	var expected_position: Vector3 = fireworks.sparks.multimesh.get_instance_transform(0).origin
	fireworks.stop()
	performance.capture(3.0, scene)
	check(preload("res://performance_take.gd").validate(performance.frames, 3.0, scene, settings).is_empty(),
		"captured fireworks performance validates")
	check(performance.apply_at(2.0, scene).is_empty(), "seek a captured fireworks take")
	check(fireworks.sparks.multimesh.visible_instance_count == expected_count
		and fireworks.sparks.multimesh.get_instance_transform(0).origin.distance_to(expected_position) < 0.001,
		"captured take recreates the same fireworks at the recorded time")
	check(performance.apply_at(0.0, scene).is_empty() and not fireworks.running,
		"seeking backward before the cue clears fireworks")
	check(performance.apply_at(2.0, scene).is_empty() and fireworks.sparks.multimesh.visible_instance_count == expected_count,
		"seeking forward reconstructs the fireworks again")
	fireworks.stop()
	check(swarm.apply_settings(swarm.settings_snapshot()).is_empty(), "exit legacy replay before editing")
	var window: Dictionary = swarm.state.show.fireworks.duplicate(true)
	window.version = 4.0
	window.firing_duration = 5.0
	window.volley_size = 2
	window.frequency = 2.0
	window.jitter = 0.75
	window.delay = 0.0
	window.flight = 1.0
	window.volume = 0.3
	window.explosion_tail = 5.0
	window.erase("count")
	check(fireworks.validate(window).is_empty(), "a firing-window show validates")
	fireworks.start(window, false)
	var window_shots: Array = fireworks.shots.duplicate(true)
	check(window_shots.size() > 2 and window_shots.size() == fireworks.scheduled_explosions,
		"the scheduler records all generated shells")
	var previous_launch := -1.0
	for index in range(0, window_shots.size(), int(window.volley_size)):
		var launch: float = window_shots[index].launch
		check(launch >= 0.0 and launch < window.firing_duration
			and window_shots[index + 1].launch == launch, "each volley launches inside the firing window")
		if previous_launch >= 0.0:
			var interval := launch - previous_launch
			check(interval >= 0.125 - 0.00001 and interval <= 0.875 + 0.00001,
				"random volley intervals stay within the configured distribution")
		previous_launch = launch
	fireworks.start(window, false)
	check(fireworks.shots == window_shots, "firing-window schedules are reproducible for a seed")
	var changed_seed := window.duplicate(true)
	changed_seed.seed += 1
	fireworks.start(changed_seed, false)
	check(fireworks.shots[2].launch != window_shots[2].launch, "another seed changes the volley intervals")
	fireworks.start(window, false)
	fireworks.advance(window.firing_duration, false)
	check(fireworks.running and fireworks.shots.all(func(shot): return shot.launched),
		"launches finish at the window while the finale remains active")
	var remaining: float = fireworks.duration - fireworks.clock
	fireworks.advance(remaining - 0.001, false)
	check(fireworks.running and fireworks.sparks.multimesh.visible_instance_count > 0
		and is_equal_approx(fireworks.burst_lifetime, 5.0), "the last embers last through the longer rumble")
	fireworks.advance(0.002, false)
	check(not fireworks.running and fireworks.explosions == window_shots.size(),
		"the finale finishes after all scheduled explosions and embers")
	var long_window := window.duplicate(true)
	long_window.firing_duration = 120.0
	long_window.frequency = 0.5
	long_window.volley_size = 3
	long_window.jitter = 1.0
	long_window.volume = 0.0
	check(fireworks.validate(long_window).is_empty(), "a two-minute randomized show fits the shell budget")
	fireworks.start(long_window, false)
	check(fireworks.shots.size() > 60 and fireworks.sparks.multimesh.instance_count < fireworks.shots.size() * (12 + fireworks.SPARKS * 3),
		"long shows allocate sprites for peak overlap rather than all scheduled shells")
	var excessive := long_window.duplicate(true)
	excessive.firing_duration = 100.0
	excessive.frequency = 1.0
	excessive.volley_size = 12
	excessive.jitter = 0.0
	check(fireworks.validate(excessive).is_empty(), "exactly 1,200 scheduled shells are accepted")
	excessive.firing_duration = 101.0
	check(fireworks.validate(excessive).contains("1200"), "schedules over 1,200 shells are rejected explicitly")
	var sparse := long_window.duplicate(true)
	sparse.firing_duration = 8.0
	sparse.frequency = 0.1
	sparse.jitter = 0.0
	sparse.flight = 0.5
	fireworks.start(sparse, false)
	check(fireworks.shots.size() == 3 and is_equal_approx(fireworks.duration, 8.0),
		"a sparse show remains active until the firing window closes")
	fireworks.advance(7.0, false)
	check(fireworks.running and fireworks.sparks.multimesh.visible_instance_count == 0,
		"the window can remain open after the last embers fade")
	fireworks.advance(1.0, false)
	check(not fireworks.running, "a sparse show ends when its window closes")
	fireworks.stop()
	var window_show: Dictionary = swarm.state.show.duplicate(true)
	window_show.fireworks = window
	check(swarm.configure({"show": window_show}).is_empty(), "apply firing-window settings")
	var window_settings: Dictionary = scene.SettingsFile.new()._snapshot(scene)
	check(window_settings.swarm.show.fireworks.firing_duration == 5.0,
		"the firing window persists in scene settings")
	var window_take = preload("res://performance_take.gd").new()
	window_take.capture(0.0, scene)
	fireworks.start(window, false)
	fireworks.advance(2.0, false)
	window_take.capture(2.0, scene)
	var window_visible: int = fireworks.sparks.multimesh.visible_instance_count
	var window_position: Vector3 = fireworks.sparks.multimesh.get_instance_transform(0).origin
	fireworks.stop()
	check(preload("res://performance_take.gd").validate(window_take.frames, 2.0, scene, window_settings).is_empty(),
		"a firing-window take validates")
	check(window_take.apply_at(2.0, scene).is_empty()
		and fireworks.sparks.multimesh.visible_instance_count == window_visible
		and fireworks.sparks.multimesh.get_instance_transform(0).origin.distance_to(window_position) < 0.001,
		"take seeking reconstructs a firing-window show")
	fireworks.stop()
	check(swarm.apply_settings(swarm.settings_snapshot()).is_empty(), "exit firing-window replay before editing")
	check(swarm.configure({"show": current_show}).is_empty(), "restore the legacy regression show")
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.set_process(false)
	camera.set_physics_process(false)
	camera.global_position = Vector3(-63, 45, 20)
	camera.look_at(Vector3(-63, 80, -176))
	camera.current = true
	scene.get_node("Controls").hide()
	var visual: Dictionary = swarm.state.show.fireworks.duplicate(true)
	visual.count = 1
	visual.height_variation = 0.0
	visual.spread = 0.0
	visual.delay = 0.0
	visual.flight = 1.0
	visual.volume = 0.0
	var dark := await _image()
	fireworks.start(visual, false)
	fireworks.advance(1.65)
	var bright := await _image()
	var changed := 0
	for index in fireworks.sparks.multimesh.visible_instance_count:
		var point: Vector3 = fireworks.sparks.multimesh.get_instance_transform(index).origin
		var pixel := Vector2i(camera.unproject_position(point))
		if pixel.x < 0 or pixel.y < 0 or pixel.x >= bright.get_width() or pixel.y >= bright.get_height():
			continue
		var a := dark.get_pixelv(pixel)
		var b := bright.get_pixelv(pixel)
		if b.r + b.g + b.b > a.r + a.g + a.b + 0.08:
			changed += 1
	check(changed >= 10, "fireworks produce visible pixels through the real camera (%d bright spark samples)" % changed)
	fireworks.stop()
	scene.queue_free()
	await process_frame
	if failures == 0:
		print("Fireworks tests passed.")
	quit(1 if failures else 0)
