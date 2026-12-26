extends Button

const MenuWindow = preload("res://menu_window.gd")

@onready var app = get_node("../../../../..")
@onready var clouds = app.get_node("Clouds")
@onready var instruments = app.get_node("Instruments")

var dialog: AcceptDialog
var choices: OptionButton
var create_button: Button
var delete_button: Button
var place_button: Button
var move_button: Button
var position_inputs: Array[SpinBox] = []
var size_inputs: Array[SpinBox] = []
var density: SpinBox
var brightness: SpinBox
var light_range: SpinBox
var color: ColorPickerButton
var figurine_choice: OptionButton
var figurine_height: SpinBox
var figurine_heading: SpinBox
var figurine_offset: SpinBox
var figurine_position_inputs: Array[SpinBox] = []
var figurine_rotation_inputs: Array[SpinBox] = []
var selected := -1
var moving := false
var dragging := false
var drag_plane: Plane
var drag_offset := Vector3.ZERO
var hint: Label
var tabs: TabContainer
var midi_target: OptionButton
var midi_dialog: FileDialog
var midi_choose: Button
var midi_play: Button
var midi_pause: Button
var midi_stop: Button
var midi_drums: CheckBox
var midi_aimed: CheckBox
var midi_loop: CheckBox
var midi_custom_silence: CheckBox
var midi_before: SpinBox
var midi_after: SpinBox
var ignore_velocity: CheckBox
var drop_height: SpinBox
var place_target: Button
var fit_instrument: Button
var view_target: Button
var calibrate_button: Button
var midi_status: Label
var picker_emitter: Node
var conductor_enabled: CheckBox
var conductor_choose: Button
var conductor_dialog: FileDialog
var conductor_loop: CheckBox
var conductor_play: Button
var conductor_pause: Button
var conductor_stop: Button
var conductor_status: Label
var conductor_routes: VBoxContainer
var conductor_rows := {}
var conductor_signature := ""
var picker_conductor: Node


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Cloud objects"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var layout := VBoxContainer.new()
	dialog.add_child(layout)
	var actions := HBoxContainer.new()
	layout.add_child(actions)
	choices = OptionButton.new()
	choices.custom_minimum_size.x = 160
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(choices)
	choices.item_selected.connect(_select)
	create_button = _button(actions, "Create", _create)
	delete_button = _button(actions, "Delete", _delete)
	tabs = TabContainer.new()
	tabs.custom_minimum_size = Vector2(560, 420)
	layout.add_child(tabs)
	var appearance_scroll := ScrollContainer.new()
	appearance_scroll.name = "Appearance"
	appearance_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(appearance_scroll)
	var appearance := VBoxContainer.new()
	appearance.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	appearance_scroll.add_child(appearance)
	layout = appearance
	var placement := HBoxContainer.new()
	layout.add_child(placement)
	place_button = _button(placement, "Place ahead of camera", _place)
	move_button = _button(placement, "Move in view...", _start_moving)
	position_inputs = _vector_row(layout, "Position (m)", -1000000.0, 1000000.0, 0.1, "position")
	size_inputs = _vector_row(layout, "Size (m)", 2.0, 80.0, 0.5, "size")
	for axis in [0, 2]:
		size_inputs[axis].max_value = clouds.MAX_FOOTPRINT_SIZE
		size_inputs[axis].step = 0.001
		size_inputs[axis].custom_arrow_step = 0.5
	density = _number_row(layout, "Cloud density", 0.05, 3.0, 0.05, "density")
	brightness = _number_row(layout, "Core light brightness", 0.0, 16.0, 0.1, "light_energy")
	light_range = _number_row(layout, "Core light range (m)", 1.0, 120.0, 1.0, "light_range")
	var colors := _row(layout, "Core light color")
	color = ColorPickerButton.new()
	color.custom_minimum_size = Vector2(100, 28)
	color.edit_alpha = false
	colors.add_child(color)
	color.color_changed.connect(func(_value): _edit("light_color"))
	figurine_choice = OptionButton.new()
	figurine_choice.add_item("None")
	figurine_choice.set_item_metadata(0, "none")
	for id in clouds.FIGURINES:
		figurine_choice.add_item(clouds.FIGURINES[id].name)
		figurine_choice.set_item_metadata(figurine_choice.item_count - 1, id)
	_row(layout, "Figurine on cloud").add_child(figurine_choice)
	figurine_choice.item_selected.connect(func(_index): _edit_figurine())
	figurine_height = _number_row(layout, "Figurine height (m)", 1.0, 80.0, 0.1, "figurine")
	figurine_heading = _number_row(layout, "Figurine heading (degrees)", -180.0, 180.0, 1.0, "figurine")
	figurine_offset = _number_row(layout, "Figurine seat offset (m)", -40.0, 40.0, 0.1, "figurine")
	figurine_offset.tooltip_text = "Raise or lower the figurine relative to the upper cloud surface. Negative values embed it farther into the cloud."
	figurine_position_inputs = _vector_row(layout, "Figurine offset (m)", -1000.0, 1000.0, 0.1, "figurine_position")
	figurine_rotation_inputs = _vector_row(layout, "Figurine rotation (degrees)", -180.0, 180.0, 0.1, "figurine_rotation")
	for input in figurine_position_inputs:
		input.tooltip_text = "Offset from the automatic seating position, in the cloud's local axes. Y adds to the seat offset."
	for input in figurine_rotation_inputs:
		input.tooltip_text = "Rotate around the figurine's base centre. X tilts, Y adds to heading, Z rolls. Values are degrees."
	hint = Label.new()
	layout.add_child(hint)
	_build_midi_tab()
	_build_conductor_tab()
	pressed.connect(func(): _stop_moving(); _refresh(); MenuWindow.open(dialog))
	clouds.changed.connect(func():
		selected = mini(selected, clouds.objects.size() - 1)
		_refresh()
	)
	clouds.playback_changed.connect(update_controls)
	instruments.changed.connect(update_controls)
	_refresh()


func emitter() -> Node:
	return clouds.emitters[selected] if selected >= 0 and selected < clouds.emitters.size() else null


func conductor() -> Node:
	return clouds.conductors[selected] if selected >= 0 and selected < clouds.conductors.size() else null


func _build_midi_tab() -> void:
	var layout := VBoxContainer.new()
	layout.name = "MIDI - hail"
	tabs.add_child(layout)
	var target_row := _row(layout, "Launch-map reference")
	midi_target = OptionButton.new()
	target_row.add_child(midi_target)
	midi_target.item_selected.connect(func(index):
		var error: String = emitter().set_target(midi_target.get_item_metadata(index))
		_report(error)
	)
	drop_height = SpinBox.new()
	drop_height.min_value = 0.5
	drop_height.max_value = 80.0
	drop_height.step = 0.1
	_row(layout, "Placement drop clearance (m)").add_child(drop_height)
	drop_height.tooltip_text = "Place above reference uses this emission clearance. Actual cloud altitude controls MIDI flight time."
	drop_height.value_changed.connect(func(value):
		if emitter() != null:
			emitter().drop_height = value
	)
	var placement := HBoxContainer.new()
	layout.add_child(placement)
	place_target = _button(placement, "Place above reference", _place_target)
	place_target.tooltip_text = "Match the reference's position and orientation, then capture its drop pattern. Hail still falls vertically."
	fit_instrument = _button(placement, "Fit instrument 120%", _fit_instrument)
	fit_instrument.tooltip_text = "Center and resize the cloud to 120% of the instrument's width and depth."
	calibrate_button = _button(placement, "Calibrate map", func(): _report(emitter().calibrate()))
	calibrate_button.tooltip_text = "Capture the reference layout. Default drops follow the cloud, not the receiver. Optional aimed trajectories use the captured world positions."
	view_target = _button(placement, "View launch map", _view_target)
	midi_aimed = CheckBox.new()
	midi_aimed.text = "Use aimed trajectories (optional)"
	midi_aimed.tooltip_text = "Off: release from rest in a pattern attached to the cloud. On: launch toward fixed calibrated world positions. Neither mode steers airborne hail."
	layout.add_child(midi_aimed)
	midi_aimed.toggled.connect(func(value): _report(emitter().set_aimed_trajectories(value)))
	var transport := HBoxContainer.new()
	layout.add_child(transport)
	midi_choose = _button(transport, "Choose MIDI...", func():
		picker_emitter = emitter()
		midi_dialog.popup_centered_ratio(0.8)
	)
	midi_play = _button(transport, "Play MIDI", _play_midi)
	midi_pause = _button(transport, "Pause", func(): emitter().set_paused(not emitter().paused))
	midi_stop = _button(transport, "Stop", func(): emitter().stop())
	midi_drums = CheckBox.new()
	midi_drums.text = "Include percussion channel (10)"
	layout.add_child(midi_drums)
	midi_drums.toggled.connect(func(value): _report(emitter().set_percussion(value)))
	ignore_velocity = CheckBox.new()
	ignore_velocity.text = "Ignore MIDI velocity"
	ignore_velocity.tooltip_text = "Use full audio strike strength for this cloud. The receiver's volume controls overall loudness."
	layout.add_child(ignore_velocity)
	ignore_velocity.toggled.connect(func(value):
		if emitter() != null:
			emitter().ignore_velocity = value
	)
	midi_loop = CheckBox.new()
	midi_loop.text = "Loop MIDI"
	layout.add_child(midi_loop)
	midi_custom_silence = CheckBox.new()
	midi_custom_silence.text = "Custom silence (replace MIDI edge rests)"
	layout.add_child(midi_custom_silence)
	midi_before = _midi_seconds(layout, "Before first note (s)")
	midi_after = _midi_seconds(layout, "After this cloud's ringing (s)")
	for toggle in [midi_loop, midi_custom_silence]:
		toggle.toggled.connect(func(_value): _set_playback_options())
	for input in [midi_before, midi_after]:
		input.value_changed.connect(func(_value): _set_playback_options())
	midi_status = Label.new()
	midi_status.custom_minimum_size.x = 520
	midi_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(midi_status)
	midi_dialog = FileDialog.new()
	midi_dialog.mode_overrides_title = false
	midi_dialog.title = "Choose this cloud's MIDI score"
	midi_dialog.access = FileDialog.ACCESS_FILESYSTEM
	midi_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	midi_dialog.filters = PackedStringArray(["*.mid, *.midi ; Standard MIDI files"])
	dialog.add_child(midi_dialog)
	midi_dialog.file_selected.connect(func(path):
		if is_instance_valid(picker_emitter) and clouds.emitters.has(picker_emitter):
			_report(picker_emitter.load_file(path))
		elif picker_emitter != null:
			_report("The cloud that opened this MIDI picker was removed.")
		else:
			_load_midi(path)
		picker_emitter = null
	)
	midi_dialog.canceled.connect(func(): picker_emitter = null)


func _build_conductor_tab() -> void:
	var layout := VBoxContainer.new()
	layout.name = "Conductor"
	tabs.add_child(layout)
	conductor_enabled = CheckBox.new()
	conductor_enabled.text = "Use this cloud as a conductor"
	layout.add_child(conductor_enabled)
	conductor_enabled.toggled.connect(func(value): _report_conductor(conductor().set_enabled(value)))
	var transport := HBoxContainer.new()
	layout.add_child(transport)
	conductor_choose = _button(transport, "Choose MIDI...", func():
		picker_conductor = conductor()
		conductor_dialog.popup_centered_ratio(0.8)
	)
	conductor_play = _button(transport, "Play ensemble", _play_conductor)
	conductor_pause = _button(transport, "Pause", func(): conductor().set_paused(not conductor().paused))
	conductor_stop = _button(transport, "Stop", func(): conductor().stop())
	conductor_loop = CheckBox.new()
	conductor_loop.text = "Loop ensemble"
	layout.add_child(conductor_loop)
	conductor_loop.toggled.connect(func(value): _report_conductor(conductor().set_loop(value)))
	var help := Label.new()
	help.text = "Select musician clouds. Numbers are 1-based.\nChannels/tracks: * = all; use commas for lists.\nChannels: melodic = all except channel 10. Negative offset = earlier."
	layout.add_child(help)
	var heading := _row(layout, "Musician cloud")
	for title in ["Channels", "Tracks", "Offset (ms)"]:
		var label := Label.new()
		label.text = title
		label.custom_minimum_size.x = 100
		heading.add_child(label)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 180
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(scroll)
	conductor_routes = VBoxContainer.new()
	conductor_routes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(conductor_routes)
	conductor_status = Label.new()
	conductor_status.custom_minimum_size.x = 520
	conductor_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(conductor_status)
	conductor_dialog = FileDialog.new()
	conductor_dialog.mode_overrides_title = false
	conductor_dialog.title = "Choose the conductor's MIDI score"
	conductor_dialog.access = FileDialog.ACCESS_FILESYSTEM
	conductor_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	conductor_dialog.filters = PackedStringArray(["*.mid, *.midi ; Standard MIDI files"])
	dialog.add_child(conductor_dialog)
	conductor_dialog.file_selected.connect(func(path):
		if is_instance_valid(picker_conductor) and clouds.conductors.has(picker_conductor):
			_report_conductor(picker_conductor.load_file(path))
		else:
			_report_conductor("The conductor that opened this MIDI picker was removed.")
		picker_conductor = null
	)
	conductor_dialog.canceled.connect(func(): picker_conductor = null)


func _report_conductor(error: String) -> void:
	if not error.is_empty():
		app.status.text = "Conductor: " + error
	update_controls()
	if not error.is_empty():
		conductor_status.text = error


func _play_conductor() -> void:
	var error: String = conductor().play()
	if error.is_empty():
		app._stop_music()
	_report_conductor(error)


func _parse_route_list(text: String, maximum: int, melodic: bool = false) -> Dictionary:
	var value := text.strip_edges().to_lower()
	if value in ["*", "all"]:
		return {"values": []}
	if melodic and value == "melodic":
		var channels := []
		for channel in 16:
			if channel != 9:
				channels.append(channel)
		return {"values": channels}
	var result := []
	for part in value.split(",", true):
		var number := part.strip_edges()
		if not number.is_valid_int() or int(number) < 1 or int(number) > maximum or int(number) - 1 in result:
			return {"error": "Use unique numbers from 1 to %d, separated by commas, or * for all." % maximum}
		result.append(int(number) - 1)
	return {"values": result}


func _route_text(values: Array, melodic: bool = false) -> String:
	if values.is_empty():
		return "*"
	if melodic and values.size() == 15 and not 9 in values:
		return "melodic"
	var parts := PackedStringArray()
	for value in values:
		parts.append(str(int(value) + 1))
	return ",".join(parts)


func _change_route(owner: Node, id: String, checked: bool, channels: LineEdit, tracks: LineEdit, offset: LineEdit) -> void:
	if not is_instance_valid(owner) or conductor() != owner:
		return
	if not checked:
		_report_conductor(owner.set_route(id, [], [], false))
		return
	var channel_list := _parse_route_list(channels.text, 16, true)
	var track_list := _parse_route_list(tracks.text, 65536)
	if channel_list.has("error") or track_list.has("error"):
		_report_conductor(channel_list.get("error", track_list.get("error", "")))
		return
	var value := offset.text.strip_edges()
	if not value.is_valid_int() or int(value) < -1000 or int(value) > 1000:
		_report_conductor("Use a whole timing offset from -1000 to 1000 ms.")
		return
	_report_conductor(owner.set_route(id, channel_list["values"], track_list["values"], true, int(value)))


func _refresh_conductor_routes() -> void:
	var current := conductor()
	var descriptions := []
	if current != null:
		for index in clouds.objects.size():
			if index == selected or clouds.conductors[index].enabled:
				continue
			var score: Node = clouds.emitters[index]
			var label: String = score.instrument.instrument_label if is_instance_valid(score.instrument) else "No instrument"
			descriptions.append({"id": clouds.configurations[index].id, "label": "Cloud %d - %s" % [index + 1, label], "kit": is_instance_valid(score.instrument) and score.instrument.instrument_type == "drum_kit"})
		for route in current.routes:
			var found := false
			for description in descriptions:
				if description.id == route.cloud_id:
					found = true
					break
			if not found:
				descriptions.append({"id": route.cloud_id, "label": "Unavailable cloud: " + route.cloud_id, "kit": false})
	var signature := JSON.stringify([selected, descriptions, current.settings_snapshot() if current != null else {}, current.active if current != null else false])
	if signature == conductor_signature:
		return
	conductor_signature = signature
	for child in conductor_routes.get_children():
		conductor_routes.remove_child(child)
		child.queue_free()
	conductor_rows.clear()
	for description in descriptions:
		var route: Dictionary = current.route_for(description.id)
		var row := HBoxContainer.new()
		conductor_routes.add_child(row)
		var check := CheckBox.new()
		check.text = description.label
		check.tooltip_text = description.label
		check.clip_text = true
		check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		check.button_pressed = not route.is_empty()
		check.disabled = not current.enabled or current.active
		row.add_child(check)
		var channels := LineEdit.new()
		channels.custom_minimum_size.x = 100
		channels.text = _route_text(route.channels, true) if not route.is_empty() else ("10" if description.kit else "melodic")
		channels.editable = check.button_pressed and not check.disabled
		row.add_child(channels)
		var tracks := LineEdit.new()
		tracks.custom_minimum_size.x = 100
		tracks.text = _route_text(route.tracks) if not route.is_empty() else "*"
		tracks.editable = channels.editable
		row.add_child(tracks)
		var offset := LineEdit.new()
		offset.custom_minimum_size.x = 100
		offset.text = str(route.offset_ms) if not route.is_empty() else "0"
		offset.tooltip_text = "Milliseconds: negative plays earlier, positive plays later."
		offset.editable = channels.editable
		row.add_child(offset)
		var id: String = description.id
		check.toggled.connect(func(value): _change_route(current, id, value, channels, tracks, offset))
		for input in [channels, tracks, offset]:
			input.text_submitted.connect(func(_value): _change_route(current, id, check.button_pressed, channels, tracks, offset))
			input.focus_exited.connect(func(): _change_route(current, id, check.button_pressed, channels, tracks, offset))
		conductor_rows[id] = {"selected": check, "channels": channels, "tracks": tracks, "offset": offset}


func _midi_seconds(parent: Node, title: String) -> SpinBox:
	var input := SpinBox.new()
	input.min_value = 0
	input.max_value = clouds.MidiHail.MAX_SILENCE
	input.step = 0.1
	_row(parent, title).add_child(input)
	return input


func _report(error: String) -> void:
	if not error.is_empty():
		app.status.text = "Cloud MIDI: " + error
	update_controls()
	if not error.is_empty():
		midi_status.text = error


func _load_midi(path: String) -> void:
	if emitter() == null:
		_report("Create or select a cloud first.")
		return
	_report(emitter().load_file(path))


func _play_midi() -> void:
	app._stop_music()
	_report(emitter().play())


func _set_playback_options() -> void:
	if emitter() != null:
		_report(emitter().set_playback_options(midi_loop.button_pressed, midi_custom_silence.button_pressed, midi_before.value, midi_after.value))


func _place_target() -> void:
	_stop_moving()
	var error: String = emitter().place_above_target()
	_report(error)
	if error.is_empty():
		app.status.text = "Cloud placed, rotation aligned and pattern calibrated. Default drops follow the cloud, not the receiver."


func _fit_instrument() -> void:
	_stop_moving()
	var error: String = emitter().fit_above_instrument()
	_report(error)
	if error.is_empty():
		app.status.text = "Cloud fitted to 120% of the instrument footprint and calibrated."


func _view_target() -> void:
	app.auto_flight.stop("Flight stopped: viewing a cloud performer.")
	_stop_moving()
	var error: String = emitter().focus_camera()
	if not error.is_empty():
		_report(error)
		return
	dialog.hide()
	app.get_node("Controls/Panel").hide()


func _process(_delta: float) -> void:
	var score := emitter()
	if score != null and score.active:
		midi_status.text = score.selected_path.get_file() + "\n" + score.progress_text()
	var current := conductor()
	if current != null and current.active and not current.members.is_empty():
		conductor_status.text = current.selected_path.get_file() + "\n" + current.status + "\n" + current.members[0].progress_text()


func _button(parent: Node, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _number(parent: Node, minimum: float, maximum: float, increment: float, field: String, axis: int = -1) -> SpinBox:
	var input := SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = increment
	input.custom_minimum_size.x = 100
	parent.add_child(input)
	input.value_changed.connect(func(_value): _edit(field, axis))
	return input


func _number_row(parent: Node, title: String, minimum: float, maximum: float, increment: float, field: String) -> SpinBox:
	return _number(_row(parent, title), minimum, maximum, increment, field)


func _vector_row(parent: Node, title: String, minimum: float, maximum: float, increment: float, field: String) -> Array[SpinBox]:
	var row := _row(parent, title)
	var inputs: Array[SpinBox] = []
	for axis in 3:
		var input := _number(row, minimum, maximum, increment, field, axis)
		input.prefix = ["X", "Y", "Z"][axis]
		input.custom_minimum_size.x = 115
		inputs.append(input)
	return inputs


func _locked() -> bool:
	return emitter() != null and (emitter().active or is_instance_valid(emitter().conductor_owner) or conductor().active)


func _create() -> void:
	selected = clouds.create_cloud()
	if selected == -1:
		app.status.text = "Cloud limit reached (%d). Delete a cloud before creating another." % clouds.MAX_CLOUDS
		selected = clouds.objects.size() - 1
	_refresh()


func _delete() -> void:
	if selected < 0 or _locked():
		return
	clouds.delete_cloud(selected)
	selected = mini(selected, clouds.objects.size() - 1)
	_refresh()


func _select(index: int) -> void:
	selected = index
	_refresh()


func _place() -> void:
	if selected < 0 or _locked():
		return
	var camera: Camera3D = app.ocean.get_node("Camera")
	var location := camera.global_position - camera.global_basis.z * 30.0
	location.y = maxf(location.y, app.ocean.get_node("Water").global_position.y + 8.0)
	clouds.move_cloud(selected, location)
	_refresh()


func _edit(field: String, axis: int = -1) -> void:
	if selected < 0 or _locked():
		return
	if field in ["figurine", "figurine_position", "figurine_rotation"]:
		_edit_figurine()
		return
	var data: Dictionary = clouds.configurations[selected]
	match field:
		"position":
			data.position[axis] = position_inputs[axis].value
		"size":
			data.size[axis] = size_inputs[axis].value
		"density":
			data.density = density.value
		"light_energy":
			data.light_energy = brightness.value
		"light_range":
			data.light_range = light_range.value
		"light_color":
			data.light_color = [color.color.r, color.color.g, color.color.b]
	clouds.update_cloud(selected)


func _edit_figurine() -> void:
	if selected < 0 or _locked():
		return
	var error: String = clouds.set_figurine(selected, {
		"asset": figurine_choice.get_item_metadata(figurine_choice.selected),
		"height": figurine_height.value, "heading": figurine_heading.value, "offset_y": figurine_offset.value,
		"position": figurine_position_inputs.map(func(input): return input.value),
		"rotation": figurine_rotation_inputs.map(func(input): return input.value),
	})
	if not error.is_empty():
		app.status.text = "Cloud figurine: " + error
		_refresh()
		hint.text = error


func _refresh() -> void:
	choices.clear()
	for index in clouds.objects.size():
		choices.add_item("Cloud %d%s" % [index + 1, " (conductor)" if clouds.conductors[index].enabled else ""])
	if selected >= 0:
		choices.select(selected)
		var data: Dictionary = clouds.configurations[selected]
		for axis in 3:
			position_inputs[axis].set_value_no_signal(data.position[axis])
			size_inputs[axis].set_value_no_signal(data.size[axis])
		density.set_value_no_signal(data.density)
		brightness.set_value_no_signal(data.light_energy)
		light_range.set_value_no_signal(data.light_range)
		color.color = Color(data.light_color[0], data.light_color[1], data.light_color[2])
		for index in figurine_choice.item_count:
			if figurine_choice.get_item_metadata(index) == data.figurine.asset:
				figurine_choice.select(index)
				break
		figurine_height.set_value_no_signal(data.figurine.height)
		figurine_heading.set_value_no_signal(data.figurine.heading)
		figurine_offset.set_value_no_signal(data.figurine.offset_y)
		for axis in 3:
			figurine_position_inputs[axis].set_value_no_signal(data.figurine.position[axis])
			figurine_rotation_inputs[axis].set_value_no_signal(data.figurine.rotation[axis])
	update_controls()


func update_controls() -> void:
	var locked := _locked()
	if locked:
		_stop_moving()
	var editable := selected >= 0 and not locked
	create_button.disabled = clouds.objects.size() >= clouds.MAX_CLOUDS
	delete_button.disabled = not editable
	place_button.disabled = not editable
	move_button.disabled = not editable
	choices.disabled = clouds.objects.is_empty()
	for input in position_inputs + size_inputs + [density, brightness, light_range]:
		input.editable = editable
	color.disabled = not editable
	figurine_choice.disabled = not editable
	var has_figurine: bool = selected >= 0 and clouds.configurations[selected].figurine.asset != "none"
	for input in [figurine_height, figurine_heading, figurine_offset] + figurine_position_inputs + figurine_rotation_inputs:
		input.editable = editable and has_figurine
	hint.modulate = Color(1, 0.8, 0.5) if locked else Color.WHITE
	hint.text = "Stop this cloud's MIDI playback to edit its geometry." if locked else "Create a cloud near the camera, then drag it or edit X/Y/Z.\nX/Z: ground position; Y: altitude. Size: width/height/depth."
	var score := emitter()
	var current := conductor()
	var is_conductor: bool = current != null and current.enabled
	midi_target.clear()
	midi_target.add_item("None")
	midi_target.set_item_metadata(0, "")
	for receiver in instruments.objects:
		midi_target.add_item(receiver.instrument_label)
		midi_target.set_item_metadata(midi_target.item_count - 1, receiver.instrument_id)
	midi_target.add_item("Water (flat mean-level surface)")
	midi_target.set_item_metadata(midi_target.item_count - 1, "water")
	var target_index := 0
	if score != null:
		target_index = -1
		for index in midi_target.item_count:
			if midi_target.get_item_metadata(index) == score.target_id:
				target_index = index
				break
		if target_index < 0:
			midi_target.add_item("Missing reference: " + score.target_id)
			target_index = midi_target.item_count - 1
			midi_target.set_item_metadata(target_index, score.target_id)
	var playing: bool = score != null and score.active
	var reference_ready: bool = score == null or not is_instance_valid(score.instrument) or score.instrument.emergence == null or score.instrument.emergence.is_playable()
	var reference_available: bool = score != null and is_instance_valid(score.instrument) and score.instrument.enabled and reference_ready
	var available: bool = score != null and (not score.launch_map.is_empty() or reference_available)
	for control in [midi_target, midi_choose, midi_drums, midi_aimed, midi_loop, midi_custom_silence]:
		control.disabled = score == null or locked or is_conductor
	ignore_velocity.disabled = score == null or is_conductor
	drop_height.editable = score != null and not locked and not is_conductor
	place_target.disabled = not reference_available or locked or is_conductor
	fit_instrument.disabled = not reference_available or locked or is_conductor or not instruments.objects.has(score.instrument)
	calibrate_button.disabled = not reference_available or locked or is_conductor
	view_target.disabled = not available or app.preview_paused or is_conductor
	midi_play.disabled = not available or locked or app.preview_paused or is_conductor or score.notes.is_empty()
	midi_pause.disabled = not playing or app.preview_paused or is_instance_valid(score.conductor_owner)
	midi_stop.disabled = score == null or is_conductor or is_instance_valid(score.conductor_owner)
	midi_before.editable = score != null and not locked and not is_conductor and score.custom_silence
	midi_after.editable = midi_before.editable
	midi_pause.text = "Resume" if playing and score.paused else "Pause"
	if score != null:
		midi_target.select(target_index)
		drop_height.set_value_no_signal(score.drop_height)
		midi_drums.set_pressed_no_signal(score.include_percussion)
		midi_aimed.set_pressed_no_signal(score.aimed_trajectories)
		midi_loop.set_pressed_no_signal(score.loop_enabled)
		midi_custom_silence.set_pressed_no_signal(score.custom_silence)
		midi_before.set_value_no_signal(score.silence_before)
		midi_after.set_value_no_signal(score.silence_after)
		ignore_velocity.set_pressed_no_signal(score.ignore_velocity)
		midi_status.text = score.selected_path.get_file() + "\n" + score.progress_text()
		midi_choose.tooltip_text = score.selected_path
	else:
		midi_status.text = "Create or select a cloud to configure its MIDI performer."
	if is_conductor:
		midi_status.text = "This cloud is a conductor. Use the Conductor tab for playback."
	conductor_enabled.disabled = current == null or locked
	conductor_choose.disabled = current == null or not current.enabled or current.active
	conductor_loop.disabled = conductor_choose.disabled
	conductor_play.disabled = current == null or not current.enabled or current.active or current.path.is_empty() or current.routes.is_empty() or app.preview_paused
	conductor_pause.disabled = current == null or not current.active or app.preview_paused
	conductor_stop.disabled = current == null or not current.active
	if current != null:
		conductor_enabled.set_pressed_no_signal(current.enabled)
		conductor_loop.set_pressed_no_signal(current.looping)
		conductor_pause.text = "Resume" if current.active and current.paused else "Pause"
		conductor_status.text = current.selected_path.get_file() + "\n" + current.status
		conductor_choose.tooltip_text = current.selected_path
	else:
		conductor_status.text = "Create or select a cloud to configure its conductor role."
	_refresh_conductor_routes()


func apply_settings(data: Array) -> void:
	_stop_moving()
	clouds.apply_settings(data)
	selected = 0 if not clouds.objects.is_empty() else -1
	_refresh()


func _start_moving() -> void:
	if selected < 0 or _locked():
		return
	app.auto_flight.stop("Flight stopped: moving clouds.")
	dialog.hide()
	moving = true
	app.status.text = "Cloud move: left-drag a cloud in the view plane. Right mouse still flies. Esc finishes."


func _stop_moving() -> void:
	moving = false
	dragging = false


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		dragging = false


func _unhandled_input(event: InputEvent) -> void:
	if not moving or _locked():
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_stop_moving()
		app.status.text = "Cloud move finished."
		get_viewport().set_input_as_handled()
		return
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		dragging = false
		return
	var camera: Camera3D = app.ocean.get_node("Camera")
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = false
		if event.pressed:
			var hit: Dictionary = clouds.pick(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
			if not hit.is_empty():
				_select(hit.index)
				drag_plane = Plane(camera.global_basis.z, hit.position)
				drag_offset = clouds.objects[selected].global_position - hit.position
				dragging = true
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and dragging:
		var hit: Variant = drag_plane.intersects_ray(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
		if hit != null:
			clouds.move_cloud(selected, hit + drag_offset)
			_refresh()
		get_viewport().set_input_as_handled()
