extends Node

signal failed(message: String)
signal capacity_changed(limited: bool)

const RESOLUTION := 256
const PATCH_SIZE := 32.0
const GRID_ORIGIN := Vector2(-16.0, -16.0)
const STEP := 1.0 / 60.0
const WAVE_SPEED := 3.0
const MAX_STEPS := 4
const MAX_TILES := 128
const LOOKUP_SIZE := 64
const ACTIVITY_INTERVAL := 8
const QUIET_HEIGHT := 0.0001
const LEGACY_QUIET_HEIGHT := 0.000001
const CAPACITY_ERROR := "Ripple GPU budget is full. Existing ripples continue; use Ripples > Clear all ripples or reduce simultaneous impacts."

var context: RenderingContext
var textures: Array[RenderingContext.Descriptor] = []
var sets: Array[RID] = []
var pipeline: RID
var topology: RenderingContext.Descriptor
var activity: RenderingContext.Descriptor
var output := Texture2DArrayRD.new()
var lookup: ImageTexture
var tiles: Dictionary = {}
var slots: Dictionary = {}
var current := 0
var accumulator := 0.0
var pending: Array[Vector4] = []
var damping := 0.995
var paused := false
var initialization_error := ""
var runtime_error := ""
var capacity_limited := false
var quiet_height := QUIET_HEIGHT
var steps := 0
var layer_count := 0
var blank := PackedByteArray()
var blank_activity := PackedByteArray()


func _ready() -> void:
	var device := RenderingServer.get_rendering_device()
	if device == null:
		initialization_error = "Ripples require the Forward+ Vulkan renderer."
		set_process(false)
		return
	context = RenderingContext.create(device)
	var shader := context.load_shader("res://ripple_step.glsl")
	if not shader.is_valid():
		initialization_error = "Could not create the ripple compute shader."
		set_process(false)
		return
	var format := RDTextureFormat.new()
	format.width = RESOLUTION
	format.height = RESOLUTION
	format.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
	format.array_layers = MAX_TILES
	format.format = RenderingDevice.DATA_FORMAT_R32G32_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	blank.resize(RESOLUTION * RESOLUTION * 8)
	var layers: Array[PackedByteArray] = []
	for i in MAX_TILES:
		layers.append(blank)
	for i in 2:
		var rid := device.texture_create(format, RDTextureView.new(), layers)
		if not rid.is_valid():
			initialization_error = "Could not create a ripple simulation texture."
			set_process(false)
			return
		textures.append(RenderingContext.Descriptor.new(context.deletion_queue.push(rid), RenderingDevice.UNIFORM_TYPE_IMAGE))
	topology = context.create_storage_buffer(MAX_TILES * 32)
	blank_activity.resize(MAX_TILES * 8)
	activity = context.create_storage_buffer(blank_activity.size())
	sets.append(context.create_descriptor_set([textures[0], textures[1], topology, activity], shader))
	sets.append(context.create_descriptor_set([textures[1], textures[0], topology, activity], shader))
	if not sets[0].is_valid() or not sets[1].is_valid():
		initialization_error = "Could not bind the ripple simulation textures."
		set_process(false)
		return
	pipeline = context.deletion_queue.push(device.compute_pipeline_create(shader))
	if not pipeline.is_valid():
		initialization_error = "Could not create the tiled ripple compute pipeline."
		set_process(false)
		return
	_publish_tiles()
	output.texture_rd_rid = textures[0].rid


func impact(world_position: Vector2, strength: float, radius: float) -> String:
	if not runtime_error.is_empty():
		return runtime_error
	# Reserve the Gaussian footprint and a guard band before injecting the impact.
	var extent := Vector2.ONE * (radius * 3.0 + 2.0)
	var first := tile_at(world_position - extent)
	var last := tile_at(world_position + extent)
	var required: Array[Vector2i] = []
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var coordinate := Vector2i(x, z)
			if not tiles.has(coordinate):
				required.append(coordinate)
	if required.size() > MAX_TILES - tiles.size():
		_set_capacity_limited(true)
		return CAPACITY_ERROR
	for coordinate in required:
		if not _add_tile(coordinate):
			_publish_tiles()
			return runtime_error
	_publish_tiles()
	pending.append(Vector4(world_position.x, world_position.y, radius, strength))
	return ""


func tile_at(position: Vector2) -> Vector2i:
	return Vector2i(((position - GRID_ORIGIN) / PATCH_SIZE).floor())


func clear() -> void:
	pending.clear()
	accumulator = 0.0
	_dispatch(Vector4.ZERO, true)
	_dispatch(Vector4.ZERO, true)
	tiles.clear()
	slots.clear()
	layer_count = 0
	steps = 0
	runtime_error = ""
	_set_capacity_limited(false)
	context.device.buffer_update(activity.rid, 0, blank_activity.size(), blank_activity)
	_publish_tiles()


func capture_state() -> Dictionary:
	if not runtime_error.is_empty():
		return {"error": runtime_error}
	var activity_data := context.device.buffer_get_data(activity.rid)
	if activity_data.size() != MAX_TILES * 8:
		return {"error": "Could not read the initial ripple activity."}
	var data := {"tiles": [], "steps": steps, "accumulator": accumulator, "quiet_height": quiet_height, "pending": [],
		"activity": Marshalls.raw_to_base64(activity_data)}
	for coordinate: Vector2i in tiles:
		var layer: int = tiles[coordinate]
		var bytes := context.device.texture_get_data(textures[current].rid, layer)
		if bytes.size() != blank.size():
			return {"error": "Could not read the initial ripple field."}
		data.tiles.append({"position": [coordinate.x, coordinate.y], "layer": layer,
			"data": Marshalls.raw_to_base64(bytes.compress(FileAccess.COMPRESSION_DEFLATE))})
	for event in pending:
		data.pending.append([event.x, event.y, event.z, event.w])
	return data


static func validate_state(data: Variant) -> String:
	if not data is Dictionary or not data.get("tiles") is Array or data.tiles.size() > MAX_TILES:
		return "Invalid initial ripple tiles."
	if not _number(data.get("steps"), 0, 1000000000) or float(data.steps) != floorf(float(data.steps)) or not _number(data.get("accumulator"), 0, STEP * MAX_STEPS):
		return "Invalid initial ripple clock."
	if not data.get("activity") is String or Marshalls.base64_to_raw(data.activity).size() != MAX_TILES * 8:
		return "Invalid initial ripple activity."
	if not _number(data.get("quiet_height", LEGACY_QUIET_HEIGHT), LEGACY_QUIET_HEIGHT, QUIET_HEIGHT):
		return "Invalid initial ripple retirement threshold."
	var layers := {}
	var coordinates := {}
	for tile in data.tiles:
		if not tile is Dictionary or not _number(tile.get("layer"), 0, MAX_TILES - 1) or float(tile.layer) != floorf(float(tile.layer)) or layers.has(int(tile.layer)):
			return "Invalid initial ripple layer."
		if not tile.get("position") is Array or tile.position.size() != 2:
			return "Invalid initial ripple coordinate."
		for value in tile.position:
			if not _number(value, -1000000, 1000000) or float(value) != floorf(float(value)):
				return "Invalid initial ripple coordinate."
		var coordinate := Vector2i(tile.position[0], tile.position[1])
		if coordinates.has(coordinate) or not tile.get("data") is String:
			return "Invalid or duplicate initial ripple tile."
		var compressed := Marshalls.base64_to_raw(tile.data)
		if compressed.is_empty() or compressed.decompress(RESOLUTION * RESOLUTION * 8, FileAccess.COMPRESSION_DEFLATE).size() != RESOLUTION * RESOLUTION * 8:
			return "Invalid initial ripple field."
		layers[int(tile.layer)] = true
		coordinates[coordinate] = true
	if not data.get("pending") is Array:
		return "Invalid pending ripple impacts."
	for event in data.pending:
		if not event is Array or event.size() != 4:
			return "Invalid pending ripple impact."
		for axis in 4:
			var limits: Array = [[-1000000, 1000000], [-1000000, 1000000], [0.25, 3.0], [0.05, 2.0]][axis]
			if not _number(event[axis], limits[0], limits[1]):
				return "Invalid pending ripple impact."
	return ""


static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= minimum and value <= maximum


func restore_state(data: Dictionary) -> String:
	var error := validate_state(data)
	if not error.is_empty():
		return error
	clear()
	quiet_height = float(data.get("quiet_height", LEGACY_QUIET_HEIGHT))
	for tile in data.tiles:
		var coordinate := Vector2i(tile.position[0], tile.position[1])
		var layer := int(tile.layer)
		var bytes := Marshalls.base64_to_raw(tile.data).decompress(RESOLUTION * RESOLUTION * 8, FileAccess.COMPRESSION_DEFLATE)
		for texture in textures:
			var result := context.device.texture_update(texture.rid, layer, bytes)
			if result != OK:
				return "Cannot restore ripple tile: " + error_string(result)
		tiles[coordinate] = layer
		slots[layer] = coordinate
		layer_count = maxi(layer_count, layer + 1)
	steps = int(data.steps)
	accumulator = float(data.accumulator)
	var activity_data := Marshalls.base64_to_raw(data.activity)
	var activity_error := context.device.buffer_update(activity.rid, 0, activity_data.size(), activity_data)
	if activity_error != OK:
		return "Cannot restore ripple activity: " + error_string(activity_error)
	for event in data.pending:
		pending.append(Vector4(event[0], event[1], event[2], event[3]))
	_publish_tiles()
	return ""


func _process(delta: float) -> void:
	if paused or context == null or not runtime_error.is_empty():
		return
	accumulator = minf(accumulator + delta, STEP * MAX_STEPS)
	while accumulator >= STEP:
		step()
		accumulator -= STEP


func step() -> void:
	if not runtime_error.is_empty():
		return
	_dispatch(pending.pop_front() if not pending.is_empty() else Vector4.ZERO, false)
	steps += 1
	if steps % ACTIVITY_INTERVAL == 0 and layer_count > 0:
		_expand_and_retire()


func _add_tile(coordinate: Vector2i) -> bool:
	if tiles.has(coordinate):
		return true
	var layer := 0
	while slots.has(layer) and layer < MAX_TILES:
		layer += 1
	for texture in textures:
		var error := context.device.texture_update(texture.rid, layer, blank)
		if error != OK:
			runtime_error = "Could not initialize a ripple tile: " + error_string(error)
			failed.emit(runtime_error)
			return false
	tiles[coordinate] = layer
	slots[layer] = coordinate
	layer_count = maxi(layer_count, layer + 1)
	return true


func _set_capacity_limited(value: bool) -> void:
	if capacity_limited != value:
		capacity_limited = value
		capacity_changed.emit(value)


func _publish_tiles() -> void:
	var metadata := PackedByteArray()
	metadata.resize(MAX_TILES * 32)
	var table := PackedByteArray()
	table.resize(LOOKUP_SIZE * LOOKUP_SIZE * 16)
	for coordinate: Vector2i in tiles:
		var layer: int = tiles[coordinate]
		var offset := layer * 32
		var neighbors := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
		for i in neighbors.size():
			metadata.encode_s32(offset + i * 4, tiles.get(coordinate + neighbors[i], -1))
		metadata.encode_float(offset + 16, coordinate.x)
		metadata.encode_float(offset + 20, coordinate.y)
		metadata.encode_float(offset + 24, 1.0)
		var bucket := ((coordinate.x * 18397) ^ (coordinate.y * 20483)) & (LOOKUP_SIZE * LOOKUP_SIZE - 1)
		while table.decode_float(bucket * 16 + 8) != 0.0:
			bucket = (bucket + 1) % (LOOKUP_SIZE * LOOKUP_SIZE)
		table.encode_float(bucket * 16, coordinate.x)
		table.encode_float(bucket * 16 + 4, coordinate.y)
		table.encode_float(bucket * 16 + 8, layer + 1)
	context.device.buffer_update(topology.rid, 0, metadata.size(), metadata)
	var image := Image.create_from_data(LOOKUP_SIZE, LOOKUP_SIZE, false, Image.FORMAT_RGBAF, table)
	if lookup == null:
		lookup = ImageTexture.create_from_image(image)
	else:
		lookup.update(image)


func _expand_and_retire() -> void:
	var data := context.device.buffer_get_data(activity.rid)
	context.device.buffer_update(activity.rid, 0, blank_activity.size(), blank_activity)
	var needed: Dictionary = {}
	var quiet: Array[Vector2i] = []
	for coordinate: Vector2i in tiles:
		var layer: int = tiles[coordinate]
		if data.decode_float(layer * 8) < quiet_height:
			quiet.append(coordinate)
		var edges := data.decode_u32(layer * 8 + 4)
		var directions: Array[Vector2i] = []
		if edges & 1:
			directions.append(Vector2i.LEFT)
		if edges & 2:
			directions.append(Vector2i.RIGHT)
		if edges & 4:
			directions.append(Vector2i.UP)
		if edges & 8:
			directions.append(Vector2i.DOWN)
		for direction in directions:
			needed[coordinate + direction] = true
		for a in directions:
			for b in directions:
				if a.x != 0 and b.y != 0:
					needed[coordinate + a + b] = true
	# Pending impacts may not have reached the GPU yet.
	for event in pending:
		var extent := Vector2.ONE * (event.z * 3.0 + 2.0)
		var first := tile_at(Vector2(event.x, event.y) - extent)
		var last := tile_at(Vector2(event.x, event.y) + extent)
		for z in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				needed[Vector2i(x, z)] = true
	var changed := false
	for coordinate in quiet:
		if not needed.has(coordinate):
			slots.erase(tiles[coordinate])
			tiles.erase(coordinate)
			changed = true
	for coordinate: Vector2i in needed:
		if not tiles.has(coordinate):
			if tiles.size() >= MAX_TILES:
				break
			if not _add_tile(coordinate):
				_publish_tiles()
				return
			changed = true
	while layer_count > 0 and not slots.has(layer_count - 1):
		layer_count -= 1
	if changed:
		_publish_tiles()
	_set_capacity_limited(tiles.size() >= MAX_TILES)


func _dispatch(event: Vector4, clear_state: bool) -> void:
	if layer_count == 0:
		return
	var cell_size := PATCH_SIZE / RESOLUTION
	var factor := pow(WAVE_SPEED * STEP / cell_size, 2.0)
	var constants := RenderingContext.create_push_constant([
		factor, damping, event.x, event.y, event.z, event.w, float(clear_state), quiet_height,
		PATCH_SIZE, GRID_ORIGIN.x, GRID_ORIGIN.y, 0.0
	])
	var list := context.compute_list_begin()
	context.device.compute_list_bind_compute_pipeline(list, pipeline)
	context.device.compute_list_bind_uniform_set(list, sets[current], 0)
	context.device.compute_list_set_push_constant(list, constants, constants.size())
	context.device.compute_list_dispatch(list, RESOLUTION / 8, RESOLUTION / 8, layer_count)
	context.compute_list_end()
	current = 1 - current
	output.texture_rd_rid = textures[current].rid


func _exit_tree() -> void:
	output.texture_rd_rid = RID()
	if context != null:
		context.free()
		context = null
