extends Node3D

const RippleSim = preload("res://ripple_prototype/ripple_sim.gd")
const OCEAN_SHADER = preload("res://assets/shaders/spatial/water.gdshader")
const OCEAN_MATERIAL = preload("res://assets/water/mat_water.tres")

var ocean
var water
var camera: Camera3D
var simulation
var ripple_material: ShaderMaterial
var ball: MeshInstance3D
var strength_slider: HSlider
var radius_slider: HSlider
var normal_slider: HSlider
var auto_drop: CheckBox
var status: Label
var falling := false
var ball_velocity := 0.0
var auto_timer := 0.0


func _ready() -> void:
	ocean = load("res://ocean_demo.tscn").instantiate()
	ocean.should_render_imgui = false
	add_child(ocean)
	water = ocean.get_node("Water")
	camera = ocean.get_node("Camera")
	camera.global_position = Vector3(0, 10, 23)
	camera.look_at(Vector3.ZERO)
	ocean.get_node("OceanAudioPlayer").stop()
	ocean.get_node("WindAudioPlayer").stop()
	water.get_node("WaterSprayEmitter").visible = false
	for cascade in water.parameters:
		cascade.displacement_scale *= 0.12
		cascade.normal_scale *= 0.35

	simulation = RippleSim.new()
	add_child(simulation)
	if simulation.context == null or not _install_shader():
		push_error("Ripple prototype could not initialize.")
		get_tree().quit(1)
		return
	_make_ball()
	_make_controls()


func _install_shader() -> bool:
	var source := OCEAN_SHADER.code
	var uniform_anchor := "varying float wave_height;"
	var vertex_anchor := "\tUV = VERTEX.xz;"
	var displacement_anchor := "\tVERTEX += displacement * distance_factor;"
	var gradient_anchor := "\tNORMAL = (VIEW_MATRIX * vec4(normalize(vec3(-gradient.x, 1.0, -gradient.y)), 0.0)).xyz;"
	for anchor in [uniform_anchor, vertex_anchor, displacement_anchor, gradient_anchor]:
		if source.count(anchor) != 1:
			push_error("Ocean shader changed; cannot install ripple prototype: " + anchor)
			return false
	source = source.replace(uniform_anchor, """
uniform sampler2D ripple_height : filter_linear, repeat_disable;
uniform vec2 ripple_origin;
uniform float ripple_size = 32.0;
uniform float ripple_normal_strength = 1.0;
varying vec2 ripple_world_xz;

float ripple_at(vec2 world_xz) {
	vec2 uv = (world_xz - ripple_origin) / ripple_size;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return 0.0;
	}
	return texture(ripple_height, uv).r;
}

""" + uniform_anchor)
	source = source.replace(vertex_anchor, vertex_anchor + "\n\tripple_world_xz = VERTEX.xz;")
	source = source.replace(displacement_anchor, displacement_anchor + "\n\tVERTEX.y += ripple_at(ripple_world_xz);")
	source = source.replace(gradient_anchor, """
	float ripple_step = ripple_size / float(textureSize(ripple_height, 0).x);
	vec2 ripple_gradient = vec2(
		ripple_at(ripple_world_xz + vec2(ripple_step, 0.0)) - ripple_at(ripple_world_xz - vec2(ripple_step, 0.0)),
		ripple_at(ripple_world_xz + vec2(0.0, ripple_step)) - ripple_at(ripple_world_xz - vec2(0.0, ripple_step))
	) / (2.0 * ripple_step);
	gradient.xy += ripple_gradient * ripple_normal_strength;
""" + gradient_anchor)
	var shader := Shader.new()
	shader.code = source
	ripple_material = OCEAN_MATERIAL.duplicate()
	ripple_material.shader = shader
	ripple_material.set_shader_parameter("ripple_height", simulation.output)
	ripple_material.set_shader_parameter("ripple_origin", simulation.origin)
	ripple_material.set_shader_parameter("ripple_size", simulation.PATCH_SIZE)
	water.material_override = ripple_material
	return true


func _make_ball() -> void:
	ball = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	ball.mesh = sphere
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.9, 0.25, 0.06)
	material.roughness = 0.25
	ball.material_override = material
	ball.visible = false
	add_child(ball)


func _make_controls() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(20, 20)
	panel.custom_minimum_size = Vector2(330, 0)
	layer.add_child(panel)
	var layout := VBoxContainer.new()
	panel.add_child(layout)
	var title := Label.new()
	title.text = "Ocean ripple prototype"
	layout.add_child(title)
	var description := Label.new()
	description.text = "Fixed 32 m patch at world origin\nRight-drag to look; WASD/QE to fly"
	layout.add_child(description)
	var drop := Button.new()
	drop.text = "Drop object"
	drop.pressed.connect(_drop)
	layout.add_child(drop)
	auto_drop = CheckBox.new()
	auto_drop.text = "Drop automatically every 4 seconds"
	layout.add_child(auto_drop)
	strength_slider = _slider(layout, "Impact strength", 0.05, 2.0, 0.05, 0.4)
	radius_slider = _slider(layout, "Impact radius (m)", 0.25, 3.0, 0.05, 1.0)
	normal_slider = _slider(layout, "Ripple normal strength", 0.0, 4.0, 0.1, 1.5)
	var buttons := HBoxContainer.new()
	layout.add_child(buttons)
	var reset := Button.new()
	reset.text = "Clear ripples"
	reset.pressed.connect(func(): simulation.clear())
	buttons.add_child(reset)
	var pause := CheckButton.new()
	pause.text = "Pause"
	pause.toggled.connect(func(value): simulation.paused = value)
	buttons.add_child(pause)
	status = Label.new()
	status.text = "Ready — drop an object"
	layout.add_child(status)


func _slider(parent: Node, title: String, minimum: float, maximum: float, step: float, value: float) -> HSlider:
	var label := Label.new()
	label.text = "%s: %.2f" % [title, value]
	parent.add_child(label)
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step
	slider.value = value
	slider.value_changed.connect(func(v): label.text = "%s: %.2f" % [title, v])
	parent.add_child(slider)
	return slider


func _drop() -> void:
	ball.position = Vector3(0, 8, 0)
	ball_velocity = 0.0
	ball.visible = true
	falling = true
	status.text = "Object falling toward mean sea level"


func _process(delta: float) -> void:
	if ripple_material == null:
		return
	ripple_material.set_shader_parameter("map_scales", OCEAN_MATERIAL.get_shader_parameter("map_scales"))
	ripple_material.set_shader_parameter("ripple_normal_strength", normal_slider.value)
	if simulation.paused:
		return
	if auto_drop.button_pressed:
		auto_timer += delta
		if auto_timer >= 4.0:
			auto_timer = 0.0
			_drop()
	else:
		auto_timer = 0.0
	if falling:
		ball_velocity -= 9.81 * delta
		ball.position.y += ball_velocity * delta
		if ball.position.y <= 0.0:
			simulation.impact(Vector2(ball.position.x, ball.position.z), strength_slider.value, radius_slider.value)
			ball.visible = false
			falling = false
			status.text = "Impact at mean sea level"
