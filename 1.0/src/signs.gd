extends Node3D

signal changed

const Bonfire = preload("res://bonfire.gd")
const STYLES := {"frame": "Framed board", "post": "Post sign"}
const RANGES := {"heading": [-360.0, 360.0], "size": [0.3, 5.0], "glow": [0.1, 1.5]}
const MAX_SIGNS := 8
const MAX_TEXT := 200
const IMAGE_DIR := "user://signs"
const MAX_IMAGE_SIDE := 1024
const TEXT_PIXEL := 0.002
const WOOD := "res://bonfire/wood/Wood066_1K-JPG_Color.jpg"

var records: Array = []
var nodes: Dictionary = {}


## Copies a customer's picture into the app's data folder, so saved scenes and renders
## keep working after the original file moves.
static func import_image(path: String) -> Dictionary:
	var image := Image.new()
	if image.load(path) != OK:
		return {"error": "Cannot read that picture. Use a PNG, JPEG or WebP file."}
	var longest := maxi(image.get_width(), image.get_height())
	if longest > MAX_IMAGE_SIDE:
		var factor := float(MAX_IMAGE_SIDE) / float(longest)
		image.resize(maxi(1, roundi(image.get_width() * factor)), maxi(1, roundi(image.get_height() * factor)), Image.INTERPOLATE_LANCZOS)
	var bytes := image.save_png_to_buffer()
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	var file_name := context.finish().hex_encode() + ".png"
	DirAccess.make_dir_recursive_absolute(IMAGE_DIR)
	var file := FileAccess.open(IMAGE_DIR.path_join(file_name), FileAccess.WRITE)
	if file == null:
		return {"error": "Cannot store a copy of that picture."}
	file.store_buffer(bytes)
	if file.get_error() != OK:
		return {"error": "Cannot store a copy of that picture."}
	return {"image": file_name}


static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= minimum and value <= maximum


static func validate(data: Variant) -> String:
	if not data is Array or data.size() > MAX_SIGNS:
		return "Choose at most %d signs." % MAX_SIGNS
	var ids := {}
	var image_name := RegEx.create_from_string("^[0-9a-f]{64}\\.png$")
	for item in data:
		if not item is Dictionary:
			return "Invalid sign settings."
		if not item.get("id") is String or item.id.is_empty() or item.id.length() > 64 or ids.has(item.id):
			return "Invalid or duplicate sign identity."
		if item.get("style") not in STYLES:
			return "Invalid sign style."
		if not item.get("text") is String or item.text.length() > MAX_TEXT:
			return "Use a sign message of at most %d characters." % MAX_TEXT
		if not item.get("image") is String or (not item.image.is_empty() and image_name.search(item.image) == null):
			return "Invalid sign picture."
		for key in RANGES:
			if not _number(item.get(key), RANGES[key][0], RANGES[key][1]):
				return "Invalid sign " + key
		if not _number(item.get("turn"), 0, 3) or float(item.turn) != floorf(float(item.turn)):
			return "Invalid sign picture rotation."
		var position_value: Variant = item.get("position")
		if not position_value is Array or position_value.size() != 3:
			return "Invalid sign position."
		for number in position_value:
			if not _number(number, -1000000.0, 1000000.0):
				return "Invalid sign position."
		ids[item.id] = true
	return ""


func _guard() -> String:
	var app := get_parent()
	if app.get_node("OfflineExport").active:
		return "Sign editing is unavailable during offline rendering."
	if app.preview_paused:
		return "Resume the preview before editing signs."
	return ""


func record(id: String) -> Dictionary:
	for item in records:
		if item.id == id:
			return item
	return {}


func create_sign(style: String, location: Vector3, heading: float) -> Dictionary:
	var error := _guard()
	if not error.is_empty():
		return {"error": error}
	var hit := Bonfire.ground_position(get_parent(), location)
	if hit.has("error"):
		return hit
	var number := 1
	while not record("sign-%d" % number).is_empty():
		number += 1
	var point: Vector3 = hit.position
	var item := {"id": "sign-%d" % number, "style": style, "text": "Happy Birthday!", "image": "", "turn": 0,
		"position": [point.x, point.y, point.z], "heading": heading, "size": 1.0, "glow": 0.85}
	error = apply_settings(records + [item])
	return {"error": error} if not error.is_empty() else {"id": item.id}


func set_parameter(id: String, key: String, value: Variant) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var data := settings_snapshot()
	for item in data:
		if item.id == id:
			if not item.has(key) or key == "id":
				return "Unknown or read-only sign parameter: " + key
			item[key] = value
			return apply_settings(data)
	return "Select a sign first."


func place_at(id: String, location: Vector3) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var hit := Bonfire.ground_position(get_parent(), location)
	if hit.has("error"):
		return hit.error
	var point: Vector3 = hit.position
	return set_parameter(id, "position", [point.x, point.y, point.z])


func remove_sign(id: String) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	return apply_settings(records.filter(func(item): return item.id != id))


## Move / rotate results. Undo restores an exact earlier pose; new positions follow the ground.
func apply_pose(id: String, pose: Transform3D, restoring: bool) -> String:
	var item := record(id)
	if item.is_empty():
		return "The selected sign no longer exists."
	if not pose.basis.orthonormalized().y.is_equal_approx(Vector3.UP):
		return "Signs stay upright; only heading rotation is supported."
	var location := pose.origin
	var current: Vector3 = nodes[id].global_position
	if not restoring and location != current:
		if absf(location.y - current.y) > 0.000001:
			return "Signs stand on the ground. Move horizontally."
		var hit := Bonfire.ground_position(get_parent(), location)
		if hit.has("error"):
			return hit.error
		location = hit.position
	var data := settings_snapshot()
	for entry in data:
		if entry.id == id:
			entry.position = [location.x, location.y, location.z]
			entry.heading = rad_to_deg(pose.basis.orthonormalized().get_euler().y)
	return apply_settings(data)


func settings_snapshot() -> Array:
	return records.duplicate(true)


func apply_settings(data: Array) -> String:
	var error := validate(data)
	if not error.is_empty():
		return error
	var previous := {}
	for item in records:
		previous[item.id] = item
	records = data.duplicate(true)
	var keep := {}
	for item in records:
		keep[item.id] = true
		var node: Node3D = nodes.get(item.id)
		if node == null:
			node = Node3D.new()
			node.name = item.id
			add_child(node)
			nodes[item.id] = node
		# Moving keeps the built board; only its appearance needs new geometry.
		var old: Dictionary = previous.get(item.id, {})
		if ["style", "text", "image", "turn", "glow"].any(func(key): return old.get(key) != item[key]):
			_build(node, item)
		node.position = Vector3(item.position[0], item.position[1], item.position[2])
		node.rotation = Vector3(0.0, deg_to_rad(item.heading), 0.0)
		node.scale = Vector3.ONE * float(item.size)
	for id in nodes.keys():
		if not keep.has(id):
			remove_child(nodes[id])
			nodes[id].queue_free()
			nodes.erase(id)
	changed.emit()
	return ""


func _picture(item: Dictionary) -> Image:
	if item.image.is_empty():
		return null
	var path := IMAGE_DIR.path_join(item.image)
	var image := Image.new()
	if not FileAccess.file_exists(path) or image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		push_warning("Sign picture is missing: " + path)
		return null
	for step in int(item.turn):
		image.rotate_90(CLOCKWISE)
	return image


func _wood(tint: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	var texture: Texture2D = load(WOOD)
	material.albedo_texture = texture
	material.albedo_color = tint
	material.uv1_triplanar = true
	material.uv1_scale = Vector3.ONE * 0.8
	material.roughness = 0.85
	# A faint self-glow keeps the wood readable at night.
	material.emission_enabled = true
	material.emission_texture = texture
	material.emission = tint
	material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	material.emission_energy_multiplier = 0.4
	return material


func _box(parent: Node3D, size: Vector3, center: Vector3, material: Material) -> void:
	var instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.material_override = material
	instance.position = center
	parent.add_child(instance)


func _photo(parent: Node3D, image: Image, size: Vector2, center: Vector3, glow: float) -> void:
	var instance := MeshInstance3D.new()
	instance.name = "Photo"
	var mesh := QuadMesh.new()
	mesh.size = size
	instance.mesh = mesh
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.albedo_color = Color(glow, glow, glow)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	instance.material_override = material
	instance.position = center
	parent.add_child(instance)


func _message(parent: Node3D, text: String, size: Vector2, center: Vector3, glow: float) -> void:
	var font := ThemeDB.fallback_font
	var width := size.x / TEXT_PIXEL
	var font_size := 200
	while font_size > 16:
		var used := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size)
		if used.x <= width and used.y <= size.y / TEXT_PIXEL:
			break
		font_size -= 4
	var label := Label3D.new()
	label.name = "Message"
	label.text = text
	label.font_size = font_size
	label.pixel_size = TEXT_PIXEL
	label.width = width
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.modulate = Color(1.0, 0.9, 0.62) * Color(glow, glow, glow)
	label.outline_size = font_size / 8
	label.outline_modulate = Color(0.08, 0.04, 0.02)
	label.position = center
	parent.add_child(label)


func _build(node: Node3D, item: Dictionary) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
	var image := _picture(item)
	var text: String = item.text.strip_edges()
	if item.style == "frame":
		_build_frame(node, image, text, item.glow)
	else:
		_build_post(node, image, text, item.glow)


# The sign's origin is on the ground and its face points along +Z.
func _build_frame(node: Node3D, image: Image, text: String, glow: float) -> void:
	var aspect := 0.8 if image == null else float(image.get_width()) / float(image.get_height())
	var picture := Vector2(2.4 * aspect, 2.4)
	if picture.x > 3.2:
		picture = Vector2(3.2, 3.2 / aspect)
	var caption := 0.0 if text.is_empty() or image == null else 0.6
	var inner := Vector2(maxf(picture.x, 1.6), picture.y + caption)
	var bottom := 0.45
	var middle := bottom + 0.16 + inner.y * 0.5
	var dark := _wood(Color(0.42, 0.24, 0.12))
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.85, 0.62, 0.22)
	gold.metallic = 0.8
	gold.roughness = 0.35
	gold.emission_enabled = true
	gold.emission = Color(0.25, 0.16, 0.04)
	_box(node, Vector3(inner.x, inner.y, 0.08), Vector3(0, middle, -0.05), _wood(Color(0.16, 0.1, 0.07)))
	for side in [-1.0, 1.0]:
		_box(node, Vector3(0.16, inner.y + 0.32, 0.18), Vector3(side * (inner.x * 0.5 + 0.08), middle, 0), dark)
		_box(node, Vector3(inner.x, 0.16, 0.18), Vector3(0, middle + side * (inner.y * 0.5 + 0.08), 0), dark)
		_box(node, Vector3(0.035, inner.y, 0.05), Vector3(side * (inner.x * 0.5 - 0.017), middle, 0.04), gold)
		_box(node, Vector3(inner.x, 0.035, 0.05), Vector3(0, middle + side * (inner.y * 0.5 - 0.017), 0.04), gold)
		_box(node, Vector3(0.14, bottom + 0.4, 0.14), Vector3(side * inner.x * 0.36, (bottom - 0.2) * 0.5, -0.05), dark)
	if image != null:
		_photo(node, image, picture - Vector2(0.14, 0.14), Vector3(0, middle + caption * 0.5, 0.0), glow)
		if caption > 0.0:
			_message(node, text, Vector2(inner.x - 0.2, caption - 0.1), Vector3(0, middle - inner.y * 0.5 + caption * 0.5, 0.01), glow)
	elif not text.is_empty():
		_message(node, text, inner - Vector2(0.25, 0.25), Vector3(0, middle, 0.01), glow)


func _build_post(node: Node3D, image: Image, text: String, glow: float) -> void:
	var board := Vector2(2.2, 1.0 if image == null else (2.4 if not text.is_empty() else 1.8))
	var bottom := 1.0
	var middle := bottom + board.y * 0.5
	var post := _wood(Color(0.38, 0.23, 0.12))
	_box(node, Vector3(0.22, middle + 0.5, 0.2), Vector3(0, (middle - 0.5) * 0.5, -0.14), post)
	_box(node, Vector3(0.28, 0.07, 0.26), Vector3(0, middle + 0.03, -0.14), post)
	# Separate planks with slightly different stains read as hand-built.
	var planks := maxi(3, roundi(board.y / 0.34))
	var height := board.y / planks
	for index in planks:
		var shade := 0.9 + 0.1 * float((index * 7) % 3)
		_box(node, Vector3(board.x + 0.04 * float(index % 2), height - 0.015, 0.09),
			Vector3(0, bottom + height * (index + 0.5), 0), _wood(Color(0.55, 0.36, 0.2) * shade))
	var words := 0.0 if text.is_empty() else (board.y if image == null else 0.8)
	if image != null:
		var room := Vector2(board.x - 0.24, board.y - words - 0.2)
		var factor := minf(room.x / image.get_width(), room.y / image.get_height())
		var picture := Vector2(image.get_width(), image.get_height()) * factor
		_photo(node, image, picture, Vector3(0, bottom + words + 0.1 + room.y * 0.5, 0.052), glow)
	if words > 0.0:
		_message(node, text, Vector2(board.x - 0.24, words - 0.12), Vector3(0, bottom + words * 0.5, 0.056), glow)
