extends RefCounted

const AudioTail = preload("res://audio_tail.gd")
const DIRECTORY := "res://piano_samples/"

var regions: Array[Dictionary] = []


func load_library() -> String:
	if not regions.is_empty():
		return ""
	var path := DIRECTORY + "catalog.json"
	if not FileAccess.file_exists(path):
		return "Piano sample catalog is missing. Rebuild Shen with make."
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK:
		return "Invalid piano sample catalog: " + parser.get_error_message()
	if not parser.data is Dictionary or not parser.data.get("regions") is Array:
		return "Invalid piano sample regions."
	var loaded: Array[Dictionary] = []
	for item in parser.data.regions:
		if not item is Dictionary or not item.get("file") is String or item.file.is_absolute_path() or ".." in item.file:
			return "Invalid piano sample filename."
		for field in ["low", "high", "root", "lovel", "hivel"]:
			if not item.get(field) is float or item[field] != floorf(item[field]):
				return "Invalid piano sample region."
		if item.low < 21 or item.high > 108 or item.low > item.high or item.root < 21 or item.root > 108 or item.lovel < 1 or item.hivel > 127 or item.lovel > item.hivel:
			return "Piano sample region is out of range."
		var sample_path: String = DIRECTORY + item.file
		if not ResourceLoader.exists(sample_path):
			return "Piano recording is missing: " + item.file
		var stream := load(sample_path) as AudioStreamWAV
		if stream == null:
			return "Piano recording is not a supported WAV: " + item.file
		var error := AudioTail.prepare(stream)
		if not error.is_empty():
			return item.file + ": " + error
		loaded.append({"low": int(item.low), "high": int(item.high), "root": int(item.root),
			"lovel": int(item.lovel), "hivel": int(item.hivel), "stream": stream})
	for note in range(21, 109):
		for velocity in range(1, 128):
			var count := 0
			for region in loaded:
				if note >= region.low and note <= region.high and velocity >= region.lovel and velocity <= region.hivel:
					count += 1
			if count != 1:
				return "Piano samples do not uniquely cover note %d at velocity %d." % [note, velocity]
	regions = loaded
	return ""


func select(note: int, velocity: int) -> Dictionary:
	for region in regions:
		if note >= region.low and note <= region.high and velocity >= region.lovel and velocity <= region.hivel:
			return {"stream": region.stream, "pitch_scale": pow(2.0, float(note - region.root) / 12.0)}
	push_error("Piano sample region is missing for note %d at velocity %d." % [note, velocity])
	return {}
