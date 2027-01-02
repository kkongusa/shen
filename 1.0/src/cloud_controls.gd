extends Button

const MenuWindow = preload("res://menu_window.gd")
const Stage = preload("res://ensemble_stage.gd")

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
var keep_cloud_size: CheckBox
var view_target: Button
var calibrate_button: Button
var midi_status: Label
var picker_emitter: Node
var conductor_enabled: CheckBox
var conductor_choose: Button
var conductor_dialog: FileDialog
var conductor_loop: CheckBox
var conductor_master_gain: SpinBox
var conductor_auto_level: Button
var conductor_reset_trims: Button
var show_musician_clouds: Button
var hide_musician_clouds: Button
var cloud_visible: CheckBox
var conductor_instrument_gains: VBoxContainer
var conductor_gain_inputs := {}
var conductor_gain_labels := {}
var conductor_play: Button
var conductor_pause: Button
var conductor_stop: Button
var conductor_rise: Button
var conductor_lower: Button
var canopy_profile: OptionButton
var canopy_height: SpinBox
var conductor_camera_view: OptionButton
var conductor_camera_apply: Button
var conductor_camera_restore: Button
var conductor_camera_original := {}
var conductor_status: Label
var conductor_routes: VBoxContainer
var conductor_rows := {}
var conductor_signature := ""
var picker_conductor: Node
var staging_button: Button
var staging_dialog: AcceptDialog
var staging_owner: Node
var staging_fields := {}
var staging_layout: OptionButton
var staging_spacing: OptionButton
var staging_water: OptionButton
var staging_status: RichTextLabel
var staging_preview: Button
var staging_undo: Button
var staging_busy := false
var staging_committing := false
var staging_approval: ConfirmationDialog
var staging_summary: RichTextLabel
var staging_recommend: Button
var staging_pending := {}
var ensemble_view: OptionButton
var view_instrument: OptionButton
var staging_camera: Button
var staging_instruments: Array = []
var staging_live := {}
var staging_overlay: Node3D
var staging_boxes: CheckBox
var staging_envelopes: CheckBox
var staging_obstructions: CheckBox
var staging_inspect_view: OptionButton
var staging_anchor_inputs: Array[SpinBox] = []
var staging_anchor_display: Array[float] = [0.0, 0.0, 0.0]
var staging_heading: SpinBox
var staging_heading_display := 0.0
var staging_move_step: SpinBox
var staging_height: SpinBox
var staging_height_display := 0.0
var staging_height_offset := 0.0
var staging_move_buttons: Array[Button] = []
var staging_placement_committing := false
var staging_offset := Vector3.ZERO
var staging_initial_heading := 0.0
var staging_underwater := false
var staging_review_status: RichTextLabel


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
	cloud_visible = CheckBox.new()
	cloud_visible.text = "Visible"
	cloud_visible.tooltip_text = "Show the cloud, its light, figurine and decorative rain. MIDI hail still works when hidden."
	layout.add_child(cloud_visible)
	cloud_visible.toggled.connect(_set_cloud_visible)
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
	_build_staging_dialog()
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
	drop_height.tooltip_text = "Placement uses this emission clearance. Actual cloud altitude controls MIDI flight time."
	drop_height.value_changed.connect(func(value):
		if emitter() != null:
			emitter().drop_height = value
	)
	var placement := HBoxContainer.new()
	layout.add_child(placement)
	place_target = _button(placement, "Place above instrument", _place_target)
	place_target.tooltip_text = "Place and align the cloud, fit the instrument footprint unless size is kept, and calibrate its drop pattern."
	keep_cloud_size = CheckBox.new()
	keep_cloud_size.text = "Keep current size"
	placement.add_child(keep_cloud_size)
	keep_cloud_size.toggled.connect(func(value): emitter().set_keep_current_size(value))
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
	var emergence := HBoxContainer.new()
	layout.add_child(emergence)
	conductor_rise = _button(emergence, "Rise ensemble", func(): _move_ensemble(true))
	conductor_lower = _button(emergence, "Lower ensemble", func(): _move_ensemble(false))
	var canopy_tools := _row(layout, "Rain Canopy")
	canopy_profile = OptionButton.new()
	canopy_profile.add_item("Compact")
	canopy_profile.add_item("Natural cloud")
	canopy_tools.add_child(canopy_profile)
	var height_label := Label.new()
	height_label.text = "Height offset (m)"
	canopy_tools.add_child(height_label)
	canopy_height = SpinBox.new()
	canopy_height.min_value = -clouds.CloudConductor.MAX_CANOPY_HEIGHT_OFFSET
	canopy_height.max_value = clouds.CloudConductor.MAX_CANOPY_HEIGHT_OFFSET
	canopy_height.step = 0.5
	canopy_height.tooltip_text = "Raise or lower all assigned canopies relative to their auto-fit height, without moving instruments. The hail release plane stays at least 1 m above the highest key or water."
	canopy_tools.add_child(canopy_height)
	canopy_profile.item_selected.connect(func(_index): _edit_canopy_appearance())
	canopy_height.value_changed.connect(func(_value): _edit_canopy_appearance())
	var camera_tools := _row(layout, "Quick camera view")
	conductor_camera_view = OptionButton.new()
	for label in Stage.QUICK_VIEW_LABELS:
		conductor_camera_view.add_item(label)
	camera_tools.add_child(conductor_camera_view)
	conductor_camera_view.item_selected.connect(func(_index): _quick_conductor_camera())
	conductor_camera_apply = _button(camera_tools, "View", _quick_conductor_camera)
	conductor_camera_restore = _button(camera_tools, "Restore original view", _restore_conductor_camera)
	conductor_camera_restore.tooltip_text = "Return to the camera view saved before your first preset selection. Further selections keep that original view."
	staging_button = _button(layout, "Arrange ensemble / camera views...", _open_staging)
	conductor_loop = CheckBox.new()
	conductor_loop.text = "Loop ensemble"
	layout.add_child(conductor_loop)
	conductor_loop.toggled.connect(func(value): _report_conductor(conductor().set_loop(value)))
	var mix_row := _row(layout, "Ensemble volume (dB)")
	conductor_master_gain = _gain_input(mix_row)
	conductor_master_gain.tooltip_text = "Master gain for conducted instrument strikes. 0 dB leaves volume unchanged."
	conductor_master_gain.value_changed.connect(func(value): _report_conductor(conductor().set_mix_gain(value)))
	conductor_auto_level = _button(mix_row, "Auto level", func(): _report_conductor(conductor().auto_level_mix()))
	conductor_auto_level.tooltip_text = "Replace the instrument trims based on distance from the current camera. You can fine-tune them afterward."
	conductor_reset_trims = _button(mix_row, "Reset trims", func(): _report_conductor(conductor().reset_mix_trims()))
	conductor_reset_trims.tooltip_text = "Set all instrument trims to 0 dB without changing ensemble volume."
	var help := Label.new()
	help.text = "Select musician clouds, or select Rain Canopy rows with the same cloud number.\nCanopy instruments can share channels and tracks. Numbers are 1-based.\n* = all; use commas for lists. Melodic excludes channel 10. Negative offset = earlier."
	layout.add_child(help)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 180
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(scroll)
	var scroll_layout := VBoxContainer.new()
	scroll_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(scroll_layout)
	var visibility_tools := _row(scroll_layout, "Musician clouds")
	show_musician_clouds = _button(visibility_tools, "Show all", func(): _report_conductor(conductor().set_musician_cloud_visibility(true)))
	hide_musician_clouds = _button(visibility_tools, "Hide all", func(): _report_conductor(conductor().set_musician_cloud_visibility(false)))
	hide_musician_clouds.tooltip_text = "Hide individual clouds for assigned instruments, leaving Rain Canopies and conductor clouds unchanged."
	conductor_instrument_gains = VBoxContainer.new()
	scroll_layout.add_child(conductor_instrument_gains)
	var heading := _row(scroll_layout, "Musician cloud")
	for title in ["Channels", "Tracks", "Offset (ms)"]:
		var label := Label.new()
		label.text = title
		label.custom_minimum_size.x = 100
		heading.add_child(label)
	conductor_routes = VBoxContainer.new()
	conductor_routes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_layout.add_child(conductor_routes)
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


func _edit_canopy_appearance() -> void:
	var current := conductor()
	if current != null:
		_report_conductor(current.set_canopy_appearance(canopy_profile.selected == 1, canopy_height.value))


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


func _change_route(owner: Node, id: String, checked: bool, channels: LineEdit, tracks: LineEdit, offset: LineEdit, instrument_id: String = "") -> void:
	if not is_instance_valid(owner) or conductor() != owner:
		return
	if not checked:
		_report_conductor(owner.set_route(id, [], [], false, 0, instrument_id))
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
	_report_conductor(owner.set_route(id, channel_list["values"], track_list["values"], true, int(value), instrument_id))


func _refresh_conductor_routes() -> void:
	var current := conductor()
	var descriptions := []
	if current != null:
		for index in clouds.objects.size():
			if index == selected or clouds.conductors[index].enabled:
				continue
			var score: Node = clouds.emitters[index]
			var id: String = clouds.configurations[index].id
			var label: String = score.instrument.instrument_label if is_instance_valid(score.instrument) else "No instrument"
			descriptions.append({"id": id, "instrument": "", "label": "Cloud %d - %s" % [index + 1, label], "kit": is_instance_valid(score.instrument) and score.instrument.instrument_type == "drum_kit"})
			for instrument in app.get_node("Instruments").objects:
				if instrument.enabled:
					descriptions.append({"id": id, "instrument": instrument.instrument_id, "label": "Rain Canopy %d - %s" % [index + 1, instrument.instrument_label], "kit": instrument.instrument_type == "drum_kit"})
		for route in current.routes:
			var target: String = route.get("instrument_id", "")
			var found := false
			for description in descriptions:
				if description.id == route.cloud_id and description.instrument == target:
					found = true
					break
			if not found:
				descriptions.append({"id": route.cloud_id, "instrument": target, "label": "Unavailable route: " + route.cloud_id, "kit": false})
	var signature := JSON.stringify([selected, descriptions, [current.enabled, current.routes, current.active] if current != null else []])
	if signature == conductor_signature:
		return
	conductor_signature = signature
	for child in conductor_routes.get_children():
		conductor_routes.remove_child(child)
		child.queue_free()
	conductor_rows.clear()
	for description in descriptions:
		var target: String = description.instrument
		var route: Dictionary = current.route_for(description.id, target)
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
		check.toggled.connect(func(value): _change_route(current, id, value, channels, tracks, offset, target))
		for input in [channels, tracks, offset]:
			input.text_submitted.connect(func(_value): _change_route(current, id, check.button_pressed, channels, tracks, offset, target))
			input.focus_exited.connect(func(): _change_route(current, id, check.button_pressed, channels, tracks, offset, target))
		conductor_rows[id if target.is_empty() else JSON.stringify([id, target])] = {"selected": check, "channels": channels, "tracks": tracks, "offset": offset}


func _gain_input(parent: Node) -> SpinBox:
	var input := SpinBox.new()
	input.min_value = clouds.CloudConductor.MIN_GAIN_DB
	input.max_value = clouds.CloudConductor.MAX_GAIN_DB
	input.step = clouds.CloudConductor.GAIN_STEP_DB
	input.custom_minimum_size.x = 100
	parent.add_child(input)
	return input


func _refresh_conductor_mix(current: Node) -> void:
	var labels := {}
	if current != null and current.enabled:
		for instrument in current.mix_instruments().values():
			labels[instrument.instrument_id] = instrument.instrument_label
	if labels != conductor_gain_labels:
		conductor_gain_labels = labels
		conductor_gain_inputs.clear()
		for child in conductor_instrument_gains.get_children():
			conductor_instrument_gains.remove_child(child)
			child.queue_free()
		if not labels.is_empty():
			var title := Label.new()
			title.text = "Instrument volume trims (dB)"
			conductor_instrument_gains.add_child(title)
		for id in labels:
			var input := _gain_input(_row(conductor_instrument_gains, labels[id]))
			input.tooltip_text = "Added to ensemble volume. Try +3 to +6 dB for a distant instrument."
			input.value_changed.connect(func(value): _report_conductor(conductor().set_mix_gain(value, id)))
			conductor_gain_inputs[id] = input
	_update_mix_lock(current)
	conductor_master_gain.set_value_no_signal(current.master_gain_db if current != null else 0.0)
	for id in conductor_gain_inputs:
		conductor_gain_inputs[id].set_value_no_signal(current.instrument_gains_db.get(id, 0.0))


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
	var error: String = emitter().place_above_reference()
	_report(error)
	if error.is_empty():
		app.status.text = "Cloud placed, rotation aligned and pattern calibrated. Default drops follow the cloud, not the receiver."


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
	if dialog.visible and tabs.get_current_tab_control().name == "Conductor":
		_update_canopy_lock(current)
		_update_mix_lock(current)
	if dialog.visible:
		_update_cloud_visibility_controls(current)


func _set_cloud_visible(value: bool) -> void:
	var indices: Array[int] = [selected]
	_report(clouds.set_cloud_visibility(indices, value))
	_update_cloud_visibility_controls(conductor())


func _update_cloud_visibility_controls(current: Node) -> void:
	var locked: bool = clouds.visibility_locked()
	cloud_visible.disabled = selected < 0 or locked
	cloud_visible.set_pressed_no_signal(selected >= 0 and clouds.objects[selected].visible)
	var no_members: bool = current == null or current.musician_cloud_indices().is_empty()
	show_musician_clouds.disabled = locked or no_members
	hide_musician_clouds.disabled = locked or no_members


func _update_mix_lock(current: Node) -> void:
	var editable: bool = current != null and not current.mix_locked()
	conductor_master_gain.editable = editable
	conductor_auto_level.disabled = not editable or conductor_gain_inputs.size() < 2
	conductor_reset_trims.disabled = not editable or current.instrument_gains_db.is_empty()
	for input in conductor_gain_inputs.values():
		input.editable = editable


func _update_canopy_lock(current: Node) -> void:
	var locked: bool = current == null or not current.canopy_appearance_guard().is_empty()
	canopy_profile.disabled = locked
	canopy_height.editable = not locked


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
	return emitter() != null and (emitter().active or is_instance_valid(emitter().conductor_owner) or conductor().active or clouds.canopy_busy(emitter().cloud))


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
			var location := Vector3(data.position[0], data.position[1], data.position[2])
			location[axis] = position_inputs[axis].value
			clouds.move_cloud(selected, location)
			return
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
	var water_reference: bool = score != null and score.target_id == "water"
	place_target.text = "Place above water" if water_reference else "Place above instrument"
	keep_cloud_size.disabled = place_target.disabled or water_reference
	keep_cloud_size.set_pressed_no_signal(score != null and not water_reference and score.keep_current_size)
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
	staging_button.disabled = current == null or not current.enabled
	var motion_locked: bool = current == null or not Stage.guard(app, current, true).is_empty()
	if not motion_locked:
		motion_locked = Stage.members(app, current, true).has("error")
	conductor_rise.disabled = motion_locked
	conductor_lower.disabled = motion_locked
	_update_canopy_lock(current)
	canopy_profile.select(1 if current != null and current.natural_canopy else 0)
	canopy_height.set_value_no_signal(current.canopy_height_offset if current != null else 0.0)
	var camera_locked := not _ensemble_camera_guard().is_empty()
	var view_locked: bool = camera_locked or current == null or Stage.members(app, current, true).has("error")
	conductor_camera_view.disabled = view_locked
	conductor_camera_apply.disabled = view_locked
	conductor_camera_restore.disabled = camera_locked or conductor_camera_original.is_empty()
	if current != null:
		conductor_enabled.set_pressed_no_signal(current.enabled)
		conductor_loop.set_pressed_no_signal(current.looping)
		conductor_pause.text = "Resume" if current.active and current.paused else "Pause"
		conductor_status.text = current.selected_path.get_file() + "\n" + current.status
		conductor_choose.tooltip_text = current.selected_path
	else:
		conductor_status.text = "Create or select a cloud to configure its conductor role."
	_refresh_conductor_routes()
	_refresh_conductor_mix(current)
	_update_cloud_visibility_controls(current)
	if staging_dialog != null and staging_dialog.visible:
		_refresh_staging()


func _build_staging_dialog() -> void:
	staging_dialog = AcceptDialog.new()
	staging_dialog.title = "Ensemble arrangement and views"
	staging_dialog.ok_button_text = "Close"
	add_child(staging_dialog)
	var contents := VBoxContainer.new()
	staging_dialog.add_child(contents)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contents.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var help := Label.new()
	help.text = "Arrange assigned instruments around this conductor.\nPreview first; applying fits/recalibrates musician clouds.\nCamera views use the current ensemble and do not start MIDI."
	layout.add_child(help)
	staging_layout = OptionButton.new()
	staging_layout.add_item("Shallow arc")
	staging_layout.add_item("Two rows")
	_row(layout, "Layout").add_child(staging_layout)
	staging_layout.item_selected.connect(func(_index): _save_staging())
	staging_spacing = OptionButton.new()
	staging_spacing.add_item("Instrument-only (tighter; clouds may overlap)")
	staging_spacing.add_item("Cloud-safe (includes clouds and figurines)")
	_row(layout, "Spacing bounds").add_child(staging_spacing)
	staging_spacing.item_selected.connect(func(_index): _save_staging())
	staging_water = OptionButton.new()
	for label in ["Preserve current heights", "At water level, surfaced instruments", "At water level, submerged instruments"]:
		staging_water.add_item(label)
	_row(layout, "Ensemble heights").add_child(staging_water)
	staging_water.item_selected.connect(func(index):
		if index > 0:
			staging_fields.lift.set_value_no_signal(0.0)
		_save_staging()
		_refresh_staging()
	)
	for field in [
		["gap", "Instrument edge gap (m)", 0.0, 100.0],
		["row_gap", "Row edge gap (m)", 1.0, 100.0],
		["conductor_gap", "Conductor clearance (m)", 1.0, 200.0],
		["heading", "Ensemble heading (degrees)", -180.0, 180.0],
		["lift", "Extra elevation (m)", 0.0, 1000.0],
		["camera_clearance", "Camera clearance (m)", 2.0, 40.0],
		["camera_margin", "Camera framing margin (%)", 5.0, 40.0],
	]:
		var input := SpinBox.new()
		input.min_value = field[2]
		input.max_value = field[3]
		input.step = 0.1
		_row(layout, field[1]).add_child(input)
		staging_fields[field[0]] = input
		input.value_changed.connect(func(_value): _save_staging())
	var actions := HBoxContainer.new()
	layout.add_child(actions)
	staging_preview = _button(actions, "Preview arrangement...", _preview_staging)
	staging_undo = _button(actions, "Undo last arrangement", _undo_staging)
	ensemble_view = OptionButton.new()
	for label in Stage.VIEW_LABELS:
		ensemble_view.add_item(label)
	_row(layout, "Ensemble camera view").add_child(ensemble_view)
	view_instrument = OptionButton.new()
	_row(layout, "Close-up instrument").add_child(view_instrument)
	ensemble_view.item_selected.connect(func(_index): view_instrument.disabled = ensemble_view.selected != 5)
	staging_camera = _button(layout, "Place camera at selected view", _place_ensemble_camera)
	staging_status = RichTextLabel.new()
	staging_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	staging_status.custom_minimum_size.y = 84
	contents.add_child(staging_status)
	staging_approval = ConfirmationDialog.new()
	staging_approval.title = "Review ensemble arrangement"
	staging_approval.ok_button_text = "Apply arrangement"
	staging_approval.dialog_hide_on_ok = false
	add_child(staging_approval)
	var review := VBoxContainer.new()
	staging_approval.add_child(review)
	var placement_title := Label.new()
	placement_title.text = "Move conductor / layout anchor (world metres)"
	review.add_child(placement_title)
	var coordinates := HBoxContainer.new()
	review.add_child(coordinates)
	for axis in ["X", "Y", "Z"]:
		var label := Label.new()
		label.text = axis
		coordinates.add_child(label)
		var input := SpinBox.new()
		input.min_value = -1000000.0
		input.max_value = 1000000.0
		input.step = 0.1
		input.custom_minimum_size.x = 110
		input.editable = false
		coordinates.add_child(input)
		staging_anchor_inputs.append(input)
		input.value_changed.connect(func(_value): _move_staging_anchor(Vector3.ZERO))
	var conductor_height := _row(review, "Conductor-only height")
	staging_move_buttons.append(_button(conductor_height, "Y -", func(): _move_staging_anchor(Vector3.DOWN)))
	staging_move_buttons.append(_button(conductor_height, "Y +", func(): _move_staging_anchor(Vector3.UP)))
	var height_row := _row(review, "Ensemble height offset (m)")
	staging_height = SpinBox.new()
	staging_height.min_value = -1000.0
	staging_height.max_value = 1000.0
	staging_height.step = 0.1
	staging_height.tooltip_text = "Shift conductor, instruments and fitted musician clouds together relative to the selected base heights. Positive raises; negative lowers. Ground/obstruction checks still apply."
	height_row.add_child(staging_height)
	staging_height.value_changed.connect(func(_value): _move_staging_anchor(Vector3.ZERO))
	staging_move_buttons.append(_button(height_row, "Y -", func(): _move_staging_height(-1.0)))
	staging_move_buttons.append(_button(height_row, "Y +", func(): _move_staging_height(1.0)))
	var nudges := _row(review, "Nudge step (m)")
	staging_move_step = SpinBox.new()
	staging_move_step.min_value = 0.1
	staging_move_step.max_value = 1000.0
	staging_move_step.step = 0.1
	staging_move_step.value = 5.0
	nudges.add_child(staging_move_step)
	for item in [["X -", Vector3.LEFT], ["X +", Vector3.RIGHT], ["Z -", Vector3.FORWARD], ["Z +", Vector3.BACK]]:
		var direction: Vector3 = item[1]
		staging_move_buttons.append(_button(nudges, item[0], func(): _move_staging_anchor(direction)))
	var heading := _row(review, "Heading / rotation (deg)")
	staging_heading = SpinBox.new()
	staging_heading.min_value = -180.0
	staging_heading.max_value = 180.0
	staging_heading.step = 0.1
	staging_heading.tooltip_text = "Rotate the ensemble layout around the conductor; the conductor faces the ensemble."
	heading.add_child(staging_heading)
	staging_heading.value_changed.connect(func(_value): _move_staging_anchor(Vector3.ZERO))
	staging_move_buttons.append(_button(heading, "Turn -15", func(): _turn_staging_anchor(-15.0)))
	staging_move_buttons.append(_button(heading, "Turn +15", func(): _turn_staging_anchor(15.0)))
	var placement_actions := HBoxContainer.new()
	review.add_child(placement_actions)
	staging_move_buttons.append(_button(placement_actions, "Update markers", func(): _move_staging_anchor(Vector3.ZERO)))
	staging_move_buttons.append(_button(placement_actions, "Reset placement", _reset_staging_anchor))
	var inspection_tabs := TabContainer.new()
	inspection_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	review.add_child(inspection_tabs)
	var inspection := VBoxContainer.new()
	inspection.name = "Views and markers"
	inspection_tabs.add_child(inspection)
	var details := VBoxContainer.new()
	details.name = "Details"
	inspection_tabs.add_child(details)
	staging_summary = RichTextLabel.new()
	staging_summary.custom_minimum_size = Vector2(360, 180)
	staging_summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_child(staging_summary)
	var poses := HBoxContainer.new()
	inspection.add_child(poses)
	_button(poses, "Preview surfaced", func(): _preview_water_mode("surface"))
	_button(poses, "Preview submerged", func(): _preview_water_mode("submerged"))
	var views := HBoxContainer.new()
	inspection.add_child(views)
	_button(views, "Above-water view", func(): _preview_camera(false))
	_button(views, "Below-water view", func(): _preview_camera(true))
	staging_inspect_view = OptionButton.new()
	for label in Stage.QUICK_VIEW_LABELS:
		staging_inspect_view.add_item(label)
	var inspect_row := _row(inspection, "Inspect view")
	inspect_row.add_child(staging_inspect_view)
	_button(inspect_row, "Frame layout", func(): _preview_camera(staging_underwater))
	staging_inspect_view.item_selected.connect(func(_index): _preview_camera(false))
	staging_boxes = CheckBox.new()
	staging_boxes.text = "Instrument/conductor bounds (cyan/pink)"
	inspection.add_child(staging_boxes)
	staging_boxes.toggled.connect(func(_value): _draw_staging_bounds())
	staging_envelopes = CheckBox.new()
	staging_envelopes.text = "Cloud envelopes / spacing circles (amber/green)"
	inspection.add_child(staging_envelopes)
	staging_envelopes.toggled.connect(func(_value): _draw_staging_bounds())
	staging_obstructions = CheckBox.new()
	staging_obstructions.text = "Obstructions (red) / ground markers (orange)"
	staging_obstructions.button_pressed = true
	inspection.add_child(staging_obstructions)
	staging_obstructions.toggled.connect(func(_value): _draw_staging_bounds())
	var hint := Label.new()
	hint.text = "Camera stays fixed; Frame layout refits the view.\nDetails lists conflicts. Cancel restores scene/camera."
	inspection.add_child(hint)
	staging_review_status = RichTextLabel.new()
	staging_review_status.custom_minimum_size.y = 64
	staging_review_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	review.add_child(staging_review_status)
	staging_recommend = staging_approval.add_button("Apply recommendation", false, "recommend")
	staging_approval.custom_action.connect(func(action):
		if action == "recommend" and not staging_busy and staging_pending.has("recommendation") and is_instance_valid(staging_owner):
			if not staging_live.is_empty():
				_commit_staging_placement()
				staging_offset += _staging_anchor_delta()
				_preview_staging(true, staging_pending.recommendation)
				return
			var restore_error := _restore_staging_preview()
			if not restore_error.is_empty():
				_staging_message(restore_error)
				return
			_commit_staging_inputs()
			var settings: Dictionary = staging_owner.staging_settings.duplicate(true)
			settings.merge(staging_pending.recommendation, true)
			var error: String = staging_owner.set_staging(settings)
			if not error.is_empty():
				_staging_message(error)
				return
			_refresh_staging()
			_preview_staging()
	)
	staging_approval.confirmed.connect(_apply_staging)
	staging_approval.canceled.connect(_cancel_staging_preview)
	staging_approval.close_requested.connect(_cancel_staging_preview)


func _open_staging() -> void:
	staging_owner = conductor()
	staging_offset = Vector3.ZERO
	staging_height_offset = 0.0
	staging_initial_heading = staging_owner.staging_settings.heading
	staging_underwater = false
	staging_dialog.title = "Cloud %d ensemble arrangement and views" % [clouds.conductors.find(staging_owner) + 1]
	staging_pending.clear()
	_staging_message("Preview an arrangement or choose a camera view. No MIDI is required.")
	_refresh_staging()
	MenuWindow.open(staging_dialog, Vector2i(740, 640))


func _refresh_staging() -> void:
	if not is_instance_valid(staging_owner) or not clouds.conductors.has(staging_owner):
		return
	staging_layout.select(0 if staging_owner.staging_settings.layout == "arc" else 1)
	staging_spacing.select(0 if staging_owner.staging_settings.spacing == "instruments" else 1)
	staging_water.select(["preserve", "surface", "submerged"].find(staging_owner.staging_settings.water_mode))
	for key in staging_fields:
		staging_fields[key].set_value_no_signal(staging_owner.staging_settings[key])
	var previous: Variant = view_instrument.get_item_metadata(view_instrument.selected) if view_instrument.selected >= 0 else ""
	var selected := Stage.members(app, staging_owner, true)
	var entries: Array = []
	if not selected.has("error"):
		for item in selected.items:
			entries.append([item.instrument.instrument_id, item.instrument.instrument_label])
	if entries != staging_instruments:
		staging_instruments = entries
		view_instrument.clear()
		for choice in entries:
			view_instrument.add_item(choice[1])
			var index := view_instrument.item_count - 1
			view_instrument.set_item_metadata(index, choice[0])
			if choice[0] == previous:
				view_instrument.select(index)
	view_instrument.disabled = ensemble_view.selected != 5
	var blocked := Stage.guard(app, staging_owner)
	var locked := not blocked.is_empty() or staging_busy
	if not blocked.is_empty() and not staging_busy:
		_staging_message("Arrangement unavailable: " + blocked)
	staging_preview.disabled = locked
	staging_undo.disabled = locked or staging_owner.arrangement_undo.is_empty()
	staging_layout.disabled = locked
	staging_spacing.disabled = locked
	staging_water.disabled = locked
	staging_camera.disabled = staging_busy or app.offline_export.active or (app.preview_paused and app.take_capture.active)
	for input in staging_fields.values():
		input.editable = not locked
	staging_fields.lift.editable = not locked and staging_owner.staging_settings.water_mode == "preserve"
	var rows: bool = staging_owner.staging_settings.layout == "rows"
	var gap_used: bool = selected.has("error") or selected.items.size() >= (3 if rows else 2)
	staging_fields.gap.editable = not locked and gap_used
	staging_fields.gap.tooltip_text = "Spaces instruments within each row. With one instrument per row, use Row edge gap." if rows else "Spaces adjacent instruments along the arc; requires at least two instruments."
	staging_fields.row_gap.editable = not locked and rows and (selected.has("error") or selected.items.size() > 1)
	staging_fields.row_gap.tooltip_text = "Separates the front and rear rows; used only with the Two rows layout."


func _commit_staging_inputs() -> void:
	staging_committing = true
	for key in staging_fields:
		var input: SpinBox = staging_fields[key]
		# Unfocused display text may still lag a programmatic value change.
		if input.get_line_edit().has_focus():
			input.apply()
			input.get_line_edit().release_focus()
	staging_committing = false
	_save_staging()


func _save_staging() -> void:
	if staging_committing or not is_instance_valid(staging_owner):
		return
	var settings := {"layout": "arc" if staging_layout.selected == 0 else "rows",
		"spacing": "instruments" if staging_spacing.selected == 0 else "cloud_safe",
		"water_mode": ["preserve", "surface", "submerged"][staging_water.selected]}
	for key in staging_fields:
		settings[key] = staging_fields[key].value
	var error: String = staging_owner.set_staging(settings)
	if not error.is_empty():
		_staging_message(error)
		_refresh_staging()


func _staging_message(message: String) -> void:
	staging_status.text = message
	staging_review_status.text = message
	app.status.text = message


func _preview_staging(keep_review: bool = false, overrides: Dictionary = {}) -> void:
	if staging_busy:
		return
	var previous_plan := staging_pending.duplicate(true)
	var previous_live := staging_live.duplicate(true)
	var current_snapshot := Stage._snapshot(staging_owner, staging_pending.items) if keep_review and not staging_live.is_empty() else {}
	var requested_heading := _staging_requested_heading()
	if keep_review:
		staging_height_offset = _staging_requested_height()
	var restore_error := _restore_staging_preview(not keep_review)
	if not restore_error.is_empty():
		_staging_message(restore_error)
		return
	if not is_instance_valid(staging_owner):
		_staging_message("The conductor was removed.")
		return
	if keep_review:
		var settings: Dictionary = staging_owner.staging_settings.duplicate(true)
		settings.heading = requested_heading
		settings.merge(overrides, true)
		var error: String = staging_owner.set_staging(settings)
		if not error.is_empty():
			_recover_staging_review(previous_plan, previous_live, current_snapshot, error)
			return
		_refresh_staging()
	else:
		_commit_staging_inputs()
	staging_busy = true
	staging_preview.text = "Preparing arrangement..."
	staging_approval.get_ok_button().disabled = true
	staging_recommend.disabled = true
	_sync_staging_placement()
	_refresh_staging()
	_staging_message("Preparing arrangement: measuring models, fitting clouds and checking spacing/clearance...")
	var requested: Node = staging_owner
	if not keep_review:
		await get_tree().process_frame
		await get_tree().process_frame
	if requested != staging_owner or (not keep_review and not staging_dialog.visible):
		staging_pending = {"error": "Arrangement preview cancelled. Preview the selected conductor again."}
	else:
		staging_pending = Stage.prepare(app, staging_owner, staging_owner.staging_settings, staging_offset, staging_height_offset) if is_instance_valid(staging_owner) else {"error": "The conductor was removed."}
	staging_busy = false
	staging_preview.text = "Preview arrangement..."
	staging_recommend.disabled = false
	_refresh_staging()
	if staging_pending.has("error") and staging_pending.get("obstructions", []).is_empty():
		if keep_review:
			_recover_staging_review(previous_plan, previous_live, current_snapshot, staging_pending.error)
			return
		_staging_message(staging_pending.error)
		staging_approval.hide()
		return
	_staging_message("Arrangement prepared. Review the proposed positions before applying.")
	staging_summary.text = staging_pending.summary
	var obstructed: bool = staging_pending.has("error") or not staging_pending.recommendation.is_empty()
	staging_approval.get_ok_button().disabled = obstructed
	staging_recommend.visible = not staging_pending.recommendation.is_empty()
	if staging_pending.has("settings"):
		var camera: Camera3D = app.ocean.get_node("Camera")
		var saved := previous_live.duplicate(true) if keep_review else {"snapshot": staging_pending.snapshot, "camera": camera.global_transform,
			"process": camera.is_processing(), "input": camera.is_processing_input(),
			"mouse": Input.get_mouse_mode(), "panel": app.get_node("Controls/Panel").visible,
			"dialog": dialog.visible}
		saved.applied = not obstructed
		if not obstructed:
			var error := Stage.apply(app, staging_owner, staging_pending, true)
			if not error.is_empty():
				if keep_review:
					_recover_staging_review(previous_plan, previous_live, current_snapshot, error)
					return
				_staging_message(error)
				return
		else:
			clouds.place_cloud(clouds.objects.find(staging_owner.cloud), staging_pending.conductor_pose.origin, staging_pending.conductor_pose.basis)
		staging_live = saved
		app.ensemble_preview_active = true
		camera.set_process(false)
		camera.set_process_input(false)
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		app.get_node("Controls/Panel").hide()
		dialog.hide()
		staging_dialog.hide()
		_draw_staging_bounds()
		if not keep_review:
			_preview_camera(false)
		else:
			_staging_message("Placement updated: %d conflicts. See Details; Apply is available only when clear." % staging_pending.obstructions.size() if obstructed else "Placement clear. Apply keeps this layout; Cancel restores original poses.")
		_sync_staging_placement()
		var heading := "OBSTRUCTED PREVIEW - conductor moved to proposed anchor; instruments unchanged. Numbered markers show conflicts." if obstructed else "TEMPORARY LIVE PREVIEW - Apply to keep; Cancel to restore."
		staging_summary.text = heading + "\n\n" + staging_pending.summary
	if not keep_review or not staging_approval.visible:
		MenuWindow.open(staging_approval, Vector2i(540, 710))
		staging_approval.exclusive = true
		staging_approval.position = Vector2i(20, 40)


func _apply_staging() -> void:
	if not staging_pending.has("settings") or not is_instance_valid(staging_owner):
		_staging_message("Preview an arrangement first.")
		return
	var was_reviewing := not staging_live.is_empty()
	if not staging_live.is_empty():
		_commit_staging_placement()
		if not _staging_anchor_delta().is_zero_approx() or _staging_requested_heading() != staging_pending.settings.heading or _staging_requested_height() != staging_pending.height_offset:
			var requested_offset := staging_offset + _staging_anchor_delta()
			var requested_heading := _staging_requested_heading()
			var requested_height := _staging_requested_height()
			_move_staging_anchor(Vector3.ZERO)
			if staging_offset != requested_offset or staging_pending.settings.heading != requested_heading or staging_height_offset != requested_height:
				return
	if staging_pending.has("error") or not staging_pending.recommendation.is_empty():
		_staging_message("Placement is obstructed. Move/turn the conductor or review the recommendation before applying.")
		return
	var selected_camera: Transform3D = app.ocean.get_node("Camera").global_transform
	var restore_error := _restore_staging_preview()
	if not restore_error.is_empty():
		_staging_message(restore_error)
		return
	if not was_reviewing:
		_commit_staging_inputs()
	var error := Stage.apply(app, staging_owner, staging_pending)
	if error.is_empty():
		app.ocean.get_node("Camera").global_transform = selected_camera
	var message := "Ensemble arranged. You can tweak individual instruments/clouds or undo this arrangement."
	if staging_pending.settings.lift > 0.0:
		message += " Extra elevation was applied once and reset to 0 m."
	_staging_message(message if error.is_empty() else error)
	staging_approval.hide()
	staging_pending.clear()
	staging_offset = Vector3.ZERO
	staging_height_offset = 0.0
	_refresh_staging()


func _restore_staging_preview(show_dialogs: bool = true) -> String:
	if staging_live.is_empty():
		return ""
	var error := Stage._restore(app, staging_live.snapshot)
	if show_dialogs or not error.is_empty():
		var camera: Camera3D = app.ocean.get_node("Camera")
		camera.global_transform = staging_live.camera
		camera.set_process(staging_live.process)
		camera.set_process_input(staging_live.input)
		Input.set_mouse_mode(staging_live.mouse)
		app.get_node("Controls/Panel").visible = staging_live.panel
		if staging_live.dialog:
			dialog.show()
		staging_dialog.show()
	app.ensemble_preview_active = false
	staging_live.clear()
	if is_instance_valid(staging_overlay):
		staging_overlay.queue_free()
	staging_overlay = null
	_sync_staging_placement()
	return error


func _cancel_staging_preview() -> void:
	var error := _restore_staging_preview()
	staging_approval.hide()
	staging_pending.clear()
	staging_offset = Vector3.ZERO
	staging_height_offset = 0.0
	_staging_message("Preview cancelled; original scene and camera restored." if error.is_empty() else error)
	_refresh_staging()


func _preview_water_mode(mode: String) -> void:
	if staging_busy or not is_instance_valid(staging_owner):
		return
	if not staging_live.is_empty():
		_commit_staging_placement()
		staging_offset += _staging_anchor_delta()
		_preview_staging(true, {"water_mode": mode, "lift": 0.0})
		return
	var error := _restore_staging_preview()
	if not error.is_empty():
		_staging_message(error)
		return
	var settings: Dictionary = staging_owner.staging_settings.duplicate(true)
	settings.water_mode = mode
	settings.lift = 0.0
	error = staging_owner.set_staging(settings)
	if not error.is_empty():
		_staging_message(error)
		return
	staging_approval.hide()
	_refresh_staging()
	await _preview_staging()


func _preview_camera(underwater: bool) -> void:
	if staging_live.is_empty():
		_staging_message("Preview an arrangement before inspecting camera views.")
		return
	var planned: Dictionary = {} if staging_live.applied else staging_pending
	var result := Stage.camera_view(app, staging_owner, Stage.QUICK_VIEWS[staging_inspect_view.selected], "", underwater, planned)
	if result.has("error"):
		_staging_message(result.error)
		return
	app.ocean.get_node("Camera").global_transform = result.transform
	staging_underwater = underwater
	var hint := "Apply to keep or Cancel to restore." if staging_live.applied else "Inspect numbered red obstructions; move/turn the conductor to recheck, or Cancel to restore."
	_staging_message("Temporary preview: " + result.label + ". " + hint)


func _draw_staging_bounds() -> void:
	if is_instance_valid(staging_overlay):
		staging_overlay.queue_free()
	staging_overlay = null
	if not staging_live.is_empty():
		staging_overlay = Stage.draw_bounds(app, staging_pending, staging_boxes.button_pressed, staging_envelopes.button_pressed, staging_obstructions.button_pressed)


func _sync_staging_placement() -> void:
	var available: bool = not staging_busy and not staging_live.is_empty()
	for index in staging_anchor_inputs.size():
		var input := staging_anchor_inputs[index]
		input.editable = available
		if available:
			input.set_value_no_signal(staging_pending.conductor_pose.origin[index])
			staging_anchor_display[index] = input.value
	staging_anchor_inputs[1].tooltip_text = "Absolute conductor height in every mode; changing it moves only the conductor. Conductor-only Y buttons use Nudge step. Ensemble height offset moves the entire group."
	staging_heading.editable = available
	staging_height.editable = available
	staging_move_step.editable = available
	if available:
		staging_heading.set_value_no_signal(staging_pending.settings.heading)
		staging_heading_display = staging_heading.value
		staging_height.set_value_no_signal(staging_pending.height_offset)
		staging_height_display = staging_height.value
	for button in staging_move_buttons:
		button.disabled = not available


func _commit_staging_placement() -> void:
	staging_placement_committing = true
	var inputs: Array[SpinBox] = staging_anchor_inputs.duplicate()
	inputs.append(staging_heading)
	inputs.append(staging_move_step)
	inputs.append(staging_height)
	for input in inputs:
		if input.get_line_edit().has_focus():
			input.apply()
			input.get_line_edit().release_focus()
	staging_placement_committing = false


func _staging_anchor_delta() -> Vector3:
	var delta := Vector3.ZERO
	# Unedited rounded display values must not snap precise scene coordinates.
	for index in staging_anchor_inputs.size():
		if staging_anchor_inputs[index].value != staging_anchor_display[index]:
			delta[index] = staging_anchor_inputs[index].value - staging_pending.conductor_pose.origin[index]
	return delta


func _staging_requested_heading() -> float:
	if staging_pending.has("settings") and staging_heading.value == staging_heading_display:
		return staging_pending.settings.heading
	return staging_heading.value


func _staging_requested_height() -> float:
	return staging_height_offset if staging_height.value == staging_height_display else staging_height.value


func _move_staging_height(direction: float) -> void:
	if staging_busy or staging_live.is_empty():
		return
	_commit_staging_placement()
	staging_offset += _staging_anchor_delta()
	staging_height_offset = _staging_requested_height() + direction * staging_move_step.value
	staging_height.set_value_no_signal(staging_height_offset)
	staging_height_display = staging_height.value
	_preview_staging(true)


func _move_staging_anchor(direction: Vector3) -> void:
	if staging_placement_committing or staging_busy or staging_live.is_empty():
		return
	_commit_staging_placement()
	staging_offset += _staging_anchor_delta() + direction * staging_move_step.value
	_preview_staging(true)


func _turn_staging_anchor(degrees: float) -> void:
	if staging_busy or staging_live.is_empty():
		return
	_commit_staging_placement()
	staging_offset += _staging_anchor_delta()
	_preview_staging(true, {"heading": wrapf(_staging_requested_heading() + degrees, -180.0, 180.0)})


func _reset_staging_anchor() -> void:
	if staging_busy or staging_live.is_empty():
		return
	_commit_staging_placement()
	staging_offset = Vector3.ZERO
	staging_height_offset = 0.0
	staging_height.set_value_no_signal(0.0)
	staging_height_display = 0.0
	_preview_staging(true, {"heading": staging_initial_heading})


func _recover_staging_review(plan: Dictionary, live: Dictionary, snapshot: Dictionary, message: String) -> void:
	var restore_error := Stage._restore(app, snapshot)
	staging_pending = plan
	staging_live = live
	staging_offset = plan.offset
	staging_height_offset = plan.height_offset
	var settings_error: String = staging_owner.set_staging(plan.settings)
	if not restore_error.is_empty() or not settings_error.is_empty():
		var cleanup_error := _restore_staging_preview()
		staging_approval.hide()
		_staging_message("%s Preview recovery failed: %s %s %s" % [message, restore_error, settings_error, cleanup_error])
		return
	app.ensemble_preview_active = true
	staging_approval.get_ok_button().disabled = plan.has("error") or not plan.recommendation.is_empty()
	staging_recommend.visible = not plan.recommendation.is_empty()
	staging_recommend.disabled = false
	_draw_staging_bounds()
	_sync_staging_placement()
	_staging_message(message + " Previous preview retained.")


func _move_ensemble(rising: bool) -> void:
	var current: Node = conductor()
	var error := Stage.move_ensemble(app, current, rising)
	if error.is_empty():
		app.status.text = current.status
	_report_conductor(error)


func _undo_staging() -> void:
	var error := Stage.undo(app, staging_owner)
	_staging_message("Previous instrument/cloud poses and launch maps restored." if error.is_empty() else error)
	_refresh_staging()


func _place_ensemble_camera() -> void:
	var instrument_id: String = view_instrument.get_item_metadata(view_instrument.selected) if view_instrument.selected >= 0 else ""
	var result := _choose_ensemble_camera(staging_owner, Stage.VIEWS[ensemble_view.selected], instrument_id)
	if result.has("error"):
		_staging_message(result.error)
		return
	_staging_message("Camera placed: " + result.label + ".")


func _ensemble_camera_guard() -> String:
	if not app.is_node_ready():
		return "Wait for the scene to finish initializing before changing the camera."
	if app.ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview before changing the camera."
	if app.offline_export.active:
		return "Wait for offline export to finish before changing the camera."
	if app.preview_paused and app.take_capture.active:
		return "Resume the preview before changing the camera during capture."
	return ""


func _choose_ensemble_camera(owner: Node, preset: String, instrument_id: String = "") -> Dictionary:
	var error := _ensemble_camera_guard()
	if not error.is_empty():
		return {"error": error}
	var result := Stage.camera_view(app, owner, preset, instrument_id)
	if result.has("error"):
		return result
	var camera: Camera3D = app.ocean.get_node("Camera")
	if conductor_camera_original.is_empty():
		for property in ["global_transform", "projection", "fov", "size", "keep_aspect", "frustum_offset", "h_offset", "v_offset", "near", "far"]:
			conductor_camera_original[property] = camera.get(property)
		conductor_camera_original.mouse = Input.get_mouse_mode()
	app.auto_flight.stop("Flight stopped: selected ensemble camera view.")
	camera.global_transform = result.transform
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	update_controls()
	return result


func _quick_conductor_camera() -> void:
	var current: Node = conductor()
	var result := _choose_ensemble_camera(current, Stage.QUICK_VIEWS[conductor_camera_view.selected])
	if result.has("error"):
		_report_conductor(result.error)
		return
	current._status("Camera placed: " + result.label + ". Restore original view returns to your starting camera.")
	app.status.text = current.status
	update_controls()


func _restore_conductor_camera() -> void:
	var error := _ensemble_camera_guard()
	if not error.is_empty():
		_report_conductor(error)
		return
	if conductor_camera_original.is_empty():
		_report_conductor("Choose an ensemble camera preset first.")
		return
	app.auto_flight.stop("Flight stopped: restoring the original camera view.")
	var camera: Camera3D = app.ocean.get_node("Camera")
	for property in conductor_camera_original:
		if property != "mouse":
			camera.set(property, conductor_camera_original[property])
	Input.set_mouse_mode(conductor_camera_original.mouse)
	conductor_camera_original.clear()
	var current: Node = conductor()
	if current != null:
		current._status("Original camera view restored.")
	app.status.text = "Original camera view restored."
	update_controls()


func apply_settings(data: Array) -> void:
	conductor_camera_original.clear()
	_stop_moving()
	clouds.apply_settings(data)
	selected = 0 if not clouds.objects.is_empty() else -1
	_refresh()


func _start_moving() -> void:
	if selected < 0 or _locked():
		return
	if app.transform_tool != null:
		app.transform_tool.close_tool()
	app.island_object_controls.placing = false
	app.windmill_controls.placing = false
	app.xylophone_controls.placing = false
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
