extends Node3D

signal placement_changed(kind: String)

const CUES := {
	"start": "Show starts",
	"writing": "Sky-writing begins",
	"deactivate": "Swarm begins deactivation",
	"home": "Swarm departs for home",
}
const DEFAULTS := {
	"enabled": false, "cue": "home", "delay": 0.0,
	"raft_position": [0.0, 0.0, -180.0], "raft_rotation": [0.0, 0.0, 0.0],
	"cannon_position": [0.0, 1.07, 0.0], "cannon_rotation": [0.0, 0.0, 0.0],
	"count": 12.0, "volley_size": 3.0, "frequency": 1.5, "jitter": 0.25,
	"height": 80.0, "height_variation": 0.25, "spread": 30.0,
	"radius": 18.0, "radius_variation": 0.3, "flight": 2.5,
	"seed": 4721.0, "volume": 0.7,
}
const RANGES := {
	"delay": [0.0, 120.0], "count": [1.0, 60.0], "volley_size": [1.0, 12.0], "frequency": [0.1, 10.0],
	"jitter": [0.0, 1.0], "height": [5.0, 500.0], "height_variation": [0.0, 1.0],
	"spread": [0.0, 200.0], "radius": [1.0, 100.0], "radius_variation": [0.0, 1.0],
	"flight": [0.5, 10.0], "seed": [0.0, 999999.0], "volume": [0.0, 1.0],
}
const DECK_HEIGHT := 1.0
const SPARKS := 64
const BURST_SECONDS := 3.5
const SOUND_SECONDS := 2.0
const RATE := 22050

var raft: Node3D
var cannon: Node3D
var sparks: MultiMeshInstance3D
var sounds: Array[AudioStreamPlayer] = []
var launch_sound: AudioStreamWAV
var burst_sound: AudioStreamWAV
var shots: Array[Dictionary] = []
var clock := 0.0
var duration := 0.0
var running := false
var previewing := false
var volume := 0.0
var flight_time := 0.0
var explosions := 0
var replaying := false
var replay_config: Dictionary = {}
var effect_config: Dictionary = {}


static func validate(data: Variant) -> String:
	if not data is Dictionary or not data.get("enabled") is bool or data.get("cue") not in CUES:
		return "Invalid fireworks enable or cue setting."
	for key in RANGES:
		var value: Variant = data.get(key)
		var limits: Array = RANGES[key]
		if not (value is int or value is float) or not is_finite(float(value)) or value < limits[0] or value > limits[1]:
			return "Invalid fireworks " + key + "."
		if key in ["count", "volley_size", "seed"] and float(value) != floorf(float(value)):
			return "Fireworks %s must be an integer." % key
	for key in ["raft_position", "raft_rotation", "cannon_position", "cannon_rotation"]:
		var values: Variant = data.get(key)
		if not values is Array or values.size() != 3:
			return "Invalid fireworks " + key + "."
		for value in values:
			if not (value is int or value is float) or not is_finite(float(value)) or absf(float(value)) > 100000.0:
				return "Invalid fireworks " + key + "."
	return ""


func _ready() -> void:
	raft = Node3D.new()
	raft.name = "Raft"
	add_child(raft)
	_box(raft, Vector3(12.0, 1.0, 8.0), Vector3(0, 0.5, 0), Color(0.26, 0.15, 0.07))
	for x in [-4.5, -1.5, 1.5, 4.5]:
		_box(raft, Vector3(2.85, 0.12, 7.8), Vector3(x, 1.01, 0), Color(0.42, 0.28, 0.14))
	cannon = Node3D.new()
	cannon.name = "Cannon"
	raft.add_child(cannon)
	_box(cannon, Vector3(5.0, 0.45, 3.2), Vector3(0, 0.23, 0), Color(0.12, 0.13, 0.15))
	for x in [-1.6, 0.0, 1.6]:
		for z in [-0.75, 0.75]:
			var tube := MeshInstance3D.new()
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = 0.35
			cylinder.bottom_radius = 0.35
			cylinder.height = 1.6
			tube.mesh = cylinder
			tube.position = Vector3(x, 1.1, z)
			var material := StandardMaterial3D.new()
			material.albedo_color = Color(0.1, 0.11, 0.13)
			material.metallic = 0.65
			tube.material_override = material
			cannon.add_child(tube)
	sparks = MultiMeshInstance3D.new()
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.multimesh = MultiMesh.new()
	sparks.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	sparks.multimesh.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	sparks.multimesh.mesh = quad
	sparks.multimesh.custom_aabb = AABB(Vector3(-200000, -200000, -200000), Vector3(400000, 400000, 400000))
	var glow := ShaderMaterial.new()
	glow.shader = preload("res://fireworks_glow.gdshader")
	sparks.material_override = glow
	add_child(sparks)
	get_parent().get_node("Swarm").changed.connect(sync)
	sync()


func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	instance.material_override = material
	parent.add_child(instance)


func sync() -> void:
	var config: Dictionary = get_parent().get_node("Swarm").state.show.get("fireworks", DEFAULTS)
	if previewing and config != effect_config:
		stop()
	raft.visible = config.enabled
	cannon.visible = config.enabled
	for item in [[raft, "raft"], [cannon, "cannon"]]:
		var node: Node3D = item[0]
		var position_values: Array = config[item[1] + "_position"]
		var rotation_values: Array = config[item[1] + "_rotation"]
		node.position = Vector3(position_values[0], position_values[1], position_values[2])
		node.rotation_degrees = Vector3(rotation_values[0], rotation_values[1], rotation_values[2])


func place_cannon(config: Dictionary) -> void:
	config.cannon_position = [0.0, DECK_HEIGHT + 0.07, 0.0]
	config.cannon_rotation = [0.0, 0.0, 0.0]


func center_cannon() -> String:
	var swarm: Node = get_parent().get_node("Swarm")
	if swarm.replaying or get_parent().offline_export.active or get_parent().preview_paused:
		return "Resume preview and finish replay or rendering before placing the cannon."
	if swarm.show_controller.active:
		return "Stop the swarm show before placing the cannon."
	var show: Dictionary = swarm.state.show.duplicate(true)
	var config: Dictionary = show.get("fireworks", DEFAULTS).duplicate(true)
	place_cannon(config)
	var error := validate(config)
	if not error.is_empty():
		return error
	show.fireworks = config
	swarm.state.show = show
	swarm.changed.emit()
	placement_changed.emit("cannon")
	return ""


func apply_pose(kind: String, pose: Transform3D) -> String:
	var swarm: Node = get_parent().get_node("Swarm")
	if swarm.show_controller.active:
		return "Stop the swarm show before moving the raft or cannon."
	var show: Dictionary = swarm.state.show.duplicate(true)
	var config: Dictionary = show.get("fireworks", DEFAULTS).duplicate(true)
	var local := raft.global_transform.affine_inverse() * pose if kind == "cannon" else global_transform.affine_inverse() * pose
	var angles := local.basis.orthonormalized().get_euler() * 180.0 / PI
	config[kind + "_position"] = [local.origin.x, local.origin.y, local.origin.z]
	config[kind + "_rotation"] = [angles.x, angles.y, angles.z]
	var error := validate(config)
	if not error.is_empty():
		return error
	show.fireworks = config
	swarm.state.show = show
	swarm.changed.emit()
	placement_changed.emit(kind)
	return ""


func cue(milestone: String) -> void:
	var config: Dictionary = get_parent().get_node("Swarm").state.show.get("fireworks", DEFAULTS)
	if config.enabled and config.cue == milestone:
		start(config, false)


func start(config: Dictionary, preview: bool) -> void:
	stop()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(config.seed)
	var transform := cannon.global_transform
	var origin := transform * Vector3(0, 1.9, 0)
	effect_config = config.duplicate(true)
	explosions = 0
	volume = float(config.volume)
	flight_time = float(config.flight)
	if volume > 0.0:
		_prepare_audio()
	clock = -float(config.delay) if not preview else 0.0
	duration = 0.0
	var at := 0.0
	for index in int(config.count):
		if index % int(config.volley_size) == 0:
			var volley := floori(float(index) / float(config.volley_size))
			at = maxf(0.0, (float(volley) + rng.randf_range(-float(config.jitter), float(config.jitter))) / float(config.frequency))
		var height := float(config.height) * (1.0 + rng.randf_range(-float(config.height_variation), float(config.height_variation)))
		var target := origin + transform.basis * Vector3(rng.randf_range(-float(config.spread), float(config.spread)),
			height, rng.randf_range(-float(config.spread), float(config.spread)))
		var radius := float(config.radius) * (1.0 + rng.randf_range(-float(config.radius_variation), float(config.radius_variation)))
		var color := Color.from_hsv(rng.randf(), rng.randf_range(0.55, 1.0), 1.0)
		var directions := PackedVector3Array()
		for spark in SPARKS:
			var y := rng.randf_range(-1.0, 1.0)
			var angle := rng.randf_range(0.0, TAU)
			var horizontal := sqrt(maxf(0.0, 1.0 - y * y))
			directions.append(Vector3(cos(angle) * horizontal, y, sin(angle) * horizontal) * rng.randf_range(0.7, 1.0))
		var burst_at := at + float(config.flight)
		shots.append({"launch": at, "burst": burst_at, "origin": origin, "target": target,
			"radius": radius, "color": color, "directions": directions, "launched": false, "exploded": false})
		duration = maxf(duration, burst_at + maxf(BURST_SECONDS, SOUND_SECONDS))
	sparks.multimesh.instance_count = shots.size() * (12 + SPARKS * 3)
	sparks.multimesh.visible_instance_count = 0
	running = true
	previewing = preview


func stop() -> void:
	running = false
	previewing = false
	replaying = false
	replay_config.clear()
	effect_config.clear()
	shots.clear()
	if sparks != null:
		sparks.multimesh.visible_instance_count = 0
	for player in sounds:
		player.stop()


func set_audio_paused(value: bool) -> void:
	for player in sounds:
		if player.playing or player.stream_paused:
			player.stream_paused = value


func _process(delta: float) -> void:
	if previewing and not get_parent().preview_paused:
		advance(delta)


func advance(delta: float, audible: bool = true) -> void:
	if not running:
		return
	clock += delta
	var visible := 0
	var played_launches := {}
	var played_bursts := {}
	for shot in shots:
		if clock >= shot.launch and not shot.launched:
			shot.launched = true
			if audible and not played_launches.has(shot.launch):
				_play(launch_sound, 1.5 / flight_time)
				played_launches[shot.launch] = true
		if clock >= shot.burst and not shot.exploded:
			shot.exploded = true
			explosions += 1
			if audible and not played_bursts.has(shot.burst):
				_play(burst_sound)
				played_bursts[shot.burst] = true
		if clock >= shot.launch and clock < shot.burst:
			var t := (clock - float(shot.launch)) / (float(shot.burst) - float(shot.launch))
			for trail in 12:
				var p := maxf(0.0, t - float(trail) * 0.012)
				var position: Vector3 = (shot.origin as Vector3).lerp(shot.target, 1.0 - (1.0 - p) * (1.0 - p))
				visible = _sprite(visible, position, 1.6 - float(trail) * 0.08, Color(1.0, 0.65, 0.2, 1.0 - float(trail) / 12.0))
		elif clock >= shot.burst and clock < float(shot.burst) + BURST_SECONDS:
			var age := clock - float(shot.burst)
			for direction in shot.directions:
				for trail in 3:
					var t := maxf(0.0, age - float(trail) * 0.08)
					var distance := float(shot.radius) * (1.0 - exp(-t * 1.3))
					var position: Vector3 = shot.target + direction * distance + Vector3.DOWN * (t * t * 1.6)
					var color: Color = shot.color
					color.a = maxf(0.0, 1.0 - age / BURST_SECONDS) * (1.0 - float(trail) * 0.25)
					visible = _sprite(visible, position, 1.6 - float(trail) * 0.3, color)
	sparks.multimesh.visible_instance_count = visible
	if clock >= duration:
		stop()


func replay_at(config: Dictionary, state: Dictionary) -> void:
	if not state.get("running", false):
		if running:
			stop()
		return
	if not replaying or replay_config != config:
		start(config, false)
		replaying = true
		replay_config = config.duplicate(true)
	clock = float(state.clock)
	advance(0.0, false)


func _sprite(index: int, point: Vector3, size: float, color: Color) -> int:
	sparks.multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size), point))
	sparks.multimesh.set_instance_custom_data(index, color)
	return index + 1


func _prepare_audio() -> void:
	if not sounds.is_empty():
		return
	launch_sound = _sound(false)
	burst_sound = _sound(true)
	for index in 64:
		var player := AudioStreamPlayer.new()
		player.name = "FireworksAudio%d" % index
		add_child(player)
		sounds.append(player)


func _play(stream: AudioStreamWAV, pitch: float = 1.0) -> void:
	if volume <= 0.0:
		return
	for player in sounds:
		if not player.playing:
			player.stream = stream
			player.volume_db = linear_to_db(volume)
			player.pitch_scale = pitch
			player.stream_paused = false
			player.play()
			return
	push_warning("Fireworks audio voice limit reached.")


static func _sound(burst: bool) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3987 if burst else 8391
	var seconds := 2.0 if burst else 1.5
	var count := int(seconds * RATE)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var low := 0.0
	var phase := 0.0
	for index in count:
		var t := float(index) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.035 if burst else 0.15)
		var sample: float
		if burst:
			sample = (low * 2.2 + noise * 0.22) * exp(-t * 3.2) + sin(TAU * 65.0 * t) * exp(-t * 8.0) * 0.38
		else:
			phase += TAU * (360.0 + 500.0 * t / seconds) / RATE
			sample = (sin(phase) * 0.22 + low * 0.5) * sin(PI * t / seconds)
		bytes.encode_s16(index * 2, roundi(clampf(sample * 0.65, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = bytes
	return stream
