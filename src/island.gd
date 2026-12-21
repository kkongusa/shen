extends MeshInstance3D

const GRID_SIZE := 128
const EDGE_DEPTH := 8.0
const DEFAULT_SEED := 42
const DEFAULT_RADIUS := 55.0
const DEFAULT_HEIGHT := 38.0

var island_seed := DEFAULT_SEED
var radius := DEFAULT_RADIUS
var peak_height := DEFAULT_HEIGHT

func _ready() -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 1.0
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
	var side := GRID_SIZE + 1
	var extent := radius * 1.3
	var spacing := extent * 2.0 / GRID_SIZE
	var heights := PackedFloat32Array()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	heights.resize(side * side)
	vertices.resize(side * side)
	normals.resize(side * side)
	colors.resize(side * side)
	indices.resize(GRID_SIZE * GRID_SIZE * 6)
	for z in side:
		for x in side:
			var px := -extent + x * spacing
			var pz := -extent + z * spacing
			var point := Vector2(px, pz) / radius
			var distance := point.length()
			var direction := point.normalized() if distance > 0.0 else Vector2.RIGHT
			var shoreline := 0.88 + 0.22 * noise.get_noise_2d(direction.x * 1.6, direction.y * 1.6)
			var elevation := pow(maxf(0.0, 1.0 - distance / shoreline), 1.15)
			var detail := 0.9 + 0.3 * noise.get_noise_2d(point.x * 3.2 + 11.0, point.y * 3.2 - 7.0)
			var height := -EDGE_DEPTH + (peak_height + EDGE_DEPTH) * elevation * detail
			var index := z * side + x
			heights[index] = height
			vertices[index] = Vector3(px, height, pz)
	for z in side:
		for x in side:
			var index := z * side + x
			var left := heights[z * side + maxi(x - 1, 0)]
			var right := heights[z * side + mini(x + 1, GRID_SIZE)]
			var back := heights[maxi(z - 1, 0) * side + x]
			var front := heights[mini(z + 1, GRID_SIZE) * side + x]
			var normal := Vector3(left - right, spacing * 2.0, back - front).normalized()
			normals[index] = normal
			var beach := Color(0.52, 0.40, 0.25)
			var grass := Color(0.12, 0.30, 0.08)
			var rock := Color(0.25, 0.24, 0.21)
			var above_water := smoothstep(0.5, 5.0, heights[index])
			var rocky := clampf((0.82 - normal.y) * 2.0 + smoothstep(peak_height * 0.8, peak_height, heights[index]) * 0.3, 0.0, 1.0)
			colors[index] = beach.lerp(grass, above_water).lerp(rock, rocky * above_water)
			if x < GRID_SIZE and z < GRID_SIZE:
				var cell := (z * GRID_SIZE + x) * 6
				indices[cell] = index
				indices[cell + 1] = index + side
				indices[cell + 2] = index + 1
				indices[cell + 3] = index + 1
				indices[cell + 4] = index + side
				indices[cell + 5] = index + side + 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var generated := ArrayMesh.new()
	generated.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = generated
