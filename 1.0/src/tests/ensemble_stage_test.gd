extends SceneTree

const Stage = preload("res://ensemble_stage.gd")
var failures := 0

class FlatGround:
	extends Node3D

	func ground_at(_point: Vector2) -> Vector2:
		return Vector2(45.0, 0.0)

class ShallowGround:
	extends Node3D
	func ground_at(_point: Vector2) -> Vector2:
		return Vector2(-2.0, 0.0)

class ShoreGround:
	extends Node3D
	func ground_at(point: Vector2) -> Vector2:
		return Vector2(-2.0 if point.x < 100.0 else -50.0, 0.0)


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
	scene.island_controls.enabled.button_pressed = false
	scene.ocean.get_node("Water").map_size = 128
	var instruments = scene.get_node("Instruments")
	var mallet = instruments.get_instrument("xylophone")
	check(mallet.set_enabled(true).is_empty(), "enable mallet")
	var kit: Dictionary = instruments.create_instrument("drum_kit")
	var second: Dictionary = instruments.create_instrument("mallet")
	if kit.has("error") or second.has("error"):
		check(false, "create the ensemble instruments")
		quit(1)
		return
	var players: Array[Node3D] = [mallet, kit.instrument, second.instrument]
	for i in players.size():
		players[i].global_position = Vector3(-50 + i * 50, 15 + i * 2, -10)
		players[i].rotation_degrees = Vector3(4, i * 13, 3)
		players[i].scale = Vector3.ONE * (1.0 + i * 0.1)
	var clouds = scene.get_node("Clouds")
	var ci: int = clouds.create_cloud()
	clouds.move_cloud(ci, Vector3(0, 25, 60))
	var conductor = clouds.conductors[ci]
	check(conductor.set_enabled(true).is_empty(), "enable conductor without a MIDI file")
	for player in players:
		var mi: int = clouds.create_cloud()
		var musician: Node = clouds.emitters[mi]
		check(musician.set_target(player.instrument_id).is_empty() and musician.fit_above_instrument().is_empty(), "configure musician cloud")
		check(conductor.set_route(clouds.configurations[mi].id, [0], [0], true, 125).is_empty(), "assign musician with timing/filter settings")
	var duplicate: int = clouds.create_cloud()
	check(clouds.emitters[duplicate].set_target(mallet.instrument_id).is_empty() and clouds.emitters[duplicate].fit_above_instrument().is_empty(),
		"configure a second cloud sharing one instrument")
	check(conductor.set_route(clouds.configurations[duplicate].id, [1], [], true, -50).is_empty(), "assign shared instrument")
	var decoration: Dictionary = clouds.FIGURINE_DEFAULTS.duplicate(true)
	decoration.asset = "buddha_conductor"
	decoration.position = [1.0, 0.0, -1.0]
	check(clouds.set_figurine(ci, decoration).is_empty(), "decorate conductor")
	var original: Array = players.map(func(player): return player.global_transform)
	var original_clouds: Array = clouds.settings_snapshot()
	var settings: Dictionary = Stage.DEFAULTS.duplicate()
	var plan := Stage.prepare(scene, conductor, settings)
	check(not plan.has("error") and plan.recommendation.is_empty(), "prepare a safe arc")
	if plan.has("error"):
		printerr(plan.error)
		quit(1)
		return
	check(plan.items.size() == 3 and conductor.routes.size() == 4, "shared instrument is arranged once while keeping all musician clouds")
	check(players.map(func(player): return player.global_transform) == original and clouds.settings_snapshot() == original_clouds,
		"preview does not move instruments, clouds or launch maps")
	_check_spacing(plan)
	var shifted := Stage.prepare(scene, conductor, settings, Vector3(11.0, 7.0, -13.0))
	check(not shifted.has("error") and shifted.conductor_pose.origin.is_equal_approx(plan.conductor_pose.origin + Vector3(11.0, 7.0, -13.0)),
		"preview offset moves the conductor relative to its original position")
	for index in plan.items.size():
		check(shifted.items[index].pose.origin.is_equal_approx(plan.items[index].pose.origin + Vector3(11.0, 0.0, -13.0)),
			"horizontal anchor movement shifts the layout without changing preserved instrument heights")
	check(Stage.prepare(scene, conductor, settings, Vector3(INF, 0.0, 0.0)).has("error"), "reject nonfinite anchor movement")
	var edited := decoration.duplicate(true)
	edited.position = [3.0, 0.0, -1.0]
	check(clouds.set_figurine(ci, edited).is_empty() and not Stage.apply(scene, conductor, plan).is_empty(),
		"changing figurine geometry invalidates an old preview")
	check(clouds.set_figurine(ci, decoration).is_empty(), "restore figurine before approval")
	var saved_routes: Array = conductor.routes.duplicate(true)
	check(Stage.apply(scene, conductor, plan).is_empty(), "apply approved arc")
	for item in plan.items:
		check(item.instrument.global_transform.is_equal_approx(item.pose), "apply the previewed instrument pose")
		var old_basis: Basis = plan.snapshot.instruments[item.instrument.instrument_id].pose.basis
		var old_angles := old_basis.orthonormalized().get_euler()
		var new_angles: Vector3 = item.instrument.global_basis.orthonormalized().get_euler()
		check(is_equal_approx(old_angles.x, new_angles.x) and is_equal_approx(old_angles.z, new_angles.z)
			and old_basis.get_scale().is_equal_approx(item.instrument.global_basis.get_scale()), "preserve pitch, roll and scale")
		for i in item.musicians.size():
			var musician: Node = item.musicians[i]
			var old: Transform3D = plan.snapshot.instruments[item.instrument.instrument_id].pose
			var expected: Transform3D = item.pose * old.affine_inverse() * item.fits[i].transform
			check(musician.cloud.global_transform.is_equal_approx(expected), "cloud placement agrees with its dry-run fit")
			if not musician.cloud.global_transform.is_equal_approx(expected):
				printerr("Fit delta for %s: position %s, basis %s / %s" % [item.instrument.instrument_label,
					musician.cloud.global_position - expected.origin, musician.cloud.global_basis, expected.basis])
			check(musician.launch_map == item.instrument.launch_points() and musician.launch_basis.is_equal_approx(musician.cloud.global_basis),
				"arrangement recalibrates actual world-space strike positions")
	check(clouds.configurations[ci].figurine == decoration and conductor.routes == saved_routes and not conductor.active and conductor.path.is_empty(),
		"arrangement preserves figurine tweaks, routing and timing without loading/playing MIDI")
	await _check_views(scene, conductor, mallet.instrument_id)
	var old_target: String = clouds.emitters[duplicate].target_id
	check(clouds.emitters[duplicate].set_target(kit.instrument.instrument_id).is_empty() and not Stage.undo(scene, conductor).is_empty(),
		"undo rejects an incompatible reference change")
	clouds.emitters[duplicate].target_id = old_target
	check(Stage.undo(scene, conductor).is_empty() and players.map(func(player): return player.global_transform) == original
		and clouds.settings_snapshot() == original_clouds, "undo restores all instrument/cloud poses and calibrations")
	check(not Stage.undo(scene, conductor).is_empty(), "undo is single-level")
	_check_adjustments(scene, conductor)
	settings.layout = "rows"
	settings.heading = 30.0
	plan = Stage.prepare(scene, conductor, settings)
	check(not plan.has("error") and plan.recommendation.is_empty(), "prepare two rows")
	_check_spacing(plan)
	var drum_depth := 0.0
	var front_depth := 0.0
	for item in plan.items:
		if item.instrument == kit.instrument:
			drum_depth = item.offset.z
		else:
			front_depth = item.offset.z
	check(drum_depth < front_depth, "percussion occupies the rear row")
	var last: Node = plan.items[-1].musicians[0]
	var target_id: String = last.target_id
	clouds.changed.connect(func(): last.target_id = "removed-during-apply", CONNECT_ONE_SHOT)
	check(not Stage.apply(scene, conductor, plan).is_empty(), "report a fit failure during application")
	last.target_id = target_id
	check(players.map(func(player): return player.global_transform) == original and clouds.settings_snapshot() == original_clouds,
		"partial application rolls back poses, cloud sizes and launch maps")
	var unrelated: int = clouds.create_cloud()
	clouds.move_cloud(unrelated, plan.items[0].pose.origin)
	var conflict := Stage.prepare(scene, conductor, settings)
	check(not conflict.has("error") and conflict.recommendation.get("lift", 0.0) > 0.0, "unrelated geometry produces an explicit elevation recommendation")
	check(not Stage.apply(scene, conductor, conflict).is_empty() and players.map(func(player): return player.global_transform) == original,
		"unapproved conflict cannot move the ensemble")
	var recommended := settings.duplicate()
	recommended.merge(conflict.recommendation, true)
	var revised := Stage.prepare(scene, conductor, recommended)
	check(not revised.has("error") and revised.recommendation.is_empty(), "recommended elevation resolves the conflict")
	clouds.delete_cloud(unrelated)
	var island: Node3D = scene.get_node("Island")
	island.name = "OriginalIsland"
	var terrain := FlatGround.new()
	terrain.name = "Island"
	scene.add_child(terrain)
	var grounded := Stage.prepare(scene, conductor, settings)
	check(not grounded.has("error") and grounded.recommendation.get("lift", 0.0) > 0.0, "terrain conflict requires approval")
	var water_settings := settings.duplicate(true)
	water_settings.water_mode = "submerged"
	var obstructed := Stage.prepare(scene, conductor, water_settings)
	check(obstructed.has("error") and obstructed.error.contains("Terrain"), "water-level terrain conflict is reported rather than raising submerged instruments")
	recommended = settings.duplicate()
	recommended.merge(grounded.recommendation, true)
	revised = Stage.prepare(scene, conductor, recommended)
	check(not revised.has("error") and revised.recommendation.is_empty(), "terrain recommendation provides a valid layout")
	scene.remove_child(terrain)
	terrain.free()
	island.name = "Island"
	conductor.routes = [saved_routes[0]]
	for layout in ["arc", "rows"]:
		settings.layout = layout
		var single := Stage.prepare(scene, conductor, settings)
		check(not single.has("error") and single.items.size() == 1, "single-instrument " + layout + " layout")
	conductor.routes = saved_routes
	scene.take_capture.active = true
	check(Stage.prepare(scene, conductor, settings).has("error"), "capture blocks arrangement")
	scene.take_capture.active = false
	clouds.emitters[1].active = true
	check(Stage.prepare(scene, conductor, settings).has("error"), "playback blocks arrangement")
	clouds.emitters[1].active = false
	scene.auto_flight.active = true
	check(Stage.prepare(scene, conductor, settings).has("error"), "flight blocks arrangement")
	scene.auto_flight.active = false
	scene.offline_export.active = true
	check(Stage.prepare(scene, conductor, settings).has("error"), "offline export blocks arrangement")
	scene.offline_export.active = false
	var controls = scene.cloud_controls
	controls._select(ci)
	controls._open_staging()
	await process_frame
	check(controls.staging_dialog.size.x <= root.size.x and controls.staging_dialog.size.y <= root.size.y
		and controls.staging_status.get_global_rect().end.y <= controls.staging_dialog.size.y, "dialog and feedback fit the viewport")
	check(controls.staging_fields.gap.editable and not controls.staging_fields.row_gap.editable, "arc enables instrument spacing but not the unused row gap")
	var saved_staging: Dictionary = conductor.staging_settings.duplicate(true)
	var row_settings := saved_staging.duplicate(true)
	row_settings.layout = "rows"
	conductor.routes = saved_routes.slice(0, 2)
	check(conductor.set_staging(row_settings).is_empty(), "configure a two-instrument row layout")
	controls._refresh_staging()
	check(not controls.staging_fields.gap.editable and controls.staging_fields.row_gap.editable, "one instrument per row uses row gap rather than an ineffective within-row gap")
	conductor.routes = saved_routes
	check(conductor.set_staging(saved_staging).is_empty(), "restore arc controls")
	controls.ensemble_view.select(5)
	controls.ensemble_view.item_selected.emit(5)
	var menu: PopupMenu = controls.view_instrument.get_popup()
	menu.popup()
	clouds.changed.emit()
	check(menu.visible, "unchanged ensemble refresh does not close the instrument picker")
	menu.hide()
	controls.ensemble_view.select(0)
	controls.ensemble_view.item_selected.emit(0)
	controls.staging_fields.gap.value = 8.0
	check(conductor.staging_settings.gap == 8.0, "UI saves editable spacing defaults")
	controls._preview_staging()
	check(controls.staging_busy and controls.staging_preview.disabled and controls.staging_preview.text == "Preparing arrangement...",
		"preview immediately shows busy feedback")
	controls._preview_staging()
	while controls.staging_busy:
		await process_frame
	check(controls.staging_approval.visible and not conductor.active and not controls.staging_approval.get_ok_button().disabled,
		"UI preview requires Apply approval and does not play MIDI")
	check(controls.staging_approval.size.x <= root.size.x and controls.staging_approval.size.y <= root.size.y, "approval and its buttons fit the viewport")
	check(scene.ensemble_preview_active and players.map(func(player): return player.global_transform) != original,
		"review temporarily places the ensemble without applying it")
	controls._cancel_staging_preview()
	controls.staging_fields.gap.get_line_edit().grab_focus()
	controls.staging_fields.gap.get_line_edit().text = "9"
	await controls._preview_staging()
	check(conductor.staging_settings.gap == 9.0 and controls.staging_pending.settings.gap == 9.0,
		"preview commits a typed edge gap before refreshing the form")
	controls.staging_fields.gap.get_line_edit().release_focus()
	controls.staging_approval.hide()
	check(controls._restore_staging_preview().is_empty(), "restore the live scene before simulating a stale numeric edit")
	controls.staging_fields.gap.get_line_edit().grab_focus()
	controls.staging_fields.gap.get_line_edit().text = "10"
	controls._apply_staging()
	check(conductor.staging_settings.gap == 10.0 and controls.staging_status.text.contains("changed after preview")
		and players.map(func(player): return player.global_transform) == original, "typed edits after preview cannot apply the outdated proposal")
	controls.staging_fields.gap.get_line_edit().release_focus()
	controls.staging_fields.gap.value = 9.0
	var preview_clouds: Array = clouds.settings_snapshot()
	var preview_position: Vector3 = conductor.cloud.global_position
	await controls._preview_staging()
	var first_preview: Array = players.map(func(player): return player.global_transform)
	var first_clouds: Array = clouds.settings_snapshot()
	await controls._preview_staging()
	check(players.map(func(player): return player.global_transform) == first_preview and clouds.settings_snapshot() == first_clouds,
		"repeated live UI previews do not accumulate movement")
	controls._cancel_staging_preview()
	check(conductor.cloud.global_position == preview_position and clouds.settings_snapshot() == preview_clouds
		and players.map(func(player): return player.global_transform) == original, "Cancel restores the original scene after repeated previews")
	controls.staging_fields.gap.value = 8.0
	await controls._preview_staging()
	unrelated = clouds.create_cloud()
	clouds.move_cloud(unrelated, controls.staging_pending.items[0].pose.origin)
	await controls._preview_staging()
	check(controls.staging_approval.get_ok_button().disabled and controls.staging_recommend.visible, "UI blocks conflicted application and offers recommendation")
	controls.staging_approval.custom_action.emit("recommend")
	while controls.staging_busy:
		await process_frame
	check(not controls.staging_approval.get_ok_button().disabled and not controls.staging_recommend.visible
		and conductor.staging_settings.lift > 0.0 and scene.ensemble_preview_active and conductor.arrangement_undo.is_empty(),
		"recommendation opens a temporary revised preview without committing undo")
	controls.staging_approval.confirmed.emit()
	check(not conductor.arrangement_undo.is_empty() and not controls.staging_undo.disabled, "UI application enables undo")
	controls.ensemble_view.select(0)
	controls._place_ensemble_camera()
	check(controls.staging_status.text.begins_with("Camera placed:"), "UI places a static ensemble camera")
	var camera_pose: Transform3D = scene.ocean.get_node("Camera").global_transform
	await process_frame
	await process_frame
	check(scene.ocean.get_node("Camera").global_transform.is_equal_approx(camera_pose), "live camera remains at the static preset without input")
	scene.offline_export.active = true
	controls._place_ensemble_camera()
	check(scene.ocean.get_node("Camera").global_transform == camera_pose and controls.staging_status.text.begins_with("Wait for"),
		"static camera placement cannot interfere with offline export")
	scene.offline_export.active = false
	controls._undo_staging()
	check(players.map(func(player): return player.global_transform) == original, "UI undo restores original positions")
	clouds.delete_cloud(unrelated)
	controls.staging_approval.hide()
	controls.staging_dialog.hide()
	controls._open_staging()
	controls._preview_staging()
	controls.staging_dialog.hide()
	while controls.staging_busy:
		await process_frame
	check(not controls.staging_approval.visible and players.map(func(player): return player.global_transform) == original,
		"closing during preparation cancels without moving anything or reopening approval")
	_check_quick_views(scene, conductor, controls, players)
	await _check_water_inspection(scene, conductor, controls, players)
	await _check_obstruction_preview(scene, conductor, controls, players)
	await _check_anchor_editing(scene, conductor, controls, players)
	await _check_height_editing(scene, conductor, controls, players)
	var store = scene.SettingsFile.new()
	var snapshot: Dictionary = store._snapshot(scene)
	check(store._validate(snapshot, scene).is_empty() and snapshot.clouds[ci].conductor.staging.gap == 8.0, "staging parameters are valid persistent scene settings")
	check(store._apply(scene, snapshot, {}, {}).is_empty() and clouds.conductors[ci].staging_settings == snapshot.clouds[ci].conductor.staging,
		"staging parameters round-trip without auto-arranging")
	check(controls.conductor_camera_original.is_empty() and controls.conductor_camera_restore.disabled, "scene import discards the previous scene's camera restore point")
	var invalid := snapshot.duplicate(true)
	invalid.clouds[ci].conductor.staging.gap = INF
	check(not store._validate(invalid, scene).is_empty(), "invalid saved spacing is rejected")
	var previous_staging := snapshot.duplicate(true)
	previous_staging.clouds[ci].conductor.staging.erase("spacing")
	previous_staging.clouds[ci].conductor.staging.erase("water_mode")
	check(store._validate(previous_staging, scene).is_empty() and store._apply(scene, previous_staging, {}, {}).is_empty()
		and clouds.conductors[ci].staging_settings.spacing == "instruments"
		and clouds.conductors[ci].staging_settings.water_mode == "preserve", "older arrangement settings gain optional defaults without moving the ensemble")
	var legacy := snapshot.duplicate(true)
	legacy.clouds[ci].conductor.erase("staging")
	check(store._validate(legacy, scene).is_empty(), "older conductor settings remain valid")
	check(store._apply(scene, legacy, {}, {}).is_empty(), "restore older scene without auto-arranging")
	conductor = clouds.conductors[ci]
	check(conductor.staging_settings == Stage.DEFAULTS and conductor.arrangement_undo.is_empty() and not conductor.active, "legacy import restores defaults but no playback or undo action")
	print("Ensemble staging tests: %d failure(s)" % failures)
	scene.queue_free()
	quit(1 if failures else 0)


func _check_spacing(plan: Dictionary) -> void:
	for item in plan.items:
		var position: Vector3 = item.pose.origin - plan.conductor_pose.origin
		check(Vector2(position.x, position.z).length() >= item.radius + plan.conductor_radius + plan.settings.conductor_gap - 0.001,
			"maintain requested conductor edge clearance")
		for other in plan.items:
			if item != other:
				var a: Vector3 = item.pose.origin
				var b: Vector3 = other.pose.origin
				var gap: float = plan.settings.row_gap if plan.settings.layout == "rows" and item.offset.z != other.offset.z else plan.settings.gap
				check(Vector2(a.x - b.x, a.z - b.z).length() >= item.radius + other.radius + gap - 0.001,
					"occupied model/cloud footprints retain the requested edge spacing")


func _check_quick_views(scene: Node, conductor: Node, controls: Node, players: Array) -> void:
	if not controls.conductor_camera_original.is_empty():
		controls._restore_conductor_camera()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var original: Transform3D = camera.global_transform
	var mouse := Input.get_mouse_mode()
	var original_fov := camera.fov
	var original_offset := camera.h_offset
	var poses: Array = players.map(func(player): return player.global_transform)
	var clouds: Array = scene.get_node("Clouds").settings_snapshot()
	var far := camera.far
	camera.far = 5.0
	controls._quick_conductor_camera()
	check(camera.global_transform == original and controls.conductor_camera_original.is_empty(), "failed preset does not move the camera or capture an unusable restore point")
	camera.far = far
	for index in Stage.QUICK_VIEWS.size():
		controls.conductor_camera_view.select(index)
		controls.conductor_camera_view.item_selected.emit(index)
		var expected := Stage.camera_view(scene, conductor, Stage.QUICK_VIEWS[index])
		check(not expected.has("error") and camera.global_transform.is_equal_approx(expected.transform), "conductor dropdown immediately selects " + Stage.QUICK_VIEW_LABELS[index])
		check(controls.conductor_camera_original.global_transform == original and not controls.conductor_camera_restore.disabled, "switching presets retains the first camera restore point")
		if Stage.QUICK_VIEWS[index] == "overhead":
			check(camera.global_basis.z.dot(Vector3.UP) > 0.999, "quick Top is directly overhead")
	var placed: Transform3D = camera.global_transform
	scene.offline_export.active = true
	controls._quick_conductor_camera()
	controls._restore_conductor_camera()
	check(camera.global_transform == placed and not controls.conductor_camera_original.is_empty(), "offline export blocks preset changes and restoration without losing the restore point")
	scene.offline_export.active = false
	scene.ensemble_preview_active = true
	controls._restore_conductor_camera()
	check(camera.global_transform == placed, "quick restoration cannot overwrite a live arrangement preview")
	scene.ensemble_preview_active = false
	scene.preview_paused = true
	scene.take_capture.active = true
	controls._restore_conductor_camera()
	check(camera.global_transform == placed, "paused capture blocks quick restoration")
	scene.preview_paused = false
	scene.take_capture.active = false
	camera.fov += 5.0
	camera.h_offset = 1.0
	controls._restore_conductor_camera()
	check(camera.global_transform == original and Input.get_mouse_mode() == mouse
		and controls.conductor_camera_original.is_empty() and controls.conductor_camera_restore.disabled
		and camera.h_offset == original_offset and camera.fov == original_fov, "Restore original view restores pose, framing and mouse mode and clears the cycle")
	check(players.map(func(player): return player.global_transform) == poses
		and scene.get_node("Clouds").settings_snapshot() == clouds, "quick camera controls never arrange instruments or alter musician calibration")
	controls.conductor_camera_apply.pressed.emit()
	check(controls.conductor_camera_original.global_transform == original, "View reapplies the selected preset and begins a new restore cycle")


func _check_obstruction_preview(scene: Node, conductor: Node, controls: Node, players: Array) -> void:
	var saved: Dictionary = conductor.staging_settings.duplicate(true)
	var original: Array = players.map(func(player): return player.global_transform)
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var original_camera: Transform3D = camera.global_transform
	var island: Node3D = scene.get_node("Island")
	island.name = "OriginalIsland"
	var seabed := ShallowGround.new()
	seabed.name = "Island"
	scene.add_child(seabed)
	var settings := saved.duplicate(true)
	settings.water_mode = "surface"
	check(conductor.set_staging(settings).is_empty(), "configure shallow-water placement")
	controls._open_staging()
	await controls._preview_staging()
	check(controls.staging_approval.visible and controls.staging_approval.get_ok_button().disabled
		and scene.ensemble_preview_active and not controls.staging_live.applied, "blocked water-level layout opens an inspection-only review")
	check(players.map(func(player): return player.global_transform) == original and conductor.arrangement_undo.is_empty(), "obstruction inspection does not move instruments or create Undo")
	var obstructions: Array = controls.staging_pending.obstructions
	check(not obstructions.is_empty() and obstructions.any(func(entry): return entry.label == players[0].instrument_label), "diagnostics identify the instrument blocked by shallow seabed")
	for entry in obstructions:
		check(entry.needed > 0.0, "each blocked bound reports its additional clearance")
		for point in entry.terrain_points:
			check(absf(point.y + 2.0) < 0.001, "ground markers use actual sampled seabed height")
	check(controls.staging_summary.text.contains("[1]") and controls.staging_overlay.get_child_count() >= obstructions.size() + 1,
		"numbered obstruction labels and rendered red/orange geometry are shown automatically")
	controls.staging_boxes.button_pressed = false
	controls.staging_envelopes.button_pressed = false
	controls.staging_obstructions.button_pressed = false
	check(controls.staging_overlay.get_child_count() == 0, "obstruction overlay can be hidden independently")
	controls.staging_obstructions.button_pressed = true
	controls.staging_inspect_view.select(1)
	controls.staging_inspect_view.item_selected.emit(1)
	check(camera.global_basis.z.dot(Vector3.UP) > 0.999, "Top frames proposed blocked geometry without applying it")
	controls.staging_approval.canceled.emit()
	check(not scene.ensemble_preview_active and controls.staging_overlay == null and camera.global_transform == original_camera
		and players.map(func(player): return player.global_transform) == original, "Cancel removes obstruction markers and restores the previous scene/camera")
	scene.remove_child(seabed)
	seabed.free()
	island.name = "Island"
	check(conductor.set_staging(saved).is_empty(), "restore current-height placement after seabed inspection")
	var plan := Stage.prepare(scene, conductor, saved)
	var manager = scene.get_node("Clouds")
	var unrelated: int = manager.create_cloud()
	manager.move_cloud(unrelated, plan.items[0].pose.origin)
	controls._open_staging()
	await controls._preview_staging()
	check(controls.staging_live.applied == false and controls.staging_recommend.visible
		and controls.staging_pending.obstructions.any(func(entry): return not entry.obstacle_boxes.is_empty()), "unrelated-object conflicts also expose obstruction bounds without moving the ensemble")
	controls.staging_move_step.value = 0.1
	controls._move_staging_anchor(Vector3.RIGHT)
	var moved_camera: Transform3D = camera.global_transform
	controls.staging_approval.custom_action.emit("recommend")
	while controls.staging_busy:
		await process_frame
	check(not controls.staging_approval.get_ok_button().disabled and controls.staging_live.applied,
		"recommendation restores the blocked preview before preparing a safe live layout")
	check(controls.staging_offset.is_equal_approx(Vector3(0.1, 0.0, 0.0)) and camera.global_transform == moved_camera,
		"recommendation retains anchor movement and the inspection camera")
	controls._cancel_staging_preview()
	controls.staging_move_step.value = 5.0
	manager.delete_cloud(unrelated)
	check(conductor.set_staging(saved).is_empty(), "restore preferences after obstruction diagnostics")
	controls.staging_inspect_view.select(0)
	controls._refresh_staging()

func _check_anchor_editing(scene: Node, conductor: Node, controls: Node, players: Array) -> void:
	var saved: Dictionary = conductor.staging_settings.duplicate(true)
	var original: Array = players.map(func(player): return player.global_transform)
	var original_conductor: Transform3D = conductor.cloud.global_transform
	var manager = scene.get_node("Clouds")
	var original_clouds: Array = manager.settings_snapshot()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var original_camera: Transform3D = camera.global_transform
	var old_process := camera.is_processing()
	var old_input := camera.is_processing_input()
	var old_mouse := Input.get_mouse_mode()
	var island: Node3D = scene.get_node("Island")
	island.name = "OriginalIsland"
	var seabed := ShoreGround.new()
	seabed.name = "Island"
	scene.add_child(seabed)
	var settings := saved.duplicate(true)
	settings.water_mode = "surface"
	settings.heading = 0.0
	check(conductor.set_staging(settings).is_empty(), "configure shoreline anchor editing")
	controls._open_staging()
	await controls._preview_staging()
	check(not controls.staging_live.applied and controls.staging_anchor_inputs[0].editable
		and controls.staging_anchor_inputs[1].editable and controls.staging_heading.editable,
		"blocked review allows conductor XYZ movement and rotation in water-level mode")
	var blocked_position: Vector3 = controls.staging_pending.items[0].pose.origin
	var fixed_camera: Transform3D = camera.global_transform
	controls.staging_approval.position = Vector2i(30, 50)
	var review_position: Vector2i = controls.staging_approval.position
	controls._turn_staging_anchor(15.0)
	check(controls.staging_pending.settings.heading == 15.0 and not controls.staging_pending.items[0].pose.origin.is_equal_approx(blocked_position)
		and players.map(func(player): return player.global_transform) == original,
		"turning a blocked preview rotates proposed instrument placement without moving real instruments")
	check(conductor.cloud.global_transform.is_equal_approx(controls.staging_pending.conductor_pose),
		"blocked preview moves and turns the real conductor to the proposed anchor")
	controls.staging_move_step.value = 400.0
	controls._move_staging_anchor(Vector3.RIGHT)
	check(controls.staging_live.applied and not controls.staging_approval.get_ok_button().disabled
		and is_equal_approx(conductor.cloud.global_position.x, original_conductor.origin.x + 400.0),
		"moving the anchor from shallow to deep water clears obstructions and enables Apply")
	check(camera.global_transform == fixed_camera and controls.staging_approval.position == review_position
		and scene.ensemble_preview_active and not camera.is_processing() and not camera.is_processing_input(),
		"movement keeps the camera, review position and transport locks unchanged")
	controls.staging_move_step.value = 5.0
	var before: Vector3 = controls.staging_pending.conductor_pose.origin
	var heights: Array = players.map(func(player): return player.global_position.y)
	controls._move_staging_anchor(Vector3.RIGHT)
	controls._move_staging_anchor(Vector3.RIGHT)
	check(conductor.cloud.global_position.is_equal_approx(before + Vector3(10.0, 0.0, 0.0))
		and players.map(func(player): return player.global_position.y) == heights, "repeated nudges move exact distances without accumulating elevation")
	controls.staging_move_step.get_line_edit().grab_focus()
	controls.staging_move_step.get_line_edit().text = "2.5"
	before = controls.staging_pending.conductor_pose.origin
	controls._move_staging_anchor(Vector3.FORWARD)
	check(conductor.cloud.global_position.is_equal_approx(before + Vector3(0.0, 0.0, -2.5)), "nudge commits a typed step")
	controls.staging_anchor_inputs[2].get_line_edit().grab_focus()
	controls.staging_anchor_inputs[2].get_line_edit().text = "80"
	controls._move_staging_anchor(Vector3.ZERO)
	check(is_equal_approx(conductor.cloud.global_position.z, 80.0), "Update markers commits an absolute world coordinate")
	var previous_plan: Dictionary = controls.staging_pending.duplicate(true)
	controls.staging_heading.value = 105.0
	var pivot: Vector3 = previous_plan.conductor_pose.origin
	for index in previous_plan.items.size():
		var expected: Vector3 = pivot + Basis(Vector3.UP, PI / 2.0) * (previous_plan.items[index].pose.origin - pivot)
		check(controls.staging_pending.items[index].pose.origin.is_equal_approx(expected), "heading rotates instrument placement about the conductor")
	check(camera.global_transform == fixed_camera, "heading edits do not orbit or reframe the camera")
	var last_pose: Transform3D = conductor.cloud.global_transform
	var last_offset: Vector3 = controls.staging_offset
	var last_instruments: Array = players.map(func(player): return player.global_transform)
	controls.staging_anchor_inputs[0].set_value_no_signal(1000000.0)
	controls._move_staging_anchor(Vector3.RIGHT)
	check(conductor.cloud.global_transform.is_equal_approx(last_pose) and controls.staging_offset == last_offset
		and players.map(func(player): return player.global_transform) == last_instruments
		and scene.ensemble_preview_active and controls.staging_approval.visible
		and not controls.staging_approval.get_ok_button().disabled
		and controls.staging_review_status.text.contains("Previous preview retained"),
		"invalid movement restores the last working preview and keeps review usable")
	controls._preview_camera(true)
	check(camera.global_position.y < scene.ocean.get_node("Water").global_position.y, "placement review can frame the ensemble underwater")
	fixed_camera = camera.global_transform
	controls._move_staging_anchor(Vector3.RIGHT)
	check(camera.global_transform == fixed_camera and controls.staging_underwater, "nudging preserves the chosen below-water view")
	controls._preview_camera(controls.staging_underwater)
	check(not camera.global_transform.is_equal_approx(fixed_camera), "Frame layout explicitly refits after movement")
	fixed_camera = camera.global_transform
	last_offset = controls.staging_offset
	await controls._preview_water_mode("submerged")
	check(controls.staging_offset == last_offset and controls.staging_pending.settings.heading == 105.0
		and camera.global_transform == fixed_camera and controls.staging_approval.position == review_position
		and scene.ensemble_preview_active and players.all(func(player): return player.emergence.state == "submerged"),
		"water-mode changes retain movement, heading, camera and the locked review")
	await controls._preview_water_mode("surface")
	controls._cancel_staging_preview()
	var restored_clouds: Array = manager.settings_snapshot()
	for snapshot in [original_clouds, restored_clouds]:
		for entry in snapshot:
			entry.conductor.erase("staging")
	check(players.map(func(player): return player.global_transform) == original and restored_clouds == original_clouds
		and conductor.cloud.global_transform.is_equal_approx(original_conductor)
		and camera.global_transform.is_equal_approx(original_camera) and camera.is_processing() == old_process
		and camera.is_processing_input() == old_input and Input.get_mouse_mode() == old_mouse,
		"Cancel after movement/turning restores original geometry, calibrations, camera and input")
	check(conductor.set_staging(settings).is_empty(), "reset preferences for final placement")
	controls._open_staging()
	await controls._preview_staging()
	controls.staging_move_step.value = 400.0
	controls._move_staging_anchor(Vector3.RIGHT)
	controls._turn_staging_anchor(15.0)
	controls._reset_staging_anchor()
	check(controls.staging_offset == Vector3.ZERO and controls.staging_pending.settings.heading == 0.0
		and not controls.staging_live.applied and players.map(func(player): return player.global_transform) == original,
		"Reset placement returns to the opening anchor and heading without applying")
	controls._move_staging_anchor(Vector3.RIGHT)
	controls.staging_heading.get_line_edit().grab_focus()
	controls.staging_heading.get_line_edit().text = "120"
	controls._apply_staging()
	check(not scene.ensemble_preview_active and not controls.staging_approval.visible
		and is_equal_approx(conductor.cloud.global_position.x, original_conductor.origin.x + 400.0)
		and conductor.staging_settings.heading == 120.0 and not conductor.arrangement_undo.is_empty(),
		"Apply commits focused rotation input and retains the moved layout")
	check(Stage.undo(scene, conductor).is_empty() and players.map(func(player): return player.global_transform) == original
		and conductor.cloud.global_transform.is_equal_approx(original_conductor), "Undo restores pre-review poses after moved/rotated Apply")
	settings.water_mode = "preserve"
	check(conductor.set_staging(settings).is_empty(), "configure precise current-height anchor")
	manager.place_cloud(manager.objects.find(conductor.cloud), original_conductor.origin + Vector3(0.1234, 0.1234, 0.1234), original_conductor.basis)
	var precise_original: Transform3D = conductor.cloud.global_transform
	controls._open_staging()
	await controls._preview_staging()
	controls._preview_staging(true, {"heading": 0.03})
	var precise_anchor: Vector3 = controls.staging_pending.conductor_pose.origin
	controls._move_staging_anchor(Vector3.ZERO)
	controls._move_staging_anchor(Vector3.ZERO)
	check(conductor.cloud.global_position == precise_anchor and controls.staging_pending.settings.heading == 0.03,
		"unchanged rounded fields do not snap precise coordinates or heading")
	controls.staging_move_step.value = 5.0
	controls._turn_staging_anchor(15.0)
	controls._move_staging_anchor(Vector3.RIGHT)
	check(conductor.cloud.global_position.is_equal_approx(precise_anchor + Vector3(5.0, 0.0, 0.0))
		and is_equal_approx(controls.staging_pending.settings.heading, 15.03), "quick moves/turns preserve existing sub-step precision")
	heights = players.map(func(player): return player.global_position.y)
	controls.staging_anchor_inputs[1].value = 28.5
	check(is_equal_approx(conductor.cloud.global_position.y, 28.5)
		and players.map(func(player): return player.global_position.y) == heights, "current-height Y editing moves only the conductor")
	controls._cancel_staging_preview()
	check(conductor.cloud.global_transform.is_equal_approx(precise_original), "Cancel restores precise original conductor pose")
	manager.place_cloud(manager.objects.find(conductor.cloud), original_conductor.origin, original_conductor.basis)
	scene.remove_child(seabed)
	seabed.free()
	island.name = "Island"
	camera.global_transform = original_camera
	check(conductor.set_staging(saved).is_empty(), "restore preferences after anchor editing")
	controls._refresh_staging()


func _check_height_editing(scene: Node, conductor: Node, controls: Node, players: Array) -> void:
	var saved: Dictionary = conductor.staging_settings.duplicate(true)
	var settings := saved.duplicate(true)
	for mode in ["preserve", "surface", "submerged"]:
		settings.water_mode = mode
		var base := Stage.prepare(scene, conductor, settings)
		for height in [-2.0, 7.5]:
			var independent := Stage.prepare(scene, conductor, settings, Vector3.UP * height)
			check(not independent.has("error") and independent.conductor_pose.origin.is_equal_approx(base.conductor_pose.origin + Vector3.UP * height),
				"independent conductor offset applies in " + mode)
			for index in base.items.size():
				check(independent.items[index].pose.is_equal_approx(base.items[index].pose)
					and independent.items[index].cloud_boxes == base.items[index].cloud_boxes,
					"conductor Y leaves instruments and musician clouds unchanged in " + mode)
			var shifted := Stage.prepare(scene, conductor, settings, Vector3.ZERO, height)
			check(not shifted.has("error") and shifted.recommendation.is_empty(), "prepare signed height offset in " + mode)
			check(shifted.conductor_pose.origin.is_equal_approx(base.conductor_pose.origin + Vector3.UP * height), "height translates the conductor in " + mode)
			for index in base.items.size():
				check(shifted.items[index].pose.origin.is_equal_approx(base.items[index].pose.origin + Vector3.UP * height)
					and shifted.items[index].fit_pose.origin.is_equal_approx(base.items[index].fit_pose.origin + Vector3.UP * height),
					"height translates final and fitted instrument poses in " + mode)
				for box in base.items[index].cloud_boxes.size():
					check(shifted.items[index].cloud_boxes[box].position.is_equal_approx(base.items[index].cloud_boxes[box].position + Vector3.UP * height),
						"height translates musician clouds and figurines in " + mode)
	check(Stage.prepare(scene, conductor, settings, Vector3.ZERO, INF).has("error")
		and Stage.prepare(scene, conductor, settings, Vector3.ZERO, -1000.1).has("error"), "reject invalid signed height offsets")
	var original: Array = players.map(func(player): return player.global_transform)
	var original_conductor: Transform3D = conductor.cloud.global_transform
	var manager: Node = scene.get_node("Clouds")
	var original_clouds: Array = manager.settings_snapshot()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var original_camera: Transform3D = camera.global_transform
	var island: Node3D = scene.get_node("Island")
	island.name = "OriginalIsland"
	var seabed := ShallowGround.new()
	seabed.name = "Island"
	scene.add_child(seabed)
	settings.water_mode = "surface"
	check(conductor.set_staging(settings).is_empty(), "configure shallow-water height editing")
	controls._open_staging()
	await controls._preview_staging()
	check(controls.staging_height.editable and not controls.staging_live.applied, "blocked water-level preview permits ensemble-height editing")
	var fixed_camera: Transform3D = camera.global_transform
	controls.staging_move_step.value = 20.0
	controls._move_staging_height(1.0)
	check(controls.staging_live.applied and not controls.staging_approval.get_ok_button().disabled
		and is_equal_approx(controls.staging_pending.height_offset, 20.0) and camera.global_transform == fixed_camera,
		"Y + raises the whole ensemble out of a seabed conflict without moving the camera: height=%s, applied=%s, status=%s" % [
			controls.staging_pending.height_offset, controls.staging_live.applied, controls.staging_review_status.text])
	var raised: Array = players.map(func(player): return player.global_transform)
	var raised_clouds: Array = manager.objects.map(func(cloud): return cloud.global_transform)
	controls.staging_move_step.value = 2.5
	controls._move_staging_height(-1.0)
	controls._move_staging_height(1.0)
	check(players.map(func(player): return player.global_transform) == raised
		and manager.objects.map(func(cloud): return cloud.global_transform) == raised_clouds,
		"repeated Y nudges return instruments and clouds exactly without accumulating lift")
	for mode in ["surface", "submerged"]:
		await controls._preview_water_mode(mode)
		var approved_instruments: Array = players.map(func(player): return player.global_transform)
		var musician_poses := {}
		for item in controls.staging_pending.items:
			for musician in item.musicians:
				musician_poses[musician.cloud] = musician.cloud.global_transform
		var conductor_position: Vector3 = conductor.cloud.global_position
		controls._move_staging_anchor(Vector3.UP)
		controls._move_staging_anchor(Vector3.UP)
		check(conductor.cloud.global_position.is_equal_approx(conductor_position + Vector3.UP * 5.0)
			and camera.global_transform == fixed_camera and scene.ensemble_preview_active
			and is_equal_approx(controls.staging_pending.height_offset, 20.0),
			"conductor-only nudges use the shared step without changing group height or camera in " + mode)
		controls._move_staging_anchor(Vector3.DOWN)
		controls._move_staging_anchor(Vector3.DOWN)
		check(conductor.cloud.global_position.is_equal_approx(conductor_position)
			and players.map(func(player): return player.global_transform) == approved_instruments,
			"conductor up/down nudges preserve instrument poses in " + mode)
		for musician_cloud in musician_poses:
			check(musician_cloud.global_transform.is_equal_approx(musician_poses[musician_cloud]),
				"conductor-only movement preserves fitted musician cloud poses in " + mode)
	await controls._preview_water_mode("surface")
	controls._move_staging_anchor(Vector3.UP)
	var independent_height: float = controls.staging_offset.y
	await controls._preview_water_mode("submerged")
	check(is_equal_approx(controls.staging_offset.y, independent_height), "switching water-level modes retains conductor-only height")
	await controls._preview_water_mode("surface")
	var safe_conductor: Vector3 = conductor.cloud.global_position
	controls.staging_anchor_inputs[1].get_line_edit().grab_focus()
	controls.staging_anchor_inputs[1].get_line_edit().text = "-10"
	controls._move_staging_anchor(Vector3.ZERO)
	check(not controls.staging_live.applied and controls.staging_approval.get_ok_button().disabled
		and controls.staging_pending.obstructions.any(func(entry): return entry.label == "Conductor cloud"),
		"typed conductor Y below the seabed produces markers and blocks Apply")
	controls.staging_anchor_inputs[1].get_line_edit().grab_focus()
	controls.staging_anchor_inputs[1].get_line_edit().text = str(safe_conductor.y)
	controls._move_staging_anchor(Vector3.ZERO)
	check(controls.staging_live.applied and conductor.cloud.global_position.is_equal_approx(safe_conductor),
		"raising conductor Y clears its seabed obstruction without bypassing checks")
	controls._move_staging_anchor(Vector3.RIGHT)
	controls._turn_staging_anchor(15.0)
	check(is_equal_approx(controls.staging_pending.height_offset, 20.0), "horizontal moves and rotation retain the height offset")
	await controls._preview_water_mode("submerged")
	check(is_equal_approx(controls.staging_pending.height_offset, 20.0) and camera.global_transform == fixed_camera
		and scene.ensemble_preview_active, "base-height changes retain signed height and preview locks")
	await controls._preview_water_mode("surface")
	controls.staging_height.value = -5.0
	check(not controls.staging_live.applied and controls.staging_approval.get_ok_button().disabled
		and not controls.staging_pending.obstructions.is_empty() and players.map(func(player): return player.global_transform) == original,
		"lowering into the seabed updates obstruction markers and blocks Apply without moving real instruments")
	controls.staging_height.set_value_no_signal(1000.0)
	controls._move_staging_height(1.0)
	check(controls.staging_height_offset == -5.0 and controls.staging_review_status.text.contains("Previous preview retained"),
		"out-of-range height keeps the previous usable review")
	controls._cancel_staging_preview()
	var restored_clouds: Array = manager.settings_snapshot()
	for snapshot in [original_clouds, restored_clouds]:
		for entry in snapshot:
			entry.conductor.erase("staging")
	check(players.map(func(player): return player.global_transform) == original and restored_clouds == original_clouds
		and camera.global_transform.is_equal_approx(original_camera) and controls.staging_height_offset == 0.0,
		"Cancel restores original height, cloud calibration and camera after height edits")
	controls._open_staging()
	await controls._preview_staging()
	controls.staging_height.get_line_edit().grab_focus()
	controls.staging_height.get_line_edit().text = "7.5"
	controls._apply_staging()
	check(not scene.ensemble_preview_active and not controls.staging_approval.visible
		and not conductor.arrangement_undo.is_empty() and controls.staging_height_offset == 0.0,
		"Apply commits typed height input and consumes the transient offset")
	for player in players:
		check(is_equal_approx(player.global_position.y, player.emergence._surface_height() + 7.5),
			"applied instrument retains the signed height above its base surface height")
	var applied: Array = players.map(func(player): return player.global_transform)
	await process_frame
	check(players.map(func(player): return player.global_transform) == applied, "applied height remains stable during normal processing")
	check(Stage.undo(scene, conductor).is_empty() and players.map(func(player): return player.global_transform) == original
		and conductor.cloud.global_transform.is_equal_approx(original_conductor), "Undo restores pre-review geometry after height Apply")
	controls._open_staging()
	await controls._preview_staging()
	controls.staging_height.value = 20.0
	var instrument_poses: Array = players.map(func(player): return player.global_transform)
	controls.staging_anchor_inputs[1].get_line_edit().grab_focus()
	controls.staging_anchor_inputs[1].get_line_edit().text = "40"
	controls._apply_staging()
	check(not scene.ensemble_preview_active and is_equal_approx(conductor.cloud.global_position.y, 40.0)
		and players.map(func(player): return player.global_transform) == instrument_poses,
		"Apply commits typed absolute conductor Y without changing instrument heights")
	check(Stage.undo(scene, conductor).is_empty() and conductor.cloud.global_transform.is_equal_approx(original_conductor)
		and players.map(func(player): return player.global_transform) == original, "Undo restores original conductor Y and instrument poses")
	controls._open_staging()
	await controls._preview_staging()
	controls.staging_height.value = 20.0
	controls._reset_staging_anchor()
	check(controls.staging_height_offset == 0.0 and controls.staging_pending.height_offset == 0.0,
		"Reset placement also resets ensemble height")
	controls._cancel_staging_preview()
	scene.remove_child(seabed)
	seabed.free()
	island.name = "Island"
	camera.global_transform = original_camera
	check(conductor.set_staging(saved).is_empty(), "restore preferences after height tests")
	controls._refresh_staging()


func _check_adjustments(scene: Node, conductor: Node) -> void:
	var saved: Dictionary = conductor.staging_settings.duplicate(true)
	var narrow: Dictionary = saved.duplicate(true)
	narrow.gap = 1.0
	narrow.conductor_gap = 180.0
	var wide := narrow.duplicate(true)
	wide.gap = 2.0
	var small := Stage.prepare(scene, conductor, narrow)
	var large := Stage.prepare(scene, conductor, wide)
	check(not small.has("error") and not large.has("error"), "prepare spacing edits with dominant conductor clearance")
	if not small.has("error") and not large.has("error"):
		check(_minimum_gap(large) >= _minimum_gap(small) + 0.99, "a 1 m edge-gap increase changes spacing even when conductor clearance sets the arc radius")
		_check_spacing(small)
		_check_spacing(large)
	narrow.layout = "rows"
	wide.layout = "rows"
	small = Stage.prepare(scene, conductor, narrow)
	large = Stage.prepare(scene, conductor, wide)
	check(not small.has("error") and not large.has("error"), "prepare within-row spacing edits")
	if not small.has("error") and not large.has("error"):
		check(_minimum_gap(large) >= _minimum_gap(small) + 0.99, "a 1 m edge-gap increase also changes within-row spacing")
		_check_spacing(small)
		_check_spacing(large)
	var raised := saved.duplicate(true)
	raised.lift = 3.0
	check(conductor.set_staging(raised).is_empty(), "configure extra elevation")
	var initial := Stage.prepare(scene, conductor, raised)
	if initial.has("error"):
		check(false, "prepare extra elevation: " + initial.error)
		conductor.set_staging(saved)
		return
	var clouds = scene.get_node("Clouds")
	var before: Array = clouds.settings_snapshot()
	for attempt in 3:
		var preview := Stage.prepare(scene, conductor, raised)
		check(not preview.has("error") and preview.conductor_pose == initial.conductor_pose and clouds.settings_snapshot() == before,
			"repeated previews with extra elevation remain identical and read-only")
	check(Stage.apply(scene, conductor, initial).is_empty(), "apply extra elevation once")
	var height: float = conductor.cloud.global_position.y
	var heights := {}
	for item in initial.items:
		heights[item.instrument.instrument_id] = item.instrument.global_position.y
	check(conductor.staging_settings.lift == 0.0, "successful application consumes extra elevation")
	for attempt in 2:
		var again := Stage.prepare(scene, conductor, conductor.staging_settings)
		if again.has("error"):
			check(false, "repeat preview: " + again.error)
			break
		check(is_equal_approx(again.conductor_pose.origin.y, height), "a later preview does not add elevation again")
		check(Stage.apply(scene, conductor, again).is_empty(), "reapply unchanged arrangement")
		check(is_equal_approx(conductor.cloud.global_position.y, height), "reapplying unchanged settings does not lift the conductor")
		for item in again.items:
			check(is_equal_approx(item.instrument.global_position.y, heights[item.instrument.instrument_id]), "reapplying unchanged settings does not lift instruments")
	check(Stage._restore(scene, initial.snapshot).is_empty(), "restore adjustment test geometry")
	conductor.arrangement_undo.clear()
	check(conductor.set_staging(saved).is_empty(), "restore adjustment test settings")


func _minimum_gap(plan: Dictionary) -> float:
	var gap := INF
	for item in plan.items:
		for other in plan.items:
			if item != other:
				var difference: Vector3 = item.pose.origin - other.pose.origin
				gap = minf(gap, Vector2(difference.x, difference.z).length() - item.radius - other.radius)
	return gap


func _check_water_inspection(scene: Node, conductor: Node, controls: Node, players: Array) -> void:
	var original: Array = players.map(func(player): return player.global_transform)
	var states: Array = players.map(func(player): return player.emergence.settings_snapshot())
	var clouds: Array = scene.get_node("Clouds").settings_snapshot()
	var settings: Dictionary = conductor.staging_settings.duplicate(true)
	settings.gap = 0.1
	settings.water_mode = "surface"
	var original_conductor: Transform3D = conductor.cloud.global_transform
	conductor.cloud.global_basis = Basis.from_euler(Vector3(0.15, 0.0, 0.12))
	var tilted := Stage.prepare(scene, conductor, settings)
	if not tilted.has("error"):
		var size: Vector3 = conductor.cloud.get_node("Volume").mesh.size
		var box: AABB = tilted.conductor_pose * AABB(-size * 0.5, size)
		check(is_equal_approx(box.position.y, scene.ocean.get_node("Water").global_position.y + 0.1), "water-level placement keeps a tilted conductor cloud's lower bounds above water")
	else:
		check(false, "prepare tilted conductor at water level: " + tilted.error)
	conductor.cloud.global_transform = original_conductor
	var surfaced := Stage.prepare(scene, conductor, settings)
	var safe := settings.duplicate(true)
	safe.spacing = "cloud_safe"
	var spacious := Stage.prepare(scene, conductor, safe)
	check(not surfaced.has("error") and not spacious.has("error"), "prepare surfaced instrument-only and cloud-safe layouts with sub-metre gaps")
	if surfaced.has("error") or spacious.has("error"):
		return
	check(surfaced.items.any(func(item): return item.radius < item.cloud_radius), "instrument-only spacing excludes the larger fitted cloud envelope")
	check(absf(_minimum_gap(surfaced) - 0.1) < 0.001, "instrument-only spacing honors the actual 0.1 m enclosing-circle gap")
	var safe_gap := INF
	for item in spacious.items:
		for other in spacious.items:
			if item != other:
				var offset: Vector3 = item.pose.origin - other.pose.origin
				safe_gap = minf(safe_gap, Vector2(offset.x, offset.z).length() - item.instrument_radius - other.instrument_radius)
	check(safe_gap > _minimum_gap(surfaced) + 1.0, "cloud-safe layout leaves measurably larger instrument gaps")
	check(conductor.set_staging(settings).is_empty(), "select water-level settings")
	controls._open_staging()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var old_camera: Transform3D = camera.global_transform
	var old_process := camera.is_processing()
	var old_input := camera.is_processing_input()
	var old_mouse := Input.get_mouse_mode()
	await controls._preview_staging()
	check(scene.ensemble_preview_active and not camera.is_processing() and not camera.is_processing_input(), "live review freezes normal camera input")
	for player in players:
		check(player.emergence.state == "surface" and is_equal_approx(player.global_position.y, player.emergence._surface_height()), "surfaced preview uses each instrument's playing clearance")
	controls.staging_boxes.button_pressed = true
	controls.staging_envelopes.button_pressed = true
	check(controls.staging_overlay.get_child_count() == 1, "bounds and spacing-envelope toggles create rendered wire geometry")
	var inspected: Array = scene.get_node("Clouds").settings_snapshot()
	controls.staging_boxes.button_pressed = false
	controls.staging_envelopes.button_pressed = false
	check(controls.staging_overlay.get_child_count() == 0 and scene.get_node("Clouds").settings_snapshot() == inspected, "turning bounds off removes wire geometry without changing fits")
	var events: Array[Dictionary] = []
	check(not conductor.play().is_empty() and not scene.get_node("Clouds").emitters[1].play_conducted(events, 1.0, false, conductor).is_empty(), "temporary preview blocks ensemble and solo playback")
	check(not Stage.move_ensemble(scene, conductor, true).is_empty() and not players[0].emergence.lower().is_empty(), "temporary preview blocks group and individual emergence")
	check(not scene.take_capture.start("user://blocked-preview.json", scene).is_empty()
		and not scene.offline_export.start("", "user://blocked.mp4", 640, 480, 60, scene).is_empty()
		and not scene.auto_flight.start("orbit", 10, 5, 3).is_empty(), "temporary preview blocks capture, export and flight")
	var store = scene.SettingsFile.new()
	check(not store.export_settings(scene, "user://blocked-preview.json").is_empty()
		and not store.import_settings(scene, "user://blocked-preview.json").is_empty(), "temporary geometry cannot be saved or replaced by import")
	await controls._preview_water_mode("submerged")
	for player in players:
		check(player.emergence.state == "submerged" and is_equal_approx(player.global_position.y, player.emergence._submerged_height()), "submerged preview puts the full instrument below water")
	var submerged_poses: Array = players.map(func(player): return player.global_transform)
	await controls._preview_water_mode("submerged")
	check(players.map(func(player): return player.global_transform) == submerged_poses, "repeated submerged previews are stable")
	controls._preview_camera(true)
	check(camera.global_position.y < scene.ocean.get_node("Water").global_position.y and controls.staging_status.text.contains("Below-water"), "below-water preview camera stays beneath the mean water plane")
	var old_far := camera.far
	camera.far = 10.0
	var clipped := Stage.camera_view(scene, conductor, "front", "", true)
	check(clipped.has("error") and clipped.error.contains("far clipping"), "underwater camera reports insufficient far clipping instead of invisible framing")
	camera.far = old_far
	controls._preview_camera(false)
	check(camera.global_position.y > scene.ocean.get_node("Water").global_position.y, "above-water preview camera stays above water")
	controls.staging_approval.canceled.emit()
	var restored_clouds: Array = scene.get_node("Clouds").settings_snapshot()
	for snapshot in [clouds, restored_clouds]:
		for entry in snapshot:
			entry.conductor.erase("staging")
	check(not scene.ensemble_preview_active and players.map(func(player): return player.global_transform) == original
		and restored_clouds == clouds, "Cancel restores all instrument/cloud poses and launch maps after water-mode switching")
	for index in players.size():
		var restored: Dictionary = players[index].emergence.settings_snapshot()
		check(restored.state == states[index].state and restored.clearance == states[index].clearance
			and restored.submerged_margin == states[index].submerged_margin, "Cancel restores emergence states and artist settings")
	check(camera.global_transform.is_equal_approx(old_camera) and camera.is_processing() == old_process
		and camera.is_processing_input() == old_input and Input.get_mouse_mode() == old_mouse, "Cancel restores camera pose, processing and mouse state")
	await controls._preview_water_mode("submerged")
	controls._apply_staging()
	check(not scene.ensemble_preview_active and players.all(func(player): return player.emergence.state == "submerged"), "Apply retains submerged geometry and releases the preview lock")
	check(Stage.undo(scene, conductor).is_empty() and players.map(func(player): return player.global_transform) == original, "water-level Apply retains original geometry for Undo")
	var assigned: Array = Stage.members(scene, conductor).items
	var enlarged_cloud = assigned[0].musicians[0]
	scene.general_settings.values.cloud_footprint_percent = 200.0
	check(enlarged_cloud.place_above_reference().is_empty(), "place a musician cloud at 200%")
	scene.general_settings.values.cloud_footprint_percent = 120.0
	var size_before := {}
	for item in assigned:
		for score in item.musicians:
			size_before[score] = score.geometry().size
	check(Stage.move_ensemble(scene, conductor, false).is_empty(), "one conductor command lowers every assigned instrument")
	check(players.all(func(player): return player.emergence.state == "lowering"), "group lowering starts each unique instrument simultaneously")
	controls.update_controls()
	check(controls.conductor_rise.disabled and controls.conductor_lower.disabled, "conductor motion buttons are disabled while its instruments move")
	for player in players:
		player.emergence._physics_process(player.emergence.motion_duration)
	check(players.all(func(player): return player.emergence.is_at_submerged_target()), "group lowering reaches each existing submerged target")
	check(Stage.move_ensemble(scene, conductor, true).is_empty(), "one conductor command raises every assigned instrument")
	for player in players:
		player.emergence._physics_process(player.emergence.motion_duration)
	check(players.all(func(player): return player.emergence.is_at_surface_target()), "group rising reaches each existing playing-surface target")
	for item in Stage.members(scene, conductor).items:
		for musician in item.musicians:
			check(musician.geometry().size == size_before[musician], "group rising keeps each cloud's dimensions, including the 200% fit")
			check(musician.launch_map == item.instrument.launch_points(), "group rising recalibrates every musician, including shared instruments")
	check(conductor.status.contains("recalibrated"), "group motion reports completion")
	check(Stage._restore(scene, surfaced.snapshot).is_empty(), "restore geometry after group-motion tests")
	var before_failure: Array = players.map(func(player): return player.global_transform)
	players[-1].emergence.duration = INF
	check(not Stage.move_ensemble(scene, conductor, false).is_empty()
		and players.map(func(player): return player.global_transform) == before_failure
		and players.all(func(player): return not player.emergence.is_active()), "group motion prevalidates every instrument without partially starting")
	players[-1].emergence.restore_settings(states[-1], false)
	settings.water_mode = "preserve"
	settings.gap = 8.0
	check(conductor.set_staging(settings).is_empty(), "restore staging preferences after inspection tests")


func _check_views(scene: Node, conductor: Node, instrument_id: String) -> void:
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var old_processing := camera.is_processing()
	var old_input := camera.is_processing_input()
	camera.set_process(false)
	camera.set_process_input(false)
	var old_size := root.size
	var old_aspect := camera.keep_aspect
	var obstacles: Array[AABB] = []
	for instrument in scene.get_node("Instruments").objects:
		if instrument.enabled:
			obstacles.append(Stage.FlightPath._bounds(instrument))
	for cloud in scene.get_node("Clouds").objects:
		Stage._append_cloud_boxes(obstacles, cloud)
	for size in [Vector2i(1440, 900), Vector2i(480, 800)]:
		root.size = size
		await process_frame
		for aspect_mode in [Camera3D.KEEP_WIDTH, Camera3D.KEEP_HEIGHT]:
			camera.keep_aspect = aspect_mode
			for preset in Stage.VIEWS:
				var view := Stage.camera_view(scene, conductor, preset, instrument_id)
				check(not view.has("error"), "generate " + preset + " without MIDI")
				if view.has("error"):
					printerr(view.error)
					continue
				var half := tan(deg_to_rad(camera.fov) * 0.5)
				var ratio: float = float(root.size.x) / root.size.y
				var horizontal := half if aspect_mode == Camera3D.KEEP_WIDTH else half * ratio
				var vertical := half / ratio if aspect_mode == Camera3D.KEEP_WIDTH else half
				var margin: float = 1.0 - conductor.staging_settings.camera_margin / 100.0
				var safe := true
				for point in Stage._corners(view.bounds):
					var local: Vector3 = view.transform.affine_inverse() * point
					if -local.z <= camera.near or absf(local.x) > -local.z * horizontal * margin or absf(local.y) > -local.z * vertical * margin:
						safe = false
				check(safe, "view frames its complete bounds with the requested margin in landscape/portrait")
				check(view.transform.origin.y >= scene.ocean.get_node("Water").global_position.y + conductor.staging_settings.camera_clearance,
					"camera viewpoint clears water")
				for box in obstacles:
					check(not box.grow(conductor.staging_settings.camera_clearance - 0.001).has_point(view.transform.origin),
						"camera viewpoint clears instrument/cloud/figurine geometry")
	var old_far := camera.far
	camera.far = 5.0
	check(Stage.camera_view(scene, conductor, "front").has("error"), "insufficient far clipping distance produces an actionable error")
	camera.far = old_far
	root.size = old_size
	camera.keep_aspect = old_aspect
	await process_frame
	camera.set_process(old_processing)
	camera.set_process_input(old_input)
