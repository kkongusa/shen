extends VBoxContainer

const Catalog = preload("res://island_asset_catalog.gd")
const AssetGallery = preload("res://island_asset_gallery.gd")
const SurfaceMaterials = preload("res://island_surface_materials.gd")
const MenuWindow = preload("res://menu_window.gd")

var asset_gallery: AssetGallery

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
@onready var ridges_input: SpinBox = $Advanced/Layout/Landforms/Ridges
@onready var erosion_input: SpinBox = $Advanced/Layout/Landforms/Erosion
@onready var beach_input: SpinBox = $Advanced/Layout/Beach/Width
@onready var beach_height_input: SpinBox = $Advanced/Layout/Beach/Height
@onready var fine_input: SpinBox = $Advanced/Layout/Detail/Fine
@onready var surface_input: SpinBox = $Advanced/Layout/Detail/Surface
@onready var sand_material_input: CheckBox = $Advanced/Layout/SandMaterial
@onready var sand_picker: ColorPickerButton = $Advanced/Layout/Colors/Sand
@onready var grass_picker: ColorPickerButton = $Advanced/Layout/Colors/Grass
@onready var rock_picker: ColorPickerButton = $Advanced/Layout/Colors/Rock
@onready var populate_input: CheckBox = $Advanced/Layout/Populate
@onready var tree_input: SpinBox = $Advanced/Layout/Population/Trees
@onready var plant_input: SpinBox = $Advanced/Layout/Population/Plants
@onready var building_input: SpinBox = $Advanced/Layout/Population/Buildings
@onready var island_material: ShaderMaterial = island.material_override

func _ready() -> void:
	enabled.button_pressed = island.visible
	seed_input.value = island.island_seed
	radius_input.value = island.radius
	height_input.value = island.peak_height
	for value in island.RESOLUTIONS:
		resolution_input.add_item("%d × %d" % [value, value], value)
	resolution_input.select(resolution_input.get_item_index(island.resolution))
	width_input.value = island.width_scale
	length_input.value = island.length_scale
	coastline_input.value = island.coastline
	roughness_input.value = island.roughness
	ridges_input.value = island.ridges
	erosion_input.value = island.erosion
	beach_input.value = island.beach_width
	beach_height_input.value = island.beach_height
	fine_input.value = island.fine_detail
	surface_input.value = 0.0
	sand_picker.color = island.DEFAULT_SAND
	grass_picker.color = island.DEFAULT_GRASS
	rock_picker.color = island.DEFAULT_ROCK
	enabled.toggled.connect(func(value): island.visible = value)
	$Parameters/Generate.pressed.connect(_generate)
	$Parameters/Randomize.pressed.connect(_randomize)
	$Parameters/Edit.pressed.connect(func(): MenuWindow.open(advanced, Vector2i(500, 410)))
	$Advanced/Layout/Generate.pressed.connect(_generate)
	sand_picker.color_changed.connect(func(color): island_material.set_shader_parameter("sand_color", color))
	grass_picker.color_changed.connect(func(color): island_material.set_shader_parameter("grass_color", color))
	rock_picker.color_changed.connect(func(color): island_material.set_shader_parameter("rock_color", color))
	surface_input.value_changed.connect(func(value): island_material.set_shader_parameter("surface_detail", value))
	sand_material_input.toggled.connect(func(value): island_material.set_shader_parameter("sand_material_enabled", value))
	asset_gallery = AssetGallery.new()
	advanced.add_child(asset_gallery)
	$Advanced/Layout/AssetLibrary.pressed.connect(asset_gallery.open)
	asset_gallery.selection_changed.connect(_update_asset_summary)
	_update_asset_summary()

func _update_asset_summary() -> void:
	var lines: Array[String] = []
	for kind in Catalog.KINDS:
		lines.append("%s: %s" % [Catalog.KINDS[kind], Catalog.display_name(asset_gallery.selections[kind])])
	for kind in Catalog.SURFACE_KINDS:
		lines.append("%s: %s" % [Catalog.SURFACE_KINDS[kind], Catalog.display_name(asset_gallery.surface_selections[kind])])
	$Advanced/Layout/AssetLibrary.tooltip_text = "\n".join(lines) + "\nSelections apply with Generate island."

func _generate() -> void:
	island.resolution = resolution_input.get_selected_id()
	island.width_scale = width_input.value
	island.length_scale = length_input.value
	island.coastline = coastline_input.value
	island.roughness = roughness_input.value
	island.ridges = ridges_input.value
	island.erosion = erosion_input.value
	island.beach_width = beach_input.value
	island.beach_height = beach_height_input.value
	island.fine_detail = fine_input.value
	island.populate_enabled = populate_input.button_pressed
	island.tree_density = tree_input.value
	island.plant_density = plant_input.value
	island.building_density = building_input.value
	island.population_assets = asset_gallery.selections.duplicate()
	island.surface_materials = asset_gallery.surface_selections.duplicate()
	SurfaceMaterials.apply(island_material, island.surface_materials)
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
		"ridges": island.ridges,
		"erosion": island.erosion,
		"beach_width": island.beach_width,
		"beach_height": island.beach_height,
		"fine_detail": island.fine_detail,
		"surface_detail": surface_input.value,
		"sand_material_enabled": sand_material_input.button_pressed,
		"surface_materials": island.surface_materials.duplicate(),
		"sand_color": _color_array(sand_picker.color),
		"grass_color": _color_array(grass_picker.color),
		"rock_color": _color_array(rock_picker.color),
		"population": {
			"enabled": island.populate_enabled,
			"trees": island.tree_density,
			"plants": island.plant_density,
			"buildings": island.building_density,
			"assets": island.population_assets.duplicate(),
		},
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
	ridges_input.set_value_no_signal(data.get("ridges", 0.0))
	erosion_input.set_value_no_signal(data.get("erosion", 0.0))
	beach_input.set_value_no_signal(data.get("beach_width", 0.0))
	beach_height_input.set_value_no_signal(data.get("beach_height", island.LEGACY_BEACH_HEIGHT))
	fine_input.set_value_no_signal(data.get("fine_detail", 0.0))
	var population: Dictionary = data.get("population", {})
	populate_input.set_pressed_no_signal(population.get("enabled", false))
	tree_input.set_value_no_signal(population.get("trees", 100.0))
	plant_input.set_value_no_signal(population.get("plants", 100.0))
	building_input.set_value_no_signal(population.get("buildings", 100.0))
	asset_gallery.set_selections(population.get("assets", Catalog.defaults()))
	asset_gallery.set_surface_selections(data.get("surface_materials", Catalog.surface_defaults()))
	_update_asset_summary()
	surface_input.set_value_no_signal(data.get("surface_detail", 0.0))
	sand_picker.color = _array_color(data.get("sand_color", _color_array(island.DEFAULT_SAND)))
	grass_picker.color = _array_color(data.get("grass_color", _color_array(island.DEFAULT_GRASS)))
	rock_picker.color = _array_color(data.get("rock_color", _color_array(island.DEFAULT_ROCK)))
	island_material.set_shader_parameter("sand_color", sand_picker.color)
	island_material.set_shader_parameter("grass_color", grass_picker.color)
	island_material.set_shader_parameter("rock_color", rock_picker.color)
	island_material.set_shader_parameter("surface_detail", surface_input.value)
	sand_material_input.set_pressed_no_signal(data.get("sand_material_enabled", false))
	island_material.set_shader_parameter("sand_material_enabled", sand_material_input.button_pressed)
	_generate()

func defaults_snapshot() -> Dictionary:
	var data := settings_snapshot()
	var inputs := {
		"seed": seed_input, "radius": radius_input, "height": height_input,
		"width_scale": width_input, "length_scale": length_input,
		"coastline": coastline_input, "roughness": roughness_input,
		"ridges": ridges_input, "erosion": erosion_input, "beach_width": beach_input,
		"beach_height": beach_height_input, "fine_detail": fine_input,
	}
	for field in inputs:
		data[field] = inputs[field].value
	data.resolution = resolution_input.get_selected_id()
	data.surface_materials = asset_gallery.surface_selections.duplicate()
	data.population = {
		"enabled": populate_input.button_pressed, "trees": tree_input.value,
		"plants": plant_input.value, "buildings": building_input.value,
		"assets": asset_gallery.selections.duplicate(),
	}
	return data

func update_controls(capture_active: bool) -> void:
	$Parameters/Generate.disabled = capture_active
	$Parameters/Randomize.disabled = capture_active
	$Advanced/Layout/Generate.disabled = capture_active
	$Advanced/Layout/AssetLibrary.disabled = capture_active
	asset_gallery.set_locked(capture_active)

func _color_array(color: Color) -> Array:
	return [color.r, color.g, color.b]

func _array_color(values: Array) -> Color:
	return Color(values[0], values[1], values[2])
