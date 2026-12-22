extends Button

@onready var app = get_node("../../../../..")
@onready var instrument = app.get_node("Xylophone")
@onready var take_capture = app.get_node("TakeCapture")

var dialog: AcceptDialog
var enabled: CheckBox
var notes: OptionButton
var drop_button: Button
var chord_button: Button
var place_button: Button
var view_button: Button
var clear_button: Button
var height: SpinBox
var volume: HSlider
var last_hit: Label
var play_hint: Label


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Hail xylophone - phase 1"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var layout := VBoxContainer.new()
	dialog.add_child(layout)
	enabled = CheckBox.new()
	enabled.text = "Enable 12-bar prototype (C4-B4)"
	layout.add_child(enabled)
	enabled.toggled.connect(_enable)
	var placement := HBoxContainer.new()
	layout.add_child(placement)
	place_button = _button(placement, "Place ahead", _place)
	view_button = _button(placement, "View / play in scene", _view)
	view_button.tooltip_text = "Focus the camera and hide the panels. Left-click bars to drop hail. Ctrl+U restores controls."
	var actions := HBoxContainer.new()
	layout.add_child(actions)
	notes = OptionButton.new()
	for name in instrument.NOTE_NAMES:
		notes.add_item(name)
	actions.add_child(notes)
	drop_button = _button(actions, "Drop hail", func(): _drop([notes.selected]))
	chord_button = _button(actions, "Chord: C E G", func(): _drop([0, 4, 7]))
	clear_button = _button(actions, "Clear hail", func(): instrument.clear_hail())
	var height_row := HBoxContainer.new()
	layout.add_child(height_row)
	var height_label := Label.new()
	height_label.text = "Drop height above bars (m)"
	height_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	height_row.add_child(height_label)
	height = SpinBox.new()
	height.min_value = 0.5
	height.max_value = 8.0
	height.step = 0.5
	height.value = instrument.drop_height
	height_row.add_child(height)
	height.value_changed.connect(func(value): instrument.drop_height = value)
	var volume_row := HBoxContainer.new()
	layout.add_child(volume_row)
	var volume_label := Label.new()
	volume_label.text = "Instrument volume"
	volume_row.add_child(volume_label)
	volume = HSlider.new()
	volume.min_value = 0.0
	volume.max_value = 1.0
	volume.step = 0.01
	volume.value = instrument.volume
	volume.custom_minimum_size.x = 200
	volume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume_row.add_child(volume)
	volume.value_changed.connect(func(value): instrument.set_volume(value))
	last_hit = Label.new()
	last_hit.text = "No impacts yet."
	layout.add_child(last_hit)
	var explanation := Label.new()
	explanation.text = "Sound starts on physical impact, not when you click.\nClose this dialog and left-click bars to drop hail.\nOne note per stone; Clear hail also stops ringing.\nManual prototype: not saved in settings or offline takes.\nUse Real time recording; MIDI/cloud rain comes later."
	layout.add_child(explanation)
	play_hint = Label.new()
	play_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	play_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hint.text = "Xylophone: left-click a bar to drop hail. Ctrl+U restores/hides controls."
	call_deferred("_attach_play_hint")
	pressed.connect(func(): dialog.popup_centered())
	instrument.struck.connect(func(index, note, speed): last_hit.text = "Impact: %s (MIDI %d), %.1f m/s" % [instrument.NOTE_NAMES[index], note, speed])
	update_controls()


func _attach_play_hint() -> void:
	app.get_node("Controls").add_child(play_hint)
	play_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	play_hint.offset_top = -44
	play_hint.offset_bottom = -12


func _button(parent: Node, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _enable(value: bool) -> void:
	var error: String = instrument.set_enabled(value)
	if not error.is_empty():
		enabled.set_pressed_no_signal(instrument.enabled)
		app.status.text = error
	update_controls()


func _place() -> void:
	app.auto_flight.stop("Flight stopped: placing the xylophone.")
	instrument.place_ahead()


func _view() -> void:
	app.auto_flight.stop("Flight stopped: playing the xylophone.")
	app.cloud_controls._stop_moving()
	instrument.focus_camera()
	dialog.hide()
	app.get_node("Controls/Panel").hide()


func _drop(indices: Array[int]) -> void:
	var error: String = instrument.drop(indices)
	if not error.is_empty():
		app.status.text = error
		last_hit.text = error


func update_controls() -> void:
	var available: bool = instrument.enabled and not take_capture.active
	enabled.disabled = take_capture.active
	notes.disabled = not available
	for button in [drop_button, chord_button, place_button, view_button]:
		button.disabled = not available or instrument.paused
	clear_button.disabled = not available
	height.editable = available
	volume.editable = available
	play_hint.visible = instrument.enabled


func _unhandled_input(event: InputEvent) -> void:
	if not instrument.enabled or instrument.paused or take_capture.active or app.cloud_controls.moving:
		return
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		return
	var camera: Camera3D = app.ocean.get_node("Camera")
	var origin := camera.project_ray_origin(event.position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + camera.project_ray_normal(event.position) * camera.far, instrument.BAR_LAYER)
	var hit: Dictionary = instrument.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_drop([int(hit.collider.get_meta("bar_index"))])
		get_viewport().set_input_as_handled()
