extends SceneTree
## Run using Godot 4.3: --path assets/shen/huts --script res://generate.gd

const TEXTURE_SIZE := 1024
const MODELS := ["beach_cabin", "palapa_shelter"]
const WOOD := "textures/wood/Wood066_1K-JPG_"
const COLORS := [
	Color(0.78, 0.76, 0.68), Color(0.69, 0.67, 0.58),
	Color(0.88, 0.84, 0.72), Color(0.75, 0.72, 0.63),
]

var rng := RandomNumberGenerator.new()
var materials: Dictionary = {}
var surfaces: Dictionary = {}
var model: Node3D
var manifest: Array[Dictionary] = []
var failure := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		_fail("Hut generation includes rendered previews; run in a graphical session without --headless.")
		return
	for directory in ["models", "previews", "textures"]:
		var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + directory))
		if error != OK:
			_fail("Cannot create %s: %s" % [directory, error_string(error)])
			return
	_make_materials()
	if not failure.is_empty():
		_fail(failure)
		return
	for model_name in MODELS:
		rng.seed = 734219 if model_name == "beach_cabin" else 935107
		surfaces.clear()
		model = Node3D.new()
		model.name = model_name.to_pascal_case()
		if model_name == "beach_cabin":
			_cabin()
		else:
			_palapa()
		_finish_surfaces()
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		var error := document.append_from_scene(model, state)
		if error == OK:
			error = document.write_to_filesystem(state, "res://models/" + model_name + ".glb")
		model.free()
		if error != OK:
			_fail("Cannot export %s: %s" % [model_name, error_string(error)])
			return
		var restored := _validate_export(model_name)
		if restored == null:
			_fail(failure)
			return
		await _preview(restored, model_name)
		if not failure.is_empty():
			_fail(failure)
			return
	var file := FileAccess.open("res://models/manifest.json", FileAccess.WRITE)
	if file == null:
		_fail("Cannot write manifest: " + error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify(manifest, "\t") + "\n")
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		_fail("Cannot save manifest: " + error_string(write_error))
		return
	print("Hut exports and rendered previews: PASS")
	quit()


func _fail(message: String) -> void:
	printerr(message)
	quit(1)


func _image_texture(path: String) -> ImageTexture:
	var image := Image.load_from_file("res://" + path)
	if image == null or image.is_empty():
		failure = "Cannot load material texture: " + path
		return null
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _make_materials() -> void:
	_weather_wood()
	if not failure.is_empty():
		return
	var wood := StandardMaterial3D.new()
	wood.resource_name = "AmbientCG_Wood066_weathered"
	wood.albedo_texture = _image_texture("textures/weathered_wood_color.png")
	wood.normal_enabled = true
	wood.normal_texture = _image_texture(WOOD + "NormalGL.jpg")
	wood.normal_scale = 0.3
	wood.roughness_texture = _image_texture("textures/weathered_wood_roughness.png")
	wood.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	wood.roughness = 0.95
	wood.vertex_color_use_as_albedo = true
	wood.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	materials.wood = wood
	var end_grain := wood.duplicate()
	end_grain.resource_name = "Dark_cut_timber"
	end_grain.albedo_color = Color(0.6, 0.53, 0.42)
	materials.end_grain = end_grain

	_make_fiber_maps()
	var thatch := StandardMaterial3D.new()
	thatch.resource_name = "Shen_dry_palm_thatch"
	thatch.albedo_texture = _image_texture("textures/thatch_color.png")
	thatch.normal_enabled = true
	thatch.normal_texture = _image_texture("textures/thatch_normal.png")
	thatch.normal_scale = 0.7
	thatch.roughness_texture = _image_texture("textures/thatch_roughness.png")
	thatch.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	thatch.roughness = 1.0
	thatch.cull_mode = BaseMaterial3D.CULL_DISABLED
	thatch.vertex_color_use_as_albedo = true
	thatch.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	materials.thatch = thatch
	var rope := StandardMaterial3D.new()
	rope.resource_name = "Natural_fiber_lashings"
	rope.albedo_color = Color(0.46, 0.37, 0.23)
	rope.roughness = 1.0
	rope.vertex_color_use_as_albedo = true
	materials.rope = rope
	var metal := StandardMaterial3D.new()
	metal.resource_name = "Weathered_iron"
	metal.albedo_color = Color(0.13, 0.115, 0.095)
	metal.metallic = 0.75
	metal.roughness = 0.75
	materials.metal = metal
	var clay := StandardMaterial3D.new()
	clay.resource_name = "Unglazed_terracotta"
	clay.albedo_color = Color(0.40, 0.21, 0.13)
	clay.roughness = 0.95
	clay.vertex_color_use_as_albedo = true
	materials.clay = clay


func _weather_wood() -> void:
	var color := Image.load_from_file("res://" + WOOD + "Color.jpg")
	var roughness := Image.load_from_file("res://" + WOOD + "Roughness.jpg")
	if color == null or roughness == null:
		failure = "Cannot load the source wood maps."
		return
	for y in color.get_height():
		for x in color.get_width():
			var source := color.get_pixel(x, y)
			var gray := source.r * 0.30 + source.g * 0.59 + source.b * 0.11
			var faded := source.lerp(Color(gray * 1.08, gray * 1.04, gray * 0.93), 0.68)
			faded = faded.lerp(Color(0.65, 0.61, 0.52), 0.18)
			color.set_pixel(x, y, faded)
			var r := 0.78 + roughness.get_pixel(x, y).r * 0.22
			roughness.set_pixel(x, y, Color(r, r, r))
	var error := color.save_png("res://textures/weathered_wood_color.png")
	if error == OK:
		error = roughness.save_png("res://textures/weathered_wood_roughness.png")
	if error != OK:
		failure = "Cannot save weathered wood maps: " + error_string(error)


func _make_fiber_maps() -> void:
	var color := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGB8)
	var normal := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGB8)
	var roughness := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGB8)
	var heights := PackedFloat32Array()
	heights.resize(TEXTURE_SIZE * TEXTURE_SIZE)
	var noise := FastNoiseLite.new()
	noise.seed = 74193
	noise.frequency = 1.0
	for y in TEXTURE_SIZE:
		for x in TEXTURE_SIZE:
			# Integer harmonics and periodic coordinates make the generated maps tile.
			var u := TAU * x / TEXTURE_SIZE
			var v := TAU * y / TEXTURE_SIZE
			var warp := sin(v * 2.0 + sin(u * 3.0)) * 0.6
			var fibers := sin(u * 93.0 + warp) * 0.35 + sin(u * 157.0 + warp * 1.4) * 0.15
			var broad := noise.get_noise_3d(cos(u) * 4.0, sin(u) * 4.0, sin(v) * 0.8) * 0.35
			heights[y * TEXTURE_SIZE + x] = fibers + broad
			var tone := clampf(0.51 + fibers * 0.12 + broad * 0.5 + sin(u * 37.0 + sin(v)) * 0.07, 0.25, 0.82)
			color.set_pixel(x, y, Color(tone * 1.12, tone * 0.99, tone * 0.72))
			var r := 0.87 + broad * 0.12
			roughness.set_pixel(x, y, Color(r, r, r))
	for y in TEXTURE_SIZE:
		for x in TEXTURE_SIZE:
			var dx := heights[y * TEXTURE_SIZE + (x + 1) % TEXTURE_SIZE] - heights[y * TEXTURE_SIZE + (x + TEXTURE_SIZE - 1) % TEXTURE_SIZE]
			var dy := heights[((y + 1) % TEXTURE_SIZE) * TEXTURE_SIZE + x] - heights[((y + TEXTURE_SIZE - 1) % TEXTURE_SIZE) * TEXTURE_SIZE + x]
			var n := Vector3(-dx * 1.5, dy * 1.5, 1.0).normalized()
			normal.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	for entry in [[color, "color"], [normal, "normal"], [roughness, "roughness"]]:
		var error: Error = entry[0].save_png("res://textures/thatch_%s.png" % entry[1])
		if error != OK:
			failure = "Cannot write thatch texture: " + error_string(error)
			return


func _surface(part: String, material: String) -> SurfaceTool:
	var key := part + "/" + material
	if not surfaces.has(key):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool.set_material(materials[material])
		surfaces[key] = tool
	return surfaces[key]


func _triangle(part: String, material: String, a: Vector3, b: Vector3, c: Vector3, normal: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, color: Color) -> void:
	var points := [a, b, c]
	var uvs := [ua, ub, uc]
	if (b - a).cross(c - a).dot(normal) > 0.0:
		points = [a, c, b]
		uvs = [ua, uc, ub]
	var surface := _surface(part, material)
	for i in 3:
		surface.set_normal(normal)
		surface.set_color(color)
		var uv: Vector2 = uvs[i]
		surface.set_uv(Vector2(uv.y, uv.x) if material in ["wood", "end_grain"] else uv)
		surface.add_vertex(points[i])


func _quad(part: String, material: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, scale: Vector2, color: Color) -> void:
	_triangle(part, material, a, b, c, normal, Vector2.ZERO, Vector2(scale.x, 0), scale, color)
	_triangle(part, material, a, c, d, normal, Vector2.ZERO, scale, Vector2(0, scale.y), color)


func _timber(a: Vector3, b: Vector3, width: float, depth: float, part: String = "TimberFrame", color: Color = Color.WHITE, roll: float = 0.0) -> void:
	var axis := (b - a).normalized()
	var hint := Vector3.UP if absf(axis.y) < 0.95 else Vector3.FORWARD
	var across := hint.cross(axis).normalized().rotated(axis, roll)
	var outward := across.cross(axis).normalized()
	var w := width * 0.5
	var d := depth * 0.5
	var bevel := minf(width, depth) * 0.10
	var profile := [
		Vector2(-w + bevel, -d), Vector2(w - bevel, -d),
		Vector2(w, -d + bevel), Vector2(w, d - bevel),
		Vector2(w - bevel, d), Vector2(-w + bevel, d),
		Vector2(-w, d - bevel), Vector2(-w, -d + bevel),
	]
	var tint: Color = COLORS[rng.randi_range(0, COLORS.size() - 1)] * color
	for i in 8:
		var p: Vector2 = profile[i]
		var q: Vector2 = profile[(i + 1) % 8]
		var pa := across * p.x + outward * p.y
		var pb := across * q.x + outward * q.y
		var n := (across * (q.y - p.y) - outward * (q.x - p.x)).normalized()
		_quad(part, "wood", a + pa, a + pb, b + pb, b + pa, n, Vector2(p.distance_to(q) / 0.4, a.distance_to(b) / 1.6), tint)
		_triangle(part, "end_grain", a, a + pb, a + pa, -axis, Vector2(0.5, 0.5), q / width + Vector2(0.5, 0.5), p / width + Vector2(0.5, 0.5), tint)
		_triangle(part, "end_grain", b, b + pa, b + pb, axis, Vector2(0.5, 0.5), p / width + Vector2(0.5, 0.5), q / width + Vector2(0.5, 0.5), tint)


func _pole(a: Vector3, b: Vector3, radius: float, part: String = "RoundPosts", material: String = "wood", sides: int = 12, tint: Color = Color.WHITE) -> void:
	var axis := (b - a).normalized()
	var hint := Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT
	var x := hint.cross(axis).normalized()
	var z := x.cross(axis).normalized()
	var color := tint * Color(0.83, 0.79, 0.68) if material == "wood" else tint
	var top_radius := radius * 0.94
	for i in sides:
		var u := TAU * i / sides
		var v := TAU * (i + 1) / sides
		var p := x * cos(u) + z * sin(u)
		var q := x * cos(v) + z * sin(v)
		var n := (p + q).normalized()
		_quad(part, material, a + p * radius, a + q * radius, b + q * top_radius, b + p * top_radius, n, Vector2(TAU * radius / sides / 0.4, a.distance_to(b) / 1.6), color)
		_triangle(part, material, a, a + q * radius, a + p * radius, -axis, Vector2(0.5, 0.5), Vector2(cos(v), sin(v)) * 0.5 + Vector2.ONE * 0.5, Vector2(cos(u), sin(u)) * 0.5 + Vector2.ONE * 0.5, color)
		_triangle(part, material, b, b + p * top_radius, b + q * top_radius, axis, Vector2(0.5, 0.5), Vector2(cos(u), sin(u)) * 0.5 + Vector2.ONE * 0.5, Vector2(cos(v), sin(v)) * 0.5 + Vector2.ONE * 0.5, color)


func _lashing(center: Vector3, radius: float) -> void:
	var previous := center + Vector3(radius, -0.075, 0)
	for i in range(1, 65):
		var t := i / 64.0
		var angle := t * TAU * 4.0
		var point := center + Vector3(cos(angle) * radius, lerpf(-0.075, 0.075, t), sin(angle) * radius)
		_pole(previous, point, 0.009, "RopeLashings", "rope", 5)
		previous = point
	_pole(center + Vector3(radius, -0.09, 0), center + Vector3(radius + 0.04, -0.24, 0.015), 0.012, "RopeLashings", "rope", 6)


func _nail(point: Vector3) -> void:
	_pole(point, point + Vector3(0, 0.004, 0), 0.008, "IronFixings", "metal", 6)


func _cabin() -> void:
	# All dimensions are metres, with the ground contact at Y=0 and entrance at -Z.
	for x in [-2.5, 0.0, 2.5]:
		for z in [-2.8, -0.4, 2.0]:
			_pole(Vector3(x, 0, z), Vector3(x + 0.012, 0.80, z - 0.015), 0.12)
	for z in [-2.8, -0.4, 2.0]:
		_timber(Vector3(-2.8, 0.56, z), Vector3(2.8, 0.56, z), 0.18, 0.20)
		for x in [-2.5, 0.0]:
			_timber(Vector3(x, 0.10, z), Vector3(x + 2.5, 0.57, z), 0.075, 0.075, "UnderfloorBraces")
	for i in 31:
		var x := -2.7 + i * 0.18
		var y := 0.75 + rng.randf_range(-0.004, 0.004)
		_timber(Vector3(x, y, -3.1), Vector3(x, y, 2.35), 0.171, 0.07, "Deck")
		for z in [-2.8, 2.0]:
			_nail(Vector3(x, y + 0.036, z))
	for x in [-2.82, 2.82]:
		_timber(Vector3(x, 0.65, -3.15), Vector3(x, 0.65, 2.4), 0.08, 0.20, "DeckFascia")
	for z in [-3.15, 2.4]:
		_timber(Vector3(-2.82, 0.65, z), Vector3(2.82, 0.65, z), 0.08, 0.20, "DeckFascia")
	for x in [-2.4, 2.4]:
		for z in [-1.6, 2.0]:
			_pole(Vector3(x, 0.72, z), Vector3(x, 3.18, z), 0.105)
			_lashing(Vector3(x, 2.98, z), 0.12)
		_timber(Vector3(x, 3.05, -2.1), Vector3(x, 3.05, 2.25), 0.15, 0.18)
	for z in [-1.6, 2.0]:
		_timber(Vector3(-2.55, 3.06, z), Vector3(2.55, 3.06, z), 0.17, 0.18)
	for i in 27:
		var x := -2.34 + i * 0.18
		_wall_board(Vector3(x, 0, 2.0), false)
		var is_door := absf(x) < 0.55
		var is_window := absf(absf(x) - 1.55) < 0.42
		if is_door:
			_timber(Vector3(x, 2.85, -1.6), Vector3(x, 3.03, -1.6), 0.169, 0.055, "Walls")
		elif is_window:
			_window_board(Vector3(x, 0, -1.6), 1.60, 2.45)
		else:
			_wall_board(Vector3(x, 0, -1.6), false)
	for x in [-2.4, 2.4]:
		for i in 20:
			var z := -1.52 + i * 0.18
			if absf(z - 0.35) < 0.60:
				_window_board(Vector3(x, 0, z), 1.55, 2.45, true)
			else:
				_wall_board(Vector3(x, 0, z), true)
		_window_frame(Vector3(x, 2.0, 0.35), true, 1.22)
	for x in [-1.55, 1.55]:
		_window_frame(Vector3(x, 2.025, -1.64), false, 0.9)
	for x in [-0.62, 0.62]:
		_timber(Vector3(x, 0.77, -1.65), Vector3(x, 2.90, -1.65), 0.11, 0.09, "DoorFrame")
	_timber(Vector3(-0.67, 2.90, -1.65), Vector3(0.67, 2.90, -1.65), 0.11, 0.11, "DoorFrame")
	_timber(Vector3(-0.65, 0.80, -1.65), Vector3(0.65, 0.80, -1.65), 0.17, 0.07, "DoorFrame")
	# An angled, open plank door leaves a real doorway and a modeled interior.
	var hinge := Vector3(-0.55, 0, -1.54)
	var swing := Basis(Vector3.UP, -1.15)
	for i in 7:
		var offset := swing * Vector3((i + 0.5) * 0.15, 0, 0)
		_timber(hinge + offset + Vector3(0, 0.86, 0), hinge + offset + Vector3(0, 2.76, 0), 0.142, 0.045, "OpenDoor", Color.WHITE, -1.15)
	for y in [1.12, 2.47]:
		_timber(hinge + swing * Vector3(0.03, y, 0.04), hinge + swing * Vector3(1.02, y, 0.04), 0.08, 0.04, "OpenDoor")
	_timber(hinge + swing * Vector3(0.04, 1.17, 0.04), hinge + swing * Vector3(1.0, 2.44, 0.04), 0.06, 0.04, "OpenDoor")
	_porch()
	for z in [-1.7, -0.55, 0.65, 2.15]:
		for side in [-1.0, 1.0]:
			_pole(Vector3(0, 4.91, z), Vector3(side * 3.18, 3.08, z), 0.052, "RoofRafters")
	_pole(Vector3(0, 4.96, -2.35), Vector3(0, 4.96, 2.7), 0.11, "RidgeBeam")
	for z in [-1.60, 2.0]:
		for i in range(-13, 14):
			var x := i * 0.17
			var top := 4.92 - absf(x) / 3.18 * 1.83
			_timber(Vector3(x, 3.10, z), Vector3(x, top, z), 0.155, 0.035, "GableBoards")
	_gable_roof()
	_barrel(Vector3(2.15, 0.80, -2.15))
	_pot(Vector3(-2.0, 0.80, -2.3), 0.25, 0.5)


func _wall_board(position: Vector3, side_wall: bool) -> void:
	_timber(position + Vector3(0, 0.80, 0), position + Vector3(0, 3.03, 0), 0.17 if not side_wall else 0.055, 0.055 if not side_wall else 0.17, "Walls")


func _window_board(position: Vector3, low: float, high: float, side_wall: bool = false) -> void:
	var width := 0.055 if side_wall else 0.17
	var depth := 0.17 if side_wall else 0.055
	_timber(position + Vector3(0, 0.80, 0), position + Vector3(0, low, 0), width, depth, "Walls")
	_timber(position + Vector3(0, high, 0), position + Vector3(0, 3.03, 0), width, depth, "Walls")


func _window_frame(center: Vector3, side_wall: bool, width: float) -> void:
	var axis := Vector3.FORWARD if side_wall else Vector3.RIGHT
	for y in [-0.47, 0.47]:
		_timber(center + axis * width * -0.5 + Vector3(0, y, 0), center + axis * width * 0.5 + Vector3(0, y, 0), 0.10, 0.10, "WindowFrames")
	for x in [-0.5, 0.5]:
		_timber(center + axis * width * x + Vector3(0, -0.50, 0), center + axis * width * x + Vector3(0, 0.50, 0), 0.09, 0.09, "WindowFrames")
	_timber(center + axis * width * -0.5, center + axis * width * 0.5, 0.035, 0.035, "WindowBars")


func _porch() -> void:
	for x in [-2.65, -0.95, 0.95, 2.65]:
		_pole(Vector3(x, 0.76, -3.00), Vector3(x, 1.76, -3.00), 0.052, "PorchRail")
	for side in [-1.0, 1.0]:
		for y in [1.22, 1.72]:
			_pole(Vector3(side * 0.95, y, -3.00), Vector3(side * 2.65, y, -3.00), 0.035, "PorchRail")
		_pole(Vector3(side * 2.65, 1.72, -3.00), Vector3(side * 2.65, 1.72, -1.65), 0.035, "PorchRail")
		for z in [-2.95, -1.72]:
			_lashing(Vector3(side * 2.65, 1.68, z), 0.06)
	for step in 3:
		var y := 0.62 - step * 0.22
		var z := -3.32 - step * 0.34
		for lane in 2:
			_timber(Vector3(-0.85, y, z - lane * 0.16), Vector3(0.85, y, z - lane * 0.16), 0.15, 0.065, "Stairs")
	for x in [-0.67, 0.67]:
		_timber(Vector3(x, 0.10, -4.08), Vector3(x, 0.65, -3.10), 0.10, 0.13, "Stairs")


func _gable_point(side: float, t: float, z: float, offset: float = 0.0) -> Vector3:
	return Vector3(side * 3.25 * (1.0 - t), 3.14 + 1.98 * t - 0.12 * pow(1.0 - t, 4.0) + offset, z)


func _gable_roof() -> void:
	for side in [-1.0, 1.0]:
		var n := Vector3(side * 1.98, 3.25, 0).normalized()
		for row in 12:
			var t0 := row / 12.0
			var t1 := (row + 1) / 12.0
			for lane in 22:
				var z0 := -2.20 + lane * 4.95 / 22.0
				var z1 := z0 + 4.95 / 22.0
				_quad("ThatchUnderlay", "thatch", _gable_point(side, t0, z0), _gable_point(side, t0, z1), _gable_point(side, t1, z1), _gable_point(side, t1, z0), n, Vector2((z1 - z0) / 0.55, 0.66), Color(0.57, 0.53, 0.43))
			for z in [-2.20, 2.75]:
				var a := _gable_point(side, t0, z)
				var b := _gable_point(side, t1, z)
				_quad("ThatchEdges", "thatch", a, b, b - Vector3(0, 0.16, 0), a - Vector3(0, 0.16, 0), Vector3(0, 0, signf(z)), Vector2(0.6, 0.3), Color(0.72, 0.66, 0.53))
		for lane in 22:
			var z0 := -2.20 + lane * 4.95 / 22.0
			var z1 := z0 + 4.95 / 22.0
			var a := _gable_point(side, 0.0, z0)
			var b := _gable_point(side, 0.0, z1)
			_quad("ThatchEdges", "thatch", a, b, b - Vector3(0, 0.16, 0), a - Vector3(0, 0.16, 0), Vector3(side, 0, 0), Vector2(0.4, 0.3), Color(0.72, 0.66, 0.53))
		for row in 11:
			for lane in 72:
				var z := -2.22 + lane * 0.070 + rng.randf_range(-0.025, 0.025)
				var top := minf(1.0, (row + 1.45) / 11.0 + rng.randf_range(-0.022, 0.022))
				var bottom := maxf(-0.055, top - rng.randf_range(0.15, 0.21))
				var tint := Color.WHITE * rng.randf_range(0.75, 1.12)
				tint.a = 1.0
				for blade in 3:
					var width := rng.randf_range(0.008, 0.013)
					var shift := (blade - 1) * 0.021
					var layer := 0.025 + row * 0.006 + blade * 0.0015 + lane * 0.00002
					var a := _gable_point(side, top, z + shift, layer)
					var b := _gable_point(side, bottom, z + shift + rng.randf_range(-0.02, 0.02), layer)
					_thatch_blade(a, b, Vector3(0, 0, width), n, tint)
	_pole(Vector3(0, 5.13, -2.27), Vector3(0, 5.13, 2.82), 0.13, "ThatchRidge", "thatch", 12)


func _thatch_blade(a: Vector3, b: Vector3, across: Vector3, normal: Vector3, color: Color) -> void:
	for segment in 3:
		var t0 := segment / 3.0
		var t1 := (segment + 1) / 3.0
		var p := a.lerp(b, t0) + normal * sin(t0 * PI) * 0.018
		var q := a.lerp(b, t1) + normal * sin(t1 * PI) * 0.018
		var w0 := across * lerpf(1.0, 0.22, t0)
		var w1 := across * lerpf(1.0, 0.22, t1)
		_quad("LayeredThatch", "thatch", p - w0, p + w0, q + w1, q - w1, normal, Vector2(0.035, 0.7), color)


func _palapa() -> void:
	for i in 29:
		var x := -2.52 + i * 0.18
		var length := sqrt(maxf(0.01, 2.6 * 2.6 - x * x))
		_timber(Vector3(x, 0.44, -length), Vector3(x, 0.44, length), 0.171, 0.07, "Deck")
	for i in 8:
		var angle := TAU * i / 8.0
		var next := TAU * (i + 1) / 8.0
		var p := Vector3(cos(angle) * 2.13, 0, sin(angle) * 2.13)
		var q := Vector3(cos(next) * 2.13, 0, sin(next) * 2.13)
		_pole(p, p + Vector3(rng.randf_range(-0.025, 0.025), 2.95, 0), 0.10)
		_lashing(p + Vector3(0, 2.68, 0), 0.118)
		_timber(p + Vector3(0, 0.30, 0), q + Vector3(0, 0.30, 0), 0.15, 0.18, "DeckBeams")
		_pole(p + Vector3(0, 2.72, 0), q + Vector3(0, 2.72, 0), 0.075, "RoofRing")
		_pole(p + Vector3(0, 2.72, 0), Vector3(0, 4.95, 0), 0.047, "RoofRafters")
		_pole(p * 0.76 + Vector3(0, 2.72, 0), p + Vector3(0, 2.18, 0), 0.047, "KneeBraces")
		if i not in [5, 6]:
			for y in [1.0, 1.42]:
				_pole(p + Vector3(0, y, 0), q + Vector3(0, y, 0), 0.032, "HandRails")
			if i in [0, 1, 2]:
				var a := p * 0.88 + Vector3(0, 0.85, 0)
				var b := q * 0.88 + Vector3(0, 0.85, 0)
				for offset in [-0.1, 0.1]:
					_timber(a + p.normalized() * offset, b + p.normalized() * offset, 0.18, 0.06, "BuiltInBenches")
				for point in [a, b]:
					_pole(point - Vector3(0, 0.40, 0), point, 0.035, "BuiltInBenches")
	for step in 2:
		for lane in 2:
			var z := -2.67 - step * 0.32 - lane * 0.15
			_timber(Vector3(-0.75, 0.31 - step * 0.17, z), Vector3(0.75, 0.31 - step * 0.17, z), 0.145, 0.065, "EntranceSteps")
	_round_roof()
	_pot(Vector3(1.10, 0.49, -1.30), 0.21, 0.42)
	_pot(Vector3(1.44, 0.49, -1.25), 0.14, 0.30)


func _round_point(t: float, angle: float, offset: float = 0.0) -> Vector3:
	var radius := 3.25 * (1.0 - t)
	return Vector3(cos(angle) * radius, 2.87 + 2.25 * t - 0.12 * pow(1.0 - t, 4.0) + offset, sin(angle) * radius)


func _round_roof() -> void:
	for lane in 96:
		var angle := TAU * lane / 96.0
		var next := TAU * (lane + 1) / 96.0
		var a := _round_point(0, angle)
		var b := _round_point(0, next)
		var n := Vector3(cos(angle + PI / 96.0), 0, sin(angle + PI / 96.0))
		_quad("ThatchEdges", "thatch", a, b, b - Vector3(0, 0.16, 0), a - Vector3(0, 0.16, 0), n, Vector2(0.4, 0.3), Color(0.72, 0.66, 0.53))
	for row in 12:
		var t0 := row / 12.0
		var t1 := (row + 1) / 12.0
		for lane in 96:
			var angle := TAU * lane / 96.0
			var next := TAU * (lane + 1) / 96.0
			var n := Vector3(cos(angle + PI / 96.0) * 2.25, 3.25, sin(angle + PI / 96.0) * 2.25).normalized()
			if row == 11:
				_triangle("ThatchUnderlay", "thatch", _round_point(t0, angle), _round_point(t0, next), _round_point(t1, angle), n, Vector2.ZERO, Vector2(0.35, 0), Vector2(0.175, 0.65), Color(0.57, 0.53, 0.43))
			else:
				_quad("ThatchUnderlay", "thatch", _round_point(t0, angle), _round_point(t0, next), _round_point(t1, next), _round_point(t1, angle), n, Vector2(0.35, 0.65), Color(0.57, 0.53, 0.43))
	for row in 11:
		var top := (row + 1.15) / 11.0
		var count := maxi(18, roundi(TAU * 3.25 * (1.0 - top * 0.8) / 0.075))
		for lane in count:
			var angle := TAU * lane / count + rng.randf_range(-0.008, 0.008)
			var high := minf(0.99, top + rng.randf_range(-0.02, 0.02))
			var low := maxf(-0.04, high - rng.randf_range(0.15, 0.21))
			var n := Vector3(cos(angle) * 2.25, 3.25, sin(angle) * 2.25).normalized()
			var across := Vector3(-sin(angle), 0, cos(angle))
			var tint := Color.WHITE * rng.randf_range(0.76, 1.13)
			tint.a = 1.0
			for blade in 3:
				var shift := across * (blade - 1) * 0.02
				var layer := 0.03 + row * 0.006 + blade * 0.0015 + lane * 0.00002
				_thatch_blade(_round_point(high, angle, layer) + shift, _round_point(low, angle + rng.randf_range(-0.006, 0.006), layer) + shift, across * rng.randf_range(0.008, 0.013), n, tint)
	for i in 24:
		var angle := TAU * i / 24.0
		_pole(Vector3(0, 5.13, 0), Vector3(cos(angle) * 0.12, 4.82, sin(angle) * 0.12), 0.025, "ThatchCrown", "thatch", 5)


func _barrel(center: Vector3) -> void:
	for i in 16:
		var angle := TAU * i / 16.0
		var p := center + Vector3(cos(angle) * 0.30, 0, sin(angle) * 0.30)
		var q := center + Vector3(cos(angle) * 0.32, 0.72, sin(angle) * 0.32)
		_timber(p, q, 0.125, 0.055, "WaterBarrel")
	for y in [0.09, 0.59]:
		for i in 32:
			var a := TAU * i / 32.0
			var b := TAU * (i + 1) / 32.0
			_pole(center + Vector3(cos(a) * 0.34, y, sin(a) * 0.34), center + Vector3(cos(b) * 0.34, y, sin(b) * 0.34), 0.018, "BarrelHoops", "metal", 6)


func _pot(center: Vector3, radius: float, height: float) -> void:
	var profile := [Vector2(0.65, 0), Vector2(0.90, 0.12), Vector2(1.0, 0.45), Vector2(0.88, 0.72), Vector2(0.58, 0.88), Vector2(0.62, 1.0), Vector2(0.49, 1.0), Vector2(0.46, 0.90), Vector2(0.74, 0.66), Vector2(0.84, 0.35), Vector2(0.48, 0.12), Vector2(0, 0.12)]
	for row in range(profile.size() - 1):
		var p: Vector2 = profile[row]
		var q: Vector2 = profile[row + 1]
		for i in 24:
			var angle := TAU * i / 24.0
			var next := TAU * (i + 1) / 24.0
			var a := center + Vector3(cos(angle) * p.x * radius, p.y * height, sin(angle) * p.x * radius)
			var b := center + Vector3(cos(next) * p.x * radius, p.y * height, sin(next) * p.x * radius)
			var c := center + Vector3(cos(next) * q.x * radius, q.y * height, sin(next) * q.x * radius)
			var d := center + Vector3(cos(angle) * q.x * radius, q.y * height, sin(angle) * q.x * radius)
			var n := Vector3(cos(angle + PI / 24.0) * (q.y - p.y), (p.x - q.x) * radius / height, sin(angle + PI / 24.0) * (q.y - p.y)).normalized()
			if q.x == 0.0:
				_triangle("ClayPots", "clay", a, b, c, n, Vector2.ZERO, Vector2(1, 0), Vector2(0.5, 1), Color.WHITE)
			else:
				_quad("ClayPots", "clay", a, b, c, d, n, Vector2(0.25, 0.2), Color.WHITE)


func _finish_surfaces() -> void:
	for key in surfaces:
		var tool: SurfaceTool = surfaces[key]
		tool.generate_tangents()
		tool.index()
		var mesh := tool.commit()
		mesh.resource_name = str(key).replace("/", "_")
		var instance := MeshInstance3D.new()
		instance.name = mesh.resource_name
		instance.mesh = mesh
		model.add_child(instance)
		instance.owner = model


func _validate_export(model_name: String) -> Node3D:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file("res://models/" + model_name + ".glb", state)
	if error != OK:
		failure = "Cannot reimport %s: %s" % [model_name, error_string(error)]
		return null
	for texture in state.get_images():
		if texture is ImageTexture:
			var image := texture.get_image()
			image.generate_mipmaps()
			texture.set_image(image)
	var restored := document.generate_scene(state)
	if restored == null:
		failure = "No scene after reimport: " + model_name
		return null
	var triangles := 0
	var bounds := AABB()
	var have_bounds := false
	var material_names: Array[String] = []
	for child in restored.find_children("*", "MeshInstance3D"):
		var mesh: Mesh = child.mesh
		bounds = bounds.merge(child.transform * mesh.get_aabb()) if have_bounds else child.transform * mesh.get_aabb()
		have_bounds = true
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			triangles += indices.size() / 3 if not indices.is_empty() else vertices.size() / 3
			if vertices.is_empty() or arrays[Mesh.ARRAY_NORMAL] == null or arrays[Mesh.ARRAY_TEX_UV] == null or arrays[Mesh.ARRAY_TANGENT] == null:
				failure = "Missing geometry attributes in " + model_name
			for vertex in vertices:
				if not vertex.is_finite():
					failure = "Nonfinite vertex in " + model_name
			var material: StandardMaterial3D = mesh.surface_get_material(surface)
			if material == null:
				failure = "Missing PBR material in " + model_name
				continue
			if material.resource_name not in material_names:
				material_names.append(material.resource_name)
			if material.resource_name.begins_with("AmbientCG") or material.resource_name.begins_with("Shen_dry"):
				if material.albedo_texture == null or material.normal_texture == null or material.roughness_texture == null:
					failure = "Missing embedded PBR maps in " + model_name
	if triangles < 20000 or bounds.size.y < 4.5 or bounds.position.y < -0.02 or not have_bounds:
		failure = "Unexpected geometry bounds or triangle count in " + model_name
	if not failure.is_empty():
		restored.free()
		return null
	manifest.append({
		"file": model_name + ".glb", "triangles": triangles,
		"size_metres": [bounds.size.x, bounds.size.y, bounds.size.z],
		"origin": "ground_center", "up_axis": "+Y", "entrance": "-Z",
		"materials": material_names, "lods": false, "collision": false,
	})
	print("%s: %d triangles, %s metres, %d materials; reimport PASS" % [model_name, triangles, bounds.size, material_names.size()])
	return restored


func _preview(asset: Node3D, model_name: String) -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	stage.add_child(asset)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.18, 0.23, 0.27)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.70, 0.80, 0.95)
	environment.environment.ambient_light_energy = 0.65
	environment.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.environment.ssao_enabled = true
	stage.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.88, 0.69)
	sun.light_energy = 1.5
	sun.rotation_degrees = Vector3(-48, 135, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	stage.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-25, -32, 0)
	fill.light_color = Color(0.68, 0.79, 1.0)
	fill.light_energy = 0.5
	stage.add_child(fill)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.mesh.size = Vector2(200, 200)
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.34, 0.31, 0.24)
	ground_material.roughness = 1.0
	ground.material_override = ground_material
	ground.position.y = -0.015
	stage.add_child(ground)
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.position = Vector3(8.7, 5.9, -10.7)
	camera.look_at(Vector3(0, 2.2, -0.3))
	camera.fov = 43
	camera.current = true
	for i in 24:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var error := image.save_png("res://previews/" + model_name + ".png")
	if error != OK:
		failure = "Cannot save preview: " + error_string(error)
	stage.queue_free()
	await process_frame
