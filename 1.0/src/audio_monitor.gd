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
	warning.tooltip_text = "Red: a peak reached 0 dBFS. Check audio: a stalled frame caused a monitoring gap. Click to reset held peaks and warnings."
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
	hint.text = "Output sample peaks (dBFS); aim for -6 to -3 on Master.\nYellow: above -1. Red: reached 0. Held peaks persist until reset.\nInstrument meters are after their limiters. Not a true-peak meter."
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
	for bus in rows.keys():
		if not sources.has(bus):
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
			rows[bus] = {"container": row, "label": label, "bar": bar, "value": value, "peak": -INF, "clipped": false}
		rows[bus].label.text = sources[bus]


func _db_text(value: float) -> String:
	return "silent" if value == -INF else "%.1f" % value


func _display(row: Dictionary, level: float) -> void:
	row.peak = maxf(row.peak, level)
	row.clipped = row.clipped or level >= 0.0
	row.bar.value = maxf(FLOOR_DB, level)
	var color := CLIP_COLOR if row.clipped else (WARNING_COLOR if level >= WARNING_DB else SAFE_COLOR)
	row.bar.modulate = color
	row.value.modulate = color
	row.value.text = "%s | peak %s%s" % [_db_text(level), _db_text(row.peak), " CLIP" if row.clipped else ""]


func _update_master(level: float) -> void:
	master_peak = maxf(master_peak, level)
	clipped = clipped or level >= 0.0
	master_bar.value = maxf(FLOOR_DB, level)
	master_value.text = _db_text(level)
	master_value.tooltip_text = "dBFS; held peak: " + _db_text(master_peak)
	master_bar.modulate = CLIP_COLOR if clipped else (WARNING_COLOR if level >= WARNING_DB else SAFE_COLOR)
	warning.text = "CLIPPED" if clipped else ("Check audio" if monitor_gap else "No clips")
	warning.modulate = CLIP_COLOR if clipped else (WARNING_COLOR if monitor_gap else Color.WHITE)


func _process(delta: float) -> void:
	refresh_elapsed += delta
	if refresh_elapsed >= 0.25:
		refresh_elapsed = 0.0
		_sync_sources()
	var master_linear := 0.0
	var frames := capture.get_frames_available()
	if frames > 0:
		for frame in capture.get_buffer(frames):
			master_linear = maxf(master_linear, maxf(absf(frame.x), absf(frame.y)))
	# Capture effects run before the bus fader; source peak queries run after it.
	var master_db := linear_to_db(master_linear) + AudioServer.get_bus_volume_db(0)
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
	monitor_gap = false
	capture_discards = capture.get_discarded_frames()
	monitor_status.text = ""
	for row in rows.values():
		row.peak = -INF
		row.clipped = false
		_display(row, -INF)
	_update_master(-INF)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_node_added):
		get_tree().node_added.disconnect(_node_added)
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
