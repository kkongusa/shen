extends Button

const Swarm = preload("res://swarm.gd")
const MenuWindow = preload("res://menu_window.gd")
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
	note.text = "Edit below, then Apply configuration. Start runs the show.\nOne phrase per line: A-Z, 0-9, spaces and - . ! ? : '\nTiming grows when necessary to respect maximum travel speed."
	layout.add_child(note)
	var row := HFlowContainer.new()
	layout.add_child(row)
	for pair in [
		["apply", "Apply configuration"], ["start", "Start"], ["resume", "Resume"],
		["pause", "Hold"], ["disperse", "Disperse"], ["return", "Return home"], ["hide", "Hide"],
	]:
		var button := Button.new()
		button.text = pair[1]
		row.add_child(button)
		actions[pair[0]] = button
		button.pressed.connect(func(): _action(pair[0]))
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
	)
	_show_configuration(layout)
	words = TextEdit.new()
	words.custom_minimum_size = Vector2(550, 95)
	layout.add_child(words)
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
	flash_color = ColorPickerButton.new()
	flash_color.edit_alpha = false
	flash_color.custom_minimum_size = Vector2(150, 28)
	_row(layout, "Instrument-visit flash color").add_child(flash_color)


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
	_load_visit_lists(swarm.state.show)
	words.text = "\n".join(swarm.state.words)
	for index in 2:
		var values: Array = swarm.state["color" if index == 0 else "color2"]
		colors[index].color = Color(values[0], values[1], values[2])
	_refresh()


func _process(_delta: float) -> void:
	if dialog.visible:
		_refresh()


func _refresh() -> void:
	refreshing = true
	var locked := _locked()
	var editing_locked: bool = locked or swarm.show_controller.active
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
	playlist.editable = not editing_locked
	for list in visit_lists.values():
		list.mouse_filter = Control.MOUSE_FILTER_IGNORE if editing_locked else Control.MOUSE_FILTER_STOP
	actions.apply.disabled = editing_locked
	actions.start.disabled = locked or swarm.show_controller.active
	profile.disabled = editing_locked
	start_mode.disabled = editing_locked
	midi_cloud.disabled = locked
	ensemble_conductor.disabled = editing_locked
	ensemble_action.disabled = locked or ensemble_conductor.selected <= 0
	words.editable = not editing_locked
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
		var phrases := []
		for phrase in words.text.split("\n"):
			if not phrase.strip_edges().is_empty():
				phrases.append(phrase.strip_edges().to_upper())
		data.words = phrases
		data.profile = Swarm.Profiles.PROFILES.keys()[profile.selected]
		data.start = "home"
		data.midi_cloud_id = ""
		data.ensemble_conductor_id = ""
		var show: Dictionary = swarm.state.show.duplicate(true)
		show.conductor = _selected_cloud(ensemble_conductor)
		show.playlist = _playlist_paths()
		for key in visit_lists:
			show[key] = _visit_ids(key)
		for key in visit_fields:
			show[key] = visit_fields[key].value
		for key in departure:
			show[key] = "wait" if departure[key].selected == 0 else "delay"
		var flash := flash_color.color
		show.flash_color = [flash.r, flash.g, flash.b]
		data.show = show
		for index in 2:
			var tint := colors[index].color
			data["color" if index == 0 else "color2"] = [tint.r, tint.g, tint.b]
		_report(swarm.configure(data))
	elif action == "hide":
		_report(swarm.set_parameter("enabled", false))
	elif action == "start":
		_report(swarm.show_controller.start())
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
