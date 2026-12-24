extends Node3D

const DEFAULTS := {
	"enabled": false, "direction": 120.0, "elevation": 15.0,
	"diameter": 0.518, "phase": 0.5, "roll": 0.0, "brightness": 1.0,
	"glow": 0.15, "earthshine": 0.02, "light_energy": 0.03,
	"lower": -7.0, "upper": 45.0, "duration": 30.0, "elapsed": 0.0,
	"motion": "idle", "held": false,
	"detail": 0.6, "softness": 1.0, "haze": 0.03,
	"color": [1.0, 1.0, 1.0], "glow_color": [1.0, 1.0, 1.0],
	"light_color": [1.0, 1.0, 1.0], "link_colors": true,
}
# The old shader's linear glow color is converted to sRGB for the color picker.
const LEGACY_APPEARANCE := {
	"detail": 1.0, "softness": 0.0, "haze": 0.0,
	"color": [1.0, 1.0, 1.0], "glow_color": [0.7977377, 0.8543058, 0.9776916],
	"light_color": [0.7, 0.8, 1.0], "link_colors": false,
}
const COLOR_KEYS := ["color", "glow_color", "light_color"]
const PALETTES := {
	"Natural": Color(1.0, 1.0, 1.0), "Warm": Color(1.0, 0.8, 0.55),
	"Amber": Color(1.0, 0.5, 0.18), "Blood red": Color(0.85, 0.12, 0.04),
}
const RANGES := {
	"direction": [0.0, 360.0], "elevation": [-15.0, 85.0],
	"diameter": [0.05, 10.0], "phase": [0.0, 1.0], "roll": [-180.0, 180.0],
	"brightness": [0.0, 5.0], "glow": [0.0, 3.0], "earthshine": [0.0, 0.2],
	"light_energy": [0.0, 0.2], "lower": [-15.0, 85.0], "upper": [-15.0, 85.0],
	"duration": [0.0, 3600.0], "elapsed": [0.0, 3600.0],
	"detail": [0.0, 1.0], "softness": [0.0, 5.0], "haze": [0.0, 1.0],
}

var state: Dictionary = DEFAULTS.duplicate(true)
var light: DirectionalLight3D
@onready var weather = get_parent()


func _ready() -> void:
	light = DirectionalLight3D.new()
	light.name = "MoonLight"
	# The sky renders the Moon explicitly; it must not replace LIGHT0 (the Sun).
	light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	light.light_color = Color(0.7, 0.8, 1.0)
	light.shadow_enabled = true
	add_child(light)
	light.hide()
	RenderingServer.frame_pre_draw.connect(_update_view)


func _update_view() -> void:
	if not weather.enabled or not state.enabled or weather.sky_material == null:
		return
	var camera: Camera3D = weather.app.ocean.get_node("Camera")
	weather.sky_material.set_shader_parameter("moon_view", camera.global_basis.orthonormalized().transposed())


func set_parameter(key: String, value: float) -> String:
	var error: String = weather._guard()
	if not error.is_empty():
		return error
	if key not in RANGES or key in ["elapsed", "duration"]:
		return "Unknown or read-only Moon parameter: " + key
	var limits: Array = RANGES[key]
	if not weather._number(value, limits[0], limits[1]):
		return "Moon %s must be between %s and %s." % [key, limits[0], limits[1]]
	if (key == "lower" and value >= state.upper) or (key == "upper" and value <= state.lower):
		return "Moon upper elevation must be higher than lower elevation."
	weather._advance(Time.get_ticks_usec())
	state[key] = value
	if key == "elevation":
		state.motion = "idle"
		state.held = false
	_update()
	return ""


func set_enabled(value: bool) -> String:
	var error: String = weather._guard()
	if not error.is_empty():
		return error
	weather._advance(Time.get_ticks_usec())
	state.enabled = value
	_update()
	return ""


func set_color(key: String, value: Color) -> String:
	var error: String = weather._guard()
	if not error.is_empty():
		return error
	if key not in COLOR_KEYS or value.a != 1.0 or not _valid_color([value.r, value.g, value.b]):
		return "Choose an opaque Moon color with finite RGB components between 0 and 1."
	if key != "color" and state.link_colors:
		return "Unlink Moon colors before changing glow or scene moonlight independently."
	weather._advance(Time.get_ticks_usec())
	state[key] = [value.r, value.g, value.b]
	_update()
	return ""


func set_link_colors(value: bool) -> String:
	var error: String = weather._guard()
	if not error.is_empty():
		return error
	weather._advance(Time.get_ticks_usec())
	if state.link_colors and not value:
		state.glow_color = state.color.duplicate()
		state.light_color = state.color.duplicate()
	state.link_colors = value
	_update()
	return ""


func set_palette(name: String) -> String:
	var error: String = weather._guard()
	if not error.is_empty():
		return error
	if name not in PALETTES:
		return "Choose a known Moon color palette."
	weather._advance(Time.get_ticks_usec())
	var color: Color = PALETTES[name]
	state.color = [color.r, color.g, color.b]
	state.link_colors = true
	_update()
	return ""


func reset_appearance() -> String:
	var error: String = weather._guard()
	if not error.is_empty():
		return error
	weather._advance(Time.get_ticks_usec())
	for key in LEGACY_APPEARANCE:
		state[key] = DEFAULTS[key].duplicate() if DEFAULTS[key] is Array else DEFAULTS[key]
	_update()
	return ""


func color_for(key: String) -> Color:
	var values: Array = state.color if state.link_colors else state[key]
	return Color(values[0], values[1], values[2])


func transmission() -> float:
	# Kasten-Young relative optical air mass; clamp below the horizon to its limit.
	var height := maxf(elevation(), 0.0)
	var air_mass := 1.0 / (sin(deg_to_rad(height)) + 0.50572 * pow(height + 6.07995, -1.6364))
	return exp(-float(state.haze) * air_mass)


func use_camera_heading() -> String:
	var camera: Camera3D = weather.app.ocean.get_node("Camera")
	var forward := -camera.global_basis.z
	if Vector2(forward.x, forward.z).length_squared() < 0.000001:
		return "Aim the camera toward the horizon, not straight up or down."
	return set_parameter("direction", fposmod(rad_to_deg(atan2(forward.x, -forward.z)), 360.0))


func start_motion(motion: String, seconds: float, progress: float = 0.0, hold: bool = false) -> String:
	var error: String = weather._guard()
	if not error.is_empty():
		return error
	if not weather.enabled:
		return "Enable weather (for example Moonlit Night) before starting Moon motion."
	if motion not in ["rise", "set"] or not weather._number(seconds, 0.0, 3600.0) or not weather._number(progress, 0.0, 1.0) or (hold and seconds == 0.0):
		return "Choose Moon rise/set, 0-3600 seconds (positive for preview), and progress between 0 and 1."
	weather._advance(Time.get_ticks_usec())
	state.enabled = true
	state.motion = motion
	state.duration = seconds
	state.elapsed = seconds * progress
	state.held = hold
	_update()
	return ""


func hold_motion() -> String:
	var error: String = weather._guard()
	if not error.is_empty():
		return error
	weather._advance(Time.get_ticks_usec())
	state.held = true
	_update()
	return ""


func resume_motion() -> String:
	var error: String = weather._guard()
	if not error.is_empty():
		return error
	if not weather.enabled or not state.enabled or state.motion == "idle" or not state.held or state.elapsed >= state.duration:
		return "Preview or hold an unfinished Moon rise/set before resuming."
	weather._advance(Time.get_ticks_usec())
	state.held = false
	_update()
	return ""


func reset_settings() -> String:
	var error: String = weather._guard()
	if not error.is_empty():
		return error
	weather._advance(Time.get_ticks_usec())
	state = DEFAULTS.duplicate(true)
	_update()
	return ""


func _update() -> void:
	weather._apply()
	weather.changed.emit()


func advance(seconds: float) -> void:
	if state.enabled and not state.held and state.motion != "idle":
		state.elapsed = minf(state.duration, float(state.elapsed) + seconds)


func elevation() -> float:
	if state.motion == "idle":
		return state.elevation
	var weight := 1.0 if state.duration == 0.0 else clampf(state.elapsed / state.duration, 0.0, 1.0)
	weight = smoothstep(0.0, 1.0, weight)
	return lerpf(state.lower, state.upper, weight) if state.motion == "rise" else lerpf(state.upper, state.lower, weight)


func illuminated_fraction() -> float:
	return (1.0 - cos(TAU * float(state.phase))) * 0.5


func phase_name() -> String:
	var names := ["New Moon", "Waxing crescent", "First quarter", "Waxing gibbous", "Full Moon", "Waning gibbous", "Last quarter", "Waning crescent"]
	return names[int(floor(float(state.phase) * 8.0 + 0.5)) % 8]


func apply_to_sky(material: ShaderMaterial) -> void:
	global_rotation_degrees = Vector3(-elevation(), 180.0 - float(state.direction), 0.0)
	var direction := global_basis.z.normalized()
	material.set_shader_parameter("moon_enabled", state.enabled)
	material.set_shader_parameter("moon_direction", direction)
	for key in ["diameter", "phase", "roll", "brightness", "glow", "earthshine", "detail", "softness"]:
		material.set_shader_parameter("moon_" + key, state[key])
	var attenuation := transmission()
	material.set_shader_parameter("moon_transmission", attenuation)
	material.set_shader_parameter("moon_color", color_for("color"))
	material.set_shader_parameter("moon_glow_color", color_for("glow_color"))
	light.light_color = color_for("light_color")
	light.visible = state.enabled and direction.y > 0.0
	var alpha := acos(clampf(-cos(TAU * float(state.phase)), -1.0, 1.0))
	var phase_light := (sin(alpha) + (PI - alpha) * cos(alpha)) / PI
	light.light_energy = state.light_energy * maxf(0.0, phase_light) * smoothstep(0.0, 0.01, direction.y) * attenuation


func snapshot() -> Dictionary:
	return state.duplicate(true)


func restore(data: Dictionary, offset: float) -> void:
	state = data.duplicate(true)
	for key in LEGACY_APPEARANCE:
		if not state.has(key):
			state[key] = LEGACY_APPEARANCE[key].duplicate() if LEGACY_APPEARANCE[key] is Array else LEGACY_APPEARANCE[key]
	advance(offset)


static func validate(data: Variant) -> String:
	if not data is Dictionary or not data.get("enabled") is bool or not data.get("held") is bool or data.get("motion") not in ["idle", "rise", "set"]:
		return "Invalid Moon mode or enabled/hold state."
	for key in RANGES:
		if key in LEGACY_APPEARANCE and not data.has(key):
			continue
		var limits: Array = RANGES[key]
		if not (data.get(key) is float or data.get(key) is int) or not is_finite(float(data[key])) or data[key] < limits[0] or data[key] > limits[1]:
			return "Invalid Moon " + key
	if data.has("link_colors") and not data.link_colors is bool:
		return "Invalid Moon color-link state."
	for key in COLOR_KEYS:
		if data.has(key) and not _valid_color(data[key]):
			return "Invalid Moon " + key
	if data.elapsed > data.duration or data.lower >= data.upper:
		return "Invalid Moon timing or elevation range."
	return ""


static func _valid_color(value: Variant) -> bool:
	if not value is Array or value.size() != 3:
		return false
	for component in value:
		if not (component is float or component is int) or not is_finite(float(component)) or component < 0.0 or component > 1.0:
			return false
	return true
