shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

uniform float speed : hint_range(0.0, 1.0) = 0.0;
uniform float phase = 0.0;

void fragment() {
    // The plane's positive Z edge (UV.y = 1) meets the stern.
    float distance_from_stern = 1.0 - UV.y;
    float lateral = abs(UV.x * 2.0 - 1.0);
    float width = mix(0.20, 0.93, distance_from_stern);
    float line = abs(lateral - width + sin(phase * 2.3 + distance_from_stern * 11.0) * 0.024);
    float feather = 1.0 - smoothstep(0.013, 0.052 + distance_from_stern * 0.019, line);
    float ripples = 0.51 + 0.49 * smoothstep(0.30, 0.86,
                                          cos((distance_from_stern * 4.8 - phase) * 6.283185));
    float wash = (1.0 - smoothstep(width * 0.75, width, lateral))
                 * smoothstep(0.68, 1.0, cos((distance_from_stern * 3.0 - phase) * 6.283185));
    ALBEDO = mix(vec3(0.48, 0.79, 0.77), vec3(0.94, 1.0, 0.92), feather);
    ALPHA = (feather * ripples * 0.64 + wash * 0.11) * speed
            * smoothstep(0.0, 0.12, distance_from_stern)
            * (1.0 - smoothstep(0.45, 1.0, distance_from_stern));
}
