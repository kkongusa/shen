shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

varying vec3 tint;
varying float opacity;

void vertex() {
	tint = INSTANCE_CUSTOM.rgb;
	opacity = INSTANCE_CUSTOM.a;
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * size, 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * size, 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz * size, 0.0),
		vec4(MODEL_MATRIX[3].xyz, 1.0));
}

void fragment() {
	float radius = length(UV * 2.0 - 1.0);
	ALBEDO = tint * 4.0;
	ALPHA = pow(max(0.0, 1.0 - radius), 1.6) * opacity;
}
