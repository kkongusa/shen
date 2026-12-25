extends RefCounted

const DEFAULTS := {
	"enabled": false, "mode": 0, "latitude": 0.0, "longitude": 0.0,
	"utc": "2026-01-01T00:00:00Z", "animate": false, "elapsed": 0.0,
	"brightness": 1.0, "threshold": 0.0, "twinkle": 0.5,
}
const RANGES := {
	"mode": [0.0, 1.0], "latitude": [-90.0, 90.0], "longitude": [-180.0, 180.0],
	"elapsed": [0.0, 1000000000.0], "brightness": [0.0, 5.0],
	"threshold": [0.0, 100.0], "twinkle": [0.0, 1.0],
}


static func from_preferences(values: Dictionary) -> Dictionary:
	var result := DEFAULTS.duplicate()
	for key in DEFAULTS:
		if key != "elapsed":
			result[key] = values["stars_" + key]
	return result


static func validate(data: Variant) -> String:
	if not data is Dictionary or not data.get("enabled") is bool or not data.get("animate") is bool:
		return "Invalid star enablement or motion setting."
	for key in RANGES:
		var value: Variant = data.get(key, DEFAULTS.threshold if key == "threshold" else null)
		var limits: Array = RANGES[key]
		if not (value is int or value is float) or not is_finite(float(value)) or value < limits[0] or value > limits[1]:
			return "Invalid stars " + key + "."
	if data.mode != floorf(data.mode):
		return "Invalid star rendering mode."
	if not valid_utc(data.get("utc")):
		return "Use a valid UTC date and time in YYYY-MM-DDTHH:MM:SSZ format (1900-2100)."
	return ""


static func valid_utc(value: Variant) -> bool:
	if not value is String or value.length() != 20:
		return false
	for index in [4, 7, 10, 13, 16, 19]:
		if value[index] != {4: "-", 7: "-", 10: "T", 13: ":", 16: ":", 19: "Z"}[index]:
			return false
	for index in [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 14, 15, 17, 18]:
		if value.unicode_at(index) < 48 or value.unicode_at(index) > 57:
			return false
	var year := int(value.substr(0, 4))
	var month := int(value.substr(5, 2))
	var day := int(value.substr(8, 2))
	var hour := int(value.substr(11, 2))
	var minute := int(value.substr(14, 2))
	var second := int(value.substr(17, 2))
	if year < 1900 or year > 2100 or month < 1 or month > 12 or hour > 23 or minute > 59 or second > 59:
		return false
	var days := [31, 29 if year % 4 == 0 and (year % 100 != 0 or year % 400 == 0) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	return day >= 1 and day <= days[month - 1]


static func sidereal_radians(data: Dictionary) -> float:
	var seconds := Time.get_unix_time_from_datetime_string(data.utc.substr(0, 19)) + float(data.elapsed)
	var days := seconds / 86400.0 + 2440587.5 - 2451545.0
	var centuries := days / 36525.0
	var degrees := 280.46061837 + 360.98564736629 * days + 0.000387933 * centuries * centuries - centuries * centuries * centuries / 38710000.0
	return deg_to_rad(fposmod(degrees + float(data.longitude), 360.0))
