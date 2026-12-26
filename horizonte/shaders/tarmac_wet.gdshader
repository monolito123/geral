shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;
//SSR
#include "city.gdshaderinc"
#include "wet.gdshaderinc"
// Water on runways, aprons and quays; the same mesh and the same puddles as in tarmac.gdshader
global uniform sampler2D w_control : filter_linear_mipmap, repeat_disable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; vec3 v = CAMERA_POSITION_WORLD - wp; float d = length(v); vec3 p = wp + v / d * (min(max(d - 20.0, 0.0) * 0.003, 6.0) + d * 0.0011 + 0.002); VERTEX = (inverse(MODEL_MATRIX) * vec4(p, 1.0)).xyz; }
void fragment() {
	vec3 rel = mat3(INV_VIEW_MATRIX) * VERTEX; float dist = length(rel); if (dist > 700.0) discard; vec2 p = wp.xz, fw = max(fwidth(p), vec2(1e-3)); vec4 d1 = texture(w_detail, p / 53.0), d2 = texture(w_detail, p / 6.1), ctl = texture(w_control, world_uv(p));
	float film = wet * (1.0 - smoothstep(0.4, 0.8, ctl.r) * smoothstep(0.42, 0.7, d1.g + 0.25)), pud = film * smoothstep(0.52, 0.60, d1.r + 0.1 * d2.g); if (film < 0.02) discard; vec3 t = mat_n(p / 4.0, 16.0); float near = 1.0 - smoothstep(30.0, 90.0, dist);
	vec4 c = soak(false, wp, rel, vec3(0.0, 1.0, 0.0), vec2(t.x, -t.y) * near, film, pud, max(fw.x, fw.y), 1.0, FRAGCOORD.xy, VERTEX, PROJECTION_MATRIX, VIEW_MATRIX, vec2(INV_PROJECTION_MATRIX[2][3], INV_PROJECTION_MATRIX[3][3]), VIEWPORT_SIZE.y);
	ALBEDO = c.rgb; ALPHA = c.a * (1.0 - smoothstep(450.0, 700.0, dist));
}
