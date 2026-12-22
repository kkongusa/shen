extends Node3D

signal struck(index: int, note: int, speed: float)

const MalletSamples = preload("res://mallet_samples.gd")
const MidiHail = preload("res://midi_hail.gd")
const PITCH_CLASSES := ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
const FIRST_NOTE := 21
const LAST_NOTE := 108
const NOTE_COUNT := LAST_NOTE - FIRST_NOTE + 1
const BAR_LAYER := 1 << 8
const HAIL_LAYER := 1 << 9
const HAIL_RADIUS := 0.09
const MAX_HAIL := 192
const VOICES := 128
const HAIL_LIFETIME := 8.0
const DISPLAY_SCALE := 10.0
const BAR_WIDTH := 0.054
const BAR_THICKNESS := 0.018
const WOOD_YOUNGS_MODULUS := 16.0e9
const WOOD_DENSITY := 900.0
const FREE_BAR_MODE := 4.730040744862704

@onready var camera: Camera3D = $"../Ocean/Camera"
@onready var water: Node3D = $"../Ocean/Water"
@onready var take_capture = $"../TakeCapture"

var enabled := false
var paused := false
var preview_paused := false
var drop_height := 4.0
var volume := 0.7
var audio_bus := ""
var bars: Array[StaticBody3D] = []
var note_labels: Array[Label3D] = []
var note_labels_visible := true
var bar_bounds: Array[AABB] = []
var materials: Array[StandardMaterial3D] = []
var flashes: Array[float] = []
var samples := MalletSamples.new()
var sound_bank := 0
var voices: Array[AudioStreamPlayer3D] = []
var hail: Array[RigidBody3D] = []
var next_voice := 0
var score := MidiHail.new()


func _ready() -> void:
	score.instrument = self
	add_child(score)


static func note_name(note: int) -> String:
	return "%s%d" % [PITCH_CLASSES[note % 12], floori(float(note) / 12.0) - 1]


func set_enabled(value: bool) -> String:
	if take_capture.active:
		return "Stop capturing the offline take before changing the xylophone."
	if value == enabled:
		return ""
	if value and bars.is_empty():
		var error := samples.load_library()
		if not error.is_empty():
			return error
		_build()
		place_ahead()
	enabled = value
	visible = value
	for bar in bars:
		bar.collision_layer = BAR_LAYER if value else 0
	if not value:
		clear_hail()
	return ""


func set_note_labels_visible(value: bool) -> void:
	note_labels_visible = value
	for label in note_labels:
		label.visible = value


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
	# Free-free rectangular beam: f = beta^2 h sqrt(E / rho) / (2 pi sqrt(12) L^2).
	var beam_factor := FREE_BAR_MODE * FREE_BAR_MODE * BAR_THICKNESS * sqrt(WOOD_YOUNGS_MODULUS / WOOD_DENSITY) / (TAU * sqrt(12.0))
	var natural_index := 0
	for index in NOTE_COUNT:
		var note := FIRST_NOTE + index
		var sharp := note_name(note).contains("#")
		var bar := StaticBody3D.new()
		bar.name = "Bar%d" % index
		bar.collision_layer = 0
		bar.collision_mask = HAIL_LAYER
		bar.set_meta("bar_index", index)
		add_child(bar)
		bar.position.x = (natural_index - (0.5 if sharp else 0.0) - 25.5) * 0.64
		if not sharp:
			natural_index += 1
		var frequency := 440.0 * pow(2.0, float(note - 69) / 12.0)
		var length := sqrt(beam_factor / frequency)
		var size := Vector3(BAR_WIDTH * (0.63 if sharp else 1.0), BAR_THICKNESS, length) * DISPLAY_SCALE
		bar.position.y = 0.4 if sharp else 0.0
		bar.position.z = -size.z * 0.5 - (1.0 if sharp else 0.0)
		var collision := CollisionShape3D.new()
		collision.shape = BoxShape3D.new()
		collision.shape.size = size
		bar.add_child(collision)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.16, 0.075, 0.035) if sharp else Color(0.63, 0.32, 0.12)
		material.roughness = 0.42
		material.emission_enabled = true
		material.emission = Color(0.3, 0.65, 1.0)
		material.emission_energy_multiplier = 0.0
		_box(bar, size, Vector3.ZERO, material)
		var label := Label3D.new()
		label.text = note_name(note)
		label.font_size = 40
		label.pixel_size = 0.006
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = false
		label.visible = note_labels_visible
		bar.add_child(label)
		label.position = Vector3(0, 0.2, size.z * 0.5 + 0.18)
		note_labels.append(label)
		bars.append(bar)
		bar_bounds.append(AABB(bar.position - size * 0.5, size))
		materials.append(material)
		flashes.append(0.0)
	_build_stand(frame)
	for index in VOICES:
		var voice := AudioStreamPlayer3D.new()
		voice.bus = audio_bus
		voice.unit_size = 50.0
		voice.max_distance = 240.0
		voice.volume_db = -12.0
		add_child(voice)
		voices.append(voice)


func _build_stand(material: Material) -> void:
	for sharp in [false, true]:
		for node_position in [0.224, 0.776]:
			var previous := Vector3.ZERO
			var count := 0
			for index in bars.size():
				if note_name(FIRST_NOTE + index).contains("#") != sharp:
					continue
				var support := bars[index].position + Vector3(0, -0.17, bar_bounds[index].size.z * (0.5 - node_position))
				if count > 0:
					var direction := support - previous
					var rail := _box(self, Vector3(direction.length() + 0.1, 0.16, 0.12), (support + previous) * 0.5, material)
					rail.rotation.y = -atan2(direction.z, direction.x)
				if not sharp and (count % 8 == 0 or index == NOTE_COUNT - 1):
					_box(self, Vector3(0.18, 6, 0.18), support - Vector3(0, 3, 0), material)
				previous = support
				count += 1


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


func focus_camera(index: int = -1) -> void:
	var bounds := AABB()
	var first := true
	for bar_index in bars.size():
		if index >= 0 and floori(float(FIRST_NOTE + bar_index) / 12.0) != floori(float(FIRST_NOTE + index) / 12.0):
			continue
		if first:
			bounds = bar_bounds[bar_index]
			first = false
		else:
			bounds = bounds.merge(bar_bounds[bar_index])
	bounds = bounds.grow(0.5)
	bounds.size.y += drop_height
	var viewport_size := camera.get_viewport().get_visible_rect().size
	var aspect := viewport_size.x / viewport_size.y
	var half_fov := deg_to_rad(camera.fov) * 0.5
	var other_fov := atan(tan(half_fov) / aspect if camera.keep_aspect == Camera3D.KEEP_WIDTH else tan(half_fov) * aspect)
	var distance := bounds.size.length() * 0.55 / sin(minf(half_fov, other_fov))
	var target := to_global(bounds.get_center())
	camera.global_position = target + global_basis * Vector3(0, 0.8, 1).normalized() * distance
	camera.look_at(target, Vector3.UP)


func drop(indices: Array[int]) -> String:
	if not enabled:
		return "Enable the xylophone prototype first."
	if paused:
		return "Resume the preview before dropping hail."
	if take_capture.active:
		return "Hail is unavailable during offline take capture."
	if score.active:
		return "Stop MIDI playback before dropping manual hail."
	if indices.is_empty():
		return "Choose at least one bar."
	if hail.size() + indices.size() > MAX_HAIL:
		return "Hail limit reached (%d). Clear hail or wait for old stones to disappear." % MAX_HAIL
	for index in indices:
		if index < 0 or index >= bars.size():
			return "Invalid xylophone bar."
	for index in indices:
		_spawn_hail(index, drop_height)
	return ""


func _spawn_hail(index: int, height: float, midi_velocity: int = 0, target_time: float = 0.0) -> RigidBody3D:
	var stone := RigidBody3D.new()
	stone.mass = 2.8
	if midi_velocity > 0:
		stone.mass *= float(midi_velocity) / 127.0
		stone.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		stone.linear_damp = 0.0
		stone.set_meta("midi_velocity", midi_velocity)
		stone.set_meta("score_time", target_time)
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
	stone.global_position = bars[index].global_position + Vector3(0, height + HAIL_RADIUS + 0.09, 0)
	hail.append(stone)
	return stone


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
	# The UI's 8 m drop limit gives an incoming speed of approximately 12 m/s.
	var velocity: int = stone.get_meta("midi_velocity", clampi(roundi(speed / 12.0 * 127.0), 1, 127))
	var sample := samples.select(sound_bank, FIRST_NOTE + index, velocity)
	voice.stream = sample.stream
	voice.pitch_scale = sample.pitch_scale
	voice.global_position = bars[index].global_position
	var strength := float(velocity) / 127.0 if stone.has_meta("midi_velocity") else clampf(speed / 9.0, 0.15, 1.0)
	voice.volume_db = -12.0 + linear_to_db(strength) + sample.gain_db
	# Apply the same compensation to the spatial ceiling so it cannot undo the gain.
	voice.max_db = 3.0 + sample.gain_db
	voice.play()
	flashes[index] = 0.22
	struck.emit(index, FIRST_NOTE + index, speed)
	if stone.has_meta("score_time"):
		stone.set_meta("hit_age", stone.get_meta("age"))
		score.on_impact(stone, FIRST_NOTE + index, velocity)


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
		var spent := stone.has_meta("hit_age") and age >= float(stone.get_meta("hit_age")) + MidiHail.HIT_LINGER
		if spent or age >= HAIL_LIFETIME or stone.global_position.y < water.global_position.y - 5.0:
			stone.queue_free()
			hail.remove_at(index)


func set_paused(value: bool) -> void:
	preview_paused = value
	refresh_pause()


func refresh_pause() -> void:
	var value := preview_paused or score.paused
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
	score.stop()


func _clear_hail() -> void:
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
