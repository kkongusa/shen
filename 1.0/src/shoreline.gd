extends Node

@onready var island = $"../Island"
@onready var water = $"../Ocean/Water"

var water_material: ShaderMaterial
var island_material: ShaderMaterial

func _ready() -> void:
	water_material = water.material_override
	island_material = island.material_override
	island.terrain_changed.connect(_update_terrain)
	island.visibility_changed.connect(_update_active)
	_update_terrain()
	_update_active()

func _process(_delta: float) -> void:
	var active: bool = island.is_visible_in_tree()
	if not active:
		return
	var world_to_island: Transform3D = island.global_transform.affine_inverse()
	water_material.set_shader_parameter("shore_world_to_island", world_to_island)
	water_material.set_shader_parameter("shore_island_to_world", island.global_transform)
	island_material.set_shader_parameter("shore_sea_level", water.global_position.y)
	island_material.set_shader_parameter("shore_map_scales", water_material.get_shader_parameter("map_scales"))

func _update_active() -> void:
	var active: bool = island.is_visible_in_tree()
	water_material.set_shader_parameter("shore_enabled", active)
	island_material.set_shader_parameter("shore_enabled", active)

func _update_terrain() -> void:
	water_material.set_shader_parameter("shore_heightmap", island.height_texture)
	water_material.set_shader_parameter("shore_extent", island.terrain_extent)
