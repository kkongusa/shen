extends Node3D

signal struck(index: int, note: int, speed: float)
signal source_changed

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
const MAX_CLOUD_FLIGHT := 6.0
const MAX_CLOUD_SPEED := 20.0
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
@onready var take_capture = $"../TakeCapture"
@onready var clouds = $"../Clouds"

var enabled := false
var paused := false
var preview_paused := false
var drop_height := 4.0
var volume := 0.7
var ignore_midi_velocity := false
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
var source_cloud: Node3D


func _ready() -> void:
	score.instrument = self
	add_child(score)
	clouds.changed.connect(_clouds_changed)


func set_cloud_source(index: int) -> String:
	if score.active or take_capture.active:
		return "Stop MIDI playback or offline take capture before changing the hail source."
	if index < -1 or index >= clouds.objects.size():
		return "Cloud selection is out of date. Choose an existing cloud."
	source_cloud = clouds.objects[index] if index >= 0 else null
	source_changed.emit()
	return ""


func cloud_source_index() -> int:
	return clouds.objects.find(source_cloud) if is_instance_valid(source_cloud) else -1


func cloud_source_id() -> String:
	var index := cloud_source_index()
	return clouds.configurations[index].id if index >= 0 else ""


func restore_cloud_source(id: String) -> String:
	if id.is_empty():
		return set_cloud_source(-1)
	for index in clouds.configurations.size():
		if clouds.configurations[index].id == id:
			return set_cloud_source(index)
	return "Saved hail cloud unavailable. Restore its Clouds defaults or choose another source."


func cloud_geometry() -> Dictionary:
	if not is_instance_valid(source_cloud):
		return {}
	return {"transform": source_cloud.global_transform, "size": source_cloud.get_node("Volume").mesh.size}


func _clouds_changed() -> void:
	if is_instance_valid(source_cloud) and not clouds.objects.has(source_cloud):
		source_cloud = null
		score.stop("MIDI stopped: source cloud removed. Hail source reset to Above bars.")
		get_parent().status.text = "Source cloud removed. Hail source reset to Above bars."
	elif score.active and not score.source_geometry.is_empty() and cloud_geometry() != score.source_geometry:
		score.stop("MIDI stopped: source cloud geometry changed. Restart playback.")
	source_changed.emit()


func place_cloud_above_bars() -> String:
	if score.active or take_capture.active:
		return "Stop MIDI playback or offline take capture before placing the cloud."
	if not enabled or not is_instance_valid(source_cloud):
		return "Enable the instrument and choose an existing cloud first."
	clear_hail()
	var size: Vector3 = source_cloud.get_node("Volume").mesh.size
	var location := to_global(Vector3(0, 0.4 + HAIL_RADIUS + 0.09 + maxf(4.0, drop_height), -0.8))
	location.y += size.y * 0.12
	clouds.move_cloud(cloud_source_index(), location)
	return ""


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
	if is_instance_valid(source_cloud):
		var plan := plan_hail(indices, 1.0 / Engine.physics_ticks_per_second, ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
		if plan.has("error"):
			return plan.error
		for index in indices:
			spawn_trajectory(index, plan, 0)
	else:
		for index in indices:
			_spawn_hail(index, drop_height)
	return ""


func plan_hail(indices: Array[int], step: float, gravity: float) -> Dictionary:
	var direction: Vector3 = ProjectSettings.get_setting("physics/3d/default_gravity_vector", Vector3.DOWN)
	if not is_finite(gravity) or gravity <= 0 or not direction.is_equal_approx(Vector3.DOWN) or not is_equal_approx(Engine.time_scale, 1.0):
		return {"error": "Hail choreography requires downward gravity and normal simulation speed."}
	var steps := maxi(4, ceili(sqrt(2.0 * drop_height / gravity) / step))
	var paths := {}
	if is_instance_valid(source_cloud):
		var size: Vector3 = source_cloud.get_node("Volume").mesh.size
		var height := INF
		for index in indices:
			# Front strikes avoid raised bars; a slight overlap avoids unstable tangent-only contacts.
			var target := bars[index].to_global(Vector3(0, HAIL_RADIUS + 0.09 - 0.01, bar_bounds[index].size.z * 0.5 - 0.3))
			var local := source_cloud.to_local(target)
			var start := source_cloud.to_global(Vector3(clampf(local.x, -size.x * 0.25, size.x * 0.25), -size.y * 0.12, clampf(local.z, -size.z * 0.25, size.z * 0.25)))
			height = minf(height, start.y - target.y)
			paths[index] = {"position": start, "target": target}
		if height < 0.5:
			return {"error": "The cloud's emission region must be at least 0.5 m above every target. Use Place cloud above bars."}
		steps = maxi(4, floori((sqrt(1.0 + 8.0 * height / (gravity * step * step)) - 1.0) * 0.5))
		if (steps + 1) * step > MAX_CLOUD_FLIGHT:
			return {"error": "Cloud hail flight exceeds 6 seconds. Lower the cloud before playing."}
		var fall := 0.5 * gravity * step * step * steps * (steps + 1)
		for index in paths:
			var path: Dictionary = paths[index]
			path.velocity = (path.target - path.position + Vector3.UP * fall) / (steps * step)
			var velocity: Vector3 = path.velocity
			if Vector2(velocity.x, velocity.z).length() > MAX_CLOUD_SPEED:
				return {"error": "The cloud is too far sideways for safe hail aiming. Use Place cloud above bars."}
			var error := _cloud_path_error(index, path, steps, step, gravity)
			if not error.is_empty():
				return {"error": error}
	return {"paths": paths, "steps": steps, "time": (steps + 1) * step, "step": step, "gravity": gravity, "cloud": is_instance_valid(source_cloud)}


func _cloud_path_error(index: int, path: Dictionary, steps: int, step: float, gravity: float) -> String:
	var previous := to_local(path.position)
	var velocity: Vector3 = global_basis.inverse() * path.velocity
	var acceleration := global_basis.inverse() * Vector3.DOWN * gravity
	for tick in steps:
		velocity += acceleration * step
		var next := previous + velocity * step
		if minf(previous.y, next.y) <= 0.4 + 0.09 + HAIL_RADIUS + 0.01:
			var closest := INF
			var touched := -1
			for other in bar_bounds.size():
				var point: Variant = bar_bounds[other].grow(HAIL_RADIUS + 0.01).intersects_segment(previous, next)
				if point != null:
					var distance: float = previous.distance_squared_to(point)
					if distance < closest:
						closest = distance
						touched = other
			if touched >= 0:
				if touched == index:
					return ""
				return "Cloud path to %s crosses %s. Use Place cloud above bars or move the cloud." % [note_name(FIRST_NOTE + index), note_name(FIRST_NOTE + touched)]
		previous = next
	return "Cloud path cannot reach %s safely. Move the cloud above the bars." % note_name(FIRST_NOTE + index)


func spawn_trajectory(index: int, plan: Dictionary, elapsed: int, midi_velocity: int = 0, target_time: float = 0.0) -> RigidBody3D:
	if not plan.cloud:
		var height: float = 0.5 * plan.gravity * plan.step * plan.step * plan.steps * (plan.steps + 1)
		height -= 0.5 * plan.gravity * plan.step * plan.step * elapsed * (elapsed + 1)
		var drop := _spawn_hail(index, maxf(0.0, height), midi_velocity, target_time)
		if elapsed > 0:
			drop.linear_velocity = Vector3.DOWN * (plan.gravity * plan.step * elapsed)
			drop.set_meta("incoming_speed", drop.linear_velocity.length())
		return drop
	var path: Dictionary = plan.paths[index]
	var time: float = elapsed * plan.step
	var stone := _spawn_hail(index, 0.0, midi_velocity, target_time)
	var remaining: float = (plan.steps - elapsed) * plan.step
	var fall: float = 0.5 * plan.gravity * plan.step * plan.step * (plan.steps - elapsed) * (plan.steps + elapsed + 1)
	stone.global_position = path.target - path.velocity * remaining + Vector3.UP * fall
	stone.linear_velocity = path.velocity + Vector3.DOWN * (plan.gravity * time)
	stone.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	stone.linear_damp = 0.0
	stone.set_meta("incoming_speed", stone.linear_velocity.length())
	return stone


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
	# Use the original 8 m drop's approximate speed as the manual velocity reference.
	var velocity: int = stone.get_meta("midi_velocity", clampi(roundi(speed / 12.0 * 127.0), 1, 127))
	var playback_velocity := 127 if ignore_midi_velocity and stone.has_meta("midi_velocity") else velocity
	var sample := samples.select(sound_bank, FIRST_NOTE + index, playback_velocity)
	voice.stream = sample.stream
	voice.pitch_scale = sample.pitch_scale
	voice.global_position = bars[index].global_position
	var strength := float(playback_velocity) / 127.0 if stone.has_meta("midi_velocity") else clampf(speed / 9.0, 0.15, 1.0)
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
