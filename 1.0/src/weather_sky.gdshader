shader_type sky;
render_mode use_debanding;

uniform vec4 sky_top : source_color;
uniform vec4 sky_horizon : source_color;
uniform vec4 cloud_color : source_color;
uniform float coverage = 0.2;
uniform vec2 wind_offset;
uniform float sun_angular_diameter = 0.53;
uniform float sun_glow = 1.0;
uniform sampler2D moon_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform bool moon_enabled = false;
uniform vec3 moon_direction = vec3(0.0, 0.3, -0.95);
uniform mat3 moon_view = mat3(1.0);
uniform float moon_diameter = 0.518;
uniform float moon_phase = 0.5;
uniform float moon_roll = 0.0;
uniform float moon_brightness = 1.0;
uniform float moon_glow = 0.15;
uniform float moon_earthshine = 0.02;
uniform float moon_detail = 0.6;
uniform float moon_softness = 1.0;
uniform float moon_transmission = 1.0;
uniform vec4 moon_color : source_color = vec4(1.0);
uniform vec4 moon_glow_color : source_color = vec4(1.0);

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
	if (moon_enabled) {
		float alignment = dot(EYEDIR, moon_direction);
		vec3 center_view = moon_view * moon_direction;
		bool in_front = center_view.z < -0.00001;
		vec2 image_center = vec2(0.0);
		vec2 image_offset = vec2(0.0);
		if (!AT_CUBEMAP_PASS && in_front) {
			// Compensate flat-screen perspective stretching, not the world-fixed center.
			vec3 ray_view = moon_view * EYEDIR;
			image_center = center_view.xy / -center_view.z;
			image_offset = ray_view.xy / -ray_view.z - image_center;
			alignment = inversesqrt(1.0 + dot(image_offset, image_offset));
		}
		float fraction = 0.5 - 0.5 * cos(TAU * moon_phase);
		color += moon_glow_color.rgb * pow(max(alignment, 0.0), 256.0) *
			moon_glow * fraction * smoothstep(0.0, 0.01, moon_direction.y) * moon_transmission * 0.1;
		if (!AT_CUBEMAP_PASS && in_front) {
			vec3 east = normalize(cross(moon_direction, vec3(0.0, 1.0, 0.0)));
			vec3 north = cross(east, moon_direction);
			float roll = radians(moon_roll);
			vec3 up = north * cos(roll) - east * sin(roll);
			vec3 up_view = moon_view * up;
			vec2 image_up = normalize(up_view.xy + image_center * up_view.z);
			vec2 image_right = vec2(image_up.y, -image_up.x);
			vec2 p = vec2(dot(image_offset, image_right), dot(image_offset, image_up)) /
				tan(radians(moon_diameter) * 0.5);
			float radius = length(p);
			float edge = max(fwidth(radius), 0.00001) * (1.0 + moon_softness * 0.25);
			float disk = 1.0 - smoothstep(1.0 - edge * 0.5, 1.0 + edge * 0.5, radius);
			if (disk > 0.0) {
				vec3 normal = normalize(vec3(p, sqrt(max(0.0, 1.0 - dot(p, p)))));
				vec2 lunar_uv = vec2(atan(normal.x, normal.z) / TAU + 0.5, acos(clamp(normal.y, -1.0, 1.0)) / PI);
				vec3 albedo = texture(moon_texture, lunar_uv, moon_softness).rgb;
				vec3 average_albedo = textureLod(moon_texture, vec2(0.5), 11.0).rgb;
				albedo = mix(average_albedo, albedo, moon_detail * moon_transmission);
				vec3 sunlight = vec3(sin(TAU * moon_phase), 0.0, -cos(TAU * moon_phase));
				float illumination = max(dot(normal, sunlight), 0.0);
				color += albedo * moon_color.rgb * moon_brightness * (illumination + moon_earthshine) * disk * moon_transmission;
			}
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
