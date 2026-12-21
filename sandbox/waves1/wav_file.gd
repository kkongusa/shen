extends RefCounted

func load_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "Cannot open WAV: " + path}
	if file.get_length() < 12 or file.get_buffer(4).get_string_from_ascii() != "RIFF":
		return {"error": "Expected a RIFF WAV file."}
	var riff_size := file.get_32()
	if file.get_buffer(4).get_string_from_ascii() != "WAVE" or riff_size + 8 > file.get_length():
		return {"error": "Invalid or truncated WAV file."}
	var limit := riff_size + 8
	var format := 0
	var channels := 0
	var rate := 0
	var bits := 0
	var audio := PackedByteArray()
	while file.get_position() + 8 <= limit:
		var tag := file.get_buffer(4).get_string_from_ascii()
		var length := file.get_32()
		var start := file.get_position()
		if length > limit - start or start + length + (length & 1) > limit:
			return {"error": "Invalid WAV chunk length."}
		if tag == "fmt ":
			if length < 16:
				return {"error": "Invalid WAV format chunk."}
			format = file.get_16()
			channels = file.get_16()
			rate = file.get_32()
			file.get_32()
			file.get_16()
			bits = file.get_16()
		elif tag == "data":
			audio = file.get_buffer(length)
		file.seek(start + length + (length & 1))
	if format != 1 or channels not in [1, 2] or bits not in [8, 16] or rate <= 0 or audio.is_empty():
		return {"error": "Use an uncompressed 8- or 16-bit PCM WAV with one or two channels."}
	if audio.size() % (channels * (bits / 8)) != 0:
		return {"error": "WAV contains an incomplete audio frame."}
	if bits == 8:
		for i in audio.size():
			audio[i] = audio[i] ^ 0x80
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_8_BITS if bits == 8 else AudioStreamWAV.FORMAT_16_BITS
	stream.stereo = channels == 2
	stream.mix_rate = rate
	stream.data = audio
	return {"stream": stream}
