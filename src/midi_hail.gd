extends Node

signal status_changed
signal impact(expected_time: float, actual_time: float, note: int, velocity: int)

const MidiFile = preload("res://midi_file.gd")
const HIT_LINGER := 0.15

var instrument: Node3D
var path := ""
var source_notes: Array = []
var notes: Array[Dictionary] = []
var duration := 0.0
var include_percussion := false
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
var pending: Dictionary = {}
var status := "Choose a MIDI file; no matching WAV is needed."


func _status(message: String) -> void:
	status = message
	status_changed.emit()


func load_file(filename: String) -> String:
	if active:
		return "Stop MIDI playback before selecting another file."
	if instrument.take_capture.active:
		return "Stop capturing the offline take before loading MIDI."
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


func _filter_notes() -> void:
	notes.clear()
	skipped_range = 0
	skipped_drums = 0
	for note in source_notes:
		if note.channel == 9 and not include_percussion:
			skipped_drums += 1
		elif note.note < instrument.FIRST_NOTE or note.note > instrument.LAST_NOTE:
			skipped_range += 1
		else:
			notes.append(note)
	if not path.is_empty():
		_status("%d playable notes; %d drums and %d out-of-range notes skipped." % [notes.size(), skipped_drums, skipped_range])


func play() -> String:
	if active:
		return "The MIDI score is already playing."
	if not instrument.enabled:
		return "Enable the xylophone before playing MIDI."
	if instrument.paused:
		return "Resume the preview before playing MIDI."
	if instrument.take_capture.active:
		return "MIDI hail is unavailable during offline take capture."
	if notes.is_empty():
		return "Choose a MIDI file with notes in A0-C8, or include percussion."
	var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
	var direction: Vector3 = ProjectSettings.get_setting("physics/3d/default_gravity_vector", Vector3.DOWN)
	if gravity <= 0 or not direction.is_equal_approx(Vector3.DOWN) or not is_equal_approx(Engine.time_scale, 1.0):
		return "MIDI hail requires downward gravity and normal simulation speed."
	step = 1.0 / Engine.physics_ticks_per_second
	var steps := maxi(4, ceili(sqrt(2.0 * instrument.drop_height / gravity) / step))
	# Godot integrates gravity in fixed steps; include the contact-reporting step.
	flight_height = 0.5 * gravity * step * step * steps * (steps + 1)
	flight_time = (steps + 1) * step
	var first := 0
	for index in notes.size():
		while notes[index].time - notes[first].time > flight_time + HIT_LINGER + step * 2:
			first += 1
		if index - first + 1 > instrument.MAX_HAIL:
			return "This score exceeds the %d-stone flight budget. Reduce Drop height or use a less dense MIDI arrangement." % instrument.MAX_HAIL
	instrument.clear_hail()
	active = true
	paused = false
	clock = -flight_time
	next_note = 0
	played = 0
	pending.clear()
	_status("Playing MIDI.")
	return ""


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
	pending.clear()
	instrument.refresh_pause()
	instrument._clear_hail()
	if had_score:
		_status(message)


func _physics_process(delta: float) -> void:
	if not active or instrument.paused:
		return
	if absf(delta - step) > step * 0.001:
		stop("MIDI stopped: physics timing changed. Restart playback.")
		return
	clock += delta
	for event in pending.values():
		if clock > float(event.time) + step * 3:
			stop("MIDI stopped: an expected physical impact was missed.")
			return
	while next_note < notes.size() and float(notes[next_note].time) <= clock + flight_time + 0.000001:
		if instrument.hail.size() >= instrument.MAX_HAIL:
			stop("MIDI stopped: hail capacity was reached.")
			return
		var event := notes[next_note]
		var stone: RigidBody3D = instrument._spawn_hail(int(event.note) - instrument.FIRST_NOTE, flight_height, int(event.velocity), float(event.time))
		pending[stone.get_instance_id()] = event
		next_note += 1
	if next_note == notes.size() and pending.is_empty() and clock >= duration:
		active = false
		_status("Finished: %d MIDI impacts." % played)


func on_impact(stone: RigidBody3D, note: int, velocity: int) -> void:
	var id := stone.get_instance_id()
	if not pending.has(id):
		return
	var event: Dictionary = pending[id]
	pending.erase(id)
	played += 1
	impact.emit(float(event.time), clock, note, velocity)
	if note != int(event.note):
		call_deferred("stop", "MIDI stopped: a stone struck a different bar.")


func progress_text() -> String:
	if not active:
		return status
	if paused or instrument.preview_paused:
		return "Paused at %.2f / %.2f s (%d/%d impacts)." % [maxf(clock, 0), duration, played, notes.size()]
	if clock < 0:
		return "Pre-roll: %.2f s until the score starts." % -clock
	return "%.2f / %.2f s (%d/%d impacts)." % [clock, duration, played, notes.size()]
