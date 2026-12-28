extends Node3D

signal changed

const Catalog = preload("res://island_asset_catalog.gd")
const Bonfire = preload("res://bonfire.gd")
const Targets = preload("res://transform_targets.gd")
const GENERATED_LIMITS := {"house": 30, "palm": 500, "foliage": 800, "rock": 160}
const MAX_CREATED := 256
const MAX_GENERATED := 1490
const EMPTY := {"objects": [], "removed": []}

var objects: Array[Node3D] = []
var states: Dictionary = {}
var removed: Array[String] = []
var seen := {}


func _ready() -> void:
	get_parent().get_node("Island/Population").visibility_changed.connect(_refresh_visibility)


func _guard() -> String:
	var error := Targets.new(get_parent()).global_error()
	if error.is_empty() and get_parent().get_node("AutoFlight").active:
		error = "Stop automatic camera flight before editing scenery."
	return error


func get_object(id: String) -> Node3D:
	for object in objects:
		if object.get_meta("scenery_id") == id:
			return object
	return null


func begin_population() -> void:
	seen.clear()


func adopt_generated(instance: Node3D, kind: String, index: int, asset_id: String) -> void:
	var id := "population-%s-%d" % [kind, index]
	seen[id] = true
	if id in removed or (states.has(id) and states[id].edited):
		instance.free()
		return
	var object := get_object(id)
	if object != null and states[id].asset_id == asset_id:
		object.global_transform = instance.global_transform
		instance.free()
	else:
		if object != null:
			_remove(object)
		object = instance
		object.reparent(self, true)
		object.set_meta("scenery_id", id)
		objects.append(object)
	states[id] = {
		"id": id, "asset_id": asset_id,
		"label": "%s %d" % [Catalog.display_name(asset_id), index + 1],
		"placement": "land", "generated": true, "edited": false, "height_offset": 0.0,
	}


func end_population() -> void:
	for object in objects.duplicate():
		var data: Dictionary = states[object.get_meta("scenery_id")]
		if data.generated and not data.edited and not seen.has(data.id):
			_remove(object)
	_refresh_visibility()
	changed.emit()


func _refresh_visibility() -> void:
	var population: Node3D = get_parent().get_node("Island/Population")
	for object in objects:
		var data: Dictionary = states[object.get_meta("scenery_id")]
		object.visible = not data.generated or population.visible


func _remove(object: Node3D) -> void:
	states.erase(object.get_meta("scenery_id"))
	objects.erase(object)
	object.free()


static func _generated_id(id: String) -> bool:
	var parts := id.split("-")
	return parts.size() == 3 and parts[0] == "population" and GENERATED_LIMITS.has(parts[1]) \
		and parts[2].length() <= 3 and parts[2].is_valid_int() and str(int(parts[2])) == parts[2] \
		and int(parts[2]) >= 0 and int(parts[2]) < GENERATED_LIMITS[parts[1]]


static func _array(value: Variant, low: float, high: float) -> bool:
	if not value is Array or value.size() != 3:
		return false
	for number in value:
		if not (number is int or number is float) or not is_finite(float(number)) or number < low or number > high:
			return false
	return true


static func validate(data: Variant) -> String:
	if not data is Dictionary or not data.get("objects") is Array or not data.get("removed") is Array \
			or data.objects.size() > MAX_GENERATED + MAX_CREATED or data.removed.size() > MAX_GENERATED:
		return "Invalid scenery object collection."
	var ids := {}
	var created := 0
	for item in data.objects:
		if not item is Dictionary or not item.get("id") is String or item.id.is_empty() \
				or item.id.length() > 64 or ids.has(item.id):
			return "Invalid or duplicate scenery object identity."
		ids[item.id] = true
		if not item.get("generated") is bool or not item.get("edited") is bool or not item.edited:
			return "Invalid scenery edit state."
		if item.generated != _generated_id(item.id) or (not item.generated and item.id.begins_with("population-")):
			return "Invalid generated scenery identity."
		if not item.generated:
			created += 1
		if not item.get("label") is String or item.label.strip_edges().is_empty() or item.label.length() > 64 \
				or "\n" in item.label or "\r" in item.label:
			return "Use a scenery name of 1-64 characters on one line."
		if item.get("placement") not in ["land", "water"]:
			return "Invalid scenery placement surface."
		var asset := _asset(item.get("asset_id"))
		if asset.is_empty() or (item.generated and not item.id.begins_with("population-%s-" % asset.kind)):
			return "Invalid scenery model."
		if not _array(item.get("position"), -1000000.0, 1000000.0) \
				or not _array(item.get("rotation"), -TAU, TAU) or not _array(item.get("scale"), 0.01, 20.0):
			return "Invalid scenery position, rotation or scale."
		var offset: Variant = item.get("height_offset")
		if not (offset is int or offset is float) or not is_finite(float(offset)) or absf(float(offset)) > 1000.0:
			return "Scenery height offset must be between -1000 and 1000 metres."
	if created > MAX_CREATED:
		return "Choose at most %d additional scenery objects." % MAX_CREATED
	for id in data.removed:
		if not id is String or not _generated_id(id) or ids.has(id):
			return "Invalid or duplicate removed scenery identity."
		ids[id] = true
	return ""


static func _asset(asset_id: Variant) -> Dictionary:
	if not asset_id is String:
		return {}
	for item in Catalog.DATA.data.assets:
		if item.id == asset_id and item.kind in GENERATED_LIMITS:
			return item
	return {}


func object_snapshot(id: String) -> Dictionary:
	var object := get_object(id)
	if object == null:
		return {}
	var data: Dictionary = states[id].duplicate(true)
	var angles := object.global_basis.orthonormalized().get_euler()
	data.position = _values(object.global_position)
	data.rotation = _values(angles)
	data.scale = _values(object.global_basis.get_scale())
	return data


static func _values(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


static func _vector(value: Array) -> Vector3:
	return Vector3(value[0], value[1], value[2])


func settings_snapshot() -> Dictionary:
	var saved: Array = []
	for object in objects:
		var id: String = object.get_meta("scenery_id")
		if states[id].edited:
			saved.append(object_snapshot(id))
	return {"objects": saved, "removed": removed.duplicate()}


func apply_settings(data: Dictionary) -> String:
	var error := validate(data)
	if not error.is_empty():
		return error
	var models := {}
	for item in data.objects:
		models[item.asset_id] = Catalog.scene_for(Catalog.entry(item.asset_id))
		if models[item.asset_id] == null:
			return "Cannot load scenery model: " + item.asset_id
	for object in objects.duplicate():
		_remove(object)
	removed.assign(data.removed)
	for item in data.objects:
		var object: Node3D = models[item.asset_id].instantiate()
		add_child(object)
		object.set_meta("scenery_id", item.id)
		objects.append(object)
		states[item.id] = _metadata(item)
		object.global_transform = Transform3D(Basis.from_euler(_vector(item.rotation)) * Basis.from_scale(_vector(item.scale)), _vector(item.position))
	_refresh_visibility()
	changed.emit()
	return ""


static func _metadata(data: Dictionary) -> Dictionary:
	var result := data.duplicate(true)
	for key in ["position", "rotation", "scale"]:
		result.erase(key)
	return result


func ray_hit(origin: Vector3, direction: Vector3, mode: String) -> Dictionary:
	if mode == "land":
		return Bonfire.ground_hit(get_parent(), origin, direction)
	return get_parent().get_node("Torches").ray_hit(origin, direction, mode)


func _placed_pose(pose: Transform3D, data: Dictionary) -> Dictionary:
	if not pose.origin.is_finite() or not pose.basis.is_finite() or absf(pose.basis.determinant()) < 0.000000000001 \
			or not _array(_values(pose.origin), -1000000.0, 1000000.0) \
			or not _array(_values(pose.basis.get_scale()), 0.01, 20.0):
		return {"error": "Use finite scenery coordinates and a model scale between 0.01 and 20."}
	var app := get_parent()
	var item := Catalog.entry(data.asset_id)
	if data.placement == "water":
		var hit: Dictionary = app.get_node("Torches")._location(pose.origin, "water")
		if hit.has("error"):
			return hit
		pose.origin = hit.position
	else:
		var island = app.get_node("Island")
		var local: Vector3 = island.to_local(pose.origin)
		var ground: Vector2 = island.ground_at(Vector2(local.x, local.z))
		if not island.is_visible_in_tree() or not is_finite(ground.x):
			return {"error": "Choose ground on the visible island."}
		var point: Vector3 = island.to_global(Vector3(local.x, ground.x, local.z))
		var sea: float = app.get_node("Ocean/Water").global_position.y
		var slope: float = {"house": 0.65, "palm": 0.9}.get(item.kind, 1.0)
		if point.y <= sea + 0.02 or ground.y > slope:
			return {"error": "Choose dry, reasonably level ground above the waterline."}
		if item.kind == "house":
			var footprint: Array = item.get("ground_footprint", item.footprint)
			var size := pose.basis.get_scale() / float(item.scale[0])
			var heading := Basis(Vector3.UP, pose.basis.orthonormalized().get_euler().y)
			var low := INF
			var high := -INF
			for x in [-1, 0, 1]:
				for z in [-1, 0, 1]:
					var corner := pose.origin + heading * Vector3(x * float(footprint[0]) * size.x, 0.0, z * float(footprint[1]) * size.z)
					var sample: Vector3 = island.to_local(corner)
					var height: float = island.ground_at(Vector2(sample.x, sample.z)).x
					if not is_finite(height):
						return {"error": "The hut footprint must fit entirely on the island."}
					height = island.to_global(Vector3(sample.x, height, sample.z)).y
					low = minf(low, height)
					high = maxf(high, height)
			if low <= sea + 0.02 or high - low > float(item.get("fit_span", 1.5)) * maxf(size.x, size.z):
				return {"error": "Choose flatter dry ground for the entire hut footprint, or place on water."}
			if item.has("ground_footprint"):
				point.y = low
			point.y -= minf(float(item.get("embed", 0.3)), maxf(0.0, point.y - sea - 0.05))
		pose.origin = point
	pose.origin.y += float(item.get("offset_y", 0.0)) + float(data.height_offset)
	if absf(pose.origin.y) > 1000000.0:
		return {"error": "Scenery height must stay within the world bounds."}
	return {"pose": pose}


func create_object(asset_id: String, location: Vector3, mode: String, copy_id: String = "") -> Dictionary:
	var error := _guard()
	if not error.is_empty():
		return {"error": error}
	var created := 0
	for state in states.values():
		if not state.generated:
			created += 1
	if created >= MAX_CREATED:
		return {"error": "Additional scenery limit reached (%d)." % MAX_CREATED}
	var item := _asset(asset_id)
	if item.is_empty() or mode not in ["land", "water"]:
		return {"error": "Choose a scenery model and a land or water surface."}
	var data := {
		"id": ResourceUID.id_to_text(ResourceUID.create_id()), "asset_id": asset_id,
		"label": Catalog.display_name(asset_id), "placement": mode,
		"generated": false, "edited": true, "height_offset": 0.0,
	}
	var pose := Transform3D(Basis.from_euler(Vector3(deg_to_rad(float(item.get("pitch_degrees", 0.0))), 0.0, 0.0)), location)
	pose.basis = pose.basis.scaled(Vector3.ONE * float(item.scale[0]))
	if not copy_id.is_empty():
		var original := get_object(copy_id)
		if original == null:
			return {"error": "The selected scenery object no longer exists."}
		data.asset_id = states[copy_id].asset_id
		data.label = states[copy_id].label + " copy"
		data.label = data.label.left(64)
		data.height_offset = states[copy_id].height_offset
		pose.basis = original.global_basis
	pose.origin = location
	var placed := _placed_pose(pose, data)
	if placed.has("error"):
		return placed
	var model := Catalog.scene_for(Catalog.entry(data.asset_id))
	if model == null:
		return {"error": "Cannot load scenery model: " + data.asset_id}
	var object: Node3D = model.instantiate()
	add_child(object)
	object.set_meta("scenery_id", data.id)
	object.global_transform = placed.pose
	states[data.id] = data
	objects.append(object)
	changed.emit()
	return {"object": object, "id": data.id}


func remove_object(id: String) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var object := get_object(id)
	if object == null:
		return "The selected scenery object no longer exists."
	if states[id].generated and id not in removed:
		removed.append(id)
	_remove(object)
	changed.emit()
	return ""


func place_at(id: String, location: Vector3, mode: String) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var object := get_object(id)
	if object == null or mode not in ["land", "water"]:
		return "Choose an existing scenery object and a land or water surface."
	var data: Dictionary = states[id].duplicate(true)
	data.placement = mode
	var pose := object.global_transform
	pose.origin = location
	var placed := _placed_pose(pose, data)
	if placed.has("error"):
		return placed.error
	data.edited = true
	states[id] = data
	object.global_transform = placed.pose
	changed.emit()
	return ""


func apply_pose(id: String, pose: Transform3D, restored: Dictionary = {}) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var object := get_object(id)
	if object == null:
		return "The selected scenery object no longer exists."
	var data: Dictionary = states[id].duplicate(true)
	if restored.is_empty():
		if absf(pose.origin.y - object.global_position.y) > 0.000001:
			return "Scenery is surface-anchored. Move horizontally; adjust Height offset in Scenery."
		var turn := pose.basis * object.global_basis.inverse()
		if not turn.orthonormalized().y.is_equal_approx(Vector3.UP):
			return "Surface-mounted scenery preserves its model tilt; only heading rotation is supported."
		var placed := _placed_pose(pose, data)
		if placed.has("error"):
			return placed.error
		pose = placed.pose
		data.edited = true
	else:
		data = restored.duplicate(true)
	object.global_transform = pose
	states[id] = data
	changed.emit()
	return ""


func set_parameter(id: String, key: String, value: Variant) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var object := get_object(id)
	if object == null:
		return "The selected scenery object no longer exists."
	var data: Dictionary = states[id].duplicate(true)
	var pose := object.global_transform
	if key == "label":
		if not value is String or value.strip_edges().is_empty() or value.length() > 64 or "\n" in value or "\r" in value:
			return "Use a scenery name of 1-64 characters on one line."
		if value == data.label:
			return ""
		data.label = value
	elif key in ["height_offset", "scale"]:
		if not (value is int or value is float) or not is_finite(float(value)) \
				or (key == "height_offset" and absf(float(value)) > 1000.0) \
				or (key == "scale" and (value < 0.01 or value > 20.0)):
			return "Use a height offset between -1000 and 1000 m, or a model scale between 0.01 and 20."
		if key == "height_offset":
			data.height_offset = value
		else:
			pose.basis = pose.basis.orthonormalized().scaled(Vector3.ONE * float(value))
		var placed := _placed_pose(pose, data)
		if placed.has("error"):
			return placed.error
		pose = placed.pose
	else:
		return "Unknown scenery parameter: " + key
	data.edited = true
	states[id] = data
	object.global_transform = pose
	changed.emit()
	return ""
