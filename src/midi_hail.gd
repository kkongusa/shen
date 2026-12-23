extends Node

signal status_changed
signal impact(expected_time: float, actual_time: float, note: int, velocity: int)
signal finished

const MidiFile = preload("res://midi_file.gd")
const HIT_LINGER := 0.15
const MAX_SILENCE := 3600.0
const DEFAULTS := {
	"target": "xylophone", "file": "", "include_percussion": false,
	"loop": false, "custom_silence": false, "silence_before": 0.0, "silence_after": 0.0,
	"ignore_velocity": false, "drop_height": 4.0,
}

var instrument: Node3D
var cloud: Node3D
var manager: Node
var target_id := "xylophone"
var selected_path := ""
var ignore_velocity := false
var drop_height := 4.0
var hail_budget := 0
var path := ""
var source_notes: Array = []
var notes: Array[Dictionary] = []
var duration := 0.0
var include_percussion := false
var loop_enabled := false
var custom_silence := false
var silence_before := 0.0
var silence_after := 0.0
var skipped_range := 0
var skipped_drums := 0
var active := false
var paused := false
var clock := 0.0
var next_note := 0
var played := 0
var flight_time := 0.0
var flight_height := 0.0
var step := 0.0
var gravity := 0.0
var flight_steps := 0
var launch_cycle := 0
var cycle_start := 0.0
var ring_end := -1.0
var trajectory_plan: Dictionary = {}
var source_geometry: Dictionary = {}
var pending: Dictionary = {}
var status := "Choose a MIDI file; no matching WAV is needed."


static func owner_of(node: Node) -> Node:
	return node.get_meta("emitter") if node.has_meta("emitter") else null


static func validate_settings(data: Variant) -> String:
	if not data is Dictionary:
		return "Invalid cloud MIDI settings."
	for key in DEFAULTS:
		if not data.has(key):
			return "Missing cloud MIDI setting: " + key
		var value: Variant = data[key]
		if DEFAULTS[key] is bool:
			if not value is bool:
				return "Invalid cloud MIDI checkbox: " + key
		elif key in ["silence_before", "silence_after", "drop_height"]:
			var minimum := 0.5 if key == "drop_height" else 0.0
			var maximum := 80.0 if key == "drop_height" else MAX_SILENCE
			if not (value is float or value is int) or not is_finite(float(value)) or value < minimum or value > maximum or not is_equal_approx(float(value), snappedf(float(value), 0.1)):
				return "Invalid cloud MIDI " + key
		elif not value is String:
			return "Invalid cloud MIDI " + key
		elif key == "target" and value not in ["", "xylophone"]:
			return "Unknown cloud target instrument."
		elif key == "file" and ("\n" in value or "\r" in value or (not value.is_empty() and (not value.is_absolute_path() or value.begins_with("res://") or value.begins_with("user://") or value.get_extension().to_lower() not in ["mid", "midi"]))):
			return "Use an absolute .mid or .midi path for cloud MIDI."
	return ""


func settings_snapshot() -> Dictionary:
	return {"target": target_id, "file": selected_path, "include_percussion": include_percussion,
		"loop": loop_enabled, "custom_silence": custom_silence, "silence_before": silence_before,
		"silence_after": silence_after, "ignore_velocity": ignore_velocity, "drop_height": drop_height}


func apply_settings(data: Dictionary) -> String:
	if active:
		return "Stop this cloud before applying MIDI settings."
	var error := validate_settings(data)
	if not error.is_empty():
		return error
	target_id = data.target
	instrument = manager.target(target_id)
	ignore_velocity = data.ignore_velocity
	drop_height = data.drop_height
	include_percussion = data.include_percussion
	loop_enabled = data.loop
	custom_silence = data.custom_silence
	silence_before = data.silence_before
	silence_after = data.silence_after
	if not data.file.is_empty():
		return load_file(data.file)
	selected_path = ""
	path = ""
	source_notes.clear()
	notes.clear()
	duration = 0.0
	_status("Choose a MIDI file; no matching WAV is needed.")
	return ""


func set_target(id: String) -> String:
	if active:
		return "Stop this cloud before changing its target instrument."
	if id not in ["", "xylophone"]:
		return "Unknown cloud target instrument."
	stop()
	target_id = id
	instrument = manager.target(id)
	_filter_notes()
	status_changed.emit()
	return ""


func geometry() -> Dictionary:
	return {"transform": cloud.global_transform, "size": cloud.get_node("Volume").mesh.size,
		"target": instrument.global_transform if is_instance_valid(instrument) else Transform3D.IDENTITY}


func place_above_target() -> String:
	if active or manager.get_parent().get_node("TakeCapture").active:
		return "Stop this cloud or offline take capture before placing it."
	if not is_instance_valid(instrument) or not instrument.enabled:
		return "Enable and choose the target instrument first."
	stop()
	var size: Vector3 = cloud.get_node("Volume").mesh.size
	var location: Vector3 = instrument.hail_placement(drop_height)
	location.y += size.y * 0.12
	manager.move_cloud(manager.objects.find(cloud), location)
	return ""


func _status(message: String) -> void:
	status = message
	status_changed.emit()


func load_file(filename: String) -> String:
	if active:
		return "Stop MIDI playback before selecting another file."
	if manager.get_parent().get_node("TakeCapture").active:
		return "Stop capturing the offline take before loading MIDI."
	selected_path = filename
	var result := MidiFile.new().load_file(filename)
	path = ""
	source_notes = []
	notes.clear()
	duration = 0.0
	if result.has("error"):
		_status("MIDI error: " + result.error)
		return result.error
	if result.notes.is_empty():
		_status("MIDI error: the file has no note-on events.")
		return "The MIDI file has no note-on events."
	path = filename
	source_notes = result.notes
	duration = result.duration
	_filter_notes()
	return ""


func set_percussion(value: bool) -> String:
	if active:
		return "Stop MIDI playback before changing percussion filtering."
	include_percussion = value
	_filter_notes()
	return ""


func set_playback_options(loop_value: bool, custom: bool, before: float, after: float) -> String:
	if active:
		return "Stop MIDI playback before changing looping or silence."
	for seconds in [before, after]:
		if not is_finite(seconds) or seconds < 0 or seconds > MAX_SILENCE or not is_equal_approx(seconds, snappedf(seconds, 0.1)):
			return "Silence must be 0-3600 seconds, in 0.1-second steps."
	loop_enabled = loop_value
	custom_silence = custom
	silence_before = before
	silence_after = after
	status_changed.emit()
	return ""


func _filter_notes() -> void:
	notes.clear()
	skipped_range = 0
	skipped_drums = 0
	for note in source_notes:
		if note.channel == 9 and not include_percussion:
			skipped_drums += 1
		elif not is_instance_valid(instrument) or note.note < instrument.FIRST_NOTE or note.note > instrument.LAST_NOTE:
			skipped_range += 1
		else:
			notes.append(note)
	if not path.is_empty():
		_status("%d playable notes; %d drums and %d out-of-range notes skipped." % [notes.size(), skipped_drums, skipped_range])


func play() -> String:
	if active:
		return "The MIDI score is already playing."
	if not is_instance_valid(cloud) or not cloud.is_inside_tree():
		return "Choose an existing cloud before playing MIDI."
	if not is_instance_valid(instrument):
		return "Choose a target instrument for this cloud."
	if not instrument.enabled:
		return "Enable this cloud's target instrument before playing MIDI."
	if instrument.paused:
		return "Resume the preview before playing MIDI."
	if instrument.take_capture.active:
		return "MIDI hail is unavailable during offline take capture."
	if notes.is_empty():
		return "Choose a MIDI file with notes in the target instrument's range, or include percussion."
	gravity = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
	var direction: Vector3 = ProjectSettings.get_setting("physics/3d/default_gravity_vector", Vector3.DOWN)
	if gravity <= 0 or not direction.is_equal_approx(Vector3.DOWN) or not is_equal_approx(Engine.time_scale, 1.0):
		return "MIDI hail requires downward gravity and normal simulation speed."
	step = 1.0 / Engine.physics_ticks_per_second
	var indices: Array[int] = []
	for note in notes:
		var index: int = int(note.note) - instrument.FIRST_NOTE
		if not indices.has(index):
			indices.append(index)
	var plan: Dictionary = instrument.plan_hail(indices, step, gravity, cloud)
	if plan.has("error"):
		return plan.error
	flight_steps = plan.steps
	# Godot integrates gravity in fixed steps; include the contact-reporting step.
	flight_height = 0.5 * gravity * step * step * flight_steps * (flight_steps + 1)
	flight_time = (flight_steps + 1) * step
	if loop_enabled and not custom_silence and duration <= 0:
		return "This MIDI has no positive loop duration. Enable custom silence to loop its ringing."
	var window := flight_time + HIT_LINGER + step * 2
	var passes := 1
	if loop_enabled and not custom_silence:
		if window / duration * notes.size() > instrument.MAX_HAIL:
			return _budget_error()
		passes = ceili(window / duration) + 1
	var first := 0
	hail_budget = 0
	for index in notes.size() * passes:
		var when := float(notes[index % notes.size()].time) + (index / notes.size()) * duration
		while when - (float(notes[first % notes.size()].time) + (first / notes.size()) * duration) > window:
			first += 1
		if index - first + 1 > instrument.MAX_HAIL:
			return _budget_error()
		hail_budget = maxi(hail_budget, index - first + 1)
	if hail_budget + manager.reserved_hail(instrument, self) > instrument.MAX_HAIL:
		return _budget_error()
	instrument.clear_emitter(self)
	trajectory_plan = plan
	source_geometry = geometry()
	active = true
	paused = false
	clock = 0.0 if custom_silence else -flight_time
	next_note = 0
	played = 0
	launch_cycle = 0
	cycle_start = 0.0
	ring_end = -1.0
	pending.clear()
	if custom_silence:
		_launch_due()
		if not active:
			return status
	_status("Playing MIDI.")
	return ""


func _budget_error() -> String:
	return "Clouds exceed the shared %d-stone flight budget. Lower the cloud, stop another cloud or use a less dense MIDI arrangement." % instrument.MAX_HAIL


func set_paused(value: bool) -> void:
	if not active:
		return
	paused = value
	instrument.refresh_pause()
	_status("MIDI paused." if value else "Playing MIDI.")


func stop(message: String = "MIDI stopped.") -> void:
	var had_score := active or played > 0
	active = false
	paused = false
	next_note = 0
	played = 0
	clock = 0.0
	launch_cycle = 0
	cycle_start = 0.0
	ring_end = -1.0
	pending.clear()
	trajectory_plan.clear()
	source_geometry.clear()
	if is_instance_valid(instrument):
		instrument.clear_emitter(self)
		instrument.refresh_pause()
	if had_score:
		_status(message)


func _physics_process(delta: float) -> void:
	if not active or paused or instrument.paused:
		return
	if geometry() != source_geometry:
		stop("MIDI stopped: source cloud geometry changed. Restart playback.")
		return
	if absf(delta - step) > step * 0.001:
		stop("MIDI stopped: physics timing changed. Restart playback.")
		return
	clock += delta
	for event in pending.values():
		if clock > float(event.time) + step * 3:
			stop("MIDI stopped: an expected physical impact was missed.")
			return
	_launch_due()
	if not active:
		return
	if custom_silence and next_note == notes.size() and pending.is_empty():
		if ring_end < 0:
			for voice in instrument.voices:
				if voice.playing and owner_of(voice) == self:
					return
			ring_end = clock
			instrument.clear_emitter(self)
		if clock + 0.000001 >= ring_end + silence_after:
			if loop_enabled:
				cycle_start = ring_end + silence_after
				launch_cycle += 1
				next_note = 0
				ring_end = -1.0
				_launch_due()
			else:
				_finish()
	elif not custom_silence and not loop_enabled and next_note == notes.size() and pending.is_empty() and clock >= duration:
		_finish()


func _finish() -> void:
	active = false
	_status("Finished: %d MIDI impacts." % played)
	finished.emit()


func _launch_due() -> void:
	while next_note < notes.size():
		var when := cycle_start + silence_before + float(notes[next_note].time) - float(notes[0].time) if custom_silence else launch_cycle * duration + float(notes[next_note].time)
		if when > clock + flight_time + 0.000001:
			break
		if instrument.hail.size() >= instrument.MAX_HAIL:
			stop("MIDI stopped: hail capacity was reached.")
			return
		var event: Dictionary = notes[next_note].duplicate()
		event.time = when
		# Short custom lead-ins start at the correct point on the same falling trajectory.
		var elapsed := clampi(floori((clock + flight_time - when) / step + 0.000001), 0, flight_steps) if custom_silence else 0
		var stone: RigidBody3D = instrument.spawn_trajectory(int(event.note) - instrument.FIRST_NOTE, trajectory_plan, elapsed, int(event.velocity), when)
		stone.set_meta("emitter", self)
		pending[stone.get_instance_id()] = event
		next_note += 1
		if next_note == notes.size() and loop_enabled and not custom_silence:
			next_note = 0
			launch_cycle += 1


func on_impact(stone: RigidBody3D, note: int, velocity: int) -> void:
	var id := stone.get_instance_id()
	if not pending.has(id):
		return
	var event: Dictionary = pending[id]
	pending.erase(id)
	played += 1
	impact.emit(float(event.time), clock, note, velocity)
	if note != int(event.note):
		active = false
		call_deferred("stop", "MIDI stopped: a stone struck a different bar.")


func progress_text() -> String:
	if not active:
		return status
	if paused or instrument.preview_paused:
		if loop_enabled or custom_silence:
			return "Paused at %.2f s (%d impacts)." % [maxf(clock, 0), played]
		return "Paused at %.2f / %.2f s (%d/%d impacts)." % [maxf(clock, 0), duration, played, notes.size()]
	if clock < 0:
		return "Pre-roll: %.2f s until the score starts." % -clock
	if custom_silence:
		var prefix := "Loop %d: " % (launch_cycle + 1) if loop_enabled else ""
		if ring_end >= 0:
			return prefix + "Quiet ending: %.1f s remaining." % maxf(0.0, ring_end + silence_after - clock)
		if next_note == notes.size() and pending.is_empty():
			return prefix + "Waiting for mallet ringing to finish."
		return prefix + "%.2f s (%d impacts)." % [maxf(0.0, clock - cycle_start), played]
	if loop_enabled:
		return "Loop %d: %.2f / %.2f s (%d impacts)." % [floori(clock / duration) + 1, fmod(clock, duration), duration, played]
	return "%.2f / %.2f s (%d/%d impacts)." % [clock, duration, played, notes.size()]
