extends Button

const MenuWindow = preload("res://menu_window.gd")

@onready var app = get_node("../../../../..")
@onready var clouds = app.get_node("Clouds")
@onready var instruments = app.get_node("Instruments")
@onready var hail = app.get_node("Hail")

var dialog: AcceptDialog
var cloud_choice: OptionButton
var instrument_choice: OptionButton
var cloud_id := ""
var instrument_id := "xylophone"
var displayed_instrument := ""
var displayed_cloud := ""
var picker_emitter: Node
var midi_dialog: FileDialog
var numbers: Dictionary = {}
var actions: Dictionary = {}
var toggles: Dictionary = {}
var sound: OptionButton
var progress: Label
var message: Label
var refresh_clock := 0.0
var weather_choice: OptionButton
var weather_seconds: SpinBox
var snow_amount: SpinBox


func receiver() -> Node3D:
	return instruments.get_instrument(instrument_id)


func emitter() -> Node:
	for index in clouds.configurations.size():
		if clouds.configurations[index].id == cloud_id:
			return clouds.emitters[index]
	return null


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Performance"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 480)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var row := _row(layout, "Cloud")
	cloud_choice = OptionButton.new()
	cloud_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(cloud_choice)
	cloud_choice.item_selected.connect(func(index):
		_commit_focus()
		cloud_id = cloud_choice.get_item_metadata(index)
		_refresh()
	)
	_button(row, "new_cloud", "New", _create_cloud)
	row = _row(layout, "Instrument")
	instrument_choice = OptionButton.new()
	instrument_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(instrument_choice)
	instrument_choice.item_selected.connect(func(index):
		_commit_focus()
		instrument_id = instrument_choice.get_item_metadata(index)
		_refresh()
	)
	_toggle(row, "enabled", "On", func(value):
		_report(receiver().set_enabled(value))
		instruments.changed.emit()
	)
	_button(row, "reference", "Use as reference", func(): _report(emitter().set_target(instrument_id)))
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "midi", "Choose MIDI...", func():
		picker_emitter = emitter()
		midi_dialog.popup_centered_ratio(0.8)
	)
	_button(row, "play", "Play", func():
		app._stop_music()
		_report(emitter().play())
	)
	_button(row, "pause", "Pause", func(): emitter().set_paused(not emitter().paused); _refresh())
	_button(row, "stop", "Stop", func(): emitter().stop(); _refresh())
	row = HBoxContainer.new()
	layout.add_child(row)
	_toggle(row, "loop", "Loop", func(value):
		var score := emitter()
		_report(score.set_playback_options(value, score.custom_silence, score.silence_before, score.silence_after))
	)
	_toggle(row, "aimed", "Aimed hail", func(value): _report(emitter().set_aimed_trajectories(value)))
	_toggle(row, "velocity", "Ignore velocity", func(value): emitter().ignore_velocity = value)
	row = _row(layout, "Cloud drop height (m)")
	_number(row, "cloud_height", 0.5, 80.0, 0.1, func(value): emitter().drop_height = value)
	_button(row, "place", "Place above reference", func(): _commit_focus(); _report(emitter().place_above_target()))
	_button(row, "calibrate", "Calibrate", func(): _report(emitter().calibrate()))
	var grid := GridContainer.new()
	grid.columns = 2
	layout.add_child(grid)
	for key in ["duration", "clearance", "submerged_margin", "droplet_amount"]:
		row = _row(grid, {"duration": "Rise / lower (s)", "clearance": "Clearance (m)", "submerged_margin": "Depth margin (m)", "droplet_amount": "Droplets (%)"}[key])
		var limits: Array = instruments.Emergence.RANGES[key]
		_number(row, key, limits[0], limits[1], 1.0 if key == "droplet_amount" else 0.1, func(value): receiver().emergence.set(key, value))
	var emergence_actions := HFlowContainer.new()
	layout.add_child(emergence_actions)
	for action in ["prepare_submerged", "rise", "lower", "cancel"]:
		_button(emergence_actions, action, {"prepare_submerged": "Prepare submerged", "rise": "Rise / apply clearance", "lower": "Lower / apply depth", "cancel": "Cancel motion"}[action], func(): _emergence(action))
	row = _row(layout, "Manual hail height (m)")
	_number(row, "hail_height", 0.5, 8.0, 0.5, func(value): receiver().drop_height = value)
	_button(row, "drop", "Drop hail", _drop)
	_button(row, "clear", "Clear all hail", func(): hail.clear(); _refresh())
	row = _row(layout, "Instrument sound")
	sound = OptionButton.new()
	for title in instruments.Mallet.MalletSamples.BANK_NAMES:
		sound.add_item(title)
	row.add_child(sound)
	sound.item_selected.connect(func(index): receiver().sound_bank = index)
	row = _row(layout, "Instrument volume")
	_number(row, "volume", 0.0, 1.0, 0.01, func(value): receiver().set_volume(value))
	var water_label := Label.new()
	water_label.text = "Water"
	row.add_child(water_label)
	_number(row, "water_volume", 0.0, 1.0, 0.01, func(value): app.get_node("WaterReceiver").set_volume(value))
	numbers.water_volume.tooltip_text = "Water splash volume (0-1)."
	_toggle(layout, "ring_out", "Full sample ring-out (global)", func(value): hail.full_ring_out = value)
	row = _row(layout, "Weather")
	weather_choice = OptionButton.new()
	for title in ["Clear Day", "Winter Snow", "Sunrise"]:
		weather_choice.add_item(title)
	weather_choice.tooltip_text = "Preset for the next Apply. Active weather is shown in the status below."
	row.add_child(weather_choice)
	weather_seconds = SpinBox.new()
	weather_seconds.min_value = 0
	weather_seconds.max_value = 3600
	weather_seconds.value = 30
	weather_seconds.suffix = "s"
	weather_seconds.tooltip_text = "Transition duration. Sunrise starts at dawn and raises the sun to morning."
	row.add_child(weather_seconds)
	weather_seconds.get_line_edit().focus_exited.connect(weather_seconds.apply)
	_button(row, "weather_apply", "Apply", func():
		_commit_focus()
		_report(app.weather.set_preset(app.weather.PRESETS[weather_choice.selected], weather_seconds.value))
	)
	_button(row, "weather_off", "Off", func(): _report(app.weather.disable()))
	row = _row(layout, "Snow amount (%)")
	snow_amount = SpinBox.new()
	snow_amount.min_value = 0
	snow_amount.max_value = 100
	snow_amount.value = 100
	snow_amount.tooltip_text = "Scales decorative flakes in Winter Snow, independently of musical hail."
	row.add_child(snow_amount)
	snow_amount.get_line_edit().focus_exited.connect(snow_amount.apply)
	snow_amount.value_changed.connect(func(value): _report(app.weather.set_snow_strength(value / 100.0)))
	_button(row, "weather_cancel", "Hold weather", func(): app.weather.cancel(); _refresh())
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "capture", "Capture take...", func(): app.take_save_dialog.popup_centered_ratio(0.8))
	_button(row, "stop_capture", "Stop take", func(): app.take_capture.stop(); _refresh())
	_button(row, "export", "Render take...", func(): app.take_open_dialog.popup_centered_ratio(0.8))
	progress = Label.new()
	progress.custom_minimum_size.x = 530
	progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(progress)
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(message)
	midi_dialog = FileDialog.new()
	midi_dialog.access = FileDialog.ACCESS_FILESYSTEM
	midi_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	midi_dialog.filters = PackedStringArray(["*.mid, *.midi ; Standard MIDI files"])
	dialog.add_child(midi_dialog)
	midi_dialog.file_selected.connect(func(path):
		if is_instance_valid(picker_emitter) and clouds.emitters.has(picker_emitter):
			_report(picker_emitter.load_file(path))
		else:
			_report("The cloud that opened the MIDI picker was removed.")
		picker_emitter = null
	)
	midi_dialog.canceled.connect(func(): picker_emitter = null)
	pressed.connect(func(): _refresh(); MenuWindow.open(dialog, Vector2i(600, 620)))
	clouds.changed.connect(_refresh)
	clouds.playback_changed.connect(_refresh)
	instruments.changed.connect(_refresh)
	app.get_node("TakeCapture").status_changed.connect(func(text): message.text = text; _refresh())
	app.get_node("OfflineExport").status_changed.connect(func(text): message.text = text; _refresh())
	app.get_node("Weather").changed.connect(_refresh)
	call_deferred("_refresh")


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _button(parent: Node, key: String, title: String, action: Callable) -> void:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	actions[key] = button


func _toggle(parent: Node, key: String, title: String, action: Callable) -> void:
	var toggle := CheckBox.new()
	toggle.text = title
	parent.add_child(toggle)
	toggle.toggled.connect(action)
	toggles[key] = toggle


func _number(parent: Node, key: String, minimum: float, maximum: float, step: float, action: Callable) -> void:
	var input := SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = step
	input.custom_minimum_size.x = 105
	parent.add_child(input)
	input.value_changed.connect(func(value):
		action.call(value)
		if key == "cloud_height":
			clouds.playback_changed.emit()
		elif key != "water_volume":
			instruments.changed.emit()
	)
	input.get_line_edit().focus_exited.connect(input.apply)
	numbers[key] = input


func _commit_focus() -> void:
	var focused := dialog.gui_get_focus_owner()
	if focused != null:
		focused.release_focus()


func _report(error: String) -> void:
	message.text = error
	if not error.is_empty():
		app.status.text = "Performance: " + error
	_refresh()


func _create_cloud() -> void:
	var index: int = clouds.create_cloud()
	if index < 0:
		_report("Cloud limit reached. Delete a cloud in Clouds... first.")
		return
	cloud_id = clouds.configurations[index].id
	_refresh()


func _emergence(action: String) -> void:
	_commit_focus()
	if action == "cancel":
		receiver().emergence.cancel()
		_refresh()
	else:
		_report(receiver().emergence.call(action))


func _drop() -> void:
	_commit_focus()
	var selected := receiver()
	var notes: Array[int] = []
	if selected.instrument_type == "mallet":
		notes.append(selected.manual_note - selected.FIRST_NOTE)
	_report(selected.drop(notes))


func _sync_number(key: String, value: float, changed: bool = false) -> void:
	var input: SpinBox = numbers[key]
	if changed or not input.get_line_edit().has_focus():
		input.set_value_no_signal(value)
		if changed:
			input.get_line_edit().text = str(input.value)


func _sync_choices(control: OptionButton, items: Array, selected: String) -> void:
	var changed := control.item_count != items.size()
	if not changed:
		for index in items.size():
			if control.get_item_text(index) != items[index][1] or control.get_item_metadata(index) != items[index][0]:
				changed = true
				break
	if changed:
		control.clear()
		for item in items:
			control.add_item(item[1])
			control.set_item_metadata(control.item_count - 1, item[0])
	for index in items.size():
		if items[index][0] == selected and control.selected != index:
			control.select(index)
	control.disabled = items.is_empty()


func _refresh() -> void:
	if not is_instance_valid(progress):
		return
	if emitter() == null:
		cloud_id = clouds.configurations[0].id if not clouds.configurations.is_empty() else ""
	if receiver() == null:
		instrument_id = instruments.objects[0].instrument_id if not instruments.objects.is_empty() else ""
	var cloud_items := []
	for index in clouds.configurations.size():
		cloud_items.append([clouds.configurations[index].id, "Cloud %d" % (index + 1)])
	_sync_choices(cloud_choice, cloud_items, cloud_id)
	var instrument_items := []
	for item in instruments.objects:
		instrument_items.append([item.instrument_id, item.instrument_label])
	_sync_choices(instrument_choice, instrument_items, instrument_id)
	var score := emitter()
	var selected := receiver()
	var replay: bool = hail.replaying or app.get_node("OfflineExport").active
	var available: bool = selected != null and selected.enabled and not replay
	var moving: bool = selected != null and selected.emergence.is_active()
	var locked: bool = score == null or score.active or replay
	for key in ["midi", "play", "place", "calibrate", "reference"]:
		actions[key].disabled = locked or app.preview_paused
	actions.play.disabled = actions.play.disabled or score.notes.is_empty()
	var stable: bool = score != null and is_instance_valid(score.instrument) and score.instrument.enabled and (score.instrument.emergence == null or score.instrument.emergence.is_playable())
	actions.place.disabled = actions.place.disabled or not stable
	actions.calibrate.disabled = actions.calibrate.disabled or not stable
	actions.reference.disabled = actions.reference.disabled or selected == null
	actions.pause.disabled = score == null or not score.active or replay or app.preview_paused
	actions.pause.text = "Resume" if score != null and score.paused else "Pause"
	actions.stop.disabled = score == null or replay
	actions.new_cloud.disabled = replay or clouds.objects.size() >= clouds.MAX_CLOUDS
	actions.drop.disabled = not available or not selected.emergence.is_playable() or app.preview_paused
	actions.clear.disabled = replay
	for key in ["prepare_submerged", "rise", "lower", "cancel"]:
		actions[key].disabled = not available or app.preview_paused or (not moving if key == "cancel" else moving)
	for key in ["loop", "aimed"]:
		toggles[key].disabled = locked
	toggles.velocity.disabled = score == null or replay
	toggles.enabled.disabled = selected == null or replay
	toggles.enabled.set_pressed_no_signal(selected != null and selected.enabled)
	toggles.ring_out.disabled = replay
	toggles.ring_out.set_pressed_no_signal(hail.full_ring_out)
	if score != null:
		toggles.loop.set_pressed_no_signal(score.loop_enabled)
		toggles.aimed.set_pressed_no_signal(score.aimed_trajectories)
		toggles.velocity.set_pressed_no_signal(score.ignore_velocity)
		_sync_number("cloud_height", score.drop_height, displayed_cloud != cloud_id)
	numbers.cloud_height.editable = not locked
	for key in ["duration", "clearance", "submerged_margin", "droplet_amount", "hail_height", "volume"]:
		numbers[key].editable = selected != null and not replay and (not moving or key in ["droplet_amount", "volume"])
		if selected != null:
			var value: float = selected.emergence.get(key) if key in instruments.Emergence.RANGES else (selected.drop_height if key == "hail_height" else selected.volume)
			_sync_number(key, value, displayed_instrument != instrument_id)
	sound.disabled = selected == null or selected.instrument_type != "mallet" or replay
	if not sound.disabled:
		sound.select(selected.sound_bank)
	numbers.water_volume.editable = not replay
	_sync_number("water_volume", app.get_node("WaterReceiver").volume)
	var busy: bool = app.take_capture.active or app.offline_export.active or app.recorder.state != app.recorder.State.IDLE
	actions.capture.disabled = busy or app.preview_paused or replay
	actions.stop_capture.disabled = not app.take_capture.active
	actions.export.disabled = busy
	for key in ["weather_apply", "weather_off", "weather_cancel"]:
		actions[key].disabled = replay or app.preview_paused
	actions.weather_cancel.disabled = actions.weather_cancel.disabled or not app.weather.operation_active
	weather_choice.disabled = replay
	weather_seconds.editable = not replay
	snow_amount.editable = not replay and not app.preview_paused
	if not snow_amount.get_line_edit().has_focus():
		snow_amount.set_value_no_signal(app.weather.snow_strength * 100.0)
	displayed_instrument = instrument_id
	displayed_cloud = cloud_id
	_update_progress()


func _update_progress() -> void:
	var score := emitter()
	var selected := receiver()
	var reference := ""
	if score != null:
		reference = score.instrument.instrument_label if is_instance_valid(score.instrument) else "missing"
		if score.target_id == "water":
			reference = "Water"
	progress.text = "%s\n%s\n%s | Hail %d/%d active, %d allocated, %d ready\nWeather: %s\n%s" % [
		"No MIDI selected" if score == null or score.selected_path.is_empty() else score.selected_path.get_file(),
		"Create a cloud to play MIDI." if score == null else "Reference: %s. %s" % [reference, score.progress_text()],
		"No instrument" if selected == null else selected.instrument_label + ": " + selected.emergence.state,
		hail.bodies.size(), hail.MAX_HAIL, hail.allocated, hail.available.size(),
		app.weather.preset.replace("_", " ") + (" (transitioning)" if app.weather.operation_active else "") if app.weather.enabled else "Off",
		app.record_status.text,
	]


func _process(delta: float) -> void:
	if dialog.visible:
		refresh_clock += delta
		if refresh_clock >= 0.1:
			refresh_clock = 0.0
			_refresh()
