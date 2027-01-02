extends Node

signal changed
signal struck(id: String, note: int, speed: float)

const Mallet = preload("res://xylophone.gd")
const Drum = preload("res://drum.gd")
const Piano = preload("res://piano.gd")
const DrumKit = preload("res://drum_kit.gd")
const Saxophone = preload("res://saxophone.gd")
const Emergence = preload("res://instrument_emergence.gd")
const Glow = preload("res://instrument_glow.gd")
const PreferencesFile = preload("res://preferences_file.gd")
const TYPES := {"mallet": Mallet, "drum": Drum, "piano": Piano, "drum_kit": DrumKit, "saxophone": Saxophone}
const TYPE_NAMES := {"mallet": "Mallet instrument", "drum": "Drum pad", "piano": "Upright piano", "drum_kit": "Acoustic drum kit", "saxophone": "Saxophone (C4-C5)"}
const MAX_INSTRUMENTS := 16

var objects: Array[Node3D] = []


func _ready() -> void:
	_register(get_node("../Xylophone"), "xylophone", "mallet", "Mallet 1")
	_register(get_node("../Drum"), "drum", "drum", "Drum 1")


func _register(receiver: Node3D, id: String, kind: String, label: String) -> void:
	receiver.instrument_id = id
	receiver.instrument_type = kind
	receiver.instrument_label = label
	receiver.emergence = Emergence.new()
	receiver.emergence.name = "OceanEmergence"
	receiver.add_child(receiver.emergence)
	receiver.glow = Glow.new()
	receiver.glow.name = "InstrumentGlow"
	receiver.add_child(receiver.glow)
	receiver.impact_played.connect(func(note: int, speed: float): struck.emit(id, note, speed))
	objects.append(receiver)


func get_instrument(id: String) -> Node3D:
	for receiver in objects:
		if receiver.instrument_id == id:
			return receiver
	return null


func any_enabled() -> bool:
	for receiver in objects:
		if receiver.enabled:
			return true
	return false


func create_instrument(kind: String) -> Dictionary:
	if not TYPES.has(kind):
		return {"error": "Unknown instrument type: " + kind}
	if objects.size() >= MAX_INSTRUMENTS:
		return {"error": "Instrument limit reached (%d)." % MAX_INSTRUMENTS}
	var receiver := _append(kind, ResourceUID.id_to_text(ResourceUID.create_id()), "%s %d" % [TYPE_NAMES[kind], objects.size() + 1])
	var error: String = receiver.set_enabled(true)
	if not error.is_empty():
		_remove(receiver)
		return {"error": error}
	receiver.place_ahead()
	for attempt in objects.size():
		var occupied := false
		for other in objects:
			if other != receiver and other.enabled and other.global_position.distance_to(receiver.global_position) < 40.0:
				occupied = true
				break
		if not occupied:
			break
		receiver.global_position += receiver.camera.global_basis.x * 40.0
	changed.emit()
	return {"instrument": receiver}


func _append(kind: String, id: String, label: String) -> Node3D:
	var receiver: Node3D = TYPES[kind].new()
	receiver.name = "Instrument"
	get_parent().add_child(receiver, true)
	_register(receiver, id, kind, label)
	return receiver


func remove_instrument(id: String) -> String:
	var receiver := get_instrument(id)
	if receiver == null:
		return "The selected instrument no longer exists."
	_remove(receiver)
	changed.emit()
	return ""


func _remove(receiver: Node3D) -> void:
	receiver.emergence.cancel("Instrument removed.")
	receiver.set_enabled(false)
	objects.erase(receiver)
	get_parent().remove_child(receiver)
	receiver.queue_free()


func settings_snapshot() -> Array:
	var result: Array = []
	for receiver in objects:
		var data := {
			"id": receiver.instrument_id, "type": receiver.instrument_type, "label": receiver.instrument_label,
			"enabled": receiver.enabled, "volume": receiver.volume, "drop_height": receiver.drop_height,
			"quiet_tail_override": receiver.quiet_tail_override,
			"quiet_threshold_db": receiver.quiet_threshold_db, "quiet_hold_seconds": receiver.quiet_hold_seconds,
			"position": [receiver.global_position.x, receiver.global_position.y, receiver.global_position.z],
			"rotation": [receiver.global_rotation.x, receiver.global_rotation.y, receiver.global_rotation.z],
			"emergence": receiver.emergence.settings_snapshot(),
			"glow": receiver.glow.settings.duplicate(true),
		}
		if receiver.instrument_type in ["mallet", "piano", "saxophone"]:
			data.note_labels = receiver.note_labels_visible
			data.manual_note = receiver.manual_note
			if receiver.instrument_type == "mallet":
				data.sound = receiver.sound_bank
			elif receiver.instrument_type == "saxophone":
				data.model = receiver.model_id
		elif receiver.instrument_type == "drum":
			data.size = [receiver.pad_bounds.size.x, receiver.pad_bounds.size.y, receiver.pad_bounds.size.z]
			data.offset = [receiver.pad_bounds.position.x, receiver.pad_bounds.position.y, receiver.pad_bounds.position.z]
		result.append(data)
	return result


static func validate_settings(data: Variant) -> String:
	if not data is Array or data.size() > MAX_INSTRUMENTS:
		return "Invalid instruments list (maximum %d)." % MAX_INSTRUMENTS
	var ids: Dictionary = {}
	for item in data:
		if not item is Dictionary or not valid_id(item.get("id")) or ids.has(item.id):
			return "Invalid or duplicate instrument identity."
		ids[item.id] = true
		if not item.get("type") is String or not TYPES.has(item.type):
			return "Unknown instrument type."
		if not item.get("label") is String or item.label.strip_edges().is_empty() or item.label.length() > 80 or "\n" in item.label or "\r" in item.label:
			return "Invalid instrument label."
		if not item.get("enabled") is bool:
			return "Invalid instrument enable state."
		for key in ["position", "rotation"]:
			if not _vector(item.get(key), -1000000.0, 1000000.0):
				return "Invalid instrument pose."
		if item.has("emergence"):
			var error := Emergence.validate_settings(item.emergence)
			if not error.is_empty():
				return error
		if item.has("glow"):
			var error := Glow.validate(item.glow)
			if not error.is_empty():
				return error
		if not _number(item.get("volume"), 0, 1) or not _number(item.get("drop_height"), 0.5, 8.0):
			return "Invalid instrument volume or manual drop height."
		if not item.get("quiet_tail_override", false) is bool:
			return "Invalid instrument quiet-tail override."
		for key in ["quiet_threshold_db", "quiet_hold_seconds"]:
			var bounds: Array = PreferencesFile.RANGES[key]
			var value: Variant = item.get(key, PreferencesFile.DEFAULTS[key])
			if not _number(value, bounds[0], bounds[1]) or not is_equal_approx(float(value), snappedf(float(value), float(bounds[2]))):
				return "Invalid instrument " + key
		if item.type in ["mallet", "piano"]:
			if not item.get("note_labels") is bool:
				return "Invalid instrument note labels."
			if item.type == "mallet" and (not _number(item.get("sound"), 0, Mallet.MalletSamples.BANK_NAMES.size() - 1) or float(item.sound) != floorf(float(item.sound))):
				return "Invalid mallet instrument sound."
			if not _number(item.get("manual_note"), Mallet.FIRST_NOTE, Mallet.LAST_NOTE) or float(item.manual_note) != floorf(float(item.manual_note)):
				return "Invalid manual instrument note."
		elif item.type == "drum" and (not _vector(item.get("size"), 0.1, 80.0) or not _vector(item.get("offset"), -1000000.0, 1000000.0)):
			return "Invalid drum dimensions."
		elif item.type == "saxophone":
			var model: Variant = item.get("model", "prototype-v1")
			if not model is String or not Saxophone.MODELS.has(model):
				return "Unknown saxophone model."
			if item.has("pressure") and not _number(item.pressure, 0.0, 1.0):
				return "Invalid saxophone air pressure."
			if not item.get("note_labels", true) is bool:
				return "Invalid saxophone note labels."
			var note: Variant = item.get("manual_note", Saxophone.FIRST_NOTE)
			if not _number(note, Saxophone.FIRST_NOTE, Saxophone.LAST_NOTE) or float(note) != floorf(float(note)):
				return "Invalid manual saxophone note."
	return ""


static func valid_id(value: Variant) -> bool:
	return value is String and not value.is_empty() and value != "water" and value.length() <= 64 and not "\n" in value and not "\r" in value


static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= minimum and value <= maximum


static func _vector(value: Variant, minimum: float, maximum: float) -> bool:
	if not value is Array or value.size() != 3:
		return false
	for number in value:
		if not _number(number, minimum, maximum):
			return false
	return true


func apply_settings(data: Array) -> String:
	if get_node("../TakeCapture").active:
		return "Stop offline take capture before restoring instruments."
	var error := validate_settings(data)
	if not error.is_empty():
		return error
	var checked := {}
	for item in data:
		if not item.enabled or checked.has(item.type):
			continue
		if item.type == "mallet":
			error = Mallet.MalletSamples.new().load_library()
			if not error.is_empty():
				return error
		elif item.type == "piano":
			error = Piano.Samples.new().load_library()
			if not error.is_empty():
				return error
		elif item.type == "drum_kit":
			var kit := DrumKit.new()
			error = kit.load_samples()
			kit.free()
			if not error.is_empty():
				return error
		checked[item.type] = true
	var keep: Dictionary = {}
	for item in data:
		keep[item.id] = true
	for receiver in objects.duplicate():
		if not keep.has(receiver.instrument_id):
			_remove(receiver)
	var ordered: Array[Node3D] = []
	for item in data:
		var receiver := get_instrument(item.id)
		if receiver != null and receiver.instrument_type != item.type:
			_remove(receiver)
			receiver = null
		if receiver == null:
			receiver = _append(item.type, item.id, item.label)
		receiver.emergence.cancel("Ocean emergence replaced by saved settings.")
		receiver.instrument_label = item.label
		receiver.set_volume(item.volume)
		receiver.drop_height = item.drop_height
		receiver.quiet_tail_override = item.get("quiet_tail_override", false)
		receiver.quiet_threshold_db = item.get("quiet_threshold_db", PreferencesFile.DEFAULTS.quiet_threshold_db)
		receiver.quiet_hold_seconds = item.get("quiet_hold_seconds", PreferencesFile.DEFAULTS.quiet_hold_seconds)
		if item.type in ["mallet", "piano"]:
			receiver.set_note_labels_visible(item.note_labels)
			receiver.manual_note = int(item.manual_note)
			if item.type == "mallet":
				receiver.sound_bank = int(item.sound)
		elif item.type == "drum":
			receiver.pad_bounds = AABB(Vector3(item.offset[0], item.offset[1], item.offset[2]), Vector3(item.size[0], item.size[1], item.size[2]))
			if receiver.body != null:
				receiver._rebuild()
		elif item.type == "saxophone":
			receiver.set_note_labels_visible(item.get("note_labels", true))
			receiver.manual_note = int(item.get("manual_note", Saxophone.FIRST_NOTE))
			error = receiver.restore_model(item.get("model", "prototype-v1"))
			if not error.is_empty():
				changed.emit()
				return error
		error = receiver.set_enabled(item.enabled)
		if not error.is_empty():
			changed.emit()
			return error
		receiver.global_position = Vector3(item.position[0], item.position[1], item.position[2])
		receiver.global_rotation = Vector3(item.rotation[0], item.rotation[1], item.rotation[2])
		receiver.emergence.restore_settings(item.get("emergence", {}), get_node("../Hail").replaying)
		receiver.glow.restore_settings(item.get("glow", Glow.DEFAULTS))
		ordered.append(receiver)
	objects = ordered
	changed.emit()
	return ""
