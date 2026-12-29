extends RefCounted

const Bounds = preload("res://island_asset_catalog.gd")
const FlightPath = preload("res://ensemble_flight_path.gd")
const DEFAULTS := {
	"layout": "arc", "gap": 6.0, "row_gap": 10.0, "conductor_gap": 12.0,
	"heading": 0.0, "lift": 0.0, "camera_clearance": 3.0, "camera_margin": 15.0,
	"spacing": "instruments", "water_mode": "preserve",
}
const VIEWS := ["front", "left", "right", "shoulder", "overhead", "instrument", "side_left", "side_right", "isometric"]
const VIEW_LABELS := ["Audience / front-wide", "Front-left three-quarter", "Front-right three-quarter", "Over conductor's shoulder", "Elevated overview", "Selected instrument close-up", "Left side", "Right side", "Isometric"]
const QUICK_VIEWS := ["front", "overhead", "side_left", "side_right", "isometric"]
const QUICK_VIEW_LABELS := ["Front", "Top", "Left side", "Right side", "Isometric"]


static func validate(value: Variant) -> String:
	if not value is Dictionary or value.get("layout") not in ["arc", "rows"]:
		return "Invalid ensemble arrangement layout."
	if value.get("spacing", "instruments") not in ["instruments", "cloud_safe"]:
		return "Choose instrument-only or cloud-safe spacing."
	if value.get("water_mode", "preserve") not in ["preserve", "surface", "submerged"]:
		return "Choose current heights, surfaced or submerged positioning."
	for key in ["gap", "row_gap", "conductor_gap", "heading", "lift", "camera_clearance", "camera_margin"]:
		var number: Variant = value.get(key)
		var limits: Array = {
			"gap": [0.0, 100.0], "row_gap": [1.0, 100.0], "conductor_gap": [1.0, 200.0],
			"heading": [-180.0, 180.0], "lift": [0.0, 1000.0],
			"camera_clearance": [2.0, 40.0], "camera_margin": [5.0, 40.0],
		}[key]
		if not (number is int or number is float) or not is_finite(float(number)) or number < limits[0] or number > limits[1]:
			return "Invalid ensemble arrangement " + key + "."
	return ""


static func guard(scene: Node, conductor: Node, live_emergence: bool = false) -> String:
	if scene.ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview first."
	if not is_instance_valid(conductor) or not scene.get_node("Clouds").conductors.has(conductor) or not conductor.enabled:
		return "Select an enabled conductor first."
	if not live_emergence and (scene.get_node("Clouds").any_active() or not scene.get_node("Hail").bodies.is_empty()):
		return "Stop playback and wait for airborne hail before moving the ensemble."
	if live_emergence and (scene.get_node("Hail").preview_paused or scene.get_node("Hail").replaying or scene.take_capture.paused or conductor.paused):
		return "Resume playback/capture and stop replay before ensemble emergence."
	if (scene.take_capture.active and not live_emergence) or scene.auto_flight.active or scene.offline_export.active or scene.recorder.state != scene.recorder.State.IDLE:
		return "Stop capture, recording, flight and offline export before moving the ensemble."
	return ""


static func members(scene: Node, conductor: Node, allow_resting: bool = false) -> Dictionary:
	var clouds = scene.get_node("Clouds")
	if not is_instance_valid(conductor) or not clouds.conductors.has(conductor) or not conductor.enabled:
		return {"error": "Select an enabled conductor first."}
	if conductor.routes.is_empty():
		return {"error": "Assign musician clouds in the Conductor tab first."}
	var items: Array = []
	for route in conductor.routes:
		var index: int = clouds.find_cloud_index(route.cloud_id)
		if index < 0 or clouds.conductors[index].enabled:
			return {"error": "A musician cloud is missing or is another conductor."}
		var musician: Node = clouds.emitters[index]
		var instrument: Node3D = conductor.route_instrument(route)
		if not is_instance_valid(instrument) or not scene.get_node("Instruments").objects.has(instrument) or not instrument.enabled or instrument.emergence.is_active() or (not allow_resting and not instrument.emergence.is_playable()):
			return {"error": "Choose an enabled instrument for every assigned musician, and finish raising them first."}
		var found := -1
		for i in items.size():
			if items[i].instrument == instrument:
				found = i
				break
		if found < 0:
			items.append({"instrument": instrument, "musicians": []})
			found = items.size() - 1
		if route.get("instrument_id", "").is_empty():
			items[found].musicians.append(musician)
		else:
			if not items[found].has("canopies"):
				items[found].canopies = []
			items[found].canopies.append(musician.cloud)
	return {"items": items}


static func prepare(scene: Node, conductor: Node, settings: Dictionary, anchor_offset: Vector3 = Vector3.ZERO, height_offset: float = 0.0) -> Dictionary:
	settings = settings.duplicate(true)
	settings.merge(DEFAULTS, false)
	var error := guard(scene, conductor)
	if error.is_empty():
		error = validate(settings)
	if not error.is_empty():
		return {"error": error}
	if not anchor_offset.is_finite():
		return {"error": "Conductor preview movement must use finite coordinates."}
	if not is_finite(height_offset) or absf(height_offset) > 1000.0:
		return {"error": "Ensemble height offset must be between -1000 and 1000 metres."}
	if settings.water_mode != "preserve" and settings.lift > 0.0:
		return {"error": "Set extra elevation to 0 for water-level positioning; instrument emergence clearances determine the heights."}
	var selected := members(scene, conductor, settings.water_mode != "preserve")
	if selected.has("error"):
		return selected
	var items: Array = selected.items
	items.sort_custom(func(a, b):
		var left := _role(a.instrument)
		var right := _role(b.instrument)
		return left < right if left != right else a.instrument.instrument_id < b.instrument.instrument_id
	)
	var moving: Array[Node3D] = [conductor.cloud]
	for item in items:
		var instrument: Node3D = item.instrument
		for canopy in item.get("canopies", []):
			if not moving.has(canopy):
				moving.append(canopy)
		item.bounds = Bounds.model_bounds(instrument)
		item.instrument_radius = _radius(item.bounds, instrument.global_transform, instrument.global_position)
		item.cloud_radius = item.instrument_radius
		item.fits = []
		for musician in item.musicians:
			var fit: Dictionary = musician.instrument_fit_plan(settings.water_mode != "preserve")
			if fit.has("error"):
				return fit
			item.fits.append(fit)
			var size: Vector3 = fit.size
			item.cloud_radius = maxf(item.cloud_radius, _radius(AABB(-size * 0.5, size), fit.transform, instrument.global_position))
			var figurine: Node3D = musician.cloud.get_node_or_null("Figurine")
			if figurine != null:
				item.cloud_radius = maxf(item.cloud_radius, _radius(Bounds.model_bounds(figurine), _figure_pose(musician.cloud, fit.transform, size.y), instrument.global_position))
			moving.append(musician.cloud)
		item.radius = item.cloud_radius if settings.spacing == "cloud_safe" else item.instrument_radius
	var anchor: Vector3 = conductor.cloud.global_position + anchor_offset
	anchor.y += settings.lift
	var water_y: float = scene.ocean.get_node("Water").global_position.y
	var conductor_angles: Vector3 = conductor.cloud.global_basis.orthonormalized().get_euler()
	conductor_angles.y = deg_to_rad(settings.heading) + PI
	var conductor_basis := Basis.from_euler(conductor_angles)
	if settings.water_mode != "preserve":
		var conductor_size: Vector3 = conductor.cloud.get_node("Volume").mesh.size
		var conductor_box: AABB = Transform3D(conductor_basis, Vector3.ZERO) * AABB(-conductor_size * 0.5, conductor_size)
		anchor.y = water_y + 0.1 - conductor_box.position.y + anchor_offset.y
	anchor.y += height_offset
	if not anchor.is_finite() or maxf(absf(anchor.x), maxf(absf(anchor.y), absf(anchor.z))) > 1000000.0:
		return {"error": "Move the conductor inside the supported world coordinates before arranging."}
	var heading := Basis(Vector3.UP, deg_to_rad(settings.heading))
	var conductor_radius := _cloud_radius(conductor.cloud)
	var conductor_figure: Node3D = conductor.cloud.get_node_or_null("Figurine")
	if settings.spacing == "instruments" and conductor_figure != null:
		conductor_radius = _radius(Bounds.model_bounds(conductor_figure), conductor_figure.global_transform, conductor.cloud.global_position)
	if settings.layout == "arc":
		var angles: Array[float] = []
		for i in items.size():
			angles.append(0.0 if items.size() == 1 else lerpf(-PI / 3.0, PI / 3.0, float(i) / (items.size() - 1)))
		for item in items:
			var at := 0
			if _role(item.instrument) == 0:
				for i in angles.size():
					if absf(angles[i]) < absf(angles[at]):
						at = i
			elif item.instrument.instrument_type == "mallet":
				at = angles.size() - 1
			item.angle = angles[at]
			angles.remove_at(at)
		var radius := 0.0
		for item in items:
			radius = maxf(radius, conductor_radius + item.radius + settings.conductor_gap)
			for other in items:
				if item != other:
					radius = maxf(radius, (item.radius + other.radius + settings.gap) / (2.0 * sin(absf(item.angle - other.angle) * 0.5)))
		# Tighten the arc when conductor clearance sets the radius, so gap edits still change spacing.
		var spread := 0.0
		for item in items:
			for other in items:
				if item != other:
					var required: float = 2.0 * asin(clampf((item.radius + other.radius + settings.gap) / (2.0 * radius), 0.0, 1.0))
					spread = maxf(spread, required / absf(item.angle - other.angle))
		for item in items:
			if items.size() > 1:
				item.angle *= minf(1.0, spread)
			item.offset = Vector3(sin(item.angle) * radius, 0.0, -cos(item.angle) * radius)
	else:
		var front: Array = items.filter(func(item): return _role(item.instrument) != 0)
		var back: Array = items.filter(func(item): return _role(item.instrument) == 0)
		if front.is_empty() or back.is_empty():
			front = items.slice(0, ceili(items.size() / 2.0))
			back = items.slice(front.size())
		var front_radius := _largest_radius(front)
		var back_radius := _largest_radius(back)
		var depth: float = conductor_radius + front_radius + settings.conductor_gap
		_row(front, depth, settings.gap)
		_row(back, depth + front_radius + back_radius + settings.row_gap, settings.gap)
	var boxes: Array[AABB] = []
	var box_labels: Array[String] = []
	for item in items:
		var instrument: Node3D = item.instrument
		var position: Vector3 = anchor + heading * item.offset
		position.y = instrument.global_position.y + settings.lift + height_offset
		if maxf(absf(position.x), maxf(absf(position.y), absf(position.z))) > 1000000.0:
			return {"error": "Move the conductor farther inside the supported world coordinates before arranging."}
		var direction := anchor - position
		var angles := instrument.global_basis.orthonormalized().get_euler()
		angles.y = atan2(direction.x, direction.z)
		item.pose = Transform3D(Basis.from_euler(angles) * Basis.from_scale(instrument.global_basis.get_scale()), position)
		item.fit_pose = item.pose
		if settings.water_mode != "preserve":
			var minimum := INF
			var inverse := instrument.global_transform.affine_inverse()
			for point in instrument.launch_points().values():
				var offset: Vector3 = item.pose.basis * (inverse * point)
				minimum = minf(minimum, offset.y)
			item.fit_pose.origin.y = water_y + instrument.emergence.clearance - minimum + height_offset
			item.pose = item.fit_pose
			if settings.water_mode == "submerged":
				var submerged_box: AABB = Transform3D(item.pose.basis, Vector3.ZERO) * item.bounds.grow(0.3)
				item.pose.origin.y = water_y - instrument.emergence.submerged_margin - submerged_box.end.y + height_offset
		var delta: Transform3D = item.fit_pose * instrument.global_transform.affine_inverse()
		boxes.append(item.pose * Bounds.model_bounds(instrument))
		box_labels.append(instrument.instrument_label)
		item.cloud_boxes = []
		var cloud_labels: Array[String] = []
		for i in item.musicians.size():
			var musician: Node = item.musicians[i]
			var fit: Dictionary = item.fits[i]
			var size: Vector3 = fit.size
			var pose: Transform3D = delta * fit.transform
			item.cloud_boxes.append(pose * AABB(-size * 0.5, size))
			cloud_labels.append("Cloud %d for %s" % [conductor.manager.emitters.find(musician) + 1, instrument.instrument_label])
			var figurine: Node3D = musician.cloud.get_node_or_null("Figurine")
			if figurine != null:
				item.cloud_boxes.append(_figure_pose(musician.cloud, pose, size.y) * Bounds.model_bounds(figurine))
				cloud_labels.append("Cloud %d figurine for %s" % [conductor.manager.emitters.find(musician) + 1, instrument.instrument_label])
		boxes.append_array(item.cloud_boxes)
		box_labels.append_array(cloud_labels)
	var playing_poses := {}
	for item in items:
		playing_poses[item.instrument] = item.fit_pose
	var canopy_plan: Dictionary = conductor.canopy_plan(playing_poses)
	if canopy_plan.has("error"):
		return canopy_plan
	for index in canopy_plan.groups:
		var group: Dictionary = canopy_plan.groups[index]
		var canopy_box := AABB(Vector3(group.position) - Vector3(group.size) * 0.5, group.size)
		boxes.append(canopy_box)
		box_labels.append("Rain Canopy %d" % (index + 1))
		for item in items:
			if conductor.manager.objects[index] in item.get("canopies", []):
				item.cloud_boxes.append(canopy_box)
				break
	var conductor_pose := Transform3D(conductor_basis, anchor)
	var size: Vector3 = conductor.cloud.get_node("Volume").mesh.size
	boxes.append(conductor_pose * AABB(-size * 0.5, size))
	box_labels.append("Conductor cloud")
	var figure: Node3D = conductor.cloud.get_node_or_null("Figurine")
	if figure != null:
		boxes.append(conductor_pose * figure.transform * Bounds.model_bounds(figure))
		box_labels.append("Conductor figurine")
	var obstacles: Array[AABB] = []
	for instrument in scene.get_node("Instruments").objects:
		if instrument.enabled and not items.any(func(item): return item.instrument == instrument):
			obstacles.append(FlightPath._bounds(instrument))
	for cloud in scene.get_node("Clouds").objects:
		if not moving.has(cloud):
			_append_cloud_boxes(obstacles, cloud)
	var lift := 0.0
	var obstructions: Array[Dictionary] = []
	for index in boxes.size():
		var box := boxes[index]
		var terrain_points := PackedVector3Array()
		var obstacle_boxes: Array[AABB] = []
		var needed := 0.0
		for point in _ground_samples(box):
			var floor: float = _ground(scene, point) if settings.water_mode == "preserve" else _terrain_ground(scene, point)
			var difference := floor + 0.1 - box.position.y
			if difference > 0.001:
				terrain_points.append(Vector3(point.x, floor, point.z))
				needed = maxf(needed, difference)
		for obstacle in obstacles:
			if box.intersects(obstacle):
				obstacle_boxes.append(obstacle)
				needed = maxf(needed, obstacle.end.y + 2.0 - box.position.y)
		lift = maxf(lift, needed)
		if not terrain_points.is_empty() or not obstacle_boxes.is_empty():
			obstructions.append({"box": box, "label": box_labels[index], "terrain_points": terrain_points,
				"obstacle_boxes": obstacle_boxes, "needed": needed})
	var obstruction_error := ""
	if lift > 0.001:
		if settings.water_mode != "preserve":
			obstruction_error = "Terrain or unrelated geometry obstructs this layout. Inspect the red bounds and orange ground markers; raise the ensemble height offset, move the conductor, or adjust the base heights."
		else:
			for box in boxes:
				for obstacle in obstacles:
					if _horizontal_overlap(box, obstacle):
						lift = maxf(lift, obstacle.end.y + 2.0 - box.position.y)
	var recommendation := {}
	if lift > 0.001 and obstruction_error.is_empty():
		var total := ceilf((float(settings.lift) + lift) * 10.0) / 10.0
		if total > 1000.0:
			obstruction_error = "No safe arrangement fits the elevation limit here. Inspect the obstructions and move the conductor to a clear area."
		else:
			recommendation.lift = total
	var summary := "%s: %d instruments, %d musician clouds.\nConductor anchor: %s; ensemble heading %.1f degrees.\nInstrument gap %.1f m; row gap %.1f m; conductor clearance %.1f m.\nExtra elevation %.1f m; ensemble height offset %+.1f m.\nMusician clouds will be fitted and recalibrated. MIDI routes, tempo and figurine tweaks are retained." % [
		"Shallow arc" if settings.layout == "arc" else "Two rows", items.size(), moving.size() - 1,
		anchor, settings.heading, settings.gap, settings.row_gap, settings.conductor_gap, settings.lift, height_offset]
	for item in items:
		var dimensions: Vector3 = item.bounds.size * item.pose.basis.get_scale()
		summary += "\n%s: %s; mesh bounds %s m; spacing radius %.1f m (cloud-safe %.1f m)." % [item.instrument.instrument_label, item.pose.origin, dimensions, item.radius, item.cloud_radius]
	summary += "\nSpacing: %s. Heights: %s." % [settings.spacing, settings.water_mode]
	if settings.spacing == "instruments":
		summary += "\nInstrument-only spacing permits overlapping clouds/figurines. Bounds and enclosing spacing circles are conservative."
	if not recommendation.is_empty():
		summary += "\n\nGround or unrelated geometry conflicts with this layout. Recommend extra elevation %.1f m. Review the revised layout before applying." % recommendation.lift
	var obstruction_summary := ""
	for index in obstructions.size():
		var obstruction := obstructions[index]
		var reasons: Array[String] = []
		if not obstruction.terrain_points.is_empty():
			reasons.append("water/terrain" if settings.water_mode == "preserve" else "seabed/terrain")
		if not obstruction.obstacle_boxes.is_empty():
			reasons.append("unrelated geometry")
		obstruction_summary += "\n[%d] %s: %s; needs %.2f m extra vertical clearance." % [index + 1, obstruction.label, ", ".join(reasons), obstruction.needed]
	if not obstruction_summary.is_empty():
		summary = "Obstructions (numbers match scene markers):" + obstruction_summary + "\n\n" + obstruction_error + "\n\n" + summary
	var result := {"conductor": conductor, "items": items, "conductor_pose": conductor_pose, "settings": settings.duplicate(true),
		"recommendation": recommendation, "summary": summary, "snapshot": _snapshot(conductor, items),
		"conductor_radius": conductor_radius, "obstructions": obstructions, "offset": anchor_offset, "height_offset": height_offset,
		"canopy_plan": canopy_plan}
	if not obstruction_error.is_empty():
		result.error = obstruction_error
	return result


static func apply(scene: Node, conductor: Node, plan: Dictionary, temporary: bool = false) -> String:
	var error := guard(scene, conductor)
	if not error.is_empty():
		return error
	if plan.get("conductor") != conductor or not plan.get("recommendation", {}).is_empty():
		return "Preview and approve a conflict-free arrangement first."
	var fresh := prepare(scene, conductor, plan.settings, plan.get("offset", Vector3.ZERO), plan.get("height_offset", 0.0))
	if fresh.has("error"):
		return fresh.error
	if not _same_snapshot(fresh.snapshot, plan.snapshot):
		return "The ensemble changed after preview. Preview the arrangement again."
	if not fresh.recommendation.is_empty() or fresh.summary != plan.summary:
		return "The surroundings changed after preview. Preview the arrangement again."
	for item in plan.items:
		item.instrument.global_transform = item.fit_pose
		if plan.settings.water_mode != "preserve":
			item.instrument.emergence.state = "surface"
	for item in plan.items:
		for musician in item.musicians:
			error = musician.fit_above_instrument()
			if not error.is_empty():
				var rollback := _restore(scene, plan.snapshot)
				return "Arrangement failed: %s%s" % [error, "; rollback failed: " + rollback if not rollback.is_empty() else ""]
	for item in plan.items:
		item.instrument.global_transform = item.pose
		if plan.settings.water_mode != "preserve":
			var emergence: Node = item.instrument.emergence
			emergence.state = plan.settings.water_mode
			emergence.surface_y = item.fit_pose.origin.y
			emergence.from_y = item.pose.origin.y
			emergence.to_y = item.pose.origin.y
			emergence.elapsed = 0.0
			emergence.activity = 0.0
			emergence._measure()
			item.instrument.refresh_hail_collisions()
			emergence._update_effects()
	var clouds = scene.get_node("Clouds")
	conductor.fit_canopies(fresh.canopy_plan)
	clouds.place_cloud(clouds.objects.find(conductor.cloud), plan.conductor_pose.origin, plan.conductor_pose.basis)
	scene.get_node("Instruments").changed.emit()
	if not temporary:
		conductor.arrangement_undo = plan.snapshot
	if not temporary and plan.settings.lift > 0.0:
		conductor.staging_settings.lift = 0.0
		conductor._save()
	return ""


static func undo(scene: Node, conductor: Node) -> String:
	var error := guard(scene, conductor)
	if not error.is_empty():
		return error
	if conductor.arrangement_undo.is_empty():
		return "There is no arrangement to undo."
	for id in conductor.arrangement_undo.clouds:
		var index: int = scene.get_node("Clouds").find_cloud_index(id)
		if index >= 0 and scene.get_node("Clouds").emitters[index].target_id != conductor.arrangement_undo.clouds[id].target:
			return "A musician's reference changed after arrangement; undo would restore an incompatible launch map."
	error = _restore(scene, conductor.arrangement_undo)
	if error.is_empty():
		conductor.arrangement_undo.clear()
	return error


static func set_duration(scene: Node, conductor: Node, value: float) -> String:
	var error := guard(scene, conductor, true)
	if error.is_empty() and conductor.ensemble_cue_pending:
		error = "An ensemble cue is already in progress."
	var limits: Array = scene.get_node("Instruments").Emergence.RANGES.duration
	if error.is_empty() and (not is_finite(value) or value < limits[0] or value > limits[1]):
		error = "Ensemble rise / lower duration must be between %.1f and %.0f seconds." % limits
	var selected := {}
	if error.is_empty():
		selected = members(scene, conductor, true)
		error = selected.get("error", "")
	if error.is_empty():
		for item in selected.items:
			item.instrument.emergence.duration = value
		scene.get_node("Instruments").changed.emit()
	return error


static func move_ensemble(scene: Node, conductor: Node, rising: bool, on_finished: Callable = Callable()) -> String:
	var error := guard(scene, conductor, true)
	if not error.is_empty():
		return error
	var selected := members(scene, conductor, true)
	if selected.has("error"):
		return selected.error
	var moving: Array = []
	for item in selected.items:
		var emergence: Node = item.instrument.emergence
		error = emergence._guard()
		if not error.is_empty():
			return error
		if not (emergence.is_at_surface_target() if rising else emergence.is_at_submerged_target()):
			moving.append(item)
	if moving.is_empty():
		if on_finished.is_valid():
			on_finished.call_deferred("")
			return ""
		return "All assigned instruments are already at their %s targets." % ("surface" if rising else "submerged")
	var snapshot := _snapshot(conductor, selected.items)
	var motion := {"remaining": moving.size(), "error": ""}
	var preserved := {"value": false}
	var preserve_clouds: bool = scene.take_capture.active or selected.items.any(func(member):
		return member.musicians.any(func(musician): return musician.active or is_instance_valid(musician.conductor_owner)))
	var callbacks: Array = []
	for item in moving:
		var assigned: Dictionary = item
		var callback := func(_action: String, completed: bool, message: String):
			if not is_instance_valid(conductor) or not is_instance_valid(scene):
				return
			var problem := ""
			if not completed:
				problem = "Ensemble motion interrupted: %s: %s" % [assigned.instrument.instrument_label, message]
			elif rising:
				for musician in assigned.musicians:
					if not is_instance_valid(musician) or not conductor.manager.emitters.has(musician) or musician.instrument != assigned.instrument:
						problem = "%s's musician cloud reference changed; refit its cloud." % assigned.instrument.instrument_label
						break
					if preserve_clouds or musician.active or is_instance_valid(musician.conductor_owner) or scene.take_capture.active:
						preserved.value = true
						continue
					var placement_error: String = musician.fit_above_instrument(true)
					if not placement_error.is_empty():
						problem = "%s's cloud realignment failed: %s" % [assigned.instrument.instrument_label, placement_error]
						break
			motion.remaining -= 1
			if not problem.is_empty() and motion.error.is_empty():
				motion.error = problem
				conductor._status(problem)
				scene.status.text = conductor.status
				if on_finished.is_valid():
					on_finished.call_deferred(problem)
			elif motion.remaining == 0 and motion.error.is_empty():
				var result := "raised; playing/captured clouds kept unchanged" if preserved.value else "raised and musician clouds recalibrated"
				conductor._status("Ensemble %s." % (result if rising else "lowered below water"))
				scene.status.text = conductor.status
				if on_finished.is_valid():
					on_finished.call_deferred("")
		item.instrument.emergence.finished.connect(callback, CONNECT_ONE_SHOT)
		callbacks.append({"node": item.instrument.emergence, "callback": callback})
	conductor._status("%s %d assigned instruments..." % ["Raising" if rising else "Lowering", moving.size()])
	for item in moving:
		error = item.instrument.emergence.rise() if rising else item.instrument.emergence.lower()
		if not error.is_empty():
			for entry in callbacks:
				if entry.node.finished.is_connected(entry.callback):
					entry.node.finished.disconnect(entry.callback)
			var rollback := _restore(scene, snapshot, false)
			return "Ensemble motion failed: %s%s" % [error, "; rollback failed: " + rollback if not rollback.is_empty() else ""]
	return ""


static func draw_bounds(scene: Node, plan: Dictionary, instruments: bool, envelopes: bool, collisions: bool = true) -> Node3D:
	var layer := Node3D.new()
	layer.name = "EnsemblePreviewBounds"
	scene.add_child(layer)
	layer.top_level = true
	layer.global_transform = Transform3D.IDENTITY
	var obstructions: Array = plan.get("obstructions", []) if collisions else []
	if not instruments and not envelopes and obstructions.is_empty():
		return layer
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = true
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for item in plan.items:
		if instruments:
			_wire_box(mesh, item.bounds, item.pose, Color(0.15, 1.0, 1.0))
		if envelopes:
			for box in item.cloud_boxes:
				_wire_box(mesh, box, Transform3D.IDENTITY, Color(1.0, 0.75, 0.1))
			_wire_circle(mesh, item.pose.origin, item.radius, Color(0.4, 1.0, 0.3))
	var cloud: Node3D = plan.conductor.cloud
	if instruments:
		var size: Vector3 = cloud.get_node("Volume").mesh.size
		_wire_box(mesh, AABB(-size * 0.5, size), plan.conductor_pose, Color(1.0, 0.3, 0.6))
		var figure: Node3D = cloud.get_node_or_null("Figurine")
		if figure != null:
			_wire_box(mesh, Bounds.model_bounds(figure), plan.conductor_pose * figure.transform, Color(1.0, 0.3, 0.6))
	if envelopes:
		_wire_circle(mesh, plan.conductor_pose.origin, plan.conductor_radius, Color(0.4, 1.0, 0.3))
	for index in obstructions.size():
		var obstruction: Dictionary = obstructions[index]
		_wire_box(mesh, obstruction.box, Transform3D.IDENTITY, Color(1.0, 0.1, 0.1))
		for box in obstruction.obstacle_boxes:
			_wire_box(mesh, box, Transform3D.IDENTITY, Color(1.0, 0.1, 0.1))
		mesh.surface_set_color(Color(1.0, 0.5, 0.05))
		for point in obstruction.terrain_points:
			for axis in [Vector3.RIGHT, Vector3.FORWARD]:
				mesh.surface_add_vertex(point - axis)
				mesh.surface_add_vertex(point + axis)
			mesh.surface_add_vertex(point)
			mesh.surface_add_vertex(Vector3(point.x, obstruction.box.position.y, point.z))
		var label := Label3D.new()
		label.text = str(index + 1)
		label.font_size = 64
		label.pixel_size = 0.1
		label.no_depth_test = true
		label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color(1.0, 0.3, 0.2)
		layer.add_child(label)
		label.position = obstruction.box.get_center()
		label.position.y = obstruction.box.end.y + 2.0
	mesh.surface_end()
	var lines := MeshInstance3D.new()
	lines.mesh = mesh
	lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.add_child(lines)
	return layer


static func _wire_box(mesh: ImmediateMesh, box: AABB, pose: Transform3D, color: Color) -> void:
	var corners := _corners(box)
	mesh.surface_set_color(color)
	for edge in [[0, 1], [0, 2], [0, 4], [1, 3], [1, 5], [2, 3], [2, 6], [3, 7], [4, 5], [4, 6], [5, 7], [6, 7]]:
		mesh.surface_add_vertex(pose * corners[edge[0]])
		mesh.surface_add_vertex(pose * corners[edge[1]])


static func _wire_circle(mesh: ImmediateMesh, center: Vector3, radius: float, color: Color) -> void:
	mesh.surface_set_color(color)
	for segment in 64:
		for endpoint in [segment, segment + 1]:
			var angle: float = TAU * endpoint / 64.0
			mesh.surface_add_vertex(center + Vector3(cos(angle) * radius, 0.1, sin(angle) * radius))


static func camera_view(scene: Node, conductor: Node, preset: String, instrument_id: String = "", underwater: bool = false, planned: Dictionary = {}) -> Dictionary:
	var selected := members(scene, conductor, true) if planned.is_empty() else {"items": planned.items}
	if selected.has("error"):
		return selected
	if preset not in VIEWS:
		return {"error": "Choose an ensemble camera preset."}
	var boxes: Array[AABB] = []
	for item in selected.items:
		if preset == "instrument" and item.instrument.instrument_id != instrument_id:
			continue
		boxes.append(FlightPath._bounds(item.instrument) if planned.is_empty() else item.pose * item.bounds)
		if not underwater:
			if not planned.is_empty():
				boxes.append_array(item.cloud_boxes)
			else:
				for musician in item.musicians:
					_append_cloud_boxes(boxes, musician.cloud)
				for canopy in item.get("canopies", []):
					_append_cloud_boxes(boxes, canopy)
	if boxes.is_empty():
		return {"error": "Select an assigned instrument for the close-up."}
	var player_bounds := _merge(boxes)
	if not underwater and preset not in ["instrument", "shoulder"]:
		if planned.is_empty():
			_append_cloud_boxes(boxes, conductor.cloud)
		else:
			var size: Vector3 = conductor.cloud.get_node("Volume").mesh.size
			boxes.append(planned.conductor_pose * AABB(-size * 0.5, size))
			var figure: Node3D = conductor.cloud.get_node_or_null("Figurine")
			if figure != null:
				boxes.append(planned.conductor_pose * figure.transform * Bounds.model_bounds(figure))
	var bounds := _merge(boxes)
	var front: Vector3 = conductor.cloud.global_position - player_bounds.get_center()
	front.y = 0.0
	front = front.normalized() if front.length_squared() > 0.001 else Basis(Vector3.UP, deg_to_rad(conductor.staging_settings.heading)).z
	var right := Vector3.UP.cross(front)
	var direction := (front + Vector3.UP * 0.35).normalized()
	var minimum := 3.0
	if preset in ["left", "right"]:
		direction = (front + right * (-1.0 if preset == "left" else 1.0) + Vector3.UP * 0.45).normalized()
	elif preset == "overhead":
		direction = Vector3.UP
	elif preset in ["side_left", "side_right"]:
		direction = right * (-1.0 if preset == "side_left" else 1.0)
	elif preset == "isometric":
		direction = (front + right + Vector3.UP).normalized()
	elif preset == "shoulder":
		var conductor_boxes: Array[AABB] = []
		_append_cloud_boxes(conductor_boxes, conductor.cloud)
		var conductor_bounds := _merge(conductor_boxes)
		var shoulder: Vector3 = Vector3(conductor_bounds.get_center().x, conductor_bounds.end.y + 2.0, conductor_bounds.get_center().z) + front * (conductor.staging_settings.camera_clearance + 2.0)
		direction = (shoulder - bounds.get_center()).normalized()
		minimum = shoulder.distance_to(bounds.get_center())
	if underwater:
		direction = (front + Vector3.DOWN * 0.6).normalized()
	var camera: Camera3D = scene.ocean.get_node("Camera")
	var half := tan(deg_to_rad(camera.fov) * 0.5)
	var aspect := FlightPath.root_aspect(scene)
	var horizontal := half if camera.keep_aspect == Camera3D.KEEP_WIDTH else half * aspect
	var vertical := half / aspect if camera.keep_aspect == Camera3D.KEEP_WIDTH else half
	var margin := 1.0 - float(conductor.staging_settings.camera_margin) / 100.0
	var safety = FlightPath.new()
	for instrument in scene.get_node("Instruments").objects:
		if instrument.enabled:
			safety.obstacles.append(FlightPath._bounds(instrument).grow(conductor.staging_settings.camera_clearance))
	var obstacles: Array[AABB] = []
	for cloud in scene.get_node("Clouds").objects:
		_append_cloud_boxes(obstacles, cloud)
	for box in obstacles:
		safety.obstacles.append(box.grow(conductor.staging_settings.camera_clearance))
	for attempt in 8:
		var up := -front if absf(direction.dot(Vector3.UP)) > 0.999 else Vector3.UP
		var basis := Basis.looking_at(-direction, up)
		var distance := minimum
		for point in _corners(bounds):
			var local := basis.transposed() * (point - bounds.get_center())
			distance = maxf(distance, local.z + maxf(absf(local.x) / (horizontal * margin), absf(local.y) / (vertical * margin)) + camera.near)
		var position := bounds.get_center() + direction * distance * 1.05
		for point in _corners(bounds):
			if -(basis.transposed() * (point - position)).z > camera.far:
				return {"error": "The ensemble exceeds the camera's far clipping distance. Increase that distance or choose an instrument close-up."}
		if underwater:
			var water_y: float = scene.ocean.get_node("Water").global_position.y
			if position.y > water_y - conductor.staging_settings.camera_clearance:
				position.y = water_y - conductor.staging_settings.camera_clearance
				direction = (position - bounds.get_center()).normalized()
				minimum = position.distance_to(bounds.get_center())
				continue
			if position.y < _terrain_ground(scene, position) + conductor.staging_settings.camera_clearance:
				return {"error": "Terrain blocks the underwater camera. Move the ensemble over deeper, clear water."}
			if safety.obstacles.any(func(box): return box.has_point(position)):
				minimum = distance * 1.5
				continue
			return {"transform": Transform3D(basis, position), "bounds": bounds, "label": "Below-water ensemble"}
		var height: float = safety._safe_height(scene, position, conductor.staging_settings.camera_clearance)
		if position.y >= height - 0.001:
			return {"transform": Transform3D(basis, position), "bounds": bounds, "label": VIEW_LABELS[VIEWS.find(preset)]}
		position.y = height + 0.1
		direction = (position - bounds.get_center()).normalized()
		minimum = position.distance_to(bounds.get_center())
	return {"error": "No clear camera position was found. Raise or relocate the ensemble and try again."}


static func _role(instrument: Node3D) -> int:
	return 0 if instrument.instrument_type in ["drum", "drum_kit"] else (1 if instrument.instrument_type == "piano" else 2)


static func _row(items: Array, depth: float, gap: float) -> void:
	var width := 0.0
	for item in items:
		width += item.radius * 2.0
	width += maxi(0, items.size() - 1) * gap
	var x := -width * 0.5
	for item in items:
		item.offset = Vector3(x + item.radius, 0.0, -depth)
		x += item.radius * 2.0 + gap


static func _largest_radius(items: Array) -> float:
	var radius := 0.0
	for item in items:
		radius = maxf(radius, item.radius)
	return radius


static func _radius(box: AABB, transform: Transform3D, origin: Vector3) -> float:
	var radius := 0.0
	for point in _corners(box):
		var relative := transform * point - origin
		radius = maxf(radius, Vector2(relative.x, relative.z).length())
	return radius


static func _cloud_radius(cloud: Node3D) -> float:
	var size: Vector3 = cloud.get_node("Volume").mesh.size
	var radius := _radius(AABB(-size * 0.5, size), cloud.global_transform, cloud.global_position)
	var figurine: Node3D = cloud.get_node_or_null("Figurine")
	if figurine != null:
		radius = maxf(radius, _radius(Bounds.model_bounds(figurine), figurine.global_transform, cloud.global_position))
	return radius


static func _figure_pose(cloud: Node3D, pose: Transform3D, height: float) -> Transform3D:
	var figure: Node3D = cloud.get_node("Figurine")
	var local := figure.transform
	local.origin.y += (height - cloud.get_node("Volume").mesh.size.y) * 0.25
	return pose * local


static func _append_cloud_boxes(boxes: Array[AABB], cloud: Node3D) -> void:
	var size: Vector3 = cloud.get_node("Volume").mesh.size
	boxes.append(cloud.global_transform * AABB(-size * 0.5, size))
	var figure: Node3D = cloud.get_node_or_null("Figurine")
	if figure != null:
		boxes.append(FlightPath._bounds(figure))


static func _corners(box: AABB) -> PackedVector3Array:
	var result := PackedVector3Array()
	for x in [box.position.x, box.end.x]:
		for y in [box.position.y, box.end.y]:
			for z in [box.position.z, box.end.z]:
				result.append(Vector3(x, y, z))
	return result


static func _merge(boxes: Array[AABB]) -> AABB:
	var result := boxes[0]
	for box in boxes:
		result = result.merge(box)
	return result


static func _ground_samples(box: AABB) -> PackedVector3Array:
	var result := PackedVector3Array()
	for x in [box.position.x, box.get_center().x, box.end.x]:
		for z in [box.position.z, box.get_center().z, box.end.z]:
			result.append(Vector3(x, box.position.y, z))
	return result


static func _ground(scene: Node, point: Vector3) -> float:
	return maxf(scene.ocean.get_node("Water").global_position.y, _terrain_ground(scene, point))


static func _terrain_ground(scene: Node, point: Vector3) -> float:
	var height := -INF
	var island = scene.get_node("Island")
	if island.is_visible_in_tree():
		var local: Vector3 = island.to_local(point)
		var ground: Vector2 = island.ground_at(Vector2(local.x, local.z))
		if is_finite(ground.x):
			height = maxf(height, island.to_global(Vector3(local.x, ground.x, local.z)).y)
	return height


static func _horizontal_overlap(a: AABB, b: AABB) -> bool:
	return a.position.x <= b.end.x and a.end.x >= b.position.x and a.position.z <= b.end.z and a.end.z >= b.position.z


static func _snapshot(conductor: Node, items: Array) -> Dictionary:
	var result := {"instruments": {}, "clouds": {}, "routes": conductor.routes.duplicate(true), "settings": conductor.staging_settings.duplicate(true)}
	var clouds: Array = [conductor.cloud]
	for item in items:
		var instrument: Node3D = item.instrument
		result.instruments[instrument.instrument_id] = {"node": instrument, "pose": instrument.global_transform, "emergence": instrument.emergence.settings_snapshot()}
		for musician in item.musicians:
			clouds.append(musician.cloud)
		for canopy in item.get("canopies", []):
			if not clouds.has(canopy):
				clouds.append(canopy)
	for cloud in clouds:
		var index: int = conductor.manager.objects.find(cloud)
		var musician: Node = conductor.manager.emitters[index]
		var data: Dictionary = conductor.manager.configurations[index]
		result.clouds[data.id] = {"node": cloud, "position": data.position.duplicate(), "rotation": data.rotation.duplicate(), "size": data.size.duplicate(),
			"map": musician.launch_map.duplicate(), "origin": musician.launch_origin, "basis": musician.launch_basis, "fit": musician.fit_centered,
			"figurine": data.figurine.duplicate(true), "target": musician.target_id, "rain_canopy": data.get("rain_canopy", false),
			"natural_canopy": data.get("natural_canopy", false)}
	return result


static func _same_snapshot(first: Dictionary, second: Dictionary) -> bool:
	var copies := [first.duplicate(true), second.duplicate(true)]
	for copy in copies:
		for entry in copy.instruments.values():
			for field in ["effects_time", "activity"]:
				entry.emergence.erase(field)
	return copies[0] == copies[1]


static func _restore(scene: Node, snapshot: Dictionary, restore_clouds: bool = true) -> String:
	var instruments = scene.get_node("Instruments")
	var clouds = scene.get_node("Clouds")
	for id in snapshot.instruments:
		if instruments.get_instrument(id) != snapshot.instruments[id].node:
			return "An arranged instrument was removed or replaced; undo is unavailable."
	for id in snapshot.clouds if restore_clouds else {}:
		var index: int = clouds.find_cloud_index(id)
		if index < 0 or clouds.objects[index] != snapshot.clouds[id].node:
			return "An arranged cloud was removed or replaced; undo is unavailable."
	for id in snapshot.instruments:
		snapshot.instruments[id].node.global_transform = snapshot.instruments[id].pose
		snapshot.instruments[id].node.emergence.restore_settings(snapshot.instruments[id].emergence, false)
	for id in snapshot.clouds if restore_clouds else {}:
		var index: int = clouds.find_cloud_index(id)
		var saved: Dictionary = snapshot.clouds[id]
		for key in ["position", "rotation", "size"]:
			clouds.configurations[index][key] = saved[key].duplicate()
		for key in ["rain_canopy", "natural_canopy"]:
			if saved[key]:
				clouds.configurations[index][key] = true
			else:
				clouds.configurations[index].erase(key)
		var musician: Node = clouds.emitters[index]
		if musician.target_id == saved.target:
			musician.launch_map = saved.map.duplicate()
			musician.launch_origin = saved.origin
			musician.launch_basis = saved.basis
			musician.fit_centered = saved.fit
		musician._filter_notes()
		clouds.update_cloud(index)
		musician.status_changed.emit()
	instruments.changed.emit()
	return ""
