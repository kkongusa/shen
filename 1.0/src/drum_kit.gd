extends "res://impact_receiver.gd"

const MeshBuilder = preload("res://drum_kit_mesh.gd")
const CYMBALS := [42, 49, 51]
const DEPTHS := {38: 0.5, 41: 1.15, 45: 0.72, 48: 0.65}
const BEATER_REST := 0.22
const BEATER_STRIKE := -0.39
const BEATER_SECONDS := 0.22
const SWING_SECONDS := 1.8
const FIRST_NOTE := 36
const LAST_NOTE := 51
const DISPLAY_SCALE := 3.3
const PIECES := {
	36: {"name": "kick", "position": Vector3(0, 0.35, 1.9), "radius": 0.42},
	38: {"name": "snare", "position": Vector3(-2.2, 2.2, 1.45), "radius": 0.75},
	41: {"name": "tom_floor", "position": Vector3(2.3, 2.0, 1.45), "radius": 0.9},
	42: {"name": "hihat", "position": Vector3(-4.2, 3.0, 1.1), "radius": 0.75},
	45: {"name": "tom_mid", "position": Vector3(1.25, 2.85, -1.65), "radius": 0.75},
	48: {"name": "tom_high", "position": Vector3(-1.25, 2.95, -1.65), "radius": 0.7},
	49: {"name": "crash", "position": Vector3(-4.0, 3.7, -2.0), "radius": 0.95},
	51: {"name": "ride", "position": Vector3(4.0, 3.6, -2.0), "radius": 1.0},
}

var samples := {}
var targets := {}
var cymbals := {}
var swings := {}
var beater: Node3D
var beater_age := BEATER_SECONDS


func _init() -> void:
	scale = Vector3.ONE * DISPLAY_SCALE


func load_samples() -> String:
	if not samples.is_empty():
		return ""
	var loaded := {}
	for note in PIECES:
		var path: String = "res://drum_kit_samples/" + PIECES[note].name + ".wav"
		if not ResourceLoader.exists(path):
			return "Drum kit recording is missing: " + path
		var stream := load(path) as AudioStreamWAV
		if stream == null:
			return "Invalid drum kit recording: " + path
		var error := AudioTail.prepare(stream)
		if not error.is_empty():
			return path + ": " + error
		loaded[note] = stream
	samples = loaded
	return ""


func set_enabled(value: bool) -> String:
	if value:
		var error := load_samples()
		if not error.is_empty():
			return error
		if targets.is_empty():
			_build()
		build_audio("ShenDrumKit", 64)
	elif emergence != null:
		emergence.cancel("Instrument disabled.")
	enabled = value
	visible = value
	refresh_hail_collisions()
	return ""


func _material(color: Color, metallic: float = 0.0, roughness: float = 0.5) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material


func _textured(size: Vector2i, pixel: Callable, metallic: float, roughness: float) -> StandardMaterial3D:
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGB8)
	for y in size.y:
		for x in size.x:
			image.set_pixel(x, y, pixel.call(x, y))
	image.generate_mipmaps()
	var material := _material(Color.WHITE, metallic, roughness)
	material.albedo_texture = ImageTexture.create_from_image(image)
	return material


func _materials() -> Dictionary:
	var random := RandomNumberGenerator.new()
	random.seed = 36
	var sparkle := _textured(Vector2i(256, 256), func(_x, _y):
		var fleck := random.randf()
		if fleck > 0.975:
			return Color(1.0, 0.72, 0.68)
		return Color(0.42, 0.015, 0.03).lerp(Color(0.75, 0.05, 0.07), fleck * fleck), 0.55, 0.22)
	sparkle.clearcoat_enabled = true
	sparkle.clearcoat_roughness = 0.08
	sparkle.uv1_scale = Vector3(0.8, 0.8, 1)
	# Rows run from the bell to the edge, giving the lathe grooves of a real cymbal.
	var grooves := []
	for y in 256:
		grooves.append(random.randf_range(0.78, 1.0))
	var brass := _textured(Vector2i(4, 256), func(_x, y):
		return Color(0.86, 0.66, 0.28) * float(grooves[y]), 0.85, 0.3)
	var black := _material(Color(0.025, 0.025, 0.03), 0.1, 0.55)
	black.set_meta("glow_scale", 0.04)
	return {
		"shell": sparkle, "brass": brass,
		"chrome": _material(Color(0.86, 0.88, 0.9), 0.95, 0.18),
		"head": _material(Color(0.84, 0.82, 0.76), 0.0, 0.8),
		"black": black,
		"felt": _material(Color(0.88, 0.85, 0.77), 0.0, 1.0),
	}


func _around(angle: float, radius: float, height: float) -> Vector3:
	return Vector3(cos(angle) * radius, height, sin(angle) * radius)


func _tripod(builder: MeshBuilder, m: Dictionary, base: Vector3, spread: float, hub: float, start := 0.0) -> void:
	for leg in 3:
		var angle := start + TAU * leg / 3.0
		var top := base + Vector3(0, hub, 0)
		var foot := base + _around(angle, spread, 0.04)
		builder.tube(self, m.chrome, top, foot, 0.028)
		builder.tube(self, m.chrome, base + Vector3(0, hub * 0.35, 0), top.lerp(foot, 0.55), 0.018)
		builder.ball(self, m.black, 0.055, foot + Vector3(0, 0.015, 0))
	builder.tube(self, m.black, base + Vector3(0, hub - 0.07, 0), base + Vector3(0, hub + 0.07, 0), 0.075)


func _drum(builder: MeshBuilder, m: Dictionary, parent: Node3D, radius: float, depth: float, lugs: int) -> void:
	builder.lathe(parent, m.shell, [Vector2(radius * 0.97, -depth), Vector2(radius * 0.97, 0.0)])
	builder.disc(parent, m.head, radius * 0.975, 0.045)
	builder.disc(parent, m.head, radius * 0.975, -depth - 0.02, Transform3D.IDENTITY, true)
	builder.ring(parent, m.chrome, radius * 0.955, radius * 1.045, -0.025, 0.075)
	builder.ring(parent, m.chrome, radius * 0.955, radius * 1.045, -depth - 0.05, -depth + 0.045)
	for i in lugs:
		var angle := TAU * (i + 0.5) / lugs
		var turn := Basis(Vector3.UP, -angle)
		var casing := minf(depth * 0.45, 0.34)
		builder.box(parent, m.chrome, Vector3(0.09, casing, 0.09), Transform3D(turn, _around(angle, radius * 0.99, -depth * 0.5)))
		for end in [0.0, -depth]:
			var near := -depth * 0.5 + (casing * 0.5 if end == 0.0 else -casing * 0.5)
			builder.tube(parent, m.chrome, _around(angle, radius * 1.015, near), _around(angle, radius * 1.015, end), 0.018)


func _cymbal(builder: MeshBuilder, m: Dictionary, parent: Node3D, radius: float, height: float, flipped := false) -> void:
	# Edge, bow and raised bell, with a separate underside so both faces are lit.
	var top := [Vector2(1.0, 0.0), Vector2(0.72, 0.028), Vector2(0.45, 0.043), Vector2(0.27, 0.052), Vector2(0.21, 0.095), Vector2(0.13, 0.12), Vector2(0.0, 0.128)]
	var upper: Array = top.map(func(p): return Vector2(p.x * radius, p.y))
	var lower: Array = top.map(func(p): return Vector2(p.x * radius, p.y - 0.016))
	lower.reverse()
	var at := Transform3D(Basis(Vector3.RIGHT, PI if flipped else 0.0), Vector3(0, height, 0))
	builder.lathe(parent, m.brass, upper, at, true, 64)
	builder.lathe(parent, m.brass, lower, at, true, 64)
	builder.ring(parent, m.brass, radius - 0.012, radius, -0.016, 0.0, at)


func _build_kick(builder: MeshBuilder, m: Dictionary) -> void:
	# The shell lies along Z: the player's batter head is +Z and the printed head faces the audience.
	var lay := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 1.2, 0))
	builder.lathe(self, m.shell, [Vector2(1.08, -0.95), Vector2(1.08, 0.65)], lay, false, 64)
	builder.disc(self, m.head, 1.07, 0.655, lay)
	builder.disc(self, m.black, 1.07, -0.955, lay, true)
	for z in [-0.98, 0.61]:
		builder.ring(self, m.shell, 1.04, 1.14, z, z + 0.09, lay)
		builder.ring(self, m.chrome, 1.14, 1.15, z + 0.02, z + 0.07, lay)
	for i in 10:
		var angle := TAU * (i + 0.5) / 10.0
		for side in [[-0.55, -0.92], [0.25, 0.62]]:
			var lug := Vector3(cos(angle) * 1.12, 1.2 + sin(angle) * 1.12, side[0])
			builder.box(self, m.chrome, Vector3(0.1, 0.1, 0.24), Transform3D(Basis(Vector3.BACK, angle), lug))
			builder.tube(self, m.chrome, lug, Vector3(lug.x * 1.015, 1.2 + (lug.y - 1.2) * 1.015, side[1]), 0.02)
	for side in [-1.0, 1.0]:
		var foot := Vector3(side * 1.55, 0.05, -1.15)
		builder.tube(self, m.chrome, Vector3(side * 0.98, 0.75, -0.62), foot, 0.04)
		builder.ball(self, m.black, 0.07, foot)
	for line in [["HAILSTONE", 1.45, 150], ["VIBES", 0.98, 210]]:
		var label := Label3D.new()
		label.text = line[0]
		label.font_size = line[2]
		label.pixel_size = 0.0016
		label.outline_size = 0
		label.shaded = true
		label.double_sided = false
		label.modulate = Color(0.93, 0.9, 0.82)
		label.position = Vector3(0, line[1], -0.972)
		label.rotation.y = PI
		add_child(label)


func _build_pedal(builder: MeshBuilder, m: Dictionary, body: Node3D) -> void:
	# The round footboard is the hail target.
	builder.lathe(body, m.chrome, [Vector2(0, -0.05), Vector2(0.42, -0.05), Vector2(0.42, 0.05), Vector2(0, 0.05)])
	builder.disc(body, m.black, 0.3, 0.056)
	builder.ring(body, m.chrome, 0.06, 0.09, 0.05, 0.062)
	builder.box(self, m.black, Vector3(0.66, 0.07, 1.55), Transform3D(Basis(), Vector3(0, 0.045, 1.55)))
	builder.tube(self, m.chrome, Vector3(0, 0.1, 2.15), Vector3(0, 0.31, 1.9), 0.07)
	for side in [-0.27, 0.27]:
		builder.tube(self, m.chrome, Vector3(side, 0.05, 1.05), Vector3(side, 0.78, 1.05), 0.045)
	builder.tube(self, m.chrome, Vector3(-0.34, 0.7, 1.05), Vector3(0.34, 0.7, 1.05), 0.035)
	builder.tube(self, m.black, Vector3(0, 0.33, 1.5), Vector3(0, 0.72, 1.1), 0.028)
	beater = Node3D.new()
	beater.position = Vector3(0, 0.7, 1.05)
	beater.rotation.x = BEATER_REST
	add_child(beater)
	builder.tube(beater, m.chrome, Vector3.ZERO, Vector3(0, 0.65, 0), 0.025)
	builder.ball(beater, m.felt, 0.13, Vector3(0, 0.65, 0))


func _build_stands(builder: MeshBuilder, m: Dictionary) -> void:
	var snare: Vector3 = PIECES[38].position
	var snare_base := Vector3(snare.x, 0, snare.z)
	_tripod(builder, m, snare_base, 0.62, 0.7, 0.4)
	builder.tube(self, m.chrome, snare_base + Vector3(0, 0.7, 0), snare + Vector3(0, -0.72, 0), 0.04)
	for arm in 3:
		var angle := TAU * arm / 3.0
		var elbow := snare + _around(angle, PIECES[38].radius * 1.08, -0.58)
		builder.tube(self, m.chrome, snare + Vector3(0, -0.72, 0), elbow, 0.028)
		builder.tube(self, m.black, elbow, elbow + Vector3(0, 0.2, 0), 0.04)
	var floor_tom: Vector3 = PIECES[41].position
	for leg in 3:
		var angle := TAU * leg / 3.0 + 0.5
		var clamp_at := floor_tom + _around(angle, PIECES[41].radius * 1.08, -0.55)
		var foot := Vector3(floor_tom.x, 0.05, floor_tom.z) + _around(angle, PIECES[41].radius * 1.22, 0.0)
		builder.tube(self, m.chrome, clamp_at + Vector3(0, 0.2, 0), clamp_at, 0.04)
		builder.tube(self, m.chrome, clamp_at, foot, 0.035)
		builder.ball(self, m.black, 0.07, foot)
		builder.ball(self, m.black, 0.075, clamp_at)
	for side in [-1.0, 1.0]:
		var note := 48 if side < 0.0 else 45
		var tom: Vector3 = PIECES[note].position
		var root_at := Vector3(side * 0.22, 2.26, -0.55)
		var knee := Vector3(side * 0.28, 2.55, -1.5)
		builder.tube(self, m.chrome, root_at, knee, 0.055)
		builder.tube(self, m.chrome, knee, Vector3(tom.x - side * PIECES[note].radius * 0.98, 2.55, tom.z), 0.045)
		builder.ball(self, m.black, 0.09, root_at)
		builder.ball(self, m.black, 0.08, knee)
	for note in [49, 51]:
		var cymbal: Vector3 = PIECES[note].position
		var side: float = signf(cymbal.x)
		var base := Vector3(cymbal.x + side * 0.22, 0, cymbal.z - 0.22)
		var joint := base + Vector3(0, cymbal.y - 0.75, 0)
		_tripod(builder, m, base, 0.62, 0.8, 0.9)
		builder.tube(self, m.chrome, base + Vector3(0, 0.8, 0), base + Vector3(0, 2.0, 0), 0.045)
		builder.tube(self, m.chrome, base + Vector3(0, 2.0, 0), joint, 0.032)
		builder.ball(self, m.black, 0.06, joint)
		builder.tube(self, m.chrome, joint, cymbal + Vector3(0, -0.04, 0), 0.028)
		builder.tube(self, m.chrome, joint, joint + (joint - cymbal).normalized() * 0.3, 0.028)
		builder.ball(self, m.black, 0.05, joint + (joint - cymbal).normalized() * 0.3)
	var hat: Vector3 = PIECES[42].position
	var hat_base := Vector3(hat.x, 0, hat.z)
	_tripod(builder, m, hat_base, 0.6, 0.85, 0.2)
	builder.tube(self, m.chrome, hat_base + Vector3(0, 0.85, 0), hat + Vector3(0, -0.24, 0), 0.045)
	builder.tube(self, m.chrome, hat + Vector3(0, -0.24, 0), hat + Vector3(0, 0.3, 0), 0.018)
	builder.box(self, m.black, Vector3(0.3, 0.06, 0.85), Transform3D(Basis(Vector3.RIGHT, 0.2), hat_base + Vector3(0, 0.14, 0.72)))
	builder.tube(self, m.chrome, hat_base + Vector3(0, 0.05, 1.12), hat_base + Vector3(0, 0.05, 0), 0.025)


func _build_throne(builder: MeshBuilder, m: Dictionary) -> void:
	# Offset from the pedal so the kick's footboard stays visible.
	var base := Vector3(-0.85, 0, 2.7)
	_tripod(builder, m, base, 0.3, 0.55, 0.5)
	builder.tube(self, m.chrome, base + Vector3(0, 0.55, 0), base + Vector3(0, 1.12, 0), 0.05)
	builder.lathe(self, m.black, [Vector2(0, 1.1), Vector2(0.3, 1.1), Vector2(0.3, 1.2), Vector2(0.27, 1.23), Vector2(0, 1.23)], Transform3D(Basis(), base))
	builder.ring(self, m.chrome, 0.295, 0.31, 1.12, 1.15, Transform3D(Basis(), base))


func _build() -> void:
	var m := _materials()
	var builder := MeshBuilder.new()
	_build_kick(builder, m)
	_build_stands(builder, m)
	_build_throne(builder, m)
	for note in PIECES:
		var piece: Dictionary = PIECES[note]
		var center: Vector3 = piece.position
		var radius: float = piece.radius
		var body := StaticBody3D.new()
		body.collision_mask = HailSystem.HAIL_LAYER
		body.position = center
		body.set_meta("hail_receiver", self)
		body.set_meta("bar_index", note)
		body.set_meta("kit_note", note)
		add_child(body)
		var shape := CollisionShape3D.new()
		var disk := CylinderShape3D.new()
		disk.radius = radius
		disk.height = 0.1
		shape.shape = disk
		body.add_child(shape)
		targets[note] = body
		if note == 36:
			_build_pedal(builder, m, body)
		elif note in CYMBALS:
			var cymbal := Node3D.new()
			body.add_child(cymbal)
			cymbals[note] = cymbal
			_cymbal(builder, m, cymbal, radius, 0.0)
			builder.tube(cymbal, m.felt, Vector3(0, 0.12, 0), Vector3(0, 0.16, 0), 0.09)
			builder.tube(cymbal, m.chrome, Vector3(0, 0.16, 0), Vector3(0, 0.24, 0), 0.035)
			if note == 42:
				_cymbal(builder, m, body, radius, -0.17, true)
		else:
			_drum(builder, m, body, radius, DEPTHS[note], 10 if note == 38 else 8)
	builder.commit()


func play_impact_event(sample: Dictionary, location: Vector3, emitter: Node, midi: bool, speed: float, velocity: int) -> bool:
	if not super(sample, location, emitter, midi, speed, velocity):
		return false
	# Live hail and take replay both arrive here, so renders animate too.
	for note in samples:
		if samples[note] != sample.stream:
			continue
		if note == 36:
			beater_age = 0.0
		elif cymbals.has(note):
			swings[note] = {"age": 0.0, "amount": (0.035 if note == 42 else 0.11) * clampf(speed / 9.0, 0.35, 1.0)}
	return true


func _process(delta: float) -> void:
	if beater == null or paused:
		return
	if beater_age < BEATER_SECONDS:
		beater_age = minf(beater_age + delta, BEATER_SECONDS)
		# Quick strike into the head, then a slower return.
		var ratio := beater_age / BEATER_SECONDS
		var strike := ratio / 0.2 if ratio < 0.2 else 1.0 - (ratio - 0.2) / 0.8
		beater.rotation.x = lerpf(BEATER_REST, BEATER_STRIKE, strike)
	for note in swings.keys():
		var swing: Dictionary = swings[note]
		swing.age += delta
		if swing.age >= SWING_SECONDS:
			cymbals[note].rotation = Vector3.ZERO
			swings.erase(note)
			continue
		var tilt: float = swing.amount * sin(swing.age * 11.0) * exp(-swing.age * 2.2)
		cymbals[note].rotation = Vector3(tilt, 0, tilt * 0.4)


func launch_points() -> Dictionary:
	var points := {}
	for note in PIECES:
		var point: Vector3 = PIECES[note].position
		point.y += 0.05
		points[note] = to_global(point) + Vector3.UP * (HailSystem.RADIUS - 0.01)
	return points


func playable_surfaces() -> Dictionary:
	return targets.duplicate()


func hail_placement(clearance: float) -> Vector3:
	return to_global(Vector3(0, 3.85, 0)) + Vector3.UP * (HailSystem.RADIUS + clearance)


func drop(indices: Array[int] = []) -> String:
	if not enabled:
		return "Enable this drum kit before dropping hail."
	if emergence != null and not emergence.is_playable():
		return "Finish raising the instrument before dropping hail."
	var note := indices[0] if not indices.is_empty() and PIECES.has(indices[0]) else 36
	var location: Vector3 = launch_points()[note] + Vector3.UP * drop_height
	var locations: Array[Vector3] = [location]
	return hail_system.drop(locations)


func focus_camera(_index: int = -1, _source_cloud: Node3D = null) -> void:
	var target := to_global(Vector3(0, 1.8, 0))
	camera.global_position = target + global_basis * Vector3(0, 0.8, 1).normalized() * 18.0
	camera.look_at(target, Vector3.UP)


func receive_hail(body: Node, stone: RigidBody3D, speed: float, velocity: int) -> int:
	var note: int = body.get_meta("kit_note")
	play_impact({"stream": samples[note]}, stone.global_position, stone, speed, velocity)
	impact_played.emit(note, speed)
	return note
