shader_type spatial;

uniform sampler2D wood_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wood_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wood_roughness : filter_linear_mipmap, repeat_enable;
uniform vec3 fire_color : source_color = vec3(1.0, 0.55, 0.22);
uniform float pulse = 1.0;
varying vec3 local_position;
varying float end_grain;

float grain(vec2 p) {
	return sin(p.x * 91.0 + sin(p.y * 7.0) * 2.0) * sin(p.x * 37.0 + p.y * 3.0);
}

void vertex() {
	local_position = VERTEX;
	end_grain = abs(NORMAL.y);
	if (end_grain < 0.5) {
		VERTEX.xz *= 1.0 + 0.06 * grain(vec2(atan(VERTEX.z, VERTEX.x), VERTEX.y));
	}
}

void fragment() {
	vec2 uv = UV * vec2(2.0, 1.0);
	vec3 timber = texture(wood_color, uv).rgb * vec3(0.55, 0.38, 0.24);
	float rings = 0.6 + 0.25 * sin(length(local_position.xz) * 220.0 + grain(local_position.xz * 3.0));
	timber = mix(timber, vec3(0.25, 0.13, 0.05) * rings, step(0.5, end_grain));
	float burned = (1.0 - smoothstep(0.15, 0.85, abs(local_position.y))) * 0.85;
	float cracks = pow(max(0.0, grain(uv * vec2(1.0, 2.0))), 14.0);
	ALBEDO = mix(timber, vec3(0.022, 0.016, 0.012), burned);
	NORMAL_MAP = texture(wood_normal, uv).rgb;
	NORMAL_MAP_DEPTH = 0.8;
	ROUGHNESS = max(0.8, texture(wood_roughness, uv).r);
	EMISSION = fire_color * burned * cracks * pulse * 1.8;
}
