extends RefCounted

const REQUEST_ID := "swarm-cloud-midi"

var swarm: Node
var clouds: Node
var result_handler: Callable
var missing_handler: Callable
var missed_handler: Callable
var target: Node
var target_id := ""
var target_result: Callable
var proximity_action: Callable


func initialize(source: Node, cloud_manager: Node, on_result: Callable, on_missing: Callable, on_missed: Callable) -> void:
	swarm = source
	clouds = cloud_manager
	result_handler = on_result
	missing_handler = on_missing
	missed_handler = on_missed
	swarm.changed.connect(_sync)
	clouds.changed.connect(_sync)
	_sync()


func _sync() -> void:
	var cloud_id: String = swarm.state.midi_cloud_id
	var index: int = clouds.find_cloud_index(cloud_id)
	var next_target: Node = clouds.emitters[index] if index >= 0 else null
	if target != next_target or target_id != cloud_id:
		if proximity_action.is_valid() and swarm.launch_proximity_reached.is_connected(proximity_action):
			swarm.launch_proximity_reached.disconnect(proximity_action)
		if is_instance_valid(target) and target.show_action_result.is_connected(target_result):
			target.show_action_result.disconnect(target_result)
		target = next_target
		target_id = cloud_id
		target_result = result_handler.bind(cloud_id) if is_instance_valid(target) else Callable()
		if is_instance_valid(target):
			target.show_action_result.connect(target_result)
		proximity_action = Callable()
		if not cloud_id.is_empty():
			proximity_action = target.request_show_action.bind("play", REQUEST_ID) if is_instance_valid(target) else missing_handler
	if proximity_action.is_valid() and not swarm.launch_proximity_reached.is_connected(proximity_action):
		swarm.launch_proximity_reached.connect(proximity_action)
	if not cloud_id.is_empty() and not swarm.launch_proximity_missed.is_connected(missed_handler):
		swarm.launch_proximity_missed.connect(missed_handler)
	elif cloud_id.is_empty() and swarm.launch_proximity_missed.is_connected(missed_handler):
		swarm.launch_proximity_missed.disconnect(missed_handler)
