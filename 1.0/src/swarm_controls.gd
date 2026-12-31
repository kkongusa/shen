extends Button

const Swarm = preload("res://swarm.gd")
const MenuWindow = preload("res://menu_window.gd")
const Stage = preload("res://ensemble_stage.gd")
const ShowCamera = preload("res://show_camera.gd")
const LABELS := {
	"count": "Members", "size": "Member scale", "brightness": "Glow brightness",
	"blink_rate": "Firefly flash rate (/s; 0 = steady)",
	"width": "Maximum word width (m)", "height": "Maximum word height (m)",
	"home_spread": "Home radius (m)", "speed": "Maximum travel speed (m/s)",
	"launch": "Minimum launch time (s)", "formation": "Minimum formation/disperse (s)",
	"hold": "Word hold time (s)", "wander": "Wandering interval (s)",
	"return": "Minimum return time (s)", "loops": "Sky-writing sequence repeats", "seed": "Variation seed",
	"midi_trigger_distance": "Intro cue distance (m)",
}

@onready var app = get_node("../../../../..")
@onready var swarm = app.get_node("Swarm")
var dialog: AcceptDialog
var fields: Dictionary = {}
var vectors: Dictionary = {}
var colors: Array[ColorPickerButton] = []
var actions: Dictionary = {}
var profile: OptionButton
var start_mode: OptionButton
var midi_cloud: OptionButton
var ensemble_conductor: OptionButton
var ensemble_action: OptionButton
var words: TextEdit
var progress: HSlider
var message: Label
var activity: Label
var refreshing := false
var dragging := false
var playlist: TextEdit
var playlist_dialog: FileDialog
var visit_lists: Dictionary = {}
var visit_fields: Dictionary = {}
var departure: Dictionary = {}
var flash_color: ColorPickerButton
var show_actions: Array[Button] = []
var cue_toggle: CheckBox
var cue_rows: VBoxContainer
var cue_values: Array = []
var cue_status: Label
var rise_button: Button
var finale_text: TextEdit
var finale_hold: SpinBox
var quiet_toggle: CheckBox
var quiet_db: SpinBox
var rain_toggle: CheckBox
var rain_style: OptionButton
var rain_colors: Array[ColorPickerButton] = []
var rain_seconds: SpinBox
var finale_flash_seconds: SpinBox
var rain_rate: SpinBox
var debounce_toggle: CheckBox
var hold_title_toggle: CheckBox
var recording: Node
var record_toggle: CheckBox
var record_size: OptionButton
var record_width: SpinBox
var record_height: SpinBox
var record_dimensions: Label
var record_rate: OptionButton
var render_preview: CheckBox
var preview_layer: CanvasLayer
var preview_viewport: SubViewport
var preview_camera: Camera3D
var preview_texture: TextureRect
var preview_frame: PanelContainer
var preview_label: Label
var manual_camera_view := {}
var pre_show_camera_view := {}
var camera_buttons := {}
var render_ignore_impacts: CheckBox
var record_message: Label
var tour_toggle: CheckBox
var tour_fields: Dictionary = {}
var lint_label: Label
var box_toggle: CheckBox
var box_preview: OptionButton
var box_edit: Button
var lower_button: Button
var duration_field: SpinBox
var duration_button: Button
var duration_mixed: Label
var fireworks_enabled: CheckBox
var fireworks_cue: OptionButton
var fireworks_fields: Dictionary = {}
var fireworks_vectors: Dictionary = {}
var fireworks_actions: Dictionary = {}
var fireworks_pair_choice: OptionButton
var fireworks_palette: OptionButton
var fireworks_style: OptionButton
var fireworks_draft_pairs: Array = []
var fireworks_selected := ""


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Swarm show"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(620, 560)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var note := Label.new()
	note.text = "Edit below, then Apply swarm & fireworks. Start runs the show.\nOne phrase per line: A-Z, 0-9, spaces and - . ! ? : ' (use | to split a phrase into lines).\nTiming grows when necessary to respect maximum travel speed."
	layout.add_child(note)
	var row := HFlowContainer.new()
	layout.add_child(row)
	for pair in [
		["apply", "Apply swarm & fireworks"], ["start", "Start"], ["resume", "Resume"],
		["pause", "Hold"], ["disperse", "Disperse"], ["return", "Return home"], ["hide", "Hide"],
	]:
		var button := Button.new()
		button.text = pair[1]
		row.add_child(button)
		actions[pair[0]] = button
		button.pressed.connect(func(): _action(pair[0]))
	var camera_row := HFlowContainer.new()
	layout.add_child(camera_row)
	for pair in [["save", "Save camera view"], ["restore", "Restore saved view"], ["pre_show", "Restore pre-show view"]]:
		var button := Button.new()
		button.text = pair[1]
		camera_row.add_child(button)
		camera_buttons[pair[0]] = button
		button.pressed.connect(func(): _camera_action(pair[0]))
	_build_recording(layout)
	activity = Label.new()
	layout.add_child(activity)
	progress = HSlider.new()
	progress.max_value = 100.0
	progress.step = 0.1
	_row(layout, "Sky-writing preview (%)").add_child(progress)
	progress.custom_minimum_size.x = 280
	progress.value_changed.connect(func(value):
		if not refreshing:
			_report(swarm.preview(swarm.preview_span() * value / 100.0))
	)
	progress.drag_started.connect(func(): dragging = true)
	progress.drag_ended.connect(func(_changed): dragging = false)
	profile = OptionButton.new()
	for item in Swarm.Profiles.PROFILES.values():
		profile.add_item(item.name)
	_row(layout, "Member profile").add_child(profile)
	start_mode = OptionButton.new()
	start_mode.add_item("Leave home")
	start_mode.add_item("Already airborne")
	_row(layout, "Starting arrangement").add_child(start_mode)
	start_mode.get_parent().hide()
	midi_cloud = OptionButton.new()
	midi_cloud.custom_minimum_size.x = 280
	_row(layout, "Cloud MIDI on arrival").add_child(midi_cloud)
	midi_cloud.get_parent().hide()
	ensemble_conductor = OptionButton.new()
	ensemble_conductor.custom_minimum_size.x = 280
	_row(layout, "Rain Canopy conductor").add_child(ensemble_conductor)
	ensemble_action = OptionButton.new()
	for label in Swarm.ENSEMBLE_ACTIONS.values():
		ensemble_action.add_item(label)
	_row(layout, "Ensemble action").add_child(ensemble_action)
	ensemble_action.get_parent().hide()
	midi_cloud.item_selected.connect(func(index):
		if index > 0:
			ensemble_conductor.select(0)
	)
	ensemble_conductor.item_selected.connect(func(index):
		if index > 0:
			midi_cloud.select(0)
		_sync_visit_lists()
		_load_duration()
	)
	_build_ensemble_motion(layout)
	_show_configuration(layout)
	words = TextEdit.new()
	words.custom_minimum_size = Vector2(550, 95)
	layout.add_child(words)
	_build_cues(layout)
	_build_finale(layout)
	_build_fireworks(layout)
	_build_word_box(layout)
	row = HFlowContainer.new()
	layout.add_child(row)
	for pair in [["ahead", "Put show ahead"], ["face", "Face camera now"], ["home", "Home at camera"]]:
		var button := Button.new()
		button.text = pair[1]
		row.add_child(button)
		actions[pair[0]] = button
		button.pressed.connect(func(): _place(pair[0]))
	for key in ["center", "home", "bounds", "rotation"]:
		var line := _row(layout, {"center": "Word center X/Y/Z (m)", "home": "Home X/Y/Z (m)", "bounds": "Cloud width/height/depth (m)", "rotation": "Word pitch/yaw/roll (deg)"}[key])
		var numbers: Array[SpinBox] = []
		for axis in 3:
			var number := SpinBox.new()
			number.min_value = 1.0 if key == "bounds" else (-180.0 if key == "rotation" else -100000.0)
			number.max_value = 500.0 if key == "bounds" else (180.0 if key == "rotation" else 100000.0)
			number.step = 0.1
			number.custom_minimum_size.x = 95
			line.add_child(number)
			numbers.append(number)
		vectors[key] = numbers
	for key in LABELS:
		var number := SpinBox.new()
		number.min_value = Swarm.RANGES[key][0]
		if key == "loops":
			number.min_value = 1.0
		number.max_value = Swarm.RANGES[key][1]
		number.step = 1.0 if key in ["count", "loops", "seed"] else 0.05
		number.custom_minimum_size.x = 150
		if key == "blink_rate":
			number.tooltip_text = "Average flash rate with randomized individual timing and soft fades. Default 0.35 is about one flash every 3 seconds. Drones stay steady."
		_row(layout, LABELS[key]).add_child(number)
		fields[key] = number
	for key in ["count", "width", "height"]:
		fields[key].value_changed.connect(func(_value): _lint())
	for title in ["Primary glow color", "Secondary glow color"]:
		var picker := ColorPickerButton.new()
		picker.edit_alpha = false
		picker.custom_minimum_size = Vector2(150, 28)
		_row(layout, title).add_child(picker)
		colors.append(picker)
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 580
	layout.add_child(message)
	pressed.connect(func(): _load(); MenuWindow.open(dialog))
	app.get_node("Clouds").changed.connect(func():
		if dialog.visible:
			_cloud_choices(midi_cloud, _selected_cloud(midi_cloud))
			_cloud_choices(ensemble_conductor, _selected_cloud(ensemble_conductor), true)
	)
	app.swarm_midi_cue_status.connect(func(text): message.text = text)


func _build_recording(layout: VBoxContainer) -> void:
	recording = preload("res://swarm_recording.gd").new()
	add_child(recording)
	recording.setup(swarm)
	var row := HBoxContainer.new()
	record_toggle = CheckBox.new()
	record_toggle.tooltip_text = "Start plays the show with manual camera steering or the optional instrument tour, then renders an MP4 in %s.\nKeep the app open until rendering finishes." % recording.output_folder()
	row.add_child(record_toggle)
	record_size = OptionButton.new()
	record_size.add_item("Match window")
	record_size.set_item_metadata(0, "window")
	record_size.add_item("Custom")
	record_size.set_item_metadata(1, "custom")
	for size in [Vector2i(1080, 1920), Vector2i(1080, 1350), Vector2i(1080, 1080)] + app.EXPORT_SIZES:
		record_size.add_item("%d × %d" % [size.x, size.y])
		record_size.set_item_metadata(record_size.item_count - 1, "%dx%d" % [size.x, size.y])
	row.add_child(record_size)
	record_rate = OptionButton.new()
	for fps in Swarm.Show.RECORD_RATES:
		record_rate.add_item("%d fps" % fps)
	row.add_child(record_rate)
	_row(layout, "Record and render on Start").add_child(row)
	record_toggle.toggled.connect(func(value): _save_recording("record_show", value))
	record_size.item_selected.connect(func(index): _select_record_size(index))
	record_rate.item_selected.connect(func(index): _save_recording("record_fps", float(Swarm.Show.RECORD_RATES[index])))
	var dimensions_row := _row(layout, "Custom render width / height (px)")
	for axis in 2:
		var number := SpinBox.new()
		number.min_value = 2
		number.max_value = 7680
		number.step = 2
		number.custom_minimum_size.x = 120
		dimensions_row.add_child(number)
		if axis == 0:
			record_width = number
		else:
			record_height = number
		number.value_changed.connect(func(_value): _change_record_dimensions())
	record_dimensions = Label.new()
	record_dimensions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(record_dimensions)
	render_preview = CheckBox.new()
	render_preview.text = "Show render framing preview"
	render_preview.tooltip_text = "Show a live, independent view using the selected output aspect ratio. This preview is not included in the video."
	layout.add_child(render_preview)
	render_preview.toggled.connect(_toggle_render_preview)
	render_ignore_impacts = CheckBox.new()
	render_ignore_impacts.text = "Continue offline rendering despite missed / incorrect notes"
	render_ignore_impacts.tooltip_text = "Keep rendering when notes expire or hit the wrong instrument. Errors remain in the final warnings. Does not affect live shows or bypass file, encoder, or other fatal failures. Applies immediately to the next export, without Apply."
	layout.add_child(render_ignore_impacts)
	render_ignore_impacts.toggled.connect(func(value): _save_recording("render_ignore_impact_errors", value))
	tour_toggle = CheckBox.new()
	tour_toggle.text = "Tour instruments during the playlist"
	tour_toggle.tooltip_text = "Hold the starting view while instruments rise, then fly between them. After the final song the camera returns to its starting view. Apply swarm & fireworks to use these settings."
	layout.add_child(tour_toggle)
	for item in [
		["tour_speed", "Camera tour maximum speed (m/s)", 1.0, 60.0],
		["tour_standoff", "Camera tour instrument distance (m)", 3.0, 100.0],
		["tour_clearance", "Camera tour obstacle clearance (m)", 1.0, 40.0],
	]:
		var number := SpinBox.new()
		number.min_value = item[2]
		number.max_value = item[3]
		number.step = 0.5
		number.custom_minimum_size.x = 150
		_row(layout, item[1]).add_child(number)
		tour_fields[item[0]] = number
	tour_toggle.toggled.connect(func(_value): _refresh())
	record_message = Label.new()
	record_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	record_message.custom_minimum_size.x = 580
	layout.add_child(record_message)
	recording.status_changed.connect(func(text): record_message.text = text)


# Saved immediately: Start uses these without applying the show configuration.
func _save_recording(key: String, value: Variant) -> void:
	var show: Dictionary = swarm.state.show.duplicate(true)
	show[key] = value
	swarm.state.show = show
	_refresh()


func _select_record_size(index: int) -> void:
	var selection: String = record_size.get_item_metadata(index)
	if selection not in ["window", "custom"]:
		var dimensions := selection.split("x")
		record_width.set_value_no_signal(int(dimensions[0]))
		record_height.set_value_no_signal(int(dimensions[1]))
	var show: Dictionary = swarm.state.show.duplicate(true)
	show.record_size_mode = "window" if selection == "window" else "custom"
	show.record_width = record_width.value
	show.record_output_height = record_height.value
	swarm.state.show = show
	_refresh()


func _change_record_dimensions() -> void:
	if refreshing:
		return
	record_size.select(1)
	_select_record_size(1)


func _record_size() -> Vector2i:
	if record_size.get_selected_metadata() == "window":
		var size: Vector2i = app.ocean.get_node("Camera").get_viewport().size
		return Vector2i(size.x - size.x % 2, size.y - size.y % 2)
	return Vector2i(int(record_width.value), int(record_height.value))


func _toggle_render_preview(enabled: bool) -> void:
	if enabled and preview_layer == null:
		var source: Camera3D = app.ocean.get_node("Camera")
		preview_viewport = SubViewport.new()
		preview_viewport.world_3d = source.get_viewport().world_3d
		preview_viewport.audio_listener_enable_3d = false
		preview_viewport.msaa_3d = get_tree().root.msaa_3d
		preview_viewport.screen_space_aa = get_tree().root.screen_space_aa
		preview_viewport.use_taa = get_tree().root.use_taa
		preview_viewport.use_debanding = get_tree().root.use_debanding
		add_child(preview_viewport)
		preview_camera = Camera3D.new()
		preview_viewport.add_child(preview_camera)
		preview_camera.current = true
		preview_layer = CanvasLayer.new()
		preview_layer.layer = 15
		add_child(preview_layer)
		preview_frame = PanelContainer.new()
		preview_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		preview_layer.add_child(preview_frame)
		var contents := VBoxContainer.new()
		contents.mouse_filter = Control.MOUSE_FILTER_IGNORE
		preview_frame.add_child(contents)
		preview_label = Label.new()
		preview_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		contents.add_child(preview_label)
		preview_texture = TextureRect.new()
		preview_texture.texture = preview_viewport.get_texture()
		preview_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview_texture.stretch_mode = TextureRect.STRETCH_SCALE
		preview_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		contents.add_child(preview_texture)
	if preview_layer != null:
		preview_layer.visible = enabled
		preview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED
	if enabled:
		_update_render_preview()


func _update_render_preview() -> void:
	var output: Vector2i = recording.movie_size if recording.busy() else _record_size()
	if output.x < 2 or output.y < 2:
		_preview_error("Preview unavailable: window too small")
		return
	var scale := minf(280.0 / output.x, 340.0 / output.y)
	var preview_size := Vector2i(roundi(output.x * scale), roundi(output.y * scale))
	if preview_size.x < 2 or preview_size.y < 2:
		_preview_error("Preview unavailable for this aspect ratio")
		return
	preview_layer.show()
	preview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	preview_texture.show()
	if preview_viewport.size != preview_size:
		preview_viewport.size = preview_size
		preview_texture.custom_minimum_size = Vector2(preview_size)
		preview_frame.size = Vector2.ZERO
	preview_label.text = "Render preview"
	preview_frame.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	preview_frame.offset_left = -float(preview_size.x) - 24.0
	preview_frame.offset_right = -12.0
	preview_frame.offset_top = 12.0
	preview_frame.offset_bottom = float(preview_size.y) + 52.0
	ShowCamera.copy_view(app.ocean.get_node("Camera"), preview_camera)


func _preview_error(text: String) -> void:
	preview_layer.show()
	preview_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	preview_texture.hide()
	preview_label.text = text
	preview_frame.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	preview_frame.offset_left = -300.0
	preview_frame.offset_right = -12.0
	preview_frame.offset_top = 12.0
	preview_frame.offset_bottom = 48.0


func _start_show() -> String:
	record_width.apply()
	record_height.apply()
	var camera: Camera3D = app.ocean.get_node("Camera")
	var before := {"transform": camera.global_transform, "fov": camera.fov}
	var error: String
	if not record_toggle.button_pressed:
		error = swarm.show_controller.start()
	else:
		error = recording.start(_record_size(), Swarm.Show.RECORD_RATES[record_rate.selected])
	if error.is_empty():
		pre_show_camera_view = before
	return error


func _camera_action(action: String) -> void:
	if _camera_view_locked():
		_report("Stop the show, live recording and automatic flight before saving or restoring the camera.")
		return
	var camera: Camera3D = app.ocean.get_node("Camera")
	if action == "save":
		manual_camera_view = {"transform": camera.global_transform, "fov": camera.fov}
		_report("")
		message.text = "Camera view saved."
		return
	var view: Dictionary = manual_camera_view if action == "restore" else pre_show_camera_view
	if view.is_empty():
		_report("No camera view has been saved yet.")
		return
	camera.global_transform = view.transform
	camera.fov = view.fov
	_report("")
	message.text = "Camera view restored."


func _camera_view_locked() -> bool:
	return app.preview_paused or swarm.replaying or app.ensemble_preview_active \
		or (app.offline_export.active and recording.stage != "render") \
		or swarm.show_controller.active or recording.stage in ["show", "tail"] \
		or app.auto_flight.active or app.take_capture.active or app.recorder.state != app.recorder.State.IDLE


func _conductor() -> Node:
	var clouds = app.get_node("Clouds")
	var index: int = clouds.find_cloud_index(_selected_cloud(ensemble_conductor))
	return clouds.conductors[index] if index >= 0 else null


func _build_ensemble_motion(layout: VBoxContainer) -> void:
	var row := HFlowContainer.new()
	layout.add_child(row)
	rise_button = Button.new()
	rise_button.text = "Rise ensemble"
	row.add_child(rise_button)
	rise_button.pressed.connect(func(): _move_ensemble(true))
	lower_button = Button.new()
	lower_button.text = "Lower ensemble"
	row.add_child(lower_button)
	lower_button.pressed.connect(func(): _move_ensemble(false))
	var line := _row(layout, "Ensemble rise / lower (s)")
	duration_mixed = Label.new()
	line.add_child(duration_mixed)
	duration_field = SpinBox.new()
	var limits: Array = app.get_node("Instruments").Emergence.RANGES.duration
	duration_field.min_value = limits[0]
	duration_field.max_value = limits[1]
	duration_field.step = 0.1
	duration_field.custom_minimum_size.x = 150
	line.add_child(duration_field)
	duration_button = Button.new()
	duration_button.text = "Set all instrument times"
	duration_button.tooltip_text = "Changes the rise/lower time for the conductor's instruments, not the swarm or fireworks settings."
	line.add_child(duration_button)
	duration_button.pressed.connect(func():
		duration_field.apply()
		var error := Stage.set_duration(app, _conductor(), duration_field.value)
		_report(error)
		if error.is_empty():
			_load_duration()
	)


func _move_ensemble(rising: bool) -> void:
	var current := _conductor()
	var error := ""
	if current != null and current.ensemble_cue_pending:
		error = "An ensemble cue is already in progress."
	else:
		error = Stage.move_ensemble(app, current, rising)
	_report(error)
	if error.is_empty():
		message.text = current.status


func _load_duration() -> void:
	duration_mixed.text = ""
	var selected := Stage.members(app, _conductor(), true)
	if selected.has("error") or selected.items.is_empty():
		return
	var seconds: float = selected.items[0].instrument.emergence.duration
	duration_field.set_value_no_signal(seconds)
	for item in selected.items:
		if not is_equal_approx(item.instrument.emergence.duration, seconds):
			duration_mixed.text = "Mixed"


func _build_cues(layout: VBoxContainer) -> void:
	cue_toggle = CheckBox.new()
	cue_toggle.text = "Show words on musical cues"
	cue_toggle.tooltip_text = "Each phrase appears once, fully formed, at its cue. Repeats and the wandering interval are not used."
	layout.add_child(cue_toggle)
	cue_rows = VBoxContainer.new()
	layout.add_child(cue_rows)
	cue_status = Label.new()
	cue_status.text = "Cue = playlist song (2 or later) + seconds into it. 0 s is the start of the song."
	cue_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cue_status.custom_minimum_size.x = 580
	layout.add_child(cue_status)
	hold_title_toggle = CheckBox.new()
	hold_title_toggle.text = "Hold each title until its song ends"
	hold_title_toggle.tooltip_text = "A later cue or the closing message still replaces it. Word hold time is the shortest it stays."
	layout.add_child(hold_title_toggle)
	cue_toggle.toggled.connect(func(_value): _sync_cue_rows())
	words.text_changed.connect(_sync_cue_rows)


func _build_finale(layout: VBoxContainer) -> void:
	var note := Label.new()
	note.text = "Closing message after the last song (optional). Use | to split it into lines, as in phrases."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 580
	layout.add_child(note)
	finale_text = TextEdit.new()
	finale_text.placeholder_text = "Happy New|Year!"
	finale_text.custom_minimum_size = Vector2(550, 76)
	layout.add_child(finale_text)
	finale_hold = SpinBox.new()
	finale_hold.min_value = 0.25
	finale_hold.max_value = 120.0
	finale_hold.step = 0.25
	finale_hold.custom_minimum_size.x = 150
	_row(layout, "Closing message hold (s)").add_child(finale_hold)
	lint_label = Label.new()
	lint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lint_label.custom_minimum_size.x = 580
	layout.add_child(lint_label)
	finale_text.text_changed.connect(_lint)
	words.text_changed.connect(_lint)


func _build_fireworks(layout: VBoxContainer) -> void:
	var fireworks = app.get_node("Fireworks")
	var title := Label.new()
	title.text = "Fireworks finale"
	layout.add_child(title)
	fireworks_enabled = CheckBox.new()
	fireworks_enabled.text = "Enable rafts, cannons and fireworks"
	layout.add_child(fireworks_enabled)
	fireworks_cue = OptionButton.new()
	for cue in fireworks.CUES:
		fireworks_cue.add_item(fireworks.CUES[cue])
		fireworks_cue.set_item_metadata(fireworks_cue.item_count - 1, cue)
	_row(layout, "Fire on milestone").add_child(fireworks_cue)
	var note := Label.new()
	note.text = "Use Spread rafts ahead to stage a layout for the current camera, then Apply swarm & fireworks. This applies all staged swarm and fireworks settings. Move / rotate and Place cannon require an applied pair. Cannon coordinates are relative to its raft; rafts stay at still-water level."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 580
	layout.add_child(note)
	fireworks_pair_choice = OptionButton.new()
	_row(layout, "Selected raft / cannon").add_child(fireworks_pair_choice)
	fireworks_pair_choice.item_selected.connect(_fireworks_select_pair)
	var row := HFlowContainer.new()
	layout.add_child(row)
	for pair in [["add", "Add pair"], ["duplicate", "Duplicate pair"], ["remove", "Remove pair"],
			["layout", "Spread rafts ahead"], ["ahead", "Put selected raft ahead"],
			["place", "Place cannon at raft center"], ["frame", "Check camera framing"],
			["raft", "Move / rotate raft..."], ["cannon", "Move / rotate cannon..."],
			["test", "Test fire"], ["stop", "Stop test"]]:
		var button := Button.new()
		button.text = pair[1]
		row.add_child(button)
		fireworks_actions[pair[0]] = button
		button.pressed.connect(func(): _fireworks_action(pair[0]))
	for key in ["raft_position", "raft_rotation", "cannon_position", "cannon_rotation"]:
		var label: String = {
			"raft_position": "Raft position X / Y / Z (m)",
			"raft_rotation": "Raft pitch / yaw / roll (deg)",
			"cannon_position": "Cannon offset from raft X / Y / Z (m)",
			"cannon_rotation": "Cannon relative pitch / yaw / roll (deg)",
		}[key]
		var line := _row(layout, label)
		var values: Array[SpinBox] = []
		for axis in 3:
			var number := SpinBox.new()
			number.min_value = -100000.0
			number.max_value = 100000.0
			number.step = 0.01
			number.custom_minimum_size.x = 95
			line.add_child(number)
			values.append(number)
		fireworks_vectors[key] = values
	var labels := {
		"delay": "Delay after milestone (s)", "firing_duration": "Firing window (s)",
		"volley_size": "Simultaneous shells across all rafts",
		"frequency": "Average volleys per second", "jitter": "Interval randomness (0–1)",
		"height": "Average burst height (m)", "height_variation": "Height randomness (0–1)",
		"spread": "Horizontal burst spread (m)", "radius": "Average burst radius (m)",
		"radius_variation": "Burst-size randomness (0–1)", "flight": "Rise time (s)",
		"seed": "Fireworks random seed", "volume": "Fireworks master volume",
		"whistle_volume": "Whistle level (relative)", "explosion_volume": "Explosion level (relative)",
		"explosion_depth": "Explosion bass / depth (0–1)", "explosion_tail": "Explosion rumble length (s)",
		"whistle_pitch": "Launch whistle pitch (semitones)",
	}
	for key in labels:
		var number := SpinBox.new()
		number.min_value = fireworks.RANGES[key][0]
		number.max_value = fireworks.RANGES[key][1]
		number.step = 1.0 if key in ["volley_size", "seed"] else (0.1 if key == "whistle_pitch" else 0.01)
		if key == "whistle_pitch":
			number.tooltip_text = "Lower values deepen the whistle; higher values raise it. Zero keeps the original pitch."
		elif key in ["whistle_volume", "explosion_volume"]:
			number.tooltip_text = "Relative to the master volume: 0 mutes, 1 is normal, and 2 doubles this level."
		elif key == "firing_duration":
			number.tooltip_text = "Cannons launch during this window. The show waits for the last embers and sounds afterward."
		elif key == "jitter":
			number.tooltip_text = "Each interval is randomly chosen above or below the average by this fraction; 0 is steady."
		number.custom_minimum_size.x = 150
		_row(layout, labels[key]).add_child(number)
		fireworks_fields[key] = number
	fireworks_palette = OptionButton.new()
	for key in fireworks.PALETTES:
		fireworks_palette.add_item(fireworks.PALETTES[key])
		fireworks_palette.set_item_metadata(fireworks_palette.item_count - 1, key)
	_row(layout, "Show color palette").add_child(fireworks_palette)
	fireworks_style = OptionButton.new()
	for key in fireworks.STYLES:
		fireworks_style.add_item(fireworks.STYLES[key])
		fireworks_style.set_item_metadata(fireworks_style.item_count - 1, key)
	_row(layout, "Show burst shapes").add_child(fireworks_style)
	var apply_button := Button.new()
	apply_button.text = "Apply swarm & fireworks"
	layout.add_child(apply_button)
	fireworks_actions["apply"] = apply_button
	apply_button.pressed.connect(func(): _action("apply"))
	fireworks.placement_changed.connect(_load_fireworks_placement)


func _fireworks_save_pair() -> void:
	var record: Dictionary = app.get_node("Fireworks")._find_pair(fireworks_draft_pairs, fireworks_selected)
	if record.is_empty():
		return
	for key in fireworks_vectors:
		record[key] = [fireworks_vectors[key][0].value, fireworks_vectors[key][1].value, fireworks_vectors[key][2].value]


func _fireworks_show_pair() -> void:
	var record: Dictionary = app.get_node("Fireworks")._find_pair(fireworks_draft_pairs, fireworks_selected)
	if record.is_empty():
		return
	for key in fireworks_vectors:
		for axis in 3:
			fireworks_vectors[key][axis].set_value_no_signal(record[key][axis])


func _fireworks_pair_choices(id: String) -> void:
	fireworks_pair_choice.clear()
	for record in fireworks_draft_pairs:
		fireworks_pair_choice.add_item("Raft / cannon " + record.id)
		fireworks_pair_choice.set_item_metadata(fireworks_pair_choice.item_count - 1, record.id)
		if record.id == id:
			fireworks_pair_choice.select(fireworks_pair_choice.item_count - 1)
	fireworks_selected = str(fireworks_pair_choice.get_selected_metadata())
	_fireworks_show_pair()


func _fireworks_select_pair(index: int) -> void:
	_fireworks_save_pair()
	fireworks_selected = str(fireworks_pair_choice.get_item_metadata(index))
	_fireworks_show_pair()


func _load_fireworks_placement(kind: String = "", id: String = "") -> void:
	if id.is_empty():
		id = fireworks_selected
	var config: Dictionary = swarm.state.show.get("fireworks", app.get_node("Fireworks").DEFAULTS)
	var applied: Dictionary = app.get_node("Fireworks")._find_pair(app.get_node("Fireworks").pair_records(config), id)
	var draft: Dictionary = app.get_node("Fireworks")._find_pair(fireworks_draft_pairs, id)
	if applied.is_empty() or draft.is_empty():
		return
	for key in fireworks_vectors:
		if not kind.is_empty() and not key.begins_with(kind + "_"):
			continue
		draft[key] = applied[key].duplicate()
		if id == fireworks_selected:
			for axis in 3:
				fireworks_vectors[key][axis].set_value_no_signal(applied[key][axis])


func _fireworks_config() -> Dictionary:
	var config: Dictionary = app.get_node("Fireworks").upgraded(swarm.state.show.get("fireworks", app.get_node("Fireworks").DEFAULTS))
	config.enabled = fireworks_enabled.button_pressed
	config.cue = fireworks_cue.get_selected_metadata()
	for key in fireworks_fields:
		config[key] = fireworks_fields[key].value
	_fireworks_save_pair()
	config.pairs = fireworks_draft_pairs.duplicate(true)
	config.palette = fireworks_palette.get_selected_metadata()
	config.style = fireworks_style.get_selected_metadata()
	return config


func _fireworks_action(action: String) -> void:
	var fireworks = app.get_node("Fireworks")
	if _locked() or swarm.show_controller.active:
		_report("Stop the show and resume preview before editing or testing fireworks.")
		return
	if action in ["add", "duplicate", "remove"]:
		_fireworks_save_pair()
		if action == "remove":
			if fireworks_draft_pairs.size() == 1:
				_report("Keep at least one raft/cannon pair.")
				return
			fireworks_draft_pairs.erase(fireworks._find_pair(fireworks_draft_pairs, fireworks_selected))
			_fireworks_pair_choices(fireworks_draft_pairs[0].id)
		else:
			if fireworks_draft_pairs.size() >= fireworks.MAX_PAIRS:
				_report("At most %d raft/cannon pairs are supported." % fireworks.MAX_PAIRS)
				return
			var number := 1
			while not fireworks._find_pair(fireworks_draft_pairs, "pair-%d" % number).is_empty():
				number += 1
			var record: Dictionary = fireworks._find_pair(fireworks_draft_pairs, fireworks_selected).duplicate(true)
			record.id = "pair-%d" % number
			record.raft_position[0] += 20.0
			if action == "add":
				fireworks.place_cannon(record)
				record.raft_rotation = [0.0, 0.0, 0.0]
			fireworks_draft_pairs.append(record)
			_fireworks_pair_choices(record.id)
		message.text = "Pair changes staged; select Apply swarm & fireworks."
	elif action in ["ahead", "layout"]:
		_fireworks_save_pair()
		var camera: Camera3D = app.ocean.get_node("Camera")
		var direction := -camera.global_basis.z
		direction.y = 0.0
		if direction.length_squared() < 0.000001:
			_report("Aim the camera toward the horizon before placing the raft.")
			return
		var point := camera.global_position + direction.normalized() * 180.0
		point.y = app.ocean.get_node("Water").global_position.y
		if action == "ahead":
			fireworks._find_pair(fireworks_draft_pairs, fireworks_selected).raft_position = [point.x, point.y, point.z]
		else:
			var viewport_size := camera.get_viewport().get_visible_rect().size
			var aspect := viewport_size.x / maxf(1.0, viewport_size.y)
			var half_width := camera.size * 0.5 if camera.projection == Camera3D.PROJECTION_ORTHOGONAL else 180.0 * tan(deg_to_rad(camera.fov) * 0.5)
			if camera.keep_aspect == Camera3D.KEEP_HEIGHT:
				half_width *= aspect
			var right := Vector3(-direction.z, 0.0, direction.x).normalized()
			for index in fireworks_draft_pairs.size():
				var offset := 0.0 if fireworks_draft_pairs.size() == 1 else (float(index) / float(fireworks_draft_pairs.size() - 1) * 2.0 - 1.0) * half_width * 0.65
				var location := point + right * offset
				fireworks_draft_pairs[index].raft_position = [location.x, location.y, location.z]
		_fireworks_show_pair()
		message.text = "Raft placement staged; select Apply swarm & fireworks."
	elif action == "place":
		var error: String = fireworks.center_cannon(fireworks_selected)
		_report(error)
		if error.is_empty():
			message.text = "Cannon centered on the raft."
	elif action in ["raft", "cannon"]:
		app.transform_tool.open_object("fireworks_" + action, fireworks_selected)
	elif action == "frame":
		var config := _fireworks_config()
		var error: String = fireworks.validate(config)
		if not error.is_empty():
			_report(error)
			return
		config.volume = 0.0
		fireworks.start(config, true)
		var camera: Camera3D = app.ocean.get_node("Camera")
		var viewport := camera.get_viewport().get_visible_rect()
		var centers := 0
		var fully_visible := 0
		for shot in fireworks.shots:
			if camera.is_position_behind(shot.target):
				continue
			var center := camera.unproject_position(shot.target)
			if viewport.has_point(center):
				centers += 1
			var right := camera.unproject_position(shot.target + camera.global_basis.x * float(shot.radius))
			var up := camera.unproject_position(shot.target + camera.global_basis.y * float(shot.radius))
			var extent := Vector2(absf(right.x - center.x), absf(up.y - center.y))
			if viewport.has_point(center - extent) and viewport.has_point(center + extent):
				fully_visible += 1
		var total: int = fireworks.shots.size()
		fireworks.stop()
		message.text = "Camera preview: %d/%d burst centers and approximately %d/%d full bursts fit. Camera movement and falling sparks may change framing." % [centers, total, fully_visible, total]
	elif action == "test":
		var config: Dictionary = swarm.state.show.get("fireworks", fireworks.DEFAULTS)
		if not config.enabled:
			_report("Enable fireworks and apply the configuration before test firing.")
			return
		fireworks.start(config, true)
		message.text = "Test firing the applied fireworks configuration."
	elif action == "stop":
		fireworks.stop()
		message.text = "Fireworks test stopped."


func _build_word_box(layout: VBoxContainer) -> void:
	var row := HFlowContainer.new()
	layout.add_child(row)
	box_toggle = CheckBox.new()
	box_toggle.text = "Show word box"
	row.add_child(box_toggle)
	var label := Label.new()
	label.text = "Preview"
	row.add_child(label)
	box_preview = OptionButton.new()
	box_preview.custom_minimum_size.x = 160
	row.add_child(box_preview)
	box_edit = Button.new()
	box_edit.text = "Move / rotate / resize..."
	row.add_child(box_edit)
	box_toggle.toggled.connect(func(value):
		app.word_box.shown = value
		app.word_box.sync()
	)
	box_preview.item_selected.connect(func(index):
		# The first entry turns the lettering preview off.
		app.word_box.preview = index - 1
		app.word_box.sync()
	)
	box_edit.pressed.connect(func():
		box_toggle.button_pressed = true
		app.word_box.sync()
		app.transform_tool.open_object("word_box", "word_box")
	)
	swarm.changed.connect(_sync_box_choices)
	swarm.word_box_changed.connect(func():
		# Keep other staged edits in the panel untouched.
		for key in ["center", "rotation"]:
			for axis in 3:
				vectors[key][axis].set_value_no_signal(swarm.state[key][axis])
		for key in ["width", "height"]:
			fields[key].set_value_no_signal(swarm.state[key])
		_lint()
	)


func _sync_box_choices() -> void:
	if app.word_box == null:
		return
	var labels := ["(none)"]
	var closing: bool = not str(swarm.state.show.get("finale", "")).is_empty()
	var available: Array = app.word_box.texts()
	for index in available.size():
		labels.append("Closing message" if closing and index == available.size() - 1 else str(available[index]))
	var current := []
	for index in box_preview.item_count:
		current.append(box_preview.get_item_text(index))
	if current != labels:
		box_preview.clear()
		for label in labels:
			box_preview.add_item(label)
	app.word_box.preview = clampi(app.word_box.preview, -1, available.size() - 1)
	box_preview.select(app.word_box.preview + 1)


func _closing() -> String:
	return "|".join(Swarm.Lettering.lines(finale_text.text.to_upper()))


func _lint() -> void:
	if lint_label == null or not fields.has("height"):
		return
	var warnings := PackedStringArray()
	var notes := PackedStringArray()
	var phrases := _phrases()
	if phrases.size() > Swarm.Show.MAX_PHRASES:
		warnings.append("Phrases: at most %d are allowed." % Swarm.Show.MAX_PHRASES)
	for phrase in phrases:
		_lint_text("Phrase", phrase, 32, warnings, notes)
	var closing := _closing()
	if not closing.is_empty():
		_lint_text("Closing message", closing, 64, warnings, notes)
	var text := PackedStringArray()
	for warning in warnings:
		text.append("Warning - " + warning)
	text.append_array(notes)
	lint_label.text = "\n".join(text)
	lint_label.visible = not text.is_empty()
	lint_label.modulate = Color(1.0, 0.8, 0.35) if not warnings.is_empty() else Color.WHITE


func _lint_text(label: String, text: String, limit: int, warnings: PackedStringArray, notes: PackedStringArray) -> void:
	var lines := Swarm.Lettering.lines(text)
	if text.length() > limit or lines.size() > 4:
		warnings.append("%s '%s': over the limit of %d characters on 4 lines." % [label, text, limit])
		return
	var unsupported := Swarm.Lettering.unsupported(text)
	if not unsupported.is_empty():
		warnings.append("%s: cannot draw: %s" % [label, unsupported])
		return
	for problem in Swarm.Lettering.lint(lines, int(fields.count.value)):
		warnings.append("%s: %s" % [label, problem])
	# Show how split or closing text will be laid out.
	if lines.size() > 1 or label == "Closing message":
		notes.append("%s layout: %s (letters %.1f m tall)." % [label, " / ".join(lines),
			7.0 * Swarm.Lettering.cell_size(lines, fields.width.value, fields.height.value)])


func _phrases() -> Array:
	var result := []
	for phrase in words.text.split("\n"):
		if not phrase.strip_edges().is_empty():
			result.append(phrase.strip_edges().to_upper())
	return result


func _sync_cue_rows() -> void:
	var phrases := _phrases()
	cue_rows.visible = cue_toggle.button_pressed
	cue_status.visible = cue_toggle.button_pressed
	hold_title_toggle.visible = cue_toggle.button_pressed
	while cue_rows.get_child_count() > phrases.size():
		var extra := cue_rows.get_child(cue_rows.get_child_count() - 1)
		cue_rows.remove_child(extra)
		extra.queue_free()
	while cue_rows.get_child_count() < phrases.size():
		var index := cue_rows.get_child_count()
		if cue_values.size() <= index:
			# One word at the start of each song, then every 30 s of the last song.
			var last := maxi(2, _playlist_paths().size())
			var cue := {"song": index + 2, "time": 0.0}
			if index > 0 and cue.song > last:
				cue = {"song": cue_values[index - 1].song, "time": cue_values[index - 1].time + 30.0}
			cue_values.append(cue)
		var row := _row(cue_rows, "")
		for spec in [["Song", "song", 2.0, 100.0, 1.0], ["At (s)", "time", 0.0, 3600.0, 0.1]]:
			var label := Label.new()
			label.text = spec[0]
			row.add_child(label)
			var number := SpinBox.new()
			number.name = spec[1]
			number.min_value = spec[2]
			number.max_value = spec[3]
			number.step = spec[4]
			number.value = cue_values[index][spec[1]]
			number.custom_minimum_size.x = 110
			number.value_changed.connect(func(value): cue_values[index][spec[1]] = value)
			row.add_child(number)
	for index in phrases.size():
		cue_rows.get_child(index).get_child(0).text = phrases[index]


func _selected_cloud(picker: OptionButton) -> String:
	return str(picker.get_selected_metadata()) if picker.selected >= 0 else ""


func _show_configuration(layout: VBoxContainer) -> void:
	var note := Label.new()
	note.text = "Playlist: one absolute MIDI path per line. The first is the sacrificial intro."
	layout.add_child(note)
	playlist = TextEdit.new()
	playlist.custom_minimum_size = Vector2(550, 76)
	layout.add_child(playlist)
	playlist_dialog = FileDialog.new()
	playlist_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	playlist_dialog.access = FileDialog.ACCESS_FILESYSTEM
	playlist_dialog.add_filter("*.mid, *.midi", "MIDI files")
	add_child(playlist_dialog)
	playlist_dialog.files_selected.connect(func(paths):
		var lines := _playlist_paths()
		for path in paths:
			lines.append(path)
		playlist.text = "\n".join(lines)
	)
	var browse := Button.new()
	browse.text = "Add MIDI files..."
	layout.add_child(browse)
	show_actions.append(browse)
	browse.pressed.connect(func(): playlist_dialog.popup_centered_ratio(0.8))
	var refresh := Button.new()
	refresh.text = "Refresh assigned instruments"
	refresh.tooltip_text = "Synchronize both orders with the selected conductor, removing unavailable entries."
	layout.add_child(refresh)
	show_actions.append(refresh)
	refresh.pressed.connect(_sync_visit_lists)
	for pair in [["activate_order", "Activation order"], ["deactivate_order", "Deactivation order"]]:
		var row := _row(layout, pair[1])
		var list := ItemList.new()
		list.custom_minimum_size = Vector2(280, 100)
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(list)
		visit_lists[pair[0]] = list
		var buttons := VBoxContainer.new()
		row.add_child(buttons)
		for step in [-1, 1]:
			var button := Button.new()
			button.text = "Up" if step < 0 else "Down"
			buttons.add_child(button)
			show_actions.append(button)
			button.pressed.connect(func(): _move_visit(pair[0], step))
	for key in ["activation_hover", "deactivation_hover", "activation_delay", "deactivation_delay", "song_gap", "hover_height"]:
		var field := SpinBox.new()
		field.min_value = 0.5 if key == "hover_height" else 0.0
		field.max_value = 200.0 if key == "hover_height" else 3600.0
		field.step = 0.1
		field.custom_minimum_size.x = 150
		var title: String = {
			"activation_hover": "Activation hover (s)", "deactivation_hover": "Deactivation hover (s)",
			"activation_delay": "Activation departure delay (s)", "deactivation_delay": "Deactivation departure delay (s)",
			"song_gap": "Delay after audible song tail (s)", "hover_height": "Hover above instrument / water (m)",
		}[key]
		_row(layout, title).add_child(field)
		visit_fields[key] = field
	for pair in [["activation_depart", "After activation trigger"], ["deactivation_depart", "After deactivation trigger"]]:
		var choice := OptionButton.new()
		choice.add_item("Wait for movement to finish")
		choice.add_item("Depart after configured delay")
		_row(layout, pair[1]).add_child(choice)
		departure[pair[0]] = choice
	var quiet_row := HBoxContainer.new()
	quiet_toggle = CheckBox.new()
	quiet_row.add_child(quiet_toggle)
	quiet_db = SpinBox.new()
	quiet_db.min_value = -90.0
	quiet_db.max_value = -20.0
	quiet_db.step = 1.0
	quiet_db.suffix = "dBFS"
	quiet_db.custom_minimum_size.x = 150
	quiet_db.tooltip_text = "After a song's last note, fade it out once it is quieter than this.\nRaise it (towards -20) to move on sooner."
	quiet_row.add_child(quiet_db)
	_row(layout, "End each song when quieter than").add_child(quiet_row)
	quiet_toggle.toggled.connect(func(_value): _refresh())
	debounce_toggle = CheckBox.new()
	debounce_toggle.tooltip_text = "Each hailstone stops colliding after its first hit, so it cannot bounce back onto a key."
	_row(layout, "Debounce hail (one hit per stone)").add_child(debounce_toggle)
	flash_color = ColorPickerButton.new()
	flash_color.edit_alpha = false
	flash_color.custom_minimum_size = Vector2(150, 28)
	_row(layout, "Instrument-visit flash color").add_child(flash_color)
	var rain_row := HBoxContainer.new()
	rain_toggle = CheckBox.new()
	rain_row.add_child(rain_toggle)
	rain_style = OptionButton.new()
	for style in Swarm.Show.RAIN_FLASH_STYLES:
		rain_style.add_item(Swarm.Show.RAIN_FLASH_STYLES[style])
		rain_style.set_item_metadata(rain_style.item_count - 1, style)
	rain_row.add_child(rain_style)
	_row(layout, "Change color when summoning rain").add_child(rain_row)
	var rain_tints := HBoxContainer.new()
	for index in 2:
		var picker := ColorPickerButton.new()
		picker.edit_alpha = false
		picker.custom_minimum_size = Vector2(72, 28)
		rain_tints.add_child(picker)
		rain_colors.append(picker)
	_row(layout, "Rain summon colors").add_child(rain_tints)
	rain_seconds = SpinBox.new()
	rain_seconds.min_value = 0.25
	rain_seconds.max_value = 30.0
	rain_seconds.step = 0.25
	rain_seconds.suffix = "s"
	rain_seconds.custom_minimum_size.x = 150
	_row(layout, "Rain summon duration").add_child(rain_seconds)
	finale_flash_seconds = SpinBox.new()
	finale_flash_seconds.min_value = 0.25
	finale_flash_seconds.max_value = 30.0
	finale_flash_seconds.step = 0.25
	finale_flash_seconds.suffix = "s"
	finale_flash_seconds.custom_minimum_size.x = 150
	finale_flash_seconds.tooltip_text = "Uses the rain-summon colors and style. Increase the closing message hold time to keep it visible while flashing."
	_row(layout, "Closing message flash duration").add_child(finale_flash_seconds)
	rain_rate = SpinBox.new()
	rain_rate.min_value = 0.25
	rain_rate.max_value = 10.0
	rain_rate.step = 0.25
	rain_rate.suffix = "/s"
	rain_rate.custom_minimum_size.x = 150
	rain_rate.tooltip_text = "Flashes per second. More than 3 can trouble light-sensitive viewers."
	_row(layout, "Rain summon flash rate").add_child(rain_rate)
	rain_toggle.toggled.connect(func(_value): _refresh())
	rain_style.item_selected.connect(func(_index): _refresh())


func _playlist_paths() -> Array:
	var result := []
	for line in playlist.text.split("\n"):
		if not line.strip_edges().is_empty():
			result.append(line.strip_edges())
	return result


func _visit_ids(key: String) -> Array:
	var result := []
	var list: ItemList = visit_lists[key]
	for index in list.item_count:
		result.append(list.get_item_metadata(index))
	return result


func _move_visit(key: String, step: int) -> void:
	var list: ItemList = visit_lists[key]
	var selection := list.get_selected_items()
	if selection.is_empty():
		return
	var index: int = selection[0]
	var destination := index + step
	if destination < 0 or destination >= list.item_count:
		return
	list.move_item(index, destination)
	list.select(destination)


func _sync_visit_lists(preserve_unavailable: bool = false) -> void:
	var clouds = app.get_node("Clouds")
	var cloud_index: int = clouds.find_cloud_index(_selected_cloud(ensemble_conductor))
	var assigned := {}
	if cloud_index >= 0:
		var conductor = clouds.conductors[cloud_index]
		for route in conductor.routes:
			var instrument: Node3D = conductor.route_instrument(route)
			if is_instance_valid(instrument):
				assigned[instrument.instrument_id] = instrument.instrument_label
	for key in visit_lists:
		var list: ItemList = visit_lists[key]
		var order := _visit_ids(key)
		list.clear()
		for id in assigned:
			if id not in order:
				order.append(id)
		for id in order:
			if assigned.has(id) or preserve_unavailable:
				list.add_item(assigned.get(id, "Unavailable: " + id))
				list.set_item_metadata(list.item_count - 1, id)


func _load_visit_lists(config: Dictionary) -> void:
	for key in visit_lists:
		var list: ItemList = visit_lists[key]
		list.clear()
		for id in config[key]:
			list.add_item(id)
			list.set_item_metadata(list.item_count - 1, id)
	_sync_visit_lists(true)


func _cloud_choices(picker: OptionButton, selected: String, conductors_only: bool = false) -> void:
	picker.clear()
	picker.add_item("None")
	picker.set_item_metadata(0, "")
	var clouds = app.get_node("Clouds")
	var found := selected.is_empty()
	for index in clouds.configurations.size():
		var conductor: Node = clouds.conductors[index]
		if conductors_only and not conductor.enabled:
			continue
		var id: String = clouds.configurations[index].id
		var path: String = conductor.selected_path if conductors_only else clouds.emitters[index].selected_path
		var label := "Conductor" if conductors_only else "Cloud"
		picker.add_item("%s %d - %s" % [label, index + 1, path.get_file() if not path.is_empty() else "no MIDI selected"])
		var item := picker.item_count - 1
		picker.set_item_metadata(item, id)
		if id == selected:
			picker.select(item)
			found = true
	if not found:
		picker.add_item(("Unavailable conductor: " if conductors_only else "Missing cloud: ") + selected)
		var item := picker.item_count - 1
		picker.set_item_metadata(item, selected)
		picker.select(item)


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _locked() -> bool:
	return app.preview_paused or app.offline_export.active or swarm.replaying


func _load() -> void:
	for key in fields:
		fields[key].value = swarm.state[key]
	for key in vectors:
		for axis in 3:
			vectors[key][axis].value = swarm.state[key][axis]
	profile.select(Swarm.Profiles.PROFILES.keys().find(swarm.state.profile))
	start_mode.select(0 if swarm.state.start == "home" else 1)
	_cloud_choices(midi_cloud, swarm.state.midi_cloud_id)
	_cloud_choices(ensemble_conductor, swarm.state.show.conductor, true)
	ensemble_action.select(Swarm.ENSEMBLE_ACTIONS.keys().find(swarm.state.ensemble_action))
	playlist.text = "\n".join(swarm.state.show.playlist)
	for key in visit_fields:
		visit_fields[key].value = swarm.state.show[key]
	for key in departure:
		departure[key].select(0 if swarm.state.show[key] == "wait" else 1)
	var flash: Array = swarm.state.show.flash_color
	flash_color.color = Color(flash[0], flash[1], flash[2])
	var defaults: Dictionary = Swarm.Show.DEFAULTS
	rain_toggle.set_pressed_no_signal(swarm.state.show.get("rain_flash", defaults.rain_flash))
	rain_style.select(Swarm.Show.RAIN_FLASH_STYLES.keys().find(swarm.state.show.get("rain_flash_style", defaults.rain_flash_style)))
	for index in 2:
		var key: String = ["rain_flash_color", "rain_flash_color2"][index]
		var tint: Array = swarm.state.show.get(key, defaults[key])
		rain_colors[index].color = Color(tint[0], tint[1], tint[2])
	rain_seconds.value = swarm.state.show.get("rain_flash_seconds", defaults.rain_flash_seconds)
	finale_flash_seconds.value = swarm.state.show.get("finale_flash_seconds", rain_seconds.value)
	rain_rate.value = swarm.state.show.get("rain_flash_rate", defaults.rain_flash_rate)
	_load_visit_lists(swarm.state.show)
	words.text = "\n".join(swarm.state.words)
	var cues: Array = swarm.state.show.get("word_cues", [])
	cue_values = cues.duplicate(true)
	for child in cue_rows.get_children():
		cue_rows.remove_child(child)
		child.queue_free()
	cue_toggle.set_pressed_no_signal(not cues.is_empty())
	_sync_cue_rows()
	_load_duration()
	finale_text.text = "|".join(Swarm.Lettering.lines(swarm.state.show.get("finale", "")))
	finale_hold.value = swarm.state.show.get("finale_hold", Swarm.Show.DEFAULTS.finale_hold)
	hold_title_toggle.set_pressed_no_signal(swarm.state.show.get("hold_title", Swarm.Show.DEFAULTS.hold_title))
	debounce_toggle.set_pressed_no_signal(swarm.state.show.get("debounce", Swarm.Show.DEFAULTS.debounce))
	record_toggle.set_pressed_no_signal(swarm.state.show.get("record_show", defaults.record_show))
	var mode: String = swarm.state.show.get("record_size_mode", "legacy")
	var output := Vector2i(int(swarm.state.show.get("record_width", defaults.record_width)),
		int(swarm.state.show.get("record_output_height", defaults.record_output_height)))
	if mode == "legacy":
		var height: int = int(swarm.state.show.get("record_height", defaults.record_height))
		output = app.EXPORT_SIZES.filter(func(item): return item.y == height)[0]
	record_width.set_value_no_signal(output.x)
	record_height.set_value_no_signal(output.y)
	var selected_size := 0 if mode == "window" else 1
	if mode != "window":
		for item in range(2, record_size.item_count):
			if record_size.get_item_metadata(item) == "%dx%d" % [output.x, output.y]:
				selected_size = item
				break
	record_size.select(selected_size)
	record_rate.select(Swarm.Show.RECORD_RATES.find(int(swarm.state.show.get("record_fps", defaults.record_fps))))
	render_ignore_impacts.set_pressed_no_signal(swarm.state.show.get("render_ignore_impact_errors", defaults.render_ignore_impact_errors))
	tour_toggle.set_pressed_no_signal(swarm.state.show.get("tour_enabled", defaults.tour_enabled))
	for key in tour_fields:
		tour_fields[key].value = swarm.state.show.get(key, defaults[key])
	quiet_toggle.set_pressed_no_signal(swarm.state.show.get("quiet_end", Swarm.Show.DEFAULTS.quiet_end))
	quiet_db.value = swarm.state.show.get("quiet_db", Swarm.Show.DEFAULTS.quiet_db)
	var firework_config: Dictionary = swarm.state.show.get("fireworks", app.get_node("Fireworks").DEFAULTS)
	var editable_fireworks: Dictionary = app.get_node("Fireworks").upgraded(firework_config)
	fireworks_enabled.set_pressed_no_signal(firework_config.enabled)
	for index in fireworks_cue.item_count:
		if fireworks_cue.get_item_metadata(index) == firework_config.cue:
			fireworks_cue.select(index)
	for key in fireworks_fields:
		fireworks_fields[key].value = editable_fireworks.get(key, app.get_node("Fireworks").DEFAULTS[key])
	for choice in [fireworks_palette, fireworks_style]:
		var value: String = editable_fireworks.palette if choice == fireworks_palette else editable_fireworks.style
		for index in choice.item_count:
			if choice.get_item_metadata(index) == value:
				choice.select(index)
	fireworks_draft_pairs = editable_fireworks.pairs.duplicate(true)
	var selected: String = fireworks_selected if not app.get_node("Fireworks")._find_pair(fireworks_draft_pairs, fireworks_selected).is_empty() else fireworks_draft_pairs[0].id
	_fireworks_pair_choices(selected)
	for index in 2:
		var values: Array = swarm.state["color" if index == 0 else "color2"]
		colors[index].color = Color(values[0], values[1], values[2])
	_lint()
	_sync_box_choices()
	_refresh()


func _process(_delta: float) -> void:
	if render_preview != null and render_preview.button_pressed:
		_update_render_preview()
	if dialog.visible:
		_refresh()


func _refresh() -> void:
	refreshing = true
	var locked := _locked()
	var editing_locked: bool = locked or swarm.show_controller.active
	fireworks_enabled.disabled = editing_locked
	fireworks_cue.disabled = editing_locked
	fireworks_pair_choice.disabled = editing_locked
	fireworks_palette.disabled = editing_locked
	fireworks_style.disabled = editing_locked
	for field in fireworks_fields.values():
		field.editable = not editing_locked
	for group in fireworks_vectors.values():
		for number in group:
			number.editable = not editing_locked
	var fireworks_available: bool = swarm.state.show.get("fireworks", app.get_node("Fireworks").DEFAULTS).enabled
	for key in fireworks_actions:
		fireworks_actions[key].disabled = editing_locked or (key in ["raft", "cannon", "test"] and not fireworks_available)
	for field in fields.values():
		field.editable = not editing_locked
	for group in vectors.values():
		for number in group:
			number.editable = not editing_locked
	for button in actions.values():
		button.disabled = locked
	for picker in colors:
		picker.disabled = editing_locked
	for button in show_actions:
		button.disabled = editing_locked
	for field in visit_fields.values():
		field.editable = not editing_locked
	for choice in departure.values():
		choice.disabled = editing_locked
	flash_color.disabled = editing_locked
	rain_toggle.disabled = editing_locked
	var rain_locked: bool = editing_locked or not rain_toggle.button_pressed
	rain_style.disabled = rain_locked
	for picker in rain_colors:
		picker.disabled = rain_locked
	rain_seconds.editable = not rain_locked
	finale_flash_seconds.editable = not rain_locked
	rain_rate.editable = not rain_locked and rain_style.get_selected_metadata() != "steady"
	playlist.editable = not editing_locked
	cue_toggle.disabled = editing_locked
	for row in cue_rows.get_children():
		for child in row.get_children():
			if child is SpinBox:
				child.editable = not editing_locked
	var motion_locked: bool = editing_locked or _conductor() == null
	for button in [rise_button, lower_button, duration_button]:
		button.disabled = motion_locked
	duration_field.editable = not motion_locked
	for list in visit_lists.values():
		list.mouse_filter = Control.MOUSE_FILTER_IGNORE if editing_locked else Control.MOUSE_FILTER_STOP
	actions.apply.disabled = editing_locked
	actions.start.disabled = locked or swarm.show_controller.active or recording.busy()
	record_toggle.disabled = editing_locked or recording.busy()
	render_ignore_impacts.disabled = record_toggle.disabled
	tour_toggle.disabled = editing_locked
	for field in tour_fields.values():
		field.editable = not editing_locked and tour_toggle.button_pressed
	record_size.disabled = record_toggle.disabled or not record_toggle.button_pressed
	record_rate.disabled = record_size.disabled
	record_width.editable = not record_size.disabled and record_size.get_selected_metadata() != "window"
	record_height.editable = record_width.editable
	var size: Vector2i = recording.movie_size if recording.busy() else _record_size()
	record_dimensions.text = "Output%s: %d × %d px" % [" (locked)" if recording.busy() else "", size.x, size.y]
	if not recording.busy() and record_size.get_selected_metadata() == "window":
		var actual: Vector2i = app.ocean.get_node("Camera").get_viewport().size
		if actual != size:
			record_dimensions.text += " (window %d × %d, rounded down to even pixels)" % [actual.x, actual.y]
	var camera_locked := _camera_view_locked()
	camera_buttons.save.disabled = camera_locked
	camera_buttons.restore.disabled = camera_locked or manual_camera_view.is_empty()
	camera_buttons.pre_show.disabled = camera_locked or pre_show_camera_view.is_empty()
	profile.disabled = editing_locked
	start_mode.disabled = editing_locked
	midi_cloud.disabled = locked
	ensemble_conductor.disabled = editing_locked
	ensemble_action.disabled = locked or ensemble_conductor.selected <= 0
	words.editable = not editing_locked
	finale_text.editable = not editing_locked
	finale_hold.editable = not editing_locked
	quiet_toggle.disabled = editing_locked
	debounce_toggle.disabled = editing_locked
	hold_title_toggle.disabled = editing_locked
	quiet_db.editable = not editing_locked and quiet_toggle.button_pressed
	box_edit.disabled = editing_locked
	progress.editable = not editing_locked
	var phase: Dictionary = swarm.phase_at(swarm.state.elapsed)
	activity.text = "%s %s | %.1f s | %s" % [phase.kind.capitalize(), phase.word, swarm.state.elapsed, "Running" if swarm.state.running else "Held"]
	if not dragging and swarm.state.mode == "show":
		progress.set_value_no_signal(100.0 * float(swarm.state.elapsed) / swarm.preview_span())
	refreshing = false


func _report(error: String) -> void:
	message.text = error
	if not error.is_empty():
		app.status.text = "Swarm: " + error
	_refresh()


func _action(action: String) -> void:
	if action == "apply":
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit and focus.get_parent() is SpinBox:
			focus.get_parent().apply()
		var data := {}
		for key in fields:
			data[key] = fields[key].value
		for key in vectors:
			data[key] = [vectors[key][0].value, vectors[key][1].value, vectors[key][2].value]
		var phrases := _phrases()
		data.words = phrases
		data.profile = Swarm.Profiles.PROFILES.keys()[profile.selected]
		data.start = "home"
		data.midi_cloud_id = ""
		data.ensemble_conductor_id = ""
		var show: Dictionary = swarm.state.show.duplicate(true)
		show.conductor = _selected_cloud(ensemble_conductor)
		show.playlist = _playlist_paths()
		show.finale = _closing()
		finale_hold.apply()
		show.finale_hold = finale_hold.value
		show.quiet_end = quiet_toggle.button_pressed
		show.debounce = debounce_toggle.button_pressed
		show.hold_title = hold_title_toggle.button_pressed
		show.tour_enabled = tour_toggle.button_pressed
		for key in tour_fields:
			tour_fields[key].apply()
			show[key] = tour_fields[key].value
		show.quiet_db = quiet_db.value
		show.word_cues = []
		if cue_toggle.button_pressed:
			for index in cue_rows.get_child_count():
				for child in cue_rows.get_child(index).get_children():
					if child is SpinBox:
						child.apply()
				show.word_cues.append(cue_values[index].duplicate())
		for key in visit_lists:
			show[key] = _visit_ids(key)
		for key in visit_fields:
			show[key] = visit_fields[key].value
		for key in departure:
			show[key] = "wait" if departure[key].selected == 0 else "delay"
		var flash := flash_color.color
		show.flash_color = [flash.r, flash.g, flash.b]
		show.rain_flash = rain_toggle.button_pressed
		show.rain_flash_style = rain_style.get_selected_metadata()
		for index in 2:
			var tint: Color = rain_colors[index].color
			show["rain_flash_color" if index == 0 else "rain_flash_color2"] = [tint.r, tint.g, tint.b]
		show.rain_flash_seconds = rain_seconds.value
		show.finale_flash_seconds = finale_flash_seconds.value
		show.rain_flash_rate = rain_rate.value
		show.fireworks = _fireworks_config()
		data.show = show
		for index in 2:
			var tint := colors[index].color
			data["color" if index == 0 else "color2"] = [tint.r, tint.g, tint.b]
		_report(swarm.configure(data))
	elif action == "hide":
		_report(swarm.set_parameter("enabled", false))
	elif action == "start":
		_report(_start_show())
	else:
		_report(swarm.command(action))


func _place(action: String) -> void:
	var camera: Camera3D = app.ocean.get_node("Camera")
	if action in ["ahead", "home"]:
		var point := camera.global_position if action == "home" else camera.global_position - camera.global_basis.z * 140.0
		if action == "ahead":
			point.y = maxf(point.y, app.ocean.get_node("Water").global_position.y + 25.0)
		var key := "home" if action == "home" else "center"
		for axis in 3:
			vectors[key][axis].value = point[axis]
	if action in ["face", "ahead"]:
		var center := Vector3(vectors.center[0].value, vectors.center[1].value, vectors.center[2].value)
		var direction := center - camera.global_position
		if direction.length_squared() < 0.000001 or direction.normalized().cross(Vector3.UP).length_squared() < 0.000001:
			_report("Choose a show center away from the camera and its vertical axis.")
			return
		var angles := Basis.looking_at(direction, Vector3.UP).get_euler() * 180.0 / PI
		for axis in 3:
			vectors.rotation[axis].value = angles[axis]
