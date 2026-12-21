extends RefCounted

const WINDOW_SECONDS := 0.04

var data: PackedByteArray
var channels: int
var bytes_per_sample: int
var sample_rate: int
var frames: int

func _init(stream: AudioStreamWAV) -> void:
	data = stream.data
	channels = 2 if stream.stereo else 1
	bytes_per_sample = 1 if stream.format == AudioStreamWAV.FORMAT_8_BITS else 2
	sample_rate = stream.mix_rate
	frames = data.size() / (channels * bytes_per_sample)

func rms_at(seconds: float) -> float:
	var end := clampi(int(seconds * sample_rate), 0, frames)
	var start := maxi(0, end - maxi(1, int(WINDOW_SECONDS * sample_rate)))
	if end == start:
		return 0.0
	var sum := 0.0
	for frame in range(start, end):
		for channel in channels:
			var offset := (frame * channels + channel) * bytes_per_sample
			var sample: int
			if bytes_per_sample == 1:
				sample = int(data[offset])
				if sample >= 128:
					sample -= 256
				sum += pow(float(sample) / 128.0, 2)
			else:
				sample = int(data[offset]) | (int(data[offset + 1]) << 8)
				if sample >= 32768:
					sample -= 65536
				sum += pow(float(sample) / 32768.0, 2)
	return sqrt(sum / float((end - start) * channels))
