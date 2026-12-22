extends RefCounted

const RESOLUTION := 128
const NEIGHBORS := [
	Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1),
	Vector2i(-1, 0), Vector2i(1, 0),
	Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1),
]


static func apply(heights: PackedFloat32Array, vertices: PackedVector3Array, resolution: int, extent: Vector2, seed_value: int, sea_level: float, peak_height: float, beach_height: float, ridges: float, erosion: float) -> void:
	if ridges == 0.0 and erosion == 0.0:
		return
	# A fixed control grid bounds erosion cost and keeps landforms independent of mesh detail.
	var side := RESOLUTION + 1
	var stride := resolution / RESOLUTION
	var original := PackedFloat32Array()
	var shaped := PackedFloat32Array()
	var mask := PackedFloat32Array()
	original.resize(side * side)
	shaped.resize(side * side)
	mask.resize(side * side)
	var ridge := FastNoiseLite.new()
	ridge.seed = seed_value + 5101
	ridge.frequency = 2.0
	ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridge.fractal_octaves = 3
	var warp := FastNoiseLite.new()
	warp.seed = seed_value + 6101
	warp.frequency = 1.8
	warp.fractal_octaves = 2
	var protected_height := sea_level + maxf(beach_height + 2.0, 3.0)
	var inland_height := protected_height + 7.0
	for z in side:
		for x in side:
			var index := z * side + x
			var height := heights[z * stride * (resolution + 1) + x * stride]
			original[index] = height
			mask[index] = smoothstep(protected_height, inland_height, height)
			var point := Vector2(float(x) / RESOLUTION - 0.5, float(z) / RESOLUTION - 0.5) * 2.6
			var warped := point + 0.22 * Vector2(warp.get_noise_2d(point.x, point.y), warp.get_noise_2d(point.x + 19.0, point.y - 31.0))
			var signal_value := ridge.get_noise_2d(warped.x, warped.y)
			var relief := (signal_value - 1.0) * 0.55 * maxf(height - sea_level, 0.0)
			shaped[index] = height + relief * ridges * mask[index]
	if erosion > 0.0:
		var spacing := extent * 2.0 / RESOLUTION
		for iteration in 3:
			_erode(shaped, mask, spacing, peak_height, erosion)
	var offsets := PackedFloat32Array()
	offsets.resize(side * side)
	for i in offsets.size():
		offsets[i] = shaped[i] - original[i]
	for z in resolution + 1:
		for x in resolution + 1:
			var index := z * (resolution + 1) + x
			var weight := smoothstep(protected_height, inland_height, heights[index])
			if weight == 0.0:
				continue
			var grid := Vector2(float(x), float(z)) * RESOLUTION / resolution
			var cell := Vector2i(mini(floori(grid.x), RESOLUTION - 1), mini(floori(grid.y), RESOLUTION - 1))
			var fraction := grid - Vector2(cell)
			var a := cell.y * side + cell.x
			var offset := lerpf(lerpf(offsets[a], offsets[a + 1], fraction.x), lerpf(offsets[a + side], offsets[a + side + 1], fraction.x), fraction.y)
			heights[index] = maxf(protected_height, heights[index] + offset * weight)
			vertices[index].y = heights[index]


static func _erode(heights: PackedFloat32Array, mask: PackedFloat32Array, spacing: Vector2, peak_height: float, strength: float) -> void:
	var side := RESOLUTION + 1
	var order: Array[int] = []
	var downstream := PackedInt32Array()
	var slopes := PackedFloat32Array()
	var drainage := PackedFloat32Array()
	downstream.resize(heights.size())
	downstream.fill(-1)
	slopes.resize(heights.size())
	drainage.resize(heights.size())
	drainage.fill(spacing.x * spacing.y)
	for z in range(1, RESOLUTION):
		for x in range(1, RESOLUTION):
			var index := z * side + x
			order.append(index)
			for direction in NEIGHBORS:
				var next: int = index + direction.y * side + direction.x
				var distance: float = (Vector2(direction) * spacing).length()
				var slope := (heights[index] - heights[next]) / distance
				if slope > slopes[index]:
					slopes[index] = slope
					downstream[index] = next
	order.sort_custom(func(a: int, b: int): return heights[a] > heights[b] if heights[a] != heights[b] else a < b)
	for index in order:
		if downstream[index] >= 0:
			drainage[downstream[index]] += drainage[index]
	var changes := PackedFloat32Array()
	changes.resize(heights.size())
	for index in order:
		var next := downstream[index]
		if next < 0 or mask[index] == 0.0:
			continue
		# Stream-power incision deepens converging drainage paths more than isolated slopes.
		var catchment := maxf(drainage[index] - spacing.x * spacing.y * 2.0, 0.0)
		var incision := minf(peak_height * 0.055, 0.18 * sqrt(catchment) * pow(slopes[index], 0.7))
		changes[index] -= incision * strength * mask[index]
		var drop := heights[index] - heights[next]
		var distance := drop / slopes[index]
		var scree := maxf(drop - distance * 0.8, 0.0) * 0.12 * strength * minf(mask[index], mask[next])
		changes[index] -= scree
		changes[next] += scree
	for index in order:
		heights[index] += changes[index]
