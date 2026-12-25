extends "res://impact_receiver.gd"

const Action = preload("res://piano_action.gd")
const Samples = preload("res://piano_samples.gd")
const Mallet = preload("res://xylophone.gd")
const FIRST_NOTE := 21
const LAST_NOTE := 108
const NOTE_COUNT := 88
const SHARPS := [1, 3, 6, 8, 10]
const KEY_SPACING := 0.234
const KEY_Y := 7.1
const KEY_Z := 2.1
const DIMENSIONS := Vector3(15.2, 13.1, 6.5)
const ACTION_TIMEOUT := 2.0

var actions: Array[Node3D] = []
var pending: Array[Array] = []
var samples := Samples.new()
var manual_note := 60
var note_labels_visible := false
var note_labels: Array[Label3D] = []


func set_enabled(value: bool) -> String:
	if value == enabled:
		return ""
	if not value and emergence != null:
		emergence.cancel("Instrument disabled.")
	if not value:
		cancel_pending_impacts()
	if value and actions.is_empty():
		var error := samples.load_library()
		if not error.is_empty():
			return error
		_build()
		place_ahead()
	enabled = value
	visible = value
	refresh_hail_collisions()
	refresh_pause()
	return ""


func _box(parent: Node3D, size: Vector3, location: Vector3, material: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.material_override = material
	mesh.position = location
	parent.add_child(mesh)
	return mesh


func _side_panel(x: float, material: Material) -> void:
	var outline := PackedVector2Array([
		Vector2(-3.25, 0.35), Vector2(3.25, 0.35),
		Vector2(3.25, 6.85), Vector2(1.65, 6.85),
		Vector2(1.35, 7.15), Vector2(1.0, 7.8),
		Vector2(1.0, 13.1), Vector2(-3.25, 13.1),
	])
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	builder.set_smooth_group(-1)
	var triangles := Geometry2D.triangulate_polygon(outline)
	for index in range(0, triangles.size(), 3):
		for corner in [2, 1, 0]:
			var point := outline[triangles[index + corner]]
			builder.add_vertex(Vector3(-0.15, point.y, point.x))
		for corner in [0, 1, 2]:
			var point := outline[triangles[index + corner]]
			builder.add_vertex(Vector3(0.15, point.y, point.x))
	for index in outline.size():
		var a := outline[index]
		var b := outline[(index + 1) % outline.size()]
		var vertices := [
			Vector3(0.15, b.y, b.x), Vector3(0.15, a.y, a.x), Vector3(-0.15, a.y, a.x),
			Vector3(-0.15, b.y, b.x), Vector3(0.15, b.y, b.x), Vector3(-0.15, a.y, a.x),
		]
		for vertex in vertices:
			builder.add_vertex(vertex)
	builder.generate_normals()
	var panel := MeshInstance3D.new()
	panel.name = "CabinetLeftSide" if x < 0 else "CabinetRightSide"
	panel.mesh = builder.commit()
	panel.material_override = material
	panel.position.x = x
	add_child(panel)


func _build() -> void:
	build_audio("ShenPiano")
	var cabinet := StandardMaterial3D.new()
	cabinet.albedo_color = Color(0.018, 0.019, 0.023)
	cabinet.roughness = 0.2
	cabinet.metallic = 0.18
	var ivory := StandardMaterial3D.new()
	ivory.albedo_color = Color(0.93, 0.91, 0.85)
	ivory.roughness = 0.28
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.025, 0.025, 0.03)
	black.roughness = 0.3
	var felt := StandardMaterial3D.new()
	felt.albedo_color = Color(0.75, 0.71, 0.61)
	felt.roughness = 0.8
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.56, 0.38, 0.12)
	gold.metallic = 0.8
	gold.roughness = 0.3
	_box(self, Vector3(15.2, 0.35, 2.95), Vector3(0, 0.175, -1.775), cabinet)
	_box(self, Vector3(15.2, 0.3, 4.25), Vector3(0, 12.95, -1.125), cabinet)
	_side_panel(-7.45, cabinet)
	_side_panel(7.45, cabinet)
	_box(self, Vector3(14.6, 12.4, 0.3), Vector3(0, 6.55, -3.1), cabinet)
	var lower_panel := _box(self, Vector3(14.6, 6.35, 0.3), Vector3(0, 3.525, -0.45), cabinet)
	lower_panel.name = "CabinetLowerPanel"
	var keybed := _box(self, Vector3(14.6, 0.75, 3.4), Vector3(0, KEY_Y - 0.05 - 0.375, 1.4), cabinet)
	keybed.name = "KeyboardKeybed"
	_box(self, Vector3(14.2, 0.18, 0.15), Vector3(0, 12.0, 0.75), gold)
	for index in 3:
		var pedal := _box(self, Vector3(0.18, 0.08, 1.4), Vector3((index - 1) * 0.38, 0.4, 0.3), gold)
		pedal.name = "Pedal%d" % index
	var white_index := 0
	for index in NOTE_COUNT:
		var note := FIRST_NOTE + index
		var sharp := note % 12 in SHARPS
		var action := Action.new()
		action.sharp = sharp
		action.position = Vector3((white_index - (0.5 if sharp else 0.0) - 25.5) * KEY_SPACING,
			KEY_Y + (0.12 if sharp else 0.0), KEY_Z)
		if not sharp:
			white_index += 1
		add_child(action)
		action.key.set_meta("hail_receiver", self)
		action.key.set_meta("bar_index", index)
		_box(action.key, Vector3(0.13 if sharp else 0.20, 0.10, 1.3 if sharp else 2.0), Vector3.ZERO, black if sharp else ivory)
		_box(action.hammer, Vector3(0.08, 1.0, 0.08), Vector3(0, 0.5, 0), cabinet)
		_box(action.hammer, Vector3(0.08, 0.15, 0.18), Vector3(0, 1.0, 0), felt)
		_box(self, Vector3(0.025, 3.7, 0.025), Vector3(action.position.x, 10.1, 1.08), gold)
		var label := Label3D.new()
		label.text = Mallet.note_name(note)
		label.font_size = 30
		label.pixel_size = 0.003
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.visible = note_labels_visible
		label.position = Vector3(0, 0.15, 0.5 if sharp else 0.85)
		action.key.add_child(label)
		note_labels.append(label)
		actions.append(action)
		pending.append([])
		action.string_struck.connect(_string_struck.bind(index))


func set_note_labels_visible(value: bool) -> void:
	note_labels_visible = value
	for label in note_labels:
		label.visible = value


func refresh_hail_collisions() -> void:
	var collidable: bool = enabled and (emergence == null or emergence.accepts_hail())
	for action in actions:
		action.key.collision_layer = HailSystem.RECEIVER_LAYER if collidable else 0


func refresh_pause() -> void:
	super.refresh_pause()
	for action in actions:
		action.set_frozen(not enabled or paused or hail_system.replaying)


func launch_points() -> Dictionary:
	var points := {}
	for index in actions.size():
		var action: Node3D = actions[index]
		points[FIRST_NOTE + index] = action.to_global(Vector3(0, 0.05 + HailSystem.RADIUS - 0.01, 0.3 if action.sharp else 0.8))
	return points


func hail_placement(clearance: float) -> Vector3:
	return to_global(Vector3(0, KEY_Y + 0.12 + 0.05 + HailSystem.RADIUS - 0.01 + clearance, KEY_Z + 0.4))


func drop(indices: Array[int]) -> String:
	if not enabled:
		return "Enable the piano before dropping hail."
	if emergence != null and not emergence.is_playable():
		return "Finish raising the instrument before dropping hail."
	if indices.is_empty():
		return "Choose at least one key."
	var points := launch_points()
	var locations: Array[Vector3] = []
	for index in indices:
		if index < 0 or index >= NOTE_COUNT:
			return "Invalid piano key."
		locations.append(points[FIRST_NOTE + index] + Vector3.UP * drop_height)
	return hail_system.drop(locations)


func focus_camera(index: int = -1, source_cloud: Node3D = null) -> void:
	var bounds := AABB(Vector3(-7.6, 0, -3.25), DIMENSIONS)
	if index >= 0 and index < actions.size():
		bounds = AABB(Vector3(actions[index].position.x - 1.5, KEY_Y - 0.4, -0.5), Vector3(3.0, 3.5, 4.0))
	if is_instance_valid(source_cloud):
		var volume: MeshInstance3D = source_cloud.get_node("Volume")
		bounds = bounds.merge(global_transform.affine_inverse() * volume.global_transform * volume.mesh.get_aabb())
	else:
		bounds.size.y += drop_height
	var viewport_size := camera.get_viewport().get_visible_rect().size
	var aspect := viewport_size.x / viewport_size.y
	var half_fov := deg_to_rad(camera.fov) * 0.5
	var other_fov := atan(tan(half_fov) / aspect if camera.keep_aspect == Camera3D.KEEP_WIDTH else tan(half_fov) * aspect)
	var distance := bounds.size.length() * 0.55 / sin(minf(half_fov, other_fov))
	var target := to_global(bounds.get_center())
	camera.global_position = target + global_basis * Vector3(0, 0.15, 1).normalized() * distance
	camera.look_at(target, Vector3.UP)


func receive_hail(body: Node, stone: RigidBody3D, speed: float, velocity: int) -> int:
	var index: int = body.get_meta("bar_index")
	var emitter := HailSystem.owner_of(stone)
	pending[index].append({"emitter": weakref(emitter) if is_instance_valid(emitter) else null,
		"launch": stone.get_meta("launch_id"), "speed": speed, "velocity": velocity,
		"midi": stone.has_meta("midi_velocity"), "age": 0.0})
	stone.set_meta("deferred_impact", true)
	actions[index].arm()
	return FIRST_NOTE + index


func _string_struck(_hammer_speed: float, index: int) -> void:
	if pending[index].is_empty():
		return
	var event: Dictionary = pending[index].pop_front()
	if not pending[index].is_empty():
		actions[index].arm()
	var emitter: Node = event.emitter.get_ref() if event.emitter != null else null
	if event.emitter != null and not is_instance_valid(emitter):
		return
	var velocity: int = 127 if is_instance_valid(emitter) and emitter.ignore_velocity else event.velocity
	var sample: Dictionary = samples.select(FIRST_NOTE + index, velocity)
	if sample.is_empty():
		get_parent().status.text = "Piano sample is missing for MIDI %d." % (FIRST_NOTE + index)
		deferred_impact_resolved.emit(emitter, event.launch, FIRST_NOTE + index, event.velocity, false)
		return
	if not play_impact_event(sample, actions[index].hammer.global_position, emitter, event.midi, event.speed, event.velocity):
		deferred_impact_resolved.emit(emitter, event.launch, FIRST_NOTE + index, event.velocity, false)
		return
	deferred_impact_resolved.emit(emitter, event.launch, FIRST_NOTE + index, event.velocity, true)
	impact_played.emit(FIRST_NOTE + index, event.speed)


func _physics_process(delta: float) -> void:
	if not enabled or paused or hail_system.replaying:
		return
	for index in pending.size():
		for event in pending[index].duplicate():
			var emitter: Node = event.emitter.get_ref() if event.emitter != null else null
			if is_instance_valid(emitter) and emitter.paused:
				continue
			event.age += delta
			if event.age >= ACTION_TIMEOUT:
				pending[index].erase(event)
				deferred_impact_resolved.emit(emitter, event.launch, FIRST_NOTE + index, event.velocity, false)
				var error := "Piano hammer did not strike MIDI %d within %.1f seconds." % [FIRST_NOTE + index, ACTION_TIMEOUT]
				push_error(error)
				get_parent().status.text = error
		if pending[index].is_empty():
			actions[index].disarm()


func clear_emitter(emitter: Node) -> void:
	super.clear_emitter(emitter)
	for index in pending.size():
		for event in pending[index].duplicate():
			if event.emitter != null and event.emitter.get_ref() == emitter:
				pending[index].erase(event)
		if pending[index].is_empty():
			actions[index].disarm()


func cancel_pending_impacts() -> void:
	for index in pending.size():
		for event in pending[index]:
			var emitter: Node = event.emitter.get_ref() if event.emitter != null else null
			deferred_impact_resolved.emit(emitter, event.launch, FIRST_NOTE + index, event.velocity, false)
		pending[index].clear()
		actions[index].disarm()
