extends Node3D

signal changed

const Bonfire = preload("res://bonfire.gd")
const Torch = preload("res://torch_fire.gd")
const MAX_TORCHES := 16
const RANGES := {"pole_height": [0.5, 12.0], "burial": [0.1, 20.0]}
const EDITABLE := ["enabled", "position", "heading", "height", "brightness", "range", "flicker", "embers", "smoke", "wind", "color", "shadows", "sound", "volume", "pole_height", "burial"]

var objects: Array[Node3D] = []
var paused := false
var replaying := false


func _guard() -> String:
	var app := get_parent()
	if replaying or app.get_node("OfflineExport").active:
		return "Torch editing is unavailable during offline replay or rendering."
	if app.preview_paused:
		return "Resume the preview before editing torches."
	return ""


func get_torch(id: String) -> Node3D:
	for torch in objects:
		if torch.state.id == id:
			return torch
	return null


static func validate(data: Variant) -> String:
	if not data is Array or data.size() > MAX_TORCHES:
		return "Choose at most %d torches." % MAX_TORCHES
	var ids := {}
	var seeds := {}
	for item in data:
		var error := Bonfire.validate(item)
		if not error.is_empty():
			return "Torch: " + error
		if not item.get("id") is String or item.id.is_empty() or item.id.length() > 64 or ids.has(item.id):
			return "Invalid or duplicate torch identity."
		if not item.get("label") is String or item.label.strip_edges().is_empty() or item.label.length() > 64:
			return "Use a torch name of 1-64 characters."
		if item.get("placement") not in ["land", "water"]:
			return "Invalid torch placement mode."
		for key in RANGES:
			var value: Variant = item.get(key)
			if not (value is float or value is int) or not is_finite(float(value)) or value < RANGES[key][0] or value > RANGES[key][1]:
				return "Invalid torch " + key
		if seeds.has(int(item.seed)):
			return "Each torch needs a different variation seed."
		ids[item.id] = true
		seeds[int(item.seed)] = true
	return ""


func _new_seed() -> int:
	var occupied := {int(get_parent().get_node("Bonfire").state.seed): true}
	for torch in objects:
		occupied[int(torch.state.seed)] = true
	var seed := 104729
	while occupied.has(seed):
		seed = (seed + 104729) % 1000000
	return seed


func _location(location: Vector3, mode: String) -> Dictionary:
	if not location.is_finite():
		return {"error": "Choose finite torch coordinates."}
	if mode == "land":
		return Bonfire.ground_position(get_parent(), location)
	if mode != "water":
		return {"error": "Choose land or water placement."}
	var sea: float = get_parent().get_node("Ocean/Water").global_position.y
	var island = get_parent().get_node("Island")
	if island.is_visible_in_tree():
		var point: Vector3 = island.to_local(location)
		var ground: Vector2 = island.ground_at(Vector2(point.x, point.z))
		if is_finite(ground.x) and island.to_global(Vector3(point.x, ground.x, point.z)).y > sea:
			return {"error": "Choose water, or switch to land placement."}
	return {"position": Vector3(location.x, sea, location.z)}


func ray_hit(origin: Vector3, direction: Vector3, mode: String) -> Dictionary:
	if not origin.is_finite() or not direction.is_finite() or direction.length_squared() < 0.00000001:
		return {"error": "Choose a finite, nonzero placement ray."}
	if mode == "land":
		var hit := Bonfire.ground_hit(get_parent(), origin, direction)
		return hit if hit.has("error") else _location(hit.position, mode)
	if mode != "water":
		return {"error": "Choose land or water placement."}
	var sea: float = get_parent().get_node("Ocean/Water").global_position.y
	var hit: Variant = Plane(Vector3.UP, sea).intersects_ray(origin, direction.normalized())
	if hit == null or origin.distance_to(hit) > 1500.0:
		return {"error": "Aim at the water surface within 1.5 km."}
	return _location(hit, mode)


func create_torch(location: Vector3, mode: String, copy_id: String = "") -> Dictionary:
	var error := _guard()
	if not error.is_empty():
		return {"error": error}
	if objects.size() >= MAX_TORCHES:
		return {"error": "Torch limit reached (%d)." % MAX_TORCHES}
	var hit := _location(location, mode)
	if hit.has("error"):
		return hit
	var data := Bonfire.DEFAULTS.duplicate(true)
	data.merge({
		"height": 0.65, "brightness": 2.5, "range": 9.0, "shadows": false,
		"embers": 0.08, "smoke": 0.05, "volume": 0.12, "wind": 0.5,
		"pole_height": 2.2, "burial": 2.0,
	}, true)
	if not copy_id.is_empty():
		var original := get_torch(copy_id)
		if original == null:
			return {"error": "The selected torch no longer exists."}
		data = original.settings_snapshot()
	data.id = ResourceUID.id_to_text(ResourceUID.create_id())
	data.label = "Torch %d" % (objects.size() + 1)
	data.seed = _new_seed()
	data.clock = 0.0
	data.placement = mode
	data.enabled = true
	var point: Vector3 = hit.position
	data.position = [point.x, point.y, point.z]
	var torch := _append(data)
	changed.emit()
	return {"torch": torch}


func _append(data: Dictionary) -> Node3D:
	var torch := Torch.new()
	torch.state = data.duplicate(true)
	torch.paused = paused
	torch.replaying = replaying
	objects.append(torch)
	add_child(torch)
	return torch


func _remove(torch: Node3D) -> void:
	objects.erase(torch)
	remove_child(torch)
	torch.queue_free()


func remove_torch(id: String) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var torch := get_torch(id)
	if torch == null:
		return "The selected torch no longer exists."
	_remove(torch)
	changed.emit()
	return ""


func set_parameter(id: String, key: String, value: Variant) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var torch := get_torch(id)
	if torch == null:
		return "Select a torch first."
	if key not in EDITABLE and key != "label":
		return "Unknown or read-only torch parameter: " + key
	var data := settings_snapshot()
	for item in data:
		if item.id == id:
			item[key] = value
	error = validate(data)
	if not error.is_empty():
		return error
	for item in data:
		if item.id == id:
			error = torch.apply_settings(item)
			if not error.is_empty():
				return error
	changed.emit()
	return ""


func place_at(id: String, location: Vector3, mode: String) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var torch := get_torch(id)
	if torch == null:
		return "Select a torch first."
	var hit := _location(location, mode)
	if hit.has("error"):
		return hit.error
	var point: Vector3 = hit.position
	torch._advance()
	torch.state.position = [point.x, point.y, point.z]
	torch.state.placement = mode
	torch.render_frame()
	changed.emit()
	return ""


func settings_snapshot() -> Array:
	var data := []
	for torch in objects:
		data.append(torch.settings_snapshot())
	return data


func apply_settings(data: Array, replay: bool = false) -> String:
	var error := validate(data)
	if not error.is_empty():
		return error
	replaying = replay
	var keep := {}
	for item in data:
		keep[item.id] = true
	for torch in objects.duplicate():
		if not keep.has(torch.state.id):
			_remove(torch)
	for item in data:
		var torch := get_torch(item.id)
		if torch != null and int(torch.state.seed) != int(item.seed):
			_remove(torch)
			torch = null
		if torch == null:
			torch = _append(item)
		error = torch.apply_settings(item, replay)
		if not error.is_empty():
			return error
	changed.emit()
	return ""


func set_paused(value: bool) -> void:
	paused = value
	for torch in objects:
		torch.set_paused(value)


func render_frame() -> void:
	for torch in objects:
		torch.render_frame()
