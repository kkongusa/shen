extends RefCounted

const Catalog = preload("res://island_asset_catalog.gd")
const SHADER = preload("res://island_surface.gdshader")

static var textures: Dictionary = {}


static func apply(material: ShaderMaterial, selections: Dictionary) -> void:
	for kind in Catalog.SURFACE_KINDS:
		var asset_id: String = selections[kind]
		material.set_shader_parameter(kind + "_material_enabled", asset_id != "original")
		if asset_id == "original":
			continue
		var item := Catalog.entry(asset_id)
		material.set_shader_parameter(kind + "_tile_metres", float(item.tile_metres))
		for map in Catalog.MATERIAL_MAPS:
			var path := "res://island_assets/%s/%s_%s.jpg" % [item.source, item.file, Catalog.MATERIAL_MAPS[map]]
			if not textures.has(path):
				textures[path] = load(path)
			material.set_shader_parameter(kind + "_" + map, textures[path])


static func preview(asset_id: String) -> MeshInstance3D:
	var item := Catalog.entry(asset_id)
	var selections := Catalog.surface_defaults()
	selections[item.kind] = asset_id
	var material := ShaderMaterial.new()
	material.shader = SHADER
	apply(material, selections)
	material.set_shader_parameter("preview_surface", 1 if item.kind == "mountain" else 2)
	var sphere := SphereMesh.new()
	sphere.radius = 2.0
	sphere.height = 4.0
	sphere.radial_segments = 64
	sphere.rings = 32
	var instance := MeshInstance3D.new()
	instance.mesh = sphere
	instance.material_override = material
	return instance
