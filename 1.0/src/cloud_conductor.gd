extends Node

signal status_changed
signal playback_started
signal playback_ended(completed: bool, message: String)
signal show_action_result(action: String, request_id: String, error: String)
signal show_action_finished(action: String, request_id: String, error: String)

const MidiFile = preload("res://midi_file.gd")
const Stage = preload("res://ensemble_stage.gd")
const DEFAULTS := {"enabled": false, "file": "", "loop": false, "routes": [], "staging": Stage.DEFAULTS}
const MAX_TIMING_OFFSET_MS := 1000
const MAX_CANOPY_HEIGHT_OFFSET := 80.0
const MIN_GAIN_DB := -60.0
const MAX_GAIN_DB := 12.0
const GAIN_STEP_DB := 0.5

var cloud: Node3D
var manager: Node
var enabled := false
var selected_path := ""
var path := ""
var source_notes: Array = []
var duration := 0.0
var lead_time := 0.0
var looping := false
var routes: Array = []
var active := false
var paused := false
var members: Array[Node] = []
var canopy_lanes: Array[Node] = []
var member_routes: Array = []
var playback_warnings: Array[String] = []
var status := "Choose a MIDI file and select musician clouds."
var staging_settings: Dictionary = Stage.DEFAULTS.duplicate(true)
var natural_canopy := false
var canopy_height_offset := 0.0
var arrangement_undo := {}
var ensemble_cue_pending := false
var master_gain_db := 0.0
var instrument_gains_db := {}


static func validate_settings(data: Variant) -> String:
	if not data is Dictionary or not data.get("enabled") is bool or not data.get("loop") is bool:
		return "Invalid cloud conductor settings."
	if not _valid_gain(data.get("master_gain_db", 0.0)):
		return "Invalid conductor master gain."
	var gains: Variant = data.get("instrument_gains_db", {})
	if not gains is Dictionary:
		return "Invalid conductor instrument gains."
	for id in gains:
		if not id is String or id.is_empty() or id == "water" or id.length() > 64 or "\n" in id or "\r" in id or not _valid_gain(gains[id]):
			return "Invalid conductor instrument gain."
	var height: Variant = data.get("canopy_height_offset", 0.0)
	if not data.get("natural_canopy", false) is bool:
		return "Invalid conductor Rain Canopy profile."
	if not (height is int or height is float) or not is_finite(float(height)) or absf(float(height)) > MAX_CANOPY_HEIGHT_OFFSET:
		return "Invalid conductor Rain Canopy height offset."
	if data.has("staging"):
		var error := Stage.validate(data.staging)
		if not error.is_empty():
			return error
	var file: Variant = data.get("file")
	if not file is String or "\n" in file or "\r" in file or (not file.is_empty() and (not file.is_absolute_path() or file.begins_with("res://") or file.begins_with("user://") or file.get_extension().to_lower() not in ["mid", "midi"])):
		return "Use an absolute .mid or .midi path for the conductor."
	var assignments: Variant = data.get("routes")
	if not assignments is Array or assignments.size() > 64:
		return "Invalid conductor cloud assignments."
	var ids := {}
	for route in assignments:
		if not route is Dictionary:
			return "Invalid conductor route."
		var id: Variant = route.get("cloud_id")
		var target: Variant = route.get("instrument_id", "")
		if not target is String or target.length() > 64 or "\n" in target or "\r" in target or target == "water":
			return "Invalid Rain Canopy instrument identity."
		if not id is String or id.is_empty() or id.length() > 64 or "\n" in id or "\r" in id:
			return "Invalid or duplicate conductor cloud identity."
		if not ids.has(id):
			ids[id] = {}
		if ids[id].has(target) or (not ids[id].is_empty() and (target.is_empty() or ids[id].has(""))):
			return "Use either a single-instrument route or Rain Canopy routes for one cloud, without duplicate instruments."
		ids[id][target] = true
		for field in ["channels", "tracks"]:
			var values: Variant = route.get(field)
			if not values is Array or values.size() > (16 if field == "channels" else 65536):
				return "Invalid conductor " + field + "."
			var seen := {}
			for value in values:
				var maximum := 15 if field == "channels" else 65535
				if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floorf(float(value)) or value < 0 or value > maximum or seen.has(int(value)):
					return "Invalid conductor " + field + "."
				seen[int(value)] = true
		var offset: Variant = route.get("offset_ms", 0)
		if not (offset is int or offset is float) or not is_finite(float(offset)) or float(offset) != floorf(float(offset)) or absf(float(offset)) > MAX_TIMING_OFFSET_MS:
			return "Conductor timing offsets must be whole milliseconds from -1000 to 1000."
	return ""


static func _valid_gain(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= MIN_GAIN_DB and value <= MAX_GAIN_DB


func settings_snapshot() -> Dictionary:
	return {"enabled": enabled, "file": selected_path, "loop": looping, "routes": routes.duplicate(true), "staging": staging_settings.duplicate(true),
		"natural_canopy": natural_canopy, "canopy_height_offset": canopy_height_offset,
		"master_gain_db": master_gain_db, "instrument_gains_db": instrument_gains_db.duplicate()}


func apply_settings(data: Dictionary) -> String:
	var error := validate_settings(data)
	if not error.is_empty():
		return error
	enabled = data.enabled
	looping = data.loop
	routes = _normalized_routes(data.routes)
	natural_canopy = data.get("natural_canopy", false)
	canopy_height_offset = float(data.get("canopy_height_offset", 0.0))
	master_gain_db = float(data.get("master_gain_db", 0.0))
	instrument_gains_db = data.get("instrument_gains_db", {}).duplicate()
	staging_settings = data.get("staging", Stage.DEFAULTS).duplicate(true)
	staging_settings.merge(Stage.DEFAULTS, false)
	arrangement_undo.clear()
	selected_path = data.file
	if not selected_path.is_empty():
		return _read_file(selected_path)
	return ""


func mix_locked() -> bool:
	var scene := manager.get_parent()
	return not enabled or ensemble_cue_pending or scene.take_capture.active or scene.offline_export.active \
		or scene.get_node("Hail").replaying or scene.recorder.state != scene.recorder.State.IDLE


func set_mix_gain(value: float, instrument_id: String = "") -> String:
	if mix_locked():
		return "Enable the conductor and finish any cue, capture, recording, replay or export before changing the ensemble mix."
	if not _valid_gain(value):
		return "Ensemble gains must be between %.0f and +%.0f dB." % [MIN_GAIN_DB, MAX_GAIN_DB]
	if not instrument_id.is_empty() and (instrument_id == "water" or not is_instance_valid(manager.target(instrument_id))):
		return "The selected instrument is unavailable."
	_apply_mix_gain(value, instrument_id)
	_save()
	return ""


func _apply_mix_gain(value: float, instrument_id: String) -> void:
	var previous := master_gain_db
	if instrument_id.is_empty():
		master_gain_db = value
	else:
		previous = float(instrument_gains_db.get(instrument_id, 0.0))
		if value == 0.0:
			instrument_gains_db.erase(instrument_id)
		else:
			instrument_gains_db[instrument_id] = value
	var delta_db := value - previous
	if delta_db != 0.0:
		for member in members:
			var instrument: Node3D = member.instrument if is_instance_valid(member) else null
			if is_instance_valid(instrument) and (instrument_id.is_empty() or instrument.instrument_id == instrument_id):
				instrument.adjust_conducted_gain(member, delta_db)


func mix_instruments() -> Dictionary:
	var assigned := {}
	var instruments: Array = manager.get_node("../Instruments").objects
	for route in routes:
		var instrument := route_instrument(route)
		if is_instance_valid(instrument) and instrument.enabled and instruments.has(instrument):
			assigned[instrument.instrument_id] = instrument
	return assigned


func auto_level_mix() -> String:
	if mix_locked():
		return "Auto level is unavailable while the ensemble mix is locked."
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return "Auto level needs an active camera."
	var levels := {}
	var skipped := PackedStringArray()
	var loudest := -INF
	var quietest := INF
	for instrument in mix_instruments().values():
		var level: float = instrument.nominal_level_db(camera.global_position)
		if not is_finite(level):
			skipped.append(instrument.instrument_label)
			continue
		levels[instrument.instrument_id] = level
		loudest = maxf(loudest, level)
		quietest = minf(quietest, level)
	if levels.size() < 2:
		return "Auto level needs at least two assigned instruments that are unmuted and within audio range of the camera."
	var target := minf(loudest, quietest + MAX_GAIN_DB)
	for id in levels:
		var trim := clampf(snappedf(target - float(levels[id]), GAIN_STEP_DB), MIN_GAIN_DB, MAX_GAIN_DB)
		_apply_mix_gain(trim, id)
	var message := "Auto level set trims for %d instruments at the current camera position." % levels.size()
	if target - loudest < MIN_GAIN_DB:
		message += " The trim range limits how closely these levels can match."
	if not skipped.is_empty():
		message += " Left muted or out-of-range instruments unchanged: " + ", ".join(skipped) + "."
	_status(message)
	_save()
	return ""


func reset_mix_trims() -> String:
	if mix_locked():
		return "Reset trims is unavailable while the ensemble mix is locked."
	for id in instrument_gains_db.keys():
		_apply_mix_gain(0.0, id)
	_save()
	return ""


func impact_gain_db(instrument_id: String) -> float:
	return master_gain_db + float(instrument_gains_db.get(instrument_id, 0.0))


func set_staging(value: Dictionary) -> String:
	var error := Stage.validate(value)
	if error.is_empty():
		error = Stage.guard(manager.get_parent(), self)
	if not error.is_empty():
		return error
	staging_settings = value.duplicate(true)
	_save()
	return ""


func has_canopy_routes() -> bool:
	return routes.any(func(route): return not route.get("instrument_id", "").is_empty())


func canopy_appearance_guard() -> String:
	var scene := manager.get_parent()
	var error := Stage.guard(scene, self)
	if not error.is_empty():
		return error
	if scene.preview_paused or scene.get_node("Hail").replaying:
		return "Resume preview and stop replay before editing the Rain Canopy."
	if not has_canopy_routes():
		return "Assign Rain Canopy instruments first."
	return ""


func set_canopy_appearance(natural: bool, height_offset: float) -> String:
	var error := canopy_appearance_guard()
	if not error.is_empty():
		return error
	if not is_finite(height_offset) or absf(height_offset) > MAX_CANOPY_HEIGHT_OFFSET:
		return "Invalid conductor Rain Canopy height offset."
	var plan := _canopy_plan({}, natural, height_offset)
	if plan.has("error"):
		return plan.error
	natural_canopy = natural
	canopy_height_offset = height_offset
	fit_canopies(plan)
	_save()
	return ""


func _save() -> void:
	var index: int = manager.objects.find(cloud)
	if index >= 0:
		manager.configurations[index].conductor = settings_snapshot()
	manager.changed.emit()


func _status(message: String) -> void:
	status = message
	status_changed.emit()


func request_show_action(action: String, request_id: String = "") -> void:
	var error := ""
	if action not in ["raise", "lower", "raise_then_play"]:
		error = "Unknown ensemble show action: " + action
	elif ensemble_cue_pending:
		error = "This conductor already has an ensemble cue in progress."
	elif action == "raise_then_play" and (active or path.is_empty()):
		error = "Stop conductor playback and choose a valid MIDI score before using Raise then play."
	else:
		var settings := settings_snapshot()
		ensemble_cue_pending = true
		error = Stage.move_ensemble(manager.get_parent(), self, action != "lower", _finish_show_action.bind(action, request_id, settings))
		if not error.is_empty():
			ensemble_cue_pending = false
	show_action_result.emit(action, request_id, error)


func _finish_show_action(error: String, action: String, request_id: String, settings: Dictionary) -> void:
	ensemble_cue_pending = false
	if error.is_empty() and action == "raise_then_play":
		if settings_snapshot() != settings:
			error = "The conductor settings changed during the rise; MIDI was not started."
		else:
			var selected := Stage.members(manager.get_parent(), self, true)
			error = selected.get("error", "")
			if error.is_empty():
				for item in selected.items:
					if not item.instrument.emergence.is_at_surface_target():
						error = "%s did not reach its playing position; MIDI was not started." % item.instrument.instrument_label
						break
			if error.is_empty():
				error = play()
	show_action_finished.emit(action, request_id, error)


func set_enabled(value: bool) -> String:
	var index: int = manager.objects.find(cloud)
	if active or (index >= 0 and (manager.emitters[index].active or is_instance_valid(manager.emitters[index].conductor_owner))):
		return "Stop this cloud before changing its conductor role."
	enabled = value
	_save()
	manager.request_canopy_refit()
	return ""


func set_loop(value: bool) -> String:
	if active:
		return "Stop the conductor before changing looping."
	looping = value
	_save()
	return ""


func set_route(id: String, channels: Array, tracks: Array, selected: bool, offset_ms: int = 0, instrument_id: String = "") -> String:
	if active:
		return "Stop the conductor before changing cloud assignments."
	var replacement := routes.duplicate(true)
	var existing := -1
	for index in replacement.size():
		if replacement[index].cloud_id == id and replacement[index].get("instrument_id", "") == instrument_id:
			existing = index
			break
	if selected:
		var route := {"cloud_id": id, "channels": channels.duplicate(), "tracks": tracks.duplicate(), "offset_ms": offset_ms}
		if not instrument_id.is_empty():
			route.instrument_id = instrument_id
		if existing >= 0:
			replacement[existing] = route
		else:
			replacement.append(route)
	elif existing >= 0:
		replacement.remove_at(existing)
	var data := settings_snapshot()
	data.routes = replacement
	var error := validate_settings(data)
	if not error.is_empty():
		return error
	routes = _normalized_routes(replacement)
	_save()
	manager.request_canopy_refit()
	return ""


func _normalized_routes(assignments: Array) -> Array:
	var result := []
	for route in assignments:
		var normalized := {"cloud_id": route.cloud_id, "channels": [], "tracks": [], "offset_ms": int(route.get("offset_ms", 0))}
		if route.has("instrument_id"):
			normalized.instrument_id = route.instrument_id
		for field in ["channels", "tracks"]:
			for value in route[field]:
				normalized[field].append(int(value))
		result.append(normalized)
	return result


func route_for(id: String, instrument_id: String = "") -> Dictionary:
	for route in routes:
		if route.cloud_id == id and route.get("instrument_id", "") == instrument_id:
			return route
	return {}


func route_instrument(route: Dictionary) -> Node3D:
	var index: int = manager.find_cloud_index(route.cloud_id)
	if route.get("instrument_id", "").is_empty():
		return manager.emitters[index].instrument if index >= 0 else null
	return manager.target(route.instrument_id)


func musician_cloud_indices() -> Array[int]:
	var result: Array[int] = []
	if not enabled:
		return result
	var ordinary := {}
	var canopy_instruments := {}
	for route in routes:
		var target: String = route.get("instrument_id", "")
		if target.is_empty():
			ordinary[route.cloud_id] = true
		else:
			canopy_instruments[target] = true
	var canopy_clouds := {}
	for owner in manager.conductors:
		if owner.enabled:
			for route in owner.routes:
				if not route.get("instrument_id", "").is_empty():
					canopy_clouds[route.cloud_id] = true
	for index in manager.configurations.size():
		var data: Dictionary = manager.configurations[index]
		if manager.conductors[index].enabled or canopy_clouds.has(data.id) or data.get("rain_canopy", false):
			continue
		if ordinary.has(data.id) or canopy_instruments.has(manager.emitters[index].target_id):
			result.append(index)
	return result


func set_musician_cloud_visibility(value: bool) -> String:
	return manager.set_cloud_visibility(musician_cloud_indices(), value)


func canopy_plan(playing_poses: Dictionary = {}) -> Dictionary:
	return _canopy_plan(playing_poses, natural_canopy, canopy_height_offset)


func _canopy_plan(playing_poses: Dictionary, natural: bool, height_offset: float) -> Dictionary:
	var groups := {}
	for route in routes:
		var id: String = route.get("instrument_id", "")
		if id.is_empty():
			continue
		var index: int = manager.find_cloud_index(route.cloud_id)
		var instrument := route_instrument(route)
		if index < 0 or not is_instance_valid(instrument) or not instrument.enabled or instrument.emergence.is_active():
			return {"error": "Rain Canopy needs existing, enabled, stationary instruments."}
		if not groups.has(index):
			groups[index] = {"maps": {}, "points": []}
		var points: Dictionary = instrument.launch_points()
		var lift: float = instrument.emergence.surface_y - instrument.global_position.y if instrument.emergence.state == "submerged" else 0.0
		for note in points:
			if playing_poses.has(instrument):
				points[note] = playing_poses[instrument] * instrument.to_local(points[note])
			elif lift != 0.0:
				points[note] += Vector3.UP * lift
			groups[index].points.append(points[note])
		groups[index].maps[id] = points
	for index in groups:
		var group: Dictionary = groups[index]
		if group.points.is_empty():
			return {"error": "Rain Canopy has no playable surfaces."}
		var bounds := AABB(group.points[0], Vector3.ZERO)
		for point in group.points:
			bounds = bounds.expand(point)
		var thickness: float = manager.configurations[index].size[1]
		var width := maxf(2.0, bounds.size.x * 1.2 + 2.0)
		var depth := maxf(2.0, bounds.size.z * 1.2 + 2.0)
		if maxf(width, depth) > manager.MAX_FOOTPRINT_SIZE:
			return {"error": "Rain Canopy %d needs a %.1f × %.1f m footprint (maximum %.0f m per side). Bring its instruments closer together." % [
				index + 1, width, depth, manager.MAX_FOOTPRINT_SIZE]}
		var center := bounds.get_center()
		var water: Node3D = manager.get_parent().ocean.get_node("Water")
		var core_size := Vector3(width, thickness, depth)
		var render_size: Vector3 = manager.canopy_render_size(core_size, natural)
		var base_clearance := render_size.y * 0.25 if natural else 0.0
		var drop_height: float = maxf(1.0, manager.emitters[index].drop_height + base_clearance + height_offset)
		drop_height += float(manager.configurations[index].get("canopy_manual_height_offset", 0.0))
		if drop_height < 1.0:
			return {"error": "Rain Canopy %d is too low. Raise it so hail starts at least 1 m above its instruments and water." % (index + 1)}
		center.y = maxf(bounds.end.y, water.global_position.y) + drop_height + render_size.y * 0.12
		if absf(center.y) > 1000000.0:
			return {"error": "Rain Canopy %d is outside the supported world height." % (index + 1)}
		group.position = center
		group.size = render_size
		group.core_size = core_size
		group.natural = natural
		# Keep the camera out of the hail core without treating the whole rain skirt as a solid box.
		var core_center := center - Vector3.UP * (render_size.y - core_size.y) * 0.12
		group.flight_bounds = AABB(core_center - core_size * 0.5, core_size)
	return {"groups": groups}


func canopy_timing(plan: Dictionary, events: Array) -> Dictionary:
	var lead := 0.0
	for route in routes:
		if route.get("instrument_id", "").is_empty():
			continue
		var index: int = manager.find_cloud_index(route.cloud_id)
		var group: Dictionary = plan.groups[index]
		var points := {}
		for event in events:
			if not matches_route(event, route):
				continue
			if group.maps[route.instrument_id].has(int(event.note)):
				points[int(event.note)] = group.maps[route.instrument_id][int(event.note)]
		if points.is_empty():
			continue
		var score: Node = manager.emitters[index]
		var model: Dictionary = score.physics.plan(points, score.cloud, 1.0 / Engine.physics_ticks_per_second,
			ProjectSettings.get_setting("physics/3d/default_gravity", 9.8), Vector3.ZERO, false, Basis.IDENTITY, true, group)
		if model.has("error"):
			return model
		for drop in model.paths.values():
			var travel := (maxi(4, ceili(drop.fall_steps)) + 1) / float(Engine.physics_ticks_per_second)
			lead = maxf(lead, travel - float(route.offset_ms) / 1000.0)
	return {"lead": lead}


static func matches_route(event: Dictionary, route: Dictionary) -> bool:
	return (route.channels.is_empty() or int(event.channel) in route.channels) and (route.tracks.is_empty() or int(event.track) in route.tracks)


func fit_canopies(plan: Dictionary) -> void:
	for index in plan.groups:
		var group: Dictionary = plan.groups[index]
		var position: Vector3 = manager.to_local(group.position)
		var size: Vector3 = group.core_size
		var data: Dictionary = manager.configurations[index]
		var location := [position.x, position.y, position.z]
		var dimensions := [size.x, size.y, size.z]
		if data.position == location and data.size == dimensions and data.rotation == [0.0, 0.0, 0.0] \
				and data.get("rain_canopy", false) and data.get("natural_canopy", false) == group.natural:
			manager.get_parent().take_capture.record_canopy_fit(data)
			continue
		data.rain_canopy = true
		if group.natural:
			data.natural_canopy = true
		else:
			data.erase("natural_canopy")
		data.position = location
		data.size = dimensions
		data.rotation = [0.0, 0.0, 0.0]
		manager.update_cloud(index)
		manager.get_parent().take_capture.record_canopy_fit(data)


func load_file(filename: String) -> String:
	if active:
		return "Stop the conductor before selecting another MIDI file."
	var data := settings_snapshot()
	data.file = filename
	var validation := validate_settings(data)
	if not validation.is_empty():
		return validation
	selected_path = filename
	var error := _read_file(filename)
	_save()
	return error


func _read_file(filename: String) -> String:
	path = ""
	source_notes.clear()
	duration = 0.0
	var result := MidiFile.new().load_file(filename)
	if result.has("error"):
		_status("MIDI error: " + result.error)
		return result.error
	if result.notes.is_empty():
		_status("MIDI error: the file has no note-on events.")
		return "The MIDI file has no note-on events."
	path = filename
	source_notes = result.notes
	duration = result.duration
	_status("Loaded %d notes. Select musician clouds and their routes." % source_notes.size())
	return ""


func play(saved_canopy_plan: Dictionary = {}) -> String:
	if manager.get_parent().ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview before playback."
	if not enabled:
		return "Enable this cloud's conductor role first."
	if active:
		return "The conductor is already playing."
	if path.is_empty():
		return "Choose a valid MIDI file for the conductor."
	if routes.is_empty():
		return "Select at least one musician cloud."
	if manager.get_parent().preview_paused:
		return "Resume the preview before playing MIDI."
	var canopy := canopy_plan() if saved_canopy_plan.is_empty() else saved_canopy_plan
	if canopy.has("error"):
		return canopy.error
	for lane in canopy_lanes:
		if is_instance_valid(lane):
			manager.remove_canopy_lane(lane)
	canopy_lanes.clear()
	var prepared := []
	var skipped := 0
	var canopy_skips := PackedStringArray()
	var warnings: Array[String] = []
	var timing := canopy_timing(canopy, source_notes)
	if timing.has("error"):
		return timing.error
	for route in routes:
		var index: int = manager.find_cloud_index(route.cloud_id)
		if index < 0:
			return "A selected musician cloud is missing: " + route.cloud_id
		var musician = manager.emitters[index]
		if musician.cloud == cloud or manager.conductors[index].enabled:
			return "A conductor cannot conduct itself or another conductor."
		var instrument := route_instrument(route)
		if not is_instance_valid(instrument) or not instrument.enabled or not manager.get_node("../Instruments").objects.has(instrument):
			return "Cloud %d needs an enabled instrument reference." % (index + 1)
		var routed_notes: Array[Dictionary] = []
		for note in source_notes:
			if matches_route(note, route):
				routed_notes.append(note)
		if routed_notes.is_empty():
			warnings.append("%s: no MIDI notes match its channel/track route." % instrument.instrument_label)
			continue
		var target: String = route.get("instrument_id", "")
		if target.is_empty() and musician.launch_map.is_empty():
			var calibration: String = musician.calibrate()
			if not calibration.is_empty():
				return "Cloud %d: %s" % [index + 1, calibration]
		var points: Dictionary = musician.launch_map if target.is_empty() else canopy.groups[index].maps[target]
		var events: Array[Dictionary] = []
		var route_skips := 0
		var offset := float(route.offset_ms) / 1000.0
		for note in routed_notes:
			if points.has(int(note.note)):
				var event: Dictionary = note.duplicate()
				event.time = float(note.time) + offset
				events.append(event)
			else:
				skipped += 1
				route_skips += 1
		if not target.is_empty() and route_skips > 0:
			canopy_skips.append("%s: %d" % [instrument.instrument_label, route_skips])
		if events.is_empty():
			warnings.append("%s: no matching notes are in its playable range." % instrument.instrument_label)
			continue
		if musician.active or is_instance_valid(musician.conductor_owner) or manager.canopy_busy(musician.cloud):
			return "Cloud %d is already playing or reserved." % (index + 1)
		prepared.append({"score": musician, "events": events, "index": index, "offset": offset, "route": route, "target": target, "points": points})
	if prepared.is_empty():
		return "No playable notes in the assigned routes. " + " ".join(warnings)
	fit_canopies(canopy)
	var started: Array[Node] = []
	var lead := 0.0
	for item in prepared:
		var score: Node = item.score
		if not item.target.is_empty():
			score = manager.create_canopy_lane(item.index, item.target)
			score.launch_map = item.points
			canopy_lanes.append(score)
		var error: String = score.play_conducted(item.events, duration, looping, self)
		if not error.is_empty():
			for member in started:
				member.conductor_owner = null
				member.stop()
			for lane in canopy_lanes:
				manager.remove_canopy_lane(lane)
			canopy_lanes.clear()
			return "Cloud %d: %s" % [item.index + 1, error]
		started.append(score)
		lead = maxf(lead, score.flight_time - item.offset)
	for score in started:
		score.clock = -lead
		score.finished.connect(_member_finished)
		score.interrupted.connect(_member_interrupted)
	members = started
	member_routes = prepared.map(func(item): return item.route)
	lead_time = lead
	active = true
	paused = false
	playback_warnings = warnings
	for warning in playback_warnings:
		print("Warning: Skipping instrument route: " + warning)
	playback_started.emit()
	var cloud_count := {}
	for route in member_routes:
		cloud_count[route.cloud_id] = true
	var message := "Conducting %d clouds across %d routes; %d out-of-range notes skipped." % [cloud_count.size(), members.size(), skipped] if not canopy.groups.is_empty() \
		else "Conducting %d clouds; %d routed notes outside their instruments were skipped." % [members.size(), skipped]
	if not canopy_skips.is_empty():
		message += " Rain Canopy skips per instrument: " + ", ".join(canopy_skips) + "."
	if not playback_warnings.is_empty():
		message += " Warning: skipped instrument routes: " + " ".join(playback_warnings)
	_status(message)
	return ""


func set_paused(value: bool) -> void:
	if not active:
		return
	paused = value
	for score in members:
		score.set_paused(value, true)
	_status("Conductor paused." if value else "Conducting %d clouds." % members.size())


func stop(message: String = "Conductor stopped.") -> void:
	if not active:
		return
	var previous := members.duplicate()
	_release()
	for score in previous:
		if is_instance_valid(score):
			score.stop(message)
	playback_ended.emit(false, message)
	_status(message)


func _release() -> void:
	active = false
	paused = false
	for score in members:
		if is_instance_valid(score):
			if score.finished.is_connected(_member_finished):
				score.finished.disconnect(_member_finished)
			if score.interrupted.is_connected(_member_interrupted):
				score.interrupted.disconnect(_member_interrupted)
			score.conductor_owner = null
	members.clear()


func _member_finished() -> void:
	for score in members:
		if is_instance_valid(score) and score.active:
			return
	_release()
	playback_ended.emit(true, "Conductor finished.")
	_status("Conductor finished.")


func _member_interrupted(message: String) -> void:
	stop("Conductor stopped because a musician stopped: " + message)
