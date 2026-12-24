extends VBoxContainer

enum Mood { ORIGINAL, INFERNO, CUSTOM }

const INFERNO_SKY := Color(0.58, 0.065, 0.025)
const INFERNO_SUN := Color(1.0, 0.35, 0.18)
const INFERNO_WATER := Color(0.48, 0.025, 0.012)
const INFERNO_FOAM := Color(0.95, 0.24, 0.08)

@onready var ocean: Node3D = get_node("../../../../Ocean")
@onready var world: WorldEnvironment = ocean.get_node("Environment")
@onready var sun: DirectionalLight3D = ocean.get_node("Sun")
@onready var water: MeshInstance3D = ocean.get_node("Water")
@onready var preset: OptionButton = $Preset
@onready var blend_slider: HSlider = $Blend/Slider
@onready var blend_value: Label = $Blend/Value
@onready var sky_picker: ColorPickerButton = $Colors/Sky
@onready var sun_picker: ColorPickerButton = $Colors/Sun
@onready var water_picker: ColorPickerButton = $Colors/Water
@onready var foam_picker: ColorPickerButton = $Colors/Foam
@onready var brightness: HSlider = $Brightness/Slider
@onready var brightness_value: Label = $Brightness/Value

var original_environment: Environment
var original_sun: Color
var original_sun_energy: float
var original_water: Color
var original_foam: Color
var setting_preset := false
var blend_environment: Environment
var blend_material: ShaderMaterial

func set_weather_locked(value: bool) -> void:
	preset.disabled = value
	blend_slider.editable = not value
	brightness.editable = not value
	for picker in [sky_picker, sun_picker, water_picker, foam_picker]:
		picker.disabled = value
	preset.tooltip_text = "Weather owns lighting. Use Performance... > Weather Off to restore mood controls." if value else ""

func _ready() -> void:
	original_environment = world.environment
	original_sun = sun.light_color
	original_sun_energy = sun.light_energy
	original_water = water.water_color
	original_foam = water.foam_color
	var panorama := original_environment.sky.sky_material as PanoramaSkyMaterial
	if panorama == null or panorama.panorama == null:
		push_error("The mood blend requires the original panoramic sky.")
		blend_slider.editable = false
	else:
		blend_environment = original_environment.duplicate(true) as Environment
		blend_material = ShaderMaterial.new()
		blend_material.shader = load("res://mood_blend.gdshader")
		blend_material.set_shader_parameter("panorama", panorama.panorama)
		blend_material.set_shader_parameter("panorama_energy", panorama.energy_multiplier)
		blend_material.set_shader_parameter("sky_top", INFERNO_SKY.darkened(0.45))
		blend_material.set_shader_parameter("sky_horizon", INFERNO_SKY.lightened(0.2))
		blend_material.set_shader_parameter("ground_bottom", INFERNO_SKY.darkened(0.65))
		blend_material.set_shader_parameter("ground_horizon", INFERNO_SKY.darkened(0.15))
		var sky := Sky.new()
		sky.sky_material = blend_material
		blend_environment.sky = sky
	preset.add_item("Original ocean", Mood.ORIGINAL)
	preset.add_item("Inferno", Mood.INFERNO)
	preset.add_item("Custom", Mood.CUSTOM)
	preset.item_selected.connect(_select_preset)
	blend_slider.value_changed.connect(_set_blend)
	sky_picker.color_changed.connect(_set_sky)
	sun_picker.color_changed.connect(func(color): sun.light_color = color; _mark_custom())
	water_picker.color_changed.connect(func(color): water.water_color = color; _mark_custom())
	foam_picker.color_changed.connect(func(color): water.foam_color = color; _mark_custom())
	brightness.value_changed.connect(_set_brightness)
	_select_preset(Mood.ORIGINAL)

func _select_preset(selected: int) -> void:
	if selected == Mood.CUSTOM:
		return
	setting_preset = true
	if selected == Mood.ORIGINAL:
		blend_slider.set_value_no_signal(0.0)
		blend_value.text = "0%"
		world.environment = original_environment
		sun.light_color = original_sun
		water.water_color = original_water
		water.foam_color = original_foam
		sky_picker.color = original_environment.fog_light_color
		sun_picker.color = original_sun
		water_picker.color = original_water
		foam_picker.color = original_foam
		brightness.value = original_sun_energy
		_set_brightness(original_sun_energy)
	else:
		blend_slider.set_value_no_signal(1.0)
		blend_value.text = "100%"
		sky_picker.color = INFERNO_SKY
		sun_picker.color = INFERNO_SUN
		water_picker.color = INFERNO_WATER
		foam_picker.color = INFERNO_FOAM
		_set_sky(INFERNO_SKY)
		sun.light_color = INFERNO_SUN
		water.water_color = INFERNO_WATER
		water.foam_color = INFERNO_FOAM
		brightness.value = 1.0
		_set_brightness(1.0)
	setting_preset = false

func _set_blend(value: float) -> void:
	if is_zero_approx(value) or is_equal_approx(value, 1.0):
		var selected := Mood.ORIGINAL if is_zero_approx(value) else Mood.INFERNO
		preset.select(selected)
		_select_preset(selected)
		return
	if blend_material == null:
		push_error("Cannot blend moods without the original panoramic sky.")
		return
	setting_preset = true
	preset.select(Mood.CUSTOM)
	blend_value.text = "%d%%" % roundi(value * 100.0)
	blend_material.set_shader_parameter("blend", value)
	blend_environment.fog_light_color = original_environment.fog_light_color.lerp(INFERNO_SKY.lightened(0.1), value)
	world.environment = blend_environment
	sun.light_color = original_sun.lerp(INFERNO_SUN, value)
	water.water_color = original_water.lerp(INFERNO_WATER, value)
	water.foam_color = original_foam.lerp(INFERNO_FOAM, value)
	sky_picker.color = original_environment.fog_light_color.lerp(INFERNO_SKY, value)
	sun_picker.color = sun.light_color
	water_picker.color = water.water_color
	foam_picker.color = water.foam_color
	var energy := lerpf(original_sun_energy, 1.0, value)
	brightness.set_value_no_signal(energy)
	_set_brightness(energy)
	setting_preset = false

func _set_sky(color: Color) -> void:
	var environment := world.environment.duplicate(true) as Environment
	var sky := Sky.new()
	var material := ProceduralSkyMaterial.new()
	material.sky_top_color = color.darkened(0.45)
	material.sky_horizon_color = color.lightened(0.2)
	material.ground_bottom_color = color.darkened(0.65)
	material.ground_horizon_color = color.darkened(0.15)
	sky.sky_material = material
	environment.sky = sky
	environment.fog_light_color = color.lightened(0.1)
	world.environment = environment
	_mark_custom()

func _set_brightness(value: float) -> void:
	sun.light_energy = value
	brightness_value.text = "%.2f" % value
	_mark_custom()

func _mark_custom() -> void:
	if not setting_preset:
		preset.select(Mood.CUSTOM)
		blend_value.text = "Custom"

func settings_snapshot() -> Dictionary:
	var sky_kind := "procedural"
	if world.environment == original_environment:
		sky_kind = "original"
	elif world.environment == blend_environment:
		sky_kind = "blend"
	return {
		"preset": preset.selected,
		"blend": blend_slider.value,
		"blend_custom": blend_value.text == "Custom",
		"sky_kind": sky_kind,
		"sky_color": _color_array(sky_picker.color),
		"sun_color": _color_array(sun.light_color),
		"water_color": _color_array(water.water_color),
		"foam_color": _color_array(water.foam_color),
		"sun_brightness": sun.light_energy,
	}

func apply_settings(data: Dictionary) -> void:
	setting_preset = true
	var sky_color := _array_color(data.sky_color)
	match data.sky_kind:
		"original":
			world.environment = original_environment
		"blend":
			blend_material.set_shader_parameter("blend", data.blend)
			blend_environment.fog_light_color = original_environment.fog_light_color.lerp(INFERNO_SKY.lightened(0.1), data.blend)
			world.environment = blend_environment
		"procedural":
			_set_sky(sky_color)
	sky_picker.color = sky_color
	sun.light_color = _array_color(data.sun_color)
	water.water_color = _array_color(data.water_color)
	water.foam_color = _array_color(data.foam_color)
	sun_picker.color = sun.light_color
	water_picker.color = water.water_color
	foam_picker.color = water.foam_color
	brightness.set_value_no_signal(data.sun_brightness)
	_set_brightness(data.sun_brightness)
	blend_slider.set_value_no_signal(data.blend)
	blend_value.text = "Custom" if data.blend_custom else "%d%%" % roundi(data.blend * 100.0)
	preset.select(int(data.preset))
	setting_preset = false

func _color_array(color: Color) -> Array:
	return [color.r, color.g, color.b]

func _array_color(values: Array) -> Color:
	return Color(values[0], values[1], values[2])
