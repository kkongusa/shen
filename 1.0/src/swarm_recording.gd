extends Node

# Records a swarm show as a take, then renders that take to an MP4.
signal status_changed(message: String)

const TAIL_SECONDS := 3.0

var swarm: Node3D
var app: Node
var folder := ""  # empty: the project's render folder
var stage := ""  # "", "show", "tail" or "render"
var take_path := ""
var movie_path := ""
var movie_size := Vector2i.ZERO
var movie_fps := 0
var tail := 0.0
var take_message := ""
var export_message := ""


func setup(value: Node3D) -> void:
	swarm = value
	app = swarm.get_parent()
	# The panel is ready before the app's @onready references are.
	app.get_node("TakeCapture").status_changed.connect(func(message): take_message = message)
	app.get_node("OfflineExport").status_changed.connect(_export_status)


func busy() -> bool:
	return not stage.is_empty()


func output_folder() -> String:
	if not folder.is_empty():
		return folder
	var path := ProjectSettings.globalize_path("res://").trim_suffix("/")
	while path != path.get_base_dir():
		if DirAccess.dir_exists_absolute(path.path_join("build_support")):
			return path.path_join("render")
		path = path.get_base_dir()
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
	var directory := output_folder()
	var made := DirAccess.make_dir_recursive_absolute(directory)
	if made != OK:
		return "Cannot create %s: %s" % [directory, error_string(made)]
	var base := _unused_name(directory)
	take_path = base + ".json"
	movie_path = base + ".mp4"
	movie_size = size
	movie_fps = fps
	var error: String = app.take_capture.start(take_path, app)
	if not error.is_empty():
		return "Cannot record the show: " + error
	error = swarm.show_controller.start()
	if not error.is_empty():
		app.take_capture.discard()
		return error
	stage = "show"
	status_changed.emit("Recording the show to %s" % take_path.get_file())
	return ""


func _unused_name(directory: String) -> String:
	var now := Time.get_datetime_dict_from_system()
	var stem := directory.path_join("swarm-%04d%02d%02d-%02d%02d%02d" % [
		now.year, now.month, now.day, now.hour, now.minute, now.second])
	var base := stem
	var number := 2
	while FileAccess.file_exists(base + ".json") or FileAccess.file_exists(base + ".mp4"):
		base = "%s-%d" % [stem, number]
		number += 1
	return base


func _process(delta: float) -> void:
	if stage == "show":
		if not app.take_capture.active:
			_finish("Recording ended before the show did, so nothing was rendered. " + take_message)
		elif not swarm.show_controller.active:
			if swarm.show_controller.last_status.begins_with("Show complete"):
				stage = "tail"
				tail = 0.0
			else:
				app.take_capture.stop()
				_finish("The show stopped early, so it was not rendered. " + take_message)
	elif stage == "tail" and not app.preview_paused:
		tail += delta
		if tail >= TAIL_SECONDS or not app.take_capture.active:
			_render()


func _render() -> void:
	if app.take_capture.active:
		app.take_capture.stop()
	if not FileAccess.file_exists(take_path):
		_finish(take_message)
		return
	stage = "render"
	var error: String = app.offline_export.start(take_path, movie_path, movie_size.x, movie_size.y, movie_fps, app)
	if not error.is_empty():
		_finish("Saved take %s but could not render it: %s" % [take_path.get_file(), error])


func _export_status(message: String) -> void:
	if stage != "render":
		return
	export_message = message
	if app.offline_export.active:
		status_changed.emit("Rendering %s: %s" % [movie_path.get_file(), message])
	else:
		_finish(message)


func _finish(message: String) -> void:
	stage = ""
	status_changed.emit(message)
	app.status.text = "Show recording: " + message
