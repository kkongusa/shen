extends Node3D

signal changed
signal word_box_changed
signal launch_proximity_reached
signal launch_proximity_missed
signal show_action_result(action: String, request_id: String, error: String)

const Lettering = preload("res://swarm_font.gd")
const Profiles = preload("res://swarm_profiles.gd")
const Show = preload("res://swarm_show.gd")
const DEFAULTS := {
	"enabled": false, "profile": "firefly", "count": 500, "words": ["PEACE", "JOY"],
	"home": [0.0, 4.0, 30.0], "center": [0.0, 55.0, -70.0],
	"bounds": [100.0, 35.0, 45.0], "rotation": [0.0, 0.0, 0.0],
	"width": 80.0, "height": 22.0, "home_spread": 3.0,
	"size": 0.4, "brightness": 3.0, "blink_rate": 0.35,
	"color": [1.0, 0.65, 0.12], "color2": [0.25, 1.0, 0.55],
	"seed": 7341, "speed": 15.0, "launch": 4.0, "formation": 5.0,
	"hold": 5.0, "wander": 5.0, "return": 5.0, "loops": 1, "start": "home",
	"mode": "show", "elapsed": 0.0, "running": false, "anchor": [], "motion_version": 2, "blink_version": 2,
	"midi_cloud_id": "", "midi_trigger_distance": 20.0,
	"ensemble_conductor_id": "", "ensemble_action": "raise_then_play",
	"show": Show.DEFAULTS, "show_motion": {},
	# Seconds since the swarm last summoned the rain; negative when it has not.
	"flash_age": -1.0,
	"flash_finale": false,
}
const ENSEMBLE_ACTIONS := {"raise_then_play": "Raise then play", "raise": "Raise", "lower": "Lower"}
const RANGES := {
	"count": [32.0, 1000.0], "width": [2.0, 500.0], "height": [2.0, 200.0],
	"home_spread": [0.1, 50.0], "size": [0.05, 3.0], "brightness": [0.0, 12.0],
	"blink_rate": [0.0, 3.0],
	"seed": [0.0, 999999.0], "speed": [1.0, 100.0], "launch": [0.25, 120.0],
	"formation": [0.25, 120.0], "hold": [0.25, 120.0], "wander": [0.25, 120.0],
	"return": [0.25, 120.0], "loops": [0.0, 100.0], "elapsed": [0.0, 1000000000.0],
	"midi_trigger_distance": [1.0, 1000.0],
}
const TRANSPORT := ["enabled", "mode", "elapsed", "running", "anchor", "show_motion", "flash_age", "flash_finale"]
const APPEARANCE := ["profile", "color", "color2", "brightness", "size", "blink_rate", "blink_version"]
const ARRIVAL_SETTINGS := ["midi_cloud_id", "midi_trigger_distance", "ensemble_conductor_id", "ensemble_action"]
const FLIGHT_SPREAD := 0.22
const STAGGER := 0.08
const CLOUD_SPEED_SHARE := 0.1

var state: Dictionary = DEFAULTS.duplicate(true)
var compiled: Dictionary = {}
var phases := PackedVector3Array()
var cloud_offsets := PackedVector3Array()
var homes := PackedVector3Array()
var wander_start := PackedVector3Array()
var wander_end := PackedVector3Array()
var cycle: Array[Dictionary] = []
var word_targets: Array[PackedVector3Array] = []
var word_form_times := PackedFloat64Array()
var word_disperse_times := PackedFloat64Array()
var launch_stage: Dictionary
var return_stage: Dictionary
var cycle_duration := 0.0
var body: MultiMeshInstance3D
var lights: MultiMeshInstance3D
var material: ShaderMaterial
var rendered_profile := ""
var rendered_count := 0
var rendered_seed := -1
var paused := false
var replaying := false
# The swarm stays hidden while its word box is being dragged.
var box_editing := false
var fixed_step := false
var last_usec := 0
var proximity_armed := false
var proximity_checked_time := 0.0
var proximity_pending_completion := false
var show_controller: Node


func _ready() -> void:
	show_controller = Show.new()
	show_controller.name = "ShowController"
	add_child(show_controller)
	last_usec = Time.get_ticks_usec()
	hide()


static func _number(value: Variant, low: float, high: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= low and value <= high


static func validate(data: Variant) -> String:
	if not data is Dictionary or not data.get("enabled") is bool or not data.get("running") is bool:
		return "Invalid swarm enabled/running state."
	var show_error := Show.validate(data.get("show", Show.DEFAULTS))
	if not show_error.is_empty():
		return show_error
	if not _number(data.get("flash_age", -1.0), -1.0, 1000000000.0):
		return "Invalid swarm rain summoning time."
	if not data.get("flash_finale", false) is bool:
		return "Invalid swarm closing-message flash state."
	var motion: Variant = data.get("show_motion", {})
	if not motion is Dictionary:
		return "Invalid swarm show motion."
	if not motion.is_empty():
		if motion.get("kind") not in ["approach", "visit", "hover", "to_writing", "writing", "cue", "home"] \
				or not _number(motion.get("duration"), 0.001, 1000000000.0):
			return "Invalid swarm show motion phase."
		if motion.kind == "cue":
			var phrase_count: int = data.words.size() if data.get("words") is Array else 0
			if not str(data.get("show", Show.DEFAULTS).get("finale", "")).is_empty():
				phrase_count += 1
			if not _number(motion.get("word"), -1.0, phrase_count - 1.0) or not _number(motion.get("cloud_time"), 0.0, 1000000000.0):
				return "Invalid swarm word cue motion."
			if motion.has("from_time") and (int(motion.word) < 1 or not _number(motion.from_time, 0.0, 1000000000.0)):
				return "Invalid swarm word cue origin."
			for key in ["hold", "from_hold"]:
				if motion.has(key) and not _number(motion[key], 0.0, 1000000000.0):
					return "Invalid swarm word cue hold."
		for key in ["from", "to"]:
			if not motion.get(key) is Array or motion[key].size() != 3:
				return "Invalid swarm show motion position."
			for value in motion[key]:
				if not _number(value, -200000.0, 200000.0):
					return "Invalid swarm show motion coordinate."
		if motion.has("to_wander") and (not motion.to_wander is bool or motion.kind != "to_writing"):
			return "Invalid swarm show motion target."
		if motion.has("from_wander_time") and (motion.kind != "visit" or not _number(motion.from_wander_time, 0.0, 1000000000.0)):
			return "Invalid swarm show motion origin."
		if motion.has("cloud_time") and (motion.kind == "writing" or not _number(motion.cloud_time, 0.0, 1000000000.0)):
			return "Invalid swarm show cloud time."
	if data.get("profile") not in Profiles.PROFILES or data.get("start") not in ["home", "airborne"] or data.get("mode") not in ["show", "disperse", "return"]:
		return "Invalid swarm profile, start or transport mode."
	for key in ["motion_version", "blink_version"]:
		var version: Variant = data.get(key, 2)
		if not _number(version, 1.0, 2.0) or float(version) != floorf(float(version)):
			return "Unsupported swarm " + key
	for key in RANGES:
		var value: Variant = data.get(key, DEFAULTS[key] if key in ["blink_rate", "midi_trigger_distance"] else null)
		if not _number(value, RANGES[key][0], RANGES[key][1]):
			return "Invalid swarm " + key
	for key in ["midi_cloud_id", "ensemble_conductor_id"]:
		var id: Variant = data.get(key, "")
		if not id is String or id.length() > 64 or "\n" in id or "\r" in id:
			return "Invalid swarm arrival target: " + key
	if data.get("ensemble_action", DEFAULTS.ensemble_action) not in ENSEMBLE_ACTIONS:
		return "Invalid swarm ensemble arrival action."
	if not data.get("midi_cloud_id", "").is_empty() and not data.get("ensemble_conductor_id", "").is_empty():
		return "Choose either Cloud MIDI or an ensemble cue on arrival, not both."
	for key in ["count", "seed", "loops"]:
		if float(data[key]) != floorf(float(data[key])):
			return "Swarm %s must be an integer." % key
	for key in ["home", "center", "bounds", "rotation", "color", "color2"]:
		var limits: Array = [0.0, 1.0] if key in ["color", "color2"] else ([1.0, 500.0] if key == "bounds" else ([-180.0, 180.0] if key == "rotation" else [-100000.0, 100000.0]))
		if not data.get(key) is Array or data[key].size() != 3:
			return "Invalid swarm " + key
		for component in data[key]:
			if not _number(component, limits[0], limits[1]):
				return "Invalid swarm " + key
	if not data.get("words") is Array or data.words.is_empty() or data.words.size() > Show.MAX_PHRASES:
		return "Choose between 1 and %d swarm phrases." % Show.MAX_PHRASES
	for word in data.words:
		if not word is String or word.is_empty() or word.length() > 32:
			return "Each swarm phrase must have 1-32 characters."
		if "\n" in word or not Lettering.unsupported(word).is_empty():
			return "Swarm lettering supports uppercase A-Z, 0-9, spaces and - . ! ? : ' with | between lines."
		var lines := Lettering.lines(word)
		if lines.size() > 4:
			return "Phrase '%s' has more than 4 lines." % word
		var cells := Lettering.block(lines)
		if cells.is_empty() or cells.size() > int(data.count):
			return "Phrase '%s' needs at least %d members (and must contain visible lettering)." % [word, cells.size()]
	var finale: String = data.get("show", Show.DEFAULTS).get("finale", "")
	if not finale.is_empty():
		var finale_cells := Lettering.block(Lettering.lines(finale)).size()
		if finale_cells > int(data.count):
			return "The closing message needs at least %d members; shorten it or raise the member count." % finale_cells
	var cues: Array = data.get("show", Show.DEFAULTS).get("word_cues", [])
	if not cues.is_empty() and cues.size() != data.words.size():
		return "Give every phrase exactly one musical cue, or turn musical cues off."
	if not data.get("anchor") is Array or (data.mode == "show" and not data.anchor.is_empty()) or (data.mode != "show" and data.anchor.size() != int(data.count)):
		return "Invalid swarm transport anchor."
	for point in data.anchor:
		if not point is Array or point.size() != 3:
			return "Invalid swarm anchor point."
		for component in point:
			if not _number(component, -200000.0, 200000.0):
				return "Invalid swarm anchor coordinate."
	return ""


func _guard() -> String:
	if replaying or get_parent().get_node("OfflineExport").active:
		return "Swarm editing is unavailable during offline replay or rendering."
	if get_parent().preview_paused:
		return "Resume the preview before editing the swarm."
	return ""


func configure(values: Dictionary) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if show_controller.active:
		return "Stop the swarm show before applying its configuration."
	for key in values:
		if key not in DEFAULTS or key in TRANSPORT or key in ["motion_version", "blink_version"]:
			return "Unknown or transport-only swarm setting: " + key
	var candidate := state.duplicate(true)
	candidate.merge(values, true)
	candidate.merge({"enabled": true, "mode": "show", "elapsed": 0.0, "running": false, "anchor": [], "show_motion": {}, "motion_version": 2, "blink_version": 2}, true)
	return apply_settings(candidate)


func set_word_box(center: Vector3, degrees: Vector3, width: float, height: float) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if show_controller.active:
		return "Stop the swarm show before moving the word box."
	var candidate := state.duplicate(true)
	candidate.merge({"center": [center.x, center.y, center.z], "rotation": [degrees.x, degrees.y, degrees.z],
		"width": width, "height": height, "mode": "show", "elapsed": 0.0, "running": false, "anchor": [], "show_motion": {}}, true)
	error = validate(candidate)
	if not error.is_empty():
		return error
	box_editing = true
	error = apply_settings(candidate)
	word_box_changed.emit()
	return error


func set_parameter(key: String, value: Variant) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if key == "blink_version" or (key not in APPEARANCE and key != "enabled"):
		return "Apply the show configuration to change swarm " + key
	_advance()
	var candidate := state.duplicate(true)
	candidate[key] = value
	if key == "blink_rate":
		candidate.blink_version = 2
	error = validate(candidate)
	if not error.is_empty():
		return error
	state = candidate
	if not state.enabled:
		if show_controller.active:
			show_controller.stop("Show hidden.")
		state.running = false
		proximity_armed = false
		proximity_pending_completion = false
	render_frame()
	changed.emit()
	return ""


func apply_settings(data: Dictionary, replay: bool = false) -> String:
	var error := validate(data)
	if not error.is_empty():
		return error
	if show_controller != null and show_controller.active:
		show_controller.stop()
	state = data.duplicate(true)
	state.show = data.get("show", Show.DEFAULTS).duplicate(true)
	state.show_motion = data.get("show_motion", {}).duplicate(true) if replay else {}
	state.flash_age = float(data.get("flash_age", -1.0)) if replay else -1.0
	state.flash_finale = data.get("flash_finale", false) if replay else false
	# Older takes keep their original motion and glow; ordinary old settings upgrade.
	state.motion_version = int(data.get("motion_version", 1 if replay else 2))
	state.blink_version = int(data.get("blink_version", 1 if replay else 2))
	state.blink_rate = data.get("blink_rate", DEFAULTS.blink_rate)
	for key in ARRIVAL_SETTINGS:
		state[key] = data.get(key, DEFAULTS[key])
	proximity_armed = false
	proximity_pending_completion = false
	replaying = replay
	if not replay:
		state.running = false
	last_usec = Time.get_ticks_usec()
	render_frame()
	changed.emit()
	return ""


func _configuration() -> Dictionary:
	var result := {}
	for key in DEFAULTS:
		if key not in TRANSPORT and key not in APPEARANCE and key not in ARRIVAL_SETTINGS and key != "show":
			result[key] = state[key]
	result.finale = state.show.get("finale", "")
	result.finale_hold = state.show.get("finale_hold", Show.DEFAULTS.finale_hold)
	return result


func _vector(key: String) -> Vector3:
	return Vector3(state[key][0], state[key][1], state[key][2])


func _centroid(points: PackedVector3Array) -> Vector3:
	var center := Vector3.ZERO
	for point in points:
		center += point / float(points.size())
	return center


func _stage(kind: String, start: PackedVector3Array, end: PackedVector3Array, seconds: float, word: String = "", cloud_from: bool = false, cloud_to: bool = false) -> Dictionary:
	if state.motion_version == 1:
		var legacy_distance := 0.0
		for index in start.size():
			legacy_distance = maxf(legacy_distance, start[index].distance_to(end[index]))
		return {"kind": kind, "from": start, "to": end, "duration": maxf(seconds, legacy_distance * 1.875 / float(state.speed)), "word": word}
	var bounds := _vector("bounds")
	var radius := bounds[bounds.max_axis_index()] * 0.5
	var origin := _vector("center") if cloud_from else _centroid(start)
	var destination := _vector("center") if cloud_to else _centroid(end)
	var travel := kind in ["launch", "return"]
	var control1 := Vector3.ZERO
	var control2 := Vector3.ZERO
	var distance := 0.0
	if travel:
		var delta := destination - origin
		var side := delta.cross(Vector3.UP).normalized()
		if side.length_squared() < 0.000001:
			side = Vector3.RIGHT
		var lift := Vector3.UP * minf(Vector2(delta.x, delta.z).length() * 0.18, 25.0)
		var bend := side * minf(delta.length() * 0.1, 15.0) * sin(phases[0].x)
		control1 = origin + delta / 3.0 + lift + bend
		control2 = origin + delta * (2.0 / 3.0) + lift - bend
		var first := origin.distance_to(control1) + (1.0 - FLIGHT_SPREAD) * radius if cloud_from else 0.0
		var last := destination.distance_to(control2) + (1.0 - FLIGHT_SPREAD) * radius if cloud_to else 0.0
		for index in start.size():
			if not cloud_from:
				first = maxf(first, start[index].distance_to(control1) + FLIGHT_SPREAD * radius)
			if not cloud_to:
				last = maxf(last, end[index].distance_to(control2) + FLIGHT_SPREAD * radius)
		# A cubic Bezier's derivative stays within three times its longest control edge.
		distance = 3.0 * maxf(first, maxf(last, control1.distance_to(control2)))
	else:
		for index in start.size():
			var separation := end[index].distance_to(origin) + radius if cloud_from else (start[index].distance_to(destination) + radius if cloud_to else start[index].distance_to(end[index]))
			distance = maxf(distance, separation)
	# Quintic easing peaks at 1.875; reserve speed for cloud motion and member staggering.
	var duration := distance * 1.875 / ((1.0 - 2.0 * STAGGER) * (1.0 - CLOUD_SPEED_SHARE) * float(state.speed))
	return {"kind": kind, "from": start, "to": end, "duration": maxf(seconds, duration), "word": word,
		"cloud_from": cloud_from, "cloud_to": cloud_to, "control1": control1, "control2": control2}


func _prepare() -> void:
	var configuration := _configuration()
	if configuration == compiled:
		return
	compiled = configuration.duplicate(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(state.seed)
	phases.clear()
	homes.clear()
	for index in int(state.count):
		phases.append(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU)
		var angle := index * 2.39996323
		var radius := sqrt((float(index) + 0.5) / float(state.count)) * float(state.home_spread)
		homes.append(_vector("home") + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius))
	cloud_offsets.clear()
	var cloud_rng := RandomNumberGenerator.new()
	cloud_rng.seed = int(state.seed) ^ 0x5EED
	for index in int(state.count):
		var offset := Vector3(cloud_rng.randfn(0.0, 0.45), cloud_rng.randfn(0.0, 0.45), cloud_rng.randfn(0.0, 0.45))
		cloud_offsets.append(offset * (0.78 / sqrt(1.0 + offset.length_squared())))
	wander_start = _wander_positions(0.0)
	wander_end = _wander_positions(state.wander)
	launch_stage = _stage("launch", homes, wander_start, state.launch, "", false, true)
	return_stage = _stage("return", wander_start, homes, state["return"], "", true, false)
	cycle.clear()
	cycle_duration = 0.0
	word_targets.clear()
	word_form_times.clear()
	word_disperse_times.clear()
	var orientation := Basis.from_euler(_vector("rotation") * PI / 180.0)
	var phrases: Array = state.words.duplicate()
	var closing: String = state.show.get("finale", "")
	if not closing.is_empty():
		phrases.append(closing)
	for number in phrases.size():
		var word: String = phrases[number]
		var finale: bool = number >= state.words.size()
		var lines := Lettering.lines(word)
		var cells := Lettering.block(lines)
		var extent := Lettering.extent(lines)
		var targets := PackedVector3Array()
		var cell_size := Lettering.cell_size(lines, state.width, state.height)
		for index in int(state.count):
			var cell := index % cells.size()
			var repeat := index / cells.size()
			var repeats := 1 + (int(state.count) - 1 - cell) / cells.size()
			var radius := sqrt((float(repeat) + 0.5) / float(repeats)) * 0.33
			var offset := Vector2(cos(repeat * 2.39996323), sin(repeat * 2.39996323)) * radius
			var pixel := cells[cell] + offset + Vector2(0.5, 0.5)
			var local := Vector3(pixel.x - extent.x * 0.5, extent.y * 0.5 - pixel.y, 0.0) * cell_size
			targets.append(_vector("center") + orientation * local)
		var assigned := PackedVector3Array()
		var used := PackedByteArray()
		used.resize(targets.size())
		for index in int(state.count):
			var nearest := -1
			var distance := INF
			for target in targets.size():
				if used[target] == 0:
					var candidate := wander_end[index].distance_squared_to(targets[target])
					if candidate < distance:
						nearest = target
						distance = candidate
			used[nearest] = 1
			assigned.append(targets[nearest])
		var form := _stage("form", wander_end, assigned, state.formation, word, true, false)
		var disperse := _stage("disperse", assigned, wander_start, state.formation, "", false, true)
		# A cued word can start from the previous word as well as from the cloud.
		var form_time := float(form.duration)
		if not word_targets.is_empty():
			form_time = maxf(form_time, float(_stage("form", word_targets[-1], assigned, state.formation).duration))
		word_targets.append(assigned)
		word_form_times.append(form_time)
		word_disperse_times.append(float(disperse.duration))
		if finale:
			continue
		cycle.append({"kind": "wander", "from": wander_start, "to": wander_end, "duration": state.wander, "word": ""})
		cycle.append(form)
		form.word = _word_text(number)
		cycle.append({"kind": "hold", "from": assigned, "to": assigned, "duration": state.hold, "word": form.word})
		cycle.append(disperse)
	for stage in cycle:
		cycle_duration += float(stage.duration)


func _word_text(word: int) -> String:
	var text: String = state.words[word] if word < state.words.size() else state.show.get("finale", "")
	return " ".join(Lettering.lines(text))


func _wander_positions(time: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	var extent := _vector("bounds") * 0.5
	var center := _vector("center")
	if state.motion_version == 1:
		var rate := float(state.speed) * 0.2 / extent.length()
		for phase in phases:
			result.append(center + Vector3(sin(phase.x + time * rate * 0.7) * extent.x,
				sin(phase.y + time * rate * 0.87) * extent.y, sin(phase.z + time * rate * 0.61) * extent.z))
		return result
	# These rates keep circulation, breathing and flutter within CLOUD_SPEED_SHARE * speed.
	var clock := time * float(state.speed) * 0.07 / extent.length()
	var flow := Basis(Vector3.UP, clock * 0.2) * Basis(Vector3.RIGHT, sin(clock * 0.31) * 0.25)
	var drift := Vector3(sin(clock * 0.23), sin(clock * 0.31 + 0.8), sin(clock * 0.19 + 1.6)) * 0.05
	var flutter_size := minf(extent[extent.min_axis_index()] * 0.025, 0.6)
	var flutter_clock := time * minf(2.0, float(state.speed) * 0.015 / flutter_size)
	for index in phases.size():
		var phase := phases[index]
		var offset := cloud_offsets[index]
		var angle := clock * (0.45 + 0.2 * phase.y / TAU)
		var point := Vector3(offset.x * cos(angle) - offset.z * sin(angle), offset.y, offset.x * sin(angle) + offset.z * cos(angle))
		point.y += sin(clock * 0.8 + phase.z) * 0.04 * (1.0 - offset.length())
		var puff := 1.0 + 0.06 * sin(clock * 0.7 + phase.x) + 0.02 * sin(clock * 1.1 + phase.z)
		var flutter := Vector3(sin(flutter_clock + phase.x), sin(flutter_clock * 0.79 + phase.y), sin(flutter_clock * 1.13 + phase.z)) * flutter_size
		result.append(center + extent * (drift + flow * point * puff) + flutter)
	return result


func preview_span() -> float:
	_prepare()
	return (float(launch_stage.duration) if state.start == "home" else 0.0) + cycle_duration * maxi(1, int(state.loops)) + (float(return_stage.duration) if int(state.loops) > 0 else 0.0)


func phase_at(time: float) -> Dictionary:
	_prepare()
	if not state.get("show_motion", {}).is_empty():
		var motion: Dictionary = state.show_motion
		if motion.kind == "writing":
			return _writing_phase(time)
		if motion.kind == "cue":
			return _cue_phase(time, motion)
		return {"kind": motion.kind, "word": "", "progress": clampf(time / float(motion.duration), 0.0, 1.0)}
	var stage: Dictionary
	var remaining := maxf(0.0, time)
	if state.mode != "show":
		var anchor := PackedVector3Array()
		for point in state.anchor:
			anchor.append(Vector3(point[0], point[1], point[2]))
		stage = _stage(state.mode, anchor, homes if state.mode == "return" else wander_start, state["return"] if state.mode == "return" else state.formation, "", false, state.mode == "disperse")
		if remaining < float(stage.duration):
			return _progress(stage, remaining)
		return {"kind": "complete", "word": "", "progress": 1.0} if state.mode == "return" else {"kind": "free", "word": "", "time": remaining - float(stage.duration), "progress": 0.0}
	if state.start == "home":
		if remaining < float(launch_stage.duration):
			return _progress(launch_stage, remaining)
		remaining -= float(launch_stage.duration)
	if int(state.loops) == 0 or remaining < cycle_duration * int(state.loops):
		remaining = fmod(remaining, cycle_duration)
		for item in cycle:
			if remaining < float(item.duration):
				return _progress(item, remaining)
			remaining -= float(item.duration)
	else:
		remaining -= cycle_duration * int(state.loops)
	if remaining < float(return_stage.duration):
		return _progress(return_stage, remaining)
	return {"kind": "complete", "word": "", "progress": 1.0}


func _writing_phase(time: float) -> Dictionary:
	if time >= cycle_duration * int(state.loops):
		return {"kind": "free", "word": "", "time": time, "progress": 0.0}
	var remaining := fmod(maxf(0.0, time), cycle_duration)
	for item in cycle:
		if remaining < float(item.duration):
			return _progress(item, remaining)
		remaining -= float(item.duration)
	return {"kind": "free", "word": "", "time": time, "progress": 0.0}


func _word_times(word: int, held: float = -1.0) -> Vector3:
	_prepare()
	var formed := float(word_form_times[word])
	var released := formed + float(state.hold if word < state.words.size() else state.show.get("finale_hold", Show.DEFAULTS.finale_hold))
	if held >= 0.0:
		released = formed + held
	return Vector3(formed, released, released + float(word_disperse_times[word]))


func _cue_phase(time: float, motion: Dictionary) -> Dictionary:
	var word := int(motion.word)
	if word >= 0:
		var times := _word_times(word, float(motion.get("hold", -1.0)))
		if time < times.x:
			return {"kind": "form", "word": _word_text(word), "progress": clampf(time / times.x, 0.0, 1.0)}
		if time < times.y:
			return {"kind": "hold", "word": _word_text(word), "progress": (time - times.x) / (times.y - times.x)}
		if time < times.z:
			return {"kind": "disperse", "word": "", "progress": (time - times.y) / (times.z - times.y)}
	return {"kind": "wander", "word": "", "progress": 0.0}


func _staggered(index: int, progress: float) -> float:
	var delay := STAGGER * phases[index].x / TAU
	var settle := STAGGER * phases[index].z / TAU
	return _ease(clampf((progress - delay) / (1.0 - delay - settle), 0.0, 1.0))


# A member of a formed word, `at` seconds after that word began forming.
func _word_member(word: int, at: float, index: int, cloud: Vector3, clock: float, held: float = -1.0) -> Vector3:
	var times := _word_times(word, held)
	var target := word_targets[word][index]
	# The sway repeats every configured hold, however long the word actually stays.
	var usual := _word_times(word)
	var period := usual.y - usual.x
	var drift: float = minf(Profiles.PROFILES[state.profile].drift, float(state.speed) / (sqrt(2.0) * (0.9 + PI / period)))
	var sway := drift * pow(sin(clampf(at - times.x, 0.0, times.y - times.x) / period * PI), 2.0)
	var point := target + Vector3(sin(clock * 0.7 + phases[index].x), sin(clock * 0.9 + phases[index].y), 0.0) * sway
	if at >= times.y:
		return point.lerp(cloud, _staggered(index, (at - times.y) / (times.z - times.y)))
	return point


func _cue_positions(time: float, motion: Dictionary) -> PackedVector3Array:
	var clock := float(motion.cloud_time) + maxf(0.0, time)
	var cloud := _wander_positions(clock)
	var word := int(motion.word)
	if word < 0:
		return cloud
	var formed := _word_times(word).x
	var held := float(motion.get("hold", -1.0))
	var result := PackedVector3Array()
	for index in int(state.count):
		if time >= formed:
			result.append(_word_member(word, time, index, cloud[index], clock, held))
			continue
		var start := cloud[index]
		if motion.has("from_time"):
			start = _word_member(word - 1, float(motion.from_time), index, cloud[index], float(motion.cloud_time), float(motion.get("from_hold", -1.0)))
		result.append(start.lerp(word_targets[word][index], _staggered(index, time / formed)))
	return result


func _progress(stage: Dictionary, time: float) -> Dictionary:
	var result := stage.duplicate()
	result.progress = clampf(time / float(stage.duration), 0.0, 1.0)
	return result


func _ease(value: float) -> float:
	return value * value * value * (value * (value * 6.0 - 15.0) + 10.0)


func positions_at(time: float) -> PackedVector3Array:
	var stage := phase_at(time)
	var motion: Dictionary = state.get("show_motion", {})
	if not motion.is_empty() and motion.kind == "cue":
		return _cue_positions(time, motion)
	if not motion.is_empty() and motion.kind != "writing":
		var from := Vector3(motion.from[0], motion.from[1], motion.from[2])
		var destination := Vector3(motion.to[0], motion.to[1], motion.to[2])
		var start_cloud: PackedVector3Array = _wander_positions(float(motion.from_wander_time)) if motion.has("from_wander_time") else PackedVector3Array()
		var end_cloud: PackedVector3Array = _wander_positions(0.0) if motion.get("to_wander", false) else PackedVector3Array()
		var traveling_cloud: PackedVector3Array = _wander_positions(float(motion.cloud_time) + maxf(0.0, time)) if motion.has("cloud_time") else PackedVector3Array()
		var cloud_center := _vector("center")
		var result := PackedVector3Array()
		for index in int(state.count):
			var offset := _show_offset(index)
			var start: Vector3 = start_cloud[index] if not start_cloud.is_empty() else from + offset
			var end: Vector3 = end_cloud[index] if not end_cloud.is_empty() else destination + offset
			if not traveling_cloud.is_empty():
				var cloud_offset: Vector3 = traveling_cloud[index] - cloud_center
				if start_cloud.is_empty() and motion.kind != "approach":
					start = from + cloud_offset
				if end_cloud.is_empty() and motion.kind != "home":
					end = destination + cloud_offset
			result.append(start.lerp(end, _ease(stage.progress)))
		return result
	if stage.kind == "complete":
		return homes.duplicate()
	if state.motion_version == 1:
		return _legacy_positions(time, stage)
	if stage.kind in ["free", "wander"]:
		return _wander_positions(time)
	var result := PackedVector3Array()
	var travel: bool = stage.kind in ["launch", "return"]
	var cloud := _wander_positions(time) if stage.kind != "hold" else PackedVector3Array()
	var center := _vector("center")
	var start: PackedVector3Array = cloud if stage.get("cloud_from", false) else stage.from
	var end: PackedVector3Array = cloud if stage.get("cloud_to", false) else stage.to
	var drift: float = Profiles.PROFILES[state.profile].drift if stage.kind == "hold" else 0.0
	drift = minf(drift, float(state.speed) / (sqrt(2.0) * (0.9 + PI / float(stage.duration))))
	for index in int(state.count):
		var delay := STAGGER * phases[index].x / TAU
		var settle := STAGGER * phases[index].z / TAU
		var progress := clampf((float(stage.progress) - delay) / (1.0 - delay - settle), 0.0, 1.0)
		var weight := _ease(progress)
		var point := start[index].lerp(end[index], weight)
		if travel and progress > 0.0 and progress < 1.0:
			var offset := (cloud[index] - center) * FLIGHT_SPREAD
			var inverse := 1.0 - weight
			point = start[index] * inverse * inverse * inverse \
				+ (stage.control1 + offset) * (3.0 * inverse * inverse * weight) \
				+ (stage.control2 + offset) * (3.0 * inverse * weight * weight) \
				+ end[index] * weight * weight * weight
		point += Vector3(sin(time * 0.7 + phases[index].x), sin(time * 0.9 + phases[index].y), 0.0) * drift * pow(sin(float(stage.progress) * PI), 2.0)
		result.append(point)
	return result


func _show_offset(index: int) -> Vector3:
	var angle := index * 2.39996323
	var radius := sqrt((float(index) + 0.5) / float(state.count)) * float(state.home_spread)
	return Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)


func _legacy_positions(time: float, stage: Dictionary) -> PackedVector3Array:
	if stage.kind == "free":
		return _wander_positions(float(state.wander) * _ease(pingpong(float(stage.time) / float(state.wander), 1.0)))
	if stage.kind == "wander":
		return _wander_positions(float(state.wander) * _ease(stage.progress))
	var result := PackedVector3Array()
	var weight := _ease(stage.progress)
	var drift: float = Profiles.PROFILES[state.profile].drift if stage.kind == "hold" else 0.0
	drift = minf(drift, float(state.speed) / (sqrt(2.0) * (0.9 + PI / float(stage.duration))))
	for index in int(state.count):
		var point: Vector3 = stage.from[index].lerp(stage.to[index], weight)
		point += Vector3(sin(time * 0.7 + phases[index].x), sin(time * 0.9 + phases[index].y), 0.0) * drift * pow(sin(float(stage.progress) * PI), 2.0)
		result.append(point)
	return result


func request_show_action(action: String, request_id: String = "") -> void:
	show_action_result.emit(action, request_id, command(action))


func command(action: String) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if action not in ["start", "resume", "pause", "disperse", "return"]:
		return "Unknown swarm action: " + action
	if action == "start" and not state.show.conductor.is_empty():
		return show_controller.start()
	if show_controller.active:
		if action == "pause":
			_advance()
			state.running = false
			show_controller.pause(true)
			changed.emit()
			return ""
		if action == "resume":
			state.running = true
			last_usec = Time.get_ticks_usec()
			show_controller.pause(false)
			changed.emit()
			return ""
		show_controller.stop("Show interrupted.")
	_advance()
	_prepare()
	if action == "start":
		state.merge({"mode": "show", "elapsed": 0.0, "anchor": [], "enabled": true, "running": true}, true)
		proximity_armed = true
		proximity_checked_time = 0.0
		proximity_pending_completion = false
	elif action in ["resume", "pause"]:
		state.running = action == "resume"
		if action == "resume":
			state.enabled = true
	else:
		proximity_armed = false
		proximity_pending_completion = false
		var points := positions_at(state.elapsed)
		state.show_motion = {}
		state.anchor = []
		for point in points:
			state.anchor.append([point.x, point.y, point.z])
		state.mode = action
		state.elapsed = 0.0
		state.running = true
		state.enabled = true
	last_usec = Time.get_ticks_usec()
	render_frame()
	changed.emit()
	return ""


func preview(time: float) -> String:
	var error := _guard()
	if not error.is_empty():
		return error
	if show_controller.active:
		return "Stop the swarm show before previewing."
	if not _number(time, 0.0, preview_span()):
		return "Choose a swarm preview time within the show."
	state.merge({"enabled": true, "mode": "show", "elapsed": time, "running": false, "anchor": [], "show_motion": {}}, true)
	proximity_armed = false
	proximity_pending_completion = false
	last_usec = Time.get_ticks_usec()
	render_frame()
	changed.emit()
	return ""


func _advance() -> void:
	var now := Time.get_ticks_usec()
	if not fixed_step:
		_advance_time(float(now - last_usec) / 1000000.0)
	last_usec = now


func _advance_time(delta: float) -> void:
	if state.enabled and state.running and not paused and not replaying:
		state.elapsed = minf(1000000000.0, float(state.elapsed) + delta)
		if float(state.get("flash_age", -1.0)) >= 0.0:
			state.flash_age = minf(1000000000.0, float(state.flash_age) + delta)
		if state.get("show_motion", {}).is_empty() and phase_at(state.elapsed).kind == "complete":
			proximity_pending_completion = proximity_armed
			state.running = false


func _process(delta: float) -> void:
	if paused or replaying:
		return
	var cue_running: bool = proximity_armed and state.enabled and (state.running or proximity_pending_completion) and state.mode == "show"
	if fixed_step:
		_advance_time(delta)
	else:
		_advance()
	if cue_running:
		if not launch_proximity_reached.get_connections().is_empty() or not launch_proximity_missed.get_connections().is_empty():
			_check_launch_proximity()
		elif state.start == "airborne" or float(state.elapsed) >= float(launch_stage.duration):
			proximity_armed = false
			proximity_pending_completion = false
		else:
			proximity_checked_time = float(state.elapsed)
	if state.enabled:
		render_frame()


func _reach_launch_proximity() -> void:
	proximity_armed = false
	proximity_pending_completion = false
	launch_proximity_reached.emit()


func _check_launch_proximity() -> void:
	if state.start == "airborne":
		_reach_launch_proximity()
		return
	_prepare()
	var end := minf(float(state.elapsed), float(launch_stage.duration))
	var start := minf(proximity_checked_time, end)
	var destination := _vector("center")
	var radius := float(state.midi_trigger_distance)
	var previous := _centroid(positions_at(start))
	if previous.distance_to(destination) <= radius:
		_reach_launch_proximity()
		return
	# Subdivide delayed frames so a fast swarm cannot skip a narrow trigger region.
	var steps := mini(512, maxi(1, ceili((end - start) / 0.1)))
	for step in range(1, steps + 1):
		var time := lerpf(start, end, float(step) / float(steps))
		var current := _centroid(positions_at(time))
		var nearest := Geometry3D.get_closest_point_to_segment(destination, previous, current)
		if nearest.distance_to(destination) <= radius:
			_reach_launch_proximity()
			return
		previous = current
	proximity_checked_time = end
	if float(state.elapsed) >= float(launch_stage.duration):
		proximity_armed = false
		proximity_pending_completion = false
		launch_proximity_missed.emit()


func set_paused(value: bool) -> void:
	_advance()
	paused = value


func settings_snapshot() -> Dictionary:
	_advance()
	return state.duplicate(true)


func finale_flash_active() -> bool:
	var config: Dictionary = state.show
	var duration := float(config.get("finale_flash_seconds", config.get("rain_flash_seconds", Show.DEFAULTS.rain_flash_seconds)))
	var age := float(state.get("flash_age", -1.0))
	return state.get("flash_finale", false) and config.get("rain_flash", Show.DEFAULTS.rain_flash) \
		and age >= 0.0 and age < duration


func _build() -> void:
	body = MultiMeshInstance3D.new()
	lights = MultiMeshInstance3D.new()
	for object in [body, lights]:
		object.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		object.multimesh = MultiMesh.new()
		object.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		object.multimesh.use_custom_data = true
		add_child(object)
	var body_material := StandardMaterial3D.new()
	body_material.albedo_color = Color(0.12, 0.16, 0.2)
	body_material.metallic = 0.3
	body_material.roughness = 0.6
	body.material_override = body_material
	var quad := QuadMesh.new()
	quad.size = Vector2(3.0, 3.0)
	lights.multimesh.mesh = quad
	material = ShaderMaterial.new()
	material.shader = load("res://swarm_glow.gdshader")
	material.render_priority = 1
	lights.material_override = material


func render_frame() -> void:
	visible = state.enabled and not (box_editing and not replaying)
	if not visible:
		return
	_prepare()
	if body == null:
		_build()
	if rendered_profile != state.profile:
		body.multimesh.mesh = Profiles.mesh_for(state.profile)
		rendered_profile = state.profile
	if rendered_count != int(state.count) or rendered_seed != int(state.seed):
		for object in [body, lights]:
			object.multimesh.instance_count = int(state.count)
			for index in int(state.count):
				object.multimesh.set_instance_custom_data(index, Color(phases[index].x / TAU, float(index) / float(state.count), 0.0, 1.0))
		rendered_count = int(state.count)
		rendered_seed = int(state.seed)
	visible = phase_at(state.elapsed).kind != "complete"
	var positions := positions_at(state.elapsed)
	var next := positions_at(float(state.elapsed) + 0.04) if state.profile == "drone" else positions
	var box := AABB(positions[0], Vector3.ZERO)
	for index in positions.size():
		var velocity := next[index] - positions[index]
		var angle := atan2(-velocity.x, -velocity.z) if Vector2(velocity.x, velocity.z).length_squared() > 0.000001 else 0.0
		body.multimesh.set_instance_transform(index, Transform3D(Basis(Vector3.UP, angle).scaled(Vector3.ONE * float(state.size)), positions[index]))
		lights.multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * float(state.size)), positions[index] + Vector3.UP * float(state.size) * 0.2))
		box = box.expand(positions[index])
	body.custom_aabb = box.grow(float(state.size) * 4.0)
	lights.custom_aabb = body.custom_aabb
	var hovering: bool = state.get("show_motion", {}).get("kind", "") == "hover"
	var primary: Array = state.show.flash_color if hovering else state.color
	var secondary: Array = state.show.flash_color if hovering else state.color2
	var clock: float = state.elapsed
	var blink: bool = hovering or Profiles.PROFILES[state.profile].blink
	var rate: float = 2.0 if hovering else state.blink_rate
	var legacy: bool = not hovering and state.blink_version == 1
	var unison := -1.0
	var age := float(state.get("flash_age", -1.0))
	var config: Dictionary = state.show
	var flash_duration: float = config.get("rain_flash_seconds", Show.DEFAULTS.rain_flash_seconds)
	if state.get("flash_finale", false):
		flash_duration = config.get("finale_flash_seconds", flash_duration)
	if age >= 0.0 and config.get("rain_flash", Show.DEFAULTS.rain_flash) \
			and age < flash_duration:
		var style: String = config.get("rain_flash_style", Show.DEFAULTS.rain_flash_style)
		primary = config.get("rain_flash_color", Show.DEFAULTS.rain_flash_color)
		secondary = config.get("rain_flash_color2", Show.DEFAULTS.rain_flash_color2)
		rate = config.get("rain_flash_rate", Show.DEFAULTS.rain_flash_rate)
		clock = age
		blink = style == "twinkle"
		legacy = false
		if style == "together":
			# Each pulse of the whole swarm takes the next of the two colors.
			var beat := age * rate
			if int(beat) % 2 == 1:
				primary = secondary
			secondary = primary
			var part := fmod(beat, 1.0)
			unison = 0.08 + 0.92 * smoothstep(0.0, 0.08, part) * (1.0 - smoothstep(0.45, 0.85, part))
	material.set_shader_parameter("color", Color(primary[0], primary[1], primary[2]))
	material.set_shader_parameter("color2", Color(secondary[0], secondary[1], secondary[2]))
	material.set_shader_parameter("brightness", state.brightness)
	material.set_shader_parameter("clock", clock)
	material.set_shader_parameter("blink", blink)
	material.set_shader_parameter("blink_rate", rate)
	material.set_shader_parameter("legacy_blink", legacy)
	material.set_shader_parameter("unison", unison)
