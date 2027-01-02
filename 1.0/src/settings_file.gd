extends RefCounted

const MidiFile = preload("res://midi_file.gd")
const WavFile = preload("res://wav_file.gd")
const AudioLevel = preload("res://audio_level.gd")
const Island = preload("res://island.gd")
const AssetCatalog = preload("res://island_asset_catalog.gd")
const Clouds = preload("res://clouds.gd")
const Instruments = preload("res://instruments.gd")
const Weather = preload("res://weather.gd")
const Bonfire = preload("res://bonfire.gd")
const Windmill = preload("res://windmill.gd")
const Torches = preload("res://torches.gd")
const Signs = preload("res://signs.gd")
const Swarm = preload("res://swarm.gd")
const Hail = preload("res://hail_system.gd")
const IslandObjects = preload("res://island_objects.gd")
const MAX_FILE_SIZE := 4 * 1024 * 1024
const OCEAN_RESOLUTIONS := [128, 256, 512, 1024]
const OCEAN_OPTICS_DEFAULTS := {"underwater_visibility": true, "water_clarity": 12.0, "refraction_strength": 8.0}
const OCEAN_OPTICS_RANGES := {"water_clarity": [0.5, 100.0], "refraction_strength": [0.0, 24.0]}
const CASCADE_FIELDS := ["displacement_scale", "normal_scale", "wind_speed", "wind_direction", "fetch_length", "swell", "spread", "detail", "whitecap", "foam_amount"]
const ISLAND_DETAIL_FIELDS := ["resolution", "width_scale", "length_scale", "coastline", "roughness", "fine_detail", "surface_detail", "sand_color", "grass_color", "rock_color"]
const CASCADE_RANGES := {
	"displacement_scale": [0.0, 2.0], "normal_scale": [0.0, 2.0],
	"wind_speed": [0.0001, 1000000.0], "wind_direction": [-360.0, 360.0],
	"fetch_length": [0.0001, 1000000.0], "swell": [0.0, 2.0],
	"spread": [0.0, 1.0], "detail": [0.0, 1.0],
	"whitecap": [0.0, 2.0], "foam_amount": [0.0, 10.0],
}

func export_settings(app: Node, path: String) -> String:
	if app.ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview before saving settings."
	var data := _snapshot(app)
	var error := _validate(data, app)
	if not error.is_empty():
		return "Cannot export current settings: " + error
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "Cannot open file: " + error_string(FileAccess.get_open_error())
	file.store_string(JSON.stringify(data, "\t", true, true) + "\n")
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		return "Could not write settings (the file may be incomplete): " + error_string(write_error)
	return ""

func import_settings(app: Node, path: String) -> String:
	if app.ensemble_preview_active:
		return "Apply or cancel the temporary ensemble preview before importing settings."
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "Cannot open file: " + error_string(FileAccess.get_open_error())
	if file.get_length() > MAX_FILE_SIZE:
		return "Settings file is larger than 4 MiB."
	var text := file.get_as_text()
	var read_error := file.get_error()
	file.close()
	if read_error != OK and read_error != ERR_FILE_EOF:
		return "Cannot read file: " + error_string(read_error)
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return "Invalid JSON on line %d: %s" % [parser.get_error_line(), parser.get_error_message()]
	if typeof(parser.data) != TYPE_DICTIONARY:
		return "Settings must be a JSON object."
	var data: Dictionary = parser.data
	var error := _validate(data, app)
	if not error.is_empty():
		return error
	var midi: Dictionary = {}
	var audio: Dictionary = {}
	if not data.playback.midi_path.is_empty():
		midi = MidiFile.new().load_file(data.playback.midi_path)
		if midi.has("error"):
			return "MIDI file: " + str(midi.error)
	if not data.playback.audio_path.is_empty():
		audio = WavFile.new().load_file(data.playback.audio_path)
		if audio.has("error"):
			return "WAV file: " + str(audio.error)
	return _apply(app, data, midi, audio)

func _snapshot(app: Node) -> Dictionary:
	var camera = app.ocean.get_node("Camera")
	return {
		"version": 3,
		"playback": {
			"mode": app.mode, "midi_path": app.midi_path, "audio_path": app.audio_path,
			"smoothing": app.smoothing_slider.value, "strength": app.strength_slider.value,
			"ambient_volume": app.ambient_volume_slider.value, "music_volume": app.music_volume_slider.value,
			"hail_water_volume": app.get_node("WaterReceiver").volume,
		},
		"mood": app.weather.base_mood.duplicate(true) if app.weather.enabled else app.mood.settings_snapshot(),
		"weather": app.weather.settings_snapshot(),
		"bonfire": app.bonfire.settings_snapshot(),
		"windmill": app.windmill.settings_snapshot(),
		"torches": app.torches.settings_snapshot(),
		"signs": app.signs.settings_snapshot(),
		"swarm": app.swarm.settings_snapshot(),
		"island": app.island_controls.settings_snapshot(),
		"island_objects": app.island_objects.settings_snapshot(),
		"flight": app.flight_controls.settings_snapshot(),
		"ripples": app.ripple_controls.settings_snapshot(),
		"clouds": app.get_node("Clouds").settings_snapshot(),
		"cloud_rain": app.get_node("Clouds").rain.duplicate(),
		"hail_appearance": app.get_node("Hail").appearance.duplicate(true),
		"instruments": app.get_node("Instruments").settings_snapshot(),
		"ocean": ocean_snapshot(app),
		"camera": {
			"position": [camera.position.x, camera.position.y, camera.position.z],
			"rotation": [camera.rotation.x, camera.rotation.y, camera.rotation.z],
			"fov": camera.fov, "velocity": camera._velocity,
		},
	}


func ocean_snapshot(app: Node) -> Dictionary:
	var water = app.ocean.get_node("Water")
	var cascades := []
	for i in water.parameters.size():
		var parameter = water.parameters[i]
		var values := {"tile_length": [parameter.tile_length.x, parameter.tile_length.y]}
		for field in CASCADE_FIELDS:
			values[field] = parameter.get(field)
		if app.weather.controls_ocean_wind():
			values.wind_speed = app.weather.ocean_base_wind[i][0]
			values.wind_direction = app.weather.ocean_base_wind[i][1]
		if app.music.playing:
			values.displacement_scale = app.baselines[i].displacement
			values.foam_amount = app.baselines[i].foam
		else:
			values.displacement_scale /= app.weather.wave_scale
		cascades.append(values)
	var ocean := {
		"map_size": water.map_size, "mesh_quality": water.mesh_quality,
		"updates_per_second": water.updates_per_second,
		"sea_spray": water.get_node("WaterSprayEmitter").visible, "cascades": cascades,
	}
	for field in OCEAN_OPTICS_DEFAULTS:
		ocean[field] = water.get(field)
	return ocean

func _validate(data: Dictionary, app: Node) -> String:
	if data.get("version") != 3:
		return "Unsupported or missing settings version."
	for section in ["playback", "mood", "ocean", "camera"]:
		if not data.has(section) or typeof(data[section]) != TYPE_DICTIONARY:
			return "Missing or invalid section: " + section
	var playback: Dictionary = data.playback
	var error := _check_numbers(playback, {
		"mode": [0.0, 1.0], "smoothing": [0.0, 15.0], "strength": [0.0, 20.0],
		"ambient_volume": [0.0, 1.0], "music_volume": [0.0, 1.0],
	})
	if data.has("weather"):
		var weather_error := Weather.validate_settings(data.weather)
		if not weather_error.is_empty():
			return weather_error
		weather_error = Weather.validate_ocean_cascades(data.weather, app.ocean.get_node("Water").parameters.size())
		if not weather_error.is_empty():
			return weather_error
	if data.has("bonfire"):
		var bonfire_error := Bonfire.validate(data.bonfire)
		if not bonfire_error.is_empty():
			return bonfire_error
	if data.has("windmill"):
		var windmill_error := Windmill.validate(data.windmill)
		if not windmill_error.is_empty():
			return windmill_error
	if data.has("swarm"):
		var swarm_error := Swarm.validate(data.swarm)
		if not swarm_error.is_empty():
			return swarm_error
	if data.has("signs"):
		var sign_error := Signs.validate(data.signs)
		if not sign_error.is_empty():
			return sign_error
	if data.has("torches"):
		var torch_error := Torches.validate(data.torches)
		if not torch_error.is_empty():
			return torch_error
	if data.has("island_objects"):
		var scenery_error := IslandObjects.validate(data.island_objects)
		if not scenery_error.is_empty():
			return scenery_error
	if data.has("cloud_rain"):
		var rain_error := Clouds.validate_rain(data.cloud_rain)
		if not rain_error.is_empty():
			return rain_error
	if data.has("hail_appearance"):
		var hail_error := Hail.validate_appearance(data.hail_appearance)
		if not hail_error.is_empty():
			return hail_error
	if not error.is_empty():
		return "Playback " + error
	if float(playback.mode) not in [0.0, 1.0]:
		return "Invalid playback mode."
	error = _check_steps(playback, {"smoothing": 0.1, "strength": 0.1, "ambient_volume": 0.01, "music_volume": 0.01})
	if not error.is_empty():
		return "Playback " + error
	if playback.has("hail_water_volume"):
		error = _check_numbers(playback, {"hail_water_volume": [0.0, 1.0]})
		if error.is_empty():
			error = _check_steps(playback, {"hail_water_volume": 0.01})
		if not error.is_empty():
			return "Playback " + error
	for field in ["midi_path", "audio_path"]:
		if not playback.has(field) or typeof(playback[field]) != TYPE_STRING:
			return "Missing or invalid playback " + field
	var mood: Dictionary = data.mood
	error = _check_numbers(mood, {"preset": [0.0, 2.0], "blend": [0.0, 1.0], "sun_brightness": [0.0, 3.0]})
	if not error.is_empty():
		return "Mood " + error
	if float(mood.preset) not in [0.0, 1.0, 2.0]:
		return "Invalid mood preset."
	error = _check_steps(mood, {"blend": 0.01, "sun_brightness": 0.05})
	if not error.is_empty():
		return "Mood " + error
	if not mood.has("blend_custom") or typeof(mood.blend_custom) != TYPE_BOOL:
		return "Missing or invalid mood blend_custom."
	if not mood.has("sky_kind") or typeof(mood.sky_kind) != TYPE_STRING or mood.sky_kind not in ["original", "blend", "procedural"]:
		return "Missing or invalid mood sky_kind."
	if mood.sky_kind == "blend" and app.mood.blend_material == null:
		return "The original panoramic sky is unavailable for blending."
	for field in ["sky_color", "sun_color", "water_color", "foam_color"]:
		if not mood.has(field) or not _number_array(mood[field], 3, 0.0, 1.0):
			return "Missing or invalid mood " + field
	if data.has("island"):
		if typeof(data.island) != TYPE_DICTIONARY:
			return "Missing or invalid section: island"
		var island: Dictionary = data.island
		if not island.has("enabled") or typeof(island.enabled) != TYPE_BOOL:
			return "Missing or invalid island enabled."
		if island.has("sand_material_enabled") and typeof(island.sand_material_enabled) != TYPE_BOOL:
			return "Invalid island sand_material_enabled."
		if island.has("surface_materials"):
			if typeof(island.surface_materials) != TYPE_DICTIONARY:
				return "Invalid island surface_materials."
			for kind in AssetCatalog.SURFACE_KINDS:
				if not island.surface_materials.has(kind) or typeof(island.surface_materials[kind]) != TYPE_STRING or not AssetCatalog.valid_selection(kind, island.surface_materials[kind]):
					return "Invalid island surface material: " + kind
		error = _check_numbers(island, {"seed": [0.0, 999999.0], "radius": [20.0, 100.0], "height": [10.0, 80.0]})
		if not error.is_empty():
			return "Island " + error
		error = _check_steps(island, {"seed": 1.0, "radius": 1.0, "height": 1.0})
		if not error.is_empty():
			return "Island " + error
		if island.has("beach_width"):
			error = _check_numbers(island, {"beach_width": [0.0, 30.0]})
			if not error.is_empty():
				return "Island " + error
			error = _check_steps(island, {"beach_width": 1.0})
			if not error.is_empty():
				return "Island " + error
		for field in ["ridges", "erosion"]:
			if island.has(field):
				error = _check_numbers(island, {field: [0.0, 1.0]})
				if not error.is_empty():
					return "Island " + error
				error = _check_steps(island, {field: 0.05})
				if not error.is_empty():
					return "Island " + error
		if island.has("beach_height"):
			error = _check_numbers(island, {"beach_height": [0.1, 5.0]})
			if not error.is_empty():
				return "Island " + error
			error = _check_steps(island, {"beach_height": 0.1})
			if not error.is_empty():
				return "Island " + error
		var has_detail := false
		for field in ISLAND_DETAIL_FIELDS:
			if island.has(field):
				has_detail = true
				break
		if has_detail:
			error = _check_numbers(island, {
				"resolution": [float(Island.RESOLUTIONS.front()), float(Island.RESOLUTIONS.back())], "width_scale": [0.5, 2.0], "length_scale": [0.5, 2.0],
				"coastline": [0.0, 2.0], "roughness": [0.0, 2.0], "fine_detail": [0.0, 2.0],
				"surface_detail": [0.0, 1.0],
			})
			if not error.is_empty():
				return "Island " + error
			if float(island.resolution) != float(int(island.resolution)) or int(island.resolution) not in Island.RESOLUTIONS:
				return "Invalid island resolution."
			error = _check_steps(island, {
				"width_scale": 0.05, "length_scale": 0.05, "coastline": 0.05,
				"roughness": 0.05, "fine_detail": 0.05, "surface_detail": 0.05,
			})
			if not error.is_empty():
				return "Island " + error
			for field in ["sand_color", "grass_color", "rock_color"]:
				if not island.has(field) or not _number_array(island[field], 3, 0.0, 1.0):
					return "Missing or invalid island " + field
		if island.has("population"):
			if typeof(island.population) != TYPE_DICTIONARY:
				return "Invalid island population."
			var population: Dictionary = island.population
			if not population.has("enabled") or typeof(population.enabled) != TYPE_BOOL:
				return "Missing or invalid island population enabled."
			error = _check_numbers(population, {"trees": [0.0, 200.0], "plants": [0.0, 200.0], "buildings": [0.0, 200.0]})
			if not error.is_empty():
				return "Island population " + error
			if population.has("assets"):
				if typeof(population.assets) != TYPE_DICTIONARY:
					return "Invalid island population assets."
				for kind in AssetCatalog.KINDS:
					if not population.assets.has(kind) or typeof(population.assets[kind]) != TYPE_STRING or not AssetCatalog.valid_selection(kind, population.assets[kind]):
						return "Invalid island population asset: " + kind
			error = _check_steps(population, {"trees": 10.0, "plants": 10.0, "buildings": 10.0})
			if not error.is_empty():
				return "Island population " + error
	else:
		return "Missing or invalid section: island"
	if data.has("flight"):
		if typeof(data.flight) != TYPE_DICTIONARY:
			return "Missing or invalid section: flight"
		var flight: Dictionary = data.flight
		if not flight.has("preset") or typeof(flight.preset) != TYPE_STRING or flight.preset not in ["sequence", "coast", "beach", "orbit", "reveal", "ensemble", "epic"]:
			return "Invalid flight preset."
		if flight.has("smooth_dome") and typeof(flight.smooth_dome) != TYPE_BOOL:
			return "Invalid flight smooth_dome."
		error = _check_numbers(flight, {"duration": [10.0, 600.0], "speed": [0.25, 3.0], "clearance": [2.0, 40.0]})
		if not error.is_empty():
			return "Flight " + error
		if flight.has("ensemble"):
			error = preload("res://ensemble_flight_path.gd").validate(flight.ensemble)
			if not error.is_empty():
				return error
		if flight.has("epic"):
			error = preload("res://epic_flight_path.gd").validate_epic(flight.epic)
			if not error.is_empty():
				return error
		error = _check_steps(flight, {"duration": 1.0, "speed": 0.25, "clearance": 1.0})
		if not error.is_empty():
			return "Flight " + error
	if data.has("ripples"):
		if typeof(data.ripples) != TYPE_DICTIONARY:
			return "Missing or invalid section: ripples"
		var ripples: Dictionary = data.ripples
		for field in ["enabled", "auto_drop"]:
			if not ripples.has(field) or typeof(ripples[field]) != TYPE_BOOL:
				return "Missing or invalid ripples " + field
		error = _check_numbers(ripples, {
			"strength": [0.05, 2.0], "radius": [0.25, 3.0], "normal_strength": [0.0, 4.0],
		})
		if not error.is_empty():
			return "Ripples " + error
		error = _check_steps(ripples, {"strength": 0.05, "radius": 0.05, "normal_strength": 0.1})
		if not error.is_empty():
			return "Ripples " + error
		if not ripples.has("center") or not _number_array(ripples.center, 2, -1000000.0, 1000000.0):
			return "Missing or invalid ripple patch center."
	if data.has("clouds"):
		if typeof(data.clouds) != TYPE_ARRAY or data.clouds.size() > Clouds.MAX_CLOUDS:
			return "Invalid clouds list (maximum %d)." % Clouds.MAX_CLOUDS
		var cloud_ids := {}
		for cloud in data.clouds:
			if typeof(cloud) != TYPE_DICTIONARY:
				return "Invalid cloud object."
			if not cloud.get("visible", true) is bool:
				return "Invalid cloud visibility setting."
			if not cloud.get("rain_canopy", false) is bool:
				return "Invalid Rain Canopy appearance setting."
			if not cloud.get("natural_canopy", false) is bool or (cloud.get("natural_canopy", false) and not cloud.get("rain_canopy", false)):
				return "Invalid natural Rain Canopy appearance setting."
			var canopy_offset: Variant = cloud.get("canopy_manual_height_offset", 0.0)
			if not (canopy_offset is int or canopy_offset is float) or not is_finite(float(canopy_offset)) or absf(float(canopy_offset)) > Clouds.MAX_CANOPY_MANUAL_HEIGHT:
				return "Invalid manual Rain Canopy height offset."
			if cloud.has("id"):
				if not cloud.id is String or cloud.id.is_empty() or cloud.id.length() > 64 or "\n" in cloud.id or "\r" in cloud.id or cloud_ids.has(cloud.id):
					return "Invalid or duplicate cloud identity."
				cloud_ids[cloud.id] = true
			if cloud.has("midi"):
				error = Clouds.MidiHail.validate_settings(cloud.midi)
				if not error.is_empty():
					return error
			if cloud.has("conductor"):
				error = Clouds.CloudConductor.validate_settings(cloud.conductor)
				if not error.is_empty():
					return error
			if cloud.has("figurine"):
				error = Clouds.validate_figurine(cloud.figurine)
				if not error.is_empty():
					return error
			error = _check_numbers(cloud, Clouds.NUMBER_RANGES)
			if not error.is_empty():
				return "Cloud " + error
			if float(cloud.seed) != floorf(float(cloud.seed)):
				return "Invalid cloud seed."
			if cloud.has("rotation") and not _number_array(cloud.rotation, 3, -1000000.0, 1000000.0):
				return "Invalid cloud rotation."
			for field in ["position", "size", "light_color"]:
				var limits: Array = {"position": [-1000000.0, 1000000.0], "size": [2.0, Clouds.MAX_FOOTPRINT_SIZE], "light_color": [0.0, 1.0]}[field]
				if not cloud.has(field) or not _number_array(cloud[field], 3, limits[0], limits[1]):
					return "Missing or invalid cloud " + field
				if field == "size" and float(cloud.size[1]) > Clouds.MAX_HEIGHT:
					return "Missing or invalid cloud size"
	error = Instruments.validate_settings(data.get("instruments"))
	if not error.is_empty():
		return error
	error = validate_ocean(data.ocean, app)
	if not error.is_empty():
		return error
	var camera: Dictionary = data.camera
	error = _check_numbers(camera, {"fov": [20.0, 170.0], "velocity": [0.0, 1000.0]})
	if not error.is_empty():
		return "Camera " + error
	for field in ["position", "rotation"]:
		if not camera.has(field) or not _number_array(camera[field], 3, -1000000.0, 1000000.0):
			return "Missing or invalid camera " + field
	return ""


func validate_ocean(data: Variant, app: Node) -> String:
	if not data is Dictionary:
		return "Missing or invalid ocean settings."
	var ocean: Dictionary = data
	var error := _check_numbers(ocean, {"map_size": [128.0, 1024.0], "mesh_quality": [0.0, 1.0], "updates_per_second": [0.0, 60.0]})
	if not error.is_empty():
		return "Ocean " + error
	if float(ocean.map_size) != float(int(ocean.map_size)) or int(ocean.map_size) not in OCEAN_RESOLUTIONS or float(ocean.mesh_quality) not in [0.0, 1.0]:
		return "Invalid ocean resolution or mesh quality."
	if not ocean.has("sea_spray") or typeof(ocean.sea_spray) != TYPE_BOOL:
		return "Missing or invalid ocean sea_spray."
	if ocean.has("underwater_visibility") and not ocean.underwater_visibility is bool:
		return "Invalid ocean underwater_visibility."
	for field in OCEAN_OPTICS_RANGES:
		if ocean.has(field) and not _number_between(ocean[field], OCEAN_OPTICS_RANGES[field][0], OCEAN_OPTICS_RANGES[field][1]):
			return "Invalid ocean " + field + "."
	if not ocean.has("cascades") or typeof(ocean.cascades) != TYPE_ARRAY or ocean.cascades.size() != app.ocean.get_node("Water").parameters.size():
		return "The number of ocean cascades does not match this scene."
	for i in ocean.cascades.size():
		var values = ocean.cascades[i]
		if typeof(values) != TYPE_DICTIONARY:
			return "Invalid ocean cascade %d." % (i + 1)
		if not values.has("tile_length") or not _number_array(values.tile_length, 2, 0.0001, 1000000.0):
			return "Invalid tile length in ocean cascade %d." % (i + 1)
		error = _check_numbers(values, CASCADE_RANGES)
		if not error.is_empty():
			return "Ocean cascade %d %s" % [i + 1, error]
	return ""

func _check_numbers(data: Dictionary, ranges: Dictionary) -> String:
	for field in ranges:
		if not data.has(field) or not _number_between(data[field], ranges[field][0], ranges[field][1]):
			return "missing or invalid " + field + "."
	return ""

func _check_steps(data: Dictionary, steps: Dictionary) -> String:
	for field in steps:
		var units: float = float(data[field]) / float(steps[field])
		if absf(units - roundf(units)) > 0.0001:
			return "invalid increment for " + field + "."
	return ""

func _number_between(value: Variant, minimum: float, maximum: float) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value)) and float(value) >= minimum and float(value) <= maximum

func _number_array(value: Variant, length: int, minimum: float, maximum: float) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != length:
		return false
	for item in value:
		if not _number_between(item, minimum, maximum):
			return false
	return true

func apply_ocean(app: Node, ocean: Dictionary) -> void:
	var water = app.ocean.get_node("Water")
	if water.map_size != int(ocean.map_size):
		water.map_size = int(ocean.map_size)
	var tile_size := 1.0 if int(ocean.mesh_quality) == water.MeshQuality.HIGH else 4.0
	if water.mesh_quality != int(ocean.mesh_quality) or app.ocean.clipmap_tile_size != tile_size:
		water.mesh_quality = int(ocean.mesh_quality)
		app.ocean.clipmap_tile_size = tile_size
		app.ocean.previous_tile = Vector3i.MAX
	if water.updates_per_second != ocean.updates_per_second:
		water.updates_per_second = ocean.updates_per_second
	water.get_node("WaterSprayEmitter").visible = ocean.sea_spray
	for field in OCEAN_OPTICS_DEFAULTS:
		water.set(field, ocean.get(field, OCEAN_OPTICS_DEFAULTS[field]))
	app.baselines.clear()
	if app.weather.controls_ocean_wind():
		app.weather.ocean_base_wind = []
		for values in ocean.cascades:
			app.weather.ocean_base_wind.append([values.wind_speed, values.wind_direction])
	for i in water.parameters.size():
		var parameter = water.parameters[i]
		var values: Dictionary = ocean.cascades[i]
		var length := Vector2(values.tile_length[0], values.tile_length[1])
		if parameter.tile_length != length:
			parameter.tile_length = length
		for field in CASCADE_FIELDS:
			if field in ["wind_speed", "wind_direction"] and app.weather.controls_ocean_wind():
				continue
			if parameter.get(field) != values[field]:
				parameter.set(field, values[field])
		app.baselines.append({"displacement": values.displacement_scale, "foam": values.foam_amount})
	if app.music.playing or not is_zero_approx(app.energy) or app.weather.enabled:
		app._apply_energy()


func _apply(app: Node, data: Dictionary, midi: Dictionary, audio: Dictionary) -> String:
	app.weather.reset()
	app.auto_flight.stop("Flight stopped: settings imported.")
	app._stop()
	var playback: Dictionary = data.playback
	app.midi_path = playback.midi_path
	app.notes = midi.notes if midi.has("notes") else []
	app.audio_path = playback.audio_path
	app.music.stream = audio.stream if audio.has("stream") else null
	app.audio_level = AudioLevel.new(audio.stream) if audio.has("stream") else null
	app.mode_selector.select(int(playback.mode))
	app._set_mode(int(playback.mode))
	app.smoothing_slider.value = playback.smoothing
	app.strength_slider.value = playback.strength
	app.ambient_volume_slider.value = playback.ambient_volume
	app.music_volume_slider.value = playback.music_volume
	if playback.has("hail_water_volume"):
		app.get_node("WaterReceiver").set_volume(playback.hail_water_volume)
	if data.has("hail_appearance"):
		var hail_error: String = app.get_node("Hail").apply_appearance(data.hail_appearance)
		if not hail_error.is_empty():
			return hail_error
	apply_ocean(app, data.ocean)
	app.ocean_controls.refresh()
	app.mood.apply_settings(data.mood)
	var instrument_error: String = app.get_node("Instruments").apply_settings(data.instruments)
	if not instrument_error.is_empty():
		return instrument_error
	app.cloud_controls.apply_settings(data.get("clouds", []))
	if data.has("cloud_rain"):
		app.get_node("Clouds").apply_rain(data.cloud_rain)
	var scenery_error: String = app.island_objects.apply_settings(data.get("island_objects", IslandObjects.EMPTY))
	if not scenery_error.is_empty():
		return scenery_error
	if data.has("island"):
		app.island_controls.apply_settings(data.island)
	else:
		app.island_controls.enabled.set_pressed_no_signal(false)
		app.island_controls.island.visible = false
	if data.has("flight"):
		app.flight_controls.apply_settings(data.flight)
	var ripple_error: String = app.ripple_controls.apply_settings(data.get("ripples", {}))
	if not ripple_error.is_empty():
		return ripple_error
	var camera = app.ocean.get_node("Camera")
	camera.position = Vector3(data.camera.position[0], data.camera.position[1], data.camera.position[2])
	camera.rotation = Vector3(data.camera.rotation[0], data.camera.rotation[1], data.camera.rotation[2])
	camera.fov = data.camera.fov
	camera._velocity = data.camera.velocity
	if data.has("weather"):
		var weather_error: String = app.weather.restore_settings(data.weather)
		if not weather_error.is_empty():
			return weather_error
	var bonfire_error: String = app.bonfire.apply_settings(data.get("bonfire", Bonfire.DEFAULTS))
	if not bonfire_error.is_empty():
		return bonfire_error
	var windmill_error: String = app.windmill.apply_settings(data.get("windmill", Windmill.DEFAULTS))
	if not windmill_error.is_empty():
		return windmill_error
	var swarm_error: String = app.swarm.apply_settings(data.get("swarm", Swarm.DEFAULTS))
	if not swarm_error.is_empty():
		return swarm_error
	var sign_error: String = app.signs.apply_settings(data.get("signs", []))
	if not sign_error.is_empty():
		return sign_error
	var torch_error: String = app.torches.apply_settings(data.get("torches", []))
	if not torch_error.is_empty():
		return torch_error
	var cloud_errors: String = app.get_node("Clouds").take_restore_errors()
	return "Scene restored, but some cloud resources could not load:\n" + cloud_errors if not cloud_errors.is_empty() else ""
