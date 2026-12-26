shader_type spatial;
render_mode skip_vertex_transform, unshaded, cull_back, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;
//SSR
#include "city.gdshaderinc"
#include "wet.gdshaderinc"
// Water on the streets and pavements of the city; the same mesh and the same puddles as in city_ground.gdshader
varying vec3 wp; varying flat vec4 cell; varying flat vec4 hw; varying flat vec4 kd;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; cell = CUSTOM0; hw = CUSTOM1; kd = CUSTOM2; vec3 v = CAMERA_POSITION_WORLD - wp; float d = length(v); vec3 q = wp + v / d * min(d * 0.0012, 1.2); NORMAL = mat3(VIEW_MATRIX) * NORMAL; VERTEX = (VIEW_MATRIX * vec4(q, 1.0)).xyz; POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0); POSITION.z += POSITION.w * 5e-7; }
float rbox(vec2 p, vec4 r, float k) { vec2 c = vec2(r.x + r.y, r.z + r.w) * 0.5, h = vec2(r.y - r.x, r.w - r.z) * 0.5 - k; vec2 q = abs(p - c) - h; return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - k; }
void fragment() {
	vec3 rel = mat3(INV_VIEW_MATRIX) * VERTEX; float dist = length(rel); if (kd.z > 1.5 || dist > 420.0) discard;
	vec2 p = wp.xz, fw = max(fwidth(p), vec2(1e-3)); int kind = int(kd.x + 0.5), sp = int(kd.y + 0.5); vec4 in_c = vec4(cell.x + hw.x, cell.y - hw.y, cell.z + hw.z, cell.w - hw.w); float sd = -rbox(p, in_c, kd.w), k = 1.0;
	if (kd.z > 0.5) { vec4 g = vec4(p.x - in_c.x, in_c.y - p.x, p.y - in_c.z, in_c.w - p.y); float mn = min(min(g.x, g.y), min(g.z, g.w)), wd = mn == g.x ? hw.x : (mn == g.y ? hw.y : (mn == g.z ? hw.z : hw.w)), sw = wd > 8.0 ? 5.0 : (wd > 4.0 ? 3.4 : 2.3); if (!(sd < sw || kind == 2 || (sp > 0 && kind != 4) || kind == 3)) k = 0.0; }
	if (k == 0.0) discard;
	vec4 d1 = texture(w_detail, p / 37.0), d2 = texture(w_detail, p / 5.3 + 0.37); float near = 1.0 - smoothstep(35.0, 110.0, dist); vec3 t = mat_n(p / 4.0, 16.0); float open = city_open(wp + vec3(0.0, 0.5, 0.0));
	float pud = wet * puddle(d1.r, d2.g * near, sd, kd.z); vec4 c = soak(true, wp, rel, vec3(0.0, 1.0, 0.0), vec2(t.x, -t.y) * near, wet, pud, max(fw.x, fw.y), open, FRAGCOORD.xy, VERTEX, PROJECTION_MATRIX, VIEW_MATRIX, vec2(INV_PROJECTION_MATRIX[2][3], INV_PROJECTION_MATRIX[3][3]), VIEWPORT_SIZE.y);
	ALBEDO = c.rgb; ALPHA = c.a * (1.0 - smoothstep(260.0, 420.0, dist));
}
