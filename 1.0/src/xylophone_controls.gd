extends Button

const Mallet = preload("res://xylophone.gd")
const PreferencesFile = preload("res://preferences_file.gd")
const MenuWindow = preload("res://menu_window.gd")
const Bonfire = preload("res://bonfire.gd")

@onready var app = get_node("../../../../..")
@onready var instruments = app.get_node("Instruments")

var selected_id := "xylophone"
var displayed_id := ""
var instrument: Node3D:
	get:
		return instruments.get_instrument(selected_id)
var dialog: AcceptDialog
var choices: OptionButton
var type_choice: OptionButton
var create_button: Button
var delete_button: Button
var label_input: LineEdit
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
var model_row: HBoxContainer
var model_choice: OptionButton
var pressure_row: HBoxContainer
var sax_pressure: ProgressBar
var pressure_value: Label
var tail_override: CheckBox
var quiet_threshold: SpinBox
var quiet_hold: SpinBox
var last_hit: Label
var play_hint: Label
var position_inputs: Array[SpinBox] = []
var emergence_inputs: Dictionary = {}
var emergence_buttons: Dictionary = {}
var emergence_status: Label
var glow_mode: OptionButton
var glow_color: ColorPickerButton
var glow_inputs := {}
var placing := false


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Instrument instances"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(660, 500)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var instances := HBoxContainer.new()
	layout.add_child(instances)
	choices = OptionButton.new()
	choices.custom_minimum_size.x = 210
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	instances.add_child(choices)
	choices.item_selected.connect(func(index): select_instance(choices.get_item_metadata(index)))
	delete_button = _button(instances, "Delete selected", _delete)
	var creation := HBoxContainer.new()
	layout.add_child(creation)
	type_choice = OptionButton.new()
	for kind in instruments.TYPES:
		type_choice.add_item(instruments.TYPE_NAMES[kind])
		type_choice.set_item_metadata(type_choice.item_count - 1, kind)
	type_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	creation.add_child(type_choice)
	create_button = _button(creation, "Add instrument", _create)
	label_input = LineEdit.new()
	label_input.placeholder_text = "Instance name"
	label_input.max_length = 80
	layout.add_child(label_input)
	label_input.text_submitted.connect(func(_text): _rename())
	label_input.focus_exited.connect(_rename)
	var toggles := HBoxContainer.new()
	layout.add_child(toggles)
	enabled = CheckBox.new()
	enabled.text = "Enable selected instrument"
	toggles.add_child(enabled)
	enabled.toggled.connect(_enable)
	show_labels = CheckBox.new()
	show_labels.text = "Show note labels"
	toggles.add_child(show_labels)
	show_labels.toggled.connect(func(value): instrument.set_note_labels_visible(value))
	var sound_row := HBoxContainer.new()
	layout.add_child(sound_row)
	var sound_label := Label.new()
	sound_label.text = "Mallet sound"
	sound_row.add_child(sound_label)
	sound = OptionButton.new()
	for bank in Mallet.MalletSamples.BANK_NAMES:
		sound.add_item(bank)
	sound.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sound_row.add_child(sound)
	sound.item_selected.connect(func(index): instrument.sound_bank = index; update_controls())
	sound_info = Label.new()
	layout.add_child(sound_info)
	model_row = HBoxContainer.new()
	layout.add_child(model_row)
	var model_label := Label.new()
	model_label.text = "Saxophone model"
	model_row.add_child(model_label)
	model_choice = OptionButton.new()
	model_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	model_choice.tooltip_text = "Stop playback and clear hail before switching. Linked clouds are refitted to the new geometry."
	for id in instruments.Saxophone.MODEL_NAMES:
		model_choice.add_item(instruments.Saxophone.MODEL_NAMES[id])
		model_choice.set_item_metadata(model_choice.item_count - 1, id)
	model_row.add_child(model_choice)
	model_choice.item_selected.connect(func(index):
		var error: String = instrument.set_model(model_choice.get_item_metadata(index))
		if not error.is_empty():
			app.status.text = error
			last_hit.text = error
		update_controls()
	)
	pressure_row = HBoxContainer.new()
	layout.add_child(pressure_row)
	var pressure_label := Label.new()
	pressure_label.text = "Windmill reservoir supply"
	pressure_row.add_child(pressure_label)
	sax_pressure = ProgressBar.new()
	sax_pressure.min_value = 0.0
	sax_pressure.max_value = 1.0
	sax_pressure.show_percentage = false
	sax_pressure.custom_minimum_size.x = 200
	sax_pressure.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pressure_row.add_child(sax_pressure)
	pressure_value = Label.new()
	pressure_value.custom_minimum_size.x = 45
	pressure_row.add_child(pressure_value)
	tail_override = CheckBox.new()
	tail_override.text = "Override quiet-tail settings for this instance"
	layout.add_child(tail_override)
	tail_override.toggled.connect(func(value):
		instrument.quiet_tail_override = value
		update_controls()
	)
	quiet_threshold = _tail_number(layout, "Quiet tail threshold (dBFS)", "quiet_threshold_db")
	quiet_threshold.value_changed.connect(func(value): instrument.quiet_threshold_db = value)
	quiet_hold = _tail_number(layout, "Quiet hold (seconds)", "quiet_hold_seconds")
	quiet_hold.value_changed.connect(func(value): instrument.quiet_hold_seconds = value)
	var tail_hint := Label.new()
	tail_hint.text = "Unchecked: use gear > MIDI defaults. Applies to actual collisions.\nGlobal full sample ring-out takes precedence over these overrides."
	layout.add_child(tail_hint)
	var emergence_title := Label.new()
	emergence_title.text = "Ocean emergence (selected instance)"
	layout.add_child(emergence_title)
	for key in ["duration", "clearance", "submerged_margin", "droplet_amount"]:
		var row := HBoxContainer.new()
		layout.add_child(row)
		var label := Label.new()
		label.text = {"duration": "Rise / lower duration (s)", "clearance": "Surface clearance above mean water (m)", "submerged_margin": "Submerged margin below mean water (m)", "droplet_amount": "Water droplets (%, 0 = off)"}[key]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var input := SpinBox.new()
		var limits: Array = instruments.Emergence.RANGES[key]
		input.min_value = limits[0]
		input.max_value = limits[1]
		input.step = 1.0 if key == "droplet_amount" else 0.1
		if key == "droplet_amount":
			input.tooltip_text = "0%: off; 100%: original amount; 200%: twice as many. Does not change water ripples."
		elif key == "clearance":
			input.tooltip_text = "Exact lowest playing-point height above mean water. Press Rise to apply, even when already surfaced."
		elif key == "submerged_margin":
			input.tooltip_text = "Depth below mean water using conservative model bounds. Press Lower or Prepare submerged to apply."
		input.custom_minimum_size.x = 130
		row.add_child(input)
		emergence_inputs[key] = input
		input.value_changed.connect(func(value): instrument.emergence.set(key, value))
	var emergence_actions := HBoxContainer.new()
	layout.add_child(emergence_actions)
	for action in ["prepare_submerged", "rise", "lower", "cancel"]:
		var title: String = {"prepare_submerged": "Prepare submerged", "rise": "Rise / apply clearance", "lower": "Lower / apply depth", "cancel": "Cancel motion"}[action]
		emergence_buttons[action] = _button(emergence_actions, title, func(): _emergence(action))
	emergence_status = Label.new()
	emergence_status.text = "Controlled vertical motion, not buoyancy. Increase clearance for rough seas."
	layout.add_child(emergence_status)
	_build_glow(layout)
	var placement := HBoxContainer.new()
	layout.add_child(placement)
	place_button = _button(placement, "Place ahead", _place)
	view_button = _button(placement, "View selected", _view)
	chord_button = _button(placement, "Chord: C4 E4 G4", func(): _drop([39, 43, 46]))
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
	octaves.item_selected.connect(func(_index):
		_fill_notes()
		if instrument != null and instrument.instrument_type in ["mallet", "piano", "saxophone"]:
			instrument.manual_note = notes.get_selected_id() + instrument.FIRST_NOTE
	)
	notes.item_selected.connect(func(_index): instrument.manual_note = notes.get_selected_id() + instrument.FIRST_NOTE)
	drop_button = _button(actions, "Drop hail", func():
		var indices: Array[int] = []
		if instrument == null or instrument.instrument_type != "drum_kit":
			indices.append(notes.get_selected_id())
		_drop(indices)
	)
	octave_button = _button(actions, "View octave", func(): _view(true))
	clear_button = _button(actions, "Clear all hail", func(): app.get_node("Hail").clear())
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
	height_label.text = "Manual drop clearance (m)"
	height_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	height_row.add_child(height_label)
	height = SpinBox.new()
	height.min_value = 0.5
	height.max_value = 8.0
	height.step = 0.5
	height_row.add_child(height)
	height.value_changed.connect(func(value): instrument.drop_height = value)
	var volume_row := HBoxContainer.new()
	layout.add_child(volume_row)
	var volume_label := Label.new()
	volume_label.text = "Selected instrument volume"
	volume_row.add_child(volume_label)
	volume = HSlider.new()
	volume.min_value = 0.0
	volume.max_value = 1.0
	volume.step = 0.01
	volume.custom_minimum_size.x = 200
	volume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume_row.add_child(volume)
	volume.value_changed.connect(func(value): instrument.set_volume(value))
	last_hit = Label.new()
	last_hit.text = "No impacts yet."
	layout.add_child(last_hit)
	var explanation := Label.new()
	explanation.text = "Each cloud can reference any instrument instance in Clouds... > MIDI - hail.\nActual collisions choose the sound; moving or deleting an instrument\nnever redirects airborne hail. Takes include live hail and instrument audio."
	layout.add_child(explanation)
	play_hint = Label.new()
	play_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	play_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hint.text = "Left-click any instrument to drop hail. Ctrl+U restores/hides controls."
	for input in [height, quiet_threshold, quiet_hold] + position_inputs + emergence_inputs.values() + glow_inputs.values():
		input.get_line_edit().focus_exited.connect(input.apply)
	call_deferred("_attach_play_hint")
	pressed.connect(func(): update_controls(); MenuWindow.open(dialog, Vector2i(700, 740)))
	instruments.changed.connect(update_controls)
	instruments.struck.connect(func(id: String, note: int, speed: float):
		if id == selected_id:
			last_hit.text = "%s: MIDI %d, %.1f m/s" % [instrument.instrument_label, note, speed]
	)
	update_controls()


func _build_glow(layout: VBoxContainer) -> void:
	var title := Label.new()
	title.text = "Instrument glow (selected instance)"
	layout.add_child(title)
	var row := HBoxContainer.new()
	layout.add_child(row)
	glow_mode = OptionButton.new()
	for label in ["Glow off", "Glow on rise / off when lowered", "Glow always on"]:
		glow_mode.add_item(label)
	row.add_child(glow_mode)
	glow_mode.item_selected.connect(func(index): _change_glow("mode", instruments.Glow.MODES[index]))
	glow_color = ColorPickerButton.new()
	glow_color.custom_minimum_size = Vector2(90, 28)
	glow_color.edit_alpha = false
	row.add_child(glow_color)
	glow_color.color_changed.connect(func(color): _change_glow("color", [color.r, color.g, color.b]))
	for key in instruments.Glow.RANGES:
		row = HBoxContainer.new()
		layout.add_child(row)
		var label := Label.new()
		label.text = {"energy": "Glow brightness", "tint": "Glow color blend (0 = original, 1 = selected)", "fade_seconds": "Glow fade in / out (s, 0 = instant)"}[key]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var input := SpinBox.new()
		var limits: Array = instruments.Glow.RANGES[key]
		input.min_value = limits[0]
		input.max_value = limits[1]
		input.step = limits[2]
		input.custom_minimum_size.x = 130
		row.add_child(input)
		glow_inputs[key] = input
		input.value_changed.connect(func(value): _change_glow(key, value))
	var hint := Label.new()
	hint.text = "Emissive surfaces, not lamps. Clear-water visibility and clarity still apply.\nSettings lock during capture, recording, replay and export."
	layout.add_child(hint)


func _change_glow(key: String, value: Variant) -> void:
	if instrument == null:
		return
	var data: Dictionary = instrument.glow.settings.duplicate(true)
	data[key] = value
	var error: String = instrument.glow.configure(data)
	if not error.is_empty():
		app.status.text = error
		update_controls()


func _update_glow_lock() -> void:
	var locked: bool = instrument == null or instrument.glow.locked()
	glow_mode.disabled = locked
	glow_color.disabled = locked
	for input in glow_inputs.values():
		input.editable = not locked


func _attach_play_hint() -> void:
	app.get_node("Controls").add_child(play_hint)
	play_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	play_hint.offset_top = -44
	play_hint.offset_bottom = -12


func select_instance(id: String) -> void:
	var focused := dialog.gui_get_focus_owner()
	if focused != null:
		focused.release_focus()
	selected_id = id
	last_hit.text = "No impacts yet."
	update_controls()


func _create() -> void:
	if type_choice.get_item_metadata(type_choice.selected) == "saxophone":
		var error: String = app.transform_tool.targets.global_error()
		if not error.is_empty():
			app.status.text = error
			return
		if instruments.objects.size() >= instruments.MAX_INSTRUMENTS:
			app.status.text = "Instrument limit reached (%d)." % instruments.MAX_INSTRUMENTS
			return
		app.transform_tool.close_tool()
		app.auto_flight.stop("Flight stopped: placing a saxophone.")
		app.bonfire_controls.placing = false
		app.torch_controls.placing = false
		app.windmill_controls.placing = false
		app.island_object_controls.placing = false
		app.sign_controls.placing = false
		app.cloud_controls._stop_moving()
		dialog.hide()
		placing = true
		app.status.text = "Saxophone: left-click dry beach ground to add. Esc cancels; right mouse still flies."
		return
	var result: Dictionary = instruments.create_instrument(type_choice.get_item_metadata(type_choice.selected))
	if result.has("error"):
		app.status.text = result.error
		return
	select_instance(result.instrument.instrument_id)


func _placement_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		placing = false
		app.status.text = "Saxophone placement cancelled."
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		var error: String = app.transform_tool.targets.global_error()
		if not error.is_empty():
			placing = false
		else:
			var camera: Camera3D = app.ocean.get_node("Camera")
			var hit := Bonfire.ground_hit(app, camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
			error = str(hit.get("error", ""))
			if error.is_empty():
				hit = Bonfire.ground_position(app, hit.position)
				error = str(hit.get("error", ""))
			if error.is_empty():
				var result: Dictionary = instruments.create_instrument("saxophone")
				error = str(result.get("error", ""))
				if error.is_empty():
					result.instrument.move_receiver(hit.position)
					select_instance(result.instrument.instrument_id)
					placing = false
		app.status.text = error if not error.is_empty() else "Saxophone placed. Open Instruments... to view it or drop hail."
		get_viewport().set_input_as_handled()


func _delete() -> void:
	var error: String = instruments.remove_instrument(selected_id)
	if not error.is_empty():
		app.status.text = error


func _rename() -> void:
	if instrument == null:
		return
	var label := label_input.text.strip_edges()
	if label.is_empty():
		app.status.text = "An instrument name cannot be empty."
		label_input.text = instrument.instrument_label
		return
	if label != instrument.instrument_label:
		instrument.instrument_label = label
		instruments.changed.emit()


func _fill_notes() -> void:
	notes.clear()
	var octave := octaves.get_selected_id()
	var saxophone: bool = instrument != null and instrument.instrument_type == "saxophone"
	var first: int = instrument.FIRST_NOTE if saxophone else Mallet.FIRST_NOTE
	var last: int = instrument.LAST_NOTE if saxophone else Mallet.LAST_NOTE
	for note in range(first if saxophone else maxi(first, (octave + 1) * 12), last + 1 if saxophone else mini(last + 1, (octave + 2) * 12)):
		notes.add_item(Mallet.note_name(note), note - first)


func _button(parent: Node, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _tail_number(parent: Node, title: String, key: String) -> SpinBox:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var field := SpinBox.new()
	var bounds: Array = PreferencesFile.RANGES[key]
	field.min_value = bounds[0]
	field.max_value = bounds[1]
	field.step = bounds[2]
	row.add_child(field)
	return field


func _enable(value: bool) -> void:
	var error: String = instrument.set_enabled(value)
	if not error.is_empty():
		app.status.text = error
	instruments.changed.emit()


func _place() -> void:
	app.auto_flight.stop("Flight stopped: placing an instrument.")
	instrument.place_ahead()
	update_controls()


func _view(selected_octave: bool = false) -> void:
	app.auto_flight.stop("Flight stopped: viewing an instrument.")
	app.cloud_controls._stop_moving()
	instrument.focus_camera(notes.get_selected_id() if selected_octave else -1)
	dialog.hide()
	app.get_node("Controls/Panel").hide()


func _drop(indices: Array[int]) -> void:
	var error: String = instrument.drop(indices)
	if not error.is_empty():
		app.status.text = error
		last_hit.text = error


func _emergence(action: String) -> void:
	for input in emergence_inputs.values():
		if input.get_line_edit().has_focus():
			input.apply()
	if action == "cancel":
		instrument.emergence.cancel()
		app.status.text = "Ocean emergence cancelled."
	else:
		var error: String = instrument.emergence.call(action)
		app.status.text = "Ocean emergence: " + (action.replace("_", " ") if error.is_empty() else error)
	update_controls()


func _process(_delta: float) -> void:
	if placing:
		var error: String = app.transform_tool.targets.global_error()
		if not error.is_empty():
			placing = false
			app.status.text = "Saxophone placement cancelled: " + error
	if instrument != null and dialog.visible:
		if instrument.instrument_type == "saxophone":
			_update_air_supply()
			model_choice.disabled = not instrument.model_change_error().is_empty()
		_update_glow_lock()
		emergence_status.text = "Ocean emergence: " + instrument.emergence.state
		if instrument.emergence.is_active():
			for axis in 3:
				position_inputs[axis].set_value_no_signal(instrument.global_position[axis])


func _set_number(input: SpinBox, value: float) -> void:
	if displayed_id != selected_id or not input.get_line_edit().has_focus():
		input.set_value_no_signal(value)
		if displayed_id != selected_id:
			# Godot's deferred focus-exit parser must not reapply the previous instance's text.
			input.get_line_edit().text = str(input.value)


func update_controls() -> void:
	if instrument == null:
		selected_id = instruments.objects[0].instrument_id if not instruments.objects.is_empty() else ""
	choices.clear()
	for receiver in instruments.objects:
		choices.add_item(receiver.instrument_label + (" (off)" if not receiver.enabled else ""))
		choices.set_item_metadata(choices.item_count - 1, receiver.instrument_id)
		if receiver.instrument_id == selected_id:
			choices.select(choices.item_count - 1)
	var exists := instrument != null
	var mallet: bool = exists and instrument.instrument_type == "mallet"
	var piano: bool = exists and instrument.instrument_type == "piano"
	var saxophone: bool = exists and instrument.instrument_type == "saxophone"
	var pitched := mallet or piano or saxophone
	var available: bool = exists and instrument.enabled
	var moving: bool = exists and instrument.emergence.is_active()
	var playable: bool = available and instrument.emergence.is_playable()
	choices.disabled = not exists
	create_button.disabled = instruments.objects.size() >= instruments.MAX_INSTRUMENTS
	delete_button.disabled = not exists
	label_input.editable = exists
	if displayed_id != selected_id or not label_input.has_focus():
		label_input.text = instrument.instrument_label if exists else ""
	enabled.disabled = not exists
	enabled.set_pressed_no_signal(exists and instrument.enabled)
	tail_override.disabled = not exists
	tail_override.set_pressed_no_signal(exists and instrument.quiet_tail_override)
	quiet_threshold.editable = exists and instrument.quiet_tail_override
	quiet_hold.editable = quiet_threshold.editable
	if exists:
		_set_number(quiet_threshold, instrument.quiet_threshold_db)
		_set_number(quiet_hold, instrument.quiet_hold_seconds)
	show_labels.disabled = not pitched
	sound.disabled = not mallet
	if pitched:
		show_labels.set_pressed_no_signal(instrument.note_labels_visible)
		if mallet:
			sound.select(instrument.sound_bank)
		octaves.select(instrument.manual_note / 12 - 1)
		_fill_notes()
		notes.select(notes.get_item_index(instrument.manual_note - instrument.FIRST_NOTE))
	sound_info.text = "CC0 mallet samples: Versilian Studios / Sam Gossner." if mallet else ("CC0 upright piano samples: FreePats." if piano else ("Original synthesized reed tone: concert C4-C5, one note at a time.\nEach note has a hail lever; the latest impact takes over." if saxophone else ("Drum kit recordings: Lars Muldjord / FreePats (CC BY 4.0)." if exists and instrument.instrument_type == "drum_kit" else "Original synthesized drum sound.")))
	pressure_row.visible = saxophone
	model_row.visible = saxophone
	if saxophone:
		_update_air_supply()
		for index in model_choice.item_count:
			if model_choice.get_item_metadata(index) == instrument.model_id:
				model_choice.select(index)
		model_choice.disabled = not instrument.model_change_error().is_empty()
	octaves.visible = not saxophone
	octaves.disabled = not available or not pitched or saxophone
	notes.disabled = not available or not pitched
	for button in [view_button, drop_button, place_button]:
		button.disabled = not available or app.preview_paused
	drop_button.disabled = not playable or app.preview_paused
	place_button.disabled = not available or moving or app.preview_paused
	octave_button.disabled = not available or not (mallet or piano) or app.preview_paused
	chord_button.disabled = not playable or not (mallet or piano) or app.preview_paused
	for key in emergence_inputs:
		emergence_inputs[key].editable = exists and (not moving or key == "droplet_amount") and not app.get_node("OfflineExport").active
		if exists:
			_set_number(emergence_inputs[key], instrument.emergence.get(key))
	for action in emergence_buttons:
		emergence_buttons[action].disabled = not available or app.preview_paused or (not moving if action == "cancel" else moving) or app.get_node("OfflineExport").active
	for axis in 3:
		position_inputs[axis].editable = exists and not moving
		_set_number(position_inputs[axis], instrument.global_position[axis] if exists else 0.0)
	height.editable = exists
	volume.editable = exists
	if exists:
		_set_number(height, instrument.drop_height)
		volume.set_value_no_signal(instrument.volume)
		glow_mode.select(instruments.Glow.MODES.find(instrument.glow.settings.mode))
		if not glow_color.get_popup().visible:
			var color: Array = instrument.glow.settings.color
			glow_color.color = Color(color[0], color[1], color[2])
		for key in glow_inputs:
			_set_number(glow_inputs[key], instrument.glow.settings[key])
	_update_glow_lock()
	play_hint.visible = instruments.any_enabled() and not (app.transform_tool != null and app.transform_tool.active)
	displayed_id = selected_id


func _update_air_supply() -> void:
	sax_pressure.value = instrument.pressure
	if not app.windmill.state.enabled:
		pressure_value.text = "No windmill - place one in Windmill..."
	elif not app.windmill.outlet_open(instrument.instrument_id):
		pressure_value.text = "Manifold outlet closed - open it in Windmill..."
	else:
		pressure_value.text = "%d%% (shared)" % roundi(instrument.pressure * 100.0)


func _unhandled_input(event: InputEvent) -> void:
	if placing:
		_placement_input(event)
		return
	if app.preview_paused or app.cloud_controls.moving or (app.transform_tool != null and app.transform_tool.active):
		return
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		return
	var camera: Camera3D = app.ocean.get_node("Camera")
	var origin := camera.project_ray_origin(event.position)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + camera.project_ray_normal(event.position) * camera.far, Mallet.BAR_LAYER)
	var hit: Dictionary = camera.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or not hit.collider.has_meta("hail_receiver"):
		return
	var receiver: Node3D = hit.collider.get_meta("hail_receiver")
	if not instruments.objects.has(receiver):
		return
	select_instance(receiver.instrument_id)
	if hit.collider.has_meta("bar_index"):
		_drop([int(hit.collider.get_meta("bar_index"))])
	else:
		_drop([])
	get_viewport().set_input_as_handled()
