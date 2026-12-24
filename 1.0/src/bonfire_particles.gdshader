shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform int kind = 0;
uniform float clock = 0.0;
uniform float seed = 8137.0;
uniform float fire_height = 2.2;
uniform float pulse = 1.0;
uniform float amount = 1.0;
uniform vec2 wind = vec2(0.3, 0.1);
uniform vec3 fire_color : source_color = vec3(1.0, 0.55, 0.22);
varying vec4 randoms;
varying float life;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), u.x), u.y);
}

void vertex() {
	randoms = INSTANCE_CUSTOM;
	float phase = randoms.r * 6.2831853 + seed * 0.013;
	float scale_factor = length(MODEL_MATRIX[0].xyz);
	vec3 center = MODEL_MATRIX[3].xyz;
	float period = mix(2.0, 5.0, randoms.g);
	life = fract(clock / period + randoms.b);
	vec3 offset = vec3(cos(phase), 0.0, sin(phase)) * randoms.g * 0.4;
	if (kind == 0) {
		VERTEX.y += 0.5;
		VERTEX.y *= fire_height * mix(0.65, 1.1, randoms.g) * (0.9 + 0.1 * sin(clock * 5.3 + phase));
		VERTEX.x *= mix(0.6, 1.1, randoms.b);
		offset.y = 0.18;
		offset.xz += wind * pow(max(VERTEX.y, 0.0), 1.4) * 0.12;
	} else {
		float age = life * period;
		offset.y = 0.4 + age * (kind == 1 ? 1.6 : 0.7);
		offset.xz += wind * age * age * 0.12 + vec2(sin(age * 2.0 + phase), cos(age * 1.7 + phase)) * age * 0.1;
		float width = kind == 1 ? mix(0.018, 0.045, randoms.g) : 0.4 + age * 0.6;
		VERTEX.xy *= width;
	}
	center += offset * scale_factor;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * scale_factor, 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * scale_factor, 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz * scale_factor, 0.0),
		vec4(center, 1.0));
}

void fragment() {
	if (kind > 0 && randoms.a >= amount) {
		discard;
	}
	vec2 p = UV * 2.0 - 1.0;
	float opacity;
	vec3 color;
	if (kind == 0) {
		float y = 1.0 - UV.y;
		float n = noise(vec2(p.x * 3.0 + randoms.r * 19.0, y * 5.0 - clock * 3.0));
		float bend = sin(y * 5.0 - clock * 4.0 + randoms.r * 20.0) * y * 0.18;
		float width = pow(max(0.0, 1.0 - y), 0.7) * (0.35 + n * 0.8);
		float core = clamp(1.0 - abs(p.x + bend) / max(width, 0.001), 0.0, 1.0);
		opacity = smoothstep(0.0, 0.08, y) * (1.0 - smoothstep(0.75, 1.0, y)) * core * (0.3 + n * 0.7);
		color = mix(fire_color * vec3(1.0, 0.45, 0.1), mix(fire_color, vec3(1.0, 0.85, 0.45), 0.65), core * (1.0 - y));
		opacity *= 0.65;
		color *= 2.8 * pulse;
	} else if (kind == 1) {
		opacity = max(0.0, 1.0 - dot(p, p)) * (1.0 - life) * smoothstep(0.0, 0.08, life);
		color = mix(fire_color * vec3(0.8, 0.1, 0.01), vec3(1.0, 0.8, 0.35), 1.0 - life) * 3.0;
	} else {
		opacity = max(0.0, 1.0 - dot(p, p)) * sin(life * 3.14159265) * 0.09;
		opacity *= 0.4 + noise(p * 3.0 + randoms.r * 27.0) * 0.6;
		color = vec3(0.10, 0.095, 0.09);
	}
	ALBEDO = color;
	ALPHA = opacity;
}
