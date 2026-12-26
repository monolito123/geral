shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Afterburner: two crossed strips along the exhaust with shock diamonds. UV.x across, UV.y from the nozzle to the tip.
uniform float power = 0.0;
global uniform sampler2D w_detail : filter_linear_mipmap, repeat_enable;
global uniform float night;
void fragment() {
	float y = UV.y, x = abs(UV.x * 2.0 - 1.0), n = texture(w_detail, vec2(UV.x * 0.7, y * 1.1 - TIME * 5.0)).r, w = mix(0.95, 0.30, y) * (0.85 + 0.25 * n), core = smoothstep(w, w * 0.25, x), len = 1.0 - smoothstep(0.35 * power, power, y + (n - 0.5) * 0.12);
	float d = pow(0.5 + 0.5 * cos(y * 44.0), 4.0) * smoothstep(0.55, 0.1, x) * (1.0 - smoothstep(0.1, 0.75, y)); vec3 c = mix(vec3(1.0, 0.42, 0.13), vec3(0.45, 0.42, 1.0), smoothstep(0.35, 0.0, y)) * core * core + vec3(1.0, 0.78, 0.55) * d * 1.5;
	ALBEDO = c * len * smoothstep(0.02, 0.4, power) * mix(1.4, 0.05, night);
}
