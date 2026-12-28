extends RefCounted

const RATE := 22050
const FADE_SECONDS := 0.65

static var _streams: Array[AudioStreamWAV] = []

var players: Array[AudioStreamPlayer] = []
var level := 0.0


func prepare(parent: Node) -> void:
	if not players.is_empty():
		return
	if _streams.is_empty():
		_streams.assign([_layer(17, 13721, false), _layer(23, 51229, true)])
	for index in _streams.size():
		var player := AudioStreamPlayer.new()
		player.name = ["RainHiss", "RainOnWater"][index]
		player.stream = _streams[index]
		parent.add_child(player)
		players.append(player)


func update(delta: float, audible: bool, intensity: float, volume: float) -> void:
	level = move_toward(level, 1.0 if audible and volume > 0.0 else 0.0, delta / FADE_SECONDS)
	if is_zero_approx(level):
		for player in players:
			if player.playing:
				player.stop()
		return
	var strength := (intensity - 1.0) / 99.0
	players[0].volume_db = linear_to_db(maxf(0.00001, level * volume * lerpf(0.42, 0.75, strength)))
	players[1].volume_db = linear_to_db(maxf(0.00001, level * volume * lerpf(0.12, 0.80, strength)))
	for player in players:
		if not player.playing:
			player.play()


static func _layer(seconds: int, seed: int, water: bool) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var count := RATE * seconds
	var seam := RATE / 8
	var samples := PackedByteArray()
	samples.resize(count * 4)
	var head := PackedVector2Array()
	var low := Vector2.ZERO
	var slow := Vector2.ZERO
	var drops := Vector2.ZERO
	for frame in range(-RATE / 2, count + seam):
		var noise := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		low = low.lerp(noise, 0.18 if water else 0.32)
		slow = slow.lerp(low, 0.018)
		var sample := (low - slow) * 0.22
		if water:
			drops *= 0.993
			if rng.randf() < 0.019:
				drops.x += rng.randf_range(0.04, 0.55)
			if rng.randf() < 0.019:
				drops.y += rng.randf_range(0.04, 0.55)
			sample *= Vector2(0.32, 0.32) + drops * 0.55
		if frame < 0:
			continue
		if frame < seam:
			head.append(sample)
		elif frame >= count:
			var index := frame - count
			# Blend the end into the head so the loop has no reset or dip at the seam.
			sample = sample.lerp(head[index], smoothstep(0.0, float(seam - 1), float(index)))
			_write_frame(samples, index, sample)
		else:
			_write_frame(samples, frame, sample)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = true
	stream.data = samples
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = count
	return stream


static func _write_frame(samples: PackedByteArray, frame: int, sample: Vector2) -> void:
	samples.encode_s16(frame * 4, roundi(clampf(sample.x, -1.0, 1.0) * 32767.0))
	samples.encode_s16(frame * 4 + 2, roundi(clampf(sample.y, -1.0, 1.0) * 32767.0))
