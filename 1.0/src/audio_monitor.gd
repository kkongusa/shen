extends HBoxContainer

const MenuWindow = preload("res://menu_window.gd")
const FLOOR_DB := -60.0
const WARNING_DB := -1.0
const SAFE_COLOR := Color(0.3, 0.85, 0.45)
const WARNING_COLOR := Color(1.0, 0.75, 0.2)
const CLIP_COLOR := Color(1.0, 0.25, 0.25)

var app: Node
var rows: Dictionary = {}
var source_buses: Dictionary = {}
var routed_players: Dictionary = {}
var instrument_captures: Dictionary = {}
var source_limited := false
var source_sync_pending := false
var capture: AudioEffectCapture
var capture_discards := 0
var monitor_gap := false
var clipped := false
var master_peak := -INF
var refresh_elapsed := 0.0
var master_bar: ProgressBar
var master_value: Label
var warning: Button
var dialog: AcceptDialog
var source_list: VBoxContainer
var monitor_status: Label


func _ready() -> void:
	app = get_node("../../../..")
	name = "AudioMonitor"
	for category in ["Rain", "Fireworks", "Bonfire"]:
		source_buses[category] = app._create_audio_bus("Monitor" + category)
	_route_tree(app)
	get_tree().node_added.connect(_node_added)
	capture = AudioEffectCapture.new()
	capture.buffer_length = 0.5
	AudioServer.add_bus_effect(0, capture)
	var title := Label.new()
	title.text = "Master dBFS"
	add_child(title)
	master_bar = _bar()
	master_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(master_bar)
	master_value = Label.new()
	master_value.custom_minimum_size.x = 72
	add_child(master_value)
	warning = Button.new()
	warning.text = "No clips"
	warning.tooltip_text = "CLIPPED: Master reached 0 dBFS. Source limited: an instrument hit its limiter before Master. Check audio: monitoring missed samples. Click to reset."
	warning.pressed.connect(reset_peaks)
	add_child(warning)
	var details := Button.new()
	details.text = "Audio..."
	details.pressed.connect(func(): MenuWindow.open(dialog, Vector2i(640, 480)))
	add_child(details)
	dialog = AcceptDialog.new()
	dialog.title = "Audio levels"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	MenuWindow.configure(dialog)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(480, 300)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	var hint := Label.new()
	hint.custom_minimum_size.x = 420
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.text = "Output sample peaks (dBFS); aim for -6 to -3 on Master.\nCLIP: output reached 0. LIMITED: instrument input reached its limiter's clipping region, even if Master is safe. Lower ensemble gain for that instrument.\nHeld warnings persist until reset. Not a true-peak meter."
	layout.add_child(hint)
	var reset := Button.new()
	reset.text = "Reset peaks and clipping warnings"
	reset.pressed.connect(reset_peaks)
	layout.add_child(reset)
	monitor_status = Label.new()
	monitor_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(monitor_status)
	source_list = VBoxContainer.new()
	source_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_child(source_list)
	_sync_sources()
	_update_master(-INF)


func _bar() -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = FLOOR_DB
	bar.max_value = 0.0
	bar.value = FLOOR_DB
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(70, 14)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


func _node_added(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D:
		_route_player(node)
		if not instrument_captures.has(str(node.bus)):
			for receiver in app.get_node("Hail").receivers():
				if receiver.audio_bus == str(node.bus):
					_watch_instrument(str(node.bus))
					break
		if source_list != null and not source_sync_pending:
			source_sync_pending = true
			_sync_sources_deferred.call_deferred()


func _sync_sources_deferred() -> void:
	source_sync_pending = false
	_sync_sources()


func _route_tree(node: Node) -> void:
	_node_added(node)
	for child in node.get_children():
		_route_tree(child)


func _route_player(player: Node) -> void:
	if player.bus != &"Master" or not app.is_ancestor_of(player):
		return
	var branch := player.get_parent()
	while branch != null and branch.get_parent() != app:
		branch = branch.get_parent()
	if branch == null:
		return
	var category: String = {"Clouds": "Rain", "Fireworks": "Fireworks", "Bonfire": "Bonfire"}.get(str(branch.name), "")
	if category.is_empty():
		return
	player.bus = source_buses[category]
	routed_players[player.get_instance_id()] = weakref(player)


func _sync_sources() -> void:
	var sources := {"Master": "Master mix", app.ambient_bus: "Ocean and wind", app.music_bus: "Music / WAV"}
	for category in source_buses:
		sources[source_buses[category]] = category
	for receiver in app.get_node("Hail").receivers():
		if not receiver.audio_bus.is_empty():
			var label: String = receiver.instrument_label
			if label.is_empty():
				label = {"WaterReceiver": "Water splashes", "Drum": "Manual drum"}.get(str(receiver.name), str(receiver.name))
			sources[receiver.audio_bus] = label
			_watch_instrument(receiver.audio_bus)
	for bus in rows.keys():
		if not sources.has(bus):
			_remove_instrument_capture(bus)
			rows[bus].container.queue_free()
			rows.erase(bus)
	for bus in sources:
		if not rows.has(bus):
			var row := HBoxContainer.new()
			source_list.add_child(row)
			var label := Label.new()
			label.custom_minimum_size.x = 160
			label.clip_text = true
			row.add_child(label)
			var bar := _bar()
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(bar)
			var value := Label.new()
			value.custom_minimum_size.x = 200
			row.add_child(value)
			rows[bus] = {"container": row, "label": label, "bar": bar, "value": value, "peak": -INF, "clipped": false,
				"limited": false, "input_peak": -INF}
		rows[bus].label.text = sources[bus]


func _watch_instrument(bus: String) -> void:
	if instrument_captures.has(bus):
		return
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return
	for effect_index in AudioServer.get_bus_effect_count(index):
		var effect := AudioServer.get_bus_effect(index, effect_index)
		if effect is AudioEffectLimiter:
			var input := AudioEffectCapture.new()
			input.buffer_length = 0.5
			AudioServer.add_bus_effect(index, input, effect_index)
			instrument_captures[bus] = {"capture": input, "limiter": effect, "discarded": 0}
			return


func _remove_instrument_capture(bus: String) -> void:
	if not instrument_captures.has(bus):
		return
	var index := AudioServer.get_bus_index(bus)
	if index >= 0:
		for effect_index in AudioServer.get_bus_effect_count(index):
			if AudioServer.get_bus_effect(index, effect_index) == instrument_captures[bus].capture:
				AudioServer.remove_bus_effect(index, effect_index)
				break
	instrument_captures.erase(bus)


func _sample_peak(input: AudioEffectCapture) -> float:
	var peak := 0.0
	var frames := input.get_frames_available()
	if frames > 0:
		for frame in input.get_buffer(frames):
			peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	return linear_to_db(peak)


func _monitor_instruments() -> void:
	for bus in instrument_captures:
		var index := AudioServer.get_bus_index(bus)
		if index < 0 or not rows.has(bus):
			continue
		var watched: Dictionary = instrument_captures[bus]
		var input: AudioEffectCapture = watched.capture
		var level := _sample_peak(input)
		var discarded := input.get_discarded_frames()
		if discarded > watched.discarded:
			monitor_gap = true
			monitor_status.text = "Monitoring missed audio during a stalled frame; clipping may have gone undetected. Reset to clear."
			watched.discarded = discarded
		if AudioServer.is_bus_mute(index):
			continue
		var row: Dictionary = rows[bus]
		row.input_peak = maxf(row.input_peak, level)
		var limiter: AudioEffectLimiter = watched.limiter
		# Godot 4.3 applies makeup gain, then soft clipping, then the ceiling.
		var threshold := minf(limiter.threshold_db, -limiter.soft_clip_db - (limiter.ceiling_db - limiter.threshold_db))
		var active := false
		for effect_index in AudioServer.get_bus_effect_count(index):
			if AudioServer.get_bus_effect(index, effect_index) == limiter:
				active = AudioServer.is_bus_effect_enabled(index, effect_index) and not AudioServer.is_bus_bypassing_effects(index)
				break
		row.limited = row.limited or (active and level >= threshold)
		source_limited = source_limited or row.limited


func _db_text(value: float) -> String:
	return "silent" if value == -INF else "%.1f" % value


func _display(row: Dictionary, level: float) -> void:
	row.peak = maxf(row.peak, level)
	row.clipped = row.clipped or level >= 0.0
	row.bar.value = maxf(FLOOR_DB, level)
	var color := CLIP_COLOR if row.clipped or row.limited else (WARNING_COLOR if level >= WARNING_DB else SAFE_COLOR)
	row.bar.modulate = color
	row.value.modulate = color
	row.value.text = "%s | peak %s%s" % [_db_text(level), _db_text(row.peak), " CLIP" if row.clipped else ""]
	if row.limited:
		row.value.text += " LIMITED"
	row.value.tooltip_text = "Output sample peaks (dBFS)."
	if row.input_peak != -INF:
		row.value.tooltip_text += "\nPre-limiter held peak: " + _db_text(row.input_peak)


func _update_master(level: float) -> void:
	master_peak = maxf(master_peak, level)
	clipped = clipped or level >= 0.0
	master_bar.value = maxf(FLOOR_DB, level)
	master_value.text = _db_text(level)
	master_value.tooltip_text = "dBFS; held peak: " + _db_text(master_peak)
	master_bar.modulate = CLIP_COLOR if clipped else (WARNING_COLOR if level >= WARNING_DB else SAFE_COLOR)
	warning.text = "CLIPPED" if clipped else ("Source limited" if source_limited else ("Check audio" if monitor_gap else "No clips"))
	warning.modulate = CLIP_COLOR if clipped or source_limited else (WARNING_COLOR if monitor_gap else Color.WHITE)


func _process(delta: float) -> void:
	refresh_elapsed += delta
	if refresh_elapsed >= 0.25:
		refresh_elapsed = 0.0
		_sync_sources()
	_monitor_instruments()
	# Capture effects run before the bus fader; source peak queries run after it.
	var master_db := _sample_peak(capture) + AudioServer.get_bus_volume_db(0)
	if AudioServer.is_bus_mute(0):
		master_db = -INF
	var discarded := capture.get_discarded_frames()
	if discarded > capture_discards:
		monitor_gap = true
		monitor_status.text = "Monitoring missed audio during a stalled frame; clipping may have gone undetected. Reset to clear."
		capture_discards = discarded
	_update_master(master_db)
	for bus in rows:
		var index := AudioServer.get_bus_index(bus)
		if index < 0:
			continue
		var level := master_db if index == 0 else maxf(
			AudioServer.get_bus_peak_volume_left_db(index, 0), AudioServer.get_bus_peak_volume_right_db(index, 0))
		if AudioServer.is_bus_mute(index):
			level = -INF
		_display(rows[bus], level)


func reset_peaks() -> void:
	capture.clear_buffer()
	master_peak = -INF
	clipped = false
	source_limited = false
	monitor_gap = false
	capture_discards = capture.get_discarded_frames()
	monitor_status.text = ""
	for watched in instrument_captures.values():
		watched.capture.clear_buffer()
		watched.discarded = watched.capture.get_discarded_frames()
	for row in rows.values():
		row.peak = -INF
		row.clipped = false
		row.limited = false
		row.input_peak = -INF
		_display(row, -INF)
	_update_master(-INF)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_node_added):
		get_tree().node_added.disconnect(_node_added)
	for bus in instrument_captures.keys():
		_remove_instrument_capture(bus)
	for reference in routed_players.values():
		var player: Node = reference.get_ref()
		if is_instance_valid(player) and player.bus in source_buses.values():
			player.bus = &"Master"
	for effect in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, effect) == capture:
			AudioServer.remove_bus_effect(0, effect)
			break
	for bus in source_buses.values():
		var index := AudioServer.get_bus_index(bus)
		if index > 0:
			AudioServer.remove_bus(index)
