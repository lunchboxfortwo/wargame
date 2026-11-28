shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

uniform bool flame = false;

void vertex() {
    // Keep the per-particle scale while facing the active camera.
    vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz),
                      length(MODEL_MATRIX[2].xyz));
    MODELVIEW_MATRIX = mat4(vec4(scale.x, 0.0, 0.0, 0.0), vec4(0.0, scale.y, 0.0, 0.0),
                           vec4(0.0, 0.0, scale.z, 0.0), VIEW_MATRIX * MODEL_MATRIX[3]);
}

void fragment() {
    vec2 p = UV * 2.0 - 1.0;
    float edge = length(p);
    vec3 tone = COLOR.rgb;
    if (flame) {
        p.x *= mix(1.55, 0.86, UV.y);
        edge = length(p + vec2(0.0, 0.10));
        tone = mix(tone, vec3(1.0, 0.82, 0.38), (1.0 - smoothstep(0.04, 0.62, edge)) * 0.75);
    } else {
        edge += sin(p.x * 10.0 + p.y * 6.0) * sin(p.y * 12.0 - p.x * 3.0) * 0.08;
    }
    ALBEDO = tone;
    ALPHA = COLOR.a * (1.0 - smoothstep(0.20, 0.99, edge));
}
