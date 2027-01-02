extends Node3D

signal changed

const Bonfire = preload("res://bonfire.gd")
const Instruments = preload("res://instruments.gd")
const DEFAULTS := {
	"enabled": false, "position": [0.0, 0.0, 0.0], "heading": 0.0,
	"wind_multiplier": 1.0, "air_release": 0.0, "pressure": 0.0, "angle": 0.0,
	"size_multiplier": 1.0,
	"sails_locked": false,
	"closed_outlets": [],
}
const PUMP_RATE := 0.18
const LEAK_RATE := 0.012
const RELEASE_RATE := 0.18
const ROTATION_RATE := 1.8
const MIN_SIZE := 0.5
const MAX_SIZE := 4.0

var state: Dictionary = DEFAULTS.duplicate(true)
var paused := false
var replaying := false
var rotor: Node3D
var crank: Node3D
var bellows_top: MeshInstance3D
var bellows_body: MeshInstance3D
var connecting_rod: MeshInstance3D
var gauge_fill: MeshInstance3D
var wood: StandardMaterial3D
var dark_wood: StandardMaterial3D
var cloth: StandardMaterial3D
var iron: StandardMaterial3D
var gauge_material: StandardMaterial3D
var brake_lever: Node3D
var hoses := {}
var manifold: Node3D
var manifold_rail: MeshInstance3D
var outlets := {}


func _ready() -> void:
	render_frame()


static func validate(data: Variant) -> String:
	if not data is Dictionary or not data.get("enabled") is bool:
		return "Invalid windmill settings."
	if not data.get("sails_locked", false) is bool:
		return "Invalid windmill sail lock."
	if not _number(data.get("size_multiplier", 1.0), MIN_SIZE, MAX_SIZE):
		return "Invalid windmill size multiplier."
	var closed: Variant = data.get("closed_outlets", [])
	if not closed is Array or closed.size() > Instruments.MAX_INSTRUMENTS:
		return "Invalid manifold outlet valves."
	var ids := {}
	for id in closed:
		if not Instruments.valid_id(id) or ids.has(id):
			return "Invalid or duplicate manifold outlet identity."
		ids[id] = true
	if not data.get("position") is Array or data.position.size() != 3:
		return "Invalid windmill position."
	for coordinate in data.position:
		if not _number(coordinate, -1000000.0, 1000000.0):
			return "Invalid windmill position."
	var ranges := {"heading": [0.0, 360.0], "wind_multiplier": [0.0, 3.0], "air_release": [0.0, 1.0], "pressure": [0.0, 1.0], "angle": [0.0, TAU]}
	for key in ranges:
		var bounds: Array = ranges[key]
		if not _number(data.get(key), bounds[0], bounds[1]):
			return "Invalid windmill " + key
	return ""


static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= minimum and value <= maximum


func _guard() -> String:
	var app := get_parent()
	if replaying or app.get_node("OfflineExport").active:
		return "Windmill editing is unavailable during offline replay or rendering."
	if app.preview_paused:
		return "Resume the preview before editing the windmill."
	return ""


func set_parameter(key: String, value: Variant) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if key not in ["enabled", "position", "heading", "wind_multiplier", "air_release", "sails_locked", "size_multiplier"]:
		return "Unknown or read-only windmill parameter: " + key
	var candidate := state.duplicate(true)
	candidate[key] = value
	error = validate(candidate)
	if not error.is_empty():
		return error
	state = candidate
	render_frame()
	changed.emit()
	return ""


func place_ray(origin: Vector3, direction: Vector3) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var hit := Bonfire.ground_hit(get_parent(), origin, direction)
	return hit.error if hit.has("error") else place_at(hit.position)


func place_at(location: Vector3) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var hit := Bonfire.ground_position(get_parent(), location)
	if hit.has("error"):
		return hit.error
	var point: Vector3 = hit.position
	state.position = [point.x, point.y, point.z]
	state.enabled = true
	render_frame()
	changed.emit()
	return ""


func wind_strength() -> float:
	var weather = get_parent().get_node("Weather")
	var wind: Array = weather.current_look().wind if weather.enabled else [0.3, 0.1]
	return Vector2(wind[0], wind[1]).length() * float(state.wind_multiplier)


func _process(delta: float) -> void:
	if not paused and not replaying and state.enabled:
		advance(delta, wind_strength())
	render_frame()


func rotor_speed(wind: float) -> float:
	return 0.0 if state.sails_locked else wind * ROTATION_RATE


func air_demand() -> float:
	var demand := 0.0
	for receiver in get_parent().get_node("Instruments").objects:
		if receiver.instrument_type == "saxophone":
			demand += receiver.air_demand()
	return demand


func outlet_open(id: String) -> bool:
	return state.enabled and not state.closed_outlets.has(id)


func set_outlet_open(id: String, value: bool) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	var receiver = get_parent().get_node("Instruments").get_instrument(id)
	if receiver == null or receiver.instrument_type != "saxophone":
		return "The selected manifold outlet has no saxophone."
	if value:
		state.closed_outlets.erase(id)
	elif not state.closed_outlets.has(id):
		state.closed_outlets.append(id)
	receiver.refresh_pause()
	render_frame()
	changed.emit()
	return ""


func advance(delta: float, wind: float) -> void:
	var speed := rotor_speed(wind)
	state.angle = fposmod(float(state.angle) + speed * delta, TAU)
	var pressure: float = state.pressure
	var pumping := speed / ROTATION_RATE * PUMP_RATE
	state.pressure = clampf(pressure + (pumping - air_demand() - pressure * (LEAK_RATE + float(state.air_release) * RELEASE_RATE)) * delta, 0.0, 1.0)


func set_paused(value: bool) -> void:
	paused = value


func settings_snapshot() -> Dictionary:
	return state.duplicate(true)


func apply_settings(data: Dictionary, replay: bool = false) -> String:
	var error := validate(data)
	if not error.is_empty():
		return error
	state = data.duplicate(true)
	state.size_multiplier = data.get("size_multiplier", 1.0)
	state.sails_locked = data.get("sails_locked", false)
	state.closed_outlets = data.get("closed_outlets", []).duplicate()
	replaying = replay
	render_frame()
	changed.emit()
	return ""


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material


func _box(parent: Node3D, name: String, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = name
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	visual.material_override = material
	visual.position = at
	parent.add_child(visual)
	return visual


func _cylinder(parent: Node3D, name: String, radius: float, height: float, at: Vector3, material: Material) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = name
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	visual.mesh = mesh
	visual.material_override = material
	visual.position = at
	parent.add_child(visual)
	return visual


func _build() -> void:
	wood = _material(Color(0.37, 0.19, 0.085))
	dark_wood = _material(Color(0.20, 0.10, 0.045))
	cloth = _material(Color(0.86, 0.77, 0.57))
	iron = _material(Color(0.16, 0.14, 0.12))
	gauge_material = _material(Color(0.25, 0.75, 0.32))
	_box(self, "Foundation", Vector3(3.2, 0.25, 2.2), Vector3(0, 0.125, 0), dark_wood)
	for x in [-1.0, 1.0]:
		for z in [-0.65, 0.65]:
			var post := _box(self, "TowerPost", Vector3(0.22, 4.8, 0.22), Vector3(x * 0.68, 2.5, z * 0.7), wood)
			post.rotation.z = x * 0.12
	for y in [0.7, 2.5, 4.5]:
		_box(self, "Crossbeam", Vector3(2.0, 0.17, 0.18), Vector3(0, y, 0.5), dark_wood)
		_box(self, "Crossbeam", Vector3(2.0, 0.17, 0.18), Vector3(0, y, -0.5), dark_wood)
	rotor = Node3D.new()
	rotor.name = "Rotor"
	rotor.position = Vector3(0, 4.7, 0.75)
	add_child(rotor)
	for index in 4:
		var sail := Node3D.new()
		sail.rotation.z = index * PI / 2.0
		rotor.add_child(sail)
		_box(sail, "Spar", Vector3(0.16, 2.9, 0.16), Vector3(0, 1.55, 0), dark_wood)
		_box(sail, "Canvas", Vector3(0.72, 2.0, 0.07), Vector3(0.34, 1.8, 0.04), cloth)
		for y in [1.0, 1.6, 2.2, 2.8]:
			_box(sail, "SailRib", Vector3(0.76, 0.07, 0.10), Vector3(0.34, y, 0.09), wood)
	var hub := _cylinder(rotor, "Hub", 0.25, 0.32, Vector3(0, 0, 0.08), dark_wood)
	hub.rotation.x = PI / 2.0
	var shaft := _cylinder(self, "Shaft", 0.12, 1.4, Vector3(0, 4.7, 0), iron)
	shaft.rotation.x = PI / 2.0
	_box(self, "BellowsBase", Vector3(1.7, 0.18, 1.15), Vector3(2.8, 0.22, 0), dark_wood)
	bellows_body = _box(self, "BellowsLeather", Vector3(1.5, 1.0, 1.0), Vector3(2.8, 0.65, 0), cloth)
	for y in [-0.35, -0.12, 0.12, 0.35]:
		_box(bellows_body, "BellowsFold", Vector3(1.53, 0.05, 1.03), Vector3(0, y, 0), dark_wood)
	bellows_top = _box(self, "BellowsTop", Vector3(1.7, 0.16, 1.15), Vector3(2.8, 1.0, 0), wood)
	crank = Node3D.new()
	crank.name = "Crank"
	crank.position = Vector3(1.35, 1.25, 0.72)
	add_child(crank)
	var wheel := _cylinder(crank, "Wheel", 0.5, 0.12, Vector3.ZERO, dark_wood)
	wheel.rotation.x = PI / 2.0
	_box(crank, "CrankArm", Vector3(0.12, 0.88, 0.16), Vector3(0, 0, 0.09), wood)
	for side in [-1.0, 1.0]:
		var start := Vector3(side * 0.23, 4.7, 0.72)
		var end := crank.position + Vector3(side * 0.46, 0, 0)
		var belt := _box(self, "DriveBelt", Vector3(0.06, 1.0, 0.06), (start + end) * 0.5, iron)
		belt.basis = Basis(Quaternion(Vector3.UP, (end - start).normalized())) * Basis.from_scale(Vector3(1, start.distance_to(end), 1))
	connecting_rod = _box(self, "ConnectingRod", Vector3(0.1, 1.0, 0.1), Vector3.ZERO, dark_wood)
	_cylinder(self, "Reservoir", 0.7, 1.6, Vector3(4.5, 1.0, 0), wood)
	for y in [0.3, 1.0, 1.7]:
		_cylinder(self, "ReservoirBand", 0.72, 0.08, Vector3(4.5, y, 0), iron)
	var pipe := _cylinder(self, "AirPipe", 0.12, 1.4, Vector3(3.65, 0.7, 0), iron)
	pipe.rotation.z = PI / 2.0
	_box(self, "PressureGauge", Vector3(0.25, 1.1, 0.08), Vector3(4.5, 1.05, 0.72), iron)
	gauge_fill = _box(self, "Pressure", Vector3(0.14, 1.0, 0.09), Vector3(4.5, 0.55, 0.78), gauge_material)
	brake_lever = Node3D.new()
	brake_lever.name = "SailLockLever"
	brake_lever.position = Vector3(0.85, 0.85, 0.85)
	add_child(brake_lever)
	_box(brake_lever, "LeverArm", Vector3(0.10, 0.8, 0.10), Vector3(0, 0.4, 0), iron)
	_box(brake_lever, "WoodenGrip", Vector3(0.4, 0.12, 0.15), Vector3(0, 0.8, 0), wood)
	manifold = Node3D.new()
	manifold.name = "AirManifold"
	manifold.position = Vector3(4.5, 1.05, 2.0)
	add_child(manifold)
	manifold_rail = _box(manifold, "DistributionRail", Vector3(2.0, 0.22, 0.22), Vector3.ZERO, iron)
	for x in [-0.5, 0.5]:
		_box(manifold, "WoodenStand", Vector3(0.15, 1.0, 0.15), Vector3(x, -0.5, 0), wood)
	var inlet_start := Vector3(4.5, 1.6, 0.75)
	var inlet_end := manifold.position
	var inlet := _cylinder(self, "ManifoldInlet", 0.12, inlet_start.distance_to(inlet_end), (inlet_start + inlet_end) * 0.5, iron)
	inlet.basis = Basis(Quaternion(Vector3.UP, (inlet_end - inlet_start).normalized()))


func render_frame() -> void:
	visible = state.enabled
	position = Vector3(state.position[0], state.position[1], state.position[2])
	rotation.y = deg_to_rad(state.heading)
	scale = Vector3.ONE * float(state.size_multiplier)
	if not state.enabled:
		for hose in hoses.values():
			hose.hide()
	if rotor == null:
		if not state.enabled:
			return
		_build()
	var angle: float = state.angle
	rotor.rotation.z = angle
	crank.rotation.z = angle
	var top := 0.95 + 0.28 * sin(angle)
	bellows_top.position.y = top
	bellows_body.position.y = (0.31 + top) * 0.5
	bellows_body.scale.y = maxf(0.01, top - 0.31)
	var from := crank.position + Vector3(-sin(angle), cos(angle), 0) * 0.44
	var to := Vector3(2.15, top, 0.72)
	connecting_rod.position = (from + to) * 0.5
	connecting_rod.basis = Basis(Quaternion(Vector3.UP, (to - from).normalized())) * Basis.from_scale(Vector3(1, from.distance_to(to), 1))
	gauge_fill.scale.y = maxf(0.001, float(state.pressure))
	gauge_fill.position.y = 0.55 + float(state.pressure) * 0.5
	brake_lever.rotation.z = -0.65 if state.sails_locked else 0.65
	_render_hoses()


func _render_hoses() -> void:
	var instruments = get_parent().get_node("Instruments")
	var saxophones: Array[Node3D] = []
	for receiver in instruments.objects:
		if receiver.instrument_type == "saxophone":
			saxophones.append(receiver)
	manifold_rail.scale.x = maxf(1.0, saxophones.size() * 0.25)
	var present := {}
	var connected := {}
	for slot in saxophones.size():
		var receiver: Node3D = saxophones[slot]
		var id: String = receiver.instrument_id
		present[id] = true
		if not state.enabled:
			continue
		if not outlets.has(id):
			var outlet := Node3D.new()
			outlet.name = "InstrumentOutlet"
			manifold.add_child(outlet)
			var tube := _cylinder(outlet, "OutletTube", 0.09, 0.35, Vector3(0, 0, 0.175), iron)
			tube.rotation.x = PI / 2.0
			_box(outlet, "ValveHandle", Vector3(0.12, 0.1, 0.4), Vector3(0, 0.2, 0.175), wood)
			outlets[id] = outlet
		var outlet: Node3D = outlets[id]
		outlet.position = Vector3((slot - (saxophones.size() - 1) * 0.5) * 0.5, 0, 0)
		outlet.get_node("ValveHandle").rotation.y = 0.0 if outlet_open(id) else PI / 2.0
		if not receiver.enabled:
			continue
		connected[id] = true
		if not hoses.has(id):
			var hose := Node3D.new()
			hose.name = "ReservoirHose"
			# Keep plumbing out of instrument/windmill bounds used for picking and cloud fitting.
			instruments.add_child(hose)
			for index in 16:
				_cylinder(hose, "LeatherTube", 0.10, 1.0, Vector3.ZERO, dark_wood)
			hoses[id] = hose
		var hose: Node3D = hoses[id]
		hose.show()
		var start := outlet.to_global(Vector3(0, 0, 0.35))
		var end: Vector3 = receiver.air_inlet_position()
		for index in hose.get_child_count():
			var from := start.lerp(end, float(index) / 16.0) + Vector3.UP * sin(PI * float(index) / 16.0)
			var to := start.lerp(end, float(index + 1) / 16.0) + Vector3.UP * sin(PI * float(index + 1) / 16.0)
			var segment: MeshInstance3D = hose.get_child(index)
			if from.distance_squared_to(to) < 0.000001:
				segment.hide()
				continue
			segment.show()
			segment.global_position = (from + to) * 0.5
			segment.global_basis = Basis(Quaternion(Vector3.UP, (to - from).normalized())) * Basis.from_scale(Vector3(1, maxf(0.001, from.distance_to(to)), 1))
	for id in hoses.keys():
		if not connected.has(id):
			hoses[id].queue_free()
			hoses.erase(id)
	for id in outlets.keys():
		if not present.has(id):
			outlets[id].queue_free()
			outlets.erase(id)
	if not replaying:
		for id in state.closed_outlets.duplicate():
			if not present.has(id):
				state.closed_outlets.erase(id)
