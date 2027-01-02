extends "res://impact_receiver.gd"

const Model = preload("res://saxophone_model.gd")
const DetailedModel = preload("res://saxophone_detailed_model.gd")
const MODELS := {"prototype-v1": Model, "detailed-v1": DetailedModel}
const MODEL_NAMES := {"prototype-v1": "Original prototype", "detailed-v1": "Detailed brass (120% size)"}
const FIRST_NOTE := Model.FIRST_NOTE
const LAST_NOTE := Model.LAST_NOTE
const NOTE_COUNT := Model.NOTE_COUNT
const BASE_TONE_HZ := 20.0 * 44100.0 / 3371.0
const MANUAL_HOLD := 0.8
const ATTACK := 0.04
const RELEASE := 0.08
const AIR_USE_RATE := 0.12

@onready var reservoir = $"../Windmill"
var pressure: float:
	get:
		return float(reservoir.state.pressure) if reservoir.outlet_open(instrument_id) else 0.0
var model: Model
var model_id := "prototype-v1"
var note_labels_visible := true
var manual_note := FIRST_NOTE
var active_note := FIRST_NOTE
var key_pressed := false
var note_active := false
var remaining := 0.0
var envelope := 0.0
var base_gain := 0.0
var note_emitter: WeakRef
var had_emitter := false
var tone: AudioStreamWAV


func set_enabled(value: bool) -> String:
	if not value:
		if emergence != null:
			emergence.cancel("Instrument disabled.")
		_stop_note()
	elif model == null:
		_build()
	enabled = value
	visible = value
	refresh_hail_collisions()
	return ""


func air_demand() -> float:
	if not enabled or not note_active or paused or hail_system.replaying or not reservoir.outlet_open(instrument_id):
		return 0.0
	var emitter: Node = note_emitter.get_ref() if note_emitter != null else null
	if had_emitter and (not is_instance_valid(emitter) or emitter.paused):
		return 0.0
	return AIR_USE_RATE * envelope


func _build() -> void:
	build_audio("ShenSaxophone", 1)
	tone = _reed_tone()
	model = _build_model(model_id)


func _build_model(id: String) -> Model:
	var result: Model = MODELS[id].new()
	result.name = "SaxophoneModel"
	add_child(result)
	result.build(self, note_labels_visible)
	return result


func model_change_error() -> String:
	if not enabled:
		return "Enable the saxophone before changing its model."
	var app := get_parent()
	var error: String = app.get_node("Clouds").instrument_refit_error(self)
	if not error.is_empty():
		return error
	if app.get_node("Swarm").show_controller.active:
		return "Stop the swarm show before changing the saxophone model."
	if not emergence.is_playable():
		return "Raise the saxophone before changing its model."
	if note_active or not hail_system.bodies.is_empty():
		return "Finish the held note and clear all hail before changing the saxophone model."
	return ""


func set_model(id: String) -> String:
	if not MODELS.has(id):
		return "Unknown saxophone model: " + id
	var error := model_change_error()
	if not error.is_empty():
		return error
	if id == model_id:
		return ""
	var previous := model
	var previous_id := model_id
	remove_child(previous)
	model = _build_model(id)
	model_id = id
	refresh_hail_collisions()
	var app := get_parent()
	error = app.get_node("Clouds").adjust_instrument_clouds(self, true)
	if not error.is_empty():
		remove_child(model)
		model.queue_free()
		model = previous
		model_id = previous_id
		add_child(model)
		refresh_hail_collisions()
		return error
	previous.queue_free()
	emergence.reset("Saxophone model changed; placement retained.")
	reservoir.render_frame()
	app.get_node("Instruments").changed.emit()
	return ""


func restore_model(id: String) -> String:
	if not MODELS.has(id):
		return "Unknown saxophone model: " + id
	if id == model_id:
		return ""
	_stop_note()
	model_id = id
	if model != null:
		remove_child(model)
		model.queue_free()
		model = _build_model(id)
		refresh_hail_collisions()
	return ""


static func _reed_tone() -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 44100
	var frames := 3371
	var samples := PackedByteArray()
	samples.resize(frames * 2)
	for index in frames:
		var phase := TAU * 20.0 * float(index) / frames
		var value := sin(phase) * 0.55 + sin(phase * 2.0) * 0.26 + sin(phase * 3.0) * 0.18
		value += sin(phase * 4.0) * 0.10 + sin(phase * 5.0) * 0.07 + sin(phase * 6.0) * 0.04
		samples.encode_s16(index * 2, clampi(roundi(value * 19000.0), -32768, 32767))
	stream.data = samples
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = frames
	return stream


func launch_points() -> Dictionary:
	return {} if model == null else model.launch_points()


func playable_surfaces() -> Dictionary:
	return {} if model == null else model.playable_surfaces()


func air_inlet_position() -> Vector3:
	return model.air_inlet.global_position


func sound_origin_position() -> Vector3:
	return model.sound_origin.global_position


func refresh_hail_collisions() -> void:
	if model != null:
		model.set_hail_enabled(enabled and (emergence == null or emergence.accepts_hail()))


func hail_placement(clearance: float) -> Vector3:
	return launch_points()[FIRST_NOTE] + Vector3.UP * clearance


func drop(indices: Array[int] = []) -> String:
	if not enabled:
		return "Enable the saxophone before dropping hail."
	if emergence != null and not emergence.is_playable():
		return "Finish raising the instrument before dropping hail."
	if indices.size() > 1:
		return "The saxophone plays one note at a time. Choose one lever."
	var index := manual_note - FIRST_NOTE if indices.is_empty() else indices[0]
	if index < 0 or index >= NOTE_COUNT:
		return "Invalid saxophone note lever."
	var locations: Array[Vector3] = [launch_points()[FIRST_NOTE + index] + Vector3.UP * drop_height]
	return hail_system.drop(locations)


func focus_camera(_index: int = -1, _source_cloud: Node3D = null) -> void:
	model.focus_camera(camera)


func receive_hail(body: Node, stone: RigidBody3D, speed: float, velocity: int) -> int:
	var note: int = body.get_meta("note")
	var emitter := HailSystem.owner_of(stone)
	var length := MANUAL_HOLD
	if is_instance_valid(emitter) and emitter.has_method("key_note_duration"):
		var held: float = emitter.key_note_duration(stone.get_meta("launch_id"))
		if held >= 0.0:
			length = held
	_stop_note()
	if length > 0.0:
		note_active = true
		remaining = length
		had_emitter = is_instance_valid(emitter)
		note_emitter = weakref(emitter) if had_emitter else null
		var midi := stone.has_meta("midi_velocity")
		var playback_velocity: int = 127 if had_emitter and emitter.ignore_velocity else velocity
		var strength := float(playback_velocity) / 127.0 if midi else clampf(speed / 9.0, 0.15, 1.0)
		var voice := voices[0]
		voice.stream = tone
		voice.pitch_scale = 440.0 * pow(2.0, float(note - 69) / 12.0) / BASE_TONE_HZ
		voice.global_position = sound_origin_position()
		base_gain = STRIKE_GAIN_DB + linear_to_db(strength)
		var conducted: bool = midi and had_emitter and is_instance_valid(emitter.conductor_owner) and emitter.instrument == self
		if conducted:
			base_gain += emitter.conductor_owner.impact_gain_db(instrument_id)
		voice.set_meta("emitter", emitter)
		voice.set_meta("conducted", conducted)
		voice.volume_db = -80.0
		if pressure > 0.0:
			voice.play()
			voice.stream_paused = paused or (had_emitter and emitter.paused)
		set_key_visual(true, note)
	impact_played.emit(note, speed)
	return note


func set_note_labels_visible(value: bool) -> void:
	note_labels_visible = value
	if model != null:
		model.set_note_labels_visible(value)


func set_key_visual(value: bool, note: int = FIRST_NOTE) -> void:
	key_pressed = value
	if value:
		active_note = note
	if model != null:
		model.set_key_visual(value, active_note)


func _physics_process(delta: float) -> void:
	if voices.is_empty() or not note_active:
		return
	var emitter: Node = note_emitter.get_ref() if note_emitter != null else null
	if had_emitter and not is_instance_valid(emitter):
		_stop_note()
		return
	if paused or (is_instance_valid(emitter) and emitter.paused):
		return
	if pressure > 0.0 and not voices[0].playing:
		voices[0].play()
	voices[0].stream_paused = pressure <= 0.0
	if key_pressed:
		remaining = maxf(0.0, remaining - delta)
		if remaining <= 0.000001:
			set_key_visual(false)
	envelope = move_toward(envelope, 1.0 if key_pressed else 0.0, delta / (ATTACK if key_pressed else RELEASE))
	if envelope <= 0.0 and not key_pressed:
		_stop_note()
		return
	voices[0].volume_db = base_gain + linear_to_db(maxf(0.0001, envelope * pressure))


func _stop_note() -> void:
	set_key_visual(false)
	note_active = false
	remaining = 0.0
	envelope = 0.0
	note_emitter = null
	had_emitter = false
	for voice in voices:
		fades.erase(voice)
		releases.erase(voice)
		voice.stop()
		if voice.has_meta("emitter"):
			voice.remove_meta("emitter")


func clear_emitter(emitter: Node) -> void:
	if not voices.is_empty() and HailSystem.owner_of(voices[0]) == emitter:
		_stop_note()
	super.clear_emitter(emitter)


func cancel_pending_impacts() -> void:
	_stop_note()


func refresh_pause() -> void:
	super.refresh_pause()
	if pressure <= 0.0 and not voices.is_empty():
		voices[0].stream_paused = true


func adjust_conducted_gain(emitter: Node, delta_db: float) -> void:
	if not voices.is_empty() and voices[0].get_meta("conducted", false) and HailSystem.owner_of(voices[0]) == emitter:
		base_gain += delta_db


func fade_emitter(emitter: Node, _seconds: float) -> void:
	if not voices.is_empty() and HailSystem.owner_of(voices[0]) == emitter:
		set_key_visual(false)


func ringing_peak(emitter: Node) -> float:
	if voices.is_empty() or not voices[0].playing or HailSystem.owner_of(voices[0]) != emitter:
		return 0.0
	return pressure * envelope * db_to_linear(base_gain)
