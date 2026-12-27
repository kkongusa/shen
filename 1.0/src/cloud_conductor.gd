extends Node

signal status_changed
signal playback_started
signal playback_ended(completed: bool, message: String)

const MidiFile = preload("res://midi_file.gd")
const Stage = preload("res://ensemble_stage.gd")
const DEFAULTS := {"enabled": false, "file": "", "loop": false, "routes": [], "staging": Stage.DEFAULTS}
const MAX_TIMING_OFFSET_MS := 1000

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
var status := "Choose a MIDI file and select musician clouds."
var staging_settings: Dictionary = Stage.DEFAULTS.duplicate(true)
var arrangement_undo := {}


static func validate_settings(data: Variant) -> String:
	if not data is Dictionary or not data.get("enabled") is bool or not data.get("loop") is bool:
		return "Invalid cloud conductor settings."
	if data.has("staging"):
		var error := Stage.validate(data.staging)
		if not error.is_empty():
			return error
	var file: Variant = data.get("file")
	if not file is String or "\n" in file or "\r" in file or (not file.is_empty() and (not file.is_absolute_path() or file.begins_with("res://") or file.begins_with("user://") or file.get_extension().to_lower() not in ["mid", "midi"])):
		return "Use an absolute .mid or .midi path for the conductor."
	var assignments: Variant = data.get("routes")
	if not assignments is Array or assignments.size() > 15:
		return "Invalid conductor cloud assignments."
	var ids := {}
	for route in assignments:
		if not route is Dictionary:
			return "Invalid conductor route."
		var id: Variant = route.get("cloud_id")
		if not id is String or id.is_empty() or id.length() > 64 or "\n" in id or "\r" in id or ids.has(id):
			return "Invalid or duplicate conductor cloud identity."
		ids[id] = true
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


func settings_snapshot() -> Dictionary:
	return {"enabled": enabled, "file": selected_path, "loop": looping, "routes": routes.duplicate(true), "staging": staging_settings.duplicate(true)}


func apply_settings(data: Dictionary) -> String:
	var error := validate_settings(data)
	if not error.is_empty():
		return error
	enabled = data.enabled
	looping = data.loop
	routes = _normalized_routes(data.routes)
	staging_settings = data.get("staging", Stage.DEFAULTS).duplicate(true)
	staging_settings.merge(Stage.DEFAULTS, false)
	arrangement_undo.clear()
	selected_path = data.file
	if not selected_path.is_empty():
		return _read_file(selected_path)
	return ""


func set_staging(value: Dictionary) -> String:
	var error := Stage.validate(value)
	if error.is_empty():
		error = Stage.guard(manager.get_parent(), self)
	if not error.is_empty():
		return error
	staging_settings = value.duplicate(true)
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


func set_enabled(value: bool) -> String:
	var index: int = manager.objects.find(cloud)
	if active or (index >= 0 and (manager.emitters[index].active or is_instance_valid(manager.emitters[index].conductor_owner))):
		return "Stop this cloud before changing its conductor role."
	enabled = value
	_save()
	return ""


func set_loop(value: bool) -> String:
	if active:
		return "Stop the conductor before changing looping."
	looping = value
	_save()
	return ""


func set_route(id: String, channels: Array, tracks: Array, selected: bool, offset_ms: int = 0) -> String:
	if active:
		return "Stop the conductor before changing cloud assignments."
	var replacement := routes.duplicate(true)
	var existing := -1
	for index in replacement.size():
		if replacement[index].cloud_id == id:
			existing = index
			break
	if selected:
		var route := {"cloud_id": id, "channels": channels.duplicate(), "tracks": tracks.duplicate(), "offset_ms": offset_ms}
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
	return ""


func _normalized_routes(assignments: Array) -> Array:
	var result := []
	for route in assignments:
		var normalized := {"cloud_id": route.cloud_id, "channels": [], "tracks": [], "offset_ms": int(route.get("offset_ms", 0))}
		for field in ["channels", "tracks"]:
			for value in route[field]:
				normalized[field].append(int(value))
		result.append(normalized)
	return result


func route_for(id: String) -> Dictionary:
	for route in routes:
		if route.cloud_id == id:
			return route
	return {}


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


func play() -> String:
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
	var prepared := []
	var skipped := 0
	for route in routes:
		var index: int = manager.find_cloud_index(route.cloud_id)
		if index < 0:
			return "A selected musician cloud is missing: " + route.cloud_id
		var musician = manager.emitters[index]
		if musician.cloud == cloud or manager.conductors[index].enabled:
			return "A conductor cannot conduct itself or another conductor."
		if musician.active or is_instance_valid(musician.conductor_owner):
			return "Cloud %d is already playing or reserved." % (index + 1)
		if not is_instance_valid(musician.instrument) or not musician.instrument.enabled or not manager.get_node("../Instruments").objects.has(musician.instrument):
			return "Cloud %d needs an enabled instrument reference." % (index + 1)
		if musician.launch_map.is_empty():
			var calibration: String = musician.calibrate()
			if not calibration.is_empty():
				return "Cloud %d: %s" % [index + 1, calibration]
		var events: Array[Dictionary] = []
		var offset := float(route.offset_ms) / 1000.0
		for note in source_notes:
			if (route.channels.is_empty() or int(note.channel) in route.channels) and (route.tracks.is_empty() or int(note.track) in route.tracks):
				if musician.launch_map.has(int(note.note)):
					var event: Dictionary = note.duplicate()
					event.time = float(note.time) + offset
					events.append(event)
				else:
					skipped += 1
		if events.is_empty():
			return "Cloud %d has no playable notes for its route." % (index + 1)
		prepared.append({"score": musician, "events": events, "index": index, "offset": offset})
	var started: Array[Node] = []
	var lead := 0.0
	for item in prepared:
		var score: Node = item.score
		var error: String = score.play_conducted(item.events, duration, looping, self)
		if not error.is_empty():
			for member in started:
				member.conductor_owner = null
				member.stop()
			return "Cloud %d: %s" % [item.index + 1, error]
		started.append(score)
		lead = maxf(lead, score.flight_time - item.offset)
	for score in started:
		score.clock = -lead
		score.finished.connect(_member_finished)
		score.interrupted.connect(_member_interrupted)
	members = started
	lead_time = lead
	active = true
	paused = false
	playback_started.emit()
	_status("Conducting %d clouds; %d routed notes outside their instruments were skipped." % [members.size(), skipped])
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
