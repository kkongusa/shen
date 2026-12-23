extends "res://impact_receiver.gd"

signal struck(index: int, note: int, speed: float)
const MalletSamples = preload("res://mallet_samples.gd")
const PITCH_CLASSES := ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
const FIRST_NOTE := 21
const LAST_NOTE := 108
const NOTE_COUNT := LAST_NOTE - FIRST_NOTE + 1
const BAR_LAYER := HailSystem.RECEIVER_LAYER
const HAIL_LAYER := HailSystem.HAIL_LAYER
const HAIL_RADIUS := HailSystem.RADIUS
const DISPLAY_SCALE := 10.0
const BAR_WIDTH := 0.054
const BAR_THICKNESS := 0.018
const NATURAL_KEY_COUNT := 52
const KEY_SPACING := 0.64
const SHARP_DEPTH_OFFSET := 1.0
const KEYBOARD_WIDTH := (NATURAL_KEY_COUNT - 1) * KEY_SPACING + BAR_WIDTH * DISPLAY_SCALE
const WOOD_YOUNGS_MODULUS := 16.0e9
const WOOD_DENSITY := 900.0
const FREE_BAR_MODE := 4.730040744862704


static func bar_length(note: int) -> float:
	# Free-free rectangular beam: f = beta^2 h sqrt(E / rho) / (2 pi sqrt(12) L^2).
	var beam_factor := FREE_BAR_MODE * FREE_BAR_MODE * BAR_THICKNESS * sqrt(WOOD_YOUNGS_MODULUS / WOOD_DENSITY) / (TAU * sqrt(12.0))
	var frequency := 440.0 * pow(2.0, float(note - 69) / 12.0)
	return sqrt(beam_factor / frequency) * DISPLAY_SCALE


static func keyboard_depth() -> float:
	var depth := 0.0
	for note in range(FIRST_NOTE, LAST_NOTE + 1):
		var sharp: bool = PITCH_CLASSES[note % 12].contains("#")
		depth = maxf(depth, bar_length(note) + (SHARP_DEPTH_OFFSET if sharp else 0.0))
	return depth


@onready var camera: Camera3D = $"../Ocean/Camera"
@onready var water: Node3D = $"../Ocean/Water"

var drop_height := 4.0
var bars: Array[StaticBody3D] = []
var note_labels: Array[Label3D] = []
var note_labels_visible := true
var bar_bounds: Array[AABB] = []
var materials: Array[StandardMaterial3D] = []
var flashes: Array[float] = []
var samples := MalletSamples.new()
var sound_bank := 0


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
	return ""


func set_receiver_kind(drum: bool) -> String:
	var pad = get_node("../Drum")
	if take_capture.active:
		return "Stop offline take capture before replacing an instrument."
	var error := set_enabled(true)
	if not error.is_empty():
		return error
	if drum:
		pad.fit_to(self)
		pad.set_volume(volume)
		error = pad.set_enabled(true)
		if error.is_empty():
			set_enabled(false)
	else:
		error = pad.set_enabled(false)
	return error


func move_receiver(location: Vector3) -> void:
	global_position = location
	if get_node("../Drum").enabled:
		get_node("../Drum").global_transform = global_transform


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
	build_audio("ShenMallet")
	var frame := StandardMaterial3D.new()
	frame.albedo_color = Color(0.055, 0.075, 0.09)
	frame.metallic = 0.65
	frame.roughness = 0.35
	var natural_index := 0
	for index in NOTE_COUNT:
		var note := FIRST_NOTE + index
		var sharp := note_name(note).contains("#")
		var bar := StaticBody3D.new()
		bar.name = "Bar%d" % index
		bar.collision_layer = 0
		bar.collision_mask = HAIL_LAYER
		bar.set_meta("bar_index", index)
		bar.set_meta("hail_receiver", self)
		add_child(bar)
		bar.position.x = (natural_index - (0.5 if sharp else 0.0) - (NATURAL_KEY_COUNT - 1) * 0.5) * KEY_SPACING
		if not sharp:
			natural_index += 1
		var size := Vector3(BAR_WIDTH * (0.63 if sharp else 1.0) * DISPLAY_SCALE, BAR_THICKNESS * DISPLAY_SCALE, bar_length(note))
		bar.position.y = 0.4 if sharp else 0.0
		bar.position.z = -size.z * 0.5 - (SHARP_DEPTH_OFFSET if sharp else 0.0)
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
	var direction := -camera.global_basis.z
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		direction = Vector3.FORWARD
	direction = direction.normalized()
	global_position = camera.global_position + direction * 18.0
	global_position.y = water.global_position.y + 4.5
	look_at(global_position + direction, Vector3.UP)


func focus_camera(index: int = -1, source_cloud: Node3D = null) -> void:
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
	if is_instance_valid(source_cloud):
		var volume: MeshInstance3D = source_cloud.get_node("Volume")
		bounds = bounds.merge(global_transform.affine_inverse() * volume.global_transform * volume.mesh.get_aabb())
	else:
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
	if not enabled and not get_node("../Drum").enabled:
		return "Enable the xylophone prototype first."
	if indices.is_empty():
		return "Choose at least one bar."
	var locations: Array[Vector3] = []
	for index in indices:
		if index < 0 or index >= bars.size():
			return "Invalid xylophone bar."
		locations.append(bars[index].global_position + Vector3(0, drop_height + HAIL_RADIUS + 0.09, 0))
	return hail_system.drop(locations)


func hail_placement(clearance: float) -> Vector3:
	return to_global(Vector3(0, 0.4 + HAIL_RADIUS + 0.09 + clearance, -0.8))


func launch_points() -> Dictionary:
	var points := {}
	for index in bars.size():
		# Aim near the front, below a tangent-only contact, to avoid raised neighbors.
		points[FIRST_NOTE + index] = bars[index].to_global(Vector3(0, HAIL_RADIUS + 0.09 - 0.01, bar_bounds[index].size.z * 0.5 - 0.3))
	return points


func _spawn_hail(index: int, height: float, midi_velocity: int = 0) -> RigidBody3D:
	return hail_system.spawn(bars[index].global_position + Vector3(0, height + HAIL_RADIUS + 0.09, 0), Vector3.ZERO, midi_velocity)


func receive_hail(body: Node, stone: RigidBody3D, speed: float, velocity: int) -> int:
	var index: int = body.get_meta("bar_index")
	var emitter := HailSystem.owner_of(stone)
	var playback_velocity: int = 127 if is_instance_valid(emitter) and emitter.ignore_velocity else velocity
	var sample := samples.select(sound_bank, FIRST_NOTE + index, playback_velocity)
	play_impact(sample, bars[index].global_position, stone, speed, velocity)
	flashes[index] = 0.22
	struck.emit(index, FIRST_NOTE + index, speed)
	return FIRST_NOTE + index


func _physics_process(delta: float) -> void:
	if not enabled or paused:
		return
	for index in bars.size():
		flashes[index] = maxf(flashes[index] - delta, 0.0)
		materials[index].emission_energy_multiplier = flashes[index] * 4.0


func clear_hail() -> void:
	hail_system.clear()
	for index in flashes.size():
		flashes[index] = 0.0
		materials[index].emission_energy_multiplier = 0.0
