extends Node

const MidiFile = preload("res://midi_file.gd")
const WavFile = preload("res://wav_file.gd")
const AudioLevel = preload("res://audio_level.gd")
const MAX_BASS_NOTE := 60
const DECAY_SECONDS := 0.75
const ANALYSIS_INTERVAL := 1.0 / 30.0

enum Mode { MIDI, AUDIO }

@onready var ocean = $Ocean
@onready var music: AudioStreamPlayer = $Music
@onready var status: Label = $Controls/Panel/Layout/Status
@onready var play_button: Button = $Controls/Panel/Layout/Buttons/Play
@onready var midi_button: Button = $Controls/Panel/Layout/Buttons/Midi
@onready var mode_selector: OptionButton = $Controls/Panel/Layout/Mode
@onready var help: Label = $Controls/Panel/Layout/Help
@onready var smoothing_slider: HSlider = $Controls/Panel/Layout/Smoothing/Slider
@onready var strength_slider: HSlider = $Controls/Panel/Layout/Strength/Slider
@onready var ambient_volume_slider: HSlider = $Controls/Panel/Layout/AmbientVolume/Slider
@onready var music_volume_slider: HSlider = $Controls/Panel/Layout/MusicVolume/Slider
@onready var midi_dialog: FileDialog = $Controls/MidiDialog
@onready var audio_dialog: FileDialog = $Controls/AudioDialog

var notes: Array = []
var baselines: Array = []
var midi_path := ""
var audio_path := ""
var next_note := 0
var energy := 0.0
var last_time := 0.0
var last_analysis_time := -ANALYSIS_INTERVAL
var audio_level: RefCounted
var audio_target := 0.0
var midi_target := 0.0
var mode := Mode.MIDI
var ambient_bus := ""
var music_bus := ""

func _ready() -> void:
	ocean.should_render_imgui = false
	ambient_bus = _create_audio_bus("WavesAmbient")
	music_bus = _create_audio_bus("WavesMusic")
	ocean.get_node("OceanAudioPlayer").bus = ambient_bus
	ocean.get_node("WindAudioPlayer").bus = ambient_bus
	music.bus = music_bus
	_set_volume(ambient_bus, ambient_volume_slider.value, $Controls/Panel/Layout/AmbientVolume/Value)
	_set_volume(music_bus, music_volume_slider.value, $Controls/Panel/Layout/MusicVolume/Value)
	ambient_volume_slider.value_changed.connect(func(value): _set_volume(ambient_bus, value, $Controls/Panel/Layout/AmbientVolume/Value))
	music_volume_slider.value_changed.connect(func(value): _set_volume(music_bus, value, $Controls/Panel/Layout/MusicVolume/Value))
	for cascade in ocean.get_node("Water").parameters:
		baselines.append({"displacement": cascade.displacement_scale, "foam": cascade.foam_amount})
	play_button.pressed.connect(_play)
	$Controls/Panel/Layout/Buttons/Stop.pressed.connect(_stop)
	midi_button.pressed.connect(func(): midi_dialog.popup_centered_ratio(0.8))
	$Controls/Panel/Layout/Buttons/Audio.pressed.connect(func(): audio_dialog.popup_centered_ratio(0.8))
	midi_dialog.file_selected.connect(_load_midi)
	audio_dialog.file_selected.connect(_load_audio)
	music.finished.connect(_stop)
	mode_selector.add_item("MIDI notes + matching WAV", Mode.MIDI)
	mode_selector.add_item("Audio reactive (WAV only)", Mode.AUDIO)
	mode_selector.item_selected.connect(_set_mode)
	smoothing_slider.value_changed.connect(func(value): $Controls/Panel/Layout/Smoothing/Value.text = "%.1f s" % value)
	strength_slider.value_changed.connect(func(value): $Controls/Panel/Layout/Strength/Value.text = "%.1f" % value)
	_load_midi(ProjectSettings.globalize_path("res://demo.mid"))
	_load_audio(ProjectSettings.globalize_path("res://demo.wav"))

func _create_audio_bus(prefix: String) -> String:
	var bus_name := "%s_%d" % [prefix, get_instance_id()]
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, "Master")
	return bus_name

func _set_volume(bus_name: String, value: float, label: Label) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	AudioServer.set_bus_mute(index, value <= 0.0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))
	label.text = "%d%%" % roundi(value * 100.0)

func _exit_tree() -> void:
	for bus_name in [ambient_bus, music_bus]:
		var index := AudioServer.get_bus_index(bus_name)
		if index > 0:
			AudioServer.remove_bus(index)

func _load_midi(path: String) -> void:
	_stop()
	var result: Dictionary = MidiFile.new().load_file(path)
	if result.has("error"):
		midi_path = ""
		notes = []
		status.text = "MIDI error: " + result.error
		return
	notes = result.notes
	midi_path = path
	_show_files()

func _load_audio(path: String) -> void:
	_stop()
	var result: Dictionary = WavFile.new().load_file(path)
	if result.has("error"):
		audio_path = ""
		music.stream = null
		audio_level = null
		status.text = "WAV error: " + result.error
		return
	music.stream = result.stream
	audio_level = AudioLevel.new(result.stream)
	audio_path = path
	_show_files()

func _show_files() -> void:
	var wav_name := audio_path.get_file() if not audio_path.is_empty() else "Not selected"
	if mode == Mode.AUDIO:
		status.text = "WAV: %s" % wav_name
	else:
		var midi_name := midi_path.get_file() if not midi_path.is_empty() else "Not selected"
		status.text = "MIDI: %s (%d notes)\nWAV: %s" % [midi_name, notes.size(), wav_name]

func _set_mode(selected: int) -> void:
	_stop()
	mode = selected
	midi_button.disabled = mode == Mode.AUDIO
	help.text = "Audio loudness drives wave height and foam. Ctrl+H: ocean controls." if mode == Mode.AUDIO else "Bass notes C1–C4 drive wave height and foam. Ctrl+H: ocean controls."
	_show_files()

func _play() -> void:
	if audio_path.is_empty():
		status.text = "Choose a WAV audio file."
		return
	if mode == Mode.MIDI and midi_path.is_empty():
		status.text = "Choose a MIDI file and its matching WAV."
		return
	_reset()
	music.play()

func _stop() -> void:
	music.stop()
	_reset()

func _reset() -> void:
	next_note = 0
	energy = 0.0
	last_time = 0.0
	last_analysis_time = -ANALYSIS_INTERVAL
	audio_target = 0.0
	midi_target = 0.0
	if is_instance_valid(ocean) and baselines.size() > 0:
		_apply_energy()

func _process(_delta: float) -> void:
	if not music.playing:
		return
	var current_time := maxf(0.0, music.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency())
	current_time = maxf(last_time, current_time)
	var elapsed := current_time - last_time
	if mode == Mode.AUDIO:
		if current_time - last_analysis_time >= ANALYSIS_INTERVAL:
			var rms: float = audio_level.rms_at(current_time)
			audio_target = clampf((linear_to_db(rms) + 60.0) / 42.0, 0.0, 1.0) if rms > 0.0 else 0.0
			last_analysis_time = current_time
		energy = _smoothed(energy, audio_target, elapsed, smoothing_slider.value)
	else:
		midi_target *= exp(-elapsed / DECAY_SECONDS)
		while next_note < notes.size() and notes[next_note].time <= current_time:
			var note: Dictionary = notes[next_note]
			if note.note <= MAX_BASS_NOTE and note.channel != 9:
				var age: float = current_time - note.time
				midi_target = maxf(midi_target, float(note.velocity) / 127.0 * exp(-age / DECAY_SECONDS))
			next_note += 1
		energy = _smoothed(energy, midi_target, elapsed, smoothing_slider.value)
	last_time = current_time
	_apply_energy()

func _smoothed(current: float, target: float, elapsed: float, seconds: float) -> float:
	if seconds <= 0.0:
		return target
	return lerpf(current, target, 1.0 - exp(-elapsed / seconds))

func _apply_energy() -> void:
	var cascades = ocean.get_node("Water").parameters
	for i in cascades.size():
		cascades[i].displacement_scale = baselines[i].displacement * (1.0 + strength_slider.value * energy)
		cascades[i].foam_amount = minf(10.0, baselines[i].foam + 2.5 * strength_slider.value * energy)
