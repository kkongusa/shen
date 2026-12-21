shader_type sky;
render_mode use_debanding;

uniform sampler2D panorama : source_color, filter_linear;
uniform float panorama_energy = 1.0;
uniform float blend : hint_range(0.0, 1.0) = 0.0;
uniform vec4 sky_top : source_color;
uniform vec4 sky_horizon : source_color;
uniform vec4 ground_bottom : source_color;
uniform vec4 ground_horizon : source_color;

void sky() {
	// Match the Inferno preset's procedural sky at the end of the blend.
	float elevation = asin(clamp(EYEDIR.y, -1.0, 1.0)) / (PI * 0.5);
	float vertical = 1.0 - clamp(abs(elevation), 0.0, 1.0);
	vec3 upper = mix(sky_top.rgb, sky_horizon.rgb, pow(vertical, 1.0 / 0.15));
	vec3 lower = mix(ground_bottom.rgb, ground_horizon.rgb, pow(vertical, 1.0 / 0.02));
	if (LIGHT0_ENABLED) {
		float angle = acos(clamp(dot(LIGHT0_DIRECTION, EYEDIR), -1.0, 1.0));
		float sun_edge = clamp((angle - LIGHT0_SIZE) / (radians(30.0) - LIGHT0_SIZE), 0.0, 1.0);
		upper = mix(upper, LIGHT0_COLOR * LIGHT0_ENERGY, pow(1.0 - sun_edge, 1.0 / 0.15));
	}
	vec3 inferno = EYEDIR.y >= 0.0 ? upper : lower;
	vec3 original = texture(panorama, SKY_COORDS).rgb * panorama_energy;
	COLOR = mix(original, inferno, blend);
}
