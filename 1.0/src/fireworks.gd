extends Node3D

signal placement_changed(kind: String, id: String)

const CUES := {
	"start": "Show starts",
	"writing": "Sky-writing begins",
	"finale": "Closing message begins",
	"deactivate": "Swarm begins deactivation",
	"home": "Swarm departs for home",
}
const DEFAULTS := {
	"enabled": false, "cue": "home", "delay": 0.0,
	"version": 4.0,
	"pairs": [
		{"id": "pair-1", "raft_position": [-75.0, 0.0, -180.0], "raft_rotation": [0.0, 0.0, 0.0], "cannon_position": [0.0, 1.07, 0.0], "cannon_rotation": [0.0, 0.0, 0.0]},
		{"id": "pair-2", "raft_position": [0.0, 0.0, -180.0], "raft_rotation": [0.0, 0.0, 0.0], "cannon_position": [0.0, 1.07, 0.0], "cannon_rotation": [0.0, 0.0, 0.0]},
		{"id": "pair-3", "raft_position": [75.0, 0.0, -180.0], "raft_rotation": [0.0, 0.0, 0.0], "cannon_position": [0.0, 1.07, 0.0], "cannon_rotation": [0.0, 0.0, 0.0]},
	],
	"palette": "mixed", "style": "mixed",
	"count": 12.0, "firing_duration": 10.0, "volley_size": 3.0, "frequency": 1.5, "jitter": 0.25,
	"height": 80.0, "height_variation": 0.25, "spread": 30.0,
	"radius": 18.0, "radius_variation": 0.3, "flight": 2.5,
	"seed": 4721.0, "volume": 0.7, "whistle_pitch": 0.0,
	"whistle_volume": 1.0, "explosion_volume": 1.0, "explosion_depth": 0.7, "explosion_tail": 3.0,
}
const RANGES := {
	"delay": [0.0, 120.0], "count": [1.0, 60.0], "volley_size": [1.0, 12.0], "frequency": [0.1, 10.0],
	"jitter": [0.0, 1.0], "height": [5.0, 500.0], "height_variation": [0.0, 1.0],
	"spread": [0.0, 200.0], "radius": [1.0, 100.0], "radius_variation": [0.0, 1.0],
	"flight": [0.5, 10.0], "seed": [0.0, 999999.0], "volume": [0.0, 1.0],
	"whistle_pitch": [-12.0, 12.0],
	"whistle_volume": [0.0, 2.0], "explosion_volume": [0.0, 2.0],
	"explosion_depth": [0.0, 1.0], "explosion_tail": [0.5, 5.0],
	"firing_duration": [0.1, 600.0],
}
const DECK_HEIGHT := 1.0
const SPARKS := 64
const BURST_SECONDS := 3.5
const SOUND_SECONDS := 2.0
const RATE := 22050
const MAX_PAIRS := 8
const MAX_SCHEDULED_SHELLS := 1200
const MIN_INTERVAL := 0.001
const PALETTES := {"mixed": "Mixed colors", "warm": "Warm colors", "cool": "Cool colors", "gold": "Gold"}
const STYLES := {"mixed": "Mixed shapes", "round": "Round", "ring": "Ring", "willow": "Willow"}
const POSE_KEYS := ["raft_position", "raft_rotation", "cannon_position", "cannon_rotation"]
const AUDIO_OPTIONS := ["whistle_pitch", "whistle_volume", "explosion_volume", "explosion_depth", "explosion_tail"]
const BOOM_SIZES := [5.0, 15.0, 35.0, 75.0]

var raft: Node3D
var cannon: Node3D
var pairs: Dictionary = {}
var sparks: MultiMeshInstance3D
var sounds: Array[AudioStreamPlayer] = []
var launch_sound: AudioStreamWAV
var burst_sound: AudioStreamWAV
var whistle_sounds: Array[AudioStreamWAV] = []
var explosion_sounds: Dictionary = {}
var explosion_peaks: Dictionary = {}
var explosion_signature: Dictionary = {}
var shots: Array[Dictionary] = []
var clock := 0.0
var duration := 0.0
var running := false
var previewing := false
var volume := 0.0
var flight_time := 0.0
var explosions := 0
var scheduled_explosions := 0
var burst_lifetime := BURST_SECONDS
var replaying := false
var replay_config: Dictionary = {}
var effect_config: Dictionary = {}
var mix_gain := 1.0


static func validate(data: Variant) -> String:
	if not data is Dictionary or not data.get("enabled") is bool or data.get("cue") not in CUES:
		return "Invalid fireworks enable or cue setting."
	var version: Variant = data.get("version", 1)
	if not (version is int or version is float) or not is_finite(float(version)) \
			or float(version) not in [1.0, 2.0, 3.0, 4.0]:
		return "Invalid fireworks version."
	for key in RANGES:
		if (key == "count" and int(version) >= 4) or (key == "firing_duration" and int(version) < 4):
			continue
		var value: Variant = data.get(key, DEFAULTS[key] if key in AUDIO_OPTIONS else null)
		var limits: Array = RANGES[key]
		if not (value is int or value is float) or not is_finite(float(value)) or value < limits[0] or value > limits[1]:
			return "Invalid fireworks " + key + "."
		if key in ["count", "volley_size", "seed"] and float(value) != floorf(float(value)):
			return "Fireworks %s must be an integer." % key
	if int(version) >= 4 and _volley_times(data).size() * int(data.volley_size) > MAX_SCHEDULED_SHELLS:
		return "This firing window schedules more than %d shells. Reduce the window, frequency, or shells per volley." % MAX_SCHEDULED_SHELLS
	var records: Variant = data.get("pairs") if int(version) >= 2 else [data]
	if not records is Array or records.is_empty() or records.size() > MAX_PAIRS:
		return "Choose between 1 and %d fireworks raft/cannon pairs." % MAX_PAIRS
	if int(version) >= 2 and (data.get("palette") not in PALETTES or data.get("style") not in STYLES):
		return "Invalid fireworks palette or burst style."
	var ids := {}
	for record in records:
		if not record is Dictionary:
			return "Invalid fireworks pair."
		if int(version) >= 2:
			var id: Variant = record.get("id")
			if not id is String or id.is_empty() or id.length() > 64 or "\n" in id or "\r" in id or ids.has(id):
				return "Invalid or duplicate fireworks pair identity."
			ids[id] = true
		for key in POSE_KEYS:
			var values: Variant = record.get(key)
			if not values is Array or values.size() != 3:
				return "Invalid fireworks " + key + "."
			for value in values:
				if not (value is int or value is float) or not is_finite(float(value)) or absf(float(value)) > 100000.0:
					return "Invalid fireworks " + key + "."
	return ""


static func pair_records(config: Dictionary) -> Array:
	if int(config.get("version", 1)) >= 2:
		return config.pairs
	var pair := {"id": "pair-1"}
	for key in POSE_KEYS:
		pair[key] = config[key].duplicate()
	return [pair]


static func upgraded(config: Dictionary) -> Dictionary:
	var result := config.duplicate(true)
	var version := int(result.get("version", 1))
	if version == 1:
		result.pairs = pair_records(result)
		result.palette = "mixed"
		result.style = "mixed"
		for key in POSE_KEYS:
			result.erase(key)
		result.version = 3.0
	if version < 4:
		var volleys := ceili(float(result.count) / float(result.volley_size))
		result.firing_duration = clampf(float(volleys) / float(result.frequency), 0.1, 600.0)
		result.version = 4.0
	for key in AUDIO_OPTIONS:
		if not result.has(key):
			result[key] = DEFAULTS[key]
	return result


static func _volley_times(config: Dictionary) -> PackedFloat64Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(config.seed) + 104729
	var mean := 1.0 / float(config.frequency)
	var randomness := float(config.jitter)
	var low := maxf(MIN_INTERVAL, mean * (1.0 - randomness))
	var high := mean * (1.0 + randomness)
	var times := PackedFloat64Array()
	var at := 0.0
	var max_volleys := floori(float(MAX_SCHEDULED_SHELLS) / float(config.volley_size))
	while at < float(config.firing_duration) and times.size() <= max_volleys:
		times.append(at)
		at += rng.randf_range(low, high)
	return times


func _make_pair(id: String) -> Dictionary:
	var new_raft := Node3D.new()
	new_raft.name = "Raft"
	add_child(new_raft)
	_box(new_raft, Vector3(12.0, 1.0, 8.0), Vector3(0, 0.5, 0), Color(0.26, 0.15, 0.07))
	for x in [-4.5, -1.5, 1.5, 4.5]:
		_box(new_raft, Vector3(2.85, 0.12, 7.8), Vector3(x, 1.01, 0), Color(0.42, 0.28, 0.14))
	var new_cannon := Node3D.new()
	new_cannon.name = "Cannon"
	new_raft.add_child(new_cannon)
	_box(new_cannon, Vector3(5.0, 0.45, 3.2), Vector3(0, 0.23, 0), Color(0.12, 0.13, 0.15))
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
			new_cannon.add_child(tube)
	return {"id": id, "raft": new_raft, "cannon": new_cannon}


func _ready() -> void:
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
	var records := pair_records(config)
	var wanted := {}
	for record in records:
		var id: String = record.id
		wanted[id] = true
		if not pairs.has(id):
			pairs[id] = _make_pair(id)
		for kind in ["raft", "cannon"]:
			var node: Node3D = pairs[id][kind]
			var position_values: Array = record[kind + "_position"]
			var rotation_values: Array = record[kind + "_rotation"]
			node.position = Vector3(position_values[0], position_values[1], position_values[2])
			node.rotation_degrees = Vector3(rotation_values[0], rotation_values[1], rotation_values[2])
			node.visible = config.enabled
	for id in pairs.keys():
		if not wanted.has(id):
			pairs[id].raft.queue_free()
			pairs.erase(id)
	raft = pairs[records[0].id].raft
	cannon = pairs[records[0].id].cannon


func place_cannon(config: Dictionary) -> void:
	config.cannon_position = [0.0, DECK_HEIGHT + 0.07, 0.0]
	config.cannon_rotation = [0.0, 0.0, 0.0]


func center_cannon(id: String = "pair-1") -> String:
	var swarm: Node = get_parent().get_node("Swarm")
	if swarm.replaying or get_parent().offline_export.active or get_parent().preview_paused:
		return "Resume preview and finish replay or rendering before placing the cannon."
	if swarm.show_controller.active:
		return "Stop the swarm show before placing the cannon."
	var show: Dictionary = swarm.state.show.duplicate(true)
	var config: Dictionary = show.get("fireworks", DEFAULTS).duplicate(true)
	var record := _find_pair(pair_records(config), id)
	if record.is_empty():
		return "Apply the new pair before placing its cannon."
	place_cannon(record)
	if int(config.get("version", 1)) == 1:
		for key in POSE_KEYS:
			config[key] = record[key]
	var error := validate(config)
	if not error.is_empty():
		return error
	show.fireworks = config
	swarm.state.show = show
	swarm.changed.emit()
	placement_changed.emit("cannon", id)
	return ""


static func _find_pair(records: Array, id: String) -> Dictionary:
	for record in records:
		if record.id == id:
			return record
	return {}


func apply_pose(kind: String, id: String, pose: Transform3D) -> String:
	var swarm: Node = get_parent().get_node("Swarm")
	if swarm.show_controller.active:
		return "Stop the swarm show before moving the raft or cannon."
	var show: Dictionary = swarm.state.show.duplicate(true)
	var config: Dictionary = show.get("fireworks", DEFAULTS).duplicate(true)
	var record := _find_pair(pair_records(config), id)
	if record.is_empty() or not pairs.has(id):
		return "The fireworks pair no longer exists."
	var local: Transform3D = pairs[id].raft.global_transform.affine_inverse() * pose if kind == "cannon" else global_transform.affine_inverse() * pose
	var angles := local.basis.orthonormalized().get_euler() * 180.0 / PI
	record[kind + "_position"] = [local.origin.x, local.origin.y, local.origin.z]
	record[kind + "_rotation"] = [angles.x, angles.y, angles.z]
	if int(config.get("version", 1)) == 1:
		for key in POSE_KEYS:
			config[key] = record[key]
	var error := validate(config)
	if not error.is_empty():
		return error
	show.fireworks = config
	swarm.state.show = show
	swarm.changed.emit()
	placement_changed.emit(kind, id)
	return ""


func cue(milestone: String) -> void:
	var config: Dictionary = get_parent().get_node("Swarm").state.show.get("fireworks", DEFAULTS)
	if config.enabled and config.cue == milestone:
		start(config, false)


func start(config: Dictionary, preview: bool) -> void:
	stop()
	explosions = 0
	scheduled_explosions = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(config.seed)
	var version := int(config.get("version", 1))
	var legacy := version == 1
	var volley_times := _volley_times(config) if version >= 4 else PackedFloat64Array()
	var shell_count := volley_times.size() * int(config.volley_size) if version >= 4 else int(config.count)
	if version >= 4 and shell_count > MAX_SCHEDULED_SHELLS:
		push_error("The fireworks firing window exceeds the scheduled shell limit.")
		return
	var records := pair_records(config).duplicate(true)
	records.sort_custom(func(a, b): return a.id < b.id)
	effect_config = config.duplicate(true)
	scheduled_explosions = shell_count
	volume = float(config.volume)
	flight_time = float(config.flight)
	var sound_tail := float(config.get("explosion_tail", DEFAULTS.explosion_tail)) if version >= 3 and volume > 0.0 \
		and float(config.get("explosion_volume", DEFAULTS.explosion_volume)) > 0.0 else SOUND_SECONDS
	burst_lifetime = maxf(BURST_SECONDS, sound_tail) if version >= 4 else BURST_SECONDS
	if volume > 0.0:
		_prepare_audio()
		if not legacy:
			whistle_sounds.clear()
			for variant in 3:
				whistle_sounds.append(_whistle(flight_time, int(config.seed) + variant * 7919,
					float(config.get("whistle_pitch", DEFAULTS.whistle_pitch))))
	clock = -float(config.delay) if not preview else 0.0
	duration = float(config.firing_duration) if version >= 4 else 0.0
	var at := 0.0
	for index in shell_count:
		if version >= 4:
			at = volley_times[floori(float(index) / float(config.volley_size))]
		elif index % int(config.volley_size) == 0:
			var volley := floori(float(index) / float(config.volley_size))
			at = maxf(0.0, (float(volley) + rng.randf_range(-float(config.jitter), float(config.jitter))) / float(config.frequency))
		var record: Dictionary = records[0 if legacy else index % records.size()]
		var transform: Transform3D = cannon.global_transform if legacy else _cannon_transform(record)
		var origin := transform * Vector3(0, 1.9, 0)
		var height := float(config.height) * (1.0 + rng.randf_range(-float(config.height_variation), float(config.height_variation)))
		var target := origin + transform.basis * Vector3(rng.randf_range(-float(config.spread), float(config.spread)),
			height, rng.randf_range(-float(config.spread), float(config.spread)))
		var radius := float(config.radius) * (1.0 + rng.randf_range(-float(config.radius_variation), float(config.radius_variation)))
		var color := Color.from_hsv(rng.randf(), rng.randf_range(0.55, 1.0), 1.0)
		var style := "round"
		if not legacy:
			style = str(config.style)
			if style == "mixed":
				style = ["round", "ring", "willow"][rng.randi_range(0, 2)]
			var hue := color.h
			match config.palette:
				"warm": hue = fposmod(hue * 0.18 - 0.04, 1.0)
				"cool": hue = 0.48 + hue * 0.3
				"gold": hue = 0.09 + hue * 0.05
			color = Color.from_hsv(hue, color.s, 1.0)
		var directions := PackedVector3Array()
		for spark in SPARKS:
			var y := rng.randf_range(-1.0, 1.0)
			var angle := rng.randf_range(0.0, TAU)
			var horizontal := sqrt(maxf(0.0, 1.0 - y * y))
			var direction := Vector3(cos(angle) * horizontal, y, sin(angle) * horizontal)
			if style == "ring":
				y *= 0.12
				horizontal = sqrt(maxf(0.0, 1.0 - y * y))
				direction = transform.basis.orthonormalized() * Vector3(cos(angle) * horizontal, sin(angle) * horizontal, y)
			directions.append(direction * rng.randf_range(0.7, 1.0))
		var burst_at := at + float(config.flight)
		var shot := {"launch": at, "burst": burst_at, "origin": origin, "target": target,
			"radius": radius, "color": color, "directions": directions, "launched": false, "exploded": false}
		if not legacy:
			shot.pair_id = record.id
			shot.style = style
			shot.voice = floori(float(index) / float(config.volley_size)) % 3
		shots.append(shot)
		duration = maxf(duration, burst_at + maxf(burst_lifetime, sound_tail))
	if version >= 3 and volume > 0.0 and float(config.get("explosion_volume", DEFAULTS.explosion_volume)) > 0.0:
		_prepare_explosions(config)
	mix_gain = 1.0 if legacy else _mix_headroom()
	var capacity := _peak_active_shots() if version >= 4 else shots.size()
	sparks.multimesh.instance_count = capacity * (12 + SPARKS * 3)
	sparks.multimesh.visible_instance_count = 0
	running = true
	previewing = preview


func _peak_active_shots() -> int:
	var edges: Array[Dictionary] = []
	for shot in shots:
		edges.append({"time": shot.launch, "change": 1})
		edges.append({"time": float(shot.burst) + burst_lifetime, "change": -1})
	edges.sort_custom(func(a, b): return a.time < b.time)
	var active := 0
	var maximum := 0
	var index := 0
	while index < edges.size():
		var time: float = edges[index].time
		while index < edges.size() and float(edges[index].time) == time:
			active += int(edges[index].change)
			index += 1
		maximum = maxi(maximum, active)
	return maximum


func _mix_headroom() -> float:
	var events: Array[Dictionary] = []
	var launches := {}
	var bursts := {}
	var modern := int(effect_config.get("version", 1)) >= 3
	var whistle_level := float(effect_config.get("whistle_volume", 1.0)) if modern else 1.0
	var explosion_level := float(effect_config.get("explosion_volume", 1.0)) if modern else 1.0
	var tail := float(effect_config.get("explosion_tail", DEFAULTS.explosion_tail)) if modern else SOUND_SECONDS
	for shot in shots:
		if not launches.has(shot.launch):
			launches[shot.launch] = true
			events.append({"time": shot.launch, "duration": flight_time, "peak": 0.575 * whistle_level})
		var peak := explosion_level * _boom_gain(float(shot.radius)) \
			* float(explosion_peaks.get(_boom_class(float(shot.radius)), 1.0)) * 1.1 if modern else 1.0
		if not bursts.has(shot.burst):
			bursts[shot.burst] = {"time": shot.burst, "duration": tail, "peak": peak}
			events.append(bursts[shot.burst])
		elif modern:
			bursts[shot.burst].peak = maxf(bursts[shot.burst].peak, peak)
	var maximum := 0.0
	if int(effect_config.get("version", 1)) >= 4:
		var edges: Array[Dictionary] = []
		for event in events:
			edges.append({"time": event.time, "change": float(event.peak)})
			edges.append({"time": float(event.time) + float(event.duration), "change": -float(event.peak)})
		edges.sort_custom(func(a, b): return a.time < b.time)
		var active := 0.0
		var index := 0
		while index < edges.size():
			var time: float = edges[index].time
			while index < edges.size() and float(edges[index].time) == time:
				active += float(edges[index].change)
				index += 1
			maximum = maxf(maximum, active)
	else:
		for event in events:
			var peak := 0.0
			for other in events:
				if other.time <= event.time and event.time < other.time + other.duration:
					peak += float(other.peak)
			maximum = maxf(maximum, peak)
	return minf(1.0, 0.9 / maxf(0.9, maximum * (1.0 if modern else volume)))


static func _boom_gain(radius: float) -> float:
	return clampf(sqrt(maxf(0.0, radius) / 18.0), 0.2, 2.5)


static func _boom_class(radius: float) -> int:
	if radius < 10.0:
		return 0
	if radius < 25.0:
		return 1
	if radius < 55.0:
		return 2
	return 3


func _prepare_explosions(config: Dictionary) -> void:
	var signature := {"seed": int(config.seed), "depth": float(config.get("explosion_depth", DEFAULTS.explosion_depth)),
		"tail": float(config.get("explosion_tail", DEFAULTS.explosion_tail))}
	if signature != explosion_signature:
		explosion_sounds.clear()
		explosion_peaks.clear()
		explosion_signature = signature
	for shot in shots:
		var level := _boom_class(float(shot.radius))
		if not explosion_sounds.has(level):
			var stream := _explosion(signature.tail, signature.depth, BOOM_SIZES[level], signature.seed + level * 3571)
			explosion_sounds[level] = stream
			var maximum := 0
			var bytes := stream.data
			for offset in range(0, bytes.size(), 2):
				maximum = maxi(maximum, absi(bytes.decode_s16(offset)))
			explosion_peaks[level] = float(maximum) / 32768.0


func _cannon_transform(record: Dictionary) -> Transform3D:
	var transforms: Array[Transform3D] = []
	for kind in ["raft", "cannon"]:
		var p: Array = record[kind + "_position"]
		var r: Array = record[kind + "_rotation"]
		transforms.append(Transform3D(Basis.from_euler(Vector3(r[0], r[1], r[2]) * PI / 180.0),
			Vector3(p[0], p[1], p[2])))
	return global_transform * transforms[0] * transforms[1]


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
	var modern := int(effect_config.get("version", 1)) >= 3
	var explosion_level := float(effect_config.get("explosion_volume", DEFAULTS.explosion_volume)) if modern else 1.0
	var loudest := {}
	if modern and audible and volume > 0.0 and explosion_level > 0.0:
		for shot in shots:
			if clock >= shot.burst and not shot.exploded \
					and (not loudest.has(shot.burst) or shot.radius > loudest[shot.burst].radius):
				loudest[shot.burst] = shot
	for shot in shots:
		if clock >= shot.launch and not shot.launched:
			shot.launched = true
			if audible and volume > 0.0 and not played_launches.has(shot.launch):
				if int(effect_config.get("version", 1)) == 1:
					_play(launch_sound, 1.5 / flight_time)
				else:
					var level := float(effect_config.get("whistle_volume", DEFAULTS.whistle_volume)) if modern else 1.0
					_play(whistle_sounds[shot.voice], 1.0, level)
				played_launches[shot.launch] = true
		if clock >= shot.burst and not shot.exploded:
			shot.exploded = true
			explosions += 1
			if not modern and audible and not played_bursts.has(shot.burst):
				_play(burst_sound)
				played_bursts[shot.burst] = true
		if clock >= shot.launch and clock < shot.burst:
			var t := (clock - float(shot.launch)) / (float(shot.burst) - float(shot.launch))
			for trail in 12:
				var p := maxf(0.0, t - float(trail) * 0.012)
				var position: Vector3 = (shot.origin as Vector3).lerp(shot.target, 1.0 - (1.0 - p) * (1.0 - p))
				visible = _sprite(visible, position, 1.6 - float(trail) * 0.08, Color(1.0, 0.65, 0.2, 1.0 - float(trail) / 12.0))
		elif clock >= shot.burst and clock < float(shot.burst) + burst_lifetime:
			var age := clock - float(shot.burst)
			for direction in shot.directions:
				for trail in 3:
					var t := maxf(0.0, age - float(trail) * 0.08)
					var distance := float(shot.radius) * (1.0 - exp(-t * 1.3))
					var gravity := 3.2 if shot.get("style", "") == "willow" else 1.6
					var position: Vector3 = shot.target + direction * distance + Vector3.DOWN * (t * t * gravity)
					var color: Color = shot.color
					color.a = maxf(0.0, 1.0 - age / burst_lifetime) * (1.0 - float(trail) * 0.25)
					visible = _sprite(visible, position, 1.6 - float(trail) * 0.3, color)
	for shot in loudest.values():
		_play(explosion_sounds[_boom_class(float(shot.radius))], 1.0, explosion_level * _boom_gain(float(shot.radius)))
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


func _play(stream: AudioStreamWAV, pitch: float = 1.0, level: float = 1.0) -> void:
	if volume <= 0.0 or level <= 0.0:
		return
	for player in sounds:
		if not player.playing:
			player.stream = stream
			player.volume_db = linear_to_db(volume * mix_gain * level)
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


static func _explosion(seconds: float, depth: float, size: float, seed_value: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var count := int(seconds * RATE)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var bass_frequency := clampf(78.0 * pow(18.0 / size, 0.28) * lerpf(1.2, 0.7, depth), 30.0, 145.0)
	var phase := 0.0
	var body := 0.0
	var rumble := 0.0
	for index in count:
		var t := float(index) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		body = lerpf(body, noise, 0.035)
		rumble = lerpf(rumble, noise, 0.008)
		phase += TAU * bass_frequency * (1.0 + 0.9 * exp(-t * 12.0)) / RATE
		var tail := exp(-3.0 * t / seconds)
		var crack := noise * lerpf(0.35, 0.15, depth) * exp(-t * 22.0)
		var thump := sin(phase) * lerpf(0.24, 0.46, depth) * exp(-t * 2.8)
		var rolling := (body * lerpf(0.8, 1.4, depth) + rumble * lerpf(1.3, 2.7, depth)) * tail
		var envelope := minf(1.0, t / 0.004) * minf(1.0, (seconds - t) / 0.15)
		bytes.encode_s16(index * 2, roundi(clampf((crack + thump + rolling) * envelope, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = bytes
	return stream


static func _whistle(seconds: float, seed_value: int, pitch: float = 0.0) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var base := rng.randf_range(1450.0, 1700.0)
	var rise := rng.randf_range(450.0, 750.0)
	var count := int(seconds * RATE)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var phase := 0.0
	var low := 0.0
	var pitch_factor := pow(2.0, pitch / 12.0)
	for index in count:
		var t := float(index) / RATE
		var progress := t / seconds
		var noise := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.18)
		var frequency := (base + rise * (1.0 - exp(-progress * 3.0)) + 35.0 * sin(TAU * 5.2 * t)) * pitch_factor
		phase += TAU * frequency / RATE
		var envelope := minf(1.0, t / 0.12) * minf(1.0, (seconds - t) / 0.18)
		var whistle := (sin(phase) * 0.22 + sin(phase * 2.0) * 0.035 + low * 0.18) * envelope
		var whoosh := noise * exp(-t * 8.0) * 0.14
		bytes.encode_s16(index * 2, roundi(clampf(whistle + whoosh, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = bytes
	return stream
