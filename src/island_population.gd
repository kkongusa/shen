extends Node3D

const PALMS := [
	preload("res://island_assets/pirate/Environment_PalmTree_1.gltf"),
	preload("res://island_assets/pirate/Environment_PalmTree_2.gltf"),
	preload("res://island_assets/pirate/Environment_PalmTree_3.gltf"),
]
const HOUSES := [
	preload("res://island_assets/pirate/Environment_House1.gltf"),
	preload("res://island_assets/pirate/Environment_House2.gltf"),
	preload("res://island_assets/pirate/Environment_House3.gltf"),
]
const HOUSE_HALF_EXTENTS := [Vector2(5.9, 1.8), Vector2(1.6, 1.6), Vector2(3.2, 1.5)]
const ROCKS := [
	preload("res://island_assets/pirate/Environment_Rock_1.gltf"),
	preload("res://island_assets/pirate/Environment_Rock_2.gltf"),
	preload("res://island_assets/pirate/Environment_Rock_3.gltf"),
]
const FOLIAGE := [
	preload("res://island_assets/village/Prop_Vine1.gltf"),
	preload("res://island_assets/village/Prop_Vine2.gltf"),
	preload("res://island_assets/village/Prop_Vine4.gltf"),
]

var placements: Array[Dictionary] = []
var heights: PackedFloat32Array
var resolution := 0
var extent := Vector2.ZERO
var sea_level := 0.0
var prefer_beach := false
var beach_height := 0.0
var minimum_clearance := 1.5
var house_clearance := 1.0
var occupied: Array[Dictionary] = []


func rebuild(island, terrain: PackedFloat32Array) -> void:
	for child in get_children():
		child.free()
	placements.clear()
	occupied.clear()
	if not island.populate_enabled:
		return
	heights = terrain
	resolution = island.resolution
	extent = island.terrain_extent
	sea_level = island.to_local(Vector3(island.global_position.x, island.get_node("../Ocean/Water").global_position.y, island.global_position.z)).y
	prefer_beach = island.beach_width > 0.0
	beach_height = island.beach_height
	minimum_clearance = minf(1.5, beach_height * 0.7) if prefer_beach else 1.5
	house_clearance = minf(1.0, beach_height * 0.5) if prefer_beach else 1.0
	var area_scale: float = PI * island.radius * island.radius * island.width_scale * island.length_scale / 10000.0
	_scatter(island.island_seed + 101, "house", HOUSES, mini(roundi(4.0 * area_scale * island.building_density / 100.0), 30))
	_scatter(island.island_seed + 202, "palm", PALMS, mini(roundi(70.0 * area_scale * island.tree_density / 100.0), 500))
	_scatter(island.island_seed + 303, "foliage", FOLIAGE, mini(roundi(120.0 * area_scale * island.plant_density / 100.0), 800))
	_scatter(island.island_seed + 404, "rock", ROCKS, mini(roundi(24.0 * area_scale * island.plant_density / 100.0), 160))
	heights = PackedFloat32Array()


func _scatter(seed_value: int, kind: String, models: Array, target: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var placed := 0
	for attempt in target * (4000 if kind == "house" else 80):
		if placed >= target:
			break
		var point := Vector2(rng.randf_range(-extent.x, extent.x), rng.randf_range(-extent.y, extent.y))
		var ground := _sample(point)
		var height: float = ground.x
		var slope: float = ground.y
		if height < sea_level + minimum_clearance:
			continue
		var model_index := rng.randi_range(0, models.size() - 1)
		if kind == "house" and rng.randf() < 0.7:
			model_index = 1
		var angle := rng.randf_range(0.0, TAU)
		var clearance := 0.35
		if kind == "house":
			var half_extents: Vector2 = HOUSE_HALF_EXTENTS[model_index]
			clearance = half_extents.length()
			if prefer_beach and height > sea_level + beach_height + 1.3 and attempt < target * 3000:
				continue
			if height > sea_level + 15.0 or slope > 0.65 or not _house_fits(point, angle, half_extents):
				continue
		elif kind == "palm":
			if height > sea_level + 14.0 or slope > 0.9:
				continue
			clearance = 1.4
		elif height > sea_level + 25.0 or slope > 1.0:
			continue
		if _overlaps(point, clearance):
			continue
		var model: PackedScene = models[model_index]
		var instance: Node3D = model.instantiate()
		instance.name = "%s_%d" % [kind, placed]
		add_child(instance)
		instance.position = Vector3(point.x, height, point.y)
		instance.rotation.y = angle
		var scale_factor := rng.randf_range(0.8, 1.1)
		if kind == "palm":
			scale_factor = rng.randf_range(1.1, 1.7)
		elif kind == "foliage":
			instance.rotation.x = PI / 2.0
			instance.position.y += 0.12
			scale_factor = rng.randf_range(0.6, 1.2)
		elif kind == "house":
			instance.position.y -= minf(0.3, maxf(0.0, height - sea_level - 0.05))
			scale_factor = 0.75
		instance.scale = Vector3.ONE * scale_factor
		placements.append({"kind": kind, "transform": instance.transform})
		if kind == "house" or kind == "palm":
			occupied.append({"position": point, "radius": clearance})
		placed += 1


func _house_fits(point: Vector2, angle: float, half_extents: Vector2) -> bool:
	var low := INF
	var high := -INF
	for signs in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
		var sample := _sample(point + (half_extents * signs).rotated(-angle))
		if sample.x < sea_level + house_clearance:
			return false
		low = minf(low, sample.x)
		high = maxf(high, sample.x)
	return high - low <= 1.5


func _overlaps(point: Vector2, clearance: float) -> bool:
	for item in occupied:
		if point.distance_squared_to(item.position) < pow(clearance + item.radius, 2.0):
			return true
	return false


func _sample(point: Vector2) -> Vector2:
	var uv := point / (extent * 2.0) + Vector2(0.5, 0.5)
	if uv.x < 0.0 or uv.x >= 1.0 or uv.y < 0.0 or uv.y >= 1.0:
		return Vector2(-INF, INF)
	var grid := uv * resolution
	var x := floori(grid.x)
	var z := floori(grid.y)
	var f := grid - Vector2(x, z)
	var side := resolution + 1
	var a := heights[z * side + x]
	var b := heights[z * side + x + 1]
	var c := heights[(z + 1) * side + x]
	var d := heights[(z + 1) * side + x + 1]
	var dx: float
	var dz: float
	var height: float
	if f.x + f.y <= 1.0:
		dx = b - a
		dz = c - a
		height = a + dx * f.x + dz * f.y
	else:
		dx = d - c
		dz = d - b
		height = d - dx * (1.0 - f.x) - dz * (1.0 - f.y)
	var gradient := Vector2(dx / (extent.x * 2.0 / resolution), dz / (extent.y * 2.0 / resolution))
	return Vector2(height, gradient.length())
