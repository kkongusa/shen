shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;

#include "res://canopy_shape.gdshaderinc"

uniform vec3 cloud_size;
uniform float rain_time;
uniform float rain_lifetime = 2.0;
uniform float rain_seed;
uniform float ocean_level;
uniform bool ocean_enabled;
uniform bool natural_canopy = false;
uniform vec3 rain_color = vec3(0.55, 0.82, 0.92);
uniform float rain_opacity = 0.4;

varying float world_height;
varying float rain_weight;

// Integer hashing avoids the angular bands produced by a quantized sine hash.
uint hash_value(uint value) {
	value ^= value >> 16u;
	value *= 0x7feb352du;
	value ^= value >> 15u;
	value *= 0x846ca68bu;
	return value ^ (value >> 16u);
}

float random_value(uint value) {
	return float(hash_value(value) >> 8u) * (1.0 / 16777216.0);
}

float puff_bottom(vec2 point, vec3 center, vec3 radius, inout float interior) {
	vec2 offset = (point - center.xz) / radius.xz;
	float radial = dot(offset, offset);
	interior = max(interior, 1.0 - sqrt(radial));
	float remaining = 1.0 - radial;
	return remaining >= 0.0 ? center.y - radius.y * sqrt(remaining) : 10.0;
}

float cloud_bottom(vec2 point, out float interior) {
	// Match the broad lobes in cloud.gdshader; wispy erosion is intentionally omitted.
	interior = 0.0;
	float bottom = puff_bottom(point, vec3(0.0, -0.18, 0.0), vec3(0.80, 0.54, 0.68), interior);
	bottom = min(bottom, puff_bottom(point, vec3(-0.38, 0.02, 0.05), vec3(0.49, 0.55, 0.51), interior));
	bottom = min(bottom, puff_bottom(point, vec3(0.22, 0.17, 0.04), vec3(0.53, 0.67, 0.55), interior));
	bottom = min(bottom, puff_bottom(point, vec3(0.51, -0.13, -0.13), vec3(0.38, 0.43, 0.44), interior));
	bottom = min(bottom, puff_bottom(point, vec3(-0.10, -0.16, -0.43), vec3(0.48, 0.43, 0.40), interior));
	if (natural_canopy) {
		bottom = min(bottom, puff_bottom(point, canopy_core_center, canopy_core_radius, interior));
	}
	return bottom;
}

void vertex() {
	uint id = uint(INSTANCE_ID) ^ hash_value(floatBitsToUint(rain_seed));
	float period = rain_lifetime * mix(0.75, 1.0, random_value(id ^ 0x9e3779b9u));
	float cycle_time = rain_time / period + random_value(id ^ 0x85ebca6bu);
	uint cycle = uint(floor(cycle_time));
	float age = fract(cycle_time) * period;
	uint sample_seed = id ^ hash_value(cycle);
	vec2 footprint = vec2(0.0);
	float bottom = 10.0;
	float interior = 0.0;
	rain_weight = 1.0;
	// Reject points outside the lobes rather than folding them into a dense band.
	for (int attempt = 0; attempt < 8; attempt++) {
		vec2 sample_point = vec2(random_value(sample_seed ^ 0xc2b2ae35u), random_value(sample_seed ^ 0x27d4eb2fu));
		if (natural_canopy) {
			footprint = sample_point * 2.0 - 1.0;
		} else {
			float radius = sqrt(sample_point.x);
			float angle = sample_point.y * 6.28318530718;
			footprint = vec2(0.01, -0.075) + vec2(0.88, 0.755) * radius * vec2(cos(angle), sin(angle));
		}
		bottom = cloud_bottom(footprint, interior);
		if (bottom <= 1.0) {
			break;
		}
		sample_seed = hash_value(sample_seed ^ 0x9e3779b9u);
	}
	if (natural_canopy) {
		rain_weight = smoothstep(0.08, 0.95, interior);
	} else if (bottom > 1.0) {
		footprint *= 0.3;
		bottom = cloud_bottom(footprint, interior);
	}
	vec3 start = vec3(footprint.x, bottom + (natural_canopy ? 0.24 : 0.12), footprint.y) * cloud_size * 0.5;
	vec3 world = (MODEL_MATRIX * vec4(start, 1.0)).xyz;
	world.y -= 5.0 * age + 4.9 * age * age;
	world += VERTEX;
	world_height = world.y;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
}

void fragment() {
	if (rain_weight <= 0.0 || (ocean_enabled && world_height < ocean_level)) {
		discard;
	}
	ALBEDO = rain_color;
	ROUGHNESS = 0.1;
	ALPHA = rain_opacity * rain_weight;
}
