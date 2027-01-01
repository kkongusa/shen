extends Button

const PreferencesFile = preload("res://preferences_file.gd")
const SettingsFile = preload("res://settings_file.gd")
const MenuWindow = preload("res://menu_window.gd")
const PATH_LABELS := {
	"midi_directory": "MIDI folder", "audio_directory": "WAV folder",
	"scene_file": "Default scene JSON",
	"output_directory": "Recording / export folder",
}
const RAIN_KEYS := ["enabled", "intensity", "max_drops", "color", "opacity", "idle_canopy", "sound", "volume"]

@onready var app = get_node("../../../../..")
var preferences := PreferencesFile.new()
var values := PreferencesFile.DEFAULTS.duplicate()
var menu_defaults: Dictionary = {}
var draft_values: Dictionary = {}
var draft_menus: Dictionary = {}
var default_buttons: Dictionary = {}
var dialog: ConfirmationDialog
var tabs: TabContainer
var fields: Dictionary = {}
var picker: FileDialog
var picker_field := ""
var message: Label
var reset_button: Button
var rain_status: Label
var hail_status: Label
var filling := false
var rain_was_locked := false


func _ready() -> void:
	dialog = ConfirmationDialog.new()
	dialog.title = "General settings"
	dialog.ok_button_text = "Save as default"
	dialog.dialog_hide_on_ok = false
	add_child(dialog)
	dialog.get_cancel_button().text = "Close"
	dialog.get_cancel_button().tooltip_text = "Keep live rain, hail appearance and splash-volume changes; discard other unsaved changes."
	var layout := VBoxContainer.new()
	dialog.add_child(layout)
	tabs = TabContainer.new()
	tabs.custom_minimum_size = Vector2(560, 330)
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(tabs)
	var paths := _tab(tabs, "Files")
	_note(paths, "Blank paths keep the standard file-picker locations.\nNo file is imported just by choosing it here.")
	for key in PATH_LABELS:
		var row := _row(paths, PATH_LABELS[key])
		var entry := LineEdit.new()
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entry.custom_minimum_size.x = 200
		row.add_child(entry)
		fields[key] = entry
		var browse := Button.new()
		browse.text = "Browse..."
		row.add_child(browse)
		browse.pressed.connect(_browse.bind(key))
	_check(paths, "load_scene_on_start", "Import the default scene JSON at startup")
	_note(paths, "This is a scene-settings JSON, not an offline camera/audio take.")
	var defaults := _tab(tabs, "Defaults")
	_note(defaults, "Apply to the current session and use on the next launch.\nScene JSON imports may override volume defaults.")
	_number(defaults, "ui_scale", "UI scale", 0.6, 1.4, 0.1)
	_number(defaults, "ambient_volume", "Ocean / wind volume (0-1)", 0, 1, 0.01)
	_number(defaults, "music_volume", "Music / WAV volume (0-1)", 0, 1, 0.01)
	_number(defaults, "hail_water_volume", "Hail water splash volume (0-1)", 0, 1, 0.01)
	fields.hail_water_volume.tooltip_text = "Applies immediately to all hail splashes, independently of rain ambience. Locked during recording, capture, export and replay."
	fields.hail_water_volume.value_changed.connect(_water_volume_changed)
	_note(defaults, "Hail splash volume applies immediately; save to keep it as a default.")
	var footprint_range: Array = PreferencesFile.RANGES.cloud_footprint_percent
	_number(defaults, "cloud_footprint_percent", "Default cloud footprint (%)", footprint_range[0], footprint_range[1], footprint_range[2])
	fields.cloud_footprint_percent.tooltip_text = "Width and depth relative to the instrument. Applies on placement, not to existing clouds."
	_check(defaults, "auto_adjust_instrument_clouds", "Auto-adjust clouds / canopies when moving instruments")
	fields.auto_adjust_instrument_clouds.tooltip_text = "Enabled by default. Refits linked clouds and launch maps for straight-down hail after manual placement. Save as default to apply. Does not move clouds during emergence, playback, recording or replay."
	_note(defaults, "Save instrument instances in Instruments... > Save as default.\nEach cloud stores its own instrument reference and MIDI settings.")
	var recording := _tab(tabs, "Recording")
	_choice(recording, "record_mode", "Default recording mode", ["Real time", "Offline"])
	_choice(recording, "resolution", "Offline resolution", ["854 x 480", "1280 x 720", "1920 x 1080", "3840 x 2160", "7680 x 4320"])
	_choice(recording, "frame_rate", "Offline frame rate", ["24 fps", "30 fps", "60 fps"])
	_note(recording, "These set the existing recording controls, not live capture quality.\nReal-time recordings continue to use the viewport size and timing.")
	var pause := _tab(tabs, "Pause")
	_note(pause, "Pause always freezes the live scene and MIDI hail.\nChoose which other activity follows it. Changes apply on the next pause.")
	_check(pause, "pause_audio", "Pause WAV music, ocean, wind, fire and rain audio")
	_check(pause, "pause_capture", "Pause recordings and take capture")
	_check(pause, "pause_export", "Pause offline exports")
	_note(pause, "Paused capture omits the paused interval. If capture is left running,\nit records the paused scene and whatever audio remains enabled.")
	var midi := _tab(tabs, "MIDI")
	_check(midi, "respect_note_length", "Respect note length (piano dampers)")
	_note(midi, "A piano string is damped when its MIDI note or sustain pedal is released,\nand replaced when struck again. Mallet bars and drums always ring out.")
	_note(midi, "Custom MIDI endings and loop boundaries only.\nNormal MIDI timing and notes within a phrase are unchanged.")
	_check(midi, "full_ring_out", "Wait for full sample ring-out")
	_number(midi, "quiet_threshold_db", "Quiet tail threshold (dBFS)", -90, -20, 1)
	_number(midi, "quiet_hold_seconds", "Quiet hold (seconds)", 0.05, 2.0, 0.05)
	_note(midi, "Unchecked: fade quiet tails after the hold, then apply the cloud's\nAfter ringing delay. Lower thresholds preserve more of the decay.\nMeasured before instrument volume and camera attenuation;\nocean/wind and other clouds never affect this decision.")
	fields.full_ring_out.toggled.connect(func(_value): _update_tail_controls())
	var rain := _tab(tabs, "Cloud rain")
	_note(rain, "Rain follows MIDI hail; idle canopies can rain before playback.\nRain changes apply immediately and remain when closed.\nSave as default persists them; other tabs still require saving.")
	rain_status = Label.new()
	rain_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rain.add_child(rain_status)
	_check(rain, "cloud_rain_enabled", "Enable cloud rain")
	fields.cloud_rain_enabled.tooltip_text = "Decorative rain adds GPU load."
	var slider := HSlider.new()
	slider.min_value = 1.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size.x = 220
	slider.tooltip_text = "1 = light, 100 = heavy"
	_row(rain, "Rain intensity (light to heavy)").add_child(slider)
	fields.cloud_rain_intensity = slider
	_number(rain, "cloud_rain_max_drops", "Max drops per cloud", 1, PreferencesFile.MAX_CLOUD_RAIN_DROPS, 1)
	fields.cloud_rain_max_drops.custom_arrow_step = 1024
	fields.cloud_rain_max_drops.tooltip_text = "A maximum, not a fixed count. Higher limits increase GPU load for each raining cloud."
	var rain_color := ColorPickerButton.new()
	rain_color.custom_minimum_size = Vector2(100, 28)
	rain_color.edit_alpha = false
	_row(rain, "Rain color").add_child(rain_color)
	fields.cloud_rain_color = rain_color
	_number(rain, "cloud_rain_opacity", "Rain opacity (0-1)", 0.0, 1.0, 0.01)
	_check(rain, "cloud_rain_idle_canopy", "Keep Rain Canopies raining while idle")
	_check(rain, "cloud_rain_sound", "Play rain ambience")
	_number(rain, "cloud_rain_volume", "Rain volume (0-1)", 0.0, 1.0, 0.01)
	for key in ["enabled", "idle_canopy", "sound"]:
		fields["cloud_rain_" + key].toggled.connect(_rain_changed)
	for key in ["intensity", "max_drops", "opacity", "volume"]:
		fields["cloud_rain_" + key].value_changed.connect(_rain_changed)
	fields.cloud_rain_color.color_changed.connect(_rain_changed)
	var stars := _tab(tabs, "Stars")
	_note(stars, "NASA's real sky map is visible when weather is enabled and the sky is dark.\nUTC and location determine the sky; the Sun and Moon remain independent.\nTwinkling uses more GPU time and approximates individual bright stars.")
	_check(stars, "stars_enabled", "Show stars")
	_choice(stars, "stars_mode", "Star rendering", ["NASA texture", "Individual twinkle"])
	_number(stars, "stars_latitude", "Observer latitude (deg)", -90, 90, 0.01)
	_number(stars, "stars_longitude", "Observer longitude (east positive)", -180, 180, 0.01)
	var utc := LineEdit.new()
	utc.custom_minimum_size.x = 200
	utc.placeholder_text = "YYYY-MM-DDTHH:MM:SSZ"
	_row(stars, "Date / time (UTC)").add_child(utc)
	fields.stars_utc = utc
	_check(stars, "stars_animate", "Advance the star map with time")
	_number(stars, "stars_brightness", "Star brightness", 0.0, 5.0, 0.01)
	var threshold := HSlider.new()
	threshold.min_value = 0.0
	threshold.max_value = 100.0
	threshold.step = 1.0
	threshold.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	threshold.custom_minimum_size.x = 220
	threshold.tooltip_text = "0 shows the full map; higher values hide dimmer parts before brightness and twinkle. This is not a stellar magnitude."
	var threshold_row := _row(stars, "Minimum brightness (0 = all)")
	threshold_row.add_child(threshold)
	var threshold_value := Label.new()
	threshold_value.custom_minimum_size.x = 30
	threshold_value.text = "0"
	threshold_row.add_child(threshold_value)
	threshold.value_changed.connect(func(value: float): threshold_value.text = str(int(value)))
	fields.stars_threshold = threshold
	_number(stars, "stars_twinkle", "Twinkle strength", 0.0, 1.0, 0.01)
	fields.stars_enabled.toggled.connect(func(_value): _update_star_controls())
	fields.stars_mode.item_selected.connect(func(_value): _update_star_controls())
	var hail := _tab(tabs, "Hail")
	_note(hail, "Appearance of musical hail, not decorative cloud rain.\nChanges apply immediately to all hail; save to keep as defaults.")
	hail_status = Label.new()
	hail_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hail.add_child(hail_status)
	var hail_color := ColorPickerButton.new()
	hail_color.custom_minimum_size = Vector2(100, 28)
	hail_color.edit_alpha = false
	_row(hail, "Hail color").add_child(hail_color)
	fields.hail_color = hail_color
	for key in ["brightness", "size"]:
		var bounds: Array = PreferencesFile.RANGES["hail_" + key]
		_number(hail, "hail_" + key, "Glow brightness (0 = no glow)" if key == "brightness" else "Visual size multiplier", bounds[0], bounds[1], bounds[2])
		fields["hail_" + key].value_changed.connect(_hail_changed)
	_check(hail, "hail_comet", "Show MIDI note-length comet tails")
	fields.hail_comet.toggled.connect(_hail_changed)
	hail_color.color_changed.connect(_hail_changed)
	_note(hail, "Brightness adds self-illumination for night scenes; 0 keeps natural lighting.\nSize is visual only: collisions, note timing and splash sounds are unchanged.\nControls lock during recording, capture, export and replay.")
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 540
	layout.add_child(message)
	reset_button = Button.new()
	reset_button.text = "Restore standard defaults"
	layout.add_child(reset_button)
	reset_button.pressed.connect(_reset)
	picker = FileDialog.new()
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.mode_overrides_title = false
	dialog.add_child(picker)
	picker.dir_selected.connect(_picked)
	picker.file_selected.connect(_picked)
	pressed.connect(_open)
	dialog.confirmed.connect(_save)
	_fill(values)


func _process(_delta: float) -> void:
	if not dialog.visible:
		return
	var locked := _rain_locked()
	if locked != rain_was_locked:
		rain_was_locked = locked
		if not locked:
			_fill_rain(app.get_node("Clouds").rain)
			_fill_hail()
		_update_rain_controls()
		_update_hail_controls()
		fields.hail_water_volume.editable = not locked
	if not fields.hail_water_volume.get_line_edit().has_focus():
		fields.hail_water_volume.set_value_no_signal(app.get_node("WaterReceiver").volume)


func _open() -> void:
	_fill(values)
	_fill_rain(app.get_node("Clouds").rain)
	_fill_hail()
	fields.hail_water_volume.set_value_no_signal(app.get_node("WaterReceiver").volume)
	rain_was_locked = _rain_locked()
	_update_rain_controls()
	_update_hail_controls()
	fields.hail_water_volume.editable = not rain_was_locked
	draft_menus = menu_defaults.duplicate(true)
	message.text = ""
	dialog.popup_centered_clamped(Vector2i(640, 500))


func _reset() -> void:
	_fill(PreferencesFile.DEFAULTS)
	draft_menus.clear()
	_water_volume_changed(fields.hail_water_volume.value)
	_hail_changed(null)
	if _rain_locked():
		_fill_rain(app.get_node("Clouds").rain)
		message.text = "Standard defaults selected and saved menu overrides cleared. Rain, hail appearance and splash volume are locked until recording or replay ends."
	else:
		_rain_changed(null)
		message.text = "Standard defaults selected and saved menu overrides cleared. Rain and hail appearance apply now; save to keep this reset."


func _tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _note(parent: Node, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 520
	parent.add_child(label)


func _number(parent: Node, key: String, title: String, minimum: float, maximum: float, step: float) -> void:
	var field := SpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.step = step
	_row(parent, title).add_child(field)
	fields[key] = field


func _choice(parent: Node, key: String, title: String, items: Array) -> void:
	var field := OptionButton.new()
	for item in items:
		field.add_item(item)
	_row(parent, title).add_child(field)
	fields[key] = field


func _check(parent: Node, key: String, title: String) -> void:
	var field := CheckBox.new()
	field.text = title
	parent.add_child(field)
	fields[key] = field


func _fill(data: Dictionary) -> void:
	draft_values = data.duplicate(true)
	filling = true
	for key in fields:
		var field: Control = fields[key]
		if field is LineEdit:
			field.text = data[key]
		elif field is SpinBox:
			field.value = data[key]
		elif field is HSlider:
			field.value = data[key]
		elif field is ColorPickerButton:
			var components: Array = data[key]
			field.color = Color(components[0], components[1], components[2])
		elif field is OptionButton:
			field.select(int(data[key]))
		elif field is CheckBox:
			field.button_pressed = data[key]
	filling = false
	_update_tail_controls()
	_update_rain_controls()
	_update_hail_controls()
	_update_star_controls()


func _update_tail_controls() -> void:
	for key in ["quiet_threshold_db", "quiet_hold_seconds"]:
		fields[key].editable = not fields.full_ring_out.button_pressed


func _update_rain_controls() -> void:
	var enabled: bool = fields.cloud_rain_enabled.button_pressed
	var locked := _rain_locked()
	fields.cloud_rain_enabled.disabled = locked
	fields.cloud_rain_intensity.editable = enabled and not locked
	fields.cloud_rain_max_drops.editable = enabled and not locked
	fields.cloud_rain_color.disabled = not enabled or locked
	fields.cloud_rain_opacity.editable = enabled and not locked
	fields.cloud_rain_idle_canopy.disabled = not enabled or locked
	fields.cloud_rain_sound.disabled = not enabled or locked
	fields.cloud_rain_volume.editable = enabled and fields.cloud_rain_sound.button_pressed and not locked
	rain_status.visible = locked
	rain_status.text = "Rain controls are locked during recording, capture, export or replay." if locked else ""


func _rain_locked() -> bool:
	var recorder = app.get_node("Recorder")
	return app.get_node("TakeCapture").active or app.get_node("OfflineExport").active \
		or recorder.state != recorder.State.IDLE or app.get_node("Hail").replaying


func _update_hail_controls() -> void:
	var locked := _rain_locked()
	fields.hail_color.disabled = locked
	fields.hail_brightness.editable = not locked
	fields.hail_size.editable = not locked
	fields.hail_comet.disabled = locked
	hail_status.visible = locked
	hail_status.text = "Hail appearance is locked during recording, capture, export or replay." if locked else ""


func _fill_hail(keep_focus: bool = false) -> void:
	var data: Dictionary = app.get_node("Hail").appearance
	filling = true
	for key in ["color", "brightness", "size"]:
		var field: Control = fields["hail_" + key]
		if keep_focus and field is SpinBox and field.get_line_edit().has_focus():
			continue
		if keep_focus and field is ColorPickerButton and field.get_popup().visible:
			continue
		if field is ColorPickerButton:
			field.color = Color(data.color[0], data.color[1], data.color[2])
		else:
			field.set_value_no_signal(data[key])
	fields.hail_comet.set_pressed_no_signal(data.get("comet", false))
	filling = false


func _hail_changed(_value: Variant) -> void:
	if filling:
		return
	if _rain_locked():
		_fill_hail()
		message.text = "Hail appearance is locked during recording, capture, export or replay."
		return
	var color: Color = fields.hail_color.color
	var appearance := {
		"color": [color.r, color.g, color.b],
		"brightness": fields.hail_brightness.value, "size": fields.hail_size.value,
	}
	if fields.hail_comet.button_pressed:
		appearance.comet = true
	var error: String = app.get_node("Hail").apply_appearance(appearance)
	if not error.is_empty():
		message.text = error
		_fill_hail()


func _water_volume_changed(value: float) -> void:
	if filling:
		return
	var water = app.get_node("WaterReceiver")
	if _rain_locked():
		fields.hail_water_volume.set_value_no_signal(water.volume)
		return
	water.set_volume(value)


func _fill_rain(rain: Dictionary, keep_focus: bool = false) -> void:
	filling = true
	for key in RAIN_KEYS:
		var field: Control = fields["cloud_rain_" + key]
		if keep_focus and field is SpinBox and field.get_line_edit().has_focus():
			continue
		if keep_focus and field is ColorPickerButton and field.get_popup().visible:
			continue
		if field is CheckBox:
			field.button_pressed = rain[key]
		elif field is ColorPickerButton:
			var color: Array = rain[key]
			field.color = Color(color[0], color[1], color[2])
		else:
			field.value = rain[key]
	filling = false


func _rain_changed(_value: Variant) -> void:
	if filling:
		return
	_update_rain_controls()
	if _rain_locked():
		_fill_rain(app.get_node("Clouds").rain)
		return
	var clouds = app.get_node("Clouds")
	var color: Color = fields.cloud_rain_color.color
	var rain := {
		"enabled": fields.cloud_rain_enabled.button_pressed,
		"intensity": fields.cloud_rain_intensity.value,
		"max_drops": int(fields.cloud_rain_max_drops.value),
		"color": [color.r, color.g, color.b], "opacity": fields.cloud_rain_opacity.value,
		"idle_canopy": fields.cloud_rain_idle_canopy.button_pressed,
		"sound": fields.cloud_rain_sound.button_pressed, "volume": fields.cloud_rain_volume.value,
		"clock": clouds.rain.clock,
	}
	var error: String = clouds.validate_rain(rain)
	if not error.is_empty():
		message.text = error
		return
	clouds.apply_rain(rain)


func _rain_settings(data: Dictionary, clock: float) -> Dictionary:
	return {"enabled": data.cloud_rain_enabled, "intensity": data.cloud_rain_intensity, "clock": clock,
		"max_drops": int(data.cloud_rain_max_drops),
		"idle_canopy": data.cloud_rain_idle_canopy, "sound": data.cloud_rain_sound, "volume": data.cloud_rain_volume,
		"color": data.cloud_rain_color.duplicate(), "opacity": data.cloud_rain_opacity}


func _update_star_controls() -> void:
	fields.stars_twinkle.editable = fields.stars_enabled.button_pressed and fields.stars_mode.selected == 1


func _read() -> Dictionary:
	var data := draft_values.duplicate(true)
	for key in fields:
		var field: Control = fields[key]
		if field is LineEdit:
			data[key] = field.text.strip_edges()
		elif field is SpinBox:
			# Hidden tabs may not have populated their edit text yet.
			if field.get_line_edit().has_focus():
				field.apply()
			data[key] = int(field.value) if key == "cloud_rain_max_drops" else field.value
		elif field is HSlider:
			data[key] = field.value
		elif field is ColorPickerButton:
			var color: Color = field.color
			data[key] = [color.r, color.g, color.b]
		elif field is OptionButton:
			data[key] = field.selected
		elif field is CheckBox:
			data[key] = field.button_pressed
	return data


func _browse(key: String) -> void:
	picker_field = key
	var is_file := key == "scene_file"
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE if is_file else FileDialog.FILE_MODE_OPEN_DIR
	picker.filters = PackedStringArray(["*.json ; Scene settings JSON"]) if is_file else PackedStringArray()
	picker.title = "Choose " + PATH_LABELS[key]
	var path: String = fields[key].text.strip_edges()
	if is_file and FileAccess.file_exists(path):
		picker.current_path = path
	elif DirAccess.dir_exists_absolute(path):
		picker.current_dir = path
	picker.popup_centered_ratio(0.8)


func _picked(path: String) -> void:
	fields[picker_field].text = path


func _save() -> void:
	if _rain_locked() or app.get_node("Clouds").any_active():
		message.text = "Stop recording, capture, offline rendering, replay and MIDI hail before saving general settings."
		return
	var data := _read()
	var error := preferences.validate(data)
	if error.is_empty() and data.stars_enabled:
		error = app.weather.prepare_star_resources()
	if not error.is_empty():
		message.text = error
		return
	_sync_scene_preferences(draft_menus, data)
	error = preferences.save_preferences(app.preferences_path, data, draft_menus)
	if not error.is_empty():
		message.text = error
		return
	values = data
	menu_defaults = draft_menus.duplicate(true)
	dialog.hide()
	var warnings := apply_defaults()
	app.status.text = "General settings saved." if warnings.is_empty() else warnings


func initialize() -> void:
	var result := preferences.load_preferences(app.preferences_path)
	if result.has("error"):
		app.status.text = "General settings: " + result.error
		return
	values = result.values
	menu_defaults = result.menus
	var warnings := apply_defaults()
	if values.load_scene_on_start:
		var error: String = app.SettingsFile.new().import_settings(app, values.scene_file)
		if not error.is_empty():
			warnings += ("\n" if not warnings.is_empty() else "") + "Startup scene import failed: " + error
	var menu_warning := _restore_menus()
	if not menu_warning.is_empty():
		warnings += ("\n" if not warnings.is_empty() else "") + menu_warning
	if not warnings.is_empty():
		app.status.text = warnings


func apply_defaults() -> String:
	var warnings: Array[String] = []
	for key in ["midi_directory", "audio_directory", "output_directory"]:
		var path: String = values[key]
		if path.is_empty():
			path = ProjectSettings.globalize_path("res://")
		if not DirAccess.dir_exists_absolute(path):
			warnings.append("Preferred folder is unavailable: " + path)
			continue
		var dialogs: Array = []
		if key == "midi_directory":
			dialogs = [app.midi_dialog, app.cloud_controls.midi_dialog]
		elif key == "audio_directory":
			dialogs = [app.audio_dialog]
		else:
			dialogs = [app.record_dialog, app.take_save_dialog, app.offline_output_dialog, app.export_settings_dialog, app.take_open_dialog]
		for file_dialog in dialogs:
			var filename: String = file_dialog.current_file if file_dialog.file_mode == FileDialog.FILE_MODE_SAVE_FILE else ""
			file_dialog.current_dir = path
			if not filename.is_empty():
				file_dialog.current_file = filename
	if not values.scene_file.is_empty():
		if FileAccess.file_exists(values.scene_file):
			app.import_settings_dialog.current_path = values.scene_file
		else:
			warnings.append("Preferred scene JSON is unavailable: " + values.scene_file)
	else:
		app.import_settings_dialog.current_dir = ProjectSettings.globalize_path("res://")
		app.import_settings_dialog.current_file = ""
	if not is_equal_approx(app.get_window().content_scale_factor, values.ui_scale):
		app.get_window().content_scale_factor = values.ui_scale
	app.ambient_volume_slider.value = values.ambient_volume
	app.music_volume_slider.value = values.music_volume
	app.get_node("WaterReceiver").set_volume(values.hail_water_volume)
	app.record_mode.select(int(values.record_mode))
	app.resolution_choice.select(int(values.resolution))
	app.fps_choice.select(int(values.frame_rate))
	var hail = app.get_node("Hail")
	hail.full_ring_out = values.full_ring_out
	hail.respect_note_length = values.respect_note_length
	hail.quiet_threshold_db = values.quiet_threshold_db
	hail.quiet_hold_seconds = values.quiet_hold_seconds
	var hail_error: String = hail.apply_appearance(hail.appearance_from_preferences(values))
	if not hail_error.is_empty():
		warnings.append(hail_error)
	var clouds = app.get_node("Clouds")
	clouds.apply_rain(_rain_settings(values, clouds.rain.clock))
	var star_defaults: Dictionary = preferences.StarSky.from_preferences(values)
	if app.weather.stars.utc == star_defaults.utc:
		star_defaults.elapsed = app.weather.stars.elapsed
	var stars_error: String = app.weather.set_star_settings(star_defaults)
	if not stars_error.is_empty():
		warnings.append(stars_error)
	app._update_recording_controls()
	return "\n".join(warnings)


func install_default_buttons() -> void:
	_inline_button(app.get_node("Controls/Panel/Layout/Header"), "main")
	_inline_button(app.mood.get_node("Brightness"), "mood")
	var windows := {
		"ocean": app.ocean_controls.dialog,
		"island": app.island_controls.advanced,
		"flight": app.flight_controls.options,
		"ripples": app.ripple_controls.dialog,
		"clouds": app.cloud_controls.dialog,
		"instrument": app.xylophone_controls.dialog,
		"recording": app.offline_options,
		"island_assets": app.island_controls.asset_gallery,
		"bonfire": app.bonfire_controls.dialog,
		"swarm": app.swarm_controls.dialog,
		"torches": app.torch_controls.dialog,
		"signs": app.sign_controls.dialog,
		"island_objects": app.island_object_controls.dialog,
	}
	for scope in windows:
		var window: AcceptDialog = windows[scope]
		if not window is ConfirmationDialog:
			MenuWindow.configure(window)
		var button := window.add_button("Save as default", true, "save-default")
		default_buttons[scope] = button
		button.tooltip_text = "Save island terrain, population, assets and materials for the next launch." if scope in ["island", "island_assets"] else "Restore this menu's current settings on the next launch. Does not start playback or recording."
		window.custom_action.connect(func(action):
			if action == "save-default":
				save_menu(scope, button)
		)
		window.about_to_popup.connect(func(): button.text = "Save as default")


func _inline_button(parent: Node, scope: String) -> void:
	var button := Button.new()
	button.text = "Save as default"
	button.tooltip_text = "Save the current scene and camera view for the next launch, replacing older menu defaults. Playback and recording do not resume." if scope == "main" else "Save sky, mood, colors and sun brightness for the next launch."
	parent.add_child(button)
	default_buttons[scope] = button
	button.pressed.connect(func(): save_menu(scope, button))


func _sync_scene_preferences(menus: Dictionary, data: Dictionary) -> void:
	for scope in ["scene", "main"]:
		if menus.has(scope):
			for key in ["ambient_volume", "music_volume", "hail_water_volume"]:
				menus[scope].playback[key] = data[key]
			menus[scope].hail_appearance = app.get_node("Hail").appearance_from_preferences(data)
	if menus.has("scene"):
		menus.scene.cloud_rain = _rain_settings(data, 0.0)
		if menus.scene.get("weather") is Dictionary:
			var stars: Dictionary = preferences.StarSky.from_preferences(data)
			var previous: Variant = menus.scene.weather.get("stars")
			if previous is Dictionary and previous.get("utc") == stars.utc and previous.has("elapsed"):
				stars.elapsed = previous.elapsed
			menus.scene.weather.stars = stars


func _overlay(snapshot: Dictionary, scope: String, data: Variant) -> Dictionary:
	if scope == "scene":
		return data.duplicate(true)
	var result := snapshot.duplicate(true)
	if scope == "main":
		result.playback = data.get("playback", {})
		if data.has("ocean"):
			result.ocean = data.ocean
		if data.has("hail_appearance"):
			result.hail_appearance = data.hail_appearance
	else:
		result[scope] = data
	return result


func save_menu(scope: String, button: Button) -> void:
	var focus := button.get_viewport().gui_get_focus_owner()
	if focus is LineEdit and focus.get_parent() is SpinBox:
		focus.get_parent().apply()
	var error := ""
	var data := values.duplicate(true)
	var menus := menu_defaults.duplicate(true)
	if app.take_capture.active or app.offline_export.active or app.recorder.state != app.recorder.State.IDLE:
		error = "Stop recording or offline rendering before saving defaults."
	elif scope == "recording":
		data.record_mode = app.record_mode.selected
		data.resolution = app.resolution_choice.selected
		data.frame_rate = app.fps_choice.selected
	else:
		if scope == "main":
			scope = "scene"
		if scope == "instrument":
			scope = "instruments"
		if scope == "island_assets":
			scope = "island"
		var settings := SettingsFile.new()
		var snapshot: Dictionary = settings._snapshot(app)
		var selection: Variant
		if scope == "scene":
			selection = snapshot
		elif scope == "ocean":
			selection = app.ocean_controls.defaults_snapshot()
		elif scope == "island":
			selection = app.island_controls.defaults_snapshot()
		else:
			selection = snapshot[scope]
		error = settings._validate(_overlay(snapshot, scope, selection), app)
		if error.is_empty():
			if scope == "scene":
				menus.clear()
			menus[scope] = selection
			if scope == "scene":
				data.ambient_volume = app.ambient_volume_slider.value
				data.music_volume = app.music_volume_slider.value
				data.hail_water_volume = app.get_node("WaterReceiver").volume
				for key in ["color", "brightness", "size"]:
					data["hail_" + key] = snapshot.hail_appearance[key]
				data.hail_comet = snapshot.hail_appearance.get("comet", false)
				data.record_mode = app.record_mode.selected
				data.resolution = app.resolution_choice.selected
				data.frame_rate = app.fps_choice.selected
	if error.is_empty():
		error = preferences.save_preferences(app.preferences_path, data, menus)
	if error.is_empty():
		values = data
		menu_defaults = menus
	button.text = "Saved as default" if error.is_empty() else "Save failed"
	button.tooltip_text = "Saved for the next application launch." if error.is_empty() else error
	app.status.text = "%s defaults saved for the next launch." % scope.capitalize() if error.is_empty() else "Cannot save defaults: " + error
	var button_ref: WeakRef = weakref(button)
	get_tree().create_timer(2.0).timeout.connect(func():
		var saved_button: Button = button_ref.get_ref()
		if saved_button != null:
			saved_button.text = "Save as default"
	)


func _restore_menus() -> String:
	if menu_defaults.is_empty():
		return ""
	var settings := SettingsFile.new()
	var snapshot: Dictionary = settings._snapshot(app)
	var midi := {"notes": app.notes}
	var audio: Dictionary = {"stream": app.music.stream} if app.music.stream != null else {}
	var warnings: Array[String] = []
	var restored := false
	for scope in PreferencesFile.MENU_SCOPES:
		if not menu_defaults.has(scope):
			continue
		var candidate := _overlay(snapshot, scope, menu_defaults[scope])
		var error: String = settings._validate(candidate, app)
		var next_midi := midi
		var next_audio := audio
		if error.is_empty() and scope in ["scene", "main"]:
			next_midi = app.MidiFile.new().load_file(candidate.playback.midi_path) if not candidate.playback.midi_path.is_empty() else {}
			next_audio = app.WavFile.new().load_file(candidate.playback.audio_path) if not candidate.playback.audio_path.is_empty() else {}
			if scope == "scene":
				if next_midi.has("error"):
					warnings.append("Cannot load saved scene MIDI: " + str(next_midi.error))
					next_midi = {}
				if next_audio.has("error"):
					warnings.append("Cannot load saved scene WAV: " + str(next_audio.error))
					next_audio = {}
			else:
				error = str(next_midi.get("error", next_audio.get("error", "")))
		if not error.is_empty():
			warnings.append("Cannot restore %s defaults: %s" % [scope, error])
			continue
		snapshot = candidate
		midi = next_midi
		audio = next_audio
		restored = true
	if restored:
		var error: String = settings._apply(app, snapshot, midi, audio)
		if not error.is_empty():
			warnings.append("Cannot fully restore menu defaults: " + error)
	return "\n".join(warnings)
