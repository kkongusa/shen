extends Node3D

signal changed
signal started(preset: String)
signal finished(preset: String, completed: bool, message: String)

const FLAKES := 6144
const Moon = preload("res://moon.gd")
const StarSky = preload("res://star_sky.gd")
const PRESETS := ["clear_day", "winter_snow", "sunrise", "moonlit_night"]
const PRESET_NAMES := ["Clear Day", "Winter Snow", "Sunrise", "Moonlit Night"]
const WIND_METRES_PER_UNIT := 10.0
const OCEAN_WIND_INTERVAL := 0.5
const OCEAN_WIND_RESPONSE := 2.0
const COLORS := ["sky_top", "sky_horizon", "cloud_color", "sun_color", "fog_color", "water_color", "foam_color"]
const RANGES := {
	"elevation": [-15.0, 85.0], "azimuth": [-360.0, 360.0], "sun_energy": [0.0, 3.0],
	"ambient_energy": [0.0, 2.0], "fog_density": [0.0, 0.1],
	"coverage": [0.0, 1.0], "snow": [0.0, 1.0], "wave_scale": [0.1, 1.5],
}
const STATE_RANGES := {"seed": [0.0, 999999.0], "clock": [0.0, 86400.0], "duration": [0.0, 3600.0], "elapsed": [0.0, 3600.0], "snow_strength": [0.0, 1.0]}
const SUN_DEFAULTS := {
	"direction_enabled": false, "direction": 200.0,
	"fixed_elevation": false, "elevation": 18.0,
	"sunrise_start": -7.0, "sunrise_end": 18.0,
}
const SUN_RANGES := {"direction": [0.0, 360.0], "elevation": [-15.0, 85.0], "sunrise_start": [-15.0, 85.0], "sunrise_end": [-15.0, 85.0]}
const SUN_APPEARANCE_DEFAULTS := {"mode": "earth", "diameter": 0.53, "glow": 1.0}
const SUN_DIAMETER_RANGES := {"earth": [0.524, 0.542], "artistic": [0.05, 10.0]}

@onready var app = get_parent()
@onready var world: WorldEnvironment = $"../Ocean/Environment"
@onready var sun: DirectionalLight3D = $"../Ocean/Sun"
@onready var water = $"../Ocean/Water"

var enabled := false
var preset := "clear_day"
var seed_value := 7341
var clock := 0.0
var fixed_step := false
var wind_offset := Vector2.ZERO
var calm_wind_heading := 0.0
var ocean_wind_enabled := true
var ocean_base_wind: Array = []
var ocean_start_wind: Array = []
var ocean_wind_age := 0.0
var ocean_start_elapsed := 0.0
var elapsed := 0.0
var duration := 0.0
var snow_strength := 1.0
var wave_scale := 1.0
var from: Dictionary = {}
var target: Dictionary = {}
var replaying := false
var paused := false
var operation_active := false
var transition_held := false
var sun_position: Dictionary = SUN_DEFAULTS.duplicate()
var sun_appearance: Dictionary = SUN_APPEARANCE_DEFAULTS.duplicate()
var last_usec := 0
var base_environment: Environment
var base_rotation := Vector3.ZERO
var base_mood: Dictionary = {}
var base_sun_visible := true
var weather_environment: Environment
var sky_material: ShaderMaterial
var snow_material: ShaderMaterial
var snow: MultiMeshInstance3D
var moon: Moon
var stars: Dictionary = StarSky.DEFAULTS.duplicate()
var star_textures: Array[Texture2D] = []
var stars_bound := false
var stars_load_reported := false


func _ready() -> void:
	moon = Moon.new()
	moon.name = "Moon"
	add_child(moon)
	from = _look("clear_day")
	target = from.duplicate(true)
	last_usec = Time.get_ticks_usec()


static func _look(name: String) -> Dictionary:
	var result := {
		"sky_top": [0.12, 0.4, 0.8], "sky_horizon": [0.65, 0.82, 0.96],
		"cloud_color": [0.97, 0.97, 1.0], "sun_color": [1.0, 0.94, 0.8],
		"fog_color": [0.65, 0.8, 0.9], "water_color": [0.035, 0.16, 0.22],
		"foam_color": [0.8, 0.93, 1.0], "elevation": 55.0, "azimuth": -20.0,
		"sun_energy": 1.2, "ambient_energy": 0.65, "fog_density": 0.0007,
		"coverage": 0.25, "snow": 0.0, "wave_scale": 0.55, "wind": [0.6, 0.2],
	}
	if name == "winter_snow":
		result.merge({
			"sky_top": [0.22, 0.3, 0.43], "sky_horizon": [0.67, 0.74, 0.82],
			"cloud_color": [0.72, 0.78, 0.85], "sun_color": [0.72, 0.83, 1.0],
			"fog_color": [0.65, 0.74, 0.84], "water_color": [0.025, 0.09, 0.14],
			"elevation": 24.0, "sun_energy": 0.45, "ambient_energy": 0.75,
			"fog_density": 0.005, "coverage": 0.87, "snow": 1.0,
			"wave_scale": 0.7, "wind": [1.1, 0.35],
		}, true)
	elif name == "moonlit_night":
		result.merge({
			"sky_top": [0.008, 0.015, 0.04], "sky_horizon": [0.055, 0.075, 0.13],
			"cloud_color": [0.08, 0.1, 0.16], "sun_color": [0.7, 0.8, 1.0],
			"fog_color": [0.035, 0.05, 0.09], "water_color": [0.02, 0.065, 0.11],
			"foam_color": [0.22, 0.32, 0.43], "elevation": -12.0, "sun_energy": 0.0,
			"ambient_energy": 0.15, "fog_density": 0.0008, "coverage": 0.12,
			"wave_scale": 0.55,
		}, true)
	elif name == "sunrise" or name == "dawn":
		result.merge({
			"sky_top": [0.15, 0.27, 0.55], "sky_horizon": [1.0, 0.58, 0.3],
			"cloud_color": [0.95, 0.69, 0.52], "sun_color": [1.0, 0.66, 0.32],
			"fog_color": [0.74, 0.5, 0.4], "water_color": [0.07, 0.12, 0.18],
			"elevation": 18.0, "sun_energy": 1.05, "ambient_energy": 0.5,
			"fog_density": 0.0015, "coverage": 0.33, "wave_scale": 0.85,
		}, true)
		if name == "dawn":
			result.merge({
				"sky_top": [0.015, 0.025, 0.07], "sky_horizon": [0.25, 0.12, 0.2],
				"cloud_color": [0.15, 0.12, 0.2], "fog_color": [0.11, 0.09, 0.16],
				"elevation": -7.0, "sun_energy": 0.03, "ambient_energy": 0.12,
			}, true)
	return result


func _guard() -> String:
	if replaying or app.get_node("OfflineExport").active:
		return "Weather cannot be changed during offline replay or rendering."
	if app.preview_paused:
		return "Resume the preview before changing weather."
	return ""


func set_preset(name: String, seconds: float = 10.0) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if name not in PRESETS or not is_finite(seconds) or seconds < 0.0 or seconds > 3600.0:
		return "Choose a weather preset and a transition duration between 0 and 3600 seconds."
	_advance(Time.get_ticks_usec())
	cancel("Weather replaced by another preset.")
	_capture_base()
	from = _look("dawn") if name == "sunrise" else (current_look() if enabled else _look_from_scene())
	target = _look(name)
	if name == "sunrise":
		from.elevation = sun_position.sunrise_start
		target.elevation = sun_position.sunrise_end
		sun_position.fixed_elevation = false
	elif name == "moonlit_night":
		sun_position.fixed_elevation = false
		moon.state.enabled = true
	preset = name
	enabled = true
	elapsed = 0.0
	duration = seconds
	_begin_ocean_wind()
	transition_held = false
	operation_active = seconds > 0.0
	_ensure_resources()
	_apply()
	started.emit(preset)
	changed.emit()
	if seconds == 0.0:
		finished.emit(preset, true, "")
	return ""


func cancel(reason: String = "Weather transition cancelled.") -> void:
	if not operation_active:
		return
	_advance(Time.get_ticks_usec())
	if not operation_active:
		return
	transition_held = true
	operation_active = false
	finished.emit(preset, false, reason)
	changed.emit()


func disable() -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not enabled:
		return ""
	cancel("Weather disabled.")
	enabled = false
	_restore_base()
	changed.emit()
	return ""


func reset() -> void:
	cancel("Weather reset by scene restoration.")
	replaying = false
	if enabled:
		enabled = false
		_restore_base()
	sun_position = SUN_DEFAULTS.duplicate()
	sun_appearance = SUN_APPEARANCE_DEFAULTS.duplicate()
	moon.state = Moon.DEFAULTS.duplicate(true)
	transition_held = false
	calm_wind_heading = 0.0
	ocean_wind_enabled = true
	changed.emit()


func wind_velocity_mps() -> Vector2:
	var wind: Array = current_look().wind if enabled else [0.3, 0.1]
	return Vector2(wind[0], wind[1]) * WIND_METRES_PER_UNIT


func wind_heading_degrees() -> float:
	var velocity := wind_velocity_mps()
	return calm_wind_heading if velocity.is_zero_approx() else fposmod(rad_to_deg(atan2(velocity.x, -velocity.y)), 360.0)


func set_wind(speed: float, heading: float) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not enabled:
		return "Enable weather by applying a preset before adjusting wind."
	if not _number(speed, 0.0, 50.0) or not _number(heading, 0.0, 360.0):
		return "Wind speed must be between 0 and 50 m/s and heading between 0 and 360 degrees."
	_advance(Time.get_ticks_usec())
	_begin_ocean_wind()
	var angle := deg_to_rad(heading)
	var velocity := Vector2(sin(angle), -cos(angle)) * speed / WIND_METRES_PER_UNIT
	from.wind = [velocity.x, velocity.y]
	target.wind = from.wind.duplicate()
	calm_wind_heading = fposmod(heading, 360.0)
	_apply()
	changed.emit()
	return ""


func set_ocean_wind_enabled(value: bool) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	_advance(Time.get_ticks_usec())
	if value != ocean_wind_enabled:
		_release_ocean_wind()
		ocean_wind_enabled = value
		_begin_ocean_wind()
		_apply()
		changed.emit()
	return ""


func controls_ocean_wind() -> bool:
	return enabled and ocean_wind_enabled


func _begin_ocean_wind() -> void:
	if not controls_ocean_wind():
		return
	ocean_start_wind = []
	for cascade in water.parameters:
		ocean_start_wind.append([cascade.wind_speed, cascade.wind_direction])
	if ocean_base_wind.is_empty():
		ocean_base_wind = ocean_start_wind.duplicate(true)
	ocean_wind_age = 0.0
	ocean_start_elapsed = elapsed


func _release_ocean_wind() -> void:
	for index in ocean_base_wind.size():
		var cascade = water.parameters[index]
		if cascade.wind_speed != ocean_base_wind[index][0]:
			cascade.wind_speed = ocean_base_wind[index][0]
		if cascade.wind_direction != ocean_base_wind[index][1]:
			cascade.wind_direction = ocean_base_wind[index][1]
	ocean_base_wind.clear()
	ocean_start_wind.clear()
	ocean_wind_age = 0.0
	ocean_start_elapsed = 0.0


static func ocean_spectrum_heading(travel_heading: float) -> float:
	# The vendor's transposed IFFT has positive temporal phase: waves travel opposite its k vector.
	return wrapf(travel_heading + 90.0, -180.0, 180.0)


func _apply_ocean_wind() -> void:
	if not controls_ocean_wind():
		return
	var sampled_age := floorf(ocean_wind_age / OCEAN_WIND_INTERVAL + 0.000001) * OCEAN_WIND_INTERVAL
	var weight := 1.0 - exp(-sampled_age / OCEAN_WIND_RESPONSE)
	var look := current_look(elapsed if transition_held else minf(duration, ocean_start_elapsed + sampled_age))
	var velocity := Vector2(look.wind[0], look.wind[1])
	var speed := velocity.length() * WIND_METRES_PER_UNIT
	var heading := calm_wind_heading if velocity.is_zero_approx() else rad_to_deg(atan2(velocity.x, -velocity.y))
	var direction := ocean_spectrum_heading(heading)
	for index in water.parameters.size():
		var cascade = water.parameters[index]
		var start: Array = ocean_start_wind[index]
		var effective_speed: float = start[0] if sampled_age == 0.0 else maxf(0.0001, snappedf(lerpf(float(start[0]), speed, weight), 0.01))
		var effective_direction: float = start[1] if sampled_age == 0.0 else wrapf(snappedf(rad_to_deg(lerp_angle(deg_to_rad(start[1]), deg_to_rad(direction), weight)), 0.1), -180.0, 180.0)
		if cascade.wind_speed != effective_speed:
			cascade.wind_speed = effective_speed
		if cascade.wind_direction != effective_direction:
			cascade.wind_direction = effective_direction


func set_look_parameter(key: String, value: Variant) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not enabled:
		return "Enable weather by applying a preset before adjusting its appearance."
	if key in COLORS:
		if not _vector(value, 3, 0.0, 1.0):
			return "Weather colors must contain three values between 0 and 1."
	elif key in ["coverage", "snow", "fog_density"]:
		if not _number(value, RANGES[key][0], RANGES[key][1]):
			return "Invalid weather " + key
	else:
		return "Unknown or read-only weather appearance parameter: " + key
	_advance(Time.get_ticks_usec())
	from[key] = value.duplicate() if value is Array else value
	target[key] = value.duplicate() if value is Array else value
	_apply()
	changed.emit()
	return ""


func set_star_settings(value: Dictionary) -> String:
	if replaying or app.get_node("OfflineExport").active:
		return "Stars cannot be changed during offline replay or rendering."
	var error := StarSky.validate(value)
	if not error.is_empty():
		return error
	if value.enabled:
		error = prepare_star_resources()
		if not error.is_empty():
			return error
	_advance(Time.get_ticks_usec())
	stars = StarSky.DEFAULTS.duplicate()
	stars.merge(value, true)
	if enabled:
		_apply()
	changed.emit()
	return ""


func prepare_star_resources() -> String:
	if star_textures.size() == 3:
		return ""
	var loaded: Array[Texture2D] = []
	for path in ["res://stars/starmap_2020_4k.exr", "res://stars/hiptyc_2020_4k.exr", "res://stars/star_phases_4k.png"]:
		if not ResourceLoader.exists(path):
			return "Cannot load NASA star texture: " + path + ". Rebuild Shen and check its star assets."
		var texture := ResourceLoader.load(path)
		if not texture is Texture2D:
			return "Cannot load NASA star texture: " + path + ". Rebuild Shen and check its star assets."
		loaded.append(texture)
	star_textures = loaded
	return ""


func set_sun_direction(degrees: float) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not _number(degrees, 0.0, 360.0):
		return "Sun direction must be between 0 and 360 degrees."
	_advance(Time.get_ticks_usec())
	sun_position.direction = fposmod(degrees, 360.0)
	sun_position.direction_enabled = true
	_apply()
	changed.emit()
	return ""


func use_camera_heading() -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var camera: Camera3D = app.ocean.get_node("Camera")
	var forward := -camera.global_basis.z
	if Vector2(forward.x, forward.z).length_squared() < 0.000001:
		return "Aim the camera toward the horizon, not straight up or down."
	return set_sun_direction(fposmod(rad_to_deg(atan2(forward.x, -forward.z)), 360.0))


func sun_heading() -> float:
	return fposmod(180.0 - float(current_look().azimuth), 360.0) if enabled else float(sun_position.direction)


func set_sun_elevation(degrees: float) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not _number(degrees, -15.0, 85.0):
		return "Sun elevation must be between -15 and 85 degrees."
	_advance(Time.get_ticks_usec())
	sun_position.elevation = degrees
	sun_position.fixed_elevation = true
	_apply()
	changed.emit()
	return ""


func set_fixed_elevation(value: bool) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	_advance(Time.get_ticks_usec())
	sun_position.fixed_elevation = value
	_apply()
	changed.emit()
	return ""


func set_sunrise_range(first: float, last: float) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not _number(first, -15.0, 85.0) or not _number(last, -15.0, 85.0) or first >= last:
		return "Sunrise start and end must be between -15 and 85 degrees, with end higher than start."
	_advance(Time.get_ticks_usec())
	sun_position.sunrise_start = first
	sun_position.sunrise_end = last
	if enabled and preset == "sunrise":
		from.elevation = first
		target.elevation = last
	_apply()
	changed.emit()
	return ""


func preview_sunrise(progress: float, seconds: float = 30.0) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not _number(progress, 0.0, 1.0) or not _number(seconds, 0.0, 3600.0) or seconds == 0.0:
		return "Sunrise preview requires progress between 0 and 1 and a duration greater than 0, up to 3600 seconds."
	_advance(Time.get_ticks_usec())
	cancel("Weather replaced by a held sunrise preview.")
	_capture_base()
	from = _look("dawn")
	target = _look("sunrise")
	from.elevation = sun_position.sunrise_start
	target.elevation = sun_position.sunrise_end
	sun_position.fixed_elevation = false
	preset = "sunrise"
	enabled = true
	duration = seconds
	elapsed = seconds * progress
	_begin_ocean_wind()
	transition_held = true
	operation_active = false
	_apply()
	changed.emit()
	return ""


func resume_sunrise() -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not enabled or preset != "sunrise" or not transition_held or elapsed >= duration or sun_position.fixed_elevation:
		return "Preview or hold an unfinished sunrise with fixed elevation off before resuming it."
	_advance(Time.get_ticks_usec())
	transition_held = false
	operation_active = true
	started.emit(preset)
	changed.emit()
	return ""


func reset_sun_position() -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	_advance(Time.get_ticks_usec())
	sun_position = SUN_DEFAULTS.duplicate()
	if enabled and preset == "sunrise":
		from.elevation = sun_position.sunrise_start
		target.elevation = sun_position.sunrise_end
	_apply()
	changed.emit()
	return ""


func set_snow_strength(value: float) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not is_finite(value) or value < 0.0 or value > 1.0:
		return "Snow amount must be between 0 and 1."
	_advance(Time.get_ticks_usec())
	snow_strength = value
	_apply()
	changed.emit()
	return ""


func set_sun_size_mode(mode: String) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if mode not in SUN_DIAMETER_RANGES:
		return "Choose Earth-realistic or Artistic sun sizing."
	_advance(Time.get_ticks_usec())
	sun_appearance.mode = mode
	var limits: Array = SUN_DIAMETER_RANGES[mode]
	sun_appearance.diameter = clampf(sun_appearance.diameter, limits[0], limits[1])
	_apply()
	changed.emit()
	return ""


func set_sun_diameter(degrees: float) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var limits: Array = SUN_DIAMETER_RANGES[sun_appearance.mode]
	if not _number(degrees, limits[0], limits[1]):
		return "Sun angular diameter must be between %s and %s degrees in %s mode." % [limits[0], limits[1], sun_appearance.mode]
	_advance(Time.get_ticks_usec())
	sun_appearance.diameter = degrees
	_apply()
	changed.emit()
	return ""


func set_sun_glow(value: float) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if not _number(value, 0.0, 3.0):
		return "Sun glow strength must be between 0 and 3."
	_advance(Time.get_ticks_usec())
	sun_appearance.glow = value
	_apply()
	changed.emit()
	return ""


func reset_sun_size() -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	_advance(Time.get_ticks_usec())
	sun_appearance = SUN_APPEARANCE_DEFAULTS.duplicate()
	_apply()
	changed.emit()
	return ""


func _capture_base() -> void:
	if enabled:
		return
	base_environment = world.environment
	base_rotation = sun.rotation
	base_sun_visible = sun.visible
	base_mood = app.mood.settings_snapshot()
	weather_environment = null
	stars_bound = false
	stars_load_reported = false


func _look_from_scene() -> Dictionary:
	var result := _look("clear_day")
	result.sun_color = _array(sun.light_color)
	result.sun_energy = sun.light_energy
	result.sky_top = app.mood.settings_snapshot().sky_color
	result.sky_horizon = _array(world.environment.fog_light_color)
	result.fog_color = result.sky_horizon.duplicate()
	result.water_color = _array(water.water_color)
	result.foam_color = _array(water.foam_color)
	result.elevation = clampf(-sun.rotation_degrees.x, -15.0, 85.0)
	result.azimuth = sun.rotation_degrees.y
	result.wave_scale = 1.0
	result.snow = 0.0
	return result


func _ensure_resources() -> void:
	if weather_environment == null:
		weather_environment = base_environment.duplicate(true)
		var sky := Sky.new()
		sky.process_mode = Sky.PROCESS_MODE_REALTIME
		sky_material = ShaderMaterial.new()
		sky_material.shader = preload("res://weather_sky.gdshader")
		sky_material.set_shader_parameter("moon_texture", preload("res://moon/lroc_color_2k.jpg"))
		sky.sky_material = sky_material
		weather_environment.sky = sky
		weather_environment.volumetric_fog_enabled = false
		weather_environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		weather_environment.fog_enabled = true
		weather_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		weather_environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	if snow == null:
		snow = MultiMeshInstance3D.new()
		snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		snow.ignore_occlusion_culling = true
		snow.custom_aabb = AABB(Vector3(-34, -22, -34), Vector3(68, 44, 68))
		snow_material = ShaderMaterial.new()
		snow_material.shader = preload("res://weather_snow.gdshader")
		snow.material_override = snow_material
		var mesh := QuadMesh.new()
		mesh.size = Vector2.ONE
		snow.multimesh = MultiMesh.new()
		snow.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		snow.multimesh.use_custom_data = true
		snow.multimesh.mesh = mesh
		snow.multimesh.instance_count = FLAKES
		add_child(snow)
		snow.hide()
		_seed_flakes()


func _seed_flakes() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for index in FLAKES:
		snow.multimesh.set_instance_transform(index, Transform3D.IDENTITY)
		snow.multimesh.set_instance_custom_data(index, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))


func current_look(at_elapsed: float = -1.0) -> Dictionary:
	var weight := 1.0 if duration == 0.0 else clampf((elapsed if at_elapsed < 0.0 else at_elapsed) / duration, 0.0, 1.0)
	weight = weight * weight * (3.0 - 2.0 * weight)
	var result := {}
	for key in _look("clear_day"):
		if target[key] is Array:
			var values := []
			for index in target[key].size():
				values.append(lerpf(from[key][index], target[key][index], weight))
			result[key] = values
		else:
			result[key] = lerpf(from[key], target[key], weight)
	if sun_position.direction_enabled:
		result.azimuth = 180.0 - float(sun_position.direction)
	if sun_position.fixed_elevation:
		result.elevation = sun_position.elevation
	return result


func _wind_integral(at: float) -> Vector2:
	# Integrate eased wind so speed changes cannot teleport the snow/cloud field.
	var first := Vector2(from.wind[0], from.wind[1])
	var last := Vector2(target.wind[0], target.wind[1])
	if duration == 0.0:
		return last * at
	var u := clampf(at / duration, 0.0, 1.0)
	return first * minf(at, duration) + (last - first) * duration * (u * u * u - 0.5 * u * u * u * u) + last * maxf(0.0, at - duration)


func _apply() -> void:
	if not enabled:
		return
	_ensure_resources()
	var look := current_look()
	world.environment = weather_environment
	for key in ["sky_top", "sky_horizon", "cloud_color"]:
		sky_material.set_shader_parameter(key, _color(look[key]))
	sky_material.set_shader_parameter("coverage", look.coverage)
	sky_material.set_shader_parameter("wind_offset", wind_offset)
	sky_material.set_shader_parameter("sun_angular_diameter", sun_appearance.diameter)
	sky_material.set_shader_parameter("sun_glow", sun_appearance.glow)
	moon.apply_to_sky(sky_material)
	if stars.enabled and not stars_bound and not stars_load_reported:
		var error := prepare_star_resources()
		if error.is_empty():
			sky_material.set_shader_parameter("stars_map", star_textures[0])
			sky_material.set_shader_parameter("stars_bright_map", star_textures[1])
			sky_material.set_shader_parameter("stars_phase_map", star_textures[2])
			stars_bound = true
		else:
			push_error(error)
			app.status.text = error
			stars_load_reported = true
	sky_material.set_shader_parameter("stars_enabled", stars.enabled and stars_bound)
	if stars.enabled and stars_bound:
		sky_material.set_shader_parameter("stars_mode", int(stars.mode))
		sky_material.set_shader_parameter("stars_latitude", float(stars.latitude))
		sky_material.set_shader_parameter("stars_sidereal", StarSky.sidereal_radians(stars))
		sky_material.set_shader_parameter("stars_brightness", float(stars.brightness))
		sky_material.set_shader_parameter("stars_threshold", float(stars.threshold))
		sky_material.set_shader_parameter("stars_twinkle", float(stars.twinkle))
		sky_material.set_shader_parameter("stars_clock", clock)
	if sun_position.direction_enabled:
		sun.global_rotation_degrees = Vector3(-look.elevation, look.azimuth, 0.0)
	else:
		sun.rotation_degrees = Vector3(-look.elevation, look.azimuth, 0.0)
	sun.visible = true
	sun.light_color = _color(look.sun_color)
	sun.light_energy = look.sun_energy
	weather_environment.ambient_light_color = _color(look.sky_horizon)
	weather_environment.ambient_light_energy = look.ambient_energy
	weather_environment.fog_light_color = _color(look.fog_color)
	weather_environment.fog_density = look.fog_density
	weather_environment.fog_sun_scatter = base_environment.fog_sun_scatter * smoothstep(0.0, 0.01, sun.global_basis.z.normalized().y)
	var water_color := _color(look.water_color)
	var foam_color := _color(look.foam_color)
	if water.water_color != water_color:
		water.water_color = water_color
	if water.foam_color != foam_color:
		water.foam_color = foam_color
	wave_scale = look.wave_scale
	_apply_ocean_wind()
	snow.visible = look.snow * snow_strength > 0.001
	snow_material.set_shader_parameter("weather_time", clock)
	snow_material.set_shader_parameter("amount", look.snow * snow_strength)
	snow_material.set_shader_parameter("wind_offset", wind_offset)
	var camera_position: Vector3 = app.ocean.get_node("Camera").global_position
	snow.global_position = camera_position
	snow_material.set_shader_parameter("camera_position", camera_position)
	snow_material.set_shader_parameter("water_level", water.global_position.y)
	app.mood.set_weather_locked(true)
	if not replaying:
		app._apply_energy()


func _restore_base() -> void:
	_release_ocean_wind()
	moon.light.hide()
	if snow != null:
		snow.hide()
	wave_scale = 1.0
	if base_environment != null:
		world.environment = base_environment
		sun.rotation = base_rotation
		sun.visible = base_sun_visible
		app.mood.apply_settings(base_mood)
	app.mood.set_weather_locked(false)
	if not replaying:
		app._apply_energy()


func _advance(now: int) -> void:
	var delta := maxf(0.0, float(now - last_usec) / 1000000.0)
	last_usec = now
	if not fixed_step:
		_advance_time(delta)


func _advance_time(delta: float) -> void:
	if not enabled or paused or replaying:
		return
	clock = fmod(clock + delta, 86400.0)
	if controls_ocean_wind():
		ocean_wind_age = minf(ocean_wind_age + delta, 86400.0)
	if stars.animate:
		stars.elapsed = minf(float(stars.elapsed) + delta, 1000000000.0)
	moon.advance(delta)
	if transition_held:
		var wind: Array = current_look().wind
		wind_offset += Vector2(wind[0], wind[1]) * delta
	else:
		wind_offset += _wind_integral(elapsed + delta) - _wind_integral(elapsed)
		elapsed = minf(duration, elapsed + delta)
	if operation_active and elapsed >= duration:
		operation_active = false
		finished.emit(preset, true, "")


func _process(delta: float) -> void:
	if replaying:
		return
	if fixed_step:
		_advance_time(delta)
	else:
		_advance(Time.get_ticks_usec())
	_apply()


func set_paused(value: bool) -> void:
	_advance(Time.get_ticks_usec())
	paused = value


func settings_snapshot() -> Dictionary:
	_advance(Time.get_ticks_usec())
	return {
		"enabled": enabled, "preset": preset, "seed": seed_value,
		"clock": clock, "elapsed": elapsed, "duration": duration,
		"wind_offset": [wind_offset.x, wind_offset.y],
		"calm_wind_heading": calm_wind_heading,
		"ocean_wind_enabled": ocean_wind_enabled,
		"ocean_base_wind": ocean_base_wind.duplicate(true),
		"ocean_start_wind": ocean_start_wind.duplicate(true),
		"ocean_wind_age": ocean_wind_age,
		"ocean_start_elapsed": ocean_start_elapsed,
		"snow_strength": snow_strength, "from": from.duplicate(true), "target": target.duplicate(true),
		"base_sun_rotation": [base_rotation.x, base_rotation.y, base_rotation.z],
		"sun_position": sun_position.duplicate(), "transition_held": transition_held,
		"sun_appearance": sun_appearance.duplicate(),
		"moon": moon.snapshot(),
		"stars": stars.duplicate(),
	}


static func validate_settings(data: Variant) -> String:
	if not data is Dictionary or not data.get("enabled") is bool or data.get("preset") not in PRESETS:
		return "Invalid weather preset or enabled state."
	for key in STATE_RANGES:
		var limits: Array = STATE_RANGES[key]
		if not _number(data.get(key), limits[0], limits[1]):
			return "Invalid weather " + key
	if data.seed != floorf(data.seed) or data.elapsed > data.duration or not _vector(data.get("base_sun_rotation"), 3, -1000000.0, 1000000.0):
		return "Invalid weather timing, seed or base sun."
	if not _vector(data.get("wind_offset"), 2, -1000000000.0, 1000000000.0):
		return "Invalid weather wind offset."
	if not _number(data.get("calm_wind_heading", 0.0), 0.0, 360.0):
		return "Invalid calm-weather wind heading."
	if not data.get("ocean_wind_enabled", false) is bool:
		return "Invalid shared ocean wind mode."
	if data.get("ocean_wind_enabled", false) and data.enabled:
		for key in ["ocean_base_wind", "ocean_start_wind"]:
			var winds: Variant = data.get(key)
			if not winds is Array or winds.is_empty() or winds.size() > 16:
				return "Invalid weather " + key
			for wind in winds:
				if not wind is Array or wind.size() != 2 or not _number(wind[0], 0.0001, 1000000.0) or not _number(wind[1], -360.0, 360.0):
					return "Invalid weather " + key
		if data.ocean_base_wind.size() != data.ocean_start_wind.size() or not _number(data.get("ocean_wind_age"), 0.0, 86400.0):
			return "Invalid shared ocean wind response state."
		if not _number(data.get("ocean_start_elapsed"), 0.0, 3600.0):
			return "Invalid shared ocean wind transition anchor."
	if data.has("transition_held") and not data.transition_held is bool:
		return "Invalid weather hold state."
	if data.has("sun_position"):
		var position: Variant = data.sun_position
		if not position is Dictionary or not position.get("direction_enabled") is bool or not position.get("fixed_elevation") is bool:
			return "Invalid sun positioning mode."
		for key in SUN_RANGES:
			if not _number(position.get(key), SUN_RANGES[key][0], SUN_RANGES[key][1]):
				return "Invalid sun positioning " + key
		if position.sunrise_start >= position.sunrise_end:
			return "Sunrise end must be higher than start."
	if data.has("sun_appearance"):
		var appearance: Variant = data.sun_appearance
		if not appearance is Dictionary or appearance.get("mode") not in SUN_DIAMETER_RANGES:
			return "Invalid sun sizing mode."
		var limits: Array = SUN_DIAMETER_RANGES[appearance.mode]
		if not _number(appearance.get("diameter"), limits[0], limits[1]) or not _number(appearance.get("glow"), 0.0, 3.0):
			return "Invalid sun angular diameter or glow."
	if data.has("moon"):
		var error := Moon.validate(data.moon)
		if not error.is_empty():
			return error
	if data.has("stars"):
		var error := StarSky.validate(data.stars)
		if not error.is_empty():
			return error
	for name in ["from", "target"]:
		var look: Variant = data.get(name)
		if not look is Dictionary:
			return "Missing weather transition look."
		for key in RANGES:
			if not _number(look.get(key), RANGES[key][0], RANGES[key][1]):
				return "Invalid weather " + key
		for key in COLORS:
			if not _vector(look.get(key), 3, 0.0, 1.0):
				return "Invalid weather " + key
		if not _vector(look.get("wind"), 2, -5.0, 5.0):
			return "Invalid weather wind."
	return ""


static func validate_track(track: Variant, seconds: float) -> String:
	if not track is Array or track.is_empty():
		return "Missing weather timeline."
	var previous := -1.0
	for entry in track:
		if not entry is Dictionary or not _number(entry.get("time"), 0.0, seconds) or float(entry.time) <= previous:
			return "Invalid weather timeline time."
		var error := validate_settings(entry.get("state"))
		if not error.is_empty():
			return error
		previous = float(entry.time)
	return "Missing initial weather state." if float(track[0].time) != 0.0 else ""


static func validate_ocean_cascades(data: Dictionary, count: int) -> String:
	if data.enabled and data.get("ocean_wind_enabled", false):
		for key in ["ocean_base_wind", "ocean_start_wind"]:
			var winds: Variant = data.get(key)
			if not winds is Array or winds.size() != count:
				return "Shared weather wind does not match this ocean's cascade count."
	return ""


func restore_settings(data: Dictionary, replay: bool = false, offset: float = 0.0) -> String:
	var cascade_error := validate_ocean_cascades(data, water.parameters.size())
	if not cascade_error.is_empty():
		return cascade_error
	var incoming: Variant = data.get("stars", StarSky.DEFAULTS if replay else stars)
	if incoming.enabled:
		var error := prepare_star_resources()
		if not error.is_empty():
			return error
	operation_active = false
	var was_enabled := enabled
	if controls_ocean_wind() and not (data.enabled and data.get("ocean_wind_enabled", false)):
		_release_ocean_wind()
	if data.enabled:
		_capture_base()
	replaying = replay
	enabled = data.enabled
	preset = data.preset
	var reseed: bool = seed_value != int(data.seed)
	seed_value = int(data.seed)
	clock = fmod(float(data.clock) + (offset if enabled else 0.0), 86400.0)
	duration = data.duration
	transition_held = data.get("transition_held", false)
	sun_position = data.get("sun_position", SUN_DEFAULTS).duplicate()
	sun_appearance = data.get("sun_appearance", SUN_APPEARANCE_DEFAULTS).duplicate()
	moon.restore(data.get("moon", Moon.DEFAULTS), offset if enabled else 0.0)
	if data.has("stars"):
		stars = StarSky.DEFAULTS.duplicate()
		stars.merge(data.stars, true)
	elif replay:
		stars = StarSky.DEFAULTS.duplicate()
	if enabled and stars.animate:
		stars.elapsed = minf(float(stars.elapsed) + offset, 1000000000.0)
	elapsed = minf(duration, float(data.elapsed) + (offset if enabled and not transition_held else 0.0))
	snow_strength = data.snow_strength
	from = data.from.duplicate(true)
	target = data.target.duplicate(true)
	wind_offset = Vector2(data.wind_offset[0], data.wind_offset[1])
	calm_wind_heading = data.get("calm_wind_heading", 0.0)
	ocean_wind_enabled = data.get("ocean_wind_enabled", false)
	ocean_base_wind = data.get("ocean_base_wind", []).duplicate(true) if controls_ocean_wind() else []
	ocean_start_wind = data.get("ocean_start_wind", []).duplicate(true) if controls_ocean_wind() else []
	ocean_wind_age = minf(float(data.get("ocean_wind_age", 0.0)) + (offset if controls_ocean_wind() else 0.0), 86400.0)
	ocean_start_elapsed = data.get("ocean_start_elapsed", 0.0)
	if enabled:
		if transition_held:
			var wind: Array = current_look().wind
			wind_offset += Vector2(wind[0], wind[1]) * offset
		else:
			wind_offset += _wind_integral(float(data.elapsed) + offset) - _wind_integral(float(data.elapsed))
	base_rotation = Vector3(data.base_sun_rotation[0], data.base_sun_rotation[1], data.base_sun_rotation[2])
	last_usec = Time.get_ticks_usec()
	operation_active = enabled and not replay and not transition_held and elapsed < duration
	if enabled:
		_ensure_resources()
		if reseed:
			_seed_flakes()
		_apply()
	elif was_enabled:
		_restore_base()
	if not replay:
		changed.emit()
	return ""


static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= minimum and value <= maximum


static func _vector(value: Variant, count: int, minimum: float, maximum: float) -> bool:
	if not value is Array or value.size() != count:
		return false
	for item in value:
		if not _number(item, minimum, maximum):
			return false
	return true


static func _array(color: Color) -> Array:
	return [color.r, color.g, color.b]


static func _color(values: Array) -> Color:
	return Color(values[0], values[1], values[2])
