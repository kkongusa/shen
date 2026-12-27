extends RefCounted

const REQUEST_ID := "swarm-cloud-midi"

var swarm: Node
var clouds: Node
var result_handler: Callable
var missing_handler: Callable
var missed_handler: Callable
var target: Node
var target_id := ""
var target_action := ""
var target_result: Callable
var target_finished: Callable
var proximity_action: Callable
var finished_handler: Callable


func initialize(source: Node, cloud_manager: Node, on_result: Callable, on_missing: Callable, on_missed: Callable, on_finished: Callable) -> void:
	swarm = source
	clouds = cloud_manager
	result_handler = on_result
	missing_handler = on_missing
	missed_handler = on_missed
	finished_handler = on_finished
	swarm.changed.connect(_sync)
	clouds.changed.connect(_sync)
	_sync()


func _sync() -> void:
	var conductor_id: String = swarm.state.ensemble_conductor_id
	var ensemble := not conductor_id.is_empty()
	var cloud_id: String = conductor_id if ensemble else swarm.state.midi_cloud_id
	var action: String = swarm.state.ensemble_action if ensemble else "play"
	var index: int = clouds.find_cloud_index(cloud_id)
	var next_target: Node
	if index >= 0:
		next_target = clouds.conductors[index] if ensemble else clouds.emitters[index]
	if target != next_target or target_id != cloud_id or target_action != action:
		if proximity_action.is_valid() and swarm.launch_proximity_reached.is_connected(proximity_action):
			swarm.launch_proximity_reached.disconnect(proximity_action)
		if is_instance_valid(target) and target.show_action_result.is_connected(target_result):
			target.show_action_result.disconnect(target_result)
		if is_instance_valid(target) and target_finished.is_valid():
			target.show_action_finished.disconnect(target_finished)
		target = next_target
		target_id = cloud_id
		target_action = action
		target_result = result_handler.bind(cloud_id) if is_instance_valid(target) else Callable()
		target_finished = Callable()
		if is_instance_valid(target):
			target.show_action_result.connect(target_result)
			if ensemble:
				target_finished = finished_handler.bind(cloud_id)
				target.show_action_finished.connect(target_finished)
		proximity_action = Callable()
		if not cloud_id.is_empty():
			proximity_action = target.request_show_action.bind(action, REQUEST_ID) if is_instance_valid(target) else missing_handler
	if proximity_action.is_valid() and not swarm.launch_proximity_reached.is_connected(proximity_action):
		swarm.launch_proximity_reached.connect(proximity_action)
	if not cloud_id.is_empty() and not swarm.launch_proximity_missed.is_connected(missed_handler):
		swarm.launch_proximity_missed.connect(missed_handler)
	elif cloud_id.is_empty() and swarm.launch_proximity_missed.is_connected(missed_handler):
		swarm.launch_proximity_missed.disconnect(missed_handler)
