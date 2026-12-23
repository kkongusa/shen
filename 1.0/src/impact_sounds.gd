extends RefCounted


static func synthesize(splash: bool) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	var duration := 0.4 if splash else 0.8
	var data := PackedByteArray()
	data.resize(int(stream.mix_rate * duration) * 2)
	var random := RandomNumberGenerator.new()
	random.seed = 73819
	var filtered := 0.0
	for index in data.size() / 2:
		var time := float(index) / stream.mix_rate
		var noise := random.randf_range(-1.0, 1.0)
		filtered = lerpf(filtered, noise, 0.25 if splash else 0.08)
		var value := 0.0
		if splash:
			value = (filtered * 0.8 + sin(TAU * (420.0 * time - 220.0 * time * time)) * 0.12) * exp(-time * 16.0)
		else:
			value = sin(TAU * 90.0 * time) * exp(-time * 9.0) * 0.55
			value += sin(TAU * 143.4 * time) * exp(-time * 13.0) * 0.25
			value += sin(TAU * 206.7 * time) * exp(-time * 20.0) * 0.12 + filtered * exp(-time * 80.0) * 0.2
		value *= minf(1.0, time * 1500.0)
		data.encode_s16(index * 2, clampi(roundi(value * 32767.0), -32768, 32767))
	stream.data = data
	return stream
