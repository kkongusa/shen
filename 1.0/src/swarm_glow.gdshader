shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec3 color : source_color = vec3(1.0, 0.7, 0.2);
uniform vec3 color2 : source_color = vec3(0.3, 1.0, 0.6);
uniform float brightness = 3.0;
uniform float clock = 0.0;
uniform bool blink = true;
varying vec4 randoms;

void vertex() {
	randoms = INSTANCE_CUSTOM;
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * size, 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * size, 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz * size, 0.0),
		vec4(MODEL_MATRIX[3].xyz, 1.0));
}

void fragment() {
	float radius = length(UV * 2.0 - 1.0);
	float glow = pow(max(0.0, 1.0 - radius), 2.0);
	float pulse = blink ? 0.55 + 0.45 * pow(0.5 + 0.5 * sin(clock * 2.3 + randoms.r * 6.2831853), 2.0) : 1.0;
	ALBEDO = mix(color, color2, randoms.g) * brightness;
	ALPHA = glow * pulse;
}
