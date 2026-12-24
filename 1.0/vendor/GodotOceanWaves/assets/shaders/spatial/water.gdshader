shader_type spatial;
render_mode world_vertex_coords, shadows_disabled, depth_draw_always;
/**
 * Water lighting model roughly follows the 2019 GDC talk: "Wakes, Explosions and Lighting: Interactive Water Simulation in Atlas".
 * Source: https://gpuopen.com/gdc-presentations/2019/gdc-2019-agtd6-interactive-water-simulation-in-atlas.pdf
 */

#define MAX_CASCADES 8    // I am unsure how to generalize this.
#define REFLECTANCE  0.02 // Reflectance from air to water (eta=1.33).

global uniform vec4 water_color : source_color;
global uniform vec4 foam_color : source_color;

uniform float roughness : hint_range(0.0, 1.0) = 0.4;
uniform float normal_strength : hint_range(0.0, 1.0) = 1.0; // Global normal strength
uniform bool underwater_visibility = true;
uniform float water_clarity : hint_range(0.5, 100.0) = 12.0;
uniform float refraction_strength : hint_range(0.0, 24.0) = 8.0;
uniform sampler2D scene_color : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform bool shore_enabled = false;
uniform sampler2D shore_heightmap : filter_linear, repeat_disable;
uniform vec2 shore_extent;
uniform mat4 shore_world_to_island;
uniform mat4 shore_island_to_world;
uniform bool ripple_enabled = false;
uniform sampler2DArray ripple_height : filter_linear, repeat_disable;
uniform sampler2D ripple_lookup : filter_nearest, repeat_disable;
uniform vec2 ripple_origin;
uniform float ripple_size = 32.0;
uniform float ripple_normal_strength = 1.5;

group_uniforms cascade_data;
uniform vec4 map_scales[MAX_CASCADES];               // Scales for displacement/normal maps. Packed: [uv scale, displacement scale, normal scale]
global uniform uint num_cascades;
global uniform sampler2DArray displacements;         // Each layer represents one wave cascade.
global uniform sampler2DArray normals : hint_normal; // Each layer represents one wave cascade.

varying float wave_height;
varying float foam_factor;
varying float fresnel;
varying vec3 shore_water_position;
varying vec2 ripple_world_xz;

int ripple_layer(ivec2 tile) {
	int bucket = ((tile.x * 18397) ^ (tile.y * 20483)) & 4095;
	for (int probe = 0; probe < 128; probe++) {
		vec3 entry = texelFetch(ripple_lookup, ivec2(bucket % 64, bucket / 64), 0).xyz;
		if (entry.z == 0.0) {
			return -1;
		}
		if (all(equal(ivec2(entry.xy), tile))) {
			return int(entry.z) - 1;
		}
		bucket = (bucket + 1) & 4095;
	}
	return -1;
}

float ripple_cell(ivec2 cell, int size) {
	ivec2 tile = ivec2(floor(vec2(cell) / float(size)));
	int layer = ripple_layer(tile);
	if (layer < 0) {
		return 0.0;
	}
	return texelFetch(ripple_height, ivec3(cell - tile * size, layer), 0).r;
}

float ripple_at(vec2 world_xz) {
	vec2 position = (world_xz - ripple_origin) / ripple_size;
	ivec2 tile = ivec2(floor(position));
	int size = textureSize(ripple_height, 0).x;
	vec2 uv = fract(position);
	float half_cell = 0.5 / float(size);
	if (all(greaterThanEqual(uv, vec2(half_cell))) && all(lessThanEqual(uv, vec2(1.0 - half_cell)))) {
		int layer = ripple_layer(tile);
		if (layer < 0) {
			return 0.0;
		}
		return textureLod(ripple_height, vec3(uv, float(layer)), 0.0).r;
	}
	// Bilinear samples at tile seams must read the neighboring layer, not clamp.
	vec2 cell = position * float(size) - 0.5;
	ivec2 first = ivec2(floor(cell));
	vec2 weight = fract(cell);
	return mix(
		mix(ripple_cell(first, size), ripple_cell(first + ivec2(1, 0), size), weight.x),
		mix(ripple_cell(first + ivec2(0, 1), size), ripple_cell(first + ivec2(1, 1), size), weight.x),
		weight.y);
}

float shore_ground(vec3 world_position) {
	vec3 local_position = (shore_world_to_island * vec4(world_position, 1.0)).xyz;
	vec2 shore_uv = local_position.xz / (shore_extent * 2.0) + vec2(0.5);
	if (any(lessThan(shore_uv, vec2(0.0))) || any(greaterThan(shore_uv, vec2(1.0)))) {
		return -100000.0;
	}
	vec2 map_size = vec2(textureSize(shore_heightmap, 0));
	vec2 sample_uv = (shore_uv * (map_size - 1.0) + 0.5) / map_size;
	float local_height = texture(shore_heightmap, sample_uv).r;
	return (shore_island_to_world * vec4(local_position.x, local_height, local_position.z, 1.0)).y;
}

void vertex() {
	UV = VERTEX.xz;
	ripple_world_xz = VERTEX.xz;
	float distance_factor = min(exp(-(length(VERTEX.xz - CAMERA_POSITION_WORLD.xz) - 150.0)*0.007), 1.0); // Displacement amonut falls off after 150m.

	// Read displacements from displacement maps.
	vec3 displacement = vec3(0);
	for (uint i = 0U; i < num_cascades; ++i) {
		vec4 scales = map_scales[i];
		displacement += texture(displacements, vec3(UV*scales.xy, float(i))).xyz * scales.z;
	}
	if (shore_enabled) {
		float depth = VERTEX.y - shore_ground(VERTEX);
		float shallow = 1.0 - smoothstep(2.0, 8.0, depth);
		float damping = mix(0.25, 1.0, smoothstep(0.0, 3.0, depth));
		displacement *= damping * (1.0 + 0.2 * shallow);
	}
	VERTEX += displacement * distance_factor;
	if (ripple_enabled) {
		VERTEX.y += ripple_at(ripple_world_xz);
	}
	shore_water_position = VERTEX;
	wave_height = displacement.y;
}

/** Filter weights for a cubic B-spline. */
vec4 cubic_weights(float a) {
	float a2 = a*a;
	float a3 = a2*a;
	
	float w0 =-a3     + a2*3.0 - a*3.0 + 1.0;
	float w1 = a3*3.0 - a2*6.0         + 4.0;
	float w2 =-a3*3.0 + a2*3.0 + a*3.0 + 1.0;
	float w3 = a3;
	return vec4(w0, w1, w2, w3) / 6.0;
}

/** Performs bicubic B-spline filtering on the provided sampler. */
// Source: https://developer.nvidia.com/gpugems/gpugems2/part-iii-high-quality-rendering/chapter-20-fast-third-order-texture-filtering
vec4 texture_bicubic(in sampler2DArray sampler, in vec3 uvw) {
	vec2 dims = vec2(textureSize(sampler, 0).xy);
	vec2 dims_inv = 1.0 / dims;
	uvw.xy = uvw.xy*dims + 0.5;
	
	vec2 fuv = fract(uvw.xy);
	vec4 wx = cubic_weights(fuv.x);
	vec4 wy = cubic_weights(fuv.y);

	vec4 g = vec4(wx.xz + wx.yw, wy.xz + wy.yw);
	vec4 h = (vec4(wx.yw, wy.yw) / g + vec2(-1.5, 0.5).xyxy + floor(uvw.xy).xxyy)*dims_inv.xxyy;
	vec2 w = g.xz / (g.xz + g.yw);
    return mix(
		mix(texture(sampler, vec3(h.yw, uvw.z)), texture(sampler, vec3(h.xw, uvw.z)), w.x),
		mix(texture(sampler, vec3(h.yz, uvw.z)), texture(sampler, vec3(h.xz, uvw.z)), w.x), w.y); 
}

vec3 scene_position(vec2 uv, float depth, mat4 inverse_projection) {
	vec4 position = inverse_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return position.xyz / position.w;
}

void fragment() {
	float map_size = float(textureSize(normals, 0).x);
	float dist = length(VERTEX.xz);
	// Read foam and normal information from normal maps.
	vec3 gradient = vec3(0);
	for (uint i = 0U; i < num_cascades; ++i) {
		vec4 scales = map_scales[i];
		vec3 coords = vec3(UV*scales.xy, float(i));
		float ppm = map_size * min(scales.x, scales.y); // Pixels per meter
		// Mix between bicubic and bilinear filtering depending on the world space pixels per meter.
		// This is dependent on the tile size as well as displacement/normal map resolution.
		gradient += mix(texture_bicubic(normals, coords), texture(normals, coords), min(1.0, ppm*0.1)).xyw * vec3(scales.ww, 1.0);
	}
		
	foam_factor = smoothstep(0.0, 1.0, gradient.z*0.75) * exp(-dist*0.0075);
	if (shore_enabled) {
		float water_depth = shore_water_position.y - shore_ground(shore_water_position);
		if (water_depth < 0.0) {
			discard;
		}
		float shore_foam = (1.0 - smoothstep(0.1, 2.0, water_depth)) * 0.8;
		foam_factor = max(foam_factor, shore_foam);
	}
	ALBEDO = mix(water_color.rgb, foam_color.rgb, foam_factor);

	gradient *= mix(0.015, normal_strength, exp(-dist*0.0175)); // Blend normal with terrain normal as distance increases.
	if (ripple_enabled) {
		float step_size = ripple_size / float(textureSize(ripple_height, 0).x);
		vec2 ripple_gradient = vec2(
			ripple_at(ripple_world_xz + vec2(step_size, 0.0)) - ripple_at(ripple_world_xz - vec2(step_size, 0.0)),
			ripple_at(ripple_world_xz + vec2(0.0, step_size)) - ripple_at(ripple_world_xz - vec2(0.0, step_size))
		) / (2.0 * step_size);
		gradient.xy += ripple_gradient * ripple_normal_strength;
	}
	NORMAL = (VIEW_MATRIX * vec4(normalize(vec3(-gradient.x, 1.0, -gradient.y)), 0.0)).xyz;

	fresnel = mix(pow(1.0 - dot(VIEW, NORMAL), 5.0*exp(-2.69*roughness)) / (1.0 + 22.7*pow(roughness, 1.5)), 1.0, REFLECTANCE);
	ROUGHNESS = (1.0 - fresnel) * foam_factor + 0.4; // Roughness is proportional to foam/fog amount and fresnel.

	// Composite opaque scenery ourselves; ordinary alpha blending cannot model colored absorption.
	ALPHA = 1.0;
	if (underwater_visibility && CAMERA_POSITION_WORLD.y > shore_water_position.y) {
		float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
		// Forward+ uses reversed Z: zero is sky, not a submerged object.
		if (depth > 0.000001) {
			vec3 behind = scene_position(SCREEN_UV, depth, INV_PROJECTION_MATRIX);
			float path_length = length(behind - VERTEX);
			if (behind.z < VERTEX.z && path_length < water_clarity * 5.0) {
				vec2 sample_uv = SCREEN_UV;
				if (refraction_strength > 0.0) {
					vec3 flat_normal = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
					vec2 offset = (NORMAL.xy - flat_normal.xy) * refraction_strength / VIEWPORT_SIZE;
					vec2 candidate_uv = SCREEN_UV + offset * smoothstep(0.0, 1.0, path_length);
					if (all(greaterThan(candidate_uv, vec2(0.0))) && all(lessThan(candidate_uv, vec2(1.0)))) {
						float candidate_depth = textureLod(scene_depth, candidate_uv, 0.0).r;
						// Reject sky, foreground silhouettes and discontinuities instead of smearing them into the water.
						if (candidate_depth > 0.000001) {
							vec3 candidate = scene_position(candidate_uv, candidate_depth, INV_PROJECTION_MATRIX);
							if (candidate.z < VERTEX.z && abs(candidate.z - behind.z) < max(0.5, path_length * 0.25)) {
								sample_uv = candidate_uv;
								path_length = length(candidate - VERTEX);
							}
						}
					}
				}
				float reflectance = REFLECTANCE + (1.0 - REFLECTANCE) * pow(1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0), 5.0);
				vec3 transmission = exp(-vec3(2.3, 1.0, 0.65) * (2.302585 * path_length / water_clarity));
				transmission *= (1.0 - reflectance) * (1.0 - foam_factor);
				ALBEDO *= vec3(1.0) - transmission;
				EMISSION = textureLod(scene_color, sample_uv, 0.0).rgb * transmission;
			}
		}
	}
}

float smith_masking_shadowing(in float cos_theta, in float alpha) {
	float a = cos_theta / (alpha * sqrt(1.0 - cos_theta*cos_theta)); // Approximate: 1.0 / (alpha * tan(acos(cos_theta)))
	float a_sq = a*a;
	return a < 1.6 ? (1.0 - 1.259*a + 0.396*a_sq) / (3.535*a + 2.181*a_sq) : 0.0;
}

// Source: https://github.com/godotengine/godot/blob/7b56111c297f24304eb911fe75082d8cdc3d4141/drivers/gles3/shaders/scene.glsl#L995
float ggx_distribution(in float cos_theta, in float alpha) {
	float a_sq = alpha*alpha;
	float d = 1.0 + (a_sq - 1.0) * cos_theta * cos_theta;
	return a_sq / (PI * d*d);
}

void light() {
	vec3 halfway = normalize(LIGHT + VIEW);
	float dot_nl = max(dot(NORMAL, LIGHT), 2e-5);
	float dot_nv = max(dot(NORMAL, VIEW), 2e-5);

	// --- SPECULAR ---
	float light_mask = smith_masking_shadowing(roughness, dot_nv);
	float view_mask = smith_masking_shadowing(roughness, dot_nl);
	float microfacet_distribution = ggx_distribution(dot(NORMAL, halfway), roughness);
	float geometric_attenuation = 1.0 / (1.0 + light_mask + view_mask);
	SPECULAR_LIGHT += fresnel * microfacet_distribution * geometric_attenuation / (4.0 * dot_nv + 0.1) * ATTENUATION;

	// --- DIFFUSE ---
	const vec3 sss_modifier = vec3(0.9,1.15,0.85); // Subsurface scattering produces a 'greener' color.
	float sss_height = 1.0*max(0.0, wave_height + 2.5) * pow(max(dot(LIGHT, -VIEW), 0.0), 4.0) * pow(0.5 - 0.5 * dot(LIGHT, NORMAL), 3.0);
	float sss_near = 0.5*pow(dot_nv, 2.0);
	float lambertian = 0.5*dot_nl;
	DIFFUSE_LIGHT += mix((sss_height + sss_near) * sss_modifier / (1.0 + light_mask) + lambertian, foam_color.rgb, foam_factor) * (1.0 - fresnel) * ATTENUATION * LIGHT_COLOR;
}
