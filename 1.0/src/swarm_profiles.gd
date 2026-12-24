extends RefCounted

const PROFILES := {
	"drone": {"name": "Drones", "blink": false, "drift": 0.0},
	"firefly": {"name": "Fireflies", "blink": true, "drift": 0.08},
}


static func mesh_for(profile: String) -> Mesh:
	if profile == "firefly":
		var sphere := SphereMesh.new()
		sphere.radius = 0.12
		sphere.height = 0.24
		sphere.radial_segments = 8
		sphere.rings = 4
		return sphere
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := BoxMesh.new()
	body.size = Vector3(0.45, 0.18, 0.5)
	builder.append_from(body, 0, Transform3D.IDENTITY)
	var arm := BoxMesh.new()
	arm.size = Vector3(1.2, 0.06, 0.08)
	for angle in [PI / 4.0, -PI / 4.0]:
		builder.append_from(arm, 0, Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO))
	var rotor := CylinderMesh.new()
	rotor.top_radius = 0.22
	rotor.bottom_radius = 0.22
	rotor.height = 0.025
	rotor.radial_segments = 12
	for x in [-0.4, 0.4]:
		for z in [-0.4, 0.4]:
			builder.append_from(rotor, 0, Transform3D(Basis.IDENTITY, Vector3(x, 0.08, z)))
	return builder.commit()
