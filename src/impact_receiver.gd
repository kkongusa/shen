extends Node3D

signal impact_played(note: int, speed: float)

const HailSystem = preload("res://hail_system.gd")
const VOICES := 128

@onready var hail_system = $"../Hail"
@onready var camera: Camera3D = $"../Ocean/Camera"

var instrument_id := ""
var instrument_type := ""
var instrument_label := ""
var drop_height := 4.0
var enabled := false
var volume := 0.7
var audio_bus := ""
var voices: Array[AudioStreamPlayer3D] = []
var next_voice := 0
var paused: bool:
	get:
		return hail_system.preview_paused
var preview_paused: bool:
	get:
		return hail_system.preview_paused


func _ready() -> void:
	add_to_group("hail_receivers")


func build_audio(prefix: String, count: int = VOICES) -> void:
	if not audio_bus.is_empty():
		return
	audio_bus = "%s%d" % [prefix, get_instance_id()]
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, audio_bus)
	AudioServer.set_bus_send(bus, "Master")
	var limiter := AudioEffectLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(bus, limiter)
	set_volume(volume)
	for index in count:
		var voice := AudioStreamPlayer3D.new()
		voice.bus = audio_bus
		voice.unit_size = 50.0
		voice.max_distance = 240.0
		add_child(voice)
		voices.append(voice)


func play_impact(sample: Dictionary, location: Vector3, stone: RigidBody3D, speed: float, velocity: int) -> void:
	var emitter := HailSystem.owner_of(stone)
	var playback_velocity: int = 127 if is_instance_valid(emitter) and emitter.ignore_velocity else velocity
	var strength := float(playback_velocity) / 127.0 if stone.has_meta("midi_velocity") else clampf(speed / 9.0, 0.15, 1.0)
	var voice := voices[next_voice]
	next_voice = (next_voice + 1) % voices.size()
	voice.stream = sample.stream
	voice.pitch_scale = sample.get("pitch_scale", 1.0)
	voice.global_position = location
	voice.volume_db = -12.0 + linear_to_db(strength) + float(sample.get("gain_db", 0.0))
	voice.max_db = 3.0 + float(sample.get("gain_db", 0.0))
	voice.set_meta("emitter", emitter)
	voice.stream_paused = paused or (is_instance_valid(emitter) and emitter.paused)
	voice.play()


func clear_emitter(emitter: Node) -> void:
	for voice in voices:
		if HailSystem.owner_of(voice) == emitter:
			voice.stop()
			voice.remove_meta("emitter")


func refresh_pause() -> void:
	for voice in voices:
		var emitter := HailSystem.owner_of(voice)
		voice.stream_paused = paused or (is_instance_valid(emitter) and emitter.paused)


func set_volume(value: float) -> void:
	volume = value
	if not audio_bus.is_empty():
		var bus := AudioServer.get_bus_index(audio_bus)
		AudioServer.set_bus_mute(bus, value <= 0.0)
		AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(value, 0.0001)))


func move_receiver(location: Vector3) -> void:
	global_position = location


func place_ahead() -> void:
	var direction := -camera.global_basis.z
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		direction = Vector3.FORWARD
	direction = direction.normalized()
	global_position = camera.global_position + direction * 18.0
	global_position.y = hail_system.water.global_position.y + 4.5
	look_at(global_position + direction, Vector3.UP)


func _exit_tree() -> void:
	for voice in voices:
		voice.stop()
	if not audio_bus.is_empty():
		AudioServer.remove_bus(AudioServer.get_bus_index(audio_bus))
