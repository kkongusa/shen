extends RefCounted

const SAMPLE_RATE := 44100
const DURATION := 1.8


static func make(note: int) -> AudioStreamWAV:
	var frequency := 440.0 * pow(2.0, float(note - 69) / 12.0)
	var samples := int(SAMPLE_RATE * DURATION)
	var pcm := PackedByteArray()
	pcm.resize(samples * 2)
	for index in samples:
		var time := float(index) / SAMPLE_RATE
		var phase := TAU * frequency * time
		var signal_value := sin(phase) * exp(-time / 0.38) * 0.72
		signal_value += sin(phase * 3.0) * exp(-time / 0.12) * 0.24
		signal_value += sin(phase * 6.1) * exp(-time / 0.055) * 0.14
		signal_value += sin(phase * 9.3) * exp(-time / 0.025) * 0.08
		var envelope := minf(time / 0.0015, 1.0) * minf((DURATION - time) / 0.015, 1.0)
		pcm.encode_s16(index * 2, roundi(signal_value * envelope * 0.65 * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.data = pcm
	return stream
