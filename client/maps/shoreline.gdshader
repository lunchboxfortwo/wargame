shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

uniform sampler2D bathymetry : filter_linear, repeat_disable;
uniform float map_size = 190.0;
uniform vec3 deep : source_color = vec3(0.070, 0.351, 0.476);
uniform vec3 middle : source_color = vec3(0.100, 0.576, 0.624);
uniform vec3 shallow : source_color = vec3(0.350, 0.814, 0.732);
uniform vec3 foam : source_color = vec3(0.925, 0.988, 0.895);

varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = world_xz;
	vec2 bath = texture(bathymetry, p / map_size + 0.5).rg;
	float shore = bath.r * 16.0;
	float depth = bath.g * 16.0;
	float current = sin(dot(p, vec2(0.087, -0.17)) + TIME * 0.29);
	float swell = sin(dot(p, vec2(0.53, 1.25)) - TIME * 1.62 + current * 1.33);
	float cross_wave = sin(dot(p, vec2(0.87, -0.43)) + TIME * 0.93 + current * 0.64);
	float short_wave = sin(dot(p, vec2(2.38, 0.61)) - TIME * 1.27 + cross_wave);
	vec3 water = mix(shallow, middle, smoothstep(0.2, 5.4, depth));
	water = mix(water, deep, smoothstep(3.0, 15.6, depth));
	water *= 1.0 + swell * 0.054 + cross_wave * 0.040 + short_wave * 0.025;

	float breaker = shore - 0.85 - 0.30 * swell - 0.17 * cross_wave;
	float whitecap = (1.0 - smoothstep(0.09, 0.44, abs(breaker)));
	float wash = (1.0 - smoothstep(0.08, 0.28, abs(shore - 2.0 - 0.32 * cross_wave)));
	wash *= smoothstep(-0.35, 0.56, swell) * 0.6;
	float ripples = smoothstep(0.93, 1.0, swell) * smoothstep(0.12, 0.88, cross_wave);
	ripples *= 0.016 + 0.096 * (1.0 - smoothstep(0.9, 7.0, depth));
	ALBEDO = mix(water, foam, clamp(whitecap * 0.83 + wash + ripples, 0.0, 0.96));
	ROUGHNESS = 0.48;
	SPECULAR = 0.31;
	NORMAL_MAP = vec3(
		0.5 + 0.073 * swell + 0.038 * short_wave,
		0.5 + 0.086 * cross_wave + 0.015 * short_wave,
		1.0
	);
	NORMAL_MAP_DEPTH = 0.42;
}
