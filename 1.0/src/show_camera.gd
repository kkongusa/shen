extends RefCounted

# Camera path of a swarm show, stored per show step rather than by absolute time,
# so a render stays in sync when its steps run slightly longer or shorter.
const BLEND_SECONDS := 0.5
const SAMPLE_SECONDS := 1.0 / 30.0

var segments := {}
var current := ""
var time := 0.0
var from: Array = []
var applied: Array = []
var blend := 1.0


static func copy_view(source: Camera3D, target: Camera3D) -> void:
	target.global_transform = source.global_transform
	for property in ["projection", "fov", "size", "frustum_offset", "near", "far", "keep_aspect", "h_offset", "v_offset", "attributes", "environment", "cull_mask"]:
		target.set(property, source.get(property))


static func key(show: Node) -> String:
	if not show.active:
		return "tail"
	return "%s/%s/%d/%d/%d/%s" % [show.phase, show.direction, show.song, show.index, show.next_cue, show.finale_done]


func record(step: String, delta: float, camera: Camera3D) -> void:
	_enter(step, delta)
	var samples: Array = segments.get_or_add(step, [])
	if not samples.is_empty() and time - float(samples.back()[0]) < SAMPLE_SECONDS * 0.9:
		return
	var origin := camera.global_position
	var turn := camera.global_basis.get_rotation_quaternion()
	samples.append([time, origin.x, origin.y, origin.z, turn.x, turn.y, turn.z, turn.w, camera.fov])


func apply(step: String, delta: float, camera: Camera3D) -> void:
	if _enter(step, delta) and not applied.is_empty():
		from = applied
		blend = 0.0
	var target: Array = _sample(segments[step], time) if segments.has(step) else applied
	if target.is_empty():
		return
	blend = minf(1.0, blend + delta / BLEND_SECONDS)
	applied = target if blend >= 1.0 else _mix(from, target, smoothstep(0.0, 1.0, blend))
	camera.global_transform = Transform3D(Basis(applied[1] as Quaternion), applied[0])
	camera.fov = applied[2]


# Advances the clock of the current step and reports whether a new step began.
func _enter(step: String, delta: float) -> bool:
	if step == current:
		time += delta
		return false
	current = step
	time = 0.0
	return true


func _sample(samples: Array, at: float) -> Array:
	var low := 0
	var high := samples.size() - 1
	while low < high:
		var middle := (low + high + 1) / 2
		if float(samples[middle][0]) <= at:
			low = middle
		else:
			high = middle - 1
	var first := _pose(samples[low])
	if low + 1 >= samples.size():
		return first
	var span := float(samples[low + 1][0]) - float(samples[low][0])
	return _mix(first, _pose(samples[low + 1]), clampf((at - float(samples[low][0])) / maxf(span, 0.000001), 0.0, 1.0))


func _pose(sample: Array) -> Array:
	return [Vector3(sample[1], sample[2], sample[3]), Quaternion(sample[4], sample[5], sample[6], sample[7]).normalized(), float(sample[8])]


func _mix(first: Array, second: Array, weight: float) -> Array:
	return [(first[0] as Vector3).lerp(second[0], weight), (first[1] as Quaternion).slerp(second[1], weight), lerpf(first[2], second[2], weight)]
