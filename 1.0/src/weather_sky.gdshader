shader_type sky;
render_mode use_debanding;

uniform vec4 sky_top : source_color;
uniform vec4 sky_horizon : source_color;
uniform vec4 cloud_color : source_color;
uniform float coverage = 0.2;
uniform vec2 wind_offset;
uniform float sun_angular_diameter = 0.53;
uniform float sun_glow = 1.0;

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(dot(cell, vec2(127.1, 311.7)),
		dot(cell + vec2(1.0, 0.0), vec2(127.1, 311.7)),
		dot(cell + vec2(0.0, 1.0), vec2(127.1, 311.7)),
		dot(cell + vec2(1.0), vec2(127.1, 311.7)))) * 43758.5453);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

void sky() {
	float height = clamp(EYEDIR.y, 0.0, 1.0);
	vec3 color = mix(sky_horizon.rgb, sky_top.rgb, pow(height, 0.35));
	if (LIGHT0_ENABLED) {
		float alignment = clamp(dot(EYEDIR, LIGHT0_DIRECTION), 0.0, 1.0);
		float daylight = smoothstep(-0.08, 0.05, LIGHT0_DIRECTION.y);
		color += LIGHT0_COLOR * LIGHT0_ENERGY * daylight *
			pow(alignment, 96.0) * 0.25 * sun_glow;
		// Direct lighting already represents the solar disk; don't bake it into IBL too.
		if (!AT_CUBEMAP_PASS) {
			float distance_to_sun = length(EYEDIR - LIGHT0_DIRECTION);
			float radius = 2.0 * sin(radians(sun_angular_diameter) * 0.25);
			float edge = max(fwidth(distance_to_sun), 0.000001);
			float disk = 1.0 - smoothstep(radius - edge * 0.5, radius + edge * 0.5, distance_to_sun);
			color += LIGHT0_COLOR * LIGHT0_ENERGY * daylight * disk * 3.0;
		}
	}
	vec2 uv = EYEDIR.xz / (max(height, 0.0) + 0.22) * 2.8 + wind_offset * 0.007;
	float field = noise(uv) * 0.58 + noise(uv * 2.03) * 0.28 + noise(uv * 4.1) * 0.14;
	float clouds = smoothstep(1.0 - coverage, 1.12 - coverage, field);
	clouds *= smoothstep(0.0, 0.18, height);
	color = mix(color, cloud_color.rgb * (0.7 + field * 0.3), clouds);
	vec3 ground = mix(sky_horizon.rgb, sky_horizon.rgb * 0.45, smoothstep(0.0, 0.35, -EYEDIR.y));
	COLOR = EYEDIR.y >= 0.0 ? color : ground;
}
