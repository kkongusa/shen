extends Node

# Plays a swarm show live while the camera is steered, keeping only the camera
# path, then renders the same show offline with fixed time steps.
signal status_changed(message: String)

const ShowCamera = preload("res://show_camera.gd")
const SettingsFile = preload("res://settings_file.gd")
const TAIL_SECONDS := 3.0

var swarm: Node3D
var app: Node
var folder := ""  # empty: the project's render folder
var stage := ""  # "", "show", "tail" or "render"
var show_path := ""
var movie_path := ""
var movie_size := Vector2i.ZERO
var movie_fps := 0
var tail := 0.0
var elapsed := 0.0
var recorded := {}
var path: RefCounted


func setup(value: Node3D) -> void:
	swarm = value
	app = swarm.get_parent()
	# The panel is ready before the app's @onready references are.
	app.get_node("OfflineExport").status_changed.connect(_export_status)


func busy() -> bool:
	return not stage.is_empty()


func output_folder() -> String:
	if not folder.is_empty():
		return folder
	var directory := ProjectSettings.globalize_path("res://").trim_suffix("/")
	while directory != directory.get_base_dir():
		if DirAccess.dir_exists_absolute(directory.path_join("build_support")):
			return directory.path_join("render")
		directory = directory.get_base_dir()
	return ProjectSettings.globalize_path("user://render")


func start(size: Vector2i, fps: int) -> String:
	if busy():
		return "The previous show recording is not finished."
	if swarm.show_controller.active:
		return "Stop the current show before starting another."
	if app.offline_export.active:
		return "Wait for the current export to finish."
	if app.take_capture.active or app.recorder.state != app.recorder.State.IDLE:
		return "Stop the current recording first."
	var size_error: String = app.offline_export.validate_output(size.x, size.y, fps)
	if not size_error.is_empty():
		return size_error
	var directory := output_folder()
	var made := DirAccess.make_dir_recursive_absolute(directory)
	if made != OK:
		return "Cannot create %s: %s" % [directory, error_string(made)]
	# The render starts from the scene as it is now, not as the show leaves it.
	var settings := SettingsFile.new()
	var snapshot: Dictionary = settings._snapshot(app).duplicate(true)
	var error: String = settings._validate(snapshot, app)
	if not error.is_empty():
		return "Cannot record the show: " + error
	var wave_times := []
	for parameter in app.ocean.get_node("Water").parameters:
		wave_times.append(parameter.time)
	recorded = {"settings": snapshot, "preferences": app.general_settings.values.duplicate(true), "wave_times": wave_times}
	error = swarm.show_controller.start()
	if not error.is_empty():
		return error
	var base := _unused_name(directory)
	show_path = base + ".json"
	movie_path = base + ".mp4"
	movie_size = size
	movie_fps = fps
	path = ShowCamera.new()
	elapsed = 0.0
	stage = "show"
	_sample(0.0)
	var instruction := "The camera will tour the instruments" if swarm.state.show.get("tour_enabled", false) else "Steer the camera now"
	status_changed.emit("%s; %s is rendered after the show." % [instruction, movie_path.get_file()])
	return ""


func _unused_name(directory: String) -> String:
	var now := Time.get_datetime_dict_from_system()
	var stem := directory.path_join("swarm-%04d%02d%02d-%02d%02d%02d" % [
		now.year, now.month, now.day, now.hour, now.minute, now.second])
	var base := stem
	var number := 2
	while FileAccess.file_exists(base + ".json") or FileAccess.file_exists(base + ".mp4") or FileAccess.file_exists(base + "-chapters.txt"):
		base = "%s-%d" % [stem, number]
		number += 1
	return base


func _sample(delta: float) -> void:
	elapsed += delta
	path.record(ShowCamera.key(swarm.show_controller), delta, app.ocean.get_node("Camera"))


func _process(delta: float) -> void:
	if stage not in ["show", "tail"] or app.preview_paused:
		return
	if stage == "show":
		if swarm.show_controller.active:
			if swarm.state.running:
				_sample(delta)
		elif swarm.show_controller.last_status.begins_with("Show complete"):
			stage = "tail"
			tail = 0.0
		else:
			_finish("The show stopped early, so it was not rendered.")
	else:
		tail += delta
		_sample(delta)
		if tail >= TAIL_SECONDS:
			_render()


func _render() -> void:
	recorded.duration = elapsed
	recorded.camera = path.segments
	var text := JSON.stringify(recorded, "", true, true)
	var file := FileAccess.open(show_path, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.flush()
	if file == null or file.get_error() != OK:
		_finish("Cannot save the recorded show " + show_path.get_file())
		return
	file.close()
	stage = "render"
	var error: String = app.offline_export.start(show_path, movie_path, movie_size.x, movie_size.y, movie_fps, app, false, false, true)
	if not error.is_empty():
		_finish("Saved %s but could not render it: %s" % [show_path.get_file(), error])


func _export_status(message: String) -> void:
	if stage != "render":
		return
	if app.offline_export.active:
		status_changed.emit("Rendering %s: %s" % [movie_path.get_file(), message])
	else:
		_finish(message)


func _finish(message: String) -> void:
	stage = ""
	recorded = {}
	path = null
	status_changed.emit(message)
	app.status.text = "Show recording: " + message
