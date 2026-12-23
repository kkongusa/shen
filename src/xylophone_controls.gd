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
var ignore_velocity: CheckBox
var sound: OptionButton
var sound_info: Label
var source: OptionButton
var place_cloud: Button
var last_hit: Label
var play_hint: Label
var midi_dialog: FileDialog
var midi_choose: Button
var midi_play: Button
var midi_pause: Button
var midi_stop: Button
var midi_drums: CheckBox
var midi_loop: CheckBox
var midi_custom_silence: CheckBox
var midi_before: SpinBox
var midi_after: SpinBox
var midi_status: Label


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
	var sources := HBoxContainer.new()
	layout.add_child(sources)
	var source_label := Label.new()
	source_label.text = "Hail source"
	sources.add_child(source_label)
	source = OptionButton.new()
	source.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sources.add_child(source)
	source.tooltip_text = "Choose an existing scene cloud, or keep the original above-bar drops. Cloud altitude controls flight time."
	source.item_selected.connect(_set_source)
	place_cloud = _button(sources, "Place cloud above bars", _place_cloud)
	place_cloud.tooltip_text = "Move the selected cloud over the instrument, preserving size and lighting. Clears existing hail."
	var midi_row := HBoxContainer.new()
	layout.add_child(midi_row)
	midi_choose = _button(midi_row, "Choose MIDI...", func(): midi_dialog.popup_centered_ratio(0.8))
	midi_play = _button(midi_row, "Play MIDI", _play_midi)
	midi_pause = _button(midi_row, "Pause", func(): instrument.score.set_paused(not instrument.score.paused))
	midi_stop = _button(midi_row, "Stop", func(): instrument.score.stop())
	midi_drums = CheckBox.new()
	midi_drums.text = "Drums"
	midi_drums.tooltip_text = "Include MIDI channel 10 as pitched mallet notes. Other tracks/channels are always merged."
	midi_row.add_child(midi_drums)
	midi_drums.toggled.connect(_set_percussion)
	var timing := HBoxContainer.new()
	layout.add_child(timing)
	midi_loop = CheckBox.new()
	midi_loop.text = "Loop MIDI"
	timing.add_child(midi_loop)
	midi_custom_silence = CheckBox.new()
	midi_custom_silence.text = "Custom silence (replace MIDI edge rests)"
	timing.add_child(midi_custom_silence)
	var silence := HBoxContainer.new()
	layout.add_child(silence)
	midi_before = _silence_input(silence, "Before first note (s)")
	midi_after = _silence_input(silence, "After ringing (s)")
	midi_before.tooltip_text = "Time from Play MIDI to the first impact. Short delays start hail already in flight; no extra pre-roll is added."
	midi_after.tooltip_text = "Quiet seconds after all mallet ringing finishes. The next loop adds its Before delay."
	for toggle in [midi_loop, midi_custom_silence]:
		toggle.toggled.connect(func(_value): _set_playback_options())
	for input in [midi_before, midi_after]:
		input.value_changed.connect(func(_value): _set_playback_options())
	midi_status = Label.new()
	midi_status.custom_minimum_size.x = 480
	midi_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(midi_status)
	midi_dialog = FileDialog.new()
	midi_dialog.mode_overrides_title = false
	midi_dialog.title = "Choose a MIDI score (no WAV needed)"
	midi_dialog.access = FileDialog.ACCESS_FILESYSTEM
	midi_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	midi_dialog.filters = PackedStringArray(["*.mid, *.midi ; Standard MIDI files"])
	dialog.add_child(midi_dialog)
	midi_dialog.file_selected.connect(_load_midi)
	instrument.score.status_changed.connect(update_controls)
	instrument.source_changed.connect(update_controls)
	var placement := HBoxContainer.new()
	layout.add_child(placement)
	place_button = _button(placement, "Place ahead", _place)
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
	ignore_velocity = CheckBox.new()
	ignore_velocity.text = "Ignore MIDI velocity"
	ignore_velocity.tooltip_text = "Play every MIDI note at full strike strength, using Instrument volume for loudness. Manual drops still respond to impact speed."
	layout.add_child(ignore_velocity)
	ignore_velocity.toggled.connect(func(value): instrument.ignore_midi_velocity = value)
	last_hit = Label.new()
	last_hit.text = "No impacts yet."
	layout.add_child(last_hit)
	var explanation := Label.new()
	explanation.text = "Sound starts on physical impact, not when you click.\nDefault MIDI uses pre-roll; custom silence starts at Play.\nEnding silence starts after mallet ringing finishes.\nView all or View octave; Clear hail also stops MIDI/ringing.\nUse Real time recording; offline takes omit this instrument."
	layout.add_child(explanation)
	play_hint = Label.new()
	play_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	play_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hint.text = "Xylophone: left-click a bar to drop hail. Ctrl+U restores/hides controls."
	call_deferred("_attach_play_hint")
	pressed.connect(func(): dialog.popup_centered())
	instrument.struck.connect(func(_index, note, speed): last_hit.text = "Impact: %s (MIDI %d), %.1f m/s" % [instrument.note_name(note), note, speed])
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


func _silence_input(parent: Node, title: String) -> SpinBox:
	var label := Label.new()
	label.text = title
	parent.add_child(label)
	var input := SpinBox.new()
	input.min_value = 0.0
	input.max_value = instrument.score.MAX_SILENCE
	input.step = 0.1
	parent.add_child(input)
	return input


func _enable(value: bool) -> void:
	var error: String = instrument.set_enabled(value)
	if not error.is_empty():
		enabled.set_pressed_no_signal(instrument.enabled)
		app.status.text = error
	update_controls()


func _place() -> void:
	app.auto_flight.stop("Flight stopped: placing the xylophone.")
	instrument.place_ahead()


func _set_source(index: int) -> void:
	var error: String = instrument.set_cloud_source(index - 1)
	if not error.is_empty():
		app.status.text = error
	update_controls()


func _place_cloud() -> void:
	app.cloud_controls._stop_moving()
	var error: String = instrument.place_cloud_above_bars()
	app.status.text = error if not error.is_empty() else "Cloud placed above the bars. Its altitude controls hail flight time."
	if error.is_empty():
		app.cloud_controls._select(instrument.cloud_source_index())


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


func _load_midi(path: String) -> void:
	var error: String = instrument.score.load_file(path)
	if not error.is_empty():
		app.status.text = "MIDI score: " + error
	update_controls()


func _play_midi() -> void:
	app._stop()
	var error: String = instrument.score.play()
	if not error.is_empty():
		app.status.text = "MIDI score: " + error
	update_controls()
	if not error.is_empty():
		midi_status.text = error


func _set_percussion(value: bool) -> void:
	var error: String = instrument.score.set_percussion(value)
	if not error.is_empty():
		midi_drums.set_pressed_no_signal(instrument.score.include_percussion)
		app.status.text = error


func _set_playback_options() -> void:
	var error: String = instrument.score.set_playback_options(midi_loop.button_pressed, midi_custom_silence.button_pressed, midi_before.value, midi_after.value)
	if not error.is_empty():
		app.status.text = error
	update_controls()


func _midi_text() -> String:
	var progress: String = instrument.score.progress_text()
	return instrument.score.path.get_file() + "\n" + progress if not instrument.score.path.is_empty() else progress


func _process(_delta: float) -> void:
	if instrument.score.active:
		midi_status.text = _midi_text()


func update_controls() -> void:
	var available: bool = instrument.enabled and not take_capture.active
	var playing: bool = instrument.score.active
	source.clear()
	source.add_item("Above bars")
	for index in instrument.clouds.objects.size():
		source.add_item("Cloud %d" % (index + 1))
	source.select(instrument.cloud_source_index() + 1)
	source.disabled = take_capture.active or playing
	place_cloud.disabled = not available or playing or not is_instance_valid(instrument.source_cloud)
	enabled.disabled = take_capture.active
	show_labels.disabled = take_capture.active
	sound.disabled = not available or (playing and instrument.score.custom_silence)
	sound_info.text = "CC0 sampled instruments. Credit: Versilian Studios / Sam Gossner."
	if available:
		var recorded: Vector2i = instrument.samples.recorded_range(instrument.sound_bank)
		sound_info.text = "Recorded range %s-%s; outer notes are pitch-extended." % [instrument.note_name(recorded.x), instrument.note_name(recorded.y)]
	octaves.disabled = not available
	notes.disabled = not available
	for button in [view_button, octave_button]:
		button.disabled = not available or instrument.paused
	for button in [drop_button, chord_button, place_button]:
		button.disabled = not available or instrument.paused or playing
	clear_button.disabled = not available
	height.editable = available and not playing and not is_instance_valid(instrument.source_cloud)
	height.tooltip_text = "Cloud mode uses the actual cloud altitude instead." if is_instance_valid(instrument.source_cloud) else "Height above the bars for the original drop mode."
	volume.editable = available
	ignore_velocity.set_pressed_no_signal(instrument.ignore_midi_velocity)
	ignore_velocity.disabled = take_capture.active
	play_hint.visible = instrument.enabled
	midi_choose.disabled = take_capture.active or playing
	midi_play.disabled = not available or instrument.paused or playing or instrument.score.notes.is_empty()
	midi_pause.disabled = not playing or instrument.preview_paused
	midi_pause.text = "Resume" if instrument.score.paused else "Pause"
	midi_stop.disabled = not available or instrument.score.path.is_empty()
	midi_drums.disabled = take_capture.active or playing
	midi_loop.set_pressed_no_signal(instrument.score.loop_enabled)
	midi_custom_silence.set_pressed_no_signal(instrument.score.custom_silence)
	midi_before.set_value_no_signal(instrument.score.silence_before)
	midi_after.set_value_no_signal(instrument.score.silence_after)
	midi_loop.disabled = take_capture.active or playing
	midi_custom_silence.disabled = take_capture.active or playing
	midi_before.editable = not take_capture.active and not playing and instrument.score.custom_silence
	midi_after.editable = midi_before.editable
	midi_status.text = _midi_text()
	midi_choose.tooltip_text = instrument.score.path if not instrument.score.path.is_empty() else "Open any local .mid or .midi file; no matching WAV is required."


func _unhandled_input(event: InputEvent) -> void:
	if not instrument.enabled or instrument.paused or instrument.score.active or take_capture.active or app.cloud_controls.moving:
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
