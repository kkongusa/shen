extends Node

signal about_to_start
signal about_to_stop
signal state_changed(message: String)

const FlightPath = preload("res://flight_path.gd")

@onready var island = $"../Island"
@onready var water: Node3D = $"../Ocean/Water"
@onready var camera: Camera3D = $"../Ocean/Camera"

var active := false
var path
var started_usec := 0
var paused_usec := 0
var camera_processing := false
var camera_input := false
var ensemble_mode := false
var ensemble_time := 0.0
var ensemble_play_at := 0.0
var ensemble_conductor: Node
var ensemble_started := false


func _ready() -> void:
	island.terrain_changed.connect(_terrain_changed)
	island.visibility_changed.connect(_visibility_changed)
	$"../Instruments".changed.connect(_ensemble_changed)
	$"../Clouds".changed.connect(_ensemble_changed)


func start(preset: String, seconds: float, speed: float, clearance: float, smooth_dome: bool = false) -> String:
	if get_parent().ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview before flight."
	if active:
		return "Stop the current flight first."
	if not island.is_visible_in_tree():
		return "Show the island before starting a flight."
	var candidate = FlightPath.new()
	var error: String = candidate.build(island, water.global_position.y, camera.global_transform, preset, seconds, speed, clearance, smooth_dome)
	if not error.is_empty():
		return error
	about_to_start.emit()
	ensemble_mode = false
	path = candidate
	started_usec = Time.get_ticks_usec()
	paused_usec = 0
	camera_processing = camera.is_processing()
	camera_input = camera.is_processing_input()
	camera.set_process(false)
	camera.set_process_input(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	active = true
	camera.global_transform = path.pose_at(0.0)
	state_changed.emit("Automatic flight running.")
	return ""


func start_ensemble(candidate) -> String:
	if get_parent().ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview before flight."
	if active or get_parent().preview_paused:
		return "Stop the current flight and resume the preview first."
	if not candidate.recommendation.is_empty():
		return "Approve the recommended ensemble settings before starting."
	var selected: Node = candidate.conductor
	if selected.selected_path != candidate.midi_path or selected.looping:
		return "Choose the flight MIDI and disable conductor looping before capturing or starting the flight."
	var load_error: String = selected.load_file(candidate.midi_path)
	if not load_error.is_empty():
		return load_error
	if selected.source_notes != candidate.midi.notes or absf(selected.duration - candidate.score_duration) > 0.000001:
		return "The MIDI changed after preflight. Prepare the flight again."
	about_to_start.emit()
	path = candidate
	ensemble_mode = true
	ensemble_time = 0.0
	ensemble_play_at = maxf(0.0, path.intro - path.lead)
	ensemble_conductor = selected
	ensemble_started = false
	camera_processing = camera.is_processing()
	camera_input = camera.is_processing_input()
	camera.set_process(false)
	camera.set_process_input(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	started_usec = Time.get_ticks_usec()
	paused_usec = 0
	active = true
	camera.global_transform = path.pose_at(0.0)
	ensemble_conductor.playback_ended.connect(_ensemble_ended)
	get_parent()._stop_music()
	if ensemble_play_at == 0.0:
		var error := _start_ensemble_score()
		if not error.is_empty():
			stop("Ensemble flight failed: " + error)
			return error
	state_changed.emit("Ensemble flight running; MIDI tempo is unchanged.")
	return ""


func _start_ensemble_score() -> String:
	var error: String = ensemble_conductor.play()
	if error.is_empty():
		ensemble_started = true
	return error


func _physics_process(delta: float) -> void:
	if not active or not ensemble_mode or paused_usec != 0:
		return
	if not is_instance_valid(ensemble_conductor):
		stop("Ensemble flight stopped: conductor removed.")
		return
	if ensemble_conductor.active and ensemble_conductor.paused:
		return
	ensemble_time += delta
	if not ensemble_started and ensemble_time + 0.000001 >= ensemble_play_at:
		var error := _start_ensemble_score()
		if not error.is_empty():
			stop("Ensemble flight failed: " + error)
			return
	camera.global_transform = path.pose_at(maxf(0.0, ensemble_time - path.preparation))
	if ensemble_time >= path.preparation + path.duration:
		stop("Ensemble flight complete.")


func _ensemble_ended(completed: bool, message: String) -> void:
	if active and ensemble_mode and not completed:
		stop("Ensemble flight stopped: " + message)


func _ensemble_changed() -> void:
	if active and ensemble_mode:
		stop("Ensemble flight stopped: instruments or clouds changed.")


func stop(message: String = "Automatic flight stopped.") -> void:
	if not active:
		return
	var now := paused_usec if paused_usec != 0 else Time.get_ticks_usec()
	camera.global_transform = pose_at_usec(now)
	about_to_stop.emit()
	active = false
	if ensemble_mode and is_instance_valid(ensemble_conductor):
		if ensemble_conductor.playback_ended.is_connected(_ensemble_ended):
			ensemble_conductor.playback_ended.disconnect(_ensemble_ended)
		if message != "Ensemble flight complete." and ensemble_started:
			ensemble_conductor.stop(message)
	paused_usec = 0
	camera.set_process(camera_processing)
	camera.set_process_input(camera_input)
	state_changed.emit(message)


func pause() -> void:
	if active and paused_usec == 0:
		paused_usec = Time.get_ticks_usec()
		camera.global_transform = pose_at_usec(paused_usec)


func resume() -> void:
	if active and paused_usec != 0:
		started_usec += Time.get_ticks_usec() - paused_usec
		paused_usec = 0


func pose_at_usec(timestamp: int) -> Transform3D:
	if ensemble_mode:
		return path.pose_at(maxf(0.0, ensemble_time - path.preparation))
	return path.pose_at(float(maxi(0, timestamp - started_usec)) / 1000000.0)


func _process(_delta: float) -> void:
	if not active or paused_usec != 0:
		return
	if ensemble_mode:
		return
	var now := Time.get_ticks_usec()
	camera.global_transform = pose_at_usec(now)
	if float(now - started_usec) / 1000000.0 >= path.duration:
		stop("Automatic flight complete.")


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return
		if event.physical_keycode in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E] or event.keycode in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E]:
			stop("Manual camera control.")
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		stop("Manual camera control.")
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _terrain_changed() -> void:
	stop("Flight stopped: the island changed.")


func _visibility_changed() -> void:
	if not island.is_visible_in_tree():
		stop("Flight stopped: the island is hidden.")
