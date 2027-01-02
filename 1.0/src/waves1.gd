extends Node

signal swarm_midi_cue_status(message: String)

const MidiFile = preload("res://midi_file.gd")
const WavFile = preload("res://wav_file.gd")
const AudioLevel = preload("res://audio_level.gd")
const SettingsFile = preload("res://settings_file.gd")
const SwarmMidiCue = preload("res://swarm_midi_cue.gd")
const TakeFile = preload("res://take_file.gd")
const MAX_BASS_NOTE := 60
const DECAY_SECONDS := 0.75
const ANALYSIS_INTERVAL := 1.0 / 30.0
const EXPORT_SIZES := [Vector2i(854, 480), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(3840, 2160), Vector2i(7680, 4320)]
const EXPORT_RATES := [24, 30, 60]
const DEFAULT_WINDOW_SIZE := Vector2i(1440, 900)
const MIN_WINDOW_SIZE := Vector2i(800, 720)
const WINDOW_SIZE_STEP := Vector2i(160, 100)
const MIN_UI_SCALE := 0.6
const MAX_UI_SCALE := 1.4
const UI_SCALE_STEP := 0.1

enum Mode { MIDI, AUDIO }

@onready var ocean = $Ocean
@onready var ocean_controls = $Controls/Panel/Layout/SettingsButtons/Ocean
@onready var music: AudioStreamPlayer = $Music
@onready var status: Label = $Controls/Panel/Layout/Status
@onready var play_button: Button = $Controls/Panel/Layout/Buttons/Play
@onready var midi_button: Button = $Controls/Panel/Layout/Buttons/Midi
@onready var mode_selector: OptionButton = $Controls/Panel/Layout/Mode
@onready var help: Label = $Controls/Panel/Layout/Help
@onready var smoothing_slider: HSlider = $Controls/Panel/Layout/Smoothing/Slider
@onready var strength_slider: HSlider = $Controls/Panel/Layout/Strength/Slider
@onready var ambient_volume_slider: HSlider = $Controls/Panel/Layout/AmbientVolume/Slider
@onready var music_volume_slider: HSlider = $Controls/Panel/Layout/MusicVolume/Slider
@onready var midi_dialog: FileDialog = $Controls/MidiDialog
@onready var audio_dialog: FileDialog = $Controls/AudioDialog
@onready var mood = $Controls/Panel/Layout/Mood
@onready var island_controls = $Controls/Panel/Layout/IslandControls
@onready var flight_controls = $Controls/Panel/Layout/FlightControls
@onready var auto_flight = $AutoFlight
@onready var ripples = $Ripples
@onready var ripple_controls = $Controls/Panel/Layout/SettingsButtons/Ripples
@onready var cloud_controls = $Controls/Panel/Layout/SettingsButtons/Clouds
@onready var instruments = $Instruments
@onready var weather = $Weather
@onready var weather_controls = $Controls/Panel/Layout/SettingsButtons/Weather
@onready var bonfire = $Bonfire
@onready var bonfire_controls = $Controls/Panel/Layout/SettingsButtons/Bonfire
@onready var windmill = $Windmill
@onready var windmill_controls = $Controls/Panel/Layout/SettingsButtons/Windmill
@onready var torches = $Torches
@onready var torch_controls = $Controls/Panel/Layout/SettingsButtons/Torches
@onready var signs = $Signs
@onready var sign_controls = $Controls/Panel/Layout/SettingsButtons/Signs
@onready var island_objects = $IslandObjects
@onready var island_object_controls = $Controls/Panel/Layout/SettingsButtons/Scenery
@onready var swarm = $Swarm
@onready var swarm_controls = $Controls/Panel/Layout/SettingsButtons/Swarm
var xylophone: Node3D:
	get:
		return get_node("Instruments").get_instrument("xylophone")
@onready var xylophone_controls = $Controls/Panel/Layout/SettingsButtons/Xylophone
@onready var performance_controls = $Controls/Panel/Layout/SettingsButtons/Performance
@onready var general_settings = $Controls/Panel/Layout/Header/GeneralSettings
@onready var import_settings_dialog: FileDialog = $Controls/ImportSettingsDialog
@onready var export_settings_dialog: FileDialog = $Controls/ExportSettingsDialog
@onready var recorder = $Recorder
@onready var take_capture = $TakeCapture
@onready var offline_export = $OfflineExport
@onready var record_dialog: FileDialog = $Controls/RecordDialog
@onready var take_save_dialog: FileDialog = $Controls/TakeSaveDialog
@onready var take_open_dialog: FileDialog = $Controls/TakeOpenDialog
@onready var preview_pause: Button = $Controls/Panel/Layout/Buttons/PreviewPause
@onready var offline_options: ConfirmationDialog = $Controls/OfflineOptions
@onready var offline_output_dialog: FileDialog = $Controls/OfflineOutputDialog
@onready var resolution_choice: OptionButton = $Controls/OfflineOptions/Layout/Resolution/Choice
@onready var fps_choice: OptionButton = $Controls/OfflineOptions/Layout/FrameRate/Choice
@onready var score_render: CheckBox = $Controls/OfflineOptions/Layout/ScoreRender
@onready var offline_debug: CheckBox = $Controls/OfflineOptions/Layout/Debug
@onready var record_mode: OptionButton = $Controls/Panel/Layout/Recording/Mode
@onready var record_start: Button = $Controls/Panel/Layout/Recording/Start
@onready var record_stop: Button = $Controls/Panel/Layout/Recording/Stop
@onready var render_take: Button = $Controls/Panel/Layout/Recording/Export
@onready var record_status: Label = $Controls/Panel/Layout/RecordingStatus

var notes: Array = []
var ensemble_preview_active := false
var baselines: Array = []
var midi_path := ""
var audio_path := ""
var next_note := 0
var energy := 0.0
var last_time := 0.0
var last_analysis_time := -ANALYSIS_INTERVAL
var audio_level: RefCounted
var audio_target := 0.0
var midi_target := 0.0
var mode := Mode.MIDI
var ambient_bus := ""
var music_bus := ""
var selected_take := ""
var preview_paused := false
var preview_water_process_mode: Node.ProcessMode
var preview_camera_process_mode: Node.ProcessMode
var preview_ripple_process_mode: Node.ProcessMode
var preview_disable_3d := false
var preview_max_fps := 0
var paused_audio: Array[Node] = []
var use_preferences := true
var preferences_path := "user://preferences.cfg"
var swarm_midi_cue: RefCounted
var transform_tool: Node
var word_box: Node3D
var audio_monitor: HBoxContainer

func _ready() -> void:
	_set_default_window_size()
	ambient_bus = _create_audio_bus("WavesAmbient")
	music_bus = _create_audio_bus("WavesMusic")
	ocean.get_node("OceanAudioPlayer").bus = ambient_bus
	ocean.get_node("WindAudioPlayer").bus = ambient_bus
	music.bus = music_bus
	_set_volume(ambient_bus, ambient_volume_slider.value, $Controls/Panel/Layout/AmbientVolume/Value)
	_set_volume(music_bus, music_volume_slider.value, $Controls/Panel/Layout/MusicVolume/Value)
	ambient_volume_slider.value_changed.connect(func(value): _set_volume(ambient_bus, value, $Controls/Panel/Layout/AmbientVolume/Value))
	music_volume_slider.value_changed.connect(func(value): _set_volume(music_bus, value, $Controls/Panel/Layout/MusicVolume/Value))
	for cascade in ocean.get_node("Water").parameters:
		baselines.append({"displacement": cascade.displacement_scale, "foam": cascade.foam_amount})
	ocean_controls.initialize()
	play_button.pressed.connect(_play)
	$Controls/Panel/Layout/Buttons/Stop.pressed.connect(_stop)
	midi_button.pressed.connect(func(): midi_dialog.popup_centered_ratio(0.8))
	$Controls/Panel/Layout/Buttons/Audio.pressed.connect(func(): audio_dialog.popup_centered_ratio(0.8))
	midi_dialog.file_selected.connect(_load_midi)
	audio_dialog.file_selected.connect(_load_audio)
	$Controls/Panel/Layout/SettingsButtons/Import.pressed.connect(func(): import_settings_dialog.popup_centered_ratio(0.8))
	$Controls/Panel/Layout/SettingsButtons/Export.pressed.connect(func(): export_settings_dialog.popup_centered_ratio(0.8))
	preview_pause.pressed.connect(_toggle_preview_pause)
	$Controls/Panel/Layout/Buttons.move_child(preview_pause, 1)
	import_settings_dialog.file_selected.connect(_import_settings)
	export_settings_dialog.file_selected.connect(_export_settings)
	record_mode.add_item("Real time")
	record_mode.add_item("Offline")
	record_mode.item_selected.connect(func(_index): _update_recording_controls())
	record_start.pressed.connect(_choose_recording)
	record_stop.pressed.connect(_stop_recording)
	render_take.pressed.connect(func(): take_open_dialog.popup_centered_ratio(0.8))
	record_dialog.file_selected.connect(_start_recording)
	take_save_dialog.file_selected.connect(_start_take)
	take_open_dialog.file_selected.connect(_select_take)
	offline_options.confirmed.connect(func(): offline_output_dialog.popup_centered_ratio(0.8))
	offline_output_dialog.file_selected.connect(_start_offline_export)
	recorder.status_changed.connect(_recording_status_changed)
	take_capture.status_changed.connect(_recording_status_changed)
	offline_export.status_changed.connect(_recording_status_changed)
	for label in ["SD 854 × 480", "HD 1280 × 720", "Full HD 1920 × 1080", "4K 3840 × 2160", "8K 7680 × 4320"]:
		resolution_choice.add_item(label)
	resolution_choice.select(2)
	for fps in EXPORT_RATES:
		fps_choice.add_item("%d fps" % fps)
	fps_choice.select(2)
	_update_recording_controls()
	$Clouds.playback_changed.connect(xylophone_controls.update_controls)
	swarm_midi_cue = SwarmMidiCue.new()
	swarm_midi_cue.initialize(swarm, $Clouds, _on_swarm_midi_action_result, _on_swarm_midi_cloud_missing, _on_swarm_launch_proximity_missed, _on_swarm_ensemble_finished)
	music.finished.connect(_stop)
	mode_selector.add_item("MIDI notes + matching WAV", Mode.MIDI)
	mode_selector.add_item("Audio reactive (WAV only)", Mode.AUDIO)
	mode_selector.item_selected.connect(_set_mode)
	smoothing_slider.value_changed.connect(func(value): $Controls/Panel/Layout/Smoothing/Value.text = "%.1f s" % value)
	strength_slider.value_changed.connect(func(value): $Controls/Panel/Layout/Strength/Value.text = "%.1f" % value)
	_load_midi(ProjectSettings.globalize_path("res://demo.mid"))
	_load_audio(ProjectSettings.globalize_path("res://demo.wav"))
	general_settings.install_default_buttons()
	if use_preferences:
		general_settings.initialize()
	word_box = preload("res://word_box.gd").new()
	word_box.name = "WordBox"
	add_child(word_box)
	transform_tool = preload("res://transform_tool.gd").new()
	transform_tool.name = "TransformTool"
	add_child(transform_tool)
	audio_monitor = preload("res://audio_monitor.gd").new()
	$Controls/Panel/Layout.add_child(audio_monitor)
	$Controls/Panel/Layout.move_child(audio_monitor, $Controls/Panel/Layout/Buttons.get_index() + 1)

func _swarm_midi_message(text: String) -> void:
	status.text = ("Swarm MIDI: " if swarm.state.ensemble_conductor_id.is_empty() else "Swarm ensemble: ") + text
	swarm_midi_cue_status.emit(text)

func _on_swarm_midi_action_result(action: String, request_id: String, error: String, cloud_id: String) -> void:
	if request_id != SwarmMidiCue.REQUEST_ID:
		return
	if not error.is_empty():
		_swarm_midi_message(error)
		return
	if action != "play":
		_swarm_midi_message("Ensemble cue accepted: " + swarm.ENSEMBLE_ACTIONS[action] + ".")
		return
	_stop_music()
	var index: int = $Clouds.find_cloud_index(cloud_id)
	if index >= 0:
		_swarm_midi_message("Started MIDI for cloud %d." % (index + 1))
	else:
		_swarm_midi_message("MIDI started, but the selected cloud no longer exists.")

func _on_swarm_midi_cloud_missing() -> void:
	var label := "cloud" if swarm.state.ensemble_conductor_id.is_empty() else "conductor"
	_swarm_midi_message("The selected %s no longer exists. Choose another and apply the configuration." % label)

func _on_swarm_launch_proximity_missed() -> void:
	_swarm_midi_message("The swarm did not reach the %s distance during its launch." % (
		"MIDI start" if swarm.state.ensemble_conductor_id.is_empty() else "ensemble cue"))

func _on_swarm_ensemble_finished(action: String, request_id: String, error: String, cloud_id: String) -> void:
	if request_id != SwarmMidiCue.REQUEST_ID:
		return
	if not error.is_empty():
		_swarm_midi_message(error)
	elif action == "raise_then_play":
		_stop_music()
		_swarm_midi_message("Ensemble surfaced; started MIDI for conductor cloud %d." % ($Clouds.find_cloud_index(cloud_id) + 1))
	else:
		_swarm_midi_message("Ensemble %s." % ("raised" if action == "raise" else "lowered"))

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed):
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	if event.keycode == KEY_H and not event.shift_pressed:
		ocean_controls.pressed.emit()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_U and not event.shift_pressed:
		$Controls/Panel.visible = not $Controls/Panel.visible
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_P and not event.shift_pressed:
		if not preview_pause.disabled:
			_toggle_preview_pause()
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_PLUS, KEY_EQUAL, KEY_KP_ADD]:
		_resize_window(1)
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_MINUS, KEY_KP_SUBTRACT] and not event.shift_pressed:
		_resize_window(-1)
		get_viewport().set_input_as_handled()

func _set_default_window_size() -> void:
	if DisplayServer.get_name() == "Wayland" or DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		return
	# Godot hides --resolution from scripts; a non-default size means one was requested.
	if DisplayServer.window_get_size() != DEFAULT_WINDOW_SIZE:
		return
	var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var size := Vector2i(mini(DEFAULT_WINDOW_SIZE.x, usable.size.x), mini(DEFAULT_WINDOW_SIZE.y, usable.size.y))
	DisplayServer.window_set_size(size)
	DisplayServer.window_set_position(usable.position + (usable.size - size) / 2)

func _resize_window(direction: int) -> void:
	if DisplayServer.get_name() == "Wayland":
		var window := get_window()
		window.content_scale_factor = clampf(snappedf(window.content_scale_factor + direction * UI_SCALE_STEP, UI_SCALE_STEP), MIN_UI_SCALE, MAX_UI_SCALE)
		status.text = "Wayland: window resizing is unavailable; UI scale is %d%%." % roundi(window.content_scale_factor * 100.0)
		return
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		status.text = "Exit fullscreen or maximized mode before resizing the window."
		return
	var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var minimum := Vector2i(mini(MIN_WINDOW_SIZE.x, usable.size.x), mini(MIN_WINDOW_SIZE.y, usable.size.y))
	var requested := DisplayServer.window_get_size() + direction * WINDOW_SIZE_STEP
	var size := Vector2i(clampi(requested.x, minimum.x, usable.size.x), clampi(requested.y, minimum.y, usable.size.y))
	DisplayServer.window_set_size(size)

func _import_settings(path: String) -> void:
	if take_capture.active:
		status.text = "Stop capturing the take before importing settings."
		return
	var error: String = SettingsFile.new().import_settings(self, path)
	status.text = "Settings import failed: " + error if not error.is_empty() else "Settings imported: " + path.get_file()

func _export_settings(path: String) -> void:
	var error: String = SettingsFile.new().export_settings(self, path)
	status.text = "Settings export failed: " + error if not error.is_empty() else "Settings exported: " + path.get_file()

func _start_recording(path: String) -> void:
	if ensemble_preview_active:
		_recording_status_changed("Apply or cancel the temporary ensemble preview before recording.")
		return
	if preview_paused:
		_recording_status_changed("Resume the preview before recording.")
		return
	var error: String = recorder.start(path, ocean.get_node("Camera"))
	if not error.is_empty():
		_recording_status_changed("Recording failed: " + error)

func _choose_recording() -> void:
	if record_mode.selected == 0:
		record_dialog.popup_centered_ratio(0.8)
	else:
		take_save_dialog.popup_centered_ratio(0.8)

func _start_take(path: String) -> void:
	if preview_paused:
		_recording_status_changed("Resume the preview before capturing a take.")
		return
	var error: String = take_capture.start(path, self)
	if not error.is_empty():
		_recording_status_changed("Take failed: " + error)

func _select_take(path: String) -> void:
	var take := TakeFile.new()
	var error := take.load_take(path, self, false)
	if not error.is_empty():
		_recording_status_changed("Cannot open take: " + error)
		return
	selected_take = path
	score_render.button_pressed = take.data.get("score_camera", {}).get("start") != null
	offline_options.popup_centered()

func _start_offline_export(path: String) -> void:
	var size: Vector2i = EXPORT_SIZES[resolution_choice.selected]
	var fps: int = EXPORT_RATES[fps_choice.selected]
	var error: String = offline_export.start(selected_take, path, size.x, size.y, fps, self, offline_debug.button_pressed, score_render.button_pressed)
	if not error.is_empty():
		_recording_status_changed("Offline export failed: " + error)

func _stop_recording() -> void:
	if take_capture.active:
		take_capture.stop()
	elif offline_export.active:
		offline_export.cancel()
	else:
		recorder.stop()

func _recording_status_changed(message: String) -> void:
	record_status.text = message
	if preview_paused and recorder.state == recorder.State.FINALIZING:
		preview_disable_3d = recorder.previous_disable_3d
		get_viewport().disable_3d = true
	_update_recording_controls()

func _toggle_preview_pause() -> void:
	if not preview_paused and (recorder.state == recorder.State.PREPARING or recorder.state == recorder.State.FINALIZING):
		_recording_status_changed("Wait for recording preparation or finalization before changing pause.")
		return
	var pausing := not preview_paused
	var pause_export: bool = general_settings.values.pause_export
	if offline_export.active and ((pausing and pause_export) or (not pausing and offline_export.paused)):
		var error: String = offline_export.set_paused(pausing)
		if not error.is_empty():
			_recording_status_changed(error)
			return
	if pausing and general_settings.values.pause_capture:
		var error: String = take_capture.set_paused(true) if take_capture.active else recorder.set_paused(true)
		if not error.is_empty():
			if offline_export.active and offline_export.paused:
				var rollback: String = offline_export.set_paused(false)
				if not rollback.is_empty():
					error += " " + rollback
			_recording_status_changed("Cannot pause capture: " + error)
			return
	elif not pausing:
		if take_capture.paused:
			take_capture.set_paused(false)
		if recorder.paused:
			recorder.set_paused(false)
	var water: Node = ocean.get_node("Water")
	var camera: Node = ocean.get_node("Camera")
	var viewport := get_viewport()
	if not preview_paused:
		if general_settings.values.pause_audio:
			_pause_audio(self)
		auto_flight.pause()
		preview_water_process_mode = water.process_mode
		preview_camera_process_mode = camera.process_mode
		preview_ripple_process_mode = ripples.process_mode
		preview_disable_3d = viewport.disable_3d
		preview_max_fps = Engine.max_fps
		water.process_mode = Node.PROCESS_MODE_DISABLED
		camera.process_mode = Node.PROCESS_MODE_DISABLED
		ripples.process_mode = Node.PROCESS_MODE_DISABLED
		viewport.disable_3d = true
		if Engine.max_fps == 0 or Engine.max_fps > 15:
			Engine.max_fps = 15
		preview_paused = true
	else:
		water.process_mode = preview_water_process_mode
		camera.process_mode = preview_camera_process_mode
		ripples.process_mode = preview_ripple_process_mode
		viewport.disable_3d = preview_disable_3d
		Engine.max_fps = preview_max_fps
		preview_paused = false
		auto_flight.resume()
		for player in paused_audio:
			if is_instance_valid(player):
				player.stream_paused = false
		paused_audio.clear()
	preview_pause.text = "Resume" if preview_paused else "Pause"
	$Hail.set_paused(preview_paused)
	weather.set_paused(preview_paused)
	bonfire.set_paused(preview_paused)
	windmill.set_paused(preview_paused)
	torches.set_paused(preview_paused)
	swarm.set_paused(preview_paused)
	play_button.disabled = preview_paused
	_update_recording_controls()

func _pause_audio(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
		if node.playing and not node.stream_paused:
			node.stream_paused = true
			paused_audio.append(node)
			if not node.stream_paused:
				_pause_pending_audio(node)
	for child in node.get_children():
		_pause_audio(child)

func _pause_pending_audio(player: Node) -> void:
	await get_tree().process_frame
	if preview_paused and is_instance_valid(player) and paused_audio.has(player):
		player.stream_paused = true

func _update_recording_controls() -> void:
	var busy: bool = recorder.state != recorder.State.IDLE or take_capture.active or offline_export.active
	var offline := record_mode.selected == 1
	preview_pause.disabled = not preview_paused and (recorder.state == recorder.State.PREPARING or recorder.state == recorder.State.FINALIZING)
	record_mode.disabled = busy
	record_start.disabled = busy or preview_paused
	record_start.text = "Capture take" if offline else "Start recording"
	record_stop.text = "Cancel export" if offline_export.active else ("Stop take" if offline else "Stop recording")
	record_stop.disabled = not (recorder.state == recorder.State.RECORDING or take_capture.active or (offline_export.active and not offline_export.cancelling))
	render_take.visible = offline
	render_take.disabled = busy
	$Controls/Panel/Layout/SettingsButtons/Import.disabled = take_capture.active
	island_controls.update_controls(take_capture.active)
	ripple_controls.update_controls()
	cloud_controls.update_controls()
	xylophone_controls.update_controls()
	ocean_controls.update_controls()
	performance_controls._refresh()

func _create_audio_bus(prefix: String) -> String:
	var bus_name := "%s_%d" % [prefix, get_instance_id()]
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, "Master")
	return bus_name

func _set_volume(bus_name: String, value: float, label: Label) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	AudioServer.set_bus_mute(index, value <= 0.0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))
	label.text = "%d%%" % roundi(value * 100.0)

func _exit_tree() -> void:
	if preview_paused:
		get_viewport().disable_3d = preview_disable_3d
		Engine.max_fps = preview_max_fps
		preview_paused = false
	for bus_name in [ambient_bus, music_bus]:
		var index := AudioServer.get_bus_index(bus_name)
		if index > 0:
			AudioServer.remove_bus(index)

func _load_midi(path: String) -> void:
	_stop()
	var result: Dictionary = MidiFile.new().load_file(path)
	if result.has("error"):
		midi_path = ""
		notes = []
		status.text = "MIDI error: " + result.error
		return
	notes = result.notes
	midi_path = path
	_show_files()

func _load_audio(path: String) -> void:
	_stop()
	var result: Dictionary = WavFile.new().load_file(path)
	if result.has("error"):
		audio_path = ""
		music.stream = null
		audio_level = null
		status.text = "WAV error: " + result.error
		return
	music.stream = result.stream
	audio_level = AudioLevel.new(result.stream)
	audio_path = path
	_show_files()

func _show_files() -> void:
	var wav_name := audio_path.get_file() if not audio_path.is_empty() else "Not selected"
	if mode == Mode.AUDIO:
		status.text = "WAV: %s" % wav_name
	else:
		var midi_name := midi_path.get_file() if not midi_path.is_empty() else "Not selected"
		status.text = "MIDI: %s (%d notes)\nWAV: %s" % [midi_name, notes.size(), wav_name]

func _set_mode(selected: int) -> void:
	_stop()
	mode = selected
	midi_button.disabled = mode == Mode.AUDIO
	help.text = "Audio loudness drives wave height and foam. Ctrl+H: ocean controls." if mode == Mode.AUDIO else "Bass notes C1–C4 drive wave height and foam. Ctrl+H: ocean controls."
	_show_files()

func _play() -> void:
	if ensemble_preview_active:
		status.text = "Apply or cancel the temporary ensemble preview before playback."
		return
	if preview_paused:
		status.text = "Resume before playing music."
		return
	if audio_path.is_empty():
		status.text = "Choose a WAV audio file."
		return
	if mode == Mode.MIDI and midi_path.is_empty():
		status.text = "Choose a MIDI file and its matching WAV."
		return
	$Clouds.stop_all()
	if not music.playing:
		_capture_baselines()
	_reset()
	music.play()

func _stop() -> void:
	$Clouds.stop_all()
	_stop_music()

func _stop_music() -> void:
	if not music.playing and is_zero_approx(energy):
		_capture_baselines()
	music.stop()
	_reset()

func _capture_baselines() -> void:
	var cascades = ocean.get_node("Water").parameters
	for i in baselines.size():
		baselines[i] = {"displacement": cascades[i].displacement_scale / weather.wave_scale, "foam": cascades[i].foam_amount}

func _reset() -> void:
	next_note = 0
	energy = 0.0
	last_time = 0.0
	last_analysis_time = -ANALYSIS_INTERVAL
	audio_target = 0.0
	midi_target = 0.0
	if is_instance_valid(ocean) and baselines.size() > 0:
		_apply_energy()

func _process(_delta: float) -> void:
	if preview_paused or not music.playing:
		return
	var current_time := maxf(0.0, music.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency())
	current_time = maxf(last_time, current_time)
	var elapsed := current_time - last_time
	if mode == Mode.AUDIO:
		if current_time - last_analysis_time >= ANALYSIS_INTERVAL:
			var rms: float = audio_level.rms_at(current_time)
			audio_target = clampf((linear_to_db(rms) + 60.0) / 42.0, 0.0, 1.0) if rms > 0.0 else 0.0
			last_analysis_time = current_time
		energy = _smoothed(energy, audio_target, elapsed, smoothing_slider.value)
	else:
		midi_target *= exp(-elapsed / DECAY_SECONDS)
		while next_note < notes.size() and notes[next_note].time <= current_time:
			var note: Dictionary = notes[next_note]
			if note.note <= MAX_BASS_NOTE and note.channel != 9:
				var age: float = current_time - note.time
				midi_target = maxf(midi_target, float(note.velocity) / 127.0 * exp(-age / DECAY_SECONDS))
			next_note += 1
		energy = _smoothed(energy, midi_target, elapsed, smoothing_slider.value)
	last_time = current_time
	_apply_energy()

func _smoothed(current: float, target: float, elapsed: float, seconds: float) -> float:
	if seconds <= 0.0:
		return target
	return lerpf(current, target, 1.0 - exp(-elapsed / seconds))

func _apply_energy() -> void:
	var cascades = ocean.get_node("Water").parameters
	for i in cascades.size():
		var displacement: float = baselines[i].displacement * weather.wave_scale * (1.0 + strength_slider.value * energy)
		var foam: float = minf(10.0, baselines[i].foam + 2.5 * strength_slider.value * energy)
		if cascades[i].displacement_scale != displacement:
			cascades[i].displacement_scale = displacement
		if cascades[i].foam_amount != foam:
			cascades[i].foam_amount = foam
