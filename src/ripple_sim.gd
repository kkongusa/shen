extends Node

const RESOLUTION := 256
const PATCH_SIZE := 32.0
const STEP := 1.0 / 60.0
const WAVE_SPEED := 3.0
const MAX_STEPS := 4

var context: RenderingContext
var textures: Array[RenderingContext.Descriptor] = []
var sets: Array[RID] = []
var pipeline: Callable
var output := Texture2DRD.new()
var current := 0
var accumulator := 0.0
var pending: Array[Vector4] = []
var origin := Vector2(-PATCH_SIZE / 2.0, -PATCH_SIZE / 2.0)
var damping := 0.995
var paused := false
var initialization_error := ""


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
	format.format = RenderingDevice.DATA_FORMAT_R32G32_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var blank := PackedByteArray()
	blank.resize(RESOLUTION * RESOLUTION * 8)
	for i in 2:
		var rid := device.texture_create(format, RDTextureView.new(), [blank])
		if not rid.is_valid():
			initialization_error = "Could not create a ripple simulation texture."
			set_process(false)
			return
		textures.append(RenderingContext.Descriptor.new(context.deletion_queue.push(rid), RenderingDevice.UNIFORM_TYPE_IMAGE))
	sets.append(context.create_descriptor_set([textures[0], textures[1]], shader))
	sets.append(context.create_descriptor_set([textures[1], textures[0]], shader))
	if not sets[0].is_valid() or not sets[1].is_valid():
		initialization_error = "Could not bind the ripple simulation textures."
		set_process(false)
		return
	pipeline = context.create_pipeline([RESOLUTION / 8, RESOLUTION / 8, 1], [sets[0]], shader)
	output.texture_rd_rid = textures[0].rid


func impact(world_position: Vector2, strength: float, radius: float) -> void:
	var uv := (world_position - origin) / PATCH_SIZE
	if uv.x <= 0.0 or uv.x >= 1.0 or uv.y <= 0.0 or uv.y >= 1.0:
		push_warning("Impact is outside the ripple patch.")
		return
	pending.append(Vector4(uv.x, uv.y, radius / PATCH_SIZE, strength))


func clear() -> void:
	pending.clear()
	accumulator = 0.0
	_dispatch(Vector4.ZERO, true)
	_dispatch(Vector4.ZERO, true)


func _process(delta: float) -> void:
	if paused or context == null:
		return
	accumulator = minf(accumulator + delta, STEP * MAX_STEPS)
	while accumulator >= STEP:
		step()
		accumulator -= STEP


func step() -> void:
	_dispatch(pending.pop_front() if not pending.is_empty() else Vector4.ZERO, false)


func _dispatch(event: Vector4, clear_state: bool) -> void:
	var cell_size := PATCH_SIZE / RESOLUTION
	var factor := pow(WAVE_SPEED * STEP / cell_size, 2.0)
	var constants := RenderingContext.create_push_constant([
		factor, damping, event.x, event.y, event.z, event.w, float(clear_state), 0.05
	])
	var list := context.compute_list_begin()
	pipeline.call(context, list, constants, [sets[current]])
	context.compute_list_end()
	current = 1 - current
	output.texture_rd_rid = textures[current].rid


func _exit_tree() -> void:
	output.texture_rd_rid = RID()
	if context != null:
		context.free()
		context = null
