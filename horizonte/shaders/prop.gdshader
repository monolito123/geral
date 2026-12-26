shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// The propeller while it turns too fast for the eye. UV: disc -1..1.
uniform float show = 0.0;
uniform float turn = 0.0;
global uniform vec3 sun_rad; global uniform vec3 sun_dir;
void fragment() {
	vec2 p = UV * 2.0 - 1.0; float r = length(p), a = atan(p.y, p.x), s = 0.5 + 0.5 * cos(3.0 * (a + turn)), prof = smoothstep(0.17, 0.30, r) * (1.0 - smoothstep(0.94, 1.0, r)) * mix(1.0, 0.45, r), tip = smoothstep(0.90, 0.92, r) * (1.0 - smoothstep(0.965, 0.98, r)); float k = prof * (0.13 + 0.17 * s * s * s);
	ALBEDO = mix(vec3(0.02), vec3(0.75, 0.55, 0.04), tip) * (sun_rad * max(sun_dir.y, 0.08) * 0.8 + 0.02) + 0.0; ALPHA = clamp((k + tip * 0.12) * show, 0.0, 1.0);
}
