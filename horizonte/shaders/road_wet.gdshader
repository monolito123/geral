shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;
//SSR
#include "city.gdshaderinc"
#include "wet.gdshaderinc"
// Water on country roads; the same ribbon and the same puddles as in road.gdshader
global uniform sampler2D w_control : filter_linear_mipmap, repeat_disable;
varying vec3 wp; varying vec3 wn; varying float br;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = NORMAL; vec3 v = CAMERA_POSITION_WORLD - wp; float d = length(v), k = floor(UV2.y * 0.5 + 0.01); br = UV2.y - 2.0 * k; wp += v / d * (min(d * (0.004 + 0.002 * k), 5.0) + d * 0.0011 + 0.002); VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}
void fragment() {
	vec3 rel = mat3(INV_VIEW_MATRIX) * VERTEX; float dist = length(rel), s = abs(UV.x); if (dist > 420.0) discard; vec2 p = wp.xz, fw = max(fwidth(p), vec2(1e-3)); vec4 d1 = texture(w_detail, p / 37.0), d2 = texture(w_detail, p / 5.3 + 0.37), ctl = texture(w_control, world_uv(p)); float jn = smoothstep(5.0, 13.0, UV2.x + (d2.r - 0.5) * 3.0);
	float track = jn * (exp(-pow((s - 1.25) / 0.36, 2.0)) + exp(-pow((s - 2.85) / 0.36, 2.0))), edge = s + (d2.b - 0.5) * 0.55, off = smoothstep(4.02, 4.22, edge) * (1.0 - br) * smoothstep(5.5, 10.0, UV2.x + (d2.r - 0.5) * 3.0), sn = smoothstep(0.35, 0.8, ctl.r) * smoothstep(0.35, 0.65, d1.g + 0.55 * smoothstep(0.5, 0.0, track) + off * 0.5);
	float film = wet * (1.0 - sn) * (1.0 - 0.85 * off), pud = wet * smoothstep(0.52, 0.60, d1.r + 0.22 * track * d2.g + 0.05 * d2.r) * (1.0 - off) * (1.0 - sn); if (film < 0.02) discard; vec3 t = mat_n(p / 4.0, 16.0); float near = 1.0 - smoothstep(30.0, 90.0, dist);
	vec4 c = soak(false, wp, rel, normalize(wn), vec2(t.x, -t.y) * near, film, pud, max(fw.x, fw.y), 1.0, FRAGCOORD.xy, VERTEX, PROJECTION_MATRIX, VIEW_MATRIX, vec2(INV_PROJECTION_MATRIX[2][3], INV_PROJECTION_MATRIX[3][3]), VIEWPORT_SIZE.y);
	ALBEDO = c.rgb; ALPHA = c.a * (1.0 - smoothstep(260.0, 420.0, dist));
}
