extends Node3D

signal changed
signal playback_changed

const CLOUD_SHADER = preload("res://cloud.gdshader")
const Xylophone = preload("res://xylophone.gd")
const MidiHail = preload("res://midi_hail.gd")
const MAX_CLOUDS := 16
const NUMBER_RANGES := {
	"density": [0.05, 3.0], "light_energy": [0.0, 16.0],
	"light_range": [1.0, 120.0], "seed": [0.0, 999999.0],
}

var configurations: Array[Dictionary] = []
var objects: Array[Node3D] = []
var emitters: Array[Node] = []
var restore_errors: Array[String] = []


func take_restore_errors() -> String:
	var result := "\n".join(restore_errors)
	restore_errors.clear()
	return result


func target(id: String) -> Node3D:
	return get_parent().get_node("WaterReceiver") if id == "water" else get_node("../Instruments").get_instrument(id)


func any_active() -> bool:
	for emitter in emitters:
		if emitter.active:
			return true
	return false


func stop_all() -> void:
	for emitter in emitters:
		emitter.stop()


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
	if not data.has("id"):
		data.id = ResourceUID.id_to_text(ResourceUID.create_id())
	configurations.append(data)
	objects.append(cloud)
	var emitter := MidiHail.new()
	emitter.cloud = cloud
	emitter.manager = self
	cloud.add_child(emitter)
	emitters.append(emitter)
	var error := emitter.apply_settings(data.get("midi", MidiHail.DEFAULTS))
	if not error.is_empty():
		restore_errors.append("Cloud %d MIDI: %s" % [objects.size(), error])
		get_parent().get_node("Controls/Panel/Layout/Status").text = "Cloud MIDI: " + error
	emitter.status_changed.connect(func(): playback_changed.emit())
	update_cloud(objects.size() - 1)
	return objects.size() - 1


func update_cloud(index: int) -> void:
	var data: Dictionary = configurations[index]
	var cloud: Node3D = objects[index]
	cloud.position = Vector3(data.position[0], data.position[1], data.position[2])
	var angles: Array = data.get("rotation", [0.0, 0.0, 0.0])
	cloud.rotation = Vector3(angles[0], angles[1], angles[2])
	var volume: MeshInstance3D = cloud.get_node("Volume")
	volume.mesh.size = Vector3(data.size[0], data.size[1], data.size[2])
	volume.material_override.set_shader_parameter("cloud_size", volume.mesh.size)
	var color := Color(data.light_color[0], data.light_color[1], data.light_color[2])
	for field in ["density", "seed", "light_energy", "light_range"]:
		volume.material_override.set_shader_parameter(field, data[field])
	volume.material_override.set_shader_parameter("light_color", color)
	var light: OmniLight3D = cloud.get_node("Light")
	light.light_color = color
	light.light_energy = data.light_energy
	light.omni_range = data.light_range
	_update_lighting(volume.material_override)
	var emitter = emitters[index]
	if emitter.active and emitter.geometry() != emitter.source_geometry:
		emitter.stop("MIDI stopped: source cloud geometry changed. Restart playback.")
	changed.emit()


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


func _process(_delta: float) -> void:
	for cloud in objects:
		_update_lighting(cloud.get_node("Volume").material_override)


func move_cloud(index: int, location: Vector3) -> void:
	location = location.clamp(Vector3.ONE * -1000000.0, Vector3.ONE * 1000000.0)
	configurations[index].position = [location.x, location.y, location.z]
	update_cloud(index)


func place_cloud(index: int, location: Vector3, orientation: Basis) -> void:
	var angles := (global_basis.inverse() * orientation).get_euler()
	configurations[index].rotation = [angles.x, angles.y, angles.z]
	move_cloud(index, to_local(location))


func delete_cloud(index: int) -> void:
	var cloud: Node3D = objects[index]
	emitters[index].stop()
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
	return result


func apply_settings(data: Array) -> void:
	restore_errors.clear()
	while not objects.is_empty():
		delete_cloud(objects.size() - 1)
	for configuration in data:
		_append(configuration)


func pick(origin: Vector3, direction: Vector3) -> Dictionary:
	var closest := INF
	var result := {}
	for index in objects.size():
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
