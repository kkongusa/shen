shader_type spatial;

uniform vec4 sand_color : source_color;
uniform vec4 grass_color : source_color;
uniform vec4 rock_color : source_color;
uniform float surface_detail : hint_range(0.0, 1.0) = 0.0;
uniform bool sand_material_enabled = false;
uniform sampler2D sand_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_ao : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool shore_enabled = false;
uniform float shore_sea_level = 0.0;
uniform vec4 shore_map_scales[8];
global uniform uint num_cascades;
global uniform sampler2DArray displacements;

varying vec3 island_position;
varying vec3 island_world_position;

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
	island_world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Match the normal map's tangent frame to the island's X/Z texture projection.
	vec3 axis = abs(NORMAL.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 0.0, 1.0);
	TANGENT = normalize(axis - NORMAL * dot(axis, NORMAL));
	BINORMAL = normalize(cross(NORMAL, TANGENT));
}

void fragment() {
	vec3 sand = sand_color.rgb;
	ROUGHNESS = 1.0;
	AO = 1.0;
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	if (sand_material_enabled) {
		vec2 sand_uv = island_position.xz / 3.5;
		float sand_weight = (1.0 - COLOR.r) * (1.0 - COLOR.g);
		sand = texture(sand_albedo, sand_uv).rgb;
		ROUGHNESS = mix(1.0, texture(sand_roughness, sand_uv).r, sand_weight);
		AO = mix(1.0, texture(sand_ao, sand_uv).r, sand_weight);
		NORMAL_MAP = mix(NORMAL_MAP, texture(sand_normal, sand_uv).rgb, sand_weight);
		NORMAL_MAP_DEPTH = 0.6;
	}
	vec3 base = mix(mix(sand, grass_color.rgb, COLOR.r), rock_color.rgb, COLOR.g);
	ALBEDO = base;
	if (surface_detail > 0.0) {
		float grain = surface_noise(island_position * 0.8) * 0.7 + surface_noise(island_position * 3.2) * 0.3;
		ALBEDO *= 1.0 + (grain - 0.5) * surface_detail;
	}
	if (shore_enabled) {
		float surface_height = shore_sea_level;
		for (uint i = 0U; i < num_cascades; ++i) {
			vec4 scales = shore_map_scales[i];
			surface_height += texture(displacements, vec3(island_world_position.xz * scales.xy, float(i))).y * scales.z;
		}
		float wetness = (1.0 - smoothstep(0.0, 2.0, island_world_position.y - surface_height)) * (1.0 - COLOR.r);
		ALBEDO *= 1.0 - 0.4 * wetness;
	}
}
