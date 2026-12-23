extends RefCounted

const AudioTail = preload("res://audio_tail.gd")
const BANK_IDS := ["xylophone", "marimba"]
const BANK_NAMES := ["Xylophone", "Marimba"]
const DIRECTORY := "res://mallet_samples/"

var banks: Dictionary = {}


func load_library() -> String:
	if not banks.is_empty():
		return ""
	var path := DIRECTORY + "catalog.json"
	if not FileAccess.file_exists(path):
		return "Mallet sample catalog is missing. Rebuild Shen with make all."
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK:
		return "Invalid mallet sample catalog: " + parser.get_error_message()
	if not parser.data is Dictionary or not parser.data.get("banks") is Array:
		return "The mallet sample catalog must contain an array of banks."
	var loaded: Dictionary = {}
	for bank in parser.data.banks:
		if not bank is Dictionary or not bank.get("id") in BANK_IDS or not bank.get("regions") is Array:
			return "Invalid bank in the mallet sample catalog."
		var regions: Array[Dictionary] = []
		for region in bank.regions:
			if not region is Dictionary or not region.get("files") is Array or region.files.is_empty():
				return "A mallet sample region has no recordings."
			if not region.get("root") is float or region.root < 0 or region.root > 127:
				return "A mallet sample region has an invalid root note."
			if not region.get("lovel") is float or not region.get("hivel") is float or region.lovel < 1 or region.hivel > 127 or region.lovel > region.hivel:
				return "A mallet sample region has an invalid velocity range."
			var streams: Array[AudioStreamWAV] = []
			for file in region.files:
				if not file is String or file.is_absolute_path() or ".." in file:
					return "A mallet sample filename leaves its asset directory."
				var sample_path: String = DIRECTORY + file
				if not ResourceLoader.exists(sample_path):
					return "Mallet recording is missing: " + file
				var stream := load(sample_path) as AudioStreamWAV
				if stream == null:
					return "Mallet recording is not a supported WAV: " + file
				var error := AudioTail.prepare(stream)
				if not error.is_empty():
					return file + ": " + error
				streams.append(stream)
			regions.append({"root": int(region.root), "lovel": int(region.lovel), "hivel": int(region.hivel), "streams": streams, "next": 0})
		if regions.is_empty():
			return "A mallet sample bank is empty."
		for velocity in range(1, 128):
			var covered := false
			for region in regions:
				if velocity >= region.lovel and velocity <= region.hivel:
					covered = true
					break
			if not covered:
				return "Mallet bank %s does not cover velocity %d." % [bank.id, velocity]
		loaded[bank.id] = regions
	for id in BANK_IDS:
		if not loaded.has(id):
			return "Mallet sample bank is missing: " + id
	banks = loaded
	return ""


func select(bank: int, note: int, velocity: int) -> Dictionary:
	var best: Dictionary = {}
	var distance := 128
	for region in banks[BANK_IDS[bank]]:
		if velocity < region.lovel or velocity > region.hivel:
			continue
		var difference := absi(note - int(region.root))
		if difference < distance:
			best = region
			distance = difference
	var streams: Array[AudioStreamWAV] = best.streams
	var stream := streams[int(best.next)]
	best.next = (int(best.next) + 1) % streams.size()
	var gain_db := 0.0
	if BANK_IDS[bank] == "marimba":
		# Match both banks' different velocity splits without changing their recordings.
		if velocity <= 42:
			gain_db = 18.0
		elif velocity <= 63:
			gain_db = 8.0
		elif velocity <= 84:
			gain_db = 22.0
		else:
			gain_db = 12.0
	return {"stream": stream, "pitch_scale": pow(2.0, float(note - int(best.root)) / 12.0), "root": int(best.root), "lovel": int(best.lovel), "hivel": int(best.hivel), "gain_db": gain_db}


func recorded_range(bank: int) -> Vector2i:
	var result := Vector2i(127, 0)
	for region in banks[BANK_IDS[bank]]:
		result.x = mini(result.x, int(region.root))
		result.y = maxi(result.y, int(region.root))
	return result
