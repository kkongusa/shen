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
uniform bool mountain_material_enabled = false;
uniform sampler2D mountain_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mountain_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mountain_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mountain_ao : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float mountain_tile_metres = 4.0;
uniform bool inland_material_enabled = false;
uniform sampler2D inland_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D inland_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D inland_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D inland_ao : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float inland_tile_metres = 2.1;
uniform int preview_surface = 0;
uniform bool shore_enabled = false;
uniform float shore_sea_level = 0.0;
uniform vec4 shore_map_scales[8];
global uniform uint num_cascades;
global uniform sampler2DArray displacements;

varying vec3 island_position;
varying vec3 island_world_position;
varying vec3 island_normal;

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

vec3 triplanar_sample(sampler2D map, vec3 point, vec3 signs, vec3 weights) {
	vec3 x = texture(map, vec2(-point.z * signs.x, point.y)).rgb;
	vec3 y = texture(map, vec2(point.x, -point.z * signs.y)).rgb;
	vec3 z = texture(map, vec2(point.x * signs.z, point.y)).rgb;
	return x * weights.x + y * weights.y + z * weights.z;
}

vec3 unpack_normal(vec2 rg) {
	vec2 xy = rg * 2.0 - 1.0;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}

vec3 triplanar_normal(sampler2D map, vec3 point, vec3 n, vec3 signs, vec3 weights) {
	vec3 x = unpack_normal(texture(map, vec2(-point.z * signs.x, point.y)).rg);
	vec3 y = unpack_normal(texture(map, vec2(point.x, -point.z * signs.y)).rg);
	vec3 z = unpack_normal(texture(map, vec2(point.x * signs.z, point.y)).rg);
	// Whiteout blending preserves the terrain normal when a detail map is flat.
	x = vec3(n.x * x.z, n.y + x.y, n.z - x.x * signs.x);
	y = vec3(n.x + y.x, n.y * y.z, n.z - y.y * signs.y);
	z = vec3(n.x + z.x * signs.z, n.y + z.y, n.z * z.z);
	return normalize(x * weights.x + y * weights.y + z * weights.z);
}

void vertex() {
	island_position = VERTEX;
	island_normal = NORMAL;
	island_world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Match the normal map's tangent frame to the island's X/Z texture projection.
	vec3 axis = abs(NORMAL.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 0.0, 1.0);
	TANGENT = normalize(axis - NORMAL * dot(axis, NORMAL));
	BINORMAL = normalize(cross(NORMAL, TANGENT));
}

void fragment() {
	vec2 terrain = COLOR.rg;
	if (preview_surface != 0) {
		terrain = vec2(1.0, preview_surface == 1 ? 1.0 : 0.0);
	}
	float variation = 1.0;
	if (mountain_material_enabled || inland_material_enabled) {
		float broad_noise = surface_noise(island_position * 0.16);
		variation = mix(0.9, 1.1, broad_noise);
		terrain.y = clamp(terrain.y + (broad_noise - 0.5) * terrain.y * (1.0 - terrain.y) * 0.6, 0.0, 1.0);
	}
	vec3 sand = sand_color.rgb;
	float sand_rough = 1.0;
	float sand_occlusion = 1.0;
	vec3 sand_detail = vec3(0.0, 0.0, 1.0);
	ROUGHNESS = 1.0;
	AO = 1.0;
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	if (sand_material_enabled) {
		vec2 sand_uv = island_position.xz / 3.5;
		float sand_weight = (1.0 - terrain.x) * (1.0 - terrain.y);
		sand = texture(sand_albedo, sand_uv).rgb;
		sand_rough = texture(sand_roughness, sand_uv).r;
		sand_occlusion = texture(sand_ao, sand_uv).r;
		ROUGHNESS = mix(1.0, sand_rough, sand_weight);
		AO = mix(1.0, sand_occlusion, sand_weight);
		NORMAL_MAP = mix(NORMAL_MAP, texture(sand_normal, sand_uv).rgb, sand_weight);
		sand_detail = unpack_normal(texture(sand_normal, sand_uv).rg);
		sand_detail = normalize(vec3(sand_detail.xy * 0.6, sand_detail.z));
		NORMAL_MAP_DEPTH = 0.6;
	}
	vec3 grass = grass_color.rgb;
	vec3 rock = rock_color.rgb;
	if (mountain_material_enabled || inland_material_enabled) {
		vec3 n = normalize(island_normal);
		vec3 signs = mix(vec3(-1.0), vec3(1.0), step(vec3(0.0), n));
		vec3 weights = pow(abs(n), vec3(4.0));
		weights /= weights.x + weights.y + weights.z;
		vec3 axis = abs(n.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 0.0, 1.0);
		vec3 tangent = normalize(axis - n * dot(axis, n));
		vec3 bitangent = normalize(cross(n, tangent));
		vec3 grass_detail = vec3(0.0, 0.0, 1.0);
		vec3 rock_detail = vec3(0.0, 0.0, 1.0);
		float grass_rough = 1.0;
		float grass_occlusion = 1.0;
		float rock_rough = 1.0;
		float rock_occlusion = 1.0;
		if (inland_material_enabled) {
			vec3 point = island_position / inland_tile_metres;
			grass = triplanar_sample(inland_albedo, point, signs, weights) * variation;
			grass_rough = triplanar_sample(inland_roughness, point, signs, weights).r;
			grass_occlusion = triplanar_sample(inland_ao, point, signs, weights).r;
			vec3 normal = triplanar_normal(inland_normal, point, n, signs, weights);
			grass_detail = vec3(dot(normal, tangent), dot(normal, bitangent), dot(normal, n));
		}
		if (mountain_material_enabled) {
			vec3 point = island_position / mountain_tile_metres;
			rock = triplanar_sample(mountain_albedo, point, signs, weights) * variation;
			rock_rough = triplanar_sample(mountain_roughness, point, signs, weights).r;
			rock_occlusion = triplanar_sample(mountain_ao, point, signs, weights).r;
			vec3 normal = triplanar_normal(mountain_normal, point, n, signs, weights);
			rock_detail = vec3(dot(normal, tangent), dot(normal, bitangent), dot(normal, n));
		}
		ROUGHNESS = mix(mix(sand_rough, grass_rough, terrain.x), rock_rough, terrain.y);
		AO = mix(mix(sand_occlusion, grass_occlusion, terrain.x), rock_occlusion, terrain.y);
		vec3 detail = mix(mix(sand_detail, grass_detail, terrain.x), rock_detail, terrain.y);
		NORMAL_MAP = normalize(detail) * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = 1.0;
	}
	vec3 base = mix(mix(sand, grass, terrain.x), rock, terrain.y);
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
