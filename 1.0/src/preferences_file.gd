extends RefCounted

const StarSky = preload("res://star_sky.gd")
const MAX_CLOUD_RAIN_DROPS := 262144

const DEFAULTS := {
	"midi_directory": "", "audio_directory": "", "output_directory": "",
	"scene_file": "", "load_scene_on_start": false,
	"ui_scale": 1.0, "ambient_volume": 0.1, "music_volume": 1.0, "hail_water_volume": 0.7,
	"hail_color": [0.8, 0.93, 1.0], "hail_brightness": 0.0, "hail_size": 1.0, "hail_comet": false,
	"cloud_footprint_percent": 120.0,
	"auto_adjust_instrument_clouds": true,
	"record_mode": 0, "resolution": 2, "frame_rate": 2,
	"pause_audio": true, "pause_capture": true, "pause_export": true,
	"respect_note_length": true,
	"full_ring_out": false, "quiet_threshold_db": -60.0, "quiet_hold_seconds": 0.15,
	"cloud_rain_enabled": false, "cloud_rain_intensity": 50.0,
	"cloud_rain_max_drops": 4096,
	"cloud_rain_color": [0.55, 0.82, 0.92], "cloud_rain_opacity": 0.4,
	"cloud_rain_sound": false, "cloud_rain_volume": 0.4, "cloud_rain_idle_canopy": false,
	"stars_enabled": false, "stars_mode": 0, "stars_latitude": 0.0, "stars_longitude": 0.0,
	"stars_utc": "2026-01-01T00:00:00Z", "stars_animate": false,
	"stars_brightness": 1.0, "stars_threshold": 0.0, "stars_twinkle": 0.5,
}
const MENU_SCOPES := ["scene", "main", "ocean", "mood", "island", "island_objects", "flight", "ripples", "instruments", "clouds", "bonfire", "swarm", "torches", "signs"]
const RANGES := {
	"ui_scale": [0.6, 1.4, 0.1], "ambient_volume": [0.0, 1.0, 0.01],
	"music_volume": [0.0, 1.0, 0.01],
	"hail_water_volume": [0.0, 1.0, 0.01],
	"hail_brightness": [0.0, 16.0, 0.01], "hail_size": [0.25, 10.0, 0.05],
	"cloud_footprint_percent": [100.0, 200.0, 1.0],
	"record_mode": [0, 1, 1], "resolution": [0, 4, 1], "frame_rate": [0, 2, 1],
	"quiet_threshold_db": [-90.0, -20.0, 1.0], "quiet_hold_seconds": [0.05, 2.0, 0.05],
	"cloud_rain_intensity": [1.0, 100.0, 1.0],
	"cloud_rain_max_drops": [1, MAX_CLOUD_RAIN_DROPS, 1],
	"cloud_rain_opacity": [0.0, 1.0, 0.01],
	"cloud_rain_volume": [0.0, 1.0, 0.01],
	"stars_mode": [0, 1, 1], "stars_latitude": [-90.0, 90.0, 0.01],
	"stars_longitude": [-180.0, 180.0, 0.01], "stars_brightness": [0.0, 5.0, 0.01],
	"stars_threshold": [0.0, 100.0, 1.0], "stars_twinkle": [0.0, 1.0, 0.01],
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
			if key == "cloud_rain_max_drops" and float(value) != floorf(float(value)):
				return "Rain drop limit must be a whole number."
			if value < bounds[0] or value > bounds[1] or not is_equal_approx(float(value), snappedf(float(value), float(bounds[2]))):
				return "Preference is outside its supported range or step: " + key
		elif key in ["cloud_rain_color", "hail_color"]:
			if not valid_color(value):
				return "Invalid color preference: " + key
		elif DEFAULTS[key] is bool:
			if not value is bool:
				return "Invalid checkbox preference: " + key
		elif key == "stars_utc":
			if not StarSky.valid_utc(value):
				return "Use a valid UTC date and time in YYYY-MM-DDTHH:MM:SSZ format (1900-2100)."
		else:
			if not value is String or ("\n" in value) or ("\r" in value):
				return "Invalid path preference: " + key
			if not value.is_empty():
				if not value.is_absolute_path() or value.begins_with("res://") or value.begins_with("user://"):
					return "Use an absolute filesystem path for " + key
				if key == "scene_file":
					if value.get_extension().to_lower() != "json":
						return "Invalid file extension for " + key
					if check_paths and not FileAccess.file_exists(value):
						return "Default file not found: " + value
				elif check_paths and not DirAccess.dir_exists_absolute(value):
					return "Folder not found: " + value
	if values.load_scene_on_start and values.scene_file.is_empty():
		return "Choose a scene JSON file before enabling startup import."
	return ""


static func valid_color(value: Variant) -> bool:
	if not value is Array or value.size() != 3:
		return false
	for component in value:
		if not (component is float or component is int) or not is_finite(float(component)) or component < 0.0 or component > 1.0:
			return false
	return true


func validate_menus(menus: Dictionary) -> String:
	for scope in menus:
		if scope not in MENU_SCOPES:
			return "Unknown saved menu: " + str(scope)
		if scope in ["clouds", "instruments", "torches", "signs"]:
			if not menus[scope] is Array:
				return "Invalid saved %s defaults." % scope
		elif not menus[scope] is Dictionary:
			return "Invalid saved menu defaults: " + scope
		elif scope == "scene" and not menus[scope].get("playback") is Dictionary:
			return "Saved scene defaults require playback settings."
		elif scope == "main" and (not menus[scope].get("playback") is Dictionary or (menus[scope].has("ocean") and not menus[scope].ocean is Dictionary)):
			return "Saved main defaults require playback and valid optional ocean settings."
	return ""


func load_preferences(path: String) -> Dictionary:
	var values := DEFAULTS.duplicate()
	if not FileAccess.file_exists(path):
		return {"values": values, "menus": {}}
	var config := ConfigFile.new()
	var error := config.load(path)
	if error != OK:
		return {"error": "Cannot read preferences: " + error_string(error)}
	if config.get_value("general", "version", 0) != 2:
		return {"error": "Unsupported preferences version. Save fresh defaults for instrument instances."}
	for key in DEFAULTS:
		values[key] = config.get_value("defaults", key, DEFAULTS[key])
	var message := validate(values, false)
	if not message.is_empty():
		return {"error": message}
	var menus: Variant = config.get_value("general", "menus", {})
	if not menus is Dictionary:
		return {"error": "Invalid saved menu defaults."}
	for scope in ["scene", "swarm", "torches", "signs", "island_objects"]:
		if menus.get(scope) is String:
			var parser := JSON.new()
			if parser.parse(menus[scope]) != OK:
				return {"error": "Invalid saved %s JSON: " % scope + parser.get_error_message()}
			menus[scope] = parser.data
	message = validate_menus(menus)
	return {"values": values, "menus": menus} if message.is_empty() else {"error": message}


func save_preferences(path: String, values: Dictionary, menus: Dictionary = {}) -> String:
	var message := validate(values)
	if message.is_empty():
		message = validate_menus(menus)
	if not message.is_empty():
		return message
	var config := ConfigFile.new()
	config.set_value("general", "version", 2)
	var stored_menus := menus.duplicate()
	# Native ConfigFile formatting rounds transforms and interrupted-flight anchors.
	for scope in ["scene", "swarm", "torches", "signs", "island_objects"]:
		if stored_menus.has(scope):
			stored_menus[scope] = JSON.stringify(stored_menus[scope], "", true, true)
	config.set_value("general", "menus", stored_menus)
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
