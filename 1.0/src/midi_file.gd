extends RefCounted

var bytes: PackedByteArray
var position := 0
var end := 0
var error := ""

func _fail(message: String) -> void:
	if error.is_empty():
		error = message

func _read_byte() -> int:
	if position >= end:
		_fail("Unexpected end of MIDI file.")
		return 0
	var value := int(bytes[position])
	position += 1
	return value

func _read_int(count: int) -> int:
	var value := 0
	for i in count:
		value = (value << 8) | _read_byte()
	return value

func _read_var() -> int:
	var value := 0
	for i in 4:
		var byte := _read_byte()
		if not error.is_empty():
			return 0
		value = (value << 7) | (byte & 0x7f)
		if byte < 0x80:
			return value
	_fail("Invalid MIDI variable-length value.")
	return 0

func _tag() -> String:
	var tag := ""
	for i in 4:
		tag += char(_read_byte())
	return tag

func load_file(path: String) -> Dictionary:
	error = ""
	if not FileAccess.file_exists(path):
		return {"error": "MIDI file not found: " + path}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "Cannot read MIDI file: " + error_string(FileAccess.get_open_error())}
	if file.get_length() > 64 * 1024 * 1024:
		return {"error": "MIDI files larger than 64 MiB are not supported."}
	bytes = file.get_buffer(file.get_length())
	if bytes.size() != file.get_length():
		return {"error": "Could not read the complete MIDI file."}
	file.close()
	position = 0
	end = bytes.size()
	if _tag() != "MThd":
		return {"error": "Not a Standard MIDI file."}
	var header_length := _read_int(4)
	if header_length < 6 or position + header_length > end:
		return {"error": "Invalid MIDI header."}
	var format := _read_int(2)
	var track_count := _read_int(2)
	var division := _read_int(2)
	if format > 1 or track_count == 0 or (format == 0 and track_count != 1):
		return {"error": "Only MIDI format 0 and 1 files are supported."}
	var seconds_per_tick := 0.0
	if (division & 0x8000) != 0:
		var rate := 256 - (division >> 8)
		var ticks_per_frame := division & 0xff
		if rate not in [24, 25, 29, 30] or ticks_per_frame == 0:
			return {"error": "Invalid SMPTE MIDI time division."}
		var fps := 30000.0 / 1001.0 if rate == 29 else float(rate)
		seconds_per_tick = 1.0 / (fps * ticks_per_frame)
	elif division == 0:
		return {"error": "Invalid zero MIDI ticks per quarter note."}
	position = 8 + header_length
	var events: Array = []
	for track_index in track_count:
		if _tag() != "MTrk":
			return {"error": "Missing MIDI track."}
		var track_length := _read_int(4)
		if not error.is_empty() or track_length > bytes.size() - position:
			return {"error": "Invalid MIDI track length."}
		end = position + track_length
		_read_track(events, track_index)
		if not error.is_empty():
			return {"error": error}
		position = end
		end = bytes.size()
	events.sort_custom(func(a, b): return a.tick < b.tick if a.tick != b.tick else a.order < b.order)
	var tempo := 500000
	var last_tick := 0
	var seconds := 0.0
	var notes: Array = []
	var held := {}  # [channel, note] -> notes whose key is still down
	var sustained := {}  # channel -> released notes the pedal still holds
	var pedals := {}
	for event in events:
		seconds += float(event.tick - last_tick) * (seconds_per_tick if seconds_per_tick > 0 else float(tempo) / (float(division) * 1000000.0))
		last_tick = event.tick
		if event.kind == "tempo":
			tempo = event.value
		elif event.kind == "note":
			var note := {"time": seconds, "note": event.note, "velocity": event.velocity, "channel": event.channel, "track": event.track}
			notes.append(note)
			var key := [event.channel, event.note]
			if not held.has(key):
				held[key] = []
			held[key].append(note)
		elif event.kind == "off":
			var down: Array = held.get([event.channel, event.note], [])
			if down.is_empty():
				continue
			var note: Dictionary = down.pop_front()
			note.key_duration = seconds - note.time
			if pedals.get(event.channel, false):
				if not sustained.has(event.channel):
					sustained[event.channel] = []
				sustained[event.channel].append(note)
			else:
				note.duration = seconds - note.time
		elif event.kind == "pedal":
			pedals[event.channel] = event.down
			if not event.down:
				for note in sustained.get(event.channel, []):
					note.duration = seconds - note.time
				sustained.erase(event.channel)
	# A note that is never released has no duration and rings out.
	return {"notes": notes, "duration": seconds}

func _read_track(events: Array, track_index: int) -> void:
	var tick := 0
	var running := 0
	var sequence := 0
	while position < end and error.is_empty():
		tick += _read_var()
		var first := _read_byte()
		if not error.is_empty():
			return
		var status := first
		if first < 0x80:
			if running == 0:
				_fail("MIDI running status without a channel event.")
				return
			status = running
			position -= 1
		elif status < 0xf0:
			running = status
		else:
			running = 0
		if status == 0xff:
			var meta := _read_byte()
			var length := _read_var()
			if length > end - position:
				_fail("Invalid MIDI meta event length.")
				return
			if meta == 0x2f:
				if length != 0:
					_fail("Invalid MIDI end-of-track event.")
					return
				break
			if meta == 0x51:
				if length != 3:
					_fail("Invalid MIDI tempo event length.")
					return
				var value := _read_int(3)
				if value == 0:
					_fail("Invalid zero MIDI tempo.")
					return
				events.append({"tick": tick, "order": track_index * 100000000 + sequence, "kind": "tempo", "value": value})
			else:
				position += length
		elif status == 0xf0 or status == 0xf7:
			var length := _read_var()
			if length > end - position:
				_fail("Invalid MIDI system event length.")
				return
			position += length
		elif status >= 0x80 and status < 0xf0:
			var kind := status & 0xf0
			var first_data := _read_byte()
			var second_data := 0
			if kind != 0xc0 and kind != 0xd0:
				second_data = _read_byte()
			if first_data >= 0x80 or second_data >= 0x80:
				_fail("Invalid MIDI channel event.")
				return
			if kind == 0x90 and second_data > 0:
				events.append({"tick": tick, "order": track_index * 100000000 + sequence, "kind": "note", "note": first_data, "velocity": second_data, "channel": status & 0x0f, "track": track_index})
			elif kind == 0x80 or kind == 0x90:
				events.append({"tick": tick, "order": track_index * 100000000 + sequence, "kind": "off", "note": first_data, "channel": status & 0x0f})
			elif kind == 0xb0 and first_data == 64:
				events.append({"tick": tick, "order": track_index * 100000000 + sequence, "kind": "pedal", "down": second_data >= 64, "channel": status & 0x0f})
		else:
			_fail("Unsupported MIDI system event.")
		sequence += 1
	events.append({"tick": tick, "order": track_index * 100000000 + sequence, "kind": "end"})
