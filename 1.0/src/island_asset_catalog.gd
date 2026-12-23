extends RefCounted

const DATA := preload("res://island_assets.json")
const KINDS := {"house": "Huts", "palm": "Palms", "foliage": "Plants", "rock": "Rocks"}
const SURFACE_KINDS := {"mountain": "Mountains & cliffs", "inland": "Inland slopes"}
const MATERIAL_MAPS := {"albedo": "Color", "normal": "NormalGL", "roughness": "Roughness", "ao": "AmbientOcclusion"}
const DEFAULT_MIX := {
	"house": ["pirate_house_1", "pirate_house_2", "pirate_house_3"],
	"palm": ["pirate_palm_1", "pirate_palm_2", "pirate_palm_3"],
	"foliage": ["village_vine_1", "village_vine_2", "village_vine_4"],
	"rock": ["pirate_rock_1", "pirate_rock_2", "pirate_rock_3"],
}

static var scenes: Dictionary = {}


static func defaults() -> Dictionary:
	return {"house": "mix", "palm": "mix", "foliage": "mix", "rock": "mix"}


static func surface_defaults() -> Dictionary:
	return {"mountain": "original", "inland": "original"}


static func gallery_kinds() -> Dictionary:
	var kinds := KINDS.duplicate()
	kinds.merge(SURFACE_KINDS)
	return kinds


static func entries(kind: String) -> Array:
	return DATA.data.assets.filter(func(entry): return entry.kind == kind)


static func entry(asset_id: String) -> Dictionary:
	for item in DATA.data.assets:
		if item.id == asset_id:
			return item
	push_error("Unknown island asset: " + asset_id)
	return {}


static func valid_selection(kind: String, asset_id: String) -> bool:
	if asset_id == "mix":
		return KINDS.has(kind)
	if asset_id == "original":
		return SURFACE_KINDS.has(kind)
	for item in entries(kind):
		if item.id == asset_id:
			return true
	return false


static func choices(kind: String, selection: String) -> Array:
	if selection == "mix":
		return DEFAULT_MIX[kind].map(func(asset_id): return entry(asset_id))
	return [entry(selection)]


static func scene_for(item: Dictionary) -> PackedScene:
	if not scenes.has(item.id):
		scenes[item.id] = load("res://island_assets/%s/%s" % [item.source, item.file])
	return scenes[item.id]


static func display_name(asset_id: String) -> String:
	if asset_id == "mix":
		return "Original mix"
	return "Original color" if asset_id == "original" else str(entry(asset_id).name)


static func source_name(item: Dictionary) -> String:
	return DATA.data.sources[item.source].label


static func model_bounds(instance: Node3D) -> AABB:
	var bounds := AABB()
	var found := false
	for mesh in instance.find_children("*", "MeshInstance3D", true, false):
		var transform := Transform3D.IDENTITY
		var node: Node3D = mesh
		while node != instance:
			transform = node.transform * transform
			node = node.get_parent()
		var mesh_bounds: AABB = transform * mesh.get_aabb()
		bounds = bounds.merge(mesh_bounds) if found else mesh_bounds
		found = true
	return bounds
