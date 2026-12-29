shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec3 color : source_color = vec3(1.0, 0.7, 0.2);
uniform vec3 color2 : source_color = vec3(0.3, 1.0, 0.6);
uniform float brightness = 3.0;
uniform float clock = 0.0;
uniform bool blink = true;
uniform float blink_rate = 0.35;
uniform bool legacy_blink = false;
// Brightness shared by every member; negative leaves each to its own pulse.
uniform float unison = -1.0;
varying vec4 randoms;
varying float pulse;

float variation(float value) {
	return fract(sin(value * 127.1 + 311.7) * 43758.5453);
}

float firefly_flash(float seed) {
	float member = seed * 499.0;
	float pace = mix(0.7, 1.3, variation(member + 2.0));
	float time = clock * blink_rate * pace + variation(member + 5.0) * 97.0;
	float cycle = floor(time);
	float phase = fract(time);
	float start = mix(0.1, 0.5, variation(member + cycle * 17.0));
	float duration = clamp(blink_rate * pace * mix(0.25, 0.55, variation(member + cycle * 31.0 + 9.0)), 0.04, 0.35);
	float flash = smoothstep(start, start + duration * 0.22, phase)
		* (1.0 - smoothstep(start + duration * 0.32, start + duration, phase));
	float peak = mix(0.8, 1.0, variation(member + cycle * 13.0 + 4.0));
	return 0.04 + 0.96 * flash * peak;
}

void vertex() {
	randoms = INSTANCE_CUSTOM;
	pulse = 1.0;
	if (blink) {
		if (legacy_blink) {
			pulse = 0.55 + 0.45 * pow(0.5 + 0.5 * sin(clock * 2.3 + randoms.r * 6.2831853), 2.0);
		} else if (blink_rate > 0.0) {
			pulse = firefly_flash(randoms.r);
		}
	}
	if (unison >= 0.0) {
		pulse = unison;
	}
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * size, 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * size, 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz * size, 0.0),
		vec4(MODEL_MATRIX[3].xyz, 1.0));
}

void fragment() {
	float radius = length(UV * 2.0 - 1.0);
	float glow = pow(max(0.0, 1.0 - radius), 2.0);
	ALBEDO = mix(color, color2, randoms.g) * brightness;
	ALPHA = glow * pulse;
}
