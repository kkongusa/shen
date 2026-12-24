extends MeshInstance3D

signal terrain_changed

const DEFAULT_RESOLUTION := 128
const RESOLUTIONS := [128, 256, 512, 1024, 2048, 4096, 8192]
const EDGE_DEPTH := 8.0
const DEFAULT_SEED := 42
const DEFAULT_RADIUS := 55.0
const DEFAULT_HEIGHT := 38.0
const DEFAULT_BEACH_WIDTH := 15.0
const DEFAULT_BEACH_HEIGHT := 0.3
const LEGACY_BEACH_HEIGHT := 2.2
const SHORE_SMOOTHING_RADIUS := 2.25
const DEFAULT_SAND := Color(0.52, 0.40, 0.25)
const DEFAULT_GRASS := Color(0.12, 0.30, 0.08)
const DEFAULT_ROCK := Color(0.25, 0.24, 0.21)
const DEFAULT_RIDGES := 0.65
const DEFAULT_EROSION := 0.45

var island_seed := DEFAULT_SEED
var radius := DEFAULT_RADIUS
var peak_height := DEFAULT_HEIGHT
var resolution := DEFAULT_RESOLUTION
var width_scale := 1.0
var length_scale := 1.0
var coastline := 1.0
var roughness := 1.0
var fine_detail := 0.0
var ridges := DEFAULT_RIDGES
var erosion := DEFAULT_EROSION
var beach_width := DEFAULT_BEACH_WIDTH
var beach_height := DEFAULT_BEACH_HEIGHT
var populate_enabled := true
var tree_density := 100.0
var plant_density := 100.0
var building_density := 100.0
var population_assets := preload("res://island_asset_catalog.gd").defaults()
var surface_materials := preload("res://island_asset_catalog.gd").surface_defaults()
var height_texture: ImageTexture
var terrain_extent := Vector2.ZERO
var terrain_heights: PackedFloat32Array

func _ready() -> void:
	var material := ShaderMaterial.new()
	material.shader = preload("res://island_surface.gdshader")
	material.set_shader_parameter("sand_color", DEFAULT_SAND)
	material.set_shader_parameter("grass_color", DEFAULT_GRASS)
	material.set_shader_parameter("rock_color", DEFAULT_ROCK)
	material.set_shader_parameter("surface_detail", 0.0)
	material.set_shader_parameter("sand_albedo", preload("res://island_materials/sand/Ground054_1K-JPG_Color.jpg"))
	material.set_shader_parameter("sand_normal", preload("res://island_materials/sand/Ground054_1K-JPG_NormalGL.jpg"))
	material.set_shader_parameter("sand_roughness", preload("res://island_materials/sand/Ground054_1K-JPG_Roughness.jpg"))
	material.set_shader_parameter("sand_ao", preload("res://island_materials/sand/Ground054_1K-JPG_AmbientOcclusion.jpg"))
	material_override = material
	generate(island_seed, radius, peak_height)

func generate(new_seed: int, new_radius: float, new_height: float) -> void:
	island_seed = new_seed
	radius = new_radius
	peak_height = new_height
	var noise := FastNoiseLite.new()
	noise.seed = island_seed
	noise.frequency = 1.0
	noise.fractal_octaves = 4
	var side := resolution + 1
	var extent_x := radius * 1.3 * width_scale
	var extent_z := radius * 1.3 * length_scale
	var spacing_x := extent_x * 2.0 / resolution
	var spacing_z := extent_z * 2.0 / resolution
	var sea_level := to_local(Vector3(global_position.x, get_node("../Ocean/Water").global_position.y, global_position.z)).y
	var heights := PackedFloat32Array()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	heights.resize(side * side)
	vertices.resize(side * side)
	normals.resize(side * side)
	colors.resize(side * side)
	indices.resize(resolution * resolution * 6)
	for z in side:
		for x in side:
			var px := -extent_x + x * spacing_x
			var pz := -extent_z + z * spacing_z
			var point := Vector2(px / (radius * width_scale), pz / (radius * length_scale))
			var distance := point.length()
			var direction := point.normalized() if distance > 0.0 else Vector2.RIGHT
			var shoreline := 0.88 + 0.22 * coastline * noise.get_noise_2d(direction.x * 1.6, direction.y * 1.6)
			var elevation := pow(maxf(0.0, 1.0 - distance / shoreline), 1.15)
			var detail := 0.9 + 0.3 * roughness * noise.get_noise_2d(point.x * 3.2 + 11.0, point.y * 3.2 - 7.0)
			detail += 0.15 * fine_detail * noise.get_noise_2d(point.x * 14.0 - 23.0, point.y * 14.0 + 17.0)
			var height := -EDGE_DEPTH + (peak_height + EDGE_DEPTH) * elevation * detail
			var index := z * side + x
			heights[index] = height
			vertices[index] = Vector3(px, height, pz)
	if beach_width > 0.0:
		_smooth_shoreline(heights, vertices, side, spacing_x, spacing_z, sea_level)
		for z in side:
			for x in side:
				var index := z * side + x
				var height := heights[index]
				if height <= sea_level:
					continue
				var point := Vector2(vertices[index].x / (radius * width_scale), vertices[index].z / (radius * length_scale))
				var distance := point.length()
				var direction := point.normalized() if distance > 0.0 else Vector2.RIGHT
				var shoreline := 0.88 + 0.22 * coastline * noise.get_noise_2d(direction.x * 1.6, direction.y * 1.6)
				var detail := 0.9 + 0.3 * roughness * noise.get_noise_2d(point.x * 3.2 + 11.0, point.y * 3.2 - 7.0)
				detail += 0.15 * fine_detail * noise.get_noise_2d(point.x * 14.0 - 23.0, point.y * 14.0 + 17.0)
				var radial_scale := Vector2(direction.x * width_scale, direction.y * length_scale).length()
				# Estimate inland distance from the original profile's slope at sea level.
				var coast_elevation := maxf(EDGE_DEPTH + sea_level, 0.001) / maxf((peak_height + EDGE_DEPTH) * detail, 0.001)
				var coast_slope := (peak_height + EDGE_DEPTH) * detail * 1.15 * pow(coast_elevation, 0.15 / 1.15) / (shoreline * radius * radial_scale)
				var inland := (height - sea_level) / maxf(coast_slope, 0.01)
				var width := minf(beach_width, shoreline * radius * radial_scale * 0.5)
				var beach_blend := 1.0 - smoothstep(width * 0.6, width, inland)
				var shelf := beach_height * smoothstep(0.0, 3.0, inland) + 0.025 * inland * (beach_height / LEGACY_BEACH_HEIGHT)
				height = lerpf(height, minf(height, sea_level + shelf), beach_blend)
				heights[index] = height
				vertices[index].y = height
	preload("res://island_landforms.gd").apply(heights, vertices, resolution, Vector2(extent_x, extent_z), island_seed, sea_level, peak_height, beach_height if beach_width > 0.0 else 0.0, ridges, erosion)
	for z in side:
		for x in side:
			var index := z * side + x
			var left := heights[z * side + maxi(x - 1, 0)]
			var right := heights[z * side + mini(x + 1, resolution)]
			var back := heights[maxi(z - 1, 0) * side + x]
			var front := heights[mini(z + 1, resolution) * side + x]
			var normal := Vector3((left - right) / (spacing_x * 2.0), 1.0, (back - front) / (spacing_z * 2.0)).normalized()
			normals[index] = normal
			var above_water := smoothstep(0.5, 5.0, heights[index] - sea_level)
			if beach_width > 0.0:
				above_water *= smoothstep(beach_height + 0.3, beach_height + 2.3, heights[index] - sea_level)
			var rocky := clampf((0.82 - normal.y) * 2.0 + smoothstep(peak_height * 0.8, peak_height, heights[index]) * 0.3, 0.0, 1.0)
			colors[index] = Color(above_water, rocky * above_water, 0.0, 1.0)
			if x < resolution and z < resolution:
				var cell := (z * resolution + x) * 6
				indices[cell] = index
				indices[cell + 1] = index + 1
				indices[cell + 2] = index + side
				indices[cell + 3] = index + 1
				indices[cell + 4] = index + side + 1
				indices[cell + 5] = index + side
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var generated := ArrayMesh.new()
	generated.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = generated
	terrain_extent = Vector2(extent_x, extent_z)
	var height_image := Image.create_from_data(side, side, false, Image.FORMAT_RF, heights.to_byte_array())
	height_texture = ImageTexture.create_from_image(height_image)
	terrain_heights = heights
	$Population.rebuild(self, heights)
	terrain_changed.emit()


func ground_at(point: Vector2) -> Vector2:
	return preload("res://island_population.gd").sample_grid(point, terrain_heights, resolution, terrain_extent)


func _smooth_shoreline(heights: PackedFloat32Array, vertices: PackedVector3Array, side: int, spacing_x: float, spacing_z: float, sea_level: float) -> void:
	var radius_x := clampi(roundi(SHORE_SMOOTHING_RADIUS / spacing_x), 1, side - 1)
	var radius_z := clampi(roundi(SHORE_SMOOTHING_RADIUS / spacing_z), 1, side - 1)
	var horizontal := PackedFloat32Array()
	horizontal.resize(heights.size())
	for z in side:
		var row := z * side
		var total := heights[row] * (radius_x + 1)
		for x in range(1, radius_x + 1):
			total += heights[row + x]
		for x in side:
			horizontal[row + x] = total / (radius_x * 2 + 1)
			total += heights[row + mini(x + radius_x + 1, side - 1)] - heights[row + maxi(x - radius_x, 0)]
	for x in side:
		var total := horizontal[x] * (radius_z + 1)
		for z in range(1, radius_z + 1):
			total += horizontal[z * side + x]
		for z in side:
			var index := z * side + x
			var blend := 1.0 - smoothstep(1.0, 3.0, absf(heights[index] - sea_level))
			if blend > 0.0:
				heights[index] = lerpf(heights[index], total / (radius_z * 2 + 1), blend)
				vertices[index].y = heights[index]
			total += horizontal[mini(z + radius_z + 1, side - 1) * side + x] - horizontal[maxi(z - radius_z, 0) * side + x]
