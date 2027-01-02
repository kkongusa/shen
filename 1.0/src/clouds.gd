extends Node3D

signal changed
signal playback_changed

const CLOUD_SHADER = preload("res://cloud.gdshader")
const RAIN_SHADER = preload("res://cloud_rain.gdshader")
const RainAudio = preload("res://rain_audio.gd")
const PreferencesFile = preload("res://preferences_file.gd")
const Xylophone = preload("res://xylophone.gd")
const MidiHail = preload("res://midi_hail.gd")
const CloudConductor = preload("res://cloud_conductor.gd")
const ModelBounds = preload("res://island_asset_catalog.gd")
const FIGURINES := {"buddha_conductor": {"name": "Buddha conductor", "file": "res://figurines/buddha_conductor.glb"}}
const FIGURINE_DEFAULTS := {
	"asset": "none", "height": 10.0, "heading": 0.0, "offset_y": 0.0,
	"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0],
}
const MAX_CLOUDS := 16
const MAX_FOOTPRINT_SIZE := 360.0
const MAX_HEIGHT := 80.0
const MAX_CANOPY_MANUAL_HEIGHT := 2000000.0
const MAX_RAIN_DROPS := PreferencesFile.MAX_CLOUD_RAIN_DROPS
const MAX_RAIN_FALL := 200.0
const ALIGNMENT_KEYS := ["position", "rotation", "size", "rain_canopy", "natural_canopy", "canopy_manual_height_offset"]
const RAIN_DEFAULTS := {"enabled": false, "intensity": 50.0, "clock": 0.0, "sound": false, "volume": 0.4, "idle_canopy": false,
	"color": [0.55, 0.82, 0.92], "opacity": 0.4, "max_drops": PreferencesFile.DEFAULTS.cloud_rain_max_drops}
const NUMBER_RANGES := {
	"density": [0.05, 3.0], "light_energy": [0.0, 16.0],
	"light_range": [1.0, 120.0], "seed": [0.0, 999999.0],
}

var configurations: Array[Dictionary] = []
var objects: Array[Node3D] = []
var emitters: Array[Node] = []
var canopy_lanes: Array[Node] = []
var conductors: Array[Node] = []
var restore_errors: Array[String] = []
var rain: Dictionary = RAIN_DEFAULTS.duplicate()
var rain_audio := RainAudio.new()
var replay_rain_clouds := {}
var canopy_refit_due := 0
var pending_instrument_refits := {}


func auto_adjust_enabled() -> bool:
	return get_parent().general_settings.values.auto_adjust_instrument_clouds


func request_instrument_refit(id: String) -> void:
	if auto_adjust_enabled():
		pending_instrument_refits[id] = {"due": Time.get_ticks_msec() + 250, "waiting": ""}


func instrument_cloud_indices(id: String) -> Array[int]:
	var result: Array[int] = []
	var canopies := {}
	for conductor in conductors:
		if not conductor.enabled:
			continue
		for route in conductor.routes:
			if route.get("instrument_id", "").is_empty():
				continue
			canopies[route.cloud_id] = true
			var index := find_cloud_index(route.cloud_id)
			if route.instrument_id == id and index >= 0 and not result.has(index):
				result.append(index)
	for index in configurations.size():
		if not conductors[index].enabled and not canopies.has(configurations[index].id) \
				and not configurations[index].get("rain_canopy", false) and emitters[index].target_id == id:
			result.append(index)
	return result


func instrument_refit_error(receiver: Node3D) -> String:
	var scene := get_parent()
	if scene.ensemble_preview_active or scene.preview_paused or scene.auto_flight.active or scene.take_capture.active \
			or scene.offline_export.active or scene.get_node("Hail").replaying or scene.recorder.state != scene.recorder.State.IDLE:
		return "Finish preview, flight, capture, recording, replay or export before auto-adjusting linked clouds."
	if receiver.emergence.is_active():
		return "Finish the instrument's emergence before auto-adjusting its clouds."
	var indices := instrument_cloud_indices(receiver.instrument_id)
	for conductor in conductors:
		if conductor.enabled and (conductor.active or conductor.ensemble_cue_pending) \
				and conductor.routes.any(func(route): return indices.has(find_cloud_index(route.cloud_id))):
			return "Stop the instrument's ensemble or pending cue before auto-adjusting its clouds."
		if conductor.enabled:
			for route in conductor.routes:
				if not indices.has(find_cloud_index(route.cloud_id)):
					continue
				var member: Node3D = conductor.route_instrument(route)
				if is_instance_valid(member) and member.emergence.is_active():
					return "Finish emergence of all instruments sharing the canopy before auto-adjusting it."
	for index in indices:
		if emitters[index].active or is_instance_valid(emitters[index].conductor_owner) or canopy_busy(objects[index]):
			return "Stop the instrument's cloud or ensemble playback before auto-adjusting its clouds."
	return ""


func adjust_instrument_clouds(receiver: Node3D, force: bool = false) -> String:
	pending_instrument_refits.erase(receiver.instrument_id)
	if not auto_adjust_enabled() and not force:
		return ""
	var error := instrument_refit_error(receiver)
	if not error.is_empty():
		return error
	var canopy_plans: Array = []
	var canopy_indices := {}
	for conductor in conductors:
		if not conductor.enabled or not conductor.routes.any(func(route): return route.get("instrument_id", "") == receiver.instrument_id):
			continue
		var plan: Dictionary = conductor.canopy_plan()
		if plan.has("error"):
			return plan.error
		var groups := {}
		for index in plan.groups:
			if plan.groups[index].maps.has(receiver.instrument_id):
				error = _alignment_position_error(plan.groups[index].position)
				if not error.is_empty():
					return error
				if force:
					for points in plan.groups[index].maps.values():
						error = _refit_hail_error(emitters[index], points, plan.groups[index], true)
						if not error.is_empty():
							return error
				groups[index] = plan.groups[index]
				canopy_indices[index] = true
		canopy_plans.append({"conductor": conductor, "plan": {"groups": groups}})
	var ordinary_plans: Array = []
	var scale: float = get_parent().general_settings.values.cloud_footprint_percent / 100.0
	for index in instrument_cloud_indices(receiver.instrument_id):
		if canopy_indices.has(index):
			continue
		var score: Node = emitters[index]
		var plan: Dictionary = score.instrument_fit_plan(false, scale, score.keep_current_size)
		if plan.has("error"):
			return plan.error
		error = _alignment_position_error(plan.transform.origin)
		if not error.is_empty():
			return error
		if force:
			error = _refit_hail_error(score, receiver.launch_points(), plan, false)
			if not error.is_empty():
				return error
		ordinary_plans.append({"score": score, "plan": plan})
	for item in ordinary_plans:
		item.score.aimed_trajectories = false
		item.score.apply_instrument_fit(item.plan)
	for item in canopy_plans:
		item.conductor.fit_canopies(item.plan)
	return ""


func _refit_hail_error(score: Node, points: Dictionary, plan: Dictionary, canopy: bool) -> String:
	var fitted := plan if canopy else {"size": plan.size, "position": plan.transform.origin, "basis": plan.transform.basis}
	var origin: Vector3 = Vector3.ZERO if canopy else plan.calibration_origin
	var basis: Basis = Basis.IDENTITY if canopy else plan.transform.basis
	var trajectories: Dictionary = score.physics.plan(points, score.cloud, 1.0 / Engine.physics_ticks_per_second,
		ProjectSettings.get_setting("physics/3d/default_gravity", 9.8), origin, false, basis, canopy, fitted)
	return trajectories.get("error", "")


func _alignment_position_error(location: Vector3) -> String:
	var local := to_local(location)
	if not local.is_finite() or local != local.clamp(Vector3.ONE * -1000000.0, Vector3.ONE * 1000000.0):
		return "An auto-adjusted cloud would exceed the world bounds. Move the instrument inward or disable auto-adjust."
	return ""


func instrument_cloud_snapshot(id: String) -> Dictionary:
	var result := {}
	for index in instrument_cloud_indices(id):
		var geometry := {}
		for key in ALIGNMENT_KEYS:
			if configurations[index].has(key):
				geometry[key] = configurations[index][key].duplicate() if configurations[index][key] is Array else configurations[index][key]
		var score: Node = emitters[index]
		result[configurations[index].id] = {"node": objects[index], "geometry": geometry, "target": score.target_id,
			"map": score.launch_map.duplicate(true), "origin": score.launch_origin, "basis": score.launch_basis,
			"centered": score.fit_centered, "aimed": score.aimed_trajectories}
	return result


func restore_instrument_clouds(snapshot: Dictionary) -> String:
	for id in snapshot:
		var index := find_cloud_index(id)
		if index < 0 or objects[index] != snapshot[id].node or emitters[index].target_id != snapshot[id].target:
			return "A linked cloud was removed, replaced or retargeted; its alignment cannot be restored."
	for id in snapshot:
		var index := find_cloud_index(id)
		var saved: Dictionary = snapshot[id]
		for key in ALIGNMENT_KEYS:
			if saved.geometry.has(key):
				configurations[index][key] = saved.geometry[key].duplicate() if saved.geometry[key] is Array else saved.geometry[key]
			else:
				configurations[index].erase(key)
		update_cloud(index)
		var score: Node = emitters[index]
		score.fit_centered = saved.centered
		score.aimed_trajectories = saved.aimed
		score.apply_calibration({"map": saved.map.duplicate(true), "origin": saved.origin, "basis": saved.basis})
	return ""


func _adjust_pending_instruments() -> void:
	if not auto_adjust_enabled():
		pending_instrument_refits.clear()
		return
	for id in pending_instrument_refits.keys():
		if Time.get_ticks_msec() < pending_instrument_refits[id].due:
			continue
		var receiver: Node3D = get_node("../Instruments").get_instrument(id)
		if receiver == null or not receiver.enabled or instrument_cloud_indices(id).is_empty():
			pending_instrument_refits.erase(id)
			continue
		var blocker := instrument_refit_error(receiver)
		if blocker.is_empty() and not receiver.emergence.is_playable():
			blocker = "Finish raising the instrument before refitting its launch map."
		if not blocker.is_empty():
			if pending_instrument_refits[id].waiting != blocker:
				get_parent().status.text = "Cloud auto-adjust pending for %s: %s" % [receiver.instrument_label, blocker]
				pending_instrument_refits[id].waiting = blocker
			continue
		var error := adjust_instrument_clouds(receiver)
		if not error.is_empty():
			var message := "Cloud auto-adjust for %s: %s" % [receiver.instrument_label, error]
			get_parent().status.text = message
			push_warning(message)


func request_canopy_refit() -> void:
	canopy_refit_due = Time.get_ticks_msec() + 250


func take_restore_errors() -> String:
	var result := "\n".join(restore_errors)
	restore_errors.clear()
	return result


func target(id: String) -> Node3D:
	return get_parent().get_node("WaterReceiver") if id == "water" else get_node("../Instruments").get_instrument(id)


func find_cloud_index(id: String) -> int:
	for index in configurations.size():
		if configurations[index].id == id:
			return index
	return -1


func conductor_for(cloud: Node3D) -> Node:
	var index := objects.find(cloud)
	return conductors[index] if index >= 0 and index < conductors.size() else null


func any_active() -> bool:
	for conductor in conductors:
		if conductor.active:
			return true
	for emitter in emitters:
		if emitter.active:
			return true
	return false


func stop_all() -> void:
	for conductor in conductors:
		conductor.stop()
	for emitter in emitters:
		emitter.stop()


func raining_cloud_ids() -> Array:
	var result := []
	for index in emitters.size():
		if objects[index].visible and _rain_cued(index):
			result.append(configurations[index].id)
	return result


func _rain_cued(index: int) -> bool:
	if rain.idle_canopy and configurations[index].get("rain_canopy", false):
		return true
	if emitters[index].active and not emitters[index].paused:
		return true
	return canopy_lanes.any(func(lane): return lane.cloud == objects[index] and lane.active and not lane.paused)


func canopy_busy(cloud: Node3D) -> bool:
	return canopy_lanes.any(func(lane): return lane.cloud == cloud and is_instance_valid(lane.conductor_owner))


func create_canopy_lane(index: int, target_id: String) -> Node:
	var lane := MidiHail.new()
	lane.cloud = objects[index]
	lane.manager = self
	lane.target_id = target_id
	lane.canopy_lane = true
	lane.ignore_velocity = emitters[index].ignore_velocity
	lane.cloud.add_child(lane)
	canopy_lanes.append(lane)
	lane.status_changed.connect(func():
		var current := objects.find(lane.cloud)
		if current >= 0:
			_update_rain(objects[current], configurations[current])
	)
	return lane


func remove_canopy_lane(lane: Node) -> void:
	lane.stop()
	canopy_lanes.erase(lane)
	lane.queue_free()


func create_cloud() -> int:
	if objects.size() >= MAX_CLOUDS:
		return -1
	var camera: Camera3D = get_parent().ocean.get_node("Camera")
	var location := camera.global_position - camera.global_basis.z * 30.0
	location.y = maxf(location.y, get_parent().ocean.get_node("Water").global_position.y + 8.0)
	var next_seed := 1
	for configuration in configurations:
		next_seed = maxi(next_seed, int(configuration.seed) + 1)
	var default_size := Vector3(Xylophone.KEYBOARD_WIDTH * 1.2, 12.0, Xylophone.keyboard_depth() * 1.2)
	var midi := MidiHail.DEFAULTS.duplicate(true)
	var instruments = get_node("../Instruments")
	for receiver in instruments.objects:
		if midi.target.is_empty() or receiver.enabled:
			midi.target = receiver.instrument_id
		if receiver.enabled:
			break
	return _append({
		"position": [location.x, location.y, location.z],
		"rotation": [0.0, 0.0, 0.0],
		"size": [default_size.x, default_size.y, default_size.z],
		"density": 0.6, "seed": next_seed % 1000000,
		"light_color": [1.0, 0.87, 0.68], "light_energy": 2.0, "light_range": 24.0,
		"midi": midi,
	})


func _append(configuration: Dictionary) -> int:
	var cloud := Node3D.new()
	cloud.name = "Cloud"
	add_child(cloud, true)
	var volume := MeshInstance3D.new()
	volume.name = "Volume"
	volume.mesh = BoxMesh.new()
	volume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = CLOUD_SHADER
	volume.material_override = material
	cloud.add_child(volume)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.omni_attenuation = 1.5
	cloud.add_child(light)
	var data := configuration.duplicate(true)
	data.figurine = data.get("figurine", FIGURINE_DEFAULTS).duplicate(true)
	data.figurine.merge(FIGURINE_DEFAULTS.duplicate(true), false)
	if not data.has("id"):
		data.id = ResourceUID.id_to_text(ResourceUID.create_id())
	configurations.append(data)
	objects.append(cloud)
	var emitter := MidiHail.new()
	emitter.cloud = cloud
	emitter.manager = self
	cloud.add_child(emitter)
	emitters.append(emitter)
	var conductor := CloudConductor.new()
	conductor.cloud = cloud
	conductor.manager = self
	cloud.add_child(conductor)
	conductors.append(conductor)
	var error := emitter.apply_settings(data.get("midi", MidiHail.DEFAULTS))
	if not error.is_empty():
		restore_errors.append("Cloud %d MIDI: %s" % [objects.size(), error])
		get_parent().get_node("Controls/Panel/Layout/Status").text = "Cloud MIDI: " + error
	error = conductor.apply_settings(data.get("conductor", CloudConductor.DEFAULTS))
	if not error.is_empty():
		restore_errors.append("Cloud %d conductor: %s" % [objects.size(), error])
		get_parent().get_node("Controls/Panel/Layout/Status").text = "Cloud conductor: " + error
	conductor.status_changed.connect(func(): playback_changed.emit())
	emitter.status_changed.connect(func():
		var index := emitters.find(emitter)
		if index >= 0:
			_update_rain(objects[index], configurations[index])
		playback_changed.emit()
	)
	update_cloud(objects.size() - 1)
	return objects.size() - 1


static func canopy_render_size(core: Vector3, natural: bool) -> Vector3:
	if not natural:
		return core
	# Keep the fitted launch rectangle within the dense central lobe, not the wispy skirt.
	var width := core.x * 2.9
	var depth := core.z * 2.9
	return Vector3(width, maxf(core.y, minf(90.0, sqrt(width * depth) * 0.24)), depth)


func update_cloud(index: int) -> void:
	var data: Dictionary = configurations[index]
	var cloud: Node3D = objects[index]
	cloud.visible = data.get("visible", true)
	cloud.position = Vector3(data.position[0], data.position[1], data.position[2])
	var angles: Array = data.get("rotation", [0.0, 0.0, 0.0])
	cloud.rotation = Vector3(angles[0], angles[1], angles[2])
	var volume: MeshInstance3D = cloud.get_node("Volume")
	volume.mesh.size = canopy_render_size(Vector3(data.size[0], data.size[1], data.size[2]), data.get("natural_canopy", false))
	volume.material_override.set_shader_parameter("cloud_size", volume.mesh.size)
	volume.material_override.set_shader_parameter("rain_canopy", data.get("rain_canopy", false))
	volume.material_override.set_shader_parameter("natural_canopy", data.get("natural_canopy", false))
	var color := Color(data.light_color[0], data.light_color[1], data.light_color[2])
	for field in ["density", "seed", "light_energy", "light_range"]:
		volume.material_override.set_shader_parameter(field, data[field])
	volume.material_override.set_shader_parameter("light_color", color)
	var light: OmniLight3D = cloud.get_node("Light")
	light.light_color = color
	light.light_energy = data.light_energy
	light.omni_range = data.light_range
	_update_lighting(volume.material_override)
	_update_rain(cloud, data)
	var figurine_error := _apply_figurine(cloud, data.figurine)
	if not figurine_error.is_empty():
		var message := "Cloud %d figurine: %s" % [index + 1, figurine_error]
		restore_errors.append(message)
		get_parent().get_node("Controls/Panel/Layout/Status").text = message
		push_error(message)
	var emitter = emitters[index]
	if emitter.active and emitter.geometry() != emitter.source_geometry:
		emitter.stop("MIDI stopped: source cloud geometry changed. Restart playback.")
	changed.emit()


static func validate_figurine(value: Variant) -> String:
	if not value is Dictionary or not value.get("asset") is String or (value.asset != "none" and not FIGURINES.has(value.asset)):
		return "Invalid cloud figurine asset."
	for key in ["height", "heading", "offset_y"]:
		var number: Variant = value.get(key)
		var limits: Array = {"height": [1.0, 80.0], "heading": [-180.0, 180.0], "offset_y": [-40.0, 40.0]}[key]
		if not (number is int or number is float) or not is_finite(float(number)) or number < limits[0] or number > limits[1]:
			return "Invalid cloud figurine " + key + "."
	for key in ["position", "rotation"]:
		var vector: Variant = value.get(key, [0.0, 0.0, 0.0])
		if not vector is Array or vector.size() != 3:
			return "Invalid cloud figurine " + key + "."
		var limit := 1000.0 if key == "position" else 180.0
		for number in vector:
			if not (number is int or number is float) or not is_finite(float(number)) or absf(float(number)) > limit:
				return "Invalid cloud figurine " + key + "."
	return ""


func set_figurine(index: int, value: Dictionary) -> String:
	if index < 0 or index >= objects.size():
		return "Select a cloud before choosing a figurine."
	if emitters[index].active or is_instance_valid(emitters[index].conductor_owner) or conductors[index].active:
		return "Stop this cloud's playback before changing its figurine."
	var error := _apply_figurine(objects[index], value)
	if not error.is_empty():
		return error
	configurations[index].figurine = FIGURINE_DEFAULTS.duplicate(true)
	configurations[index].figurine.merge(value.duplicate(true), true)
	changed.emit()
	return ""


func _apply_figurine(cloud: Node3D, value: Dictionary) -> String:
	var error := validate_figurine(value)
	if not error.is_empty():
		return error
	var figurine: Node3D = cloud.get_node_or_null("Figurine")
	if value.asset == "none":
		if figurine != null:
			cloud.remove_child(figurine)
			figurine.queue_free()
		return ""
	if figurine == null or figurine.get_meta("asset") != value.asset:
		var resource: Resource = load(FIGURINES[value.asset].file)
		if not resource is PackedScene:
			return "Could not load the selected figurine model."
		var model: Node = resource.instantiate()
		if not model is Node3D:
			model.free()
			return "The figurine model is not a 3D scene."
		var replacement := Node3D.new()
		replacement.name = "Figurine"
		replacement.add_child(model)
		var bounds := ModelBounds.model_bounds(replacement)
		if bounds.size.y <= 0.0 or not bounds.size.is_finite():
			replacement.free()
			return "The figurine model has invalid bounds."
		replacement.set_meta("asset", value.asset)
		replacement.set_meta("bounds", bounds)
		if figurine != null:
			cloud.remove_child(figurine)
			figurine.queue_free()
		cloud.add_child(replacement)
		figurine = replacement
	var bounds: AABB = figurine.get_meta("bounds")
	var factor := float(value.height) / bounds.size.y
	var angles: Array = value.get("rotation", [0.0, 0.0, 0.0])
	var rotation := Vector3(angles[0], angles[1], angles[2]) * PI / 180.0
	rotation.y += deg_to_rad(value.heading)
	figurine.basis = Basis.from_euler(rotation).scaled(Vector3.ONE * factor)
	var seat: float = cloud.get_node("Volume").mesh.size.y * 0.25 + float(value.offset_y)
	var offset: Array = value.get("position", [0.0, 0.0, 0.0])
	figurine.position = Vector3(offset[0], seat + offset[1], offset[2]) - figurine.basis * Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	return ""


func _update_lighting(material: ShaderMaterial) -> void:
	var ocean: Node3D = get_parent().ocean
	var sun: DirectionalLight3D = ocean.get_node("Sun")
	var water: Node3D = ocean.get_node("Water")
	material.set_shader_parameter("ocean_enabled", water.is_visible_in_tree())
	material.set_shader_parameter("ocean_level", water.global_position.y)
	material.set_shader_parameter("sun_direction", sun.global_basis.z.normalized())
	material.set_shader_parameter("sun_color", sun.light_color)
	material.set_shader_parameter("sun_energy", sun.light_energy if sun.visible else 0.0)
	material.set_shader_parameter("ambient_color", ocean.get_node("Environment").environment.fog_light_color.lightened(0.35))


func _process(delta: float) -> void:
	_adjust_pending_instruments()
	if canopy_refit_due > 0 and Time.get_ticks_msec() >= canopy_refit_due:
		var scene = get_parent()
		if not any_active() and not scene.ensemble_preview_active and not scene.auto_flight.active and not scene.take_capture.active and not scene.offline_export.active and not scene.get_node("Hail").replaying:
			canopy_refit_due = 0
			var assigned := {}
			for conductor in conductors:
				if not conductor.enabled:
					continue
				for route in conductor.routes:
					if not route.get("instrument_id", "").is_empty():
						assigned[route.cloud_id] = true
				var plan: Dictionary = conductor.canopy_plan()
				if plan.has("error"):
					conductor._status(plan.error)
					scene.status.text = plan.error
				else:
					conductor.fit_canopies(plan)
			for index in configurations.size():
				var data: Dictionary = configurations[index]
				if data.get("rain_canopy", false) and not assigned.has(data.id):
					data.erase("rain_canopy")
					data.erase("natural_canopy")
					update_cloud(index)
	if rain.enabled and not get_parent().preview_paused and not get_parent().get_node("Hail").replaying:
		rain.clock = fposmod(rain.clock + delta, 86400.0)
	for cloud in objects:
		_update_lighting(cloud.get_node("Volume").material_override)
		if rain.enabled:
			_update_rain_clock(cloud)


func _physics_process(delta: float) -> void:
	var scene := get_parent()
	if scene.preview_paused and scene.general_settings.values.pause_audio:
		return
	# Faithful replay uses the audio already captured in the take.
	var audible: bool = rain.enabled and rain.sound and not scene.get_node("Hail").replaying and not raining_cloud_ids().is_empty()
	rain_audio.update(delta, audible, rain.intensity, rain.volume)


static func validate_rain(value: Variant) -> String:
	if not value is Dictionary or not value.get("enabled") is bool:
		return "Invalid cloud rain enabled setting."
	for key in ["intensity", "clock"]:
		var number: Variant = value.get(key)
		var limits: Array = [1.0, 100.0] if key == "intensity" else [0.0, 86400.0]
		if not (number is int or number is float) or not is_finite(float(number)) or number < limits[0] or number > limits[1]:
			return "Invalid cloud rain " + key + "."
	if not value.get("sound", false) is bool or not value.get("idle_canopy", false) is bool:
		return "Invalid cloud rain sound or idle canopy setting."
	var volume: Variant = value.get("volume", RAIN_DEFAULTS.volume)
	if not (volume is float or volume is int) or not is_finite(float(volume)) or volume < 0.0 or volume > 1.0:
		return "Invalid cloud rain volume."
	var opacity: Variant = value.get("opacity", RAIN_DEFAULTS.opacity)
	if not (opacity is float or opacity is int) or not is_finite(float(opacity)) or opacity < 0.0 or opacity > 1.0:
		return "Invalid cloud rain opacity."
	if not PreferencesFile.valid_color(value.get("color", RAIN_DEFAULTS.color)):
		return "Invalid cloud rain color."
	var max_drops: Variant = value.get("max_drops", RAIN_DEFAULTS.max_drops)
	if not (max_drops is int or max_drops is float) or not is_finite(float(max_drops)) \
			or max_drops < 1 or max_drops > MAX_RAIN_DROPS or float(max_drops) != floorf(float(max_drops)):
		return "Invalid cloud rain drop limit."
	return ""


func apply_rain(value: Dictionary) -> void:
	rain = value.duplicate()
	rain.merge(RAIN_DEFAULTS, false)
	if rain.enabled and rain.sound:
		rain_audio.prepare(self)
	for index in objects.size():
		_update_rain(objects[index], configurations[index])


func set_rain_time(value: float) -> void:
	rain.clock = fposmod(value, 86400.0)
	if rain.enabled:
		for cloud in objects:
			_update_rain_clock(cloud)


func set_replay_rain(ids: Array) -> void:
	var selected := {}
	for id in ids:
		selected[id] = true
	if selected == replay_rain_clouds:
		return
	replay_rain_clouds = selected
	for index in objects.size():
		_update_rain(objects[index], configurations[index])


func _update_rain(cloud: Node3D, data: Dictionary) -> void:
	var drops: MultiMeshInstance3D = cloud.get_node_or_null("Rain")
	var cloud_index := objects.find(cloud)
	var hailing: bool = replay_rain_clouds.has(data.id) if get_parent().get_node("Hail").replaying else (cloud_index >= 0 and _rain_cued(cloud_index))
	if not rain.enabled or not hailing:
		if drops != null:
			cloud.remove_child(drops)
			drops.queue_free()
		return
	var size: Vector3 = cloud.get_node("Volume").mesh.size
	var water: Node3D = get_parent().ocean.get_node("Water")
	var vertical_extent := cloud.global_basis.transposed().y.abs().dot(size * 0.5)
	var height := clampf(cloud.global_position.y + vertical_extent - water.global_position.y, 1.0, MAX_RAIN_FALL)
	var lifetime := (sqrt(25.0 + 19.6 * height) - 5.0) / 9.8
	var density := lerpf(0.04, 0.8, (float(rain.intensity) - 1.0) / 99.0)
	var budget := ceili(float(rain.max_drops) * density / 0.8)
	var count := clampi(ceili(size.x * size.z * density * lifetime), 1, budget)
	if drops == null:
		drops = MultiMeshInstance3D.new()
		drops.name = "Rain"
		drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mesh := SphereMesh.new()
		mesh.radius = 0.018
		mesh.height = 0.1
		mesh.radial_segments = 8
		mesh.rings = 4
		var material := ShaderMaterial.new()
		material.shader = RAIN_SHADER
		drops.material_override = material
		drops.multimesh = MultiMesh.new()
		drops.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		drops.multimesh.mesh = mesh
		cloud.add_child(drops)
	var fall := cloud.global_basis.inverse() * (Vector3.DOWN * height)
	var half_size := size * 0.5 + Vector3.ONE
	drops.custom_aabb = AABB(-half_size, half_size * 2.0).merge(AABB(fall - half_size, half_size * 2.0))
	if drops.multimesh.instance_count != count:
		drops.multimesh.instance_count = count
		for index in count:
			drops.multimesh.set_instance_transform(index, Transform3D.IDENTITY)
	var material: ShaderMaterial = drops.material_override
	material.set_shader_parameter("cloud_size", size)
	material.set_shader_parameter("rain_lifetime", lifetime)
	material.set_shader_parameter("rain_seed", data.seed)
	material.set_shader_parameter("natural_canopy", data.get("natural_canopy", false))
	material.set_shader_parameter("rain_color", Vector3(rain.color[0], rain.color[1], rain.color[2]))
	material.set_shader_parameter("rain_opacity", rain.opacity)
	_update_rain_clock(cloud)


func _update_rain_clock(cloud: Node3D) -> void:
	var drops: MultiMeshInstance3D = cloud.get_node_or_null("Rain")
	if drops == null:
		return
	var water: Node3D = get_parent().ocean.get_node("Water")
	var material: ShaderMaterial = drops.material_override
	material.set_shader_parameter("rain_time", rain.clock)
	material.set_shader_parameter("ocean_enabled", water.is_visible_in_tree())
	material.set_shader_parameter("ocean_level", water.global_position.y)


func visibility_locked() -> bool:
	var scene := get_parent()
	return not scene.is_node_ready() or scene.ensemble_preview_active or scene.take_capture.active or scene.offline_export.active \
		or scene.get_node("Hail").replaying or scene.recorder.state != scene.recorder.State.IDLE


func set_cloud_visibility(indices: Array[int], value: bool) -> String:
	if visibility_locked():
		return "Finish the preview, capture, recording, replay or export before changing cloud visibility."
	if indices.is_empty():
		return "No musician clouds to show or hide."
	for index in indices:
		if index < 0 or index >= objects.size():
			return "The selected cloud is no longer available."
	for index in indices:
		configurations[index].visible = value
		objects[index].visible = value
	changed.emit()
	return ""


func move_cloud(index: int, location: Vector3) -> void:
	location = location.clamp(Vector3.ONE * -1000000.0, Vector3.ONE * 1000000.0)
	var data: Dictionary = configurations[index]
	if data.get("rain_canopy", false):
		var previous := Vector3(data.position[0], data.position[1], data.position[2])
		var height_change := (global_basis * (location - previous)).y
		if not is_zero_approx(height_change):
			var offset := float(data.get("canopy_manual_height_offset", 0.0)) + height_change
			if not is_finite(offset) or absf(offset) > MAX_CANOPY_MANUAL_HEIGHT:
				get_parent().status.text = "Rain Canopy manual height adjustment is out of range."
				changed.emit()
				return
			data.canopy_manual_height_offset = offset
	data.position = [location.x, location.y, location.z]
	update_cloud(index)


func place_cloud(index: int, location: Vector3, orientation: Basis) -> void:
	var angles := (global_basis.inverse() * orientation).get_euler()
	configurations[index].rotation = [angles.x, angles.y, angles.z]
	move_cloud(index, to_local(location))


func delete_cloud(index: int) -> void:
	var cloud: Node3D = objects[index]
	conductors[index].stop()
	emitters[index].stop()
	for lane in canopy_lanes.duplicate():
		if lane.cloud == cloud:
			var owner: Node = lane.conductor_owner
			if is_instance_valid(owner):
				owner.stop("Rain Canopy was removed.")
			remove_canopy_lane(lane)
	conductors.remove_at(index)
	emitters.remove_at(index)
	remove_child(cloud)
	cloud.queue_free()
	objects.remove_at(index)
	configurations.remove_at(index)
	changed.emit()


func settings_snapshot() -> Array:
	var result := configurations.duplicate(true)
	for index in result.size():
		result[index].midi = emitters[index].settings_snapshot()
		result[index].conductor = conductors[index].settings_snapshot()
	return result


func apply_settings(data: Array) -> void:
	pending_instrument_refits.clear()
	restore_errors.clear()
	while not objects.is_empty():
		delete_cloud(objects.size() - 1)
	for configuration in data:
		_append(configuration)
	request_canopy_refit()


func pick(origin: Vector3, direction: Vector3) -> Dictionary:
	var closest := INF
	var result := {}
	for index in objects.size():
		if not objects[index].is_visible_in_tree():
			continue
		var radius: Vector3 = objects[index].get_node("Volume").mesh.size * 0.5
		var relative := objects[index].to_local(origin) / radius
		var ray := (objects[index].global_basis.inverse() * direction) / radius
		var a := ray.dot(ray)
		var b := relative.dot(ray)
		var c := relative.dot(relative) - 1.0
		var discriminant := b * b - a * c
		if discriminant < 0.0:
			continue
		var distance := maxf((-b - sqrt(discriminant)) / a, 0.0)
		if (-b + sqrt(discriminant)) / a < 0.0 or distance >= closest:
			continue
		closest = distance
		result = {"index": index, "position": origin + direction * distance}
	return result
