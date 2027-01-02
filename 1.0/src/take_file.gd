extends RefCounted

const MAX_FILE_SIZE := 1024 * 1024 * 1024
const PerformanceTake = preload("res://performance_take.gd")
const Weather = preload("res://weather.gd")
const Hail = preload("res://hail_system.gd")

var data: Dictionary
var audio_path := ""
var cursor := 0
var performance: PerformanceTake
var weather_cursor := 0
var score_camera_cursor := 0


func load_take(path: String, scene: Node, require_audio: bool = true) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "Cannot open take: " + error_string(FileAccess.get_open_error())
	if file.get_length() > MAX_FILE_SIZE:
		return "Take file is larger than 1 GiB."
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
	if require_audio and not FileAccess.file_exists(selected_audio):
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
		for entry in take.weather_track:
			error = Weather.validate_ocean_cascades(entry.state, cascade_count)
			if not error.is_empty():
				return error
	if take.has("score_camera"):
		error = _validate_score_camera(take.score_camera, take.settings)
		if not error.is_empty():
			return error
	if take.has("score_emergence"):
		error = validate_score_emergence(take.score_emergence, take.settings, take.get("score_camera", {}))
		if not error.is_empty():
			return error
	data = take
	audio_path = selected_audio
	cursor = 0
	weather_cursor = 0
	score_camera_cursor = 0
	performance = null
	if take.has("performance"):
		performance = PerformanceTake.new()
		performance.frames = take.performance
		performance.impacts = take.get("impact_events", [])
	return ""


static func validate_score_emergence(events: Variant, settings: Dictionary, camera_track: Dictionary) -> String:
	if not events is Array or events.size() > 10000 or camera_track.get("samples", []).is_empty():
		return "Invalid score emergence track."
	var ids := {}
	for instrument in settings.get("instruments", []):
		ids[instrument.id] = true
	var previous := -1.0
	var last_time: float = camera_track.samples.back().time
	for event in events:
		if not event is Dictionary or not _number(event.get("time"), 0.0, last_time + 0.001) or float(event.time) < previous:
			return "Invalid or unordered score emergence time."
		if not event.get("instrument_id") is String or not ids.has(event.instrument_id) or not _array(event.get("position"), 3, -1000000.0, 1000000.0):
			return "Invalid score emergence instrument or position."
		if not _number(event.get("ripple_clock", 0.0), -86400.0, 0.3):
			return "Invalid score emergence splash timing."
		var error := preload("res://instrument_emergence.gd").validate_settings(event.get("emergence"))
		if not error.is_empty():
			return "Score emergence: " + error
		if event.emergence.state not in ["rising", "lowering", "submerged"]:
			return "Score emergence requires a rise, lower, or submerged preparation state."
		previous = float(event.time)
	return ""


func apply_at(time: float, scene: Node) -> String:
	var hail = scene.get_node("Hail")
	var appearance: Dictionary = data.settings.get("hail_appearance", Hail.APPEARANCE_DEFAULTS)
	if hail.appearance != appearance:
		var appearance_error: String = hail.apply_appearance(appearance)
		if not appearance_error.is_empty():
			return appearance_error
	var samples: Array = data.samples
	if time < float(samples[cursor].time):
		cursor = 0
	while cursor + 1 < samples.size() - 1 and float(samples[cursor + 1].time) < time:
		cursor += 1
	var a: Dictionary = samples[cursor]
	var b: Dictionary = samples[cursor + 1]
	var weight := clampf((time - float(a.time)) / (float(b.time) - float(a.time)), 0.0, 1.0)
	var camera: Camera3D = scene.ocean.get_node("Camera")
	_apply_camera(camera, a, b, weight)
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


func score_camera_error() -> String:
	var track: Dictionary = data.get("score_camera", {})
	if track.is_empty():
		return "This older take contains camera movement without score timing. Capture a new take while the conductor plays." if _camera_moved(data.samples) else ""
	var legacy_loop_warning := false
	if track.issue == "The conductor looped during capture; record one score pass with looping disabled." and track.start != null:
		for cloud in data.settings.get("clouds", []):
			if cloud.id == track.conductor_id and cloud.get("conductor", {}).get("loop", false):
				legacy_loop_warning = true
	if not track.issue.is_empty() and not legacy_loop_warning:
		return "Cannot synchronize the captured camera: " + track.issue
	if track.start == null and _camera_moved(track.samples):
		return "The conductor did not play during capture, so the camera movement cannot be synchronized. Capture a new take while it plays."
	return ""


func apply_score_camera(time: float, camera: Camera3D) -> void:
	var track: Dictionary = data.get("score_camera", {})
	if track.is_empty() or track.start == null:
		return
	var frames: Array = track.samples
	if time < float(frames[score_camera_cursor].time):
		score_camera_cursor = 0
	while score_camera_cursor + 1 < frames.size() and float(frames[score_camera_cursor + 1].time) <= time:
		score_camera_cursor += 1
	var a: Dictionary = frames[score_camera_cursor]
	var b: Dictionary = frames[mini(score_camera_cursor + 1, frames.size() - 1)]
	var weight := 0.0
	if a != b:
		weight = clampf((time - float(a.time)) / (float(b.time) - float(a.time)), 0.0, 1.0)
	_apply_camera(camera, a, b, weight)


func _apply_camera(camera: Camera3D, a: Dictionary, b: Dictionary, weight: float) -> void:
	var pa := Vector3(a.position[0], a.position[1], a.position[2])
	var pb := Vector3(b.position[0], b.position[1], b.position[2])
	var qa := Quaternion(a.rotation[0], a.rotation[1], a.rotation[2], a.rotation[3]).normalized()
	var qb := Quaternion(b.rotation[0], b.rotation[1], b.rotation[2], b.rotation[3]).normalized()
	camera.global_transform = Transform3D(Basis(qa.slerp(qb, weight)), pa.lerp(pb, weight))
	camera.fov = lerpf(a.fov, b.fov, weight)


func _camera_moved(frames: Array) -> bool:
	var first: Dictionary = frames[0]
	var origin := Vector3(first.position[0], first.position[1], first.position[2])
	var rotation := Quaternion(first.rotation[0], first.rotation[1], first.rotation[2], first.rotation[3]).normalized()
	for frame in frames:
		var point := Vector3(frame.position[0], frame.position[1], frame.position[2])
		var orientation := Quaternion(frame.rotation[0], frame.rotation[1], frame.rotation[2], frame.rotation[3]).normalized()
		if origin.distance_squared_to(point) > 0.00000001 or absf(rotation.dot(orientation)) < 0.9999999 or absf(float(first.fov) - float(frame.fov)) > 0.0001:
			return true
	return false


func _validate_score_camera(track: Variant, settings: Dictionary) -> String:
	if not track is Dictionary or not track.has("start") or not track.get("conductor_id") is String or not track.get("issue") is String or track.issue.length() > 1024:
		return "Invalid score camera track."
	var found := false
	for cloud in settings.get("clouds", []):
		if cloud.get("id", "") == track.conductor_id and cloud.get("conductor", {}).get("enabled", false):
			found = true
	if not found or (track.get("start") != null and not _number(track.start, -86400.0, 86400.0)):
		return "Invalid score camera conductor or start time."
	if not track.get("samples") is Array or track.samples.is_empty():
		return "Missing score camera samples."
	var previous := -1.0
	for sample in track.samples:
		if not sample is Dictionary or not _number(sample.get("time"), 0.0, 86400.0) or float(sample.time) <= previous:
			return "Invalid or unordered score camera time."
		if not _array(sample.get("position"), 3, -1000000.0, 1000000.0) or not _array(sample.get("rotation"), 4, -1.001, 1.001) or not _number(sample.get("fov"), 1.0, 179.0):
			return "Invalid score camera sample."
		var rotation := Quaternion(sample.rotation[0], sample.rotation[1], sample.rotation[2], sample.rotation[3])
		if absf(rotation.length_squared() - 1.0) > 0.01:
			return "Invalid score camera rotation."
		previous = float(sample.time)
	if float(track.samples[0].time) != 0.0 or (track.start != null and float(track.start) > previous + 0.000001):
		return "Score camera track does not include its start."
	return ""


static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value)) and float(value) >= minimum and float(value) <= maximum


static func _array(value: Variant, length: int, minimum: float, maximum: float) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != length:
		return false
	for item in value:
		if not _number(item, minimum, maximum):
			return false
	return true
