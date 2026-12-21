shader_type spatial;

uniform vec4 sand_color : source_color;
uniform vec4 grass_color : source_color;
uniform vec4 rock_color : source_color;
uniform float surface_detail : hint_range(0.0, 1.0) = 0.0;

varying vec3 island_position;

float hash_cell(vec3 cell) {
	return fract(sin(dot(cell, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float surface_noise(vec3 point) {
	vec3 cell = floor(point);
	vec3 f = fract(point);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(hash_cell(cell), hash_cell(cell + vec3(1.0, 0.0, 0.0)), f.x);
	float b = mix(hash_cell(cell + vec3(0.0, 1.0, 0.0)), hash_cell(cell + vec3(1.0, 1.0, 0.0)), f.x);
	float c = mix(hash_cell(cell + vec3(0.0, 0.0, 1.0)), hash_cell(cell + vec3(1.0, 0.0, 1.0)), f.x);
	float d = mix(hash_cell(cell + vec3(0.0, 1.0, 1.0)), hash_cell(cell + vec3(1.0, 1.0, 1.0)), f.x);
	return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
}

void vertex() {
	island_position = VERTEX;
}

void fragment() {
	vec3 base = mix(mix(sand_color.rgb, grass_color.rgb, COLOR.r), rock_color.rgb, COLOR.g);
	ALBEDO = base;
	if (surface_detail > 0.0) {
		float grain = surface_noise(island_position * 0.8) * 0.7 + surface_noise(island_position * 3.2) * 0.3;
		ALBEDO *= 1.0 + (grain - 0.5) * surface_detail;
	}
	ROUGHNESS = 1.0;
}
