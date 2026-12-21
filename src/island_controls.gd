extends VBoxContainer

@onready var island = get_node("../../../../Island")
@onready var enabled: CheckBox = $Enabled
@onready var seed_input: SpinBox = $Parameters/Seed
@onready var radius_input: SpinBox = $Size/Radius
@onready var height_input: SpinBox = $Size/Height

func _ready() -> void:
	enabled.button_pressed = island.visible
	seed_input.value = island.island_seed
	radius_input.value = island.radius
	height_input.value = island.peak_height
	enabled.toggled.connect(func(value): island.visible = value)
	$Parameters/Generate.pressed.connect(_generate)
	$Parameters/Randomize.pressed.connect(_randomize)

func _generate() -> void:
	island.generate(int(seed_input.value), radius_input.value, height_input.value)

func _randomize() -> void:
	var new_seed := randi_range(0, 999998)
	if new_seed >= int(seed_input.value):
		new_seed += 1
	seed_input.value = new_seed
	_generate()

func settings_snapshot() -> Dictionary:
	return {
		"enabled": island.visible,
		"seed": island.island_seed,
		"radius": island.radius,
		"height": island.peak_height,
	}

func apply_settings(data: Dictionary) -> void:
	enabled.set_pressed_no_signal(data.enabled)
	island.visible = data.enabled
	seed_input.set_value_no_signal(data.seed)
	radius_input.set_value_no_signal(data.radius)
	height_input.set_value_no_signal(data.height)
	island.generate(int(data.seed), float(data.radius), float(data.height))
