shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

uniform float weather_time = 0.0;
uniform float amount = 0.0;
uniform vec2 wind_offset;
uniform vec3 camera_position;
uniform float water_level = 0.0;
varying float visibility;

void vertex() {
	vec3 span = vec3(64.0, 40.0, 64.0);
	vec3 travel = vec3(wind_offset.x, -(1.2 + INSTANCE_CUSTOM.w * 1.0) * weather_time, wind_offset.y);
	vec3 relative = mod(INSTANCE_CUSTOM.xyz * span + travel - camera_position + span * 0.5, span) - span * 0.5;
	relative.x += sin(weather_time * 0.7 + INSTANCE_CUSTOM.z * 50.0) * 0.5;
	vec3 center = camera_position + relative;
	float size = mix(0.045, 0.12, INSTANCE_CUSTOM.w);
	VERTEX = (VIEW_MATRIX * vec4(center, 1.0)).xyz + vec3(VERTEX.xy * size, 0.0);
	float selection = fract(INSTANCE_CUSTOM.x * 37.0 + INSTANCE_CUSTOM.y * 17.0);
	visibility = smoothstep(selection, selection + 0.08, amount);
	visibility *= smoothstep(0.0, 0.12, 1.0 - max(max(abs(relative.x) / 32.0, abs(relative.z) / 32.0), abs(relative.y) / 20.0));
	visibility *= smoothstep(water_level, water_level + 0.25, center.y);
}

void fragment() {
	float flake = 1.0 - smoothstep(0.16, 0.5, length(UV - vec2(0.5)));
	ALBEDO = vec3(0.9, 0.95, 1.0);
	ALPHA = flake * visibility * 0.9;
}
