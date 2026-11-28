shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.56, 0.88, 1.0, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.0;

void fragment() {
    vec2 p = (UV - vec2(0.50, 0.43)) * vec2(2.1, 2.0);
    float angle = atan(p.x, p.y);
    float sweep = mix(-1.22, 1.48, min(progress * 2.1, 1.0));
    float along = sweep - angle;
    float tip = smoothstep(-0.045, 0.09, along) * (1.0 - smoothstep(0.79, 1.91, along));
    float band = abs(length(p) - mix(0.61, 0.74, progress));
    float width = mix(0.045, 0.13, tip);
    float arc = (1.0 - smoothstep(width * 0.23, width, band)) * tip;
    ALBEDO = mix(tint.rgb, vec3(1.0, 0.96, 0.80), 1.0 - smoothstep(0.0, 0.050, band));
    ALPHA = arc * (1.0 - smoothstep(0.32, 1.0, progress)) * tint.a;
}
