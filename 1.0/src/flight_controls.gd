extends VBoxContainer

const MenuWindow = preload("res://menu_window.gd")
const EnsemblePath = preload("res://ensemble_flight_path.gd")
const EpicPath = preload("res://epic_flight_path.gd")

const PRESETS := ["sequence", "coast", "beach", "orbit", "reveal", "ensemble", "epic"]
const LABELS := ["Cinematic sequence", "Coastal flyby", "Low beach pass", "Island orbit", "Overhead reveal", "Ensemble cinematic", "Epic ensemble"]

@onready var app = get_node("../../../..")
@onready var flight = get_node("../../../../AutoFlight")
@onready var preset: OptionButton = $Actions/Preset
@onready var start_button: Button = $Actions/Start
@onready var stop_button: Button = $Actions/Stop
@onready var options: AcceptDialog = $Options
@onready var duration: SpinBox = $Options/Layout/Duration/Value
@onready var speed: SpinBox = $Options/Layout/Speed/Value
@onready var clearance: SpinBox = $Options/Layout/Clearance/Value
@onready var smooth_dome: CheckBox = $Options/Layout/SmoothDome
@onready var camera_fov: SpinBox = $Options/Layout/CameraFov/Value
@onready var camera_speed: SpinBox = $Options/Layout/CameraSpeed/Value
@onready var camera_speed_reset: Button = $Options/Layout/CameraSpeed/Reset
@onready var camera_info: Label = $Options/Layout/CameraInfo
@onready var status: Label = $"../Status"

var ensemble_options: AcceptDialog
var ensemble_settings: Dictionary = EnsemblePath.DEFAULTS.duplicate(true)
var ensemble_fields := {}
var conductor_choice: OptionButton
var midi_choice: LineEdit
var midi_dialog: FileDialog
var approval: ConfirmationDialog
var recommendation_button: Button
var ensemble_button: Button
var prepare_button: Button
var ensemble_status: Label
var ensemble_preparing := false
var pending_path
var epic_options: AcceptDialog
var epic_button: Button
var epic_fields := {}
var epic_ignore_obstructions: CheckBox


func _ready() -> void:
	for label in LABELS:
		preset.add_item(label)
	start_button.pressed.connect(_start)
	stop_button.pressed.connect(func(): flight.stop())
	$Actions/Options.pressed.connect(func(): MenuWindow.open(options))
	options.about_to_popup.connect(_refresh_camera)
	camera_fov.value_changed.connect(func(value): app.ocean.get_node("Camera").fov = value)
	camera_speed.value_changed.connect(func(value): app.ocean.get_node("Camera")._velocity = value)
	camera_speed_reset.pressed.connect(_reset_camera_speed)
	_build_ensemble_options()
	_build_epic_options()
	preset.item_selected.connect(func(_index): _update_preset())
	flight.state_changed.connect(_state_changed)
	_update_buttons()

func _process(_delta: float) -> void:
	if options.visible:
		var camera: Camera3D = app.ocean.get_node("Camera")
		if not camera_fov.get_line_edit().has_focus():
			camera_fov.set_value_no_signal(camera.fov)
		if not camera_speed.get_line_edit().has_focus():
			camera_speed.set_value_no_signal(camera._velocity)
		var position := camera.global_position
		camera_info.text = "Camera: %.2f, %.2f, %.2f  |  FPS: %d" % [position.x, position.y, position.z, Engine.get_frames_per_second()]


func _refresh_camera() -> void:
	var camera: Camera3D = app.ocean.get_node("Camera")
	camera_fov.set_value_no_signal(camera.fov)
	camera_speed.set_value_no_signal(camera._velocity)
	_update_preset()


func _reset_camera_speed() -> void:
	var camera: Camera3D = app.ocean.get_node("Camera")
	camera._velocity = camera.default_velocity
	camera_speed.set_value_no_signal(camera.default_velocity)


func _start() -> void:
	if PRESETS[preset.selected] == "epic":
		if ensemble_preparing or flight.active:
			return
		ensemble_preparing = true
		_update_buttons()
		status.text = "Checking epic flight clearance and score..."
		await get_tree().process_frame
		await get_tree().process_frame
		var candidate := EpicPath.new()
		var error := candidate.build_epic(app, _epic_snapshot(), clearance.value, epic_ignore_obstructions.button_pressed)
		if error.is_empty():
			error = flight.start_epic(candidate)
		ensemble_preparing = false
		if not error.is_empty():
			status.text = "Epic flight: " + error
		else:
			options.hide()
			epic_options.hide()
		_update_buttons()
		return
	if PRESETS[preset.selected] == "ensemble":
		await _preflight_ensemble()
		return
	if app.preview_paused:
		status.text = "Resume the preview before starting a flight."
		return
	status.text = "Preparing automatic flight..."
	var error: String = flight.start(PRESETS[preset.selected], duration.value, speed.value, clearance.value, smooth_dome.button_pressed)
	if not error.is_empty():
		status.text = error
	_update_buttons()


func _state_changed(message: String) -> void:
	status.text = message
	_update_buttons()


func _update_buttons() -> void:
	start_button.disabled = flight.active or ensemble_preparing
	stop_button.disabled = not flight.active


func settings_snapshot() -> Dictionary:
	return {
		"preset": PRESETS[preset.selected],
		"duration": duration.value,
		"speed": speed.value,
		"clearance": clearance.value,
		"smooth_dome": smooth_dome.button_pressed,
		"ensemble": _ensemble_snapshot(),
		"epic": _epic_snapshot(),
	}


func apply_settings(data: Dictionary) -> void:
	preset.select(PRESETS.find(data.get("preset", "sequence")))
	duration.set_value_no_signal(data.get("duration", 60.0))
	speed.set_value_no_signal(data.get("speed", 1.0))
	clearance.set_value_no_signal(data.get("clearance", 3.0))
	smooth_dome.set_pressed_no_signal(data.get("smooth_dome", false))
	ensemble_settings = data.get("ensemble", EnsemblePath.DEFAULTS).duplicate(true)
	_refresh_ensemble_fields()
	var epic: Dictionary = data.get("epic", EpicPath.DEFAULT_EPIC)
	for key in epic_fields:
		if key == "emergence":
			epic_fields[key].set_pressed_no_signal(epic.get(key, true))
		else:
			epic_fields[key].set_value_no_signal(epic[key])
	_update_preset()


func _update_preset() -> void:
	var ensemble: bool = PRESETS[preset.selected] == "ensemble"
	var epic: bool = PRESETS[preset.selected] == "epic"
	duration.editable = not ensemble and not epic
	speed.editable = duration.editable
	smooth_dome.disabled = ensemble or epic
	ensemble_button.visible = ensemble
	if epic_button != null:
		epic_button.visible = epic
	duration.tooltip_text = "Set duration in Epic ensemble settings." if epic else ("Ensemble duration is controlled by MIDI duration percentage." if ensemble else "")
	speed.tooltip_text = duration.tooltip_text


func _build_epic_options() -> void:
	epic_button = Button.new()
	epic_button.text = "Epic ensemble settings..."
	options.get_node("Layout").add_child(epic_button)
	epic_options = AcceptDialog.new()
	epic_options.title = "Epic ensemble flight"
	epic_options.ok_button_text = "Close"
	add_child(epic_options)
	var layout := VBoxContainer.new()
	epic_options.add_child(layout)
	var help := Label.new()
	help.text = "Uses the nearest ensemble and its configured looping MIDI."
	layout.add_child(help)
	var labels := ["Flight duration (s)", "Approach distance (m)", "Skim height (m)", "Close-pass standoff (m)",
		"Conductor climb height (m)", "Hover per instrument (s)", "Instrument rise (s)", "Instrument lowering (s)"]
	var i := 0
	for key in EpicPath.LIMITS:
		var limits: Array = EpicPath.LIMITS[key]
		var field := _number(layout, labels[i], limits[0], limits[1], 0.5)
		field.set_value_no_signal(EpicPath.DEFAULT_EPIC[key])
		epic_fields[key] = field
		i += 1
	var emergence := CheckBox.new()
	emergence.text = "Submerge, raise and lower instruments"
	emergence.button_pressed = EpicPath.DEFAULT_EPIC.emergence
	layout.add_child(emergence)
	epic_fields.emergence = emergence
	epic_ignore_obstructions = CheckBox.new()
	epic_ignore_obstructions.text = "Ignore camera obstructions (diagnostic)"
	epic_ignore_obstructions.tooltip_text = "Fly the direct route without climbing over or routing around terrain, instruments, or clouds. Not saved."
	layout.add_child(epic_ignore_obstructions)
	epic_button.pressed.connect(func(): MenuWindow.open(epic_options))
	_update_preset()


func _epic_snapshot() -> Dictionary:
	var result := {}
	for key in epic_fields:
		result[key] = epic_fields[key].button_pressed if key == "emergence" else epic_fields[key].value
	return result


func _build_ensemble_options() -> void:
	ensemble_button = Button.new()
	ensemble_button.text = "Ensemble cinematic settings..."
	options.get_node("Layout").add_child(ensemble_button)
	options.get_node("Layout").move_child(ensemble_button, 4)
	ensemble_button.pressed.connect(func():
		_refresh_ensemble_fields()
		MenuWindow.open(ensemble_options, Vector2i(760, 640))
	)
	ensemble_options = AcceptDialog.new()
	ensemble_options.title = "Ensemble cinematic flight"
	ensemble_options.ok_button_text = "Close"
	add_child(ensemble_options)
	var contents := VBoxContainer.new()
	ensemble_options.add_child(contents)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contents.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var help := Label.new()
	help.text = "Configure the conductor and MIDI before Capture take.\nDuration includes equal camera-only lead-in and closing time.\nHail preparation is separate; audio tails hold the final camera."
	layout.add_child(help)
	conductor_choice = OptionButton.new()
	conductor_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row(layout, "Conductor").add_child(conductor_choice)
	conductor_choice.item_selected.connect(func(index):
		ensemble_settings.conductor_id = conductor_choice.get_item_metadata(index)
		var chosen := _selected_conductor()
		if chosen != null:
			ensemble_settings.midi_file = chosen.selected_path
			midi_choice.text = ensemble_settings.midi_file
	)
	var midi_row := _row(layout, "MIDI score")
	midi_choice = LineEdit.new()
	midi_choice.editable = false
	midi_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	midi_row.add_child(midi_choice)
	var choose := Button.new()
	choose.text = "Choose MIDI..."
	midi_row.add_child(choose)
	choose.pressed.connect(func():
		if _selected_conductor() == null:
			_set_ensemble_status("Select an enabled conductor first.")
		elif app.take_capture.active or flight.active:
			_set_ensemble_status("Stop capture and flight before changing the score.")
		else:
			MenuWindow.open(midi_dialog)
	)
	ensemble_fields.duration_percent = _number(layout, "Flight duration (% of MIDI)", 100.0, 1000.0, 1.0)
	ensemble_fields.duration_percent.allow_greater = true
	ensemble_fields.max_speed = _number(layout, "Maximum camera speed (m/s)", 1.0, 120.0, 1.0)
	for endpoint in ["start", "end"]:
		var choice := OptionButton.new()
		for label in ["Auto", "Current camera", "Custom position and view"]:
			choice.add_item(label)
		_row(layout, endpoint.capitalize() + " location").add_child(choice)
		ensemble_fields[endpoint + "_mode"] = choice
		choice.item_selected.connect(func(_index): _update_endpoint_fields())
		for field in ["position", "rotation"]:
			var row := _row(layout, endpoint.capitalize() + " " + field + (" (degrees)" if field == "rotation" else " (m)"))
			var inputs: Array[SpinBox] = []
			for axis in 3:
				var input := SpinBox.new()
				input.min_value = -1000000.0
				input.max_value = 1000000.0
				input.step = 0.1
				input.prefix = ["X ", "Y ", "Z "][axis]
				input.custom_minimum_size.x = 120
				row.add_child(input)
				inputs.append(input)
			ensemble_fields[endpoint + "_" + field] = inputs
	prepare_button = Button.new()
	prepare_button.text = "Prepare flight / review summary..."
	layout.add_child(prepare_button)
	prepare_button.pressed.connect(_preflight_ensemble)
	ensemble_status = Label.new()
	ensemble_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ensemble_status.custom_minimum_size.y = 84
	contents.add_child(ensemble_status)
	midi_dialog = FileDialog.new()
	midi_dialog.title = "Choose the ensemble's MIDI score"
	midi_dialog.access = FileDialog.ACCESS_FILESYSTEM
	midi_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	midi_dialog.filters = PackedStringArray(["*.mid, *.midi ; Standard MIDI files"])
	ensemble_options.add_child(midi_dialog)
	midi_dialog.file_selected.connect(_choose_ensemble_midi)
	approval = ConfirmationDialog.new()
	approval.title = "Review ensemble flight"
	approval.ok_button_text = "Start flight"
	approval.cancel_button_text = "Cancel"
	add_child(approval)
	recommendation_button = approval.add_button("Apply recommendation", false, "recommend")
	approval.custom_action.connect(func(action):
		if action == "recommend" and pending_path != null:
			ensemble_settings = _ensemble_snapshot()
			ensemble_settings.merge(pending_path.recommendation, true)
			_refresh_ensemble_fields()
			_preflight_ensemble()
	)
	approval.confirmed.connect(_approve_ensemble)
	_refresh_ensemble_fields()
	_update_preset()


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _number(parent: Node, title: String, minimum: float, maximum: float, increment: float) -> SpinBox:
	var input := SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = increment
	_row(parent, title).add_child(input)
	return input


func _selected_conductor() -> Node:
	var clouds = app.get_node("Clouds")
	var index: int = clouds.find_cloud_index(ensemble_settings.conductor_id)
	return clouds.conductors[index] if index >= 0 and clouds.conductors[index].enabled else null


func _refresh_ensemble_fields() -> void:
	conductor_choice.clear()
	var clouds = app.get_node("Clouds")
	var selected := -1
	for i in clouds.conductors.size():
		if not clouds.conductors[i].enabled:
			continue
		conductor_choice.add_item("Cloud %d" % [i + 1])
		var item := conductor_choice.item_count - 1
		conductor_choice.set_item_metadata(item, clouds.configurations[i].id)
		if clouds.configurations[i].id == ensemble_settings.conductor_id:
			selected = item
	conductor_choice.select(selected)
	midi_choice.text = ensemble_settings.midi_file
	for key in ["duration_percent", "max_speed"]:
		ensemble_fields[key].set_value_no_signal(ensemble_settings[key])
	for endpoint in ["start", "end"]:
		ensemble_fields[endpoint + "_mode"].select(["auto", "current", "custom"].find(ensemble_settings[endpoint + "_mode"]))
		for field in ["position", "rotation"]:
			for axis in 3:
				ensemble_fields[endpoint + "_" + field][axis].set_value_no_signal(ensemble_settings[endpoint + "_" + field][axis])
	_update_endpoint_fields()


func _update_endpoint_fields() -> void:
	for endpoint in ["start", "end"]:
		for field in ["position", "rotation"]:
			for input in ensemble_fields[endpoint + "_" + field]:
				input.editable = ensemble_fields[endpoint + "_mode"].selected == 2


func _ensemble_snapshot() -> Dictionary:
	var result := ensemble_settings.duplicate(true)
	for key in ["duration_percent", "max_speed"]:
		result[key] = ensemble_fields[key].value
	for endpoint in ["start", "end"]:
		result[endpoint + "_mode"] = ["auto", "current", "custom"][ensemble_fields[endpoint + "_mode"].selected]
		for field in ["position", "rotation"]:
			var values := []
			for input in ensemble_fields[endpoint + "_" + field]:
				values.append(input.value)
			result[endpoint + "_" + field] = values
	return result


func _choose_ensemble_midi(path: String) -> void:
	var chosen := _selected_conductor()
	if chosen == null or app.take_capture.active or flight.active:
		_set_ensemble_status("The conductor is unavailable or capture/flight is active.")
		return
	var error: String = chosen.load_file(path)
	if error.is_empty():
		error = chosen.set_loop(false)
	if not error.is_empty():
		_set_ensemble_status("Ensemble MIDI: " + error)
		return
	ensemble_settings.midi_file = path
	midi_choice.text = path
	_set_ensemble_status("Ensemble MIDI configured; looping disabled. Ready to capture a take.")


func _preflight_ensemble() -> void:
	if ensemble_preparing:
		return
	if app.preview_paused or flight.active:
		_set_ensemble_status("Resume the preview and stop the current flight before preflight.")
		return
	ensemble_preparing = true
	prepare_button.disabled = true
	prepare_button.text = "Preparing flight..."
	recommendation_button.disabled = true
	approval.get_ok_button().disabled = true
	_set_ensemble_status("Preparing flight: reading MIDI, checking musicians and calculating camera clearance...")
	_update_buttons()
	ensemble_settings = _ensemble_snapshot()
	# Let the busy feedback render before the synchronous geometry checks.
	await get_tree().process_frame
	await get_tree().process_frame
	pending_path = EnsemblePath.new()
	var error: String = pending_path.build(app, ensemble_settings, clearance.value)
	ensemble_preparing = false
	prepare_button.disabled = false
	prepare_button.text = "Prepare flight / review summary..."
	recommendation_button.disabled = false
	_update_buttons()
	if not error.is_empty():
		_set_ensemble_status("Ensemble flight: " + error)
		approval.hide()
		return
	if pending_path.conductor.selected_path != ensemble_settings.midi_file or pending_path.conductor.looping:
		_set_ensemble_status("Use Choose MIDI in Ensemble settings to configure the conductor and disable looping before Capture take.")
		approval.hide()
		return
	_set_ensemble_status("Flight prepared. Review the summary and approve any recommendations before starting.")
	approval.dialog_text = pending_path.summary
	approval.get_ok_button().disabled = not pending_path.recommendation.is_empty()
	recommendation_button.visible = not pending_path.recommendation.is_empty()
	MenuWindow.open(approval, Vector2i(700, 440))


func _set_ensemble_status(message: String) -> void:
	status.text = message
	ensemble_status.text = message


func _approve_ensemble() -> void:
	var candidate = EnsemblePath.new()
	var error: String = candidate.build(app, _ensemble_snapshot(), clearance.value)
	if error.is_empty() and (not candidate.recommendation.is_empty() or pending_path == null or candidate.summary != pending_path.summary):
		_preflight_ensemble()
		return
	if error.is_empty():
		error = flight.start_ensemble(candidate)
	if not error.is_empty():
		_set_ensemble_status("Ensemble flight: " + error)
	else:
		options.hide()
		ensemble_options.hide()
	_update_buttons()
