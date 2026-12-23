extends SceneTree

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var sim = preload("res://ripple_sim.gd").new()
	root.add_child(sim)
	sim.set_process(false)
	check(sim.initialization_error.is_empty(), "tiled simulation initializes: " + sim.initialization_error)
	if not sim.initialization_error.is_empty():
		quit(1)
		return
	check(sim.impact(Vector2(12, 12), 0.4, 0.5).is_empty(), "impact inside the old patch succeeds")
	check(sim.tiles.size() == 1, "the wave starts in one tile, rather than a pre-enlarged patch")
	for i in 220:
		sim.step()
	await RenderingServer.frame_post_draw
	check(sim.runtime_error.is_empty() and sim.tiles.has(Vector2i(1, 1)), "propagation allocates the diagonal neighbor without another impact")
	var across := _region(sim, Vector2(16, 16), 48)
	var peak := 0.0
	for value in across:
		peak = maxf(peak, absf(value))
	check(peak > 0.00001, "waves propagate beyond both old square boundaries: peak %.8f" % peak)
	var seam_image: Image = await _render_region(sim, Vector2(15, 15))

	sim.clear()
	check(sim.tiles.is_empty() and sim.pending.is_empty(), "clear releases the active field and pending impacts")
	sim.impact(Vector2.ZERO, 0.4, 0.5)
	for i in 220:
		sim.step()
	await RenderingServer.frame_post_draw
	var interior := _region(sim, Vector2(4, 4), 48)
	var error := 0.0
	for i in interior.size():
		error = maxf(error, absf(interior[i] - across[i]))
	check(error < 0.00005, "cross-tile propagation matches the same wave inside a tile: max error %.8f" % error)
	var interior_image: Image = await _render_region(sim, Vector2(3, 3))
	var pixel_error := 0.0
	var pixel_peak := 0.0
	for y in seam_image.get_height():
		for x in seam_image.get_width():
			var a := seam_image.get_pixel(x, y)
			var b := interior_image.get_pixel(x, y)
			pixel_error = maxf(pixel_error, maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))))
			pixel_peak = maxf(pixel_peak, maxf(absf(a.r - 0.5), maxf(absf(a.g - 0.5), absf(a.b - 0.5))))
	check(pixel_peak > 0.01, "the rendered seam comparison contains a measurable wave, not two blank images")
	check(pixel_error < 0.012, "actual ocean shader height/normal sampling has no tile seam: pixel error %.8f" % pixel_error)
	print("Boundary wave peak: %.8f; translated field error: %.8f; rendered seam error: %.8f" % [peak, error, pixel_error])

	for i in 900:
		sim.step()
	await RenderingServer.frame_post_draw
	var traveled := _region(sim, Vector2(48, -4), 64)
	peak = 0.0
	for value in traveled:
		peak = maxf(peak, absf(value))
	check(sim.runtime_error.is_empty() and peak > 0.00001, "the wave keeps propagating across further tiles, beyond 48 metres")
	var before := _region(sim, Vector2(-4, -4), 64)
	sim.impact(Vector2(-1000, 1000), 0.7, 1.0)
	await RenderingServer.frame_post_draw
	check(_region(sim, Vector2(-4, -4), 64) == before, "a distant impact does not clear or move existing waves")
	sim.step()
	await RenderingServer.frame_post_draw
	var distant := _region(sim, Vector2(-1001, 999), 16)
	peak = 0.0
	for value in distant:
		peak = maxf(peak, absf(value))
	check(peak > 0.01, "negative and distant world coordinates receive their own wave field")

	sim.clear()
	sim.impact(Vector2(-12, -12), 0.4, 0.5)
	for i in 220:
		sim.step()
	await RenderingServer.frame_post_draw
	check(sim.tiles.has(Vector2i(-1, -1)), "waves also allocate and cross negative-coordinate corner neighbors")
	sim.clear()
	sim.impact(Vector2.ZERO, 0.4, 1.0)
	for i in 60:
		sim.step()
	await RenderingServer.frame_post_draw
	var replay := _region(sim, Vector2(-4, -4), 64)
	sim.clear()
	sim.impact(Vector2.ZERO, 0.4, 1.0)
	for i in 60:
		sim.step()
	await RenderingServer.frame_post_draw
	check(_region(sim, Vector2(-4, -4), 64) == replay, "fixed-step clear/replay reproduces exactly the same numerical field")
	sim.clear()
	sim.impact(Vector2.ZERO, 0.0000001, 0.5)
	for i in 16:
		sim.step()
	check(sim.tiles.is_empty(), "sub-micrometre waves retire their tiles instead of retaining GPU work")
	var reported: Array[String] = []
	sim.failed.connect(func(message: String): reported.append(message))
	var capacity: Array[bool] = []
	sim.capacity_changed.connect(func(limited: bool): capacity.append(limited))
	for i in sim.MAX_TILES - 1:
		check(sim.impact(Vector2(i * 64 + 12, 12), 0.4, 0.5).is_empty(), "reserve a distinct tile within the GPU budget")
	var reserved: Dictionary = sim.tiles.duplicate()
	check(sim.impact(Vector2(-10000, 16), 0.4, 0.5) == sim.CAPACITY_ERROR and capacity == [true], "a footprint that cannot fit reports capacity pressure")
	check(sim.tiles == reserved and sim.runtime_error.is_empty() and reported.is_empty(), "capacity rejection is atomic and never poisons the simulation")
	check(sim.impact(Vector2((sim.MAX_TILES - 1) * 64 + 12, 12), 0.4, 0.5).is_empty(), "a smaller footprint still fits after a rejected impact")
	var before_steps: int = sim.steps
	for i in 220:
		sim.step()
	check(sim.steps == before_steps + 220 and sim.runtime_error.is_empty() and sim.capacity_limited, "waves keep evolving when their next propagation tile cannot fit")
	check(sim.tiles.size() <= sim.MAX_TILES and sim.impact(Vector2(12, 12), 0.4, 0.5).is_empty(), "local impacts still work at capacity without deleting existing waves")
	peak = 0.0
	for value in _region(sim, Vector2(11, 11), 16):
		peak = maxf(peak, absf(value))
	check(peak > 0.0001, "the full simulation retains measurable waves instead of clearing its field")
	sim.clear()
	check(not sim.capacity_limited and capacity.back() == false and sim.impact(Vector2.ZERO, 0.4, 0.5).is_empty(), "clear resets capacity pressure and permits distant impacts again")
	sim.queue_free()
	await process_frame
	print("Connected ripple tiles: ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)


func _region(sim: Node, first: Vector2, width: int) -> PackedFloat32Array:
	var device := RenderingServer.get_rendering_device()
	var cache: Dictionary = {}
	var result := PackedFloat32Array()
	var cell_size: float = sim.PATCH_SIZE / sim.RESOLUTION
	for z in width:
		for x in width:
			var position := first + Vector2(x + 0.5, z + 0.5) * cell_size
			var coordinate: Vector2i = sim.tile_at(position)
			if not sim.tiles.has(coordinate):
				result.append(0.0)
				continue
			var layer: int = sim.tiles[coordinate]
			if not cache.has(layer):
				cache[layer] = device.texture_get_data(sim.textures[sim.current].rid, layer)
			var cell := Vector2i(((position - sim.GRID_ORIGIN - Vector2(coordinate) * sim.PATCH_SIZE) / cell_size).floor())
			var data: PackedByteArray = cache[layer]
			result.append(data.decode_float((cell.y * sim.RESOLUTION + cell.x) * 8))
	return result


func _render_region(sim: Node, origin: Vector2) -> Image:
	# Exercise the ocean shader's actual lookup and seam filtering in a small viewport.
	var source := FileAccess.get_file_as_string("res://assets/shaders/spatial/water.gdshader")
	var first := source.find("int ripple_layer(")
	var last := source.find("float shore_ground(")
	var shader := Shader.new()
	shader.code = """shader_type canvas_item;
uniform sampler2DArray ripple_height : filter_linear, repeat_disable;
uniform sampler2D ripple_lookup : filter_nearest, repeat_disable;
uniform vec2 ripple_origin;
uniform float ripple_size = 32.0;
uniform vec2 test_origin;
""" + source.substr(first, last - first) + """
void fragment() {
	vec2 world = test_origin + UV * 2.0;
	float height = ripple_at(world);
	vec2 gradient = vec2(
		ripple_at(world + vec2(0.125, 0.0)) - ripple_at(world - vec2(0.125, 0.0)),
		ripple_at(world + vec2(0.0, 0.125)) - ripple_at(world - vec2(0.0, 0.125))) / 0.25;
	COLOR = vec4(vec3(0.5) + vec3(height, gradient) * 16.0, 1.0);
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("ripple_height", sim.output)
	material.set_shader_parameter("ripple_lookup", sim.lookup)
	material.set_shader_parameter("ripple_origin", sim.GRID_ORIGIN)
	material.set_shader_parameter("test_origin", origin)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(64, 64)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var rectangle := ColorRect.new()
	rectangle.size = Vector2(64, 64)
	rectangle.material = material
	viewport.add_child(rectangle)
	await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	await process_frame
	return image
