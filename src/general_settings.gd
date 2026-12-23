extends Button

const PreferencesFile = preload("res://preferences_file.gd")
const SettingsFile = preload("res://settings_file.gd")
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
	_choice(defaults, "sound_bank", "Mallet instrument", ["Xylophone", "Marimba"])
	_check(defaults, "instrument_enabled", "Enable instrument by default")
	_number(defaults, "instrument_volume", "Mallet volume (0-1)", 0, 1, 0.01)
	_number(defaults, "drop_height", "Manual instrument drop height (m)", 0.5, 8, 0.5)
	_check(defaults, "note_labels", "Show instrument note labels")
	var recording := _tab(tabs, "Recording")
	_choice(recording, "record_mode", "Default recording mode", ["Real time", "Offline"])
	_choice(recording, "resolution", "Offline resolution", ["854 x 480", "1280 x 720", "1920 x 1080", "3840 x 2160", "7680 x 4320"])
	_choice(recording, "frame_rate", "Offline frame rate", ["24 fps", "30 fps", "60 fps"])
	_note(recording, "These set the existing recording controls, not live capture quality.\nReal-time recordings continue to use the viewport size and timing.")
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
		elif field is OptionButton:
			field.select(int(data[key]))
		elif field is CheckBox:
			field.button_pressed = data[key]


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
		elif field is OptionButton:
			data[key] = field.selected
		elif field is CheckBox:
			data[key] = field.button_pressed
	return data


func _browse(key: String) -> void:
	picker_field = key
	var is_file := key in ["scene_file", "score_file"]
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE if is_file else FileDialog.FILE_MODE_OPEN_DIR
	picker.filters = PackedStringArray(["*.json ; Scene settings JSON"]) if key == "scene_file" else PackedStringArray(["*.mid, *.midi ; MIDI score"]) if key == "score_file" else PackedStringArray()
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
	_sync_main_volumes(draft_menus, data)
	var error := preferences.save_preferences(app.preferences_path, data, draft_menus)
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
	var warnings := apply_defaults(false)
	if values.load_scene_on_start:
		var error: String = app.SettingsFile.new().import_settings(app, values.scene_file)
		if not error.is_empty():
			warnings += ("\n" if not warnings.is_empty() else "") + "Startup scene import failed: " + error
	for warning in [_restore_menus(), _apply_instrument_defaults()]:
		if not warning.is_empty():
			warnings += ("\n" if not warnings.is_empty() else "") + warning
	if not warnings.is_empty():
		app.status.text = warnings


func apply_defaults(restore_instrument: bool = true) -> String:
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
	app._update_recording_controls()
	if restore_instrument:
		var error := _apply_instrument_defaults()
		if not error.is_empty():
			warnings.append(error)
	return "\n".join(warnings)


func _apply_instrument_defaults() -> String:
	var warnings: Array[String] = []
	app.xylophone.sound_bank = int(values.sound_bank)
	app.xylophone.drop_height = values.drop_height
	app.xylophone.set_volume(values.instrument_volume)
	app.xylophone.set_note_labels_visible(values.note_labels)
	var controls = app.xylophone_controls
	controls.sound.select(int(values.sound_bank))
	controls.height.set_value_no_signal(values.drop_height)
	controls.volume.set_value_no_signal(values.instrument_volume)
	controls.show_labels.set_pressed_no_signal(values.note_labels)
	var error: String = app.xylophone.set_enabled(values.instrument_enabled)
	if not error.is_empty():
		warnings.append("Default instrument: " + error)
	if values.drum_enabled:
		error = app.xylophone.set_receiver_kind(true)
		if not error.is_empty():
			warnings.append("Default drum: " + error)
	else:
		app.get_node("Drum").set_enabled(false)
	if not values.instrument_rotation.is_empty():
		app.xylophone.global_rotation = Vector3(values.instrument_rotation[0], values.instrument_rotation[1], values.instrument_rotation[2])
	var receiver_position: Vector3 = app.xylophone.global_position
	if not values.instrument_position.is_empty():
		receiver_position = Vector3(values.instrument_position[0], values.instrument_position[1], values.instrument_position[2])
	app.xylophone.move_receiver(receiver_position)
	error = _migrate_cloud_midi()
	if not error.is_empty():
		warnings.append("Default cloud MIDI: " + error)
	controls.enabled.set_pressed_no_signal(app.xylophone.enabled)
	controls.octaves.select(int(values.octave))
	controls._fill_notes()
	controls.notes.select(controls.notes.get_item_index(int(values.note) - app.xylophone.FIRST_NOTE))
	controls.update_controls()
	var cloud_errors: String = app.get_node("Clouds").take_restore_errors()
	if not cloud_errors.is_empty():
		warnings.append(cloud_errors)
	return "\n".join(warnings)


func _migrate_cloud_midi() -> String:
	if values.score_file.is_empty() and values.hail_cloud.is_empty():
		return ""
	var manager = app.get_node("Clouds")
	var selected := -1
	for index in manager.configurations.size():
		if manager.configurations[index].id == values.hail_cloud:
			selected = index
			break
	if selected < 0 and not values.hail_cloud.is_empty():
		return "Saved hail cloud unavailable. Restore its Clouds defaults or choose another cloud."
	var created := selected < 0
	if created:
		selected = manager.create_cloud()
		if selected < 0:
			return "Cannot migrate MIDI defaults: cloud limit reached."
	var score = manager.emitters[selected]
	var error := ""
	if score.get_meta("legacy_midi"):
		error = score.apply_settings({
			"target": "xylophone", "file": values.score_file, "include_percussion": values.include_percussion,
			"loop": values.midi_loop, "custom_silence": values.custom_silence,
			"silence_before": values.silence_before, "silence_after": values.silence_after,
			"ignore_velocity": values.ignore_midi_velocity, "drop_height": values.drop_height,
		})
		score.set_meta("legacy_midi", false)
		if created and app.xylophone.enabled:
			var placement_error: String = score.place_above_target()
			if not placement_error.is_empty():
				error += ("\n" if not error.is_empty() else "") + placement_error
		menu_defaults.clouds = manager.settings_snapshot()
	for key in ["score_file", "hail_cloud", "include_percussion", "midi_loop", "custom_silence", "silence_before", "silence_after", "ignore_midi_velocity"]:
		values[key] = PreferencesFile.DEFAULTS[key]
	app.cloud_controls._select(selected)
	return error


func install_default_buttons() -> void:
	_inline_button(app.get_node("Controls/Panel/Layout/Header"), "main")
	_inline_button(app.mood.get_node("Brightness"), "mood")
	var windows := {
		"island": app.island_controls.advanced,
		"flight": app.flight_controls.options,
		"ripples": app.ripple_controls.dialog,
		"clouds": app.cloud_controls.dialog,
		"instrument": app.xylophone_controls.dialog,
		"recording": app.offline_options,
		"island_assets": app.island_controls.asset_gallery,
	}
	for scope in windows:
		var window: AcceptDialog = windows[scope]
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
	button.tooltip_text = "Save ocean parameters, music selection, audio volumes and wave response. Other menus are saved separately." if scope == "main" else "Save sky, mood, colors and sun brightness for the next launch."
	parent.add_child(button)
	default_buttons[scope] = button
	button.pressed.connect(func(): save_menu(scope, button))


func _sync_main_volumes(menus: Dictionary, data: Dictionary) -> void:
	if menus.has("main"):
		for key in ["ambient_volume", "music_volume"]:
			menus.main.playback[key] = data[key]


func _overlay(snapshot: Dictionary, scope: String, data: Variant) -> Dictionary:
	var result := snapshot.duplicate(true)
	if scope == "main":
		result.playback = data.get("playback", {})
		result.ocean = data.get("ocean", {})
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
	elif scope == "instrument":
		data.merge({
			"sound_bank": app.xylophone.sound_bank, "instrument_volume": app.xylophone.volume,
			"drop_height": app.xylophone.drop_height, "note_labels": app.xylophone.note_labels_visible,
			"instrument_enabled": app.xylophone.enabled,
			"instrument_position": [app.xylophone.global_position.x, app.xylophone.global_position.y, app.xylophone.global_position.z],
			"instrument_rotation": [app.xylophone.global_rotation.x, app.xylophone.global_rotation.y, app.xylophone.global_rotation.z],
			"drum_enabled": app.get_node("Drum").enabled,
			"octave": app.xylophone_controls.octaves.get_selected_id(),
			"note": app.xylophone_controls.notes.get_selected_id() + app.xylophone.FIRST_NOTE,
		}, true)
	elif scope == "recording":
		data.record_mode = app.record_mode.selected
		data.resolution = app.resolution_choice.selected
		data.frame_rate = app.fps_choice.selected
	else:
		if scope == "island_assets":
			scope = "island"
		var settings := SettingsFile.new()
		var snapshot: Dictionary = settings._snapshot(app)
		var selection: Variant
		if scope == "main":
			selection = {"playback": snapshot.playback, "ocean": snapshot.ocean}
		elif scope == "island":
			selection = app.island_controls.defaults_snapshot()
		else:
			selection = snapshot[scope]
		error = settings._validate(_overlay(snapshot, scope, selection), app)
		if error.is_empty():
			menus[scope] = selection
			if scope == "main":
				data.ambient_volume = app.ambient_volume_slider.value
				data.music_volume = app.music_volume_slider.value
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
		if error.is_empty() and scope == "main":
			next_midi = app.MidiFile.new().load_file(candidate.playback.midi_path) if not candidate.playback.midi_path.is_empty() else {}
			next_audio = app.WavFile.new().load_file(candidate.playback.audio_path) if not candidate.playback.audio_path.is_empty() else {}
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
