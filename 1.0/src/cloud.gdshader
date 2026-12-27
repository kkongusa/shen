shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

#include "res://canopy_shape.gdshaderinc"

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 cloud_size = vec3(22.0, 12.0, 16.0);
uniform float density = 0.6;
uniform bool rain_canopy = false;
uniform bool natural_canopy = false;
uniform float seed = 0.0;
uniform vec3 light_color : source_color = vec3(1.0, 0.87, 0.68);
uniform float light_energy = 2.0;
uniform float light_range = 24.0;
uniform vec3 sun_direction = vec3(0.3, 0.8, 0.2);
uniform vec3 sun_color : source_color = vec3(1.0);
uniform float sun_energy = 1.0;
uniform vec3 ambient_color : source_color = vec3(0.5, 0.6, 0.7);
uniform bool ocean_enabled = false;
uniform float ocean_level = 0.0;

varying vec3 world_vertex;

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 cell = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(cell), hash(cell + vec3(1, 0, 0)), f.x),
			mix(hash(cell + vec3(0, 1, 0)), hash(cell + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(cell + vec3(0, 0, 1)), hash(cell + vec3(1, 0, 1)), f.x),
			mix(hash(cell + vec3(0, 1, 1)), hash(cell + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float puff(vec3 p, vec3 center, vec3 radius) {
	return (1.0 - length((p - center) / radius)) * min(radius.x, min(radius.y, radius.z));
}

float cloud_density(vec3 local) {
	vec3 p = local / cloud_size * 2.0;
	vec3 offset = vec3(seed * 0.13, seed * 0.37, seed * 0.21);
	float body = puff(p, vec3(0.0, -0.18, 0.0), vec3(0.80, 0.54, 0.68));
	body = max(body, puff(p, vec3(-0.38, 0.02, 0.05), vec3(0.49, 0.55, 0.51)));
	body = max(body, puff(p, vec3(0.22, 0.17, 0.04), vec3(0.53, 0.67, 0.55)));
	body = max(body, puff(p, vec3(0.51, -0.13, -0.13), vec3(0.38, 0.43, 0.44)));
	body = max(body, puff(p, vec3(-0.10, -0.16, -0.43), vec3(0.48, 0.43, 0.40)));
	if (natural_canopy) {
		body = max(body, puff(p, canopy_core_center, canopy_core_radius));
	}
	float detail = noise(p * 4.0 + offset) * 0.55
		+ noise(p * 9.0 - offset) * 0.30
		+ noise(p * 19.0 + offset) * 0.15;
	float cloud = smoothstep(0.0, 0.12, body - (1.0 - detail) * 0.23);
	if (rain_canopy && !natural_canopy) {
		// Keep the launch footprint filled, including instruments near its corners.
		float edge = max(abs(p.x), abs(p.z));
		float ceiling = 0.61 + detail * 0.25;
		float sheet = (1.0 - smoothstep(0.85, 0.99, edge))
			* (1.0 - smoothstep(ceiling - 0.19, ceiling, abs(p.y + 0.03)));
		cloud = max(cloud, sheet * (0.62 + detail * 0.38));
	}
	float boundary = 1.0 - smoothstep(0.85, 1.0, max(abs(p.x), max(abs(p.y), abs(p.z))));
	return density * cloud * boundary;
}

void vertex() {
	world_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 camera = INV_VIEW_MATRIX[3].xyz;
	vec3 ray = normalize(world_vertex - camera);
	mat4 inverse_model = inverse(MODEL_MATRIX);
	vec3 origin = (inverse_model * vec4(camera, 1.0)).xyz;
	vec3 direction = (inverse_model * vec4(ray, 0.0)).xyz;
	vec3 safe_direction = mix(vec3(0.000001), direction, greaterThan(abs(direction), vec3(0.000001)));
	vec3 near_box = (-cloud_size * 0.5 - origin) / safe_direction;
	vec3 far_box = (cloud_size * 0.5 - origin) / safe_direction;
	vec3 front = min(near_box, far_box);
	vec3 back = max(near_box, far_box);
	float entry = max(max(front.x, front.y), max(front.z, 0.0));
	float exit = min(min(back.x, back.y), back.z);
	// Transmitting water is no longer in the opaque depth copy used below.
	if (ocean_enabled && camera.y >= ocean_level && ray.y < -0.000001) {
		exit = min(exit, (ocean_level - camera.y) / ray.y);
	}
	// Clip the integration at opaque terrain and buildings, including when inside the cloud.
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	if (depth > 0.000001) {
		vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
		vec3 scene_world = (INV_VIEW_MATRIX * vec4(scene.xyz / scene.w, 1.0)).xyz;
		exit = min(exit, dot(scene_world - camera, ray));
	}
	if (exit <= entry) {
		discard;
	}
	float step_size = (exit - entry) / 48.0;
	float jitter = hash(vec3(FRAGCOORD.xy, seed));
	float travel = entry + step_size * jitter;
	float transmission = 1.0;
	vec3 scattering = vec3(0.0);
	float shadow_step = min(cloud_size.x, min(cloud_size.y, cloud_size.z)) * 0.17;
	vec3 to_sun = (inverse_model * vec4(sun_direction, 0.0)).xyz;
	for (int i = 0; i < 48; i++) {
		vec3 sample_position = origin + direction * travel;
		float amount = cloud_density(sample_position);
		if (amount > 0.001) {
			float shadow = cloud_density(sample_position + to_sun * shadow_step)
				+ cloud_density(sample_position + to_sun * shadow_step * 2.5);
			float sun_visibility = exp(-shadow * shadow_step * 1.4);
			float facing = clamp((amount - cloud_density(sample_position + to_sun * 0.4))
				/ max(density * 0.4, 0.001), -1.0, 1.0) * 0.5 + 0.5;
			float height = clamp(sample_position.y / cloud_size.y + 0.5, 0.0, 1.0);
			vec3 illumination = ambient_color * mix(0.09, 0.20, height)
				+ sun_color * sun_energy * (0.06 + 0.85 * sun_visibility) * mix(0.35, 1.0, facing);
			float core_distance = length(sample_position);
			float core = pow(max(1.0 - core_distance / light_range, 0.0), 3.0)
				* exp(-density * core_distance * 0.16);
			illumination += light_color * light_energy * core * 0.35;
			float opacity = 1.0 - exp(-amount * step_size);
			scattering += transmission * opacity * illumination;
			transmission *= 1.0 - opacity;
			if (transmission < 0.01) {
				break;
			}
		}
		travel += step_size;
	}
	ALPHA = 1.0 - transmission;
	ALBEDO = scattering / max(ALPHA, 0.0001);
}
