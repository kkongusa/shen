extends RefCounted

const Instruments = preload("res://instruments.gd")
const Hail = preload("res://hail_system.gd")
const Settings = preload("res://settings_file.gd")
const Bonfire = preload("res://bonfire.gd")
const Windmill = preload("res://windmill.gd")
const Swarm = preload("res://swarm.gd")
const Torches = preload("res://torches.gd")

var frames: Array = []
var last_instruments: Array = []
var last_clouds: Array = []
var last_rain_clouds: Array = []
var cursor := -1
var replaying := false
var stones: Dictionary = {}
var impacts: Array = []
var impact_cursor := 0
var last_hits: Dictionary = {}
var impact_by_hail: Dictionary = {}
var last_time := -1.0
var last_bonfire: Dictionary = {}
var bonfire_anchor: Dictionary = {}
var bonfire_time := 0.0
var last_swarm: Dictionary = {}
var swarm_anchor: Dictionary = {}
var swarm_time := 0.0
var last_torches: Array = []
var torches_anchor: Array = []
var torches_time := 0.0
var replay_rain_clouds: Array = []
var last_fireworks_running := false
var last_windmill_enabled := false


func capture(time: float, scene: Node) -> void:
	if not frames.is_empty() and time <= float(frames.back().time):
		return
	var frame := {"time": time, "hail": [], "flashes": {}, "pianos": {}}
	var windmill: Dictionary = scene.windmill.settings_snapshot()
	if frames.is_empty() or windmill.enabled or last_windmill_enabled:
		frame.windmill = windmill
	last_windmill_enabled = windmill.enabled
	var fire: Dictionary = scene.bonfire.settings_snapshot()
	var configuration := fire.duplicate(true)
	configuration.erase("clock")
	if frames.is_empty() or configuration != last_bonfire:
		frame.bonfire = fire
		last_bonfire = configuration
	var torches: Array = scene.torches.settings_snapshot()
	var torch_configuration := torches.duplicate(true)
	for torch in torch_configuration:
		torch.erase("clock")
	if frames.is_empty() or torch_configuration != last_torches:
		frame.torches = torches
		last_torches = torch_configuration
	var swarm: Dictionary = scene.swarm.settings_snapshot()
	var swarm_configuration := swarm.duplicate(true)
	swarm_configuration.erase("elapsed")
	if frames.is_empty() or swarm_configuration != last_swarm:
		frame.swarm = swarm
		last_swarm = swarm_configuration
	var fireworks = scene.get_node("Fireworks")
	if frames.is_empty() or fireworks.running or last_fireworks_running:
		frame.fireworks = {"running": fireworks.running, "clock": fireworks.clock}
	last_fireworks_running = fireworks.running
	var instruments: Array = scene.get_node("Instruments").settings_snapshot()
	var clouds: Array = scene.get_node("Clouds").configurations.duplicate(true)
	for cloud in clouds:
		cloud.erase("midi")
		cloud.erase("conductor")
	if frames.is_empty() or instruments != last_instruments:
		frame.instruments = instruments
		last_instruments = instruments
	if frames.is_empty() or clouds != last_clouds:
		frame.clouds = clouds
		last_clouds = clouds
	var rain_clouds: Array = scene.get_node("Clouds").raining_cloud_ids()
	if frames.is_empty() or rain_clouds != last_rain_clouds:
		frame.rain_clouds = rain_clouds
		last_rain_clouds = rain_clouds
	for stone in scene.get_node("Hail").bodies:
		var position: Vector3 = stone.global_position
		frame.hail.append([stone.get_meta("launch_id"), position.x, position.y, position.z])
	var comets: Array = scene.get_node("Hail").comet_snapshot()
	if not comets.is_empty():
		frame.comets = comets
	for receiver in scene.get_node("Instruments").objects:
		if receiver.instrument_type == "saxophone":
			if receiver.key_pressed:
				if not frame.has("saxophones"):
					frame.saxophones = {}
				frame.saxophones[receiver.instrument_id] = receiver.active_note
			continue
		if receiver.instrument_type == "piano":
			var poses := []
			for index in receiver.actions.size():
				var action: Node3D = receiver.actions[index]
				var key_angle: float = action.key.rotation.x
				var hammer_angle: float = action.hammer.rotation.x
				if absf(key_angle) > 0.0001 or absf(hammer_angle) > 0.0001:
					poses.append([index, key_angle, hammer_angle])
			if not poses.is_empty():
				frame.pianos[receiver.instrument_id] = poses
			continue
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
	var cloud_ids := {}
	var active_rain: Array = []
	var validator := Settings.new()
	for frame in data:
		if not frame is Dictionary or not _number(frame.get("time"), 0.0, duration) or float(frame.time) <= previous:
			return "Invalid performance sample time."
		if previous < 0 and (float(frame.time) != 0.0 or not frame.has("instruments") or not frame.has("clouds")):
			return "Missing initial performance state."
		if frame.has("bonfire"):
			if not data[0].has("bonfire"):
				return "Missing initial bonfire performance state."
			var error := Bonfire.validate(frame.bonfire)
			if not error.is_empty():
				return error
		if frame.has("windmill"):
			if not data[0].has("windmill"):
				return "Missing initial windmill performance state."
			var error := Windmill.validate(frame.windmill)
			if not error.is_empty():
				return error
		if frame.has("swarm"):
			if not data[0].has("swarm"):
				return "Missing initial swarm performance state."
			var error := Swarm.validate(frame.swarm)
			if not error.is_empty():
				return error
		if frame.has("fireworks"):
			if not data[0].has("fireworks") or not frame.fireworks is Dictionary \
					or not frame.fireworks.get("running") is bool \
					or not _number(frame.fireworks.get("clock"), -120.0, 1000000000.0):
				return "Invalid fireworks performance state."
		if frame.has("torches"):
			if not data[0].has("torches"):
				return "Missing initial torch performance state."
			var error := Torches.validate(frame.torches)
			if not error.is_empty():
				return error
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
				if not cloud is Dictionary or cloud.has("midi") or cloud.has("conductor"):
					return "Performance clouds must contain visual state only."
			var state := settings.duplicate()
			state.clouds = frame.clouds
			var error := validator._validate(state, scene)
			if not error.is_empty():
				return "Invalid performance clouds: " + error
			cloud_ids.clear()
			for cloud in frame.clouds:
				if cloud.has("id"):
					cloud_ids[cloud.id] = true
		if frame.has("rain_clouds"):
			if not data[0].has("rain_clouds") or not frame.rain_clouds is Array or frame.rain_clouds.size() > cloud_ids.size():
				return "Invalid performance cloud rain state."
			active_rain = frame.rain_clouds
		var seen_rain := {}
		for id in active_rain:
			if not id is String or not cloud_ids.has(id) or seen_rain.has(id):
				return "Invalid performance cloud rain reference."
			seen_rain[id] = true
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
		if not frame.get("comets", []) is Array:
			return "Invalid performance comet list."
		var comet_ids := {}
		for comet in frame.get("comets", []):
			if not comet is Array or comet.size() != 8 or not comet[0] is String or comet[0].is_empty() or comet[0].length() > 64 or comet_ids.has(comet[0]):
				return "Invalid or duplicate performance comet identity."
			comet_ids[comet[0]] = true
			for axis in range(1, 4):
				if not _number(comet[axis], -1000000.0, 1000000.0):
					return "Invalid performance comet position."
			for axis in range(4, 7):
				if not _number(comet[axis], -1.0, 1.0):
					return "Invalid performance comet direction."
			if not is_equal_approx(Vector3(comet[4], comet[5], comet[6]).length(), 1.0) \
					or not _number(comet[7], 0.0, Hail.MAX_COMET_DURATION * Hail.COMET_METERS_PER_SECOND) or float(comet[7]) <= 0.0:
				return "Invalid performance comet direction or length."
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
		if not frame.get("pianos", {}) is Dictionary:
			return "Invalid performance piano state."
		for id in frame.get("pianos", {}):
			var poses: Variant = frame.pianos[id]
			if instrument_types.get(id) != "piano" or not poses is Array or poses.size() > 88:
				return "Invalid performance piano reference."
			var notes := {}
			for pose in poses:
				if not pose is Array or pose.size() != 3 or not _number(pose[0], 0, 87) or float(pose[0]) != floorf(float(pose[0])) or notes.has(int(pose[0])) or not _number(pose[1], -PI, PI) or not _number(pose[2], -PI, PI):
					return "Invalid performance piano action."
				notes[int(pose[0])] = true
		if not frame.get("saxophones", {}) is Dictionary:
			return "Invalid performance saxophone state."
		for id in frame.get("saxophones", {}):
			var note: Variant = frame.saxophones[id]
			var valid_note: bool = note if note is bool else _number(note, Instruments.Saxophone.FIRST_NOTE, Instruments.Saxophone.LAST_NOTE) and float(note) == floorf(float(note))
			if instrument_types.get(id) != "saxophone" or not valid_note:
				return "Invalid performance saxophone reference or key state."
		previous = float(frame.time)
	if absf(previous - duration) > 0.001:
		return "Performance samples do not span the take."
	return ""


static func validate_impacts(data: Variant, duration: float, frames_data: Array) -> String:
	if not data is Array:
		return "Missing performance impact events."
	var receivers := {"water": "water"}
	for frame in frames_data:
		for receiver in frame.get("instruments", []):
			receivers[receiver.id] = receiver.type
	var previous := -1.0
	var seen := {}
	for event in data:
		if not event is Dictionary or not _number(event.get("time"), 0.0, duration) or float(event.time) < previous:
			return "Invalid performance impact time."
		if not event.get("hail") is String or event.hail.is_empty() or event.hail.length() > 64 or seen.has(event.hail):
			return "Invalid or duplicate performance impact identity."
		if not event.get("receiver") is String or not receivers.has(event.receiver) or event.get("type") != receivers[event.receiver]:
			return "Invalid performance impact receiver."
		var limits: Array = {"mallet": [21, 108], "piano": [21, 108], "drum": [35, 35], "drum_kit": [36, 51], "saxophone": [Instruments.Saxophone.FIRST_NOTE, Instruments.Saxophone.LAST_NOTE], "water": [-1, -1]}[event.type]
		if not _number(event.get("note"), limits[0], limits[1]) or float(event.note) != floorf(float(event.note)):
			return "Invalid performance impact note."
		if event.type == "drum_kit" and not Instruments.DrumKit.PIECES.has(int(event.note)):
			return "Invalid drum kit impact note."
		if not _number(event.get("velocity"), 1, 127) or float(event.velocity) != floorf(float(event.velocity)) or not _number(event.get("speed"), 0.2, 1000000.0):
			return "Invalid performance impact strength."
		if not event.get("position") is Array or event.position.size() != 3:
			return "Invalid performance impact position."
		for coordinate in event.position:
			if not _number(coordinate, -1000000.0, 1000000.0):
				return "Invalid performance impact position."
		seen[event.hail] = true
		previous = float(event.time)
	return ""


static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= minimum and value <= maximum


func apply_at(time: float, scene: Node) -> String:
	var hail = scene.get_node("Hail")
	if not replaying:
		hail.begin_replay()
		stones.clear()
		for event in impacts:
			impact_by_hail[event.hail] = event
		replaying = true
	var target := maxi(cursor, 0)
	if cursor >= 0 and time < float(frames[cursor].time):
		cursor = -1
		target = 0
	while target + 1 < frames.size() and float(frames[target + 1].time) <= time:
		target += 1
	for index in range(cursor + 1, target + 1):
		var frame: Dictionary = frames[index]
		if frame.has("bonfire"):
			var error: String = scene.bonfire.apply_settings(frame.bonfire, true)
			if not error.is_empty():
				return error
			bonfire_anchor = frame.bonfire
			bonfire_time = frame.time
		if frame.has("windmill"):
			var error: String = scene.windmill.apply_settings(frame.windmill, true)
			if not error.is_empty():
				return error
		if frame.has("swarm"):
			var error: String = scene.swarm.apply_settings(frame.swarm, true)
			if not error.is_empty():
				return error
			swarm_anchor = frame.swarm
			swarm_time = frame.time
		if frame.has("torches"):
			var error: String = scene.torches.apply_settings(frame.torches, true)
			if not error.is_empty():
				return error
			torches_anchor = frame.torches
			torches_time = frame.time
		if frame.has("instruments"):
			var error: String = scene.get_node("Instruments").apply_settings(frame.instruments)
			if not error.is_empty():
				return "Cannot replay instruments: " + error
			for receiver in scene.get_node("Instruments").objects:
				receiver.set_physics_process(false)
				if receiver.instrument_type == "piano":
					receiver.refresh_pause()
		if frame.has("clouds"):
			scene.get_node("Clouds").apply_settings(frame.clouds)
		if frame.has("rain_clouds"):
			replay_rain_clouds = frame.rain_clouds
	cursor = target
	scene.get_node("Clouds").set_replay_rain(replay_rain_clouds)
	if not bonfire_anchor.is_empty():
		scene.bonfire.state.clock = minf(1000000000.0, float(bonfire_anchor.clock) + maxf(0.0, time - bonfire_time))
	if not swarm_anchor.is_empty():
		scene.swarm.state.elapsed = minf(1000000000.0, float(swarm_anchor.elapsed) + (maxf(0.0, time - swarm_time) if swarm_anchor.running else 0.0))
	for item in torches_anchor:
		var torch = scene.torches.get_torch(item.id)
		torch.state.clock = minf(1000000000.0, float(item.clock) + (maxf(0.0, time - torches_time) if item.enabled else 0.0))
	var a: Dictionary = frames[target]
	var b: Dictionary = frames[mini(target + 1, frames.size() - 1)]
	var weight := 0.0 if a == b else clampf((time - float(a.time)) / (float(b.time) - float(a.time)), 0.0, 1.0)
	if a.has("windmill") and b.has("windmill") and a.windmill.enabled and b.windmill.enabled:
		scene.windmill.state.pressure = lerpf(float(a.windmill.pressure), float(b.windmill.pressure), weight)
		scene.windmill.state.angle = fposmod(lerp_angle(float(a.windmill.angle), float(b.windmill.angle), weight), TAU)
		scene.windmill.render_frame()
	var firework_state: Dictionary = a.get("fireworks", {"running": false})
	if firework_state.running and b.has("fireworks") and b.fireworks.running:
		firework_state = firework_state.duplicate()
		firework_state.clock = lerpf(float(a.fireworks.clock), float(b.fireworks.clock), weight)
	scene.get_node("Fireworks").replay_at(scene.swarm.state.show.get("fireworks", scene.get_node("Fireworks").DEFAULTS), firework_state)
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
		keep[item[0]] = true
	for id in stones.keys():
		if not keep.has(id):
			hail.release(stones[id])
			stones.erase(id)
	for item in a.hail:
		var id: String = item[0]
		var position := Vector3(item[1], item[2], item[3])
		if not stones.has(id):
			var stone: RigidBody3D = hail.spawn(position)
			stone.freeze = true
			stone.collision_layer = 0
			stone.collision_mask = 0
			stones[id] = stone
		var destination: Vector3 = next_positions.get(id, position)
		var event: Dictionary = impact_by_hail.get(id, {})
		if not event.is_empty() and event.time > a.time and event.time < b.time:
			var contact := Vector3(event.position[0], event.position[1], event.position[2])
			if time < event.time:
				position = position.lerp(contact, clampf((time - a.time) / (event.time - a.time), 0.0, 1.0))
			else:
				position = contact.lerp(destination, clampf((time - event.time) / (b.time - event.time), 0.0, 1.0))
			stones[id].global_position = position
		else:
			stones[id].global_position = position.lerp(destination, weight)
	var next_comets := {}
	for item in b.get("comets", []):
		next_comets[item[0]] = item
	var replay_comets := []
	for item in a.get("comets", []):
		var next: Array = next_comets.get(item[0], item)
		var position := Vector3(item[1], item[2], item[3]).lerp(Vector3(next[1], next[2], next[3]), weight)
		var direction := Vector3(item[4], item[5], item[6])
		var length := lerpf(float(item[7]), float(next[7]), weight)
		replay_comets.append([item[0], position.x, position.y, position.z, direction.x, direction.y, direction.z, length])
	hail.replay_comet_snapshot(replay_comets)
	for receiver in scene.get_node("Instruments").objects:
		if receiver.instrument_type == "saxophone":
			var note: Variant = a.get("saxophones", {}).get(receiver.instrument_id, false)
			if note is bool:
				receiver.set_key_visual(note)
			else:
				receiver.set_key_visual(true, int(note))
		if receiver.instrument_type == "piano":
			var before := {}
			var after := {}
			for pose in a.get("pianos", {}).get(receiver.instrument_id, []):
				before[int(pose[0])] = pose
			for pose in b.get("pianos", {}).get(receiver.instrument_id, []):
				after[int(pose[0])] = pose
			for index in receiver.actions.size():
				var initial: Array = before.get(index, [index, 0.0, 0.0])
				var final: Array = after.get(index, [index, 0.0, 0.0])
				receiver.actions[index].key.rotation.x = lerp_angle(float(initial[1]), float(final[1]), weight)
				receiver.actions[index].hammer.rotation.x = lerp_angle(float(initial[2]), float(final[2]), weight)
		if receiver.instrument_type == "mallet":
			for material in receiver.materials:
				material.emission_energy_multiplier = 0.0
			for flash in a.flashes.get(receiver.instrument_id, []):
				receiver.materials[int(flash[0])].emission_energy_multiplier = float(flash[1])
	if time < last_time:
		impact_cursor = 0
		last_hits.clear()
	while impact_cursor < impacts.size() and float(impacts[impact_cursor].time) <= time:
		var event: Dictionary = impacts[impact_cursor]
		if event.type == "mallet":
			last_hits[[event.receiver, int(event.note) - 21]] = float(event.time)
		impact_cursor += 1
	for hit in last_hits:
		var receiver = scene.get_node("Instruments").get_instrument(hit[0])
		if receiver != null and receiver.instrument_type == "mallet":
			var material: StandardMaterial3D = receiver.materials[hit[1]]
			# Retain sampled decay if live physics ran slower than the recording clock.
			material.emission_energy_multiplier = maxf(material.emission_energy_multiplier, maxf(0.0, 0.22 - (time - last_hits[hit])) * 4.0)
	last_time = time
	return ""
