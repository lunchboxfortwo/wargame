shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_test_disabled, depth_draw_never;

uniform vec4 tint : source_color;
uniform bool blocked = false;

void fragment() {
	vec2 p = abs(UV - vec2(0.5));
	float border = smoothstep(0.38, 0.42, max(p.x, p.y));
	float cross = blocked ? (1.0 - smoothstep(0.024, 0.065, abs(p.x - p.y)))
		* (1.0 - smoothstep(0.21, 0.25, max(p.x, p.y))) : 0.0;
	ALBEDO = tint.rgb;
	ALPHA = mix(blocked ? 0.52 : 0.36, 0.96, max(border, cross));
}
