// A glowing round point drawn as a camera-facing quad. Every instance orbits the
// origin: INSTANCE_CUSTOM = (radius, start angle, angular speed, height).
// All motion happens here, so thousands of beads cost almost nothing on the CPU.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform;

uniform float u_time = 0.0;
uniform float u_size = 0.5;
uniform float u_bright = 1.0;
varying vec4 vcol;

void vertex() {
    float a = INSTANCE_CUSTOM.y + u_time * INSTANCE_CUSTOM.z;
    vec3 c = vec3(cos(a) * INSTANCE_CUSTOM.x, INSTANCE_CUSTOM.w, sin(a) * INSTANCE_CUSTOM.x);
    vec4 v = VIEW_MATRIX * MODEL_MATRIX * vec4(c, 1.0);
    v.xy += VERTEX.xy * u_size;
    POSITION = PROJECTION_MATRIX * v;
    vcol = COLOR;
}

void fragment() {
    float g = clamp(1.0 - length(UV - vec2(0.5)) * 2.0, 0.0, 1.0);
    ALBEDO = vcol.rgb * u_bright;
    ALPHA = g * g * vcol.a;
}
