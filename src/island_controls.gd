extends VBoxContainer

@onready var island = get_node("../../../../Island")
@onready var enabled: CheckBox = $Enabled
@onready var seed_input: SpinBox = $Parameters/Seed
@onready var radius_input: SpinBox = $Size/Radius
@onready var height_input: SpinBox = $Size/Height
@onready var advanced: AcceptDialog = $Advanced
@onready var resolution_input: OptionButton = $Advanced/Layout/Resolution/Value
@onready var width_input: SpinBox = $Advanced/Layout/Shape/Width
@onready var length_input: SpinBox = $Advanced/Layout/Shape/Length
@onready var coastline_input: SpinBox = $Advanced/Layout/Terrain/Coastline
@onready var roughness_input: SpinBox = $Advanced/Layout/Terrain/Roughness
@onready var fine_input: SpinBox = $Advanced/Layout/Detail/Fine
@onready var surface_input: SpinBox = $Advanced/Layout/Detail/Surface
@onready var sand_picker: ColorPickerButton = $Advanced/Layout/Colors/Sand
@onready var grass_picker: ColorPickerButton = $Advanced/Layout/Colors/Grass
@onready var rock_picker: ColorPickerButton = $Advanced/Layout/Colors/Rock
@onready var island_material: ShaderMaterial = island.material_override

func _ready() -> void:
	enabled.button_pressed = island.visible
	seed_input.value = island.island_seed
	radius_input.value = island.radius
	height_input.value = island.peak_height
	for value in [128, 256, 512, 1024]:
		resolution_input.add_item("%d × %d" % [value, value], value)
	resolution_input.select(resolution_input.get_item_index(island.resolution))
	width_input.value = island.width_scale
	length_input.value = island.length_scale
	coastline_input.value = island.coastline
	roughness_input.value = island.roughness
	fine_input.value = island.fine_detail
	surface_input.value = 0.0
	sand_picker.color = island.DEFAULT_SAND
	grass_picker.color = island.DEFAULT_GRASS
	rock_picker.color = island.DEFAULT_ROCK
	enabled.toggled.connect(func(value): island.visible = value)
	$Parameters/Generate.pressed.connect(_generate)
	$Parameters/Randomize.pressed.connect(_randomize)
	$Parameters/Edit.pressed.connect(func(): advanced.popup(Rect2i(20, 30, 440, 260)))
	$Advanced/Layout/Generate.pressed.connect(_generate)
	sand_picker.color_changed.connect(func(color): island_material.set_shader_parameter("sand_color", color))
	grass_picker.color_changed.connect(func(color): island_material.set_shader_parameter("grass_color", color))
	rock_picker.color_changed.connect(func(color): island_material.set_shader_parameter("rock_color", color))
	surface_input.value_changed.connect(func(value): island_material.set_shader_parameter("surface_detail", value))

func _generate() -> void:
	island.resolution = resolution_input.get_selected_id()
	island.width_scale = width_input.value
	island.length_scale = length_input.value
	island.coastline = coastline_input.value
	island.roughness = roughness_input.value
	island.fine_detail = fine_input.value
	island.generate(int(seed_input.value), radius_input.value, height_input.value)

func _randomize() -> void:
	var new_seed := randi_range(0, 999998)
	if new_seed >= int(seed_input.value):
		new_seed += 1
	seed_input.value = new_seed
	_generate()

func settings_snapshot() -> Dictionary:
	return {
		"enabled": island.visible,
		"seed": island.island_seed,
		"radius": island.radius,
		"height": island.peak_height,
		"resolution": island.resolution,
		"width_scale": island.width_scale,
		"length_scale": island.length_scale,
		"coastline": island.coastline,
		"roughness": island.roughness,
		"fine_detail": island.fine_detail,
		"surface_detail": surface_input.value,
		"sand_color": _color_array(sand_picker.color),
		"grass_color": _color_array(grass_picker.color),
		"rock_color": _color_array(rock_picker.color),
	}

func apply_settings(data: Dictionary) -> void:
	enabled.set_pressed_no_signal(data.enabled)
	island.visible = data.enabled
	seed_input.set_value_no_signal(data.seed)
	radius_input.set_value_no_signal(data.radius)
	height_input.set_value_no_signal(data.height)
	resolution_input.select(resolution_input.get_item_index(int(data.get("resolution", island.DEFAULT_RESOLUTION))))
	width_input.set_value_no_signal(data.get("width_scale", 1.0))
	length_input.set_value_no_signal(data.get("length_scale", 1.0))
	coastline_input.set_value_no_signal(data.get("coastline", 1.0))
	roughness_input.set_value_no_signal(data.get("roughness", 1.0))
	fine_input.set_value_no_signal(data.get("fine_detail", 0.0))
	surface_input.set_value_no_signal(data.get("surface_detail", 0.0))
	sand_picker.color = _array_color(data.get("sand_color", _color_array(island.DEFAULT_SAND)))
	grass_picker.color = _array_color(data.get("grass_color", _color_array(island.DEFAULT_GRASS)))
	rock_picker.color = _array_color(data.get("rock_color", _color_array(island.DEFAULT_ROCK)))
	island_material.set_shader_parameter("sand_color", sand_picker.color)
	island_material.set_shader_parameter("grass_color", grass_picker.color)
	island_material.set_shader_parameter("rock_color", rock_picker.color)
	island_material.set_shader_parameter("surface_detail", surface_input.value)
	_generate()

func _color_array(color: Color) -> Array:
	return [color.r, color.g, color.b]

func _array_color(values: Array) -> Color:
	return Color(values[0], values[1], values[2])
