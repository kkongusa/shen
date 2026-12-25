shader_type spatial;

uniform sampler2D wood_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	vec3 timber = texture(wood_color, UV * vec2(1.0, 3.0)).rgb;
	float along = fract(UV.y * 7.0);
	float joint = 1.0 - smoothstep(0.018, 0.055, min(along, 1.0 - along));
	ALBEDO = timber * mix(vec3(0.8, 0.59, 0.3), vec3(0.36, 0.25, 0.1), joint);
	ROUGHNESS = 0.86;
}
