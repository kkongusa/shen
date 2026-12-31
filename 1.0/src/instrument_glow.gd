extends Node

const DEFAULTS := {"mode": "off", "color": [0.15, 0.65, 1.0], "energy": 2.0, "tint": 0.6, "fade_seconds": 0.35}
const MODES := ["off", "emergence", "always"]
const RANGES := {"energy": [0.0, 16.0, 0.01], "tint": [0.0, 1.0, 0.05], "fade_seconds": [0.0, 5.0, 0.05]}

@onready var receiver = get_parent()
var settings: Dictionary = DEFAULTS.duplicate(true)
var bindings: Array = []
var dirty := true


func _ready() -> void:
	receiver.child_order_changed.connect(func(): dirty = true)


static func validate(data: Variant) -> String:
	if not data is Dictionary or data.get("mode") not in MODES:
		return "Invalid instrument glow mode."
	var color: Variant = data.get("color")
	if not color is Array or color.size() != 3:
		return "Invalid instrument glow color."
	for value in color:
		if not _number(value, 0.0, 1.0):
			return "Invalid instrument glow color."
	for key in RANGES:
		if not _number(data.get(key), RANGES[key][0], RANGES[key][1]):
			return "Invalid instrument glow " + key + "."
	return ""


static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= minimum and value <= maximum


func locked() -> bool:
	var app = receiver.get_parent()
	return app.ensemble_preview_active or app.get_node("Hail").replaying or app.get_node("TakeCapture").active \
		or app.get_node("OfflineExport").active or app.get_node("Recorder").state != app.get_node("Recorder").State.IDLE


func configure(data: Dictionary) -> String:
	if locked():
		return "Instrument glow settings are locked during ensemble preview, capture, recording, replay or export."
	var error := validate(data)
	if not error.is_empty():
		return error
	restore_settings(data)
	receiver.get_parent().get_node("Instruments").changed.emit()
	return ""


func restore_settings(data: Dictionary) -> void:
	settings = data.duplicate(true)
	refresh()


func strength() -> float:
	if not receiver.enabled or settings.mode == "off":
		return 0.0
	if settings.mode == "always":
		return 1.0
	var motion = receiver.emergence
	if motion.state not in ["rising", "lowering", "surface", "stopped"]:
		return 0.0
	if settings.fade_seconds <= 0.0 or not motion.is_active():
		return 1.0
	var fade: float = minf(settings.fade_seconds, motion.motion_duration)
	return clampf((motion.elapsed if motion.state == "rising" else motion.motion_duration - motion.elapsed) / fade, 0.0, 1.0)


func _restore_materials() -> void:
	for binding in bindings:
		if is_instance_valid(binding.mesh):
			binding.mesh.material_override = binding.original
	bindings.clear()


func refresh() -> void:
	var level := strength()
	if level <= 0.0:
		_restore_materials()
		return
	if dirty or bindings.is_empty():
		_restore_materials()
		for mesh in receiver.find_children("*", "MeshInstance3D", true, false):
			var source: Material = mesh.material_override
			if not source is StandardMaterial3D:
				push_error("Instrument glow requires a StandardMaterial3D: " + str(mesh.get_path()))
				continue
			var material: StandardMaterial3D = source.duplicate()
			if source.albedo_texture != null:
				material.emission_texture = source.albedo_texture
				material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			bindings.append({"mesh": mesh, "original": source, "material": material})
			mesh.material_override = material
		dirty = false
	var tint := Color(settings.color[0], settings.color[1], settings.color[2])
	for binding in bindings:
		if not is_instance_valid(binding.mesh):
			dirty = true
			continue
		var source: StandardMaterial3D = binding.original
		var material: StandardMaterial3D = binding.material
		# Materials store sRGB colors; combine emission energies in linear light.
		var base: Color = source.emission.srgb_to_linear() * source.emission_energy_multiplier if source.emission_enabled else Color.BLACK
		var glow: Color = source.albedo_color.lerp(tint, settings.tint).srgb_to_linear() * settings.energy * level * float(source.get_meta("glow_scale", 1.0))
		var emission := Color(base.r + glow.r, base.g + glow.g, base.b + glow.b).linear_to_srgb()
		material.emission_enabled = true
		material.emission = emission
		material.emission_energy_multiplier = 1.0


func _process(_delta: float) -> void:
	refresh()
