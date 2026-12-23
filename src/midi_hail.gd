extends Node

signal status_changed
signal impact(expected_time: float, actual_time: float, note: int, velocity: int)
signal finished

const MidiFile = preload("res://midi_file.gd")
const HIT_LINGER := 0.15
const MAX_SILENCE := 3600.0

var instrument: Node3D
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
	var plan: Dictionary = instrument.plan_hail(indices, step, gravity)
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
	for index in notes.size() * passes:
		var when := float(notes[index % notes.size()].time) + (index / notes.size()) * duration
		while when - (float(notes[first % notes.size()].time) + (first / notes.size()) * duration) > window:
			first += 1
		if index - first + 1 > instrument.MAX_HAIL:
			return _budget_error()
	instrument.clear_hail()
	trajectory_plan = plan
	source_geometry = instrument.cloud_geometry()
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
	var adjustment := "Lower the source cloud" if is_instance_valid(instrument.source_cloud) else "Reduce Drop height"
	return "This score exceeds the %d-stone flight budget. %s or use a less dense MIDI arrangement." % [instrument.MAX_HAIL, adjustment]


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
	instrument.refresh_pause()
	instrument._clear_hail()
	if had_score:
		_status(message)


func _physics_process(delta: float) -> void:
	if not active or instrument.paused:
		return
	if instrument.cloud_geometry() != source_geometry:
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
				if voice.playing:
					return
			ring_end = clock
			instrument._clear_hail()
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
