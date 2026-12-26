extends Node3D

signal changed

const DEFAULTS := {
	"enabled": false, "position": [0.0, 0.0, 0.0], "heading": 0.0,
	"size": 1.0, "height": 2.2, "brightness": 4.0, "range": 18.0,
	"flicker": 0.35, "embers": 0.6, "smoke": 0.25, "wind": 1.0,
	"color": [1.0, 0.55, 0.22], "shadows": true,
	"sound": false, "volume": 0.35, "seed": 8137, "clock": 0.0,
}
const RANGES := {
	"heading": [0.0, 360.0], "size": [0.25, 3.0], "height": [0.3, 5.0],
	"brightness": [0.0, 16.0], "range": [2.0, 40.0], "flicker": [0.0, 1.0],
	"embers": [0.0, 1.0], "smoke": [0.0, 1.0], "wind": [0.0, 3.0],
	"volume": [0.0, 1.0], "seed": [0.0, 999999.0], "clock": [0.0, 1000000000.0],
}

var state: Dictionary = DEFAULTS.duplicate(true)
var light: OmniLight3D
var audio: AudioStreamPlayer3D
var wood: ShaderMaterial
var effects: Array[MultiMeshInstance3D] = []
var paused := false
var replaying := false
var fixed_step := false
var last_usec := 0


func _ready() -> void:
	last_usec = Time.get_ticks_usec()
	render_frame()


func _build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 49231
	_build_body(rng)
	_build_effects(rng)


func _build_body(rng: RandomNumberGenerator) -> void:
	wood = ShaderMaterial.new()
	wood.shader = load("res://bonfire_wood.gdshader")
	wood.set_shader_parameter("wood_color", load("res://bonfire/wood/Wood066_1K-JPG_Color.jpg"))
	wood.set_shader_parameter("wood_normal", load("res://bonfire/wood/Wood066_1K-JPG_NormalGL.jpg"))
	wood.set_shader_parameter("wood_roughness", load("res://bonfire/wood/Wood066_1K-JPG_Roughness.jpg"))
	for index in 7:
		var log := MeshInstance3D.new()
		log.name = "Log%d" % index
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = rng.randf_range(0.10, 0.15)
		cylinder.bottom_radius = rng.randf_range(0.12, 0.17)
		cylinder.height = rng.randf_range(1.7, 2.1)
		cylinder.radial_segments = 24
		cylinder.rings = 6
		log.mesh = cylinder
		log.material_override = wood
		add_child(log)
		var angle := float(index % 3) * TAU / 3.0 + float(index / 3) * 0.35
		log.position = Vector3(cos(angle) * 0.22, 0.18 + float(index / 3) * 0.16, sin(angle) * 0.22)
		log.rotation = Vector3(PI / 2.0 + rng.randf_range(-0.15, 0.15), angle, 0.0)


func _build_effects(rng: RandomNumberGenerator) -> void:
	for kind in 3:
		var particles := MultiMeshInstance3D.new()
		particles.name = ["Flames", "Embers", "Smoke"][kind]
		particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		particles.extra_cull_margin = 30.0
		particles.custom_aabb = AABB(Vector3(-150, -1, -150), Vector3(300, 90, 300))
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.use_custom_data = true
		instances.mesh = QuadMesh.new()
		instances.instance_count = [9, 96, 24][kind]
		for index in instances.instance_count:
			instances.set_instance_transform(index, Transform3D.IDENTITY)
			instances.set_instance_custom_data(index, Color(rng.randf(), rng.randf(), rng.randf(), float(index) / instances.instance_count))
		particles.multimesh = instances
		var material := ShaderMaterial.new()
		material.shader = load("res://bonfire_particles.gdshader")
		material.render_priority = 1
		material.set_shader_parameter("kind", kind)
		particles.material_override = material
		add_child(particles)
		effects.append(particles)
	light = OmniLight3D.new()
	light.name = "Firelight"
	light.omni_attenuation = 2.0
	add_child(light)
	audio = AudioStreamPlayer3D.new()
	audio.name = "Crackle"
	audio.unit_size = 3.0
	audio.max_distance = 40.0
	add_child(audio)


func _app() -> Node:
	return get_parent()


func _render_body(pulse: float, tint: Color) -> void:
	wood.set_shader_parameter("pulse", pulse)
	wood.set_shader_parameter("fire_color", tint)


func _light_height() -> float:
	return 0.6 + float(state.height) * 0.25


func _effect_scale() -> float:
	return 1.0


func _effect_origin() -> Vector3:
	return Vector3.ZERO


func _effect_clock() -> float:
	return state.clock


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "Invalid bonfire settings."
	for key in ["enabled", "shadows", "sound"]:
		if not data.get(key) is bool:
			return "Invalid bonfire " + key
	for key in RANGES:
		var value: Variant = data.get(key)
		if not (value is float or value is int) or not is_finite(float(value)) or value < RANGES[key][0] or value > RANGES[key][1]:
			return "Invalid bonfire " + key
	if float(data.seed) != floorf(float(data.seed)):
		return "Bonfire seed must be an integer."
	for key in ["position", "color"]:
		var value: Variant = data.get(key)
		if not value is Array or value.size() != 3:
			return "Invalid bonfire " + key
		for number in value:
			var bounds := [0.0, 1.0] if key == "color" else [-1000000.0, 1000000.0]
			if not (number is float or number is int) or not is_finite(float(number)) or number < bounds[0] or number > bounds[1]:
				return "Invalid bonfire " + key
	return ""


func _guard() -> String:
	var app := _app()
	if replaying or app.get_node("OfflineExport").active:
		return "Bonfire editing is unavailable during offline replay or rendering."
	if app.preview_paused:
		return "Resume the preview before editing the bonfire."
	return ""


func set_parameter(key: String, value: Variant) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if key not in DEFAULTS or key == "clock":
		return "Unknown or read-only bonfire parameter: " + key
	_advance()
	var candidate := state.duplicate(true)
	candidate[key] = value
	error = validate(candidate)
	if not error.is_empty():
		return error
	state = candidate
	render_frame()
	changed.emit()
	return ""


func _advance() -> void:
	var now := Time.get_ticks_usec()
	if not fixed_step:
		_advance_time(float(now - last_usec) / 1000000.0)
	last_usec = now


func _advance_time(delta: float) -> void:
	if not paused and not replaying and state.enabled:
		state.clock = minf(1000000000.0, float(state.clock) + delta)


func _process(delta: float) -> void:
	if paused or replaying:
		return
	if fixed_step:
		_advance_time(delta)
	else:
		_advance()
	if state.enabled:
		render_frame()


func set_paused(value: bool) -> void:
	_advance()
	paused = value


func settings_snapshot() -> Dictionary:
	_advance()
	return state.duplicate(true)


func apply_settings(data: Dictionary, replay: bool = false) -> String:
	var error := validate(data)
	if not error.is_empty():
		return error
	state = data.duplicate(true)
	replaying = replay
	last_usec = Time.get_ticks_usec()
	render_frame()
	changed.emit()
	return ""


func flicker_at(time: float) -> float:
	var phase := float(state.seed) * 0.013
	return 1.0 + float(state.flicker) * (0.5 * sin(time * 7.1 + phase) + 0.3 * sin(time * 13.7 + phase * 2.0) + 0.2 * sin(time * 2.3))


func render_frame() -> void:
	visible = state.enabled
	position = Vector3(state.position[0], state.position[1], state.position[2])
	rotation.y = deg_to_rad(state.heading)
	scale = Vector3.ONE * float(state.size)
	if light == null:
		if not state.enabled:
			return
		_build()
	var tint := Color(state.color[0], state.color[1], state.color[2])
	var pulse := flicker_at(state.clock)
	light.position.y = _light_height()
	light.light_color = tint
	light.light_energy = float(state.brightness) * pulse
	light.omni_range = state.range
	light.shadow_enabled = state.shadows
	_render_body(pulse, tint)
	var weather = _app().get_node("Weather")
	var wind: Array = weather.current_look().wind if weather.enabled else [0.3, 0.1]
	for kind in effects.size():
		var effect := effects[kind]
		effect.position = _effect_origin()
		effect.scale = Vector3.ONE * _effect_scale()
		effect.visible = state.enabled and (kind == 0 or float(state[["height", "embers", "smoke"][kind]]) > 0.0)
		var material: ShaderMaterial = effect.material_override
		material.set_shader_parameter("clock", _effect_clock())
		material.set_shader_parameter("seed", float(state.seed))
		material.set_shader_parameter("fire_height", float(state.height) / _effect_scale())
		material.set_shader_parameter("fire_color", tint)
		material.set_shader_parameter("pulse", pulse)
		material.set_shader_parameter("amount", 1.0 if kind == 0 else state[["height", "embers", "smoke"][kind]])
		material.set_shader_parameter("wind", Vector2(wind[0], wind[1]) * float(state.wind))
	audio.volume_db = linear_to_db(maxf(float(state.volume), 0.00001))
	audio.position.y = _effect_origin().y
	if state.enabled and state.sound and not replaying:
		if audio.stream == null:
			audio.stream = _crackle()
		if not audio.playing:
			audio.play()
	elif audio.playing:
		audio.stop()


func _crackle() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 81731
	var rate := 24000
	var count := rate * 8
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var low := 0.0
	var pop := 0.0
	for index in count:
		var noise := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.12)
		if rng.randf() < 0.0008:
			pop = rng.randf_range(0.2, 0.85)
		pop *= 0.991
		var envelope := minf(1.0, minf(float(index), float(count - 1 - index)) / 1200.0)
		var sample := clampf((low * 0.45 + noise * pop) * envelope, -1.0, 1.0)
		bytes.encode_s16(index * 2, roundi(sample * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = bytes
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = count
	return stream


func place_ray(origin: Vector3, direction: Vector3) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var hit := ground_hit(_app(), origin, direction)
	return hit.error if hit.has("error") else place_at(hit.position)


static func ground_hit(app: Node, origin: Vector3, direction: Vector3) -> Dictionary:
	if not origin.is_finite() or not direction.is_finite() or direction.length_squared() < 0.00000001:
		return {"error": "Choose a finite, nonzero placement ray."}
	var island = app.get_node("Island")
	if not island.is_visible_in_tree():
		return {"error": "Show the island before placing on land."}
	var start: Vector3 = island.to_local(origin)
	var ray: Vector3 = island.global_basis.inverse() * direction.normalized()
	var previous := INF
	for step in 1025:
		var distance := float(step) * 1.5
		var point := start + ray * distance
		var ground: Vector2 = island.ground_at(Vector2(point.x, point.z))
		var difference := point.y - ground.x
		if is_finite(previous) and previous > 0.0 and difference <= 0.0:
			var low := distance - 1.5
			var high := distance
			for iteration in 20:
				var middle := (low + high) * 0.5
				var sample := start + ray * middle
				if sample.y > island.ground_at(Vector2(sample.x, sample.z)).x:
					low = middle
				else:
					high = middle
			return {"position": island.to_global(start + ray * high)}
		previous = difference
	return {"error": "No island ground found. Aim at the beach within 1.5 km."}


func place_at(location: Vector3) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not location.is_finite():
		return "Choose finite ground coordinates."
	var hit := ground_position(_app(), location)
	if hit.has("error"):
		return hit.error
	var world: Vector3 = hit.position
	_advance()
	state.position = [world.x, world.y, world.z]
	state.enabled = true
	render_frame()
	changed.emit()
	return ""


static func ground_position(app: Node, location: Vector3) -> Dictionary:
	if not location.is_finite():
		return {"error": "Choose finite ground coordinates."}
	var island = app.get_node("Island")
	var local: Vector3 = island.to_local(location)
	var ground: Vector2 = island.ground_at(Vector2(local.x, local.z))
	if not island.is_visible_in_tree() or not is_finite(ground.x):
		return {"error": "Choose ground on the visible island."}
	local.y = ground.x
	var world: Vector3 = island.to_global(local)
	if world.y <= app.get_node("Ocean/Water").global_position.y + 0.02 or ground.y > 0.55:
		return {"error": "Choose dry, fairly level ground above the waterline."}
	return {"position": world + Vector3.UP * 0.02}
