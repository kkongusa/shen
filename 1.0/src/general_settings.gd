extends Button

const PreferencesFile = preload("res://preferences_file.gd")
const SettingsFile = preload("res://settings_file.gd")
const MenuWindow = preload("res://menu_window.gd")
const PATH_LABELS := {
	"midi_directory": "MIDI folder", "audio_directory": "WAV folder",
	"scene_file": "Default scene JSON",
	"output_directory": "Recording / export folder",
}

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


func _ready() -> void:
	dialog = ConfirmationDialog.new()
	dialog.title = "General settings"
	dialog.ok_button_text = "Save as default"
	dialog.dialog_hide_on_ok = false
	add_child(dialog)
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
	_note(defaults, "Apply to the current session and use on the next launch.\nScene JSON imports may override ocean/WAV volume defaults.")
	_number(defaults, "ui_scale", "UI scale", 0.6, 1.4, 0.1)
	_number(defaults, "ambient_volume", "Ocean / wind volume (0-1)", 0, 1, 0.01)
	_number(defaults, "music_volume", "Music / WAV volume (0-1)", 0, 1, 0.01)
	var footprint_range: Array = PreferencesFile.RANGES.cloud_footprint_percent
	_number(defaults, "cloud_footprint_percent", "Default cloud footprint (%)", footprint_range[0], footprint_range[1], footprint_range[2])
	fields.cloud_footprint_percent.tooltip_text = "Width and depth relative to the instrument. Applies on placement, not to existing clouds."
	_note(defaults, "Save instrument instances in Instruments... > Save as default.\nEach cloud stores its own instrument reference and MIDI settings.")
	var recording := _tab(tabs, "Recording")
	_choice(recording, "record_mode", "Default recording mode", ["Real time", "Offline"])
	_choice(recording, "resolution", "Offline resolution", ["854 x 480", "1280 x 720", "1920 x 1080", "3840 x 2160", "7680 x 4320"])
	_choice(recording, "frame_rate", "Offline frame rate", ["24 fps", "30 fps", "60 fps"])
	_note(recording, "These set the existing recording controls, not live capture quality.\nReal-time recordings continue to use the viewport size and timing.")
	var pause := _tab(tabs, "Pause")
	_note(pause, "Pause always freezes the live scene and MIDI hail.\nChoose which other activity follows it. Changes apply on the next pause.")
	_check(pause, "pause_audio", "Pause WAV music, ocean, wind and fire audio")
	_check(pause, "pause_capture", "Pause recordings and take capture")
	_check(pause, "pause_export", "Pause offline exports")
	_note(pause, "Paused capture omits the paused interval. If capture is left running,\nit records the paused scene and whatever audio remains enabled.")
	var midi := _tab(tabs, "MIDI")
	_note(midi, "Custom MIDI endings and loop boundaries only.\nNormal MIDI timing and notes within a phrase are unchanged.")
	_check(midi, "full_ring_out", "Wait for full sample ring-out")
	_number(midi, "quiet_threshold_db", "Quiet tail threshold (dBFS)", -90, -20, 1)
	_number(midi, "quiet_hold_seconds", "Quiet hold (seconds)", 0.05, 2.0, 0.05)
	_note(midi, "Unchecked: fade quiet tails after the hold, then apply the cloud's\nAfter ringing delay. Lower thresholds preserve more of the decay.\nMeasured before instrument volume and camera attenuation;\nocean/wind and other clouds never affect this decision.")
	fields.full_ring_out.toggled.connect(func(_value): _update_tail_controls())
	var rain := _tab(tabs, "Cloud rain")
	_note(rain, "Decorative rain appears only while each cloud's MIDI hail is playing.\nIt continues through musical rests and stops when paused or stopped.\nEnabling rain adds GPU load, especially with large or multiple clouds.")
	_check(rain, "cloud_rain_enabled", "Enable cloud rain")
	var slider := HSlider.new()
	slider.min_value = 1.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size.x = 220
	slider.tooltip_text = "1 = light, 100 = heavy"
	_row(rain, "Rain intensity (light to heavy)").add_child(slider)
	fields.cloud_rain_intensity = slider
	fields.cloud_rain_enabled.toggled.connect(func(_value): _update_rain_controls())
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
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 540
	layout.add_child(message)
	reset_button = Button.new()
	reset_button.text = "Restore standard defaults"
	layout.add_child(reset_button)
	reset_button.pressed.connect(func(): _fill(PreferencesFile.DEFAULTS); draft_menus.clear(); message.text = "Standard defaults selected and saved menu overrides cleared. Save as default to keep this reset.")
	picker = FileDialog.new()
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.mode_overrides_title = false
	dialog.add_child(picker)
	picker.dir_selected.connect(_picked)
	picker.file_selected.connect(_picked)
	pressed.connect(func(): _fill(values); draft_menus = menu_defaults.duplicate(true); message.text = ""; dialog.popup_centered_clamped(Vector2i(640, 500)))
	dialog.confirmed.connect(_save)
	_fill(values)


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
	for key in fields:
		var field: Control = fields[key]
		if field is LineEdit:
			field.text = data[key]
		elif field is SpinBox:
			field.value = data[key]
		elif field is HSlider:
			field.value = data[key]
		elif field is OptionButton:
			field.select(int(data[key]))
		elif field is CheckBox:
			field.button_pressed = data[key]
	_update_tail_controls()
	_update_rain_controls()
	_update_star_controls()


func _update_tail_controls() -> void:
	for key in ["quiet_threshold_db", "quiet_hold_seconds"]:
		fields[key].editable = not fields.full_ring_out.button_pressed


func _update_rain_controls() -> void:
	fields.cloud_rain_intensity.editable = fields.cloud_rain_enabled.button_pressed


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
			data[key] = field.value
		elif field is HSlider:
			data[key] = field.value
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
	if app.take_capture.active or app.offline_export.active or app.recorder.state != app.recorder.State.IDLE or app.get_node("Clouds").any_active():
		message.text = "Stop recording, offline rendering and MIDI hail before applying general settings."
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
	app.record_mode.select(int(values.record_mode))
	app.resolution_choice.select(int(values.resolution))
	app.fps_choice.select(int(values.frame_rate))
	var hail = app.get_node("Hail")
	hail.full_ring_out = values.full_ring_out
	hail.quiet_threshold_db = values.quiet_threshold_db
	hail.quiet_hold_seconds = values.quiet_hold_seconds
	var clouds = app.get_node("Clouds")
	clouds.apply_rain({"enabled": values.cloud_rain_enabled, "intensity": values.cloud_rain_intensity, "clock": clouds.rain.clock})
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
			for key in ["ambient_volume", "music_volume"]:
				menus[scope].playback[key] = data[key]
	if menus.has("scene"):
		menus.scene.cloud_rain = {
			"enabled": data.cloud_rain_enabled, "intensity": data.cloud_rain_intensity, "clock": 0.0,
		}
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
