extends Node3D

signal impact_played(note: int, speed: float)
signal deferred_impact_resolved(emitter: Node, launch_id: String, note: int, velocity: int, played: bool)

const HailSystem = preload("res://hail_system.gd")
const AudioTail = preload("res://audio_tail.gd")
const PreferencesFile = preload("res://preferences_file.gd")
const VOICES := 128
const AUDIO_UNIT_SIZE := 50.0
const AUDIO_MAX_DISTANCE := 240.0
const STRIKE_GAIN_DB := -12.0
const STRIKE_MAX_DB := 3.0
const DAMPER_SECONDS := 0.25

@onready var hail_system = $"../Hail"
@onready var camera: Camera3D = $"../Ocean/Camera"

var instrument_id := ""
var instrument_type := ""
var instrument_label := ""
var emergence: Node
var glow: Node
var drop_height := 4.0
var enabled := false
var volume := 0.7
var quiet_tail_override := false
var quiet_threshold_db: float = PreferencesFile.DEFAULTS.quiet_threshold_db
var quiet_hold_seconds: float = PreferencesFile.DEFAULTS.quiet_hold_seconds
var audio_bus := ""
var voices: Array[AudioStreamPlayer3D] = []
var next_voice := 0
var fades: Dictionary = {}
var releases: Dictionary = {}  # voice -> seconds until it is damped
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
		voice.unit_size = AUDIO_UNIT_SIZE
		voice.max_distance = AUDIO_MAX_DISTANCE
		add_child(voice)
		voices.append(voice)


func play_impact(sample: Dictionary, location: Vector3, stone: RigidBody3D, speed: float, velocity: int) -> void:
	play_impact_event(sample, location, HailSystem.owner_of(stone), stone.has_meta("midi_velocity"), speed, velocity)


func play_impact_event(sample: Dictionary, location: Vector3, emitter: Node, midi: bool, speed: float, velocity: int) -> bool:
	var error := AudioTail.prepare(sample.stream)
	if not error.is_empty():
		push_error(error)
		get_parent().status.text = "Impact audio failed: " + error
		return false
	var playback_velocity: int = 127 if is_instance_valid(emitter) and emitter.ignore_velocity else velocity
	var strength := float(playback_velocity) / 127.0 if midi else clampf(speed / 9.0, 0.15, 1.0)
	var chosen := next_voice
	for offset in voices.size():
		var index := (next_voice + offset) % voices.size()
		if not voices[index].playing and not voices[index].stream_paused:
			chosen = index
			break
	var voice := voices[chosen]
	next_voice = (chosen + 1) % voices.size()
	fades.erase(voice)
	releases.erase(voice)
	voice.stream = sample.stream
	voice.pitch_scale = sample.get("pitch_scale", 1.0)
	voice.global_position = location
	var gain_db := float(sample.get("gain_db", 0.0))
	var conducted: bool = midi and is_instance_valid(emitter) and is_instance_valid(emitter.conductor_owner) and emitter.instrument == self
	if conducted:
		gain_db += emitter.conductor_owner.impact_gain_db(instrument_id)
	voice.volume_db = STRIKE_GAIN_DB + linear_to_db(strength) + gain_db
	voice.max_db = STRIKE_MAX_DB + gain_db
	voice.set_meta("emitter", emitter)
	voice.set_meta("conducted", conducted)
	voice.stream_paused = paused or (is_instance_valid(emitter) and emitter.paused)
	voice.play()
	return true


func nominal_level_db(listener_position: Vector3) -> float:
	var distance := listener_position.distance_to(global_position)
	if volume <= 0.0 or distance >= AUDIO_MAX_DISTANCE:
		return -INF
	# Estimate a full-velocity strike at the instrument center, including Godot's distance fade.
	var rolloff_db := linear_to_db(1.0 / (distance / AUDIO_UNIT_SIZE + 0.00001))
	var distance_gain := (1.0 - distance / AUDIO_MAX_DISTANCE) * maxf(volume, 0.0001)
	return minf(STRIKE_GAIN_DB + rolloff_db, STRIKE_MAX_DB) + linear_to_db(distance_gain)


func adjust_conducted_gain(emitter: Node, delta_db: float) -> void:
	for voice in voices:
		if (voice.playing or voice.stream_paused) and voice.get_meta("conducted", false) and HailSystem.owner_of(voice) == emitter:
			voice.volume_db += delta_db
			voice.max_db += delta_db
			if fades.has(voice):
				fades[voice].gain += delta_db


func clear_emitter(emitter: Node) -> void:
	for voice in voices:
		if HailSystem.owner_of(voice) == emitter:
			fades.erase(voice)
			releases.erase(voice)
			voice.stop()
			voice.remove_meta("emitter")


func cancel_pending_impacts() -> void:
	pass


func has_ringing(emitter: Node) -> bool:
	for voice in voices:
		if voice.playing and HailSystem.owner_of(voice) == emitter:
			return true
	return false


func ringing_peak(emitter: Node) -> float:
	var peak := 0.0
	for voice in voices:
		if voice.playing and HailSystem.owner_of(voice) == emitter:
			peak += AudioTail.peak_after(voice.stream, voice.get_playback_position()) * db_to_linear(voice.volume_db)
	return peak


func fade_emitter(emitter: Node, seconds: float) -> void:
	for voice in voices:
		if voice.playing and HailSystem.owner_of(voice) == emitter and not fades.has(voice):
			fades[voice] = {"remaining": seconds, "duration": seconds, "gain": voice.volume_db}


func update_fades(delta: float) -> void:
	for voice in releases.keys():
		var emitter := HailSystem.owner_of(voice)
		if paused or (is_instance_valid(emitter) and emitter.paused):
			continue
		releases[voice] -= delta
		if releases[voice] > 0.000001:
			continue
		releases.erase(voice)
		if voice.playing and not fades.has(voice):
			fades[voice] = {"remaining": DAMPER_SECONDS, "duration": DAMPER_SECONDS, "gain": voice.volume_db}
	for voice in fades.keys():
		var emitter := HailSystem.owner_of(voice)
		if paused or (is_instance_valid(emitter) and emitter.paused):
			continue
		if not voice.playing:
			fades.erase(voice)
			continue
		var fade: Dictionary = fades[voice]
		fade.remaining = maxf(0.0, float(fade.remaining) - delta)
		if fade.remaining <= 0.000001:
			voice.stop()
			voice.remove_meta("emitter")
			fades.erase(voice)
		else:
			voice.volume_db = float(fade.gain) + linear_to_db(float(fade.remaining) / float(fade.duration))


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


func move_receiver(location: Vector3, adjust_clouds: bool = true) -> void:
	if emergence != null:
		emergence.reset("Ocean emergence cancelled by manual placement.")
	global_position = location
	if adjust_clouds:
		get_parent().get_node("Clouds").request_instrument_refit(instrument_id)


func launch_points() -> Dictionary:
	push_error("Instrument does not implement launch points: " + instrument_label)
	return {}


func playable_surfaces() -> Dictionary:
	push_error("Instrument does not implement playable surfaces: " + instrument_label)
	return {}


func cloud_fit_profile(reference: Transform3D) -> Dictionary:
	var inverse := reference.affine_inverse()
	var bounds := AABB()
	var first := true
	for mesh in find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			return {"error": "Instrument geometry is missing a mesh."}
		var part: AABB = (inverse * mesh.global_transform) * mesh.get_aabb()
		bounds = part if first else bounds.merge(part)
		first = false
	if first:
		return {"error": "The instrument has no geometry to fit."}
	var points := launch_points()
	var surfaces := playable_surfaces()
	if points.is_empty() or points.size() != surfaces.size():
		return {"error": "The instrument's playable surfaces do not match its note map."}
	var targets := {}
	for note in points:
		if not surfaces.has(note) or not is_instance_valid(surfaces[note]) or not surfaces[note] is PhysicsBody3D:
			return {"error": "The instrument has no playable surface for note %s." % note}
		var point: Vector3 = points[note]
		bounds = bounds.expand(inverse * point)
		targets[note] = {"surface": surfaces[note], "point": point}
	return {"bounds": bounds, "targets": targets}


func refresh_hail_collisions() -> void:
	var collidable: bool = enabled and (emergence == null or emergence.accepts_hail())
	for body in find_children("*", "StaticBody3D", true, false):
		body.collision_layer = HailSystem.RECEIVER_LAYER if collidable else 0


func place_ahead() -> void:
	if emergence != null:
		emergence.reset("Ocean emergence cancelled by manual placement.")
	var direction := -camera.global_basis.z
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		direction = Vector3.FORWARD
	direction = direction.normalized()
	global_position = camera.global_position + direction * 18.0
	global_position.y = hail_system.water.global_position.y + 4.5
	look_at(global_position + direction, Vector3.UP)
	get_parent().get_node("Clouds").request_instrument_refit(instrument_id)


func _exit_tree() -> void:
	for voice in voices:
		voice.stop()
	if not audio_bus.is_empty():
		AudioServer.remove_bus(AudioServer.get_bus_index(audio_bus))
