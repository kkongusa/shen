extends Node3D

# Editing guide for the swarm's word area: an outline with a preview of the
# lettering. It hides whenever the scene is being shown or captured.

const Lettering = preload("res://swarm_font.gd")

var shown := false
# Title number, the title count for the closing message, or -1 for none.
var preview := 0
var app: Node
var swarm: Node3D
var outline: MeshInstance3D
var letters: MultiMeshInstance3D
var drawn: Array = []


func _ready() -> void:
	app = get_parent()
	swarm = app.get_node("Swarm")
	outline = MeshInstance3D.new()
	outline.mesh = ImmediateMesh.new()
	outline.material_override = _material(Color(1.0, 0.8, 0.25))
	outline.material_override.no_depth_test = true
	add_child(outline)
	letters = MultiMeshInstance3D.new()
	letters.multimesh = MultiMesh.new()
	letters.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	var dot := SphereMesh.new()
	dot.radius = 0.5
	dot.height = 1.0
	dot.radial_segments = 8
	dot.rings = 4
	letters.multimesh.mesh = dot
	letters.material_override = _material(Color(0.55, 0.85, 1.0, 0.6))
	add_child(letters)
	hide()
	swarm.changed.connect(sync)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.disable_fog = true
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func box_size() -> Vector2:
	return Vector2(swarm.state.width, swarm.state.height)


func bounds() -> AABB:
	var size := box_size()
	return AABB(Vector3(-size.x * 0.5, -size.y * 0.5, -0.05), Vector3(size.x, size.y, 0.1))


# Point where a ray crosses the box face, or null.
func hit(origin: Vector3, direction: Vector3) -> Variant:
	var point: Variant = Plane(global_basis.z.normalized(), global_position).intersects_ray(origin, direction)
	if point == null:
		return null
	var local := to_local(point)
	var half := box_size() * 0.5
	return point if absf(local.x) <= half.x and absf(local.y) <= half.y else null


func texts() -> Array:
	var result: Array = swarm.state.words.duplicate()
	var closing: String = swarm.state.show.get("finale", "")
	if not closing.is_empty():
		result.append(closing)
	return result


func _blocked() -> bool:
	var recorder: Node = app.get_node("Recorder")
	return swarm.show_controller.active or swarm.replaying or app.ensemble_preview_active \
		or app.get_node("TakeCapture").active or app.get_node("OfflineExport").active \
		or app.get_node("Hail").replaying or recorder.state != recorder.State.IDLE


func sync() -> void:
	visible = shown and not _blocked()
	if not visible:
		return
	var state: Dictionary = swarm.state
	position = Vector3(state.center[0], state.center[1], state.center[2])
	rotation_degrees = Vector3(state.rotation[0], state.rotation[1], state.rotation[2])
	var available := texts()
	var text: String = available[preview] if preview >= 0 and preview < available.size() else ""
	var key := [text, box_size()]
	if key != drawn:
		drawn = key
		_draw(text)


func _draw(text: String) -> void:
	var half := box_size() * 0.5
	var mesh: ImmediateMesh = outline.mesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var corners := [Vector3(-half.x, -half.y, 0), Vector3(half.x, -half.y, 0), Vector3(half.x, half.y, 0), Vector3(-half.x, half.y, 0)]
	for index in 4:
		mesh.surface_add_vertex(corners[index])
		mesh.surface_add_vertex(corners[(index + 1) % 4])
	mesh.surface_end()
	var lines := Lettering.lines(text)
	var cells := Lettering.block(lines)
	letters.multimesh.instance_count = cells.size()
	if cells.is_empty():
		return
	var cell := Lettering.cell_size(lines, half.x * 2.0, half.y * 2.0)
	var extent := Lettering.extent(lines)
	for index in cells.size():
		var pixel := cells[index] + Vector2(0.5, 0.5)
		var point := Vector3(pixel.x - extent.x * 0.5, extent.y * 0.5 - pixel.y, 0.0) * cell
		letters.multimesh.set_instance_transform(index, Transform3D(Basis.from_scale(Vector3.ONE * cell * 0.6), point))


func _process(_delta: float) -> void:
	sync()
	# Rebuild the swarm once an edit ends rather than on every mouse movement.
	if swarm.box_editing and (app.transform_tool == null or app.transform_tool.gesture.is_empty()):
		swarm.box_editing = false
		swarm.render_frame()
