extends RefCounted

var app: Node


func _init(scene: Node) -> void:
	app = scene


func objects() -> Array:
	var result: Array = []
	var clouds = app.get_node("Clouds")
	for index in clouds.objects.size():
		if clouds.objects[index].is_visible_in_tree():
			result.append({"kind": "cloud", "id": clouds.configurations[index].id,
				"node": clouds.objects[index], "label": "Cloud %d" % (index + 1)})
	for receiver in app.get_node("Instruments").objects:
		if receiver.enabled:
			result.append({"kind": "instrument", "id": receiver.instrument_id,
				"node": receiver, "label": receiver.instrument_label})
	for torch in app.get_node("Torches").objects:
		if torch.state.enabled:
			result.append({"kind": "torch", "id": torch.state.id, "node": torch, "label": torch.state.label})
	if app.get_node("Bonfire").state.enabled:
		result.append({"kind": "bonfire", "id": "bonfire", "node": app.get_node("Bonfire"), "label": "Bonfire"})
	if app.get_node("Windmill").state.enabled:
		result.append({"kind": "windmill", "id": "windmill", "node": app.get_node("Windmill"), "label": "Windmill"})
	var signs = app.get_node("Signs")
	for item in signs.records:
		result.append({"kind": "sign", "id": item.id, "node": signs.nodes[item.id],
			"label": "%s (%s)" % [signs.STYLES[item.style], item.id]})
	var scenery = app.get_node("IslandObjects")
	for object in scenery.objects:
		if object.is_visible_in_tree():
			var id: String = object.get_meta("scenery_id")
			result.append({"kind": "island_object", "id": id, "node": object, "label": scenery.states[id].label})
	if app.word_box != null and app.word_box.visible:
		result.append({"kind": "word_box", "id": "word_box", "node": app.word_box, "label": "Swarm word box"})
	var fireworks = app.get_node("Fireworks")
	for id in fireworks.pairs:
		var pair: Dictionary = fireworks.pairs[id]
		if pair.raft.visible:
			result.append({"kind": "fireworks_raft", "id": id, "node": pair.raft, "label": "Fireworks raft " + id})
			result.append({"kind": "fireworks_cannon", "id": id, "node": pair.cannon, "label": "Fireworks cannon " + id})
	return result


func valid(target: Dictionary) -> bool:
	if target.is_empty() or not is_instance_valid(target.get("node")):
		return false
	for item in objects():
		if item.node == target.node and item.kind == target.kind and item.id == target.id:
			return true
	return false


func global_error() -> String:
	if app.ensemble_preview_active or app.get_node("TakeCapture").active or app.get_node("OfflineExport").active \
			or app.get_node("Hail").replaying or app.get_node("Recorder").state != app.get_node("Recorder").State.IDLE:
		return "Finish ensemble preview, capture, recording, replay or export before transforming objects."
	if app.preview_paused:
		return "Resume the preview before transforming objects."
	return ""


func error(target: Dictionary) -> String:
	var message := global_error()
	if not message.is_empty():
		return message
	if not valid(target):
		return "The selected object was removed, replaced, hidden or disabled."
	if target.kind == "windmill" and target.node.replaying:
		return "Finish windmill replay before transforming it."
	if target.kind in ["fireworks_raft", "fireworks_cannon"] and app.get_node("Swarm").show_controller.active:
		return "Stop the swarm show before moving the raft or cannon."
	if target.kind == "instrument" and target.node.emergence.is_active():
		return "Finish or cancel this instrument's emergence before transforming it."
	if target.kind == "instrument":
		var clouds = app.get_node("Clouds")
		if clouds.auto_adjust_enabled() and not clouds.instrument_cloud_indices(target.id).is_empty():
			message = clouds.instrument_refit_error(target.node)
			if not message.is_empty():
				return message
	if target.kind == "cloud":
		var clouds = app.get_node("Clouds")
		var index: int = clouds.find_cloud_index(target.id)
		var score = clouds.emitters[index]
		if score.active or is_instance_valid(score.conductor_owner) or clouds.conductors[index].active or clouds.canopy_busy(target.node):
			return "Stop this cloud's MIDI or ensemble playback before transforming it."
	if app.get_node("AutoFlight").active:
		return "Stop automatic camera flight before transforming objects."
	return ""


func anchored(target: Dictionary) -> bool:
	return target.get("kind") in ["torch", "bonfire", "sign", "island_object", "fireworks_raft", "fireworks_cannon"]


func heading_only(target: Dictionary) -> bool:
	return anchored(target) or target.get("kind") == "windmill"


func bounds(target: Dictionary) -> AABB:
	var node: Node3D = target.node
	if target.kind == "word_box":
		return node.bounds()
	var result := AABB()
	var first := true
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		var part: AABB = (node.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
		result = part if first else result.merge(part)
		first = false
	return result


func pivot(target: Dictionary) -> Vector3:
	return target.node.global_position if anchored(target) or target.kind == "windmill" else target.node.to_global(bounds(target).get_center())


func snapshot(target: Dictionary) -> Dictionary:
	var data := {"pose": target.node.global_transform}
	if target.kind == "instrument":
		data.emergence = target.node.emergence.settings_snapshot()
		if app.get_node("Clouds").auto_adjust_enabled():
			data.clouds = app.get_node("Clouds").instrument_cloud_snapshot(target.id)
	elif target.kind == "cloud":
		var clouds = app.get_node("Clouds")
		data.canopy_offset = clouds.configurations[clouds.find_cloud_index(target.id)].get("canopy_manual_height_offset", 0.0)
	elif target.kind == "word_box":
		data.box = target.node.box_size()
	elif target.kind == "island_object":
		data.scenery = app.get_node("IslandObjects").states[target.id].duplicate(true)
	return data


func same(a: Dictionary, b: Dictionary) -> bool:
	if a.pose.origin != b.pose.origin:
		return false
	# Euler round trips can perturb the basis; position-relative tolerances lose tiny nudges far from zero.
	for axis in 3:
		if (a.pose.basis[axis] - b.pose.basis[axis]).length() > 0.000001:
			return false
	if a.has("canopy_offset") and a.canopy_offset != b.canopy_offset:
		return false
	if a.get("clouds", {}) != b.get("clouds", {}):
		return false
	if a.get("scenery", {}) != b.get("scenery", {}):
		return false
	if a.get("box", Vector2.ZERO) != b.get("box", Vector2.ZERO):
		return false
	if a.has("emergence"):
		for key in a.emergence:
			if key not in ["effects_time", "activity"] and a.emergence[key] != b.emergence[key]:
				return false
	return true


func apply(target: Dictionary, pose: Transform3D, restored: Dictionary = {}) -> String:
	var message := error(target)
	if not message.is_empty():
		return message
	var minimum_determinant := 0.000000000001 if target.kind == "island_object" else 0.000001
	if not pose.origin.is_finite() or not pose.basis.is_finite() or absf(pose.basis.determinant()) < minimum_determinant:
		return "Use finite, nonsingular object transforms."
	for coordinate in [pose.origin.x, pose.origin.y, pose.origin.z]:
		if absf(coordinate) > 1000000.0:
			return "Object position must stay within the world bounds."
	var node: Node3D = target.node
	match target.kind:
		"fireworks_raft", "fireworks_cannon":
			return app.get_node("Fireworks").apply_pose(target.kind.trim_prefix("fireworks_"), target.id, pose)
		"sign":
			return app.get_node("Signs").apply_pose(target.id, pose, not restored.is_empty())
		"word_box":
			var size: Vector2 = restored.get("box", node.box_size())
			var angles := pose.basis.orthonormalized().get_euler() * 180.0 / PI
			message = app.get_node("Swarm").set_word_box(pose.origin, angles, size.x, size.y)
			node.sync()
			return message
		"island_object":
			return app.get_node("IslandObjects").apply_pose(target.id, pose, restored.get("scenery", {}))
		"windmill":
			if not pose.basis.orthonormalized().y.is_equal_approx(Vector3.UP):
				return "The windmill stays upright; only heading rotation is supported."
			var data: Dictionary = node.settings_snapshot()
			var parent := node.get_parent()
			var local: Vector3 = parent.to_local(pose.origin) if parent is Node3D else pose.origin
			data.position = [local.x, local.y, local.z]
			var orientation: Basis = parent.global_basis.inverse() * pose.basis if parent is Node3D else pose.basis
			data.heading = fposmod(rad_to_deg(orientation.orthonormalized().get_euler().y), 360.0)
			return node.apply_settings(data)
		"cloud":
			var clouds = app.get_node("Clouds")
			var index: int = clouds.find_cloud_index(target.id)
			var data: Dictionary = clouds.configurations[index]
			var local: Vector3 = clouds.to_local(pose.origin)
			if local.abs().x > 1000000.0 or local.abs().y > 1000000.0 or local.abs().z > 1000000.0:
				return "Cloud position must stay within the world bounds."
			if data.get("rain_canopy", false):
				var offset: float = restored.get("canopy_offset", float(data.get("canopy_manual_height_offset", 0.0)) + pose.origin.y - node.global_position.y)
				if not is_finite(offset) or absf(offset) > clouds.MAX_CANOPY_MANUAL_HEIGHT:
					return "Rain Canopy manual height adjustment is out of range."
			if restored.is_empty():
				clouds.place_cloud(index, pose.origin, pose.basis)
			else:
				data.position = [local.x, local.y, local.z]
				var angles: Vector3 = (clouds.global_basis.inverse() * pose.basis).get_euler()
				data.rotation = [angles.x, angles.y, angles.z]
				if data.get("rain_canopy", false):
					data.canopy_manual_height_offset = restored.canopy_offset
				clouds.update_cloud(index)
		"instrument":
			var previous := snapshot(target)
			var clouds = app.get_node("Clouds")
			node.move_receiver(pose.origin, false)
			node.global_basis = pose.basis
			if restored.has("emergence"):
				node.emergence.restore_settings(restored.emergence, false)
			if restored.has("clouds"):
				clouds.pending_instrument_refits.erase(target.id)
				message = clouds.restore_instrument_clouds(restored.clouds)
			else:
				message = clouds.adjust_instrument_clouds(node)
			if not message.is_empty():
				node.global_transform = previous.pose
				node.emergence.restore_settings(previous.emergence, false)
				app.get_node("Instruments").changed.emit()
				return message
			app.get_node("Instruments").changed.emit()
		"torch", "bonfire":
			if not pose.basis.orthonormalized().y.is_equal_approx(Vector3.UP):
				return "Surface-mounted fires stay upright; only heading rotation is supported."
			var location := pose.origin
			if restored.is_empty() and location != node.global_position:
				if absf(location.y - node.global_position.y) > 0.000001:
					return "This fire is surface-anchored. Move horizontally; adjust pole/flame height in its settings."
				var hit: Dictionary = app.get_node("Torches")._location(location, node.state.placement) if target.kind == "torch" \
					else node.ground_position(app, location)
				if hit.has("error"):
					return hit.error
				location = hit.position
			var data: Dictionary = node.settings_snapshot()
			var parent := node.get_parent()
			var local: Vector3 = parent.to_local(location) if parent is Node3D else location
			data.position = [local.x, local.y, local.z]
			var orientation: Basis = parent.global_basis.inverse() * pose.basis if parent is Node3D else pose.basis
			data.heading = fposmod(rad_to_deg(orientation.get_euler().y), 360.0)
			message = node.apply_settings(data)
			if not message.is_empty():
				return message
			if target.kind == "torch":
				app.get_node("Torches").changed.emit()
	return ""


func pick(origin: Vector3, direction: Vector3) -> Dictionary:
	var closest := INF
	var selected := {}
	var clouds = app.get_node("Clouds")
	var cloud_hit: Dictionary = clouds.pick(origin, direction)
	for target in objects():
		if target.kind == "cloud":
			if not cloud_hit.is_empty() and clouds.objects[cloud_hit.index] == target.node:
				var distance := origin.distance_to(cloud_hit.position)
				if distance < closest:
					closest = distance
					selected = target
			continue
		if target.kind == "word_box":
			continue
		for mesh in target.node.find_children("*", "MeshInstance3D", true, false):
			if mesh.mesh == null:
				continue
			var inverse: Transform3D = mesh.global_transform.affine_inverse()
			var hit: Variant = mesh.get_aabb().intersects_ray(inverse * origin, inverse.basis * direction)
			if hit != null:
				var distance: float = origin.distance_to(mesh.to_global(hit))
				if distance < closest:
					closest = distance
					selected = target
	# The large word box never takes a click away from an object.
	if selected.is_empty() and app.word_box != null and app.word_box.visible \
			and app.word_box.hit(origin, direction) != null:
		for target in objects():
			if target.kind == "word_box":
				return target
	return selected
