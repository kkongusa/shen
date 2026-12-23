extends RefCounted

const Instruments = preload("res://instruments.gd")
const Hail = preload("res://hail_system.gd")
const Settings = preload("res://settings_file.gd")

var frames: Array = []
var last_instruments: Array = []
var last_clouds: Array = []
var cursor := -1
var replaying := false
var stones: Dictionary = {}


func capture(time: float, scene: Node) -> void:
	var frame := {"time": time, "hail": [], "flashes": {}}
	var instruments: Array = scene.get_node("Instruments").settings_snapshot()
	var clouds: Array = scene.get_node("Clouds").configurations.duplicate(true)
	for cloud in clouds:
		cloud.erase("midi")
	if frames.is_empty() or instruments != last_instruments:
		frame.instruments = instruments
		last_instruments = instruments
	if frames.is_empty() or clouds != last_clouds:
		frame.clouds = clouds
		last_clouds = clouds
	for stone in scene.get_node("Hail").bodies:
		var position: Vector3 = stone.global_position
		frame.hail.append([str(stone.get_instance_id()), position.x, position.y, position.z])
	for receiver in scene.get_node("Instruments").objects:
		if receiver.instrument_type != "mallet":
			continue
		var flashes := []
		for index in receiver.materials.size():
			var energy: float = receiver.materials[index].emission_energy_multiplier
			if energy > 0.0:
				flashes.append([index, energy])
		if not flashes.is_empty():
			frame.flashes[receiver.instrument_id] = flashes
	frames.append(frame)


static func validate(data: Variant, duration: float, scene: Node, settings: Dictionary) -> String:
	if not data is Array or data.size() < 2:
		return "Missing performance samples."
	var previous := -1.0
	var instrument_types := {}
	var validator := Settings.new()
	for frame in data:
		if not frame is Dictionary or not _number(frame.get("time"), 0.0, duration) or float(frame.time) <= previous:
			return "Invalid performance sample time."
		if previous < 0 and (float(frame.time) != 0.0 or not frame.has("instruments") or not frame.has("clouds")):
			return "Missing initial performance state."
		if frame.has("instruments"):
			var error := Instruments.validate_settings(frame.instruments)
			if not error.is_empty():
				return error
			instrument_types.clear()
			for instrument in frame.instruments:
				instrument_types[instrument.id] = instrument.type
		if frame.has("clouds"):
			if not frame.clouds is Array:
				return "Invalid performance clouds."
			for cloud in frame.clouds:
				if not cloud is Dictionary or cloud.has("midi"):
					return "Performance clouds must contain visual state only."
			var state := settings.duplicate()
			state.clouds = frame.clouds
			var error := validator._validate(state, scene)
			if not error.is_empty():
				return "Invalid performance clouds: " + error
		if not frame.get("hail") is Array or frame.hail.size() > Hail.MAX_HAIL:
			return "Invalid performance hail."
		var ids := {}
		for stone in frame.hail:
			if not stone is Array or stone.size() != 4 or not stone[0] is String or stone[0].is_empty() or stone[0].length() > 64 or ids.has(stone[0]):
				return "Invalid or duplicate performance hail identity."
			ids[stone[0]] = true
			for axis in range(1, 4):
				if not _number(stone[axis], -1000000.0, 1000000.0):
					return "Invalid performance hail position."
		if not frame.get("flashes") is Dictionary:
			return "Invalid performance impact visuals."
		for id in frame.flashes:
			if instrument_types.get(id) != "mallet" or not frame.flashes[id] is Array or frame.flashes[id].size() > 88:
				return "Invalid performance mallet reference."
			var notes := {}
			for flash in frame.flashes[id]:
				if not flash is Array or flash.size() != 2 or not _number(flash[0], 0, 87) or float(flash[0]) != floorf(float(flash[0])) or not _number(flash[1], 0, 1) or notes.has(int(flash[0])):
					return "Invalid performance mallet flash."
				notes[int(flash[0])] = true
		previous = float(frame.time)
	if absf(previous - duration) > 0.001:
		return "Performance samples do not span the take."
	return ""


static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= minimum and value <= maximum


func apply_at(time: float, scene: Node) -> String:
	var hail = scene.get_node("Hail")
	if not replaying:
		hail.begin_replay()
		stones.clear()
		replaying = true
	var target := maxi(cursor, 0)
	if cursor >= 0 and time < float(frames[cursor].time):
		cursor = -1
		target = 0
	while target + 1 < frames.size() and float(frames[target + 1].time) <= time:
		target += 1
	for index in range(cursor + 1, target + 1):
		var frame: Dictionary = frames[index]
		if frame.has("instruments"):
			var error: String = scene.get_node("Instruments").apply_settings(frame.instruments)
			if not error.is_empty():
				return "Cannot replay instruments: " + error
			for receiver in scene.get_node("Instruments").objects:
				receiver.set_physics_process(false)
		if frame.has("clouds"):
			scene.get_node("Clouds").apply_settings(frame.clouds)
	cursor = target
	var a: Dictionary = frames[target]
	var b: Dictionary = frames[mini(target + 1, frames.size() - 1)]
	var weight := 0.0 if a == b else clampf((time - float(a.time)) / (float(b.time) - float(a.time)), 0.0, 1.0)
	if a.has("instruments") and b.has("instruments"):
		for item in b.instruments:
			var receiver = scene.get_node("Instruments").get_instrument(item.id)
			if receiver == null or not receiver.emergence.is_active() or item.get("emergence", {}).get("state") != receiver.emergence.state:
				continue
			var previous: Dictionary = {}
			for candidate in a.instruments:
				if candidate.id == item.id:
					previous = candidate
					break
			if previous.is_empty():
				continue
			var position := Vector3(item.position[0], item.position[1], item.position[2])
			var start := Vector3(previous.position[0], previous.position[1], previous.position[2])
			receiver.global_position = start.lerp(position, weight)
			receiver.emergence.effects_time = lerpf(previous.emergence.effects_time, item.emergence.effects_time, weight)
			receiver.emergence.activity = lerpf(previous.emergence.activity, item.emergence.activity, weight)
			receiver.emergence._update_effects()
	var next_positions := {}
	for item in b.hail:
		next_positions[item[0]] = Vector3(item[1], item[2], item[3])
	var keep := {}
	for item in a.hail:
		var id: String = item[0]
		keep[id] = true
		var position := Vector3(item[1], item[2], item[3])
		if not stones.has(id):
			var stone: RigidBody3D = hail.spawn(position)
			stone.freeze = true
			stone.collision_layer = 0
			stone.collision_mask = 0
			stones[id] = stone
		stones[id].global_position = position.lerp(next_positions.get(id, position), weight)
	for id in stones.keys():
		if not keep.has(id):
			var stone: RigidBody3D = stones[id]
			hail.bodies.erase(stone)
			hail.remove_child(stone)
			stone.queue_free()
			stones.erase(id)
	for receiver in scene.get_node("Instruments").objects:
		if receiver.instrument_type == "mallet":
			for material in receiver.materials:
				material.emission_energy_multiplier = 0.0
			for flash in a.flashes.get(receiver.instrument_id, []):
				receiver.materials[int(flash[0])].emission_energy_multiplier = float(flash[1])
	return ""
