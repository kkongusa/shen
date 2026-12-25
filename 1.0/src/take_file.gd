extends RefCounted

const MAX_FILE_SIZE := 128 * 1024 * 1024
const PerformanceTake = preload("res://performance_take.gd")
const Weather = preload("res://weather.gd")

var data: Dictionary
var audio_path := ""
var cursor := 0
var performance: PerformanceTake
var weather_cursor := 0


func load_take(path: String, scene: Node) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "Cannot open take: " + error_string(FileAccess.get_open_error())
	if file.get_length() > MAX_FILE_SIZE:
		return "Take file is larger than 128 MiB."
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		return "Invalid take JSON on line %d: %s" % [parser.get_error_line(), parser.get_error_message()]
	if typeof(parser.data) != TYPE_DICTIONARY:
		return "Take must be a JSON object."
	var take: Dictionary = parser.data
	if (take.get("version") != 1 and take.get("version") != 2 and take.get("version") != 3 and take.get("version") != 4) or not _number(take.get("duration"), 0.001, 86400.0):
		return "Invalid take version or duration."
	if take.version >= 2 and (not take.has("performance") or not take.has("initial_ripples")):
		return "Missing live performance or initial ripple state."
	if typeof(take.get("settings")) != TYPE_DICTIONARY:
		return "Take settings are missing."
	var error: String = preload("res://settings_file.gd").new()._validate(take.settings, scene)
	if not error.is_empty():
		return "Invalid take settings: " + error
	if typeof(take.get("audio_file")) != TYPE_STRING or take.audio_file.is_empty() or take.audio_file != take.audio_file.get_file() or take.audio_file in [".", ".."]:
		return "Invalid take audio filename."
	var selected_audio: String = path.get_base_dir().path_join(take.audio_file)
	if not FileAccess.file_exists(selected_audio):
		return "Take audio file is missing: " + selected_audio
	if typeof(take.get("samples")) != TYPE_ARRAY or take.samples.size() < 2:
		return "Take must contain at least two samples."
	var cascade_count: int = scene.ocean.get_node("Water").parameters.size()
	if not _array(take.get("wave_phase"), cascade_count, -1000000000.0, 1000000000.0):
		return "Invalid initial wave phase."
	var previous_time := -1.0
	for sample in take.samples:
		if typeof(sample) != TYPE_DICTIONARY or not _number(sample.get("time"), 0.0, float(take.duration)) or float(sample.time) <= previous_time:
			return "Invalid or unordered take sample time."
		if not _array(sample.get("position"), 3, -1000000.0, 1000000.0) or not _array(sample.get("rotation"), 4, -1.001, 1.001) or not _number(sample.get("fov"), 1.0, 179.0):
			return "Invalid camera sample."
		var rotation := Quaternion(sample.rotation[0], sample.rotation[1], sample.rotation[2], sample.rotation[3])
		if absf(rotation.length_squared() - 1.0) > 0.01:
			return "Invalid camera rotation."
		if typeof(sample.get("waves")) != TYPE_ARRAY or sample.waves.size() != cascade_count:
			return "Invalid wave sample."
		for wave in sample.waves:
			if not _array(wave, 2, 0.0, 100.0):
				return "Invalid wave values."
		previous_time = float(sample.time)
	if float(take.samples[0].time) != 0.0 or absf(previous_time - float(take.duration)) > 0.001:
		return "Take samples do not span its duration."
	if take.has("ripple_events"):
		if typeof(take.ripple_events) != TYPE_ARRAY:
			return "Invalid ripple events."
		if not take.ripple_events.is_empty() and not take.settings.get("ripples", {}).get("enabled", false) and not take.has("performance"):
			return "Ripple events require enabled ripples."
		previous_time = -1.0
		for event in take.ripple_events:
			if typeof(event) != TYPE_DICTIONARY or not _number(event.get("time"), 0.0, float(take.duration)) or float(event.time) < previous_time:
				return "Invalid or unordered ripple event time."
			if event.get("kind") not in ["drop", "impact", "splash"] or not _array(event.get("position"), 2, -1000000.0, 1000000.0):
				return "Invalid ripple event."
			if not _number(event.get("strength"), 0.05, 2.0) or not _number(event.get("radius"), 0.25, 3.0):
				return "Invalid ripple impact parameters."
			previous_time = float(event.time)
	if take.has("performance"):
		error = PerformanceTake.validate(take.performance, float(take.duration), scene, take.settings)
		if not error.is_empty():
			return error
	if take.has("initial_ripples"):
		error = preload("res://ripples.gd").validate_state(take.initial_ripples)
		if not error.is_empty():
			return error
	if take.version >= 3 or take.has("impact_events"):
		error = PerformanceTake.validate_impacts(take.get("impact_events"), float(take.duration), take.get("performance", []))
		if not error.is_empty():
			return error
	if take.version >= 4 or take.has("weather_track"):
		error = Weather.validate_track(take.get("weather_track"), float(take.duration))
		if not error.is_empty():
			return error
	data = take
	audio_path = selected_audio
	cursor = 0
	weather_cursor = 0
	performance = null
	if take.has("performance"):
		performance = PerformanceTake.new()
		performance.frames = take.performance
		performance.impacts = take.get("impact_events", [])
	return ""


func apply_at(time: float, scene: Node) -> String:
	var samples: Array = data.samples
	if time < float(samples[cursor].time):
		cursor = 0
	while cursor + 1 < samples.size() - 1 and float(samples[cursor + 1].time) < time:
		cursor += 1
	var a: Dictionary = samples[cursor]
	var b: Dictionary = samples[cursor + 1]
	var weight := clampf((time - float(a.time)) / (float(b.time) - float(a.time)), 0.0, 1.0)
	var pa := Vector3(a.position[0], a.position[1], a.position[2])
	var pb := Vector3(b.position[0], b.position[1], b.position[2])
	var qa := Quaternion(a.rotation[0], a.rotation[1], a.rotation[2], a.rotation[3]).normalized()
	var qb := Quaternion(b.rotation[0], b.rotation[1], b.rotation[2], b.rotation[3]).normalized()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	camera.global_transform = Transform3D(Basis(qa.slerp(qb, weight)), pa.lerp(pb, weight))
	camera.fov = lerpf(a.fov, b.fov, weight)
	var cascades = scene.ocean.get_node("Water").parameters
	for i in cascades.size():
		var displacement := lerpf(a.waves[i][0], b.waves[i][0], weight)
		var foam := lerpf(a.waves[i][1], b.waves[i][1], weight)
		if cascades[i].displacement_scale != displacement:
			cascades[i].displacement_scale = displacement
		if cascades[i].foam_amount != foam:
			cascades[i].foam_amount = foam
	var error := performance.apply_at(time, scene) if performance != null else ""
	if not error.is_empty():
		return error
	if data.settings.has("cloud_rain"):
		scene.get_node("Clouds").set_rain_time(float(data.settings.cloud_rain.clock) + time)
	if data.has("weather_track"):
		if time < float(data.weather_track[weather_cursor].time):
			weather_cursor = 0
		while weather_cursor + 1 < data.weather_track.size() and float(data.weather_track[weather_cursor + 1].time) <= time:
			weather_cursor += 1
		var entry: Dictionary = data.weather_track[weather_cursor]
		error = scene.weather.restore_settings(entry.state, true, maxf(0.0, time - float(entry.time)))
		if not error.is_empty():
			return error
	scene.bonfire.render_frame()
	scene.swarm.render_frame()
	scene.torches.render_frame()
	return ""


func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value)) and float(value) >= minimum and float(value) <= maximum


func _array(value: Variant, length: int, minimum: float, maximum: float) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != length:
		return false
	for item in value:
		if not _number(item, minimum, maximum):
			return false
	return true
