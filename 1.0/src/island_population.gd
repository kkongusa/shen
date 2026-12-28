extends Node3D

const Catalog = preload("res://island_asset_catalog.gd")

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
var asset_selections := Catalog.defaults()


func rebuild(island, terrain: PackedFloat32Array) -> void:
	var objects = island.get_node("../IslandObjects")
	objects.begin_population()
	for child in get_children():
		child.free()
	placements.clear()
	occupied.clear()
	if not island.populate_enabled:
		objects.end_population()
		return
	heights = terrain
	resolution = island.resolution
	extent = island.terrain_extent
	sea_level = island.to_local(Vector3(island.global_position.x, island.get_node("../Ocean/Water").global_position.y, island.global_position.z)).y
	prefer_beach = island.beach_width > 0.0
	beach_height = island.beach_height
	minimum_clearance = minf(1.5, beach_height * 0.7) if prefer_beach else 1.5
	house_clearance = minf(1.0, beach_height * 0.5) if prefer_beach else 1.0
	asset_selections = island.population_assets.duplicate()
	var area_scale: float = PI * island.radius * island.radius * island.width_scale * island.length_scale / 10000.0
	_scatter(island.island_seed + 101, "house", mini(roundi(4.0 * area_scale * island.building_density / 100.0), 30))
	_scatter(island.island_seed + 202, "palm", mini(roundi(70.0 * area_scale * island.tree_density / 100.0), 500))
	_scatter(island.island_seed + 303, "foliage", mini(roundi(120.0 * area_scale * island.plant_density / 100.0), 800))
	_scatter(island.island_seed + 404, "rock", mini(roundi(24.0 * area_scale * island.plant_density / 100.0), 160))
	heights = PackedFloat32Array()
	objects.end_population()


func _scatter(seed_value: int, kind: String, target: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var models := Catalog.choices(kind, asset_selections[kind])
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
		if kind == "house" and asset_selections[kind] == "mix" and rng.randf() < 0.7:
			model_index = 1
		var item: Dictionary = models[model_index]
		var angle := rng.randf_range(0.0, TAU)
		var clearance := 0.35
		var base_height := height
		if kind == "house":
			var half_extents := Vector2(item.footprint[0], item.footprint[1])
			clearance = half_extents.length()
			if prefer_beach and height > sea_level + beach_height + 1.3 and attempt < target * 3000:
				continue
			# Roof overhang needs spacing, but only the deck and steps need level ground.
			var ground_footprint: Array = item.get("ground_footprint", item.footprint)
			var ground_extents := Vector2(ground_footprint[0], ground_footprint[1])
			var ground_range := _footprint_heights(point, angle, ground_extents, item.has("ground_footprint"))
			if height > sea_level + 15.0 or slope > 0.65 or ground_range.x < sea_level + house_clearance or ground_range.y - ground_range.x > float(item.get("fit_span", 1.5)):
				continue
			if item.has("ground_footprint"):
				base_height = ground_range.x
		elif kind == "palm":
			if height > sea_level + 14.0 or slope > 0.9:
				continue
			clearance = 1.4
		elif height > sea_level + 25.0 or slope > 1.0:
			continue
		if _overlaps(point, clearance):
			continue
		var model: PackedScene = Catalog.scene_for(item)
		var instance: Node3D = model.instantiate()
		instance.name = "%s_%d" % [kind, placed]
		add_child(instance)
		instance.position = Vector3(point.x, base_height, point.y)
		instance.rotation.y = angle
		instance.rotation.x = deg_to_rad(float(item.get("pitch_degrees", 0.0)))
		var scale_factor := rng.randf_range(0.8, 1.1)
		if kind == "palm":
			scale_factor = rng.randf_range(1.1, 1.7)
		elif kind == "foliage":
			scale_factor = rng.randf_range(0.6, 1.2)
		elif kind == "house":
			instance.position.y -= minf(float(item.get("embed", 0.3)), maxf(0.0, base_height - sea_level - 0.05))
			scale_factor = float(item.scale[0])
		instance.position.y += float(item.get("offset_y", 0.0))
		instance.scale = Vector3.ONE * scale_factor
		placements.append({"kind": kind, "asset_id": item.id, "transform": instance.transform})
		get_node("../../IslandObjects").adopt_generated(instance, kind, placed, item.id)
		if kind == "house" or kind == "palm":
			occupied.append({"position": point, "radius": clearance})
		placed += 1


func _footprint_heights(point: Vector2, angle: float, half_extents: Vector2, detailed: bool = false) -> Vector2:
	var low := INF
	var high := -INF
	var coordinates := [-1, 0, 1] if detailed else [-1, 1]
	for x in coordinates:
		for z in coordinates:
			var sample := _sample(point + (half_extents * Vector2(x, z)).rotated(-angle))
			low = minf(low, sample.x)
			high = maxf(high, sample.x)
	return Vector2(low, high)


func _overlaps(point: Vector2, clearance: float) -> bool:
	for item in occupied:
		if point.distance_squared_to(item.position) < pow(clearance + item.radius, 2.0):
			return true
	return false


func _sample(point: Vector2) -> Vector2:
	return sample_grid(point, heights, resolution, extent)


static func sample_grid(point: Vector2, heights: PackedFloat32Array, resolution: int, extent: Vector2) -> Vector2:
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
