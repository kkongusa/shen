extends "res://bonfire.gd"

var pole: MeshInstance3D
var head: Node3D


func _app() -> Node:
	return get_parent().get_parent()


func _effect_scale() -> float:
	return 0.28


func _effect_origin() -> Vector3:
	return Vector3(0, float(state.pole_height) - 0.18 * _effect_scale(), 0)


func _light_height() -> float:
	return float(state.pole_height) + float(state.height) * 0.3


func _effect_clock() -> float:
	return float(state.clock) * (0.85 + float(int(state.seed) % 997) / 3323.0) + float(state.seed) * 0.017


func flicker_at(time: float) -> float:
	var phase := float(state.seed) * 0.013
	var rate := 0.8 + float(int(state.seed) % 991) / 2477.5
	return 1.0 + float(state.flicker) * (
		0.5 * sin(time * 7.1 * rate + phase)
		+ 0.3 * sin(time * 13.7 * rate + phase * 2.17)
		+ 0.2 * sin(time * 2.3 * rate + phase * 0.73))


func _cylinder(parent: Node3D, radius: float, top: float, length: float, material: Material) -> MeshInstance3D:
	var model := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = top
	mesh.height = length
	mesh.radial_segments = 20
	model.mesh = mesh
	model.material_override = material
	parent.add_child(model)
	return model


func _build_body(rng: RandomNumberGenerator) -> void:
	rng.seed = int(state.seed)
	var bamboo := ShaderMaterial.new()
	bamboo.shader = load("res://torch_bamboo.gdshader")
	bamboo.set_shader_parameter("wood_color", load("res://bonfire/wood/Wood066_1K-JPG_Color.jpg"))
	pole = _cylinder(self, 0.065, 0.045, 1.0, bamboo)
	pole.name = "BambooPole"
	head = Node3D.new()
	add_child(head)
	head.name = "FuelBasket"
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.09, 0.065, 0.035)
	metal.metallic = 0.65
	metal.roughness = 0.72
	var fuel := StandardMaterial3D.new()
	fuel.albedo_color = Color(0.025, 0.018, 0.01)
	_cylinder(head, 0.09, 0.14, 0.23, metal).position.y = -0.115
	_cylinder(head, 0.125, 0.125, 0.018, fuel).position.y = 0.002
	var binding := StandardMaterial3D.new()
	binding.albedo_color = Color(0.22, 0.13, 0.055)
	binding.roughness = 0.95
	for index in 8:
		var angle := TAU * float(index) / 8.0
		var slat := _cylinder(head, 0.015, 0.012, 0.33, bamboo)
		slat.position = Vector3(cos(angle) * 0.12, -0.14, sin(angle) * 0.12)
		slat.rotation = Vector3(sin(angle) * -0.22, 0, cos(angle) * 0.22)
	for y in [-0.24, -0.08]:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.117
		torus.outer_radius = 0.14
		torus.rings = 20
		torus.ring_segments = 8
		ring.mesh = torus
		ring.material_override = binding
		ring.position.y = y
		head.add_child(ring)


func _render_body(_pulse: float, _tint: Color) -> void:
	var length := float(state.pole_height) + float(state.burial)
	pole.scale.y = length
	pole.position.y = (float(state.pole_height) - float(state.burial)) * 0.5
	head.position.y = float(state.pole_height)
