extends Node3D

signal struck(index: int, note: int, speed: float)

const MalletTone = preload("res://mallet_tone.gd")
const NOTE_NAMES := ["C4", "C#4", "D4", "D#4", "E4", "F4", "F#4", "G4", "G#4", "A4", "A#4", "B4"]
const FIRST_NOTE := 60
const BAR_LAYER := 1 << 8
const HAIL_LAYER := 1 << 9
const HAIL_RADIUS := 0.09
const MAX_HAIL := 48
const VOICES := 24
const HAIL_LIFETIME := 8.0

@onready var camera: Camera3D = $"../Ocean/Camera"
@onready var water: Node3D = $"../Ocean/Water"
@onready var take_capture = $"../TakeCapture"

var enabled := false
var paused := false
var drop_height := 4.0
var volume := 0.7
var audio_bus := ""
var bars: Array[StaticBody3D] = []
var materials: Array[StandardMaterial3D] = []
var flashes: Array[float] = []
var tones: Array[AudioStreamWAV] = []
var voices: Array[AudioStreamPlayer3D] = []
var hail: Array[RigidBody3D] = []
var next_voice := 0


func set_enabled(value: bool) -> String:
	if take_capture.active:
		return "Stop capturing the offline take before changing the xylophone."
	if value == enabled:
		return ""
	if value and bars.is_empty():
		_build()
		place_ahead()
	enabled = value
	visible = value
	for bar in bars:
		bar.collision_layer = BAR_LAYER if value else 0
	if not value:
		clear_hail()
	return ""


func _box(parent: Node3D, size: Vector3, location: Vector3, material: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	mesh.material_override = material
	parent.add_child(mesh)
	mesh.position = location
	return mesh


func _build() -> void:
	audio_bus = "ShenMallet%d" % get_instance_id()
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, audio_bus)
	AudioServer.set_bus_send(bus, "Master")
	var limiter := AudioEffectLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(bus, limiter)
	set_volume(volume)
	var frame := StandardMaterial3D.new()
	frame.albedo_color = Color(0.055, 0.075, 0.09)
	frame.metallic = 0.65
	frame.roughness = 0.35
	for z in [-0.65, 0.65]:
		_box(self, Vector3(8.1, 0.22, 0.16), Vector3(0, -0.3, z), frame)
		for x in [-3.5, 3.5]:
			_box(self, Vector3(0.18, 6, 0.18), Vector3(x, -3.4, z), frame)
	for index in NOTE_NAMES.size():
		var bar := StaticBody3D.new()
		bar.name = "Bar%d" % index
		bar.collision_layer = 0
		bar.collision_mask = HAIL_LAYER
		bar.set_meta("bar_index", index)
		add_child(bar)
		bar.position.x = (index - 5.5) * 0.64
		var size := Vector3(0.54, 0.18, 2.9 * pow(2.0, -float(index) / 24.0))
		var collision := CollisionShape3D.new()
		collision.shape = BoxShape3D.new()
		collision.shape.size = size
		bar.add_child(collision)
		var material := StandardMaterial3D.new()
		var sharp: bool = NOTE_NAMES[index].contains("#")
		material.albedo_color = Color(0.16, 0.075, 0.035) if sharp else Color(0.63, 0.32, 0.12)
		material.roughness = 0.42
		material.emission_enabled = true
		material.emission = Color(0.3, 0.65, 1.0)
		material.emission_energy_multiplier = 0.0
		_box(bar, size, Vector3.ZERO, material)
		var label := Label3D.new()
		label.text = NOTE_NAMES[index]
		label.font_size = 40
		label.pixel_size = 0.006
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = false
		bar.add_child(label)
		label.position = Vector3(0, 0.2, size.z * 0.5 + 0.18)
		bars.append(bar)
		materials.append(material)
		flashes.append(0.0)
		tones.append(MalletTone.make(FIRST_NOTE + index))
	for index in VOICES:
		var voice := AudioStreamPlayer3D.new()
		voice.bus = audio_bus
		voice.unit_size = 20.0
		voice.max_distance = 160.0
		voice.volume_db = -12.0
		add_child(voice)
		voices.append(voice)


func place_ahead() -> void:
	clear_hail()
	var direction := -camera.global_basis.z
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		direction = Vector3.FORWARD
	direction = direction.normalized()
	global_position = camera.global_position + direction * 18.0
	global_position.y = water.global_position.y + 4.5
	look_at(global_position + direction, Vector3.UP)


func focus_camera() -> void:
	camera.global_position = to_global(Vector3(0, 6.5, 10))
	camera.look_at(global_position + Vector3(0, 0.8, 0), Vector3.UP)


func drop(indices: Array[int]) -> String:
	if not enabled:
		return "Enable the xylophone prototype first."
	if paused:
		return "Resume the preview before dropping hail."
	if take_capture.active:
		return "Hail is unavailable during offline take capture."
	if indices.is_empty():
		return "Choose at least one bar."
	if hail.size() + indices.size() > MAX_HAIL:
		return "Hail limit reached (%d). Clear hail or wait for old stones to disappear." % MAX_HAIL
	for index in indices:
		if index < 0 or index >= bars.size():
			return "Invalid xylophone bar."
	for index in indices:
		var stone := RigidBody3D.new()
		stone.mass = 2.8
		stone.collision_layer = HAIL_LAYER
		stone.collision_mask = BAR_LAYER
		stone.continuous_cd = true
		stone.contact_monitor = true
		stone.max_contacts_reported = 4
		stone.physics_material_override = PhysicsMaterial.new()
		stone.physics_material_override.bounce = 0.08
		stone.physics_material_override.friction = 0.6
		var collision := CollisionShape3D.new()
		collision.shape = SphereShape3D.new()
		collision.shape.radius = HAIL_RADIUS
		stone.add_child(collision)
		var ice := MeshInstance3D.new()
		ice.mesh = SphereMesh.new()
		ice.mesh.radius = HAIL_RADIUS
		ice.mesh.height = HAIL_RADIUS * 2.0
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.8, 0.93, 1.0)
		material.roughness = 0.18
		material.metallic = 0.15
		ice.material_override = material
		stone.add_child(ice)
		stone.set_meta("age", 0.0)
		stone.set_meta("incoming_speed", 0.0)
		stone.set_meta("sounded", false)
		stone.body_entered.connect(_contact.bind(stone))
		add_child(stone)
		stone.global_position = bars[index].global_position + Vector3(0, drop_height + HAIL_RADIUS + 0.09, 0)
		hail.append(stone)
	return ""


func _contact(body: Node, stone: RigidBody3D) -> void:
	if not enabled or paused or stone.get_meta("sounded") or not body.has_meta("bar_index"):
		return
	var speed: float = stone.get_meta("incoming_speed")
	if speed < 0.2:
		return
	stone.set_meta("sounded", true)
	var index: int = body.get_meta("bar_index")
	var voice := voices[next_voice]
	next_voice = (next_voice + 1) % voices.size()
	voice.stream = tones[index]
	voice.global_position = bars[index].global_position
	voice.volume_db = -12.0 + linear_to_db(clampf(speed / 9.0, 0.15, 1.0))
	voice.play()
	flashes[index] = 0.22
	struck.emit(index, FIRST_NOTE + index, speed)


func _physics_process(delta: float) -> void:
	if not enabled or paused:
		return
	for index in bars.size():
		flashes[index] = maxf(flashes[index] - delta, 0.0)
		materials[index].emission_energy_multiplier = flashes[index] * 4.0
	for index in range(hail.size() - 1, -1, -1):
		var stone := hail[index]
		var age: float = stone.get_meta("age") + delta
		stone.set_meta("age", age)
		# Contact signals can arrive after the solver has already reduced the velocity.
		if not stone.get_meta("sounded"):
			stone.set_meta("incoming_speed", maxf(stone.get_meta("incoming_speed"), stone.linear_velocity.length()))
		if age >= HAIL_LIFETIME or stone.global_position.y < water.global_position.y - 5.0:
			stone.queue_free()
			hail.remove_at(index)


func set_paused(value: bool) -> void:
	if value == paused:
		return
	paused = value
	for stone in hail:
		if value:
			stone.set_meta("paused_linear", stone.linear_velocity)
			stone.set_meta("paused_angular", stone.angular_velocity)
			stone.freeze = true
		else:
			stone.freeze = false
			stone.linear_velocity = stone.get_meta("paused_linear")
			stone.angular_velocity = stone.get_meta("paused_angular")
	for voice in voices:
		voice.stream_paused = value


func set_volume(value: float) -> void:
	volume = value
	if audio_bus.is_empty():
		return
	var bus := AudioServer.get_bus_index(audio_bus)
	AudioServer.set_bus_mute(bus, value <= 0.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(value, 0.0001)))


func clear_hail() -> void:
	for stone in hail:
		remove_child(stone)
		stone.queue_free()
	hail.clear()
	for voice in voices:
		voice.stop()
	for index in flashes.size():
		flashes[index] = 0.0
		materials[index].emission_energy_multiplier = 0.0


func _exit_tree() -> void:
	for voice in voices:
		voice.stop()
	if not audio_bus.is_empty():
		AudioServer.remove_bus(AudioServer.get_bus_index(audio_bus))
