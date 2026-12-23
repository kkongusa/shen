#[compute]
#version 450

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(rg32f, set = 0, binding = 0) uniform readonly image2DArray previous_state;
layout(rg32f, set = 0, binding = 1) uniform writeonly image2DArray next_state;

struct Tile {
	ivec4 neighbors;
	vec4 location;
};
layout(std430, set = 0, binding = 2) readonly buffer Topology {
	Tile tiles[];
};
layout(std430, set = 0, binding = 3) buffer Activity {
	uint activity[];
};
shared uint peak;
shared uint edges;

layout(push_constant, std430) uniform Parameters {
	float speed_factor;
	float damping;
	float impact_x;
	float impact_z;
	float impact_radius;
	float impact_strength;
	float clear_state;
	float quiet_height;
	float tile_size;
	float origin_x;
	float origin_z;
	float padding;
} params;

float neighbor_height(ivec2 cell, int layer, int direction, ivec2 size) {
	if (any(lessThan(cell, ivec2(0))) || any(greaterThanEqual(cell, size))) {
		layer = tiles[layer].neighbors[direction];
		if (layer < 0) {
			return 0.0;
		}
		cell = (cell + size) % size;
	}
	return imageLoad(previous_state, ivec3(cell, layer)).r;
}

void main() {
	ivec2 cell = ivec2(gl_GlobalInvocationID.xy);
	int layer = int(gl_GlobalInvocationID.z);
	ivec2 size = imageSize(previous_state).xy;
	if (tiles[layer].location.z < 0.5) {
		return;
	}
	if (params.clear_state > 0.5) {
		imageStore(next_state, ivec3(cell, layer), vec4(0.0));
		return;
	}
	if (gl_LocalInvocationIndex == 0U) {
		peak = 0U;
		edges = 0U;
	}
	barrier();
	vec2 state = imageLoad(previous_state, ivec3(cell, layer)).rg;
	float left = neighbor_height(cell + ivec2(-1, 0), layer, 0, size);
	float right = neighbor_height(cell + ivec2(1, 0), layer, 1, size);
	float up = neighbor_height(cell + ivec2(0, -1), layer, 2, size);
	float down = neighbor_height(cell + ivec2(0, 1), layer, 3, size);
	float height = (2.0 * state.r - state.g + params.speed_factor *
		(left + right + up + down - 4.0 * state.r)) * params.damping;

	vec2 world = vec2(params.origin_x, params.origin_z) +
		(tiles[layer].location.xy + (vec2(cell) + 0.5) / vec2(size)) * params.tile_size;
	float distance_to_impact = length(world - vec2(params.impact_x, params.impact_z));
	float radius = max(params.impact_radius, 0.0001);
	height -= params.impact_strength * exp(-4.0 * distance_to_impact * distance_to_impact / (radius * radius));
	imageStore(next_state, ivec3(cell, layer), vec4(height, state.r, 0.0, 0.0));

	float amplitude = max(abs(height), max(abs(state.r), abs(state.g)));
	if (amplitude >= params.quiet_height) {
		atomicMax(peak, floatBitsToUint(amplitude));
		uint mask = (cell.x < 16 ? 1U : 0U) | (cell.x >= size.x - 16 ? 2U : 0U) |
			(cell.y < 16 ? 4U : 0U) | (cell.y >= size.y - 16 ? 8U : 0U);
		atomicOr(edges, mask);
	}
	barrier();
	if (gl_LocalInvocationIndex == 0U && peak != 0U) {
		atomicMax(activity[layer * 2], peak);
		atomicOr(activity[layer * 2 + 1], edges);
	}
}
