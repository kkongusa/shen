extends Button

const MenuWindow = preload("res://menu_window.gd")
const Moon = preload("res://moon.gd")
const Stage = preload("res://ensemble_stage.gd")

@onready var app = get_node("../../../../..")
@onready var clouds = app.get_node("Clouds")
@onready var instruments = app.get_node("Instruments")
@onready var hail = app.get_node("Hail")

var dialog: AcceptDialog
var cloud_choice: OptionButton
var instrument_choice: OptionButton
var ensemble_choice: OptionButton
var ensemble_status: Label
var ensemble_duration_status: Label
var ensemble_mix_rows: VBoxContainer
var ensemble_mix_inputs := {}
var ensemble_mix_labels := {}
var ensemble_id := ""
var displayed_ensemble := ""
var ensemble_transitioning := false
var cloud_id := ""
var instrument_id := "xylophone"
var displayed_instrument := ""
var displayed_cloud := ""
var picker_emitter: Node
var midi_dialog: FileDialog
var numbers: Dictionary = {}
var actions: Dictionary = {}
var toggles: Dictionary = {}
var sound: OptionButton
var instrument_glow_mode: OptionButton
var instrument_glow_color: ColorPickerButton
var progress: Label
var message: Label
var refresh_clock := 0.0
var weather_choice: OptionButton
var weather_seconds: SpinBox
var snow_amount: SpinBox
var sun_sliders: Dictionary = {}
var sun_size_mode: OptionButton
var moon_phase_choice: OptionButton
var moon_motion_choice: OptionButton
var moon_seconds: SpinBox
var moon_colors: Dictionary = {}


func receiver() -> Node3D:
	return instruments.get_instrument(instrument_id)


func emitter() -> Node:
	for index in clouds.configurations.size():
		if clouds.configurations[index].id == cloud_id:
			return clouds.emitters[index]
	return null


func ensemble() -> Node:
	var index: int = clouds.find_cloud_index(ensemble_id)
	if index < 0 or not clouds.conductors[index].enabled:
		return null
	return clouds.conductors[index]


func _ready() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Performance"
	dialog.ok_button_text = "Close"
	add_child(dialog)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 480)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	_toggle(layout, "camera_navigation", "Camera navigation while Performance is focused", func(value):
		app.ocean.get_node("Camera").set_navigation_window(dialog if value else null)
	)
	toggles.camera_navigation.tooltip_text = "W/A/S/D and Q/E move; hold right mouse to look. Text entry and other dialogs take priority."
	dialog.window_input.connect(func(event): app.ocean.get_node("Camera").navigation_window_input(dialog, event))
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			toggles.camera_navigation.set_pressed_no_signal(false)
			app.ocean.get_node("Camera").set_navigation_window(null)
	)
	_build_ensemble_controls(layout)
	var row := _row(layout, "Cloud")
	cloud_choice = OptionButton.new()
	cloud_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(cloud_choice)
	cloud_choice.item_selected.connect(func(index):
		_commit_focus()
		cloud_id = cloud_choice.get_item_metadata(index)
		_refresh()
	)
	_button(row, "new_cloud", "New", _create_cloud)
	row = _row(layout, "Instrument")
	instrument_choice = OptionButton.new()
	instrument_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(instrument_choice)
	instrument_choice.item_selected.connect(func(index):
		_commit_focus()
		instrument_id = instrument_choice.get_item_metadata(index)
		_refresh()
	)
	_toggle(row, "enabled", "On", func(value):
		_report(receiver().set_enabled(value))
		instruments.changed.emit()
	)
	_button(row, "reference", "Use as reference", func(): _report(emitter().set_target(instrument_id)))
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "midi", "Choose MIDI...", func():
		picker_emitter = emitter()
		midi_dialog.popup_centered_ratio(0.8)
	)
	_button(row, "play", "Play", func():
		app._stop_music()
		_report(emitter().play())
	)
	_button(row, "pause", "Pause", func(): emitter().set_paused(not emitter().paused); _refresh())
	_button(row, "stop", "Stop", func(): emitter().stop(); _refresh())
	row = HBoxContainer.new()
	layout.add_child(row)
	_toggle(row, "loop", "Loop", func(value):
		var score := emitter()
		_report(score.set_playback_options(value, score.custom_silence, score.silence_before, score.silence_after))
	)
	_toggle(row, "aimed", "Aimed hail", func(value): _report(emitter().set_aimed_trajectories(value)))
	_toggle(row, "velocity", "Ignore velocity", func(value): emitter().ignore_velocity = value)
	row = _row(layout, "Cloud drop height (m)")
	_number(row, "cloud_height", 0.5, 80.0, 0.1, func(value): emitter().drop_height = value)
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "place", "Place above instrument", func(): _commit_focus(); _report(emitter().place_above_reference()))
	_toggle(row, "keep_cloud_size", "Keep current size", func(value): emitter().set_keep_current_size(value))
	_button(row, "calibrate", "Calibrate", func(): _report(emitter().calibrate()))
	var grid := GridContainer.new()
	grid.columns = 2
	layout.add_child(grid)
	for key in ["duration", "clearance", "submerged_margin", "droplet_amount"]:
		row = _row(grid, {"duration": "Rise / lower (s)", "clearance": "Clearance (m)", "submerged_margin": "Depth margin (m)", "droplet_amount": "Droplets (%)"}[key])
		var limits: Array = instruments.Emergence.RANGES[key]
		_number(row, key, limits[0], limits[1], 1.0 if key == "droplet_amount" else 0.1, func(value): receiver().emergence.set(key, value))
	var emergence_actions := HFlowContainer.new()
	layout.add_child(emergence_actions)
	for action in ["prepare_submerged", "rise", "lower", "cancel"]:
		_button(emergence_actions, action, {"prepare_submerged": "Prepare submerged", "rise": "Rise / apply clearance", "lower": "Lower / apply depth", "cancel": "Cancel motion"}[action], func(): _emergence(action))
	row = _row(layout, "Manual hail height (m)")
	_number(row, "hail_height", 0.5, 8.0, 0.5, func(value): receiver().drop_height = value)
	_button(row, "drop", "Drop hail", _drop)
	_button(row, "clear", "Clear all hail", func(): hail.clear(); _refresh())
	row = _row(layout, "Instrument sound")
	sound = OptionButton.new()
	for title in instruments.Mallet.MalletSamples.BANK_NAMES:
		sound.add_item(title)
	row.add_child(sound)
	sound.item_selected.connect(func(index): receiver().sound_bank = index)
	row = _row(layout, "Instrument volume")
	_number(row, "volume", 0.0, 1.0, 0.01, func(value): receiver().set_volume(value))
	_build_instrument_glow(layout)
	_toggle(layout, "ring_out", "Full sample ring-out (global)", func(value): hail.full_ring_out = value)
	row = _row(layout, "Weather")
	weather_choice = OptionButton.new()
	for title in ["Clear Day", "Winter Snow", "Sunrise", "Moonlit Night"]:
		weather_choice.add_item(title)
	weather_choice.tooltip_text = "Preset for the next Apply. Active weather is shown in the status below."
	row.add_child(weather_choice)
	weather_seconds = SpinBox.new()
	weather_seconds.min_value = 0
	weather_seconds.max_value = 3600
	weather_seconds.value = 30
	weather_seconds.suffix = "s"
	weather_seconds.tooltip_text = "Transition duration. Sunrise starts at dawn and raises the sun to morning."
	row.add_child(weather_seconds)
	weather_seconds.get_line_edit().focus_exited.connect(weather_seconds.apply)
	_button(row, "weather_apply", "Apply", func():
		_commit_focus()
		_report(app.weather.set_preset(app.weather.PRESETS[weather_choice.selected], weather_seconds.value))
	)
	_button(row, "weather_off", "Off", func(): _report(app.weather.disable()))
	row = _row(layout, "Snow amount (%)")
	snow_amount = SpinBox.new()
	snow_amount.min_value = 0
	snow_amount.max_value = 100
	snow_amount.value = 100
	snow_amount.tooltip_text = "Scales decorative flakes in Winter Snow, independently of musical hail."
	row.add_child(snow_amount)
	snow_amount.get_line_edit().focus_exited.connect(snow_amount.apply)
	snow_amount.value_changed.connect(func(value): _report(app.weather.set_snow_strength(value / 100.0)))
	_button(row, "weather_cancel", "Hold weather", func(): app.weather.cancel(); _refresh())
	var sun_heading := Label.new()
	sun_heading.text = "Sun positioning (world-fixed)"
	layout.add_child(sun_heading)
	row = _row(layout, "Horizon direction (deg)")
	_sun_number(row, "sun_direction", 0.0, 360.0, 0.1, func(value): _report(app.weather.set_sun_direction(value)), true)
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "sun_camera", "Use camera heading", func(): _commit_focus(); _report(app.weather.use_camera_heading()))
	_button(row, "sun_reset", "Reset sun positioning", func(): _commit_focus(); _report(app.weather.reset_sun_position()))
	row = _row(layout, "Fixed elevation (deg)")
	_toggle(row, "sun_fixed", "Override", func(value): _report(app.weather.set_fixed_elevation(value)))
	_sun_number(row, "sun_elevation", -15.0, 85.0, 0.1, func(value): _report(app.weather.set_sun_elevation(value)))
	row = _row(layout, "Sunrise start / end (deg)")
	_sun_number(row, "sunrise_start", -15.0, 85.0, 0.1, func(value): _report(app.weather.set_sunrise_range(value, app.weather.sun_position.sunrise_end)))
	_sun_number(row, "sunrise_end", -15.0, 85.0, 0.1, func(value): _report(app.weather.set_sunrise_range(app.weather.sun_position.sunrise_start, value)))
	row = _row(layout, "Sunrise preview (%)")
	_sun_number(row, "sun_progress", 0.0, 100.0, 0.1, _preview_sunrise, true)
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "sun_preview", "Preview sunrise", func(): _commit_focus(); _preview_sunrise(numbers.sun_progress.value))
	_button(row, "sun_resume", "Resume sunrise", func(): _commit_focus(); _report(app.weather.resume_sunrise()))
	numbers.sun_direction.tooltip_text = "0 = world -Z; 90 = +X. Editing overrides preset direction until Reset. Weather must be enabled to see it."
	numbers.sun_elevation.tooltip_text = "Editing enables a fixed sun elevation. Uncheck Override to restore the preset animation."
	numbers.sunrise_start.tooltip_text = "Sunrise start elevation, -15 to 85 degrees. End must be higher than start."
	numbers.sunrise_end.tooltip_text = "Sunrise end elevation, -15 to 85 degrees. End must be higher than start."
	numbers.sun_progress.tooltip_text = "Scrub and hold a sunrise using the duration above (greater than zero). Apply restarts; Resume continues the held transition."
	sun_sliders.sun_direction.tooltip_text = numbers.sun_direction.tooltip_text
	sun_sliders.sun_progress.tooltip_text = numbers.sun_progress.tooltip_text
	row = _row(layout, "Sun size")
	sun_size_mode = OptionButton.new()
	sun_size_mode.add_item("Earth-realistic")
	sun_size_mode.add_item("Artistic")
	row.add_child(sun_size_mode)
	sun_size_mode.item_selected.connect(func(index):
		_commit_focus()
		_report(app.weather.set_sun_size_mode("earth" if index == 0 else "artistic"))
	)
	_button(row, "sun_size_reset", "Reset to Earth size", func(): _commit_focus(); _report(app.weather.reset_sun_size()))
	row = _row(layout, "Angular diameter (deg)")
	_sun_number(row, "sun_diameter", 0.524, 0.542, 0.001, func(value): _report(app.weather.set_sun_diameter(value)), true)
	row = _row(layout, "Sun glow strength")
	_sun_number(row, "sun_glow", 0.0, 3.0, 0.01, func(value): _report(app.weather.set_sun_glow(value)), true)
	numbers.sun_diameter.tooltip_text = "Earth: 0.524-0.542 deg (default 0.53). Artistic: 0.05-10 deg. Camera zoom changes apparent frame size, not this angle. Requires weather."
	numbers.sun_glow.tooltip_text = "Atmospheric halo only; zero hides the glow without hiding or resizing the disk."
	sun_size_mode.tooltip_text = "Returning to Earth-realistic clamps the diameter to Earth's range. Disk size does not change direct light energy, water reflection width or shadows."
	for key in ["sun_diameter", "sun_glow"]:
		sun_sliders[key].tooltip_text = numbers[key].tooltip_text
	row = _row(layout, "Moon (world-fixed)")
	_toggle(row, "moon_enabled", "On", func(value): _report(app.weather.moon.set_enabled(value)))
	_button(row, "moon_camera", "Use camera heading", func(): _commit_focus(); _report(app.weather.moon.use_camera_heading()))
	_button(row, "moon_reset", "Reset Moon", func(): _commit_focus(); _report(app.weather.moon.reset_settings()))
	for entry in [["direction", "Moon heading (deg)"], ["elevation", "Moon elevation (deg)"], ["diameter", "Moon diameter (deg)"], ["roll", "Moon tilt (deg)"]]:
		row = _row(layout, entry[1])
		var key: String = entry[0]
		var limits: Array = Moon.RANGES[key]
		_sun_number(row, "moon_" + key, limits[0], limits[1], 0.001 if key == "diameter" else 0.1, func(value): _report(app.weather.moon.set_parameter(key, value)), true)
		if key == "diameter":
			_button(row, "moon_earth_size", "Earth size", func(): _report(app.weather.moon.set_parameter("diameter", 0.518)))
	row = _row(layout, "Moon phase")
	moon_phase_choice = OptionButton.new()
	for title in ["New", "Waxing crescent", "First quarter", "Waxing gibbous", "Full", "Waning gibbous", "Last quarter", "Waning crescent"]:
		moon_phase_choice.add_item(title)
	row.add_child(moon_phase_choice)
	moon_phase_choice.item_selected.connect(func(index): _commit_focus(); _report(app.weather.moon.set_parameter("phase", index / 8.0)))
	row = _row(layout, "Lunar cycle (%)")
	_sun_number(row, "moon_phase", 0.0, 100.0, 0.1, func(value): _report(app.weather.moon.set_parameter("phase", value / 100.0)), true)
	for entry in [["detail", "Surface detail"], ["softness", "Surface softness"], ["haze", "Atmospheric haze"]]:
		var key: String = entry[0]
		var limits: Array = Moon.RANGES[key]
		row = _row(layout, entry[1])
		_sun_number(row, "moon_" + key, limits[0], limits[1], 0.01, func(value): _report(app.weather.moon.set_parameter(key, value)), true)
	var palette_row := HFlowContainer.new()
	layout.add_child(palette_row)
	for palette in Moon.PALETTES:
		_button(palette_row, "moon_palette_" + palette, palette, func(): _commit_focus(); _report(app.weather.moon.set_palette(palette)))
	_button(layout, "moon_appearance_reset", "Reset Moon appearance", func(): _commit_focus(); _report(app.weather.moon.reset_appearance()))
	_toggle(layout, "moon_link_colors", "Link glow and scene lighting to Moon color", func(value): _report(app.weather.moon.set_link_colors(value)))
	for entry in [["color", "Moon color"], ["glow_color", "Moon glow color"], ["light_color", "Moonlight color"]]:
		var key: String = entry[0]
		row = _row(layout, entry[1])
		var picker := ColorPickerButton.new()
		picker.edit_alpha = false
		picker.custom_minimum_size = Vector2(110, 28)
		picker.tooltip_text = "Choose any RGB/HSV/hex tint. Unlink colors to edit glow and scene moonlight independently."
		row.add_child(picker)
		picker.color_changed.connect(func(value): _report(app.weather.moon.set_color(key, value)))
		moon_colors[key] = picker
	var moon_grid := GridContainer.new()
	moon_grid.columns = 2
	layout.add_child(moon_grid)
	for entry in [["brightness", "Moon brightness"], ["earthshine", "Earthshine"], ["glow", "Moon glow"], ["light_energy", "Moonlight energy"], ["lower", "Lower elevation"], ["upper", "Upper elevation"]]:
		var key: String = entry[0]
		var limits: Array = Moon.RANGES[key]
		row = _row(moon_grid, entry[1])
		var step := 0.1 if key in ["lower", "upper"] else (0.001 if key in ["earthshine", "light_energy"] else 0.01)
		_sun_number(row, "moon_" + key, limits[0], limits[1], step, func(value): _report(app.weather.moon.set_parameter(key, value)))
	row = _row(layout, "Moon motion")
	moon_motion_choice = OptionButton.new()
	moon_motion_choice.add_item("Moonrise")
	moon_motion_choice.add_item("Moonset")
	row.add_child(moon_motion_choice)
	moon_seconds = SpinBox.new()
	moon_seconds.min_value = 0
	moon_seconds.max_value = 3600
	moon_seconds.value = 30
	moon_seconds.suffix = "s"
	moon_seconds.tooltip_text = "Duration for the next Moon start/preview. Zero applies the endpoint instantly; preview requires a positive duration."
	row.add_child(moon_seconds)
	moon_seconds.get_line_edit().focus_exited.connect(moon_seconds.apply)
	_button(row, "moon_start", "Start", func():
		_commit_focus()
		_report(app.weather.moon.start_motion("rise" if moon_motion_choice.selected == 0 else "set", moon_seconds.value))
	)
	row = _row(layout, "Moon preview (%)")
	_sun_number(row, "moon_progress", 0.0, 100.0, 0.1, _preview_moon, true)
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "moon_preview", "Preview Moon", func(): _commit_focus(); _preview_moon(numbers.moon_progress.value))
	_button(row, "moon_hold", "Hold Moon", func(): _report(app.weather.moon.hold_motion()))
	_button(row, "moon_resume", "Resume Moon", func(): _report(app.weather.moon.resume_motion()))
	numbers.moon_direction.tooltip_text = "Same world heading convention as the Sun. Weather must be enabled; Moonlit Night provides a dark look."
	numbers.moon_elevation.tooltip_text = "Manual elevation stops Moon motion. Rise/set use the lower/upper endpoints instead."
	numbers.moon_diameter.tooltip_text = "Angular diameter: Earth average 0.518 deg (roughly 0.488-0.568 over its orbit); wider 0.05-10 range is artistic."
	numbers.moon_phase.tooltip_text = "0/100 = New, 25 = First quarter, 50 = Full, 75 = Last quarter. Manual phase, not a calendar/astronomy prediction."
	numbers.moon_roll.tooltip_text = "Rotates lunar north and the illuminated limb together. Zero: waxing is lit on the right, waning on the left."
	numbers.moon_light_energy.tooltip_text = "Art-directed full-Moon direct illumination, scaled by phase and horizon visibility. No light below the horizon."
	numbers.moon_earthshine.tooltip_text = "Faint illumination of the unlit lunar surface. Zero hides the dark side entirely."
	numbers.moon_detail.tooltip_text = "Surface-marking contrast, 0 = smooth albedo, 1 = full texture detail. Does not remove the phase terminator."
	numbers.moon_softness.tooltip_text = "Artistic texture mip blur (0-5) and a softer disk edge; not an arcsecond-calibrated seeing simulation."
	numbers.moon_haze.tooltip_text = "Atmospheric optical depth (0 = clear). Air mass increases near the horizon, reducing disk contrast and dimming the disk, glow and direct moonlight."
	for key in ["direction", "elevation", "diameter", "roll", "phase", "detail", "softness", "haze"]:
		sun_sliders["moon_" + key].tooltip_text = numbers["moon_" + key].tooltip_text
	row = HBoxContainer.new()
	layout.add_child(row)
	_button(row, "capture", "Capture take...", func(): app.take_save_dialog.popup_centered_ratio(0.8))
	_button(row, "stop_capture", "Stop take", func(): app.take_capture.stop(); _refresh())
	_button(row, "export", "Render take...", func(): app.take_open_dialog.popup_centered_ratio(0.8))
	progress = Label.new()
	progress.custom_minimum_size.x = 530
	progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(progress)
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(message)
	midi_dialog = FileDialog.new()
	midi_dialog.access = FileDialog.ACCESS_FILESYSTEM
	midi_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	midi_dialog.filters = PackedStringArray(["*.mid, *.midi ; Standard MIDI files"])
	dialog.add_child(midi_dialog)
	midi_dialog.file_selected.connect(func(path):
		if is_instance_valid(picker_emitter) and clouds.emitters.has(picker_emitter):
			_report(picker_emitter.load_file(path))
		else:
			_report("The cloud that opened the MIDI picker was removed.")
		picker_emitter = null
	)
	midi_dialog.canceled.connect(func(): picker_emitter = null)
	pressed.connect(func(): _refresh(); MenuWindow.open(dialog, Vector2i(600, 620)))
	clouds.changed.connect(_refresh)
	clouds.playback_changed.connect(_refresh)
	instruments.changed.connect(_refresh)
	app.get_node("TakeCapture").status_changed.connect(func(text): message.text = text; _refresh())
	app.get_node("OfflineExport").status_changed.connect(func(text): message.text = text; _refresh())
	app.get_node("Weather").changed.connect(_refresh)
	call_deferred("_refresh")


func _build_ensemble_controls(layout: VBoxContainer) -> void:
	var title := Label.new()
	title.text = "Ensemble"
	layout.add_child(title)
	var row := _row(layout, "Conductor")
	ensemble_choice = OptionButton.new()
	ensemble_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ensemble_choice)
	ensemble_choice.item_selected.connect(func(index):
		_commit_focus()
		ensemble_id = ensemble_choice.get_item_metadata(index)
		_refresh()
	)
	var transport := HFlowContainer.new()
	layout.add_child(transport)
	_button(transport, "ensemble_play", "Play ensemble", func(): _ensemble_action("play"))
	_button(transport, "ensemble_pause", "Pause", func(): _ensemble_action("pause"))
	_button(transport, "ensemble_stop", "Stop", func(): _ensemble_action("stop"))
	_button(transport, "ensemble_rise", "Rise ensemble", func(): _ensemble_action("rise"))
	_button(transport, "ensemble_lower", "Lower ensemble", func(): _ensemble_action("lower"))
	row = _row(layout, "Ensemble rise / lower (s)")
	var duration_limits: Array = instruments.Emergence.RANGES.duration
	_number(row, "ensemble_duration", duration_limits[0], duration_limits[1], 0.1, _ensemble_duration, false)
	_button(row, "ensemble_duration_apply", "Apply to all", func():
		_commit_focus()
		_ensemble_duration(numbers.ensemble_duration.value)
	)
	ensemble_duration_status = Label.new()
	row.add_child(ensemble_duration_status)
	_toggle(layout, "ensemble_loop", "Loop ensemble", func(value): _ensemble_loop(value))
	row = _row(layout, "Ensemble volume (dB)")
	_number(row, "ensemble_gain", clouds.CloudConductor.MIN_GAIN_DB, clouds.CloudConductor.MAX_GAIN_DB,
		clouds.CloudConductor.GAIN_STEP_DB, func(value): _ensemble_gain(value), false)
	_button(row, "ensemble_auto", "Auto level", func(): _ensemble_action("auto"))
	_button(row, "ensemble_reset", "Reset trims", func(): _ensemble_action("reset"))
	ensemble_mix_rows = VBoxContainer.new()
	layout.add_child(ensemble_mix_rows)
	ensemble_status = Label.new()
	ensemble_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ensemble_status.custom_minimum_size.x = 520
	layout.add_child(ensemble_status)
	layout.add_child(HSeparator.new())
	var sound_title := Label.new()
	sound_title.text = "Global rain, hail and water (all clouds)"
	layout.add_child(sound_title)
	var rain_options := HFlowContainer.new()
	layout.add_child(rain_options)
	_toggle(rain_options, "rain_enabled", "Cloud rain", func(value): _change_rain("enabled", value))
	_toggle(rain_options, "rain_sound", "Rain ambience", func(value): _change_rain("sound", value))
	_toggle(rain_options, "rain_idle", "Idle canopy rain", func(value): _change_rain("idle_canopy", value))
	row = _row(layout, "Rain ambience volume (0-1)")
	_number(row, "rain_volume", 0.0, 1.0, 0.01, func(value): _change_rain("volume", value), false)
	row = _row(layout, "Hail water splash volume (0-1)")
	_number(row, "water_volume", 0.0, 1.0, 0.01, _water_volume_changed)
	numbers.water_volume.tooltip_text = "Water splash volume for hail from every cloud."
	row = _row(layout, "Hail glow brightness (0 = no glow)")
	var hail_limits: Array = hail.PreferencesFile.RANGES.hail_brightness
	_number(row, "hail_brightness", hail_limits[0], hail_limits[1], hail_limits[2], _hail_brightness_changed, false)
	numbers.hail_brightness.tooltip_text = "Live self-illumination for all musical hail. Shares Settings > Hail; preserves hail color and size."
	var note := Label.new()
	note.text = "Rain, hail brightness and splash controls apply to all clouds. Save defaults in Settings."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 520
	layout.add_child(note)
	layout.add_child(HSeparator.new())
	title = Label.new()
	title.text = "Individual cloud and instrument"
	layout.add_child(title)


func _build_instrument_glow(layout: VBoxContainer) -> void:
	var row := _row(layout, "Instrument glow")
	instrument_glow_mode = OptionButton.new()
	for label in ["Glow off", "Glow on rise / off when lowered", "Glow always on"]:
		instrument_glow_mode.add_item(label)
	row.add_child(instrument_glow_mode)
	instrument_glow_mode.item_selected.connect(func(index): _change_instrument_glow("mode", instruments.Glow.MODES[index]))
	instrument_glow_color = ColorPickerButton.new()
	instrument_glow_color.custom_minimum_size = Vector2(70, 28)
	instrument_glow_color.edit_alpha = false
	row.add_child(instrument_glow_color)
	instrument_glow_color.color_changed.connect(func(color): _change_instrument_glow("color", [color.r, color.g, color.b]))
	for key in instruments.Glow.RANGES:
		row = _row(layout, {"energy": "Instrument glow brightness", "tint": "Glow color blend (0 = original, 1 = selected)", "fade_seconds": "Glow fade in / out (s, 0 = instant)"}[key])
		var limits: Array = instruments.Glow.RANGES[key]
		_number(row, "glow_" + key, limits[0], limits[1], limits[2], func(value): _change_instrument_glow(key, value), false)


func _change_instrument_glow(key: String, value: Variant) -> void:
	var selected := receiver()
	if selected == null:
		_report("Select an instrument before adjusting its glow.")
		return
	var settings: Dictionary = selected.glow.settings.duplicate(true)
	settings[key] = value
	var error: String = selected.glow.configure(settings)
	if not error.is_empty():
		_refresh_instrument_glow(true)
	_report(error)


func _refresh_instrument_glow(discard_edits: bool = false) -> void:
	var selected := receiver()
	var locked: bool = selected == null or selected.glow.locked()
	var changed := discard_edits or displayed_instrument != instrument_id
	instrument_glow_mode.disabled = locked
	instrument_glow_color.disabled = locked
	if changed or locked:
		instrument_glow_color.get_popup().hide()
	if selected != null:
		instrument_glow_mode.select(instruments.Glow.MODES.find(selected.glow.settings.mode))
		if not instrument_glow_color.get_popup().visible:
			var color: Array = selected.glow.settings.color
			instrument_glow_color.color = Color(color[0], color[1], color[2])
	for key in instruments.Glow.RANGES:
		numbers["glow_" + key].editable = not locked
		if selected != null:
			_sync_number("glow_" + key, selected.glow.settings[key], changed)


func _row(parent: Node, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _button(parent: Node, key: String, title: String, action: Callable) -> void:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	actions[key] = button


func _toggle(parent: Node, key: String, title: String, action: Callable) -> void:
	var toggle := CheckBox.new()
	toggle.text = title
	parent.add_child(toggle)
	toggle.toggled.connect(action)
	toggles[key] = toggle


func _number(parent: Node, key: String, minimum: float, maximum: float, step: float, action: Callable, notify_instruments: bool = true) -> void:
	var input := SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = step
	input.custom_minimum_size.x = 105
	parent.add_child(input)
	input.value_changed.connect(func(value):
		action.call(value)
		if key == "cloud_height":
			clouds.playback_changed.emit()
		elif key != "water_volume" and notify_instruments:
			instruments.changed.emit()
	)
	input.get_line_edit().focus_exited.connect(input.apply)
	numbers[key] = input


func _water_volume_locked() -> bool:
	return hail.replaying or app.take_capture.active or app.offline_export.active \
		or app.recorder.state != app.recorder.State.IDLE


func _water_volume_changed(value: float) -> void:
	var water = app.get_node("WaterReceiver")
	if _water_volume_locked():
		numbers.water_volume.set_value_no_signal(water.volume)
		return
	water.set_volume(value)


func _change_rain(key: String, value: Variant) -> void:
	if _water_volume_locked():
		_refresh()
		return
	var rain: Dictionary = clouds.rain.duplicate(true)
	rain[key] = value
	var error: String = clouds.validate_rain(rain)
	if error.is_empty():
		clouds.apply_rain(rain)
		if app.general_settings.dialog.visible:
			app.general_settings._fill_rain(clouds.rain, true)
			app.general_settings._update_rain_controls()
	_report(error)


func _hail_brightness_changed(value: float) -> void:
	if _water_volume_locked():
		numbers.hail_brightness.set_value_no_signal(hail.appearance.brightness)
		_report("Hail brightness is locked during recording, capture, export or replay.")
		return
	var appearance: Dictionary = hail.appearance.duplicate(true)
	appearance.brightness = value
	var error: String = hail.apply_appearance(appearance)
	if error.is_empty() and app.general_settings.dialog.visible:
		app.general_settings._fill_hail(true)
	_report(error)


func _ensemble_action(action: String) -> void:
	_commit_focus()
	var current := ensemble()
	if current == null:
		_report("Select an enabled conductor in Clouds... first.")
		return
	if action in ["play", "pause", "stop"] and (hail.replaying or app.offline_export.active):
		_report("Ensemble transport is unavailable during replay or offline export.")
		return
	if action in ["play", "pause"] and app.preview_paused:
		_report("Resume the preview before changing ensemble playback.")
		return
	if action == "play" and (current.active or current.ensemble_cue_pending):
		_report("Stop the ensemble and finish any pending cue before playing.")
		return
	if action in ["rise", "lower"] and current.ensemble_cue_pending:
		_report("An ensemble cue is already in progress.")
		return
	var error := ""
	match action:
		"play":
			error = current.play()
			if error.is_empty():
				app._stop_music()
		"pause":
			current.set_paused(not current.paused)
		"stop":
			current.stop()
		"rise", "lower":
			error = Stage.move_ensemble(app, current, action == "rise")
			if error.is_empty():
				app.status.text = current.status
		"auto":
			error = current.auto_level_mix()
		"reset":
			error = current.reset_mix_trims()
	_report(error)


func _ensemble_loop(value: bool) -> void:
	var current := ensemble()
	if current == null:
		_report("Select an enabled conductor first.")
	elif hail.replaying or app.offline_export.active or app.preview_paused or current.ensemble_cue_pending:
		_report("Finish replay, export or the pending cue and resume preview before changing ensemble looping.")
	else:
		_report(current.set_loop(value))


func _ensemble_gain(value: float, instrument_id: String = "") -> void:
	if ensemble_transitioning:
		return
	var current := ensemble()
	_report("Select an enabled conductor first." if current == null else current.set_mix_gain(value, instrument_id))


func _ensemble_duration(value: float) -> void:
	if ensemble_transitioning:
		return
	var current := ensemble()
	var error := Stage.guard(app, current, true)
	if error.is_empty() and current.ensemble_cue_pending:
		error = "An ensemble cue is already in progress."
	var limits: Array = instruments.Emergence.RANGES.duration
	if error.is_empty() and (not is_finite(value) or value < limits[0] or value > limits[1]):
		error = "Ensemble rise / lower duration must be between %.1f and %.0f seconds." % limits
	var members := {}
	if error.is_empty():
		members = Stage.members(app, current, true)
		error = members.get("error", "")
	if error.is_empty():
		for item in members.items:
			item.instrument.emergence.duration = value
		instruments.changed.emit()
	_report(error)


func _sun_number(parent: Node, key: String, minimum: float, maximum: float, step: float, action: Callable, slider: bool = false) -> void:
	if slider:
		var control := HSlider.new()
		control.custom_minimum_size.x = 120
		parent.add_child(control)
		sun_sliders[key] = control
	_number(parent, key, minimum, maximum, step, action, false)
	if slider:
		numbers[key].share(sun_sliders[key])


func _commit_focus() -> void:
	var focused := dialog.gui_get_focus_owner()
	if focused != null:
		focused.release_focus()


func _preview_sunrise(percent: float) -> void:
	_commit_focus()
	weather_choice.select(2)
	_report(app.weather.preview_sunrise(percent / 100.0, weather_seconds.value))


func _preview_moon(percent: float) -> void:
	_commit_focus()
	_report(app.weather.moon.start_motion("rise" if moon_motion_choice.selected == 0 else "set", moon_seconds.value, percent / 100.0, true))


func _report(error: String) -> void:
	message.text = error
	if not error.is_empty():
		app.status.text = "Performance: " + error
	_refresh()


func _create_cloud() -> void:
	var index: int = clouds.create_cloud()
	if index < 0:
		_report("Cloud limit reached. Delete a cloud in Clouds... first.")
		return
	cloud_id = clouds.configurations[index].id
	_refresh()


func _emergence(action: String) -> void:
	_commit_focus()
	if action == "cancel":
		receiver().emergence.cancel()
		_refresh()
	else:
		_report(receiver().emergence.call(action))


func _drop() -> void:
	_commit_focus()
	var selected := receiver()
	var notes: Array[int] = []
	if selected.instrument_type in ["mallet", "piano"]:
		notes.append(selected.manual_note - selected.FIRST_NOTE)
	_report(selected.drop(notes))


func _sync_number(key: String, value: float, changed: bool = false) -> void:
	var input: SpinBox = numbers[key]
	if changed or not input.get_line_edit().has_focus():
		input.set_value_no_signal(value)
		if changed:
			input.get_line_edit().text = str(input.value)


func _sync_choices(control: OptionButton, items: Array, selected: String) -> void:
	var changed := control.item_count != items.size()
	if not changed:
		for index in items.size():
			if control.get_item_text(index) != items[index][1] or control.get_item_metadata(index) != items[index][0]:
				changed = true
				break
	if changed:
		control.clear()
		for item in items:
			control.add_item(item[1])
			control.set_item_metadata(control.item_count - 1, item[0])
	for index in items.size():
		if items[index][0] == selected and control.selected != index:
			control.select(index)
	control.disabled = items.is_empty()


func _refresh_ensemble() -> void:
	var items := []
	for index in clouds.configurations.size():
		if clouds.conductors[index].enabled:
			items.append([clouds.configurations[index].id, "Cloud %d conductor" % (index + 1)])
	if ensemble() == null:
		var focused := dialog.gui_get_focus_owner()
		if not ensemble_id.is_empty() and focused != null and (focused == numbers.ensemble_gain.get_line_edit() \
				or focused == numbers.ensemble_duration.get_line_edit() \
				or ensemble_mix_inputs.values().any(func(input): return focused == input.get_line_edit())):
			ensemble_transitioning = true
			focused.release_focus()
			ensemble_transitioning = false
			message.text = "Uncommitted ensemble edit discarded because its conductor is no longer available."
		ensemble_id = items[0][0] if not items.is_empty() else ""
	var has_ensemble := not items.is_empty()
	if not has_ensemble:
		items.append(["", "No configured ensemble"])
	_sync_choices(ensemble_choice, items, ensemble_id)
	ensemble_choice.disabled = not has_ensemble
	var current := ensemble()
	var replay: bool = hail.replaying or app.offline_export.active
	var ready: bool = current != null and not current.active and not current.ensemble_cue_pending and not replay and not app.preview_paused
	actions.ensemble_play.disabled = not ready or current.path.is_empty() or current.routes.is_empty()
	actions.ensemble_pause.disabled = current == null or not current.active or replay or app.preview_paused
	actions.ensemble_pause.text = "Resume" if current != null and current.paused else "Pause"
	actions.ensemble_stop.disabled = current == null or not current.active or replay
	toggles.ensemble_loop.disabled = not ready
	toggles.ensemble_loop.set_pressed_no_signal(current != null and current.looping)
	var motion_error := Stage.guard(app, current, true)
	if motion_error.is_empty() and current.ensemble_cue_pending:
		motion_error = "An ensemble cue is already in progress."
	if motion_error.is_empty():
		motion_error = Stage.members(app, current, true).get("error", "")
	actions.ensemble_rise.disabled = not motion_error.is_empty()
	actions.ensemble_lower.disabled = not motion_error.is_empty()
	actions.ensemble_rise.tooltip_text = motion_error
	actions.ensemble_lower.tooltip_text = motion_error
	numbers.ensemble_duration.editable = motion_error.is_empty()
	actions.ensemble_duration_apply.disabled = not motion_error.is_empty()
	numbers.ensemble_duration.tooltip_text = motion_error if not motion_error.is_empty() else \
		"Seconds for all assigned instruments, including Rain Canopy players. Smaller is faster. Mixed: edit the value or use Apply to all to share the displayed duration."

	var labels := {}
	var assigned: Array = []
	if current != null:
		assigned = current.mix_instruments().values()
		for instrument in assigned:
			labels[instrument.instrument_id] = instrument.instrument_label
	ensemble_duration_status.text = ""
	if not assigned.is_empty():
		var seconds: float = assigned[0].emergence.duration
		_sync_number("ensemble_duration", seconds, displayed_ensemble != ensemble_id)
		if assigned.any(func(instrument): return not is_equal_approx(instrument.emergence.duration, seconds)):
			ensemble_duration_status.text = "Mixed"
	if labels != ensemble_mix_labels:
		ensemble_mix_labels = labels
		ensemble_mix_inputs.clear()
		for child in ensemble_mix_rows.get_children():
			ensemble_mix_rows.remove_child(child)
			child.queue_free()
		for id in labels:
			var input := SpinBox.new()
			input.min_value = clouds.CloudConductor.MIN_GAIN_DB
			input.max_value = clouds.CloudConductor.MAX_GAIN_DB
			input.step = clouds.CloudConductor.GAIN_STEP_DB
			input.custom_minimum_size.x = 105
			_row(ensemble_mix_rows, labels[id] + " trim (dB)").add_child(input)
			input.value_changed.connect(func(value): _ensemble_gain(value, id))
			input.get_line_edit().focus_exited.connect(input.apply)
			ensemble_mix_inputs[id] = input
	var mix_locked: bool = current == null or current.mix_locked()
	numbers.ensemble_gain.editable = not mix_locked
	_sync_number("ensemble_gain", current.master_gain_db if current != null else 0.0, displayed_ensemble != ensemble_id)
	actions.ensemble_auto.disabled = mix_locked or labels.size() < 2
	actions.ensemble_reset.disabled = mix_locked or current.instrument_gains_db.is_empty()
	for id in ensemble_mix_inputs:
		var input: SpinBox = ensemble_mix_inputs[id]
		input.editable = not mix_locked
		if displayed_ensemble != ensemble_id or not input.get_line_edit().has_focus():
			input.set_value_no_signal(current.instrument_gains_db.get(id, 0.0))
	displayed_ensemble = ensemble_id
	if current == null:
		ensemble_status.text = "Configure an ensemble in Clouds... > Conductor."
	else:
		ensemble_status.text = ("%s\n" % current.selected_path.get_file() if not current.selected_path.is_empty() else "") + current.status
		if current.active and not current.members.is_empty():
			ensemble_status.text += "\n" + current.members[0].progress_text()

	var rain_locked := _water_volume_locked()
	toggles.rain_enabled.disabled = rain_locked
	toggles.rain_sound.disabled = rain_locked or not clouds.rain.enabled
	toggles.rain_idle.disabled = rain_locked or not clouds.rain.enabled
	toggles.rain_enabled.set_pressed_no_signal(clouds.rain.enabled)
	toggles.rain_sound.set_pressed_no_signal(clouds.rain.sound)
	toggles.rain_idle.set_pressed_no_signal(clouds.rain.idle_canopy)
	numbers.rain_volume.editable = not rain_locked and clouds.rain.enabled and clouds.rain.sound
	_sync_number("rain_volume", clouds.rain.volume)


func _refresh() -> void:
	if not is_instance_valid(progress):
		return
	_refresh_ensemble()
	if emitter() == null:
		cloud_id = clouds.configurations[0].id if not clouds.configurations.is_empty() else ""
	if receiver() == null:
		instrument_id = instruments.objects[0].instrument_id if not instruments.objects.is_empty() else ""
	var cloud_items := []
	for index in clouds.configurations.size():
		cloud_items.append([clouds.configurations[index].id, "Cloud %d%s" % [index + 1, " (conductor)" if clouds.conductors[index].enabled else ""]])
	_sync_choices(cloud_choice, cloud_items, cloud_id)
	var instrument_items := []
	for item in instruments.objects:
		instrument_items.append([item.instrument_id, item.instrument_label])
	_sync_choices(instrument_choice, instrument_items, instrument_id)
	var score := emitter()
	var selected := receiver()
	var replay: bool = hail.replaying or app.get_node("OfflineExport").active
	var available: bool = selected != null and selected.enabled and not replay
	var moving: bool = selected != null and selected.emergence.is_active()
	var conducted: bool = score != null and is_instance_valid(score.conductor_owner)
	var conductor_role: bool = score != null and clouds.conductor_for(score.cloud).enabled
	var locked: bool = score == null or score.active or conducted or conductor_role or replay
	for key in ["midi", "play", "place", "calibrate", "reference"]:
		actions[key].disabled = locked or app.preview_paused
	actions.play.disabled = actions.play.disabled or score.notes.is_empty()
	var stable: bool = score != null and is_instance_valid(score.instrument) and score.instrument.enabled and (score.instrument.emergence == null or score.instrument.emergence.is_playable())
	actions.place.disabled = actions.place.disabled or not stable
	var water_reference: bool = score != null and score.target_id == "water"
	actions.place.text = "Place above water" if water_reference else "Place above instrument"
	toggles.keep_cloud_size.disabled = actions.place.disabled or water_reference
	toggles.keep_cloud_size.set_pressed_no_signal(score != null and not water_reference and score.keep_current_size)
	actions.calibrate.disabled = actions.calibrate.disabled or not stable
	actions.reference.disabled = actions.reference.disabled or selected == null
	actions.pause.disabled = score == null or not score.active or conducted or conductor_role or replay or app.preview_paused
	actions.pause.text = "Resume" if score != null and score.paused else "Pause"
	actions.stop.disabled = score == null or conducted or conductor_role or replay
	actions.new_cloud.disabled = replay or clouds.objects.size() >= clouds.MAX_CLOUDS
	actions.drop.disabled = not available or not selected.emergence.is_playable() or app.preview_paused
	actions.clear.disabled = replay
	for key in ["prepare_submerged", "rise", "lower", "cancel"]:
		actions[key].disabled = not available or app.preview_paused or (not moving if key == "cancel" else moving)
	for key in ["loop", "aimed"]:
		toggles[key].disabled = locked
	toggles.velocity.disabled = score == null or conductor_role or replay
	toggles.enabled.disabled = selected == null or replay
	toggles.enabled.set_pressed_no_signal(selected != null and selected.enabled)
	toggles.ring_out.disabled = replay
	toggles.ring_out.set_pressed_no_signal(hail.full_ring_out)
	if score != null:
		toggles.loop.set_pressed_no_signal(score.loop_enabled)
		toggles.aimed.set_pressed_no_signal(score.aimed_trajectories)
		toggles.velocity.set_pressed_no_signal(score.ignore_velocity)
		_sync_number("cloud_height", score.drop_height, displayed_cloud != cloud_id)
	numbers.cloud_height.editable = not locked
	for key in ["duration", "clearance", "submerged_margin", "droplet_amount", "hail_height", "volume"]:
		numbers[key].editable = selected != null and not replay and (not moving or key in ["droplet_amount", "volume"])
		if selected != null:
			var value: float = selected.emergence.get(key) if key in instruments.Emergence.RANGES else (selected.drop_height if key == "hail_height" else selected.volume)
			_sync_number(key, value, displayed_instrument != instrument_id)
	sound.disabled = selected == null or selected.instrument_type != "mallet" or replay
	if not sound.disabled:
		sound.select(selected.sound_bank)
	_refresh_instrument_glow()
	numbers.water_volume.editable = not _water_volume_locked()
	_sync_number("water_volume", app.get_node("WaterReceiver").volume)
	numbers.hail_brightness.editable = not _water_volume_locked()
	_sync_number("hail_brightness", hail.appearance.brightness)
	var busy: bool = app.take_capture.active or app.offline_export.active or app.recorder.state != app.recorder.State.IDLE
	actions.capture.disabled = busy or app.preview_paused or replay
	actions.stop_capture.disabled = not app.take_capture.active
	actions.export.disabled = busy
	for key in ["weather_apply", "weather_off", "weather_cancel"]:
		actions[key].disabled = replay or app.preview_paused
	actions.weather_cancel.disabled = actions.weather_cancel.disabled or not app.weather.operation_active
	weather_choice.disabled = replay
	weather_seconds.editable = not replay
	snow_amount.editable = not replay and not app.preview_paused
	if not snow_amount.get_line_edit().has_focus():
		snow_amount.set_value_no_signal(app.weather.snow_strength * 100.0)
	var sun_locked: bool = replay or app.preview_paused
	for key in ["sun_camera", "sun_reset", "sun_preview", "sun_resume", "sun_size_reset"]:
		actions[key].disabled = sun_locked
	actions.sun_resume.disabled = sun_locked or not app.weather.enabled or app.weather.preset != "sunrise" or not app.weather.transition_held or app.weather.elapsed >= app.weather.duration or app.weather.sun_position.fixed_elevation
	toggles.sun_fixed.disabled = sun_locked
	toggles.sun_fixed.set_pressed_no_signal(app.weather.sun_position.fixed_elevation)
	sun_size_mode.disabled = sun_locked
	sun_size_mode.select(0 if app.weather.sun_appearance.mode == "earth" else 1)
	var diameter_limits: Array = app.weather.SUN_DIAMETER_RANGES[app.weather.sun_appearance.mode]
	numbers.sun_diameter.set_block_signals(true)
	numbers.sun_diameter.min_value = diameter_limits[0]
	numbers.sun_diameter.max_value = diameter_limits[1]
	numbers.sun_diameter.set_block_signals(false)
	for key in ["sun_direction", "sun_elevation", "sunrise_start", "sunrise_end", "sun_progress", "sun_diameter", "sun_glow"]:
		numbers[key].editable = not sun_locked
	for slider in sun_sliders.values():
		slider.editable = not sun_locked
	_sync_number("sun_direction", app.weather.sun_heading())
	_sync_number("sun_elevation", app.weather.sun_position.elevation)
	_sync_number("sunrise_start", app.weather.sun_position.sunrise_start)
	_sync_number("sunrise_end", app.weather.sun_position.sunrise_end)
	_sync_number("sun_diameter", app.weather.sun_appearance.diameter)
	_sync_number("sun_glow", app.weather.sun_appearance.glow)
	var sun_progress: float = 0.0
	if app.weather.enabled and app.weather.preset == "sunrise":
		sun_progress = app.weather.elapsed / app.weather.duration * 100.0 if app.weather.duration > 0.0 else 100.0
	_sync_number("sun_progress", sun_progress)
	var moon = app.weather.moon
	toggles.moon_enabled.disabled = sun_locked
	toggles.moon_enabled.set_pressed_no_signal(moon.state.enabled)
	moon_phase_choice.disabled = sun_locked
	moon_phase_choice.select(int(floor(float(moon.state.phase) * 8.0 + 0.5)) % 8)
	moon_motion_choice.disabled = sun_locked
	moon_seconds.editable = not sun_locked
	toggles.moon_link_colors.disabled = sun_locked
	toggles.moon_link_colors.set_pressed_no_signal(moon.state.link_colors)
	for key in moon_colors:
		var picker: ColorPickerButton = moon_colors[key]
		picker.disabled = sun_locked or (moon.state.link_colors and key != "color")
		if not picker.get_popup().visible:
			picker.color = moon.color_for(key)
	for palette in Moon.PALETTES:
		actions["moon_palette_" + palette].disabled = sun_locked
	actions.moon_appearance_reset.disabled = sun_locked
	for key in moon.RANGES:
		if key in ["elapsed", "duration"]:
			continue
		var value: float = moon.state[key]
		if key == "phase":
			value *= 100.0
		elif key == "elevation":
			value = moon.elevation()
		numbers["moon_" + key].editable = not sun_locked
		_sync_number("moon_" + key, value)
	for key in ["moon_camera", "moon_reset", "moon_earth_size"]:
		actions[key].disabled = sun_locked
	for key in ["moon_start", "moon_preview", "moon_hold", "moon_resume"]:
		actions[key].disabled = sun_locked or not app.weather.enabled
	actions.moon_resume.disabled = actions.moon_resume.disabled or not moon.state.enabled or not moon.state.held or moon.state.motion == "idle" or moon.state.elapsed >= moon.state.duration
	actions.moon_hold.disabled = actions.moon_hold.disabled or moon.state.held or moon.state.motion == "idle" or moon.state.elapsed >= moon.state.duration
	numbers.moon_progress.editable = not sun_locked and app.weather.enabled
	sun_sliders.moon_progress.editable = numbers.moon_progress.editable
	_sync_number("moon_progress", (moon.state.elapsed / moon.state.duration * 100.0 if moon.state.duration > 0.0 else 100.0) if moon.state.motion != "idle" else 0.0)
	displayed_instrument = instrument_id
	displayed_cloud = cloud_id
	_update_progress()


func _update_progress() -> void:
	var score := emitter()
	var selected := receiver()
	var reference := ""
	var song := "No MIDI selected"
	var cloud_status := "Create a cloud to play MIDI."
	if score != null:
		reference = score.instrument.instrument_label if is_instance_valid(score.instrument) else "missing"
		if score.target_id == "water":
			reference = "Water"
		var current = clouds.conductor_for(score.cloud)
		if current.enabled:
			song = current.selected_path.get_file() if not current.selected_path.is_empty() else song
			cloud_status = "Conductor: use Ensemble controls above; configure in Clouds > Conductor. " + current.status
		elif is_instance_valid(score.conductor_owner):
			song = score.conductor_owner.selected_path.get_file()
			cloud_status = "Conducted reference: %s. %s" % [reference, score.progress_text()]
		else:
			song = score.selected_path.get_file() if not score.selected_path.is_empty() else song
			cloud_status = "Reference: %s. %s" % [reference, score.progress_text()]
	var weather_status := "Off"
	if app.weather.enabled:
		weather_status = app.weather.preset.replace("_", " ")
		weather_status += " (transitioning)" if app.weather.operation_active else (" (held)" if app.weather.transition_held else "")
		weather_status += ", sun %.1f deg / %.1f deg high" % [app.weather.sun_heading(), app.weather.current_look().elevation]
		weather_status += ", disk %.3f deg" % app.weather.sun_appearance.diameter
		if app.weather.moon.state.enabled:
			weather_status += "\nMoon: %s, %.0f%% lit, %.1f deg high%s" % [
				app.weather.moon.phase_name(), app.weather.moon.illuminated_fraction() * 100.0,
				app.weather.moon.elevation(), " (held)" if app.weather.moon.state.held else "",
			]
	progress.text = "%s\n%s\n%s | Hail %d/%d active, %d allocated, %d ready\nWeather: %s\n%s" % [
		song,
		cloud_status,
		"No instrument" if selected == null else selected.instrument_label + ": " + selected.emergence.state,
		hail.bodies.size(), hail.MAX_HAIL, hail.allocated, hail.available.size(),
		weather_status,
		app.record_status.text,
	]


func _process(delta: float) -> void:
	if dialog.visible:
		refresh_clock += delta
		if refresh_clock >= 0.1:
			refresh_clock = 0.0
			_refresh()
