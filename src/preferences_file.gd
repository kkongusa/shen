extends RefCounted

const DEFAULTS := {
	"midi_directory": "", "audio_directory": "", "output_directory": "",
	"scene_file": "", "load_scene_on_start": false,
	"ui_scale": 1.0, "ambient_volume": 0.1, "music_volume": 1.0,
	"sound_bank": 0, "instrument_volume": 0.7, "drop_height": 4.0,
	"note_labels": true, "record_mode": 0, "resolution": 2, "frame_rate": 2,
	"instrument_enabled": false, "include_percussion": false, "score_file": "",
	"octave": 4, "note": 60,
	"midi_loop": false, "custom_silence": false, "silence_before": 0.0, "silence_after": 0.0,
	"hail_cloud": "",
	"ignore_midi_velocity": false,
	"instrument_position": [], "instrument_rotation": [], "drum_enabled": false,
}
const MENU_SCOPES := ["main", "mood", "island", "flight", "ripples", "clouds"]
const RANGES := {
	"ui_scale": [0.6, 1.4, 0.1], "ambient_volume": [0.0, 1.0, 0.01],
	"music_volume": [0.0, 1.0, 0.01], "sound_bank": [0, 1, 1],
	"instrument_volume": [0.0, 1.0, 0.01], "drop_height": [0.5, 8.0, 0.5],
	"record_mode": [0, 1, 1], "resolution": [0, 4, 1], "frame_rate": [0, 2, 1],
	"octave": [0, 8, 1], "note": [21, 108, 1],
	"silence_before": [0.0, 3600.0, 0.1], "silence_after": [0.0, 3600.0, 0.1],
}


func validate(values: Dictionary, check_paths: bool = true) -> String:
	for key in DEFAULTS:
		if not values.has(key):
			return "Missing preference: " + key
		var value: Variant = values[key]
		if RANGES.has(key):
			var bounds: Array = RANGES[key]
			if not (value is float or value is int) or not is_finite(float(value)):
				return "Invalid numeric preference: " + key
			if value < bounds[0] or value > bounds[1] or not is_equal_approx(float(value), snappedf(float(value), float(bounds[2]))):
				return "Preference is outside its supported range or step: " + key
		elif DEFAULTS[key] is bool:
			if not value is bool:
				return "Invalid checkbox preference: " + key
		elif key in ["instrument_position", "instrument_rotation"]:
			if not value is Array or (not value.is_empty() and value.size() != 3):
				return "Invalid receiver pose: " + key
			for coordinate in value:
				if not (coordinate is float or coordinate is int) or not is_finite(float(coordinate)) or absf(float(coordinate)) > 1000000.0:
					return "Invalid receiver pose: " + key
		elif key == "hail_cloud":
			if not value is String or value.length() > 64 or "\n" in value or "\r" in value:
				return "Invalid saved hail cloud identity."
		else:
			if not value is String or ("\n" in value) or ("\r" in value):
				return "Invalid path preference: " + key
			if not value.is_empty():
				if not value.is_absolute_path() or value.begins_with("res://") or value.begins_with("user://"):
					return "Use an absolute filesystem path for " + key
				if key in ["scene_file", "score_file"]:
					var extensions := ["json"] if key == "scene_file" else ["mid", "midi"]
					if value.get_extension().to_lower() not in extensions:
						return "Invalid file extension for " + key
					if check_paths and not FileAccess.file_exists(value):
						return "Default file not found: " + value
				elif check_paths and not DirAccess.dir_exists_absolute(value):
					return "Folder not found: " + value
	if values.load_scene_on_start and values.scene_file.is_empty():
		return "Choose a scene JSON file before enabling startup import."
	if int(values.note) / 12 - 1 != int(values.octave):
		return "The default note must be in the selected octave."
	return ""


func validate_menus(menus: Dictionary) -> String:
	for scope in menus:
		if scope not in MENU_SCOPES:
			return "Unknown saved menu: " + str(scope)
		if scope == "clouds":
			if not menus[scope] is Array:
				return "Invalid saved cloud defaults."
		elif not menus[scope] is Dictionary:
			return "Invalid saved menu defaults: " + scope
		elif scope == "main" and (not menus[scope].get("playback") is Dictionary or not menus[scope].get("ocean") is Dictionary):
			return "Saved main defaults require playback and ocean settings."
	return ""


func load_preferences(path: String) -> Dictionary:
	var values := DEFAULTS.duplicate()
	if not FileAccess.file_exists(path):
		return {"values": values, "menus": {}}
	var config := ConfigFile.new()
	var error := config.load(path)
	if error != OK:
		return {"error": "Cannot read preferences: " + error_string(error)}
	if config.get_value("general", "version", 0) != 1:
		return {"error": "Unsupported preferences version."}
	for key in DEFAULTS:
		values[key] = config.get_value("defaults", key, DEFAULTS[key])
	var message := validate(values, false)
	if not message.is_empty():
		return {"error": message}
	var menus: Variant = config.get_value("general", "menus", {})
	if not menus is Dictionary:
		return {"error": "Invalid saved menu defaults."}
	message = validate_menus(menus)
	return {"values": values, "menus": menus} if message.is_empty() else {"error": message}


func save_preferences(path: String, values: Dictionary, menus: Dictionary = {}) -> String:
	var message := validate(values)
	if message.is_empty():
		message = validate_menus(menus)
	if not message.is_empty():
		return message
	var config := ConfigFile.new()
	config.set_value("general", "version", 1)
	config.set_value("general", "menus", menus)
	for key in DEFAULTS:
		config.set_value("defaults", key, values[key])
	var temporary := path + ".tmp-%d" % OS.get_process_id()
	var error := config.save(temporary)
	if error == OK:
		error = DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(path))
	if error != OK:
		if FileAccess.file_exists(temporary):
			DirAccess.remove_absolute(temporary)
		return "Cannot save preferences: " + error_string(error)
	return ""
