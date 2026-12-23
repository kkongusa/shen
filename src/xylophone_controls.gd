extends Button

@onready var app = get_node("../../../../..")
@onready var instrument = app.get_node("Xylophone")
@onready var take_capture = app.get_node("TakeCapture")

var dialog: AcceptDialog
var enabled: CheckBox
var show_labels: CheckBox
var octaves: OptionButton
var notes: OptionButton
var drop_button: Button
var chord_button: Button
var place_button: Button
var view_button: Button
var octave_button: Button
var clear_button: Button
var height: SpinBox
var volume: HSlider
var sound: OptionButton
var sound_info: Label
var last_hit: Label
var play_hint: Label
var position_inputs: Array[SpinBox] = []
var drum_button: Button
var bars_button: Button


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Hail xylophone - 88 notes"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var layout := VBoxContainer.new()
	dialog.add_child(layout)
	var toggles := HBoxContainer.new()
	layout.add_child(toggles)
	enabled = CheckBox.new()
	enabled.text = "Enable 88 bars (A0-C8)"
	toggles.add_child(enabled)
	enabled.toggled.connect(_enable)
	show_labels = CheckBox.new()
	show_labels.text = "Show note labels"
	show_labels.button_pressed = instrument.note_labels_visible
	toggles.add_child(show_labels)
	show_labels.toggled.connect(instrument.set_note_labels_visible)
	var sound_row := HBoxContainer.new()
	layout.add_child(sound_row)
	var sound_label := Label.new()
	sound_label.text = "Sound"
	sound_row.add_child(sound_label)
	sound = OptionButton.new()
	for name in instrument.MalletSamples.BANK_NAMES:
		sound.add_item(name)
	sound.tooltip_text = "CC0 VCSL recordings by Versilian Studios / Sam Gossner. Marimba offers a warmer bass extension."
	sound.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sound_row.add_child(sound)
	sound.item_selected.connect(func(index): instrument.sound_bank = index; update_controls())
	sound_info = Label.new()
	layout.add_child(sound_info)
	var placement := HBoxContainer.new()
	layout.add_child(placement)
	place_button = _button(placement, "Place ahead", _place)
	drum_button = _button(placement, "Replace with drum pad", func(): _receiver_kind(true))
	bars_button = _button(placement, "Restore bars", func(): _receiver_kind(false))
	view_button = _button(placement, "View all", _view)
	view_button.tooltip_text = "Focus the camera and hide the panels. Left-click bars to drop hail. Ctrl+U restores controls."
	var actions := HBoxContainer.new()
	layout.add_child(actions)
	octaves = OptionButton.new()
	for octave in 9:
		octaves.add_item("Octave %d" % octave, octave)
	octaves.select(4)
	actions.add_child(octaves)
	notes = OptionButton.new()
	actions.add_child(notes)
	_fill_notes()
	octaves.item_selected.connect(func(_index): _fill_notes())
	drop_button = _button(actions, "Drop hail", func(): _drop([notes.get_selected_id()]))
	octave_button = _button(actions, "View octave", func(): _view(true))
	chord_button = _button(placement, "Chord: C4 E4 G4", func(): _drop([60 - instrument.FIRST_NOTE, 64 - instrument.FIRST_NOTE, 67 - instrument.FIRST_NOTE]))
	clear_button = _button(actions, "Clear all hail", func(): instrument.clear_hail())
	var position_row := HBoxContainer.new()
	layout.add_child(position_row)
	for axis in 3:
		var input := SpinBox.new()
		input.prefix = ["X", "Y", "Z"][axis]
		input.min_value = -1000000.0
		input.max_value = 1000000.0
		input.step = 0.01
		input.custom_arrow_step = 0.1
		input.custom_minimum_size.x = 130
		position_row.add_child(input)
		position_inputs.append(input)
		input.value_changed.connect(func(value):
			var location: Vector3 = instrument.global_position
			location[axis] = value
			instrument.move_receiver(location)
		)
	var height_row := HBoxContainer.new()
	layout.add_child(height_row)
	var height_label := Label.new()
	height_label.text = "Manual drop height above bars (m)"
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
	volume.value_changed.connect(func(value): instrument.set_volume(value); app.get_node("Drum").set_volume(value))
	last_hit = Label.new()
	last_hit.text = "No impacts yet."
	layout.add_child(last_hit)
	var explanation := Label.new()
	explanation.text = "Actual collisions choose the sound. Move X/Y/Z or swap\nreceivers while hail falls; launch maps do not follow.\nSet up MIDI in Clouds... > MIDI - hail.\nClear all hail stops all clouds. Use Real time recording."
	layout.add_child(explanation)
	play_hint = Label.new()
	play_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	play_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hint.text = "Xylophone: left-click a bar to drop hail. Ctrl+U restores/hides controls."
	call_deferred("_attach_play_hint")
	pressed.connect(func(): update_controls(); dialog.popup_centered())
	instrument.struck.connect(func(_index, note, speed): last_hit.text = "Impact: %s (MIDI %d), %.1f m/s" % [instrument.note_name(note), note, speed])
	app.get_node("Drum").struck.connect(func(speed): last_hit.text = "Drum impact: %.1f m/s" % speed)
	update_controls()


func _attach_play_hint() -> void:
	app.get_node("Controls").add_child(play_hint)
	play_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	play_hint.offset_top = -44
	play_hint.offset_bottom = -12


func _fill_notes() -> void:
	notes.clear()
	var octave := octaves.get_selected_id()
	for note in range(maxi(instrument.FIRST_NOTE, (octave + 1) * 12), mini(instrument.LAST_NOTE + 1, (octave + 2) * 12)):
		notes.add_item(instrument.note_name(note), note - instrument.FIRST_NOTE)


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
	elif value:
		app.get_node("Drum").set_enabled(false)
	update_controls()
	app.get_node("Controls/Panel/Layout/SettingsButtons/Clouds").update_controls()


func _place() -> void:
	app.auto_flight.stop("Flight stopped: placing the xylophone.")
	instrument.place_ahead()
	instrument.move_receiver(instrument.global_position)
	update_controls()


func _receiver_kind(drum: bool) -> void:
	var error: String = instrument.set_receiver_kind(drum)
	if not error.is_empty():
		app.status.text = error
	enabled.set_pressed_no_signal(instrument.enabled)
	update_controls()


func _view(selected_octave: bool = false) -> void:
	app.auto_flight.stop("Flight stopped: playing the xylophone.")
	app.cloud_controls._stop_moving()
	instrument.focus_camera(notes.get_selected_id() if selected_octave else -1)
	dialog.hide()
	app.get_node("Controls/Panel").hide()


func _drop(indices: Array[int]) -> void:
	var error: String = instrument.drop(indices)
	if not error.is_empty():
		app.status.text = error
		last_hit.text = error


func update_controls() -> void:
	var available: bool = (instrument.enabled or app.get_node("Drum").enabled) and not take_capture.active
	enabled.disabled = take_capture.active
	show_labels.disabled = take_capture.active
	sound.disabled = not instrument.enabled or take_capture.active
	sound_info.text = "CC0 sampled instruments. Credit: Versilian Studios / Sam Gossner."
	if available:
		var recorded: Vector2i = instrument.samples.recorded_range(instrument.sound_bank)
		sound_info.text = "Recorded range %s-%s; outer notes are pitch-extended." % [instrument.note_name(recorded.x), instrument.note_name(recorded.y)]
	octaves.disabled = not available
	notes.disabled = not available
	for button in [view_button, octave_button]:
		button.disabled = not available or instrument.paused
	for button in [drop_button, chord_button, place_button]:
		button.disabled = not available or instrument.paused
	clear_button.disabled = take_capture.active
	drum_button.disabled = not available or app.get_node("Drum").enabled
	bars_button.disabled = not available or instrument.enabled
	for axis in 3:
		position_inputs[axis].editable = available
		position_inputs[axis].set_value_no_signal(instrument.global_position[axis])
	height.editable = available
	height.tooltip_text = "Manual test drops only. Each cloud controls its own MIDI emission altitude."
	volume.editable = available
	play_hint.visible = instrument.enabled or app.get_node("Drum").enabled
	play_hint.text = ("Drum pad: left-click the pad" if app.get_node("Drum").enabled else "Xylophone: left-click a bar") + " to drop hail. Ctrl+U restores/hides controls."


func _unhandled_input(event: InputEvent) -> void:
	if (not instrument.enabled and not app.get_node("Drum").enabled) or instrument.paused or take_capture.active or app.cloud_controls.moving:
		return
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		return
	var camera: Camera3D = app.ocean.get_node("Camera")
	var origin := camera.project_ray_origin(event.position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + camera.project_ray_normal(event.position) * camera.far, instrument.BAR_LAYER)
	var hit: Dictionary = instrument.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit.collider.has_meta("bar_index"):
		_drop([int(hit.collider.get_meta("bar_index"))])
		get_viewport().set_input_as_handled()
	elif not hit.is_empty() and hit.collider.has_meta("hail_receiver") and hit.collider.get_meta("hail_receiver") == app.get_node("Drum"):
		var locations: Array[Vector3] = [hit.position + Vector3.UP * instrument.drop_height]
		var error: String = app.get_node("Hail").drop(locations)
		if not error.is_empty():
			app.status.text = error
		get_viewport().set_input_as_handled()
