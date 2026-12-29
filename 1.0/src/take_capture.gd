extends Node

signal status_changed(message: String)

const SettingsFile = preload("res://settings_file.gd")
const TakeFile = preload("res://take_file.gd")
const PerformanceTake = preload("res://performance_take.gd")
const MAX_AUDIO_BYTES := 4294967259
const FLIGHT_SAMPLE_INTERVAL := 1.0 / 60.0

var active := false
var paused := false
var paused_usec := 0
var app: Node
var camera: Camera3D
var flight: Node
var effect: AudioEffectCapture
var audio: FileAccess
var audio_path := ""
var temporary_json := ""
var destination := ""
var sample_rate := 0
var audio_frames := 0
var start_usec := 0
var last_status_second := -1
var settings: Dictionary
var wave_phase: Array = []
var samples: Array = []
var ripple_events: Array = []
var performance: PerformanceTake
var initial_ripples: Dictionary = {}
var weather_track: Array = []
var score_conductor: Node
var score_conductor_settings: Dictionary = {}
var score_camera: Dictionary = {}
var score_time := 0.0
var score_emergence: Array = []
var emergence_connections: Array = []


func start(path: String, scene: Node) -> String:
	if scene.ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview before capture."
	if active:
		return "A take is already being captured."
	if scene.preview_paused:
		return "Resume the preview before capturing a take."
	if not path.to_lower().ends_with(".json"):
		return "Choose a take filename ending in .json."
	if scene.transform_tool != null:
		scene.transform_tool.close_tool()
	var snapshot: Dictionary = SettingsFile.new()._snapshot(scene)
	var error: String = SettingsFile.new()._validate(snapshot, scene)
	if not error.is_empty():
		return "Cannot capture current settings: " + error
	initial_ripples = scene.ripples.capture_state()
	if initial_ripples.has("error"):
		return "Cannot capture ripples: " + initial_ripples.error
	var token := "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var base := path.get_file().get_basename()
	audio_path = path.get_base_dir().path_join("%s-audio-%s.wav" % [base, token])
	temporary_json = path.get_base_dir().path_join(".%s-%s.tmp" % [path.get_file(), token])
	if FileAccess.file_exists(audio_path) or FileAccess.file_exists(temporary_json):
		return "Temporary take files already exist; try again."
	audio = FileAccess.open(audio_path, FileAccess.WRITE)
	if audio == null:
		return "Cannot create take audio: " + error_string(FileAccess.get_open_error())
	var header := PackedByteArray()
	header.resize(44)
	audio.store_buffer(header)
	app = scene
	camera = scene.ocean.get_node("Camera")
	flight = scene.auto_flight
	destination = path
	settings = snapshot
	wave_phase.clear()
	for cascade in scene.ocean.get_node("Water").parameters:
		wave_phase.append(cascade.time)
	samples.clear()
	ripple_events.clear()
	weather_track.clear()
	performance = PerformanceTake.new()
	audio_frames = 0
	last_status_second = -1
	sample_rate = int(AudioServer.get_mix_rate())
	effect = AudioEffectCapture.new()
	effect.buffer_length = 5.0
	AudioServer.add_bus_effect(0, effect)
	effect.clear_buffer()
	start_usec = Time.get_ticks_usec()
	active = true
	paused = false
	paused_usec = 0
	scene.ripples.event_occurred.connect(_ripple_event)
	scene.get_node("Hail").collided.connect(_impact_event)
	scene.weather.changed.connect(_weather_event)
	flight.about_to_start.connect(_flight_transition)
	flight.about_to_stop.connect(_flight_transition)
	_start_score_camera()
	_connect_emergence()
	_capture_until(start_usec)
	performance.capture(0.0, app)
	_weather_event(0.0)
	status_changed.emit("Capturing take 00:00")
	return ""


func _process(_delta: float) -> void:
	if not active or paused:
		return
	var error := _capture_audio()
	if not error.is_empty():
		_abort(error)
		return
	var now := Time.get_ticks_usec()
	var elapsed := float(now - start_usec) / 1000000.0
	_capture_until(now)
	_capture_score_camera(now)
	var seconds := int(elapsed)
	if seconds != last_status_second:
		last_status_second = seconds
		status_changed.emit("Capturing take %02d:%02d" % [seconds / 60, seconds % 60])


func _physics_process(delta: float) -> void:
	if active and not paused:
		performance.capture(float(Time.get_ticks_usec() - start_usec) / 1000000.0, app)
		if not score_camera.is_empty() and not app.preview_paused:
			if not is_instance_valid(score_conductor):
				score_camera.issue = "The conductor was removed during capture."
			elif score_conductor.active and score_conductor.paused and app.get_node("Instruments").objects.any(func(instrument): return instrument.emergence.is_active()):
				score_camera.issue = "An instrument moved while only the conductor was paused; use faithful take replay."
			elif not score_conductor.active or not score_conductor.paused:
				score_time += delta
				if flight.active and flight.ensemble_mode:
					_capture_score_camera(Time.get_ticks_usec())


func stop() -> void:
	if not active:
		return
	var now := paused_usec if paused else Time.get_ticks_usec()
	var duration := float(now - start_usec) / 1000000.0
	var error := ""
	if not paused:
		error = _capture_audio()
		_remove_effect()
	if error.is_empty() and audio_frames == 0:
		error = "No audio was captured."
	if error.is_empty():
		_capture_until(now)
		_capture_score_camera(now)
		performance.capture(duration, app)
		_write_wav_header()
		audio.flush()
		if audio.get_error() != OK or audio.get_length() != 44 + audio_frames * 8:
			error = "Could not finish take audio."
	audio.close()
	audio = null
	active = false
	paused = false
	paused_usec = 0
	_disconnect_flight()
	_disconnect_ripples()
	_disconnect_score_camera()
	if error.is_empty():
		error = PerformanceTake.validate(performance.frames, duration, app, settings)
	if error.is_empty():
		error = PerformanceTake.validate_impacts(performance.impacts, duration, performance.frames)
	if error.is_empty():
		error = preload("res://weather.gd").validate_track(weather_track, duration)
	if error.is_empty():
		var data := {
			"version": 4,
			"duration": duration,
			"audio_file": audio_path.get_file(),
			"settings": settings,
			"wave_phase": wave_phase,
			"samples": samples,
			"ripple_events": ripple_events,
			"initial_ripples": initial_ripples,
			"performance": performance.frames,
			"impact_events": performance.impacts,
			"weather_track": weather_track,
		}
		if not score_camera.is_empty():
			data["score_camera"] = score_camera
			data["score_emergence"] = score_emergence
			error = TakeFile.validate_score_emergence(score_emergence, settings, score_camera)
		# No indentation: it made up about a third of a long take.
		var content := JSON.stringify(data, "", true, true) + "\n"
		var content_size := content.to_utf8_buffer().size()
		if not error.is_empty():
			error = "Cannot save captured emergence: " + error
		elif content_size > TakeFile.MAX_FILE_SIZE:
			error = "Take file exceeds the 1 GiB limit."
		else:
			var file := FileAccess.open(temporary_json, FileAccess.WRITE)
			if file == null:
				error = "Cannot create take file: " + error_string(FileAccess.get_open_error())
			else:
				file.store_string(content)
				file.flush()
				if file.get_error() != OK or file.get_length() != content_size:
					error = "Could not write take file."
				file.close()
		if error.is_empty():
			var result := DirAccess.rename_absolute(temporary_json, destination)
			if result != OK:
				error = "Cannot save take file: " + error_string(result)
	if not error.is_empty():
		error += _cleanup()
		status_changed.emit("Take failed: " + error)
	else:
		status_changed.emit("Saved take %s" % destination.get_file())

func set_paused(value: bool) -> String:
	if not active or paused == value:
		return ""
	if value:
		var error := _capture_audio()
		if not error.is_empty():
			_abort(error)
			return error
		paused_usec = Time.get_ticks_usec()
		_capture_until(paused_usec)
		_capture_score_camera(paused_usec)
		performance.capture(float(paused_usec - start_usec) / 1000000.0, app)
		_remove_effect()
		paused = true
		status_changed.emit("Take capture paused.")
	else:
		start_usec += Time.get_ticks_usec() - paused_usec
		paused_usec = 0
		effect = AudioEffectCapture.new()
		effect.buffer_length = 5.0
		AudioServer.add_bus_effect(0, effect)
		effect.clear_buffer()
		paused = false
		if is_instance_valid(score_conductor) and score_conductor.active and score_camera.get("start") != null:
			score_time = maxf(score_time, float(score_camera.start) + score_conductor.members[0].clock + score_conductor.lead_time)
		_capture_score_camera(Time.get_ticks_usec())
		status_changed.emit("Take capture resumed.")
	return ""


func _start_score_camera() -> void:
	score_camera = {}
	score_conductor = null
	score_conductor_settings = {}
	score_time = 0.0
	score_emergence.clear()
	var index := -1
	for i in settings.get("clouds", []).size():
		if settings.clouds[i].get("conductor", {}).get("enabled", false):
			if index >= 0:
				return
			index = i
	if index < 0:
		return
	score_conductor = app.get_node("Clouds").conductors[index]
	score_conductor_settings = settings.clouds[index].conductor.duplicate(true)
	score_camera = {"conductor_id": settings.clouds[index].id, "start": null, "samples": [], "issue": ""}
	score_conductor.playback_started.connect(_score_started)
	score_conductor.playback_ended.connect(_score_ended)
	_capture_score_camera(start_usec)
	if score_conductor.active:
		_score_started()


func _connect_emergence() -> void:
	if score_camera.is_empty():
		return
	for instrument in app.get_node("Instruments").objects:
		var receiver: Node3D = instrument
		var started := func(_action: String): _record_emergence(receiver)
		var finished := func(_action: String, completed: bool, message: String):
			if not completed:
				score_camera.issue = "Captured instrument emergence was interrupted: " + message
		receiver.emergence.started.connect(started)
		receiver.emergence.finished.connect(finished)
		emergence_connections.append({"node": receiver.emergence, "started": started, "finished": finished})
		if receiver.emergence.is_active():
			_record_emergence(receiver)


func record_canopy_fit(data: Dictionary) -> void:
	if not active:
		return
	for saved in settings.clouds:
		if saved.id == data.id:
			for field in ["position", "size", "rotation"]:
				saved[field] = data[field].duplicate()
			saved.rain_canopy = data.rain_canopy
			saved.natural_canopy = data.get("natural_canopy", false)
			if data.has("canopy_manual_height_offset"):
				saved.canopy_manual_height_offset = data.canopy_manual_height_offset
			else:
				saved.erase("canopy_manual_height_offset")
			return
	score_camera.issue = "A Rain Canopy was added after capture began."


func record_epic_calibration(cloud_id: String, midi: Dictionary) -> void:
	if not active:
		return
	for cloud in settings.clouds:
		if cloud.id == cloud_id and cloud.midi.target == midi.target:
			for key in ["launch_map", "launch_origin", "launch_rotation"]:
				cloud.midi[key] = midi[key]
			return
	score_camera.issue = "A musician cloud or its target changed after capture began."


func _record_emergence(receiver: Node3D) -> void:
	if not active:
		return
	if paused:
		score_camera.issue = "An instrument emerged while capture was paused; use faithful take replay."
		return
	var position := receiver.global_position
	score_emergence.append({"time": score_time, "instrument_id": receiver.instrument_id,
		"position": [position.x, position.y, position.z], "emergence": receiver.emergence.settings_snapshot(),
		"ripple_clock": receiver.emergence.ripple_clock})


func _score_started() -> void:
	if score_camera.is_empty():
		return
	if score_camera.start != null:
		score_camera.issue = "The conductor started more than once during capture."
		return
	var clouds = app.get_node("Clouds")
	var index: int = clouds.find_cloud_index(score_camera.conductor_id)
	if index < 0 or clouds.conductors[index] != score_conductor or JSON.stringify(score_conductor.settings_snapshot()) != JSON.stringify(score_conductor_settings):
		score_camera.issue = "The conductor settings changed after capture began."
		return
	score_camera.start = score_time - (score_conductor.members[0].clock + score_conductor.lead_time)
	if not paused:
		_capture_score_camera(Time.get_ticks_usec())


func _score_ended(completed: bool, message: String) -> void:
	if not completed:
		score_camera.issue = "The conductor stopped during capture: " + message
	elif paused:
		score_camera.issue = "The conductor finished while take capture was paused."


func _capture_score_camera(timestamp: int) -> void:
	if score_camera.is_empty():
		return
	var transform: Transform3D = flight.pose_at_usec(timestamp) if flight.active and flight.paused_usec == 0 else camera.global_transform
	var rotation := transform.basis.get_rotation_quaternion()
	var sample := {
		"time": score_time,
		"position": [transform.origin.x, transform.origin.y, transform.origin.z],
		"rotation": [rotation.x, rotation.y, rotation.z, rotation.w],
		"fov": camera.fov,
	}
	var frames: Array = score_camera.samples
	if not frames.is_empty() and score_time <= float(frames.back().time) + 0.0000001:
		if is_instance_valid(score_conductor) and score_conductor.active and score_conductor.paused and (sample.position != frames.back().position or sample.rotation != frames.back().rotation or sample.fov != frames.back().fov):
			score_camera.issue = "The camera moved while the conductor was paused."
		else:
			frames[frames.size() - 1] = sample
	else:
		frames.append(sample)


func _disconnect_score_camera() -> void:
	for connection in emergence_connections:
		if is_instance_valid(connection.node):
			if connection.node.started.is_connected(connection.started):
				connection.node.started.disconnect(connection.started)
			if connection.node.finished.is_connected(connection.finished):
				connection.node.finished.disconnect(connection.finished)
	emergence_connections.clear()
	if is_instance_valid(score_conductor):
		if score_conductor.playback_started.is_connected(_score_started):
			score_conductor.playback_started.disconnect(_score_started)
		if score_conductor.playback_ended.is_connected(_score_ended):
			score_conductor.playback_ended.disconnect(_score_ended)


func _now_usec() -> int:
	return paused_usec if paused else Time.get_ticks_usec()


func _capture_audio() -> String:
	if effect.get_discarded_frames() > 0:
		return "Audio capture overflowed."
	var count := effect.get_frames_available()
	if count == 0:
		return ""
	if (audio_frames + count) * 8 > MAX_AUDIO_BYTES:
		return "Take audio exceeds the WAV size limit."
	var frames := effect.get_buffer(count)
	var bytes := PackedByteArray()
	bytes.resize(frames.size() * 8)
	for i in frames.size():
		bytes.encode_float(i * 8, frames[i].x)
		bytes.encode_float(i * 8 + 4, frames[i].y)
	var position := audio.get_position()
	audio.store_buffer(bytes)
	if audio.get_error() != OK or audio.get_position() != position + bytes.size():
		return "Could not write take audio."
	audio_frames += frames.size()
	return ""


func _sample(time: float, transform: Transform3D, waves: Array) -> Dictionary:
	var rotation := transform.basis.get_rotation_quaternion()
	return {
		"time": time,
		"position": [transform.origin.x, transform.origin.y, transform.origin.z],
		"rotation": [rotation.x, rotation.y, rotation.z, rotation.w],
		"fov": camera.fov,
		"waves": waves,
	}


func _capture_until(timestamp: int) -> void:
	var time := float(timestamp - start_usec) / 1000000.0
	if not samples.is_empty() and time <= float(samples.back().time):
		return
	var waves := []
	for cascade in app.ocean.get_node("Water").parameters:
		waves.append([cascade.displacement_scale, cascade.foam_amount])
	var flight_moving: bool = flight.active and flight.paused_usec == 0
	var transform: Transform3D = flight.pose_at_usec(timestamp) if flight_moving else camera.global_transform
	if flight_moving and not samples.is_empty():
		var previous: Dictionary = samples.back()
		var sample_time: float = previous.time + FLIGHT_SAMPLE_INTERVAL
		while sample_time < time:
			var weight: float = (sample_time - previous.time) / (time - previous.time)
			var interpolated := []
			for i in waves.size():
				interpolated.append([
					lerpf(previous.waves[i][0], waves[i][0], weight),
					lerpf(previous.waves[i][1], waves[i][1], weight),
				])
			var sample_usec := start_usec + roundi(sample_time * 1000000.0)
			samples.append(_sample(sample_time, flight.pose_at_usec(sample_usec), interpolated))
			sample_time += FLIGHT_SAMPLE_INTERVAL
	samples.append(_sample(time, transform, waves))


func _flight_transition() -> void:
	if active:
		_capture_until(_now_usec())

func _ripple_event(kind: String, position: Vector2, strength: float, radius: float) -> void:
	if active:
		ripple_events.append({
			"time": float(_now_usec() - start_usec) / 1000000.0,
			"kind": kind, "position": [position.x, position.y], "strength": strength, "radius": radius,
		})


func _impact_event(stone: RigidBody3D, receiver: Node3D, note: int) -> void:
	var position := stone.global_position
	performance.impacts.append({
		"time": float(_now_usec() - start_usec) / 1000000.0,
		"hail": stone.get_meta("launch_id"),
		"receiver": "water" if receiver.instrument_id.is_empty() else receiver.instrument_id,
		"type": "water" if receiver.instrument_type.is_empty() else receiver.instrument_type,
		"note": note, "velocity": stone.get_meta("midi_velocity", clampi(roundi(float(stone.get_meta("incoming_speed")) / 12.0 * 127.0), 1, 127)),
		"speed": stone.get_meta("incoming_speed"), "position": [position.x, position.y, position.z],
	})


func _disconnect_ripples() -> void:
	if is_instance_valid(app) and app.ripples.event_occurred.is_connected(_ripple_event):
		app.ripples.event_occurred.disconnect(_ripple_event)
	if is_instance_valid(app) and app.get_node("Hail").collided.is_connected(_impact_event):
		app.get_node("Hail").collided.disconnect(_impact_event)
	if is_instance_valid(app) and app.weather.changed.is_connected(_weather_event):
		app.weather.changed.disconnect(_weather_event)


func _weather_event(at_time: float = -1.0) -> void:
	if not active:
		return
	var time := float(_now_usec() - start_usec) / 1000000.0 if at_time < 0.0 else at_time
	if not weather_track.is_empty() and time == float(weather_track.back().time):
		weather_track.pop_back()
	weather_track.append({"time": time, "state": app.weather.settings_snapshot()})


func _disconnect_flight() -> void:
	if is_instance_valid(flight):
		flight.about_to_start.disconnect(_flight_transition)
		flight.about_to_stop.disconnect(_flight_transition)


func _write_wav_header() -> void:
	audio.seek(0)
	audio.store_buffer("RIFF".to_ascii_buffer())
	audio.store_32(36 + audio_frames * 8)
	audio.store_buffer("WAVEfmt ".to_ascii_buffer())
	audio.store_32(16)
	audio.store_16(3)
	audio.store_16(2)
	audio.store_32(sample_rate)
	audio.store_32(sample_rate * 8)
	audio.store_16(8)
	audio.store_16(32)
	audio.store_buffer("data".to_ascii_buffer())
	audio.store_32(audio_frames * 8)


func _remove_effect() -> void:
	for index in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, index) == effect:
			AudioServer.remove_bus_effect(0, index)
			break
	effect = null


func _abort(message: String) -> void:
	var errors := discard()
	status_changed.emit("Take failed: " + message + errors)


# Ends the capture without saving anything.
func discard() -> String:
	_remove_effect()
	active = false
	paused = false
	paused_usec = 0
	_disconnect_flight()
	_disconnect_ripples()
	_disconnect_score_camera()
	audio.close()
	audio = null
	return _cleanup()


func _cleanup() -> String:
	var errors := ""
	for path in [audio_path, temporary_json]:
		if not path.is_empty() and FileAccess.file_exists(path):
			var result := DirAccess.remove_absolute(path)
			if result != OK:
				errors += " Cannot remove %s: %s" % [path, error_string(result)]
	return errors


func _exit_tree() -> void:
	if active:
		stop()
