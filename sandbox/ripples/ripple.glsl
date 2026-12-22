#[compute]
#version 450

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(rg32f, set = 0, binding = 0) uniform readonly image2D previous_state;
layout(rg32f, set = 0, binding = 1) uniform writeonly image2D next_state;

layout(push_constant, std430) uniform Parameters {
	float speed_factor;
	float damping;
	float impact_x;
	float impact_z;
	float impact_radius;
	float impact_strength;
	float clear_state;
	float edge_width;
} params;

void main() {
	ivec2 cell = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(previous_state);
	if (any(greaterThanEqual(cell, size))) {
		return;
	}
	if (params.clear_state > 0.5) {
		imageStore(next_state, cell, vec4(0.0));
		return;
	}

	ivec2 last = size - ivec2(1);
	vec2 state = imageLoad(previous_state, cell).rg;
	float left = imageLoad(previous_state, clamp(cell + ivec2(-1, 0), ivec2(0), last)).r;
	float right = imageLoad(previous_state, clamp(cell + ivec2(1, 0), ivec2(0), last)).r;
	float up = imageLoad(previous_state, clamp(cell + ivec2(0, -1), ivec2(0), last)).r;
	float down = imageLoad(previous_state, clamp(cell + ivec2(0, 1), ivec2(0), last)).r;
	float height = (2.0 * state.r - state.g + params.speed_factor *
		(left + right + up + down - 4.0 * state.r)) * params.damping;

	vec2 uv = (vec2(cell) + 0.5) / vec2(size);
	float distance_to_impact = length(uv - vec2(params.impact_x, params.impact_z));
	float radius = max(params.impact_radius, 0.0001);
	height -= params.impact_strength * exp(-4.0 * distance_to_impact * distance_to_impact / (radius * radius));
	float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
	height *= smoothstep(0.0, params.edge_width, edge);
	imageStore(next_state, cell, vec4(height, state.r, 0.0, 0.0));
}
