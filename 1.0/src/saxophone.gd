extends "res://impact_receiver.gd"

const FIRST_NOTE := 60
const LAST_NOTE := 72
const NOTE_COUNT := LAST_NOTE - FIRST_NOTE + 1
const Mallet = preload("res://xylophone.gd")
const BASE_TONE_HZ := 20.0 * 44100.0 / 3371.0
const MANUAL_HOLD := 0.8
const ATTACK := 0.04
const RELEASE := 0.08
const AIR_USE_RATE := 0.12

@onready var reservoir = $"../Windmill"
var pressure: float:
	get:
		return float(reservoir.state.pressure) if reservoir.outlet_open(instrument_id) else 0.0
var keys: Array[AnimatableBody3D] = []
var levers: Array[Node3D] = []
var linkages: Array[MeshInstance3D] = []
var linkage_ends: Array[Vector3] = []
var note_labels: Array[Label3D] = []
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
	elif keys.is_empty():
		_build()
	enabled = value
	visible = value
	for key in keys:
		key.collision_layer = HailSystem.RECEIVER_LAYER if value else 0
	refresh_hail_collisions()
	return ""


func air_demand() -> float:
	if not enabled or not note_active or paused or hail_system.replaying or not reservoir.outlet_open(instrument_id):
		return 0.0
	var emitter: Node = note_emitter.get_ref() if note_emitter != null else null
	if had_emitter and (not is_instance_valid(emitter) or emitter.paused):
		return 0.0
	return AIR_USE_RATE * envelope


func _material(color: Color, metallic: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = 0.28 if metallic > 0 else 0.8
	return material


func _tube(parent: Node3D, from: Vector3, to: Vector3, bottom: float, top: float, material: Material) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = from.distance_to(to)
	mesh.radial_segments = 24
	visual.mesh = mesh
	visual.material_override = material
	parent.add_child(visual)
	visual.position = (from + to) * 0.5
	visual.basis = Basis(Quaternion(Vector3.UP, (to - from).normalized()))
	return visual


func _build() -> void:
	build_audio("ShenSaxophone", 1)
	tone = _reed_tone()
	var brass := _material(Color(0.69, 0.42, 0.11), 0.8)
	var dark := _material(Color(0.14, 0.09, 0.045), 0.3)
	var ivory := _material(Color(0.9, 0.85, 0.68), 0.0)
	_tube(self, Vector3(0, 1.25, 0), Vector3(0, 5.65, 0), 0.55, 0.28, brass)
	_tube(self, Vector3(0, 1.25, 0), Vector3(0.25, 0.6, 0), 0.55, 0.52, brass)
	_tube(self, Vector3(0.25, 0.6, 0), Vector3(1.05, 0.6, 0), 0.52, 0.48, brass)
	_tube(self, Vector3(1.05, 0.6, 0), Vector3(1.4, 1.25, 0), 0.48, 0.45, brass)
	_tube(self, Vector3(1.4, 1.25, 0), Vector3(1.4, 2.7, 0), 0.45, 0.7, brass)
	_tube(self, Vector3(1.4, 2.7, 0), Vector3(1.4, 3.5, 0), 0.7, 1.1, brass)
	_tube(self, Vector3(1.4, 3.5, 0), Vector3(1.4, 3.52, 0), 0.85, 0.85, dark)
	_tube(self, Vector3(0, 5.65, 0), Vector3(-0.45, 6.0, 0), 0.28, 0.19, brass)
	_tube(self, Vector3(-0.45, 6.0, 0), Vector3(-0.9, 6.0, 0), 0.19, 0.14, dark)
	var wood := _material(Color(0.38, 0.20, 0.08), 0.0)
	var rail := MeshInstance3D.new()
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(20, 0.25, 0.25)
	rail.mesh = rail_mesh
	rail.material_override = wood
	rail.position = Vector3(0, 6.2, 1.45)
	add_child(rail)
	for x in [-9.5, 9.5]:
		_tube(self, Vector3(x, 0.0, 1.45), Vector3(x, 6.2, 1.45), 0.12, 0.12, wood)
	for index in NOTE_COUNT:
		var note := FIRST_NOTE + index
		var pad := Vector3(0.05, 1.8 + index * 0.28, 0.52)
		_tube(self, pad - Vector3(0, 0, 0.12), pad, 0.14, 0.14, ivory)
		var key := AnimatableBody3D.new()
		key.name = "NoteLever%d" % note
		key.sync_to_physics = false
		key.collision_layer = 0
		key.collision_mask = HailSystem.HAIL_LAYER
		key.set_meta("hail_receiver", self)
		key.set_meta("note", note)
		key.position = Vector3((index - (NOTE_COUNT - 1) * 0.5) * 1.5, 6.35, 2.0)
		add_child(key)
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(1.2, 0.2, 1.2)
		collision.shape = shape
		key.add_child(collision)
		var lever := Node3D.new()
		lever.name = "HingedLever"
		lever.position.z = -0.6
		key.add_child(lever)
		var visual := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = shape.size
		visual.mesh = mesh
		visual.material_override = wood if Mallet.note_name(note).contains("#") else ivory
		visual.position.z = 0.6
		lever.add_child(visual)
		_tube(self, key.position + Vector3(-0.5, 0, -0.6), key.position + Vector3(0.5, 0, -0.6), 0.045, 0.045, brass)
		var label := Label3D.new()
		label.text = Mallet.note_name(note)
		label.font_size = 40
		label.pixel_size = 0.006
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position = Vector3(0, 0.25, 0.65)
		label.visible = note_labels_visible
		key.add_child(label)
		note_labels.append(label)
		keys.append(key)
		levers.append(lever)
		linkage_ends.append(pad)
		linkages.append(_tube(self, key.position + Vector3(0, 0, 0.5), pad, 0.035, 0.035, brass))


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
	var points := {}
	for index in keys.size():
		points[FIRST_NOTE + index] = keys[index].to_global(Vector3(0, 0.1 + HailSystem.RADIUS - 0.01, 0))
	return points


func playable_surfaces() -> Dictionary:
	var surfaces := {}
	for index in keys.size():
		surfaces[FIRST_NOTE + index] = keys[index]
	return surfaces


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
	if index < 0 or index >= keys.size():
		return "Invalid saxophone note lever."
	var locations: Array[Vector3] = [launch_points()[FIRST_NOTE + index] + Vector3.UP * drop_height]
	return hail_system.drop(locations)


func focus_camera(_index: int = -1, _source_cloud: Node3D = null) -> void:
	var target := to_global(Vector3(0.4, 3.4, 0))
	var viewport_size := camera.get_viewport().get_visible_rect().size
	var aspect := viewport_size.x / viewport_size.y
	var half_fov := deg_to_rad(camera.fov) * 0.5
	var horizontal_fov := half_fov if camera.keep_aspect == Camera3D.KEEP_WIDTH else atan(tan(half_fov) * aspect)
	var distance := maxf(18.0, 11.0 / tan(horizontal_fov))
	camera.global_position = target + global_basis * Vector3(0, 0.25, 1).normalized() * distance
	camera.look_at(target, Vector3.UP)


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
		voice.position = Vector3(1.4, 3.5, 0)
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
	for label in note_labels:
		label.visible = value


func set_key_visual(value: bool, note: int = FIRST_NOTE) -> void:
	key_pressed = value
	if value:
		active_note = note
	for index in levers.size():
		var lever := levers[index]
		lever.rotation.x = 0.25 if value and FIRST_NOTE + index == active_note else 0.0
		var from := keys[index].position + lever.transform * Vector3(0, 0, 1.1)
		var to := linkage_ends[index]
		var mesh: CylinderMesh = linkages[index].mesh
		linkages[index].position = (from + to) * 0.5
		linkages[index].basis = Basis(Quaternion(Vector3.UP, (to - from).normalized())) * Basis.from_scale(Vector3(1, from.distance_to(to) / mesh.height, 1))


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
