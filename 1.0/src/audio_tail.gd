extends RefCounted

const CACHE_KEY := &"shen_audio_tail"
const BUCKET_SECONDS := 0.01


static func prepare(stream: AudioStreamWAV) -> String:
	if stream.has_meta(CACHE_KEY):
		return ""
	if stream.format not in [AudioStreamWAV.FORMAT_8_BITS, AudioStreamWAV.FORMAT_16_BITS] or stream.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		return "Quiet-tail detection requires a non-looping 8- or 16-bit PCM WAV."
	var data := stream.data
	var bytes_per_sample := 1 if stream.format == AudioStreamWAV.FORMAT_8_BITS else 2
	var channels := 2 if stream.stereo else 1
	var stride := bytes_per_sample * channels
	if stream.mix_rate <= 0 or data.is_empty() or data.size() % stride != 0:
		return "Quiet-tail detection encountered invalid PCM audio."
	var frames := data.size() / stride
	var bucket_frames := maxi(1, int(stream.mix_rate * BUCKET_SECONDS))
	var peaks := PackedFloat32Array()
	peaks.resize(ceili(float(frames) / bucket_frames))
	for frame in frames:
		var peak := 0.0
		for channel in channels:
			var offset := (frame * channels + channel) * bytes_per_sample
			var value := data.decode_s16(offset) if bytes_per_sample == 2 else int(data[offset])
			if bytes_per_sample == 1 and value >= 128:
				value -= 256
			peak = maxf(peak, absf(float(value)) / (32768.0 if bytes_per_sample == 2 else 128.0))
		var bucket := frame / bucket_frames
		peaks[bucket] = maxf(peaks[bucket], peak)
	# A later transient must prevent an earlier quiet gap from ending the phrase.
	for index in range(peaks.size() - 2, -1, -1):
		peaks[index] = maxf(peaks[index], peaks[index + 1])
	stream.set_meta(CACHE_KEY, {"peaks": peaks, "bucket_frames": bucket_frames})
	return ""


static func peak_after(stream: AudioStreamWAV, source_seconds: float) -> float:
	var envelope: Dictionary = stream.get_meta(CACHE_KEY)
	var bucket := maxi(0, int(source_seconds * stream.mix_rate) / int(envelope.bucket_frames))
	return float(envelope.peaks[bucket]) if bucket < envelope.peaks.size() else 0.0
