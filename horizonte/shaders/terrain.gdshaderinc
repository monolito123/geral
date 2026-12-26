// The land. Included by terrain.gdshader and by cliff.gdshader (the skin of steep slopes).
#include "atmos.gdshaderinc"
#include "light.gdshaderinc"
#include "relief.gdshaderinc"
global uniform sampler2D w_normal : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform sampler2D w_yards : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_paved : filter_linear, repeat_disable;
global uniform sampler2D w_macro_y : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform sampler2D w_macro_c : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_control : filter_linear_mipmap, repeat_disable;
global uniform float wet;
uniform sampler2DArray g_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray g_nrm : filter_linear_mipmap_anisotropic, repeat_enable;
#include "ground.gdshaderinc"
uniform vec4 g_mean[LAYERS];                      // mean colour, w = tiles per metre
#include "wall.gdshaderinc"
uniform float lod_k = 2.5;                   // split distance in node sizes
uniform float detail_end = 420.0;
uniform bool hq = true;
uniform float canopy_end = 5200.0;
uniform float skin_end = 0.0;                 // how far the fine rock faces reach
varying vec3 wp;
varying vec3 bp;                              // the place before it was pushed out
varying flat float lvl;

#ifdef SKIN
/* A fine mesh over every steep slope near the eye, pushed out by the depth of the scanned cliffs, the beds and the joints; where the slope eases off it sinks into the ground. */
uniform vec2 wall_depth;                     // metres between the deepest and the highest point: grey, red
void vertex() {
	vec2 p = VERTEX.xz, uv = world_uv(p); vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz; vec2 nb = textureLod(w_normal, uv, 0.0).rg * 2.0 - 1.0; vec3 n = normalize(vec3(nb.x, sqrt(max(1.0 - dot(nb, nb), 0.04)), nb.y));
	vec3 q = vec3(p.x, height_at(p, true, distance(cam.xz, p)), p.y); float red = smoothstep(0.12, 0.42, textureLod(w_control, uv, 0.0).b), far = distance(cam, q), w = steepness(n, q.y, far, skin_end), out_ = 0.0; bp = q;
	if (w > 0.0) {
		int li = red > 0.5 ? 16 : 12; float k = g_mean[li].w, dep = red > 0.5 ? wall_depth.y : wall_depth.x, l = float(li), lod = UV.x; vec3 aw = sides(n), a = vec3(0.62), u = q * k; float y = bed_y(q, red); vec3 am = mix(BED_G, BED_R, red);
		if (aw.x > 0.04) a.x = textureLod(g_alb, vec3(u.z, -u.y, l), lod).a; if (aw.z > 0.04) a.z = textureLod(g_alb, vec3(u.x, -u.y, l), lod).a; if (aw.y > 0.04) a.y = textureLod(g_alb, vec3(u.x, u.z, l), lod).a;
		out_ = (dot(aw, a) - 0.60) * dep + (beds(y / 15.0).x - 0.5) * am.x + (beds(y / 4.1 + 31.0).x - 0.5) * am.y - (1.0 - joint(q, aw.x / max(aw.x + aw.z, 1e-3), 0.0, y / 15.0)) * am.z;
	}
	q += n * (mix(-0.9 - 0.004 * far, 0.35 + 0.0012 * far, smoothstep(0.0, 0.22, w)) + w * out_); VERTEX = q; wp = q; NORMAL = n; TANGENT = vec3(1.0, 0.0, 0.0); BINORMAL = vec3(0.0, 0.0, -1.0); lvl = 1.0;
}
#else
void vertex() {
	float s = MODEL_MATRIX[0].x; vec2 p = VERTEX.xz; vec3 cam = CAMERA_POSITION_WORLD; bool fine = s < 7.9;
	vec2 g = round((p - MODEL_MATRIX[3].xz) / s);
	float h0 = height_at(p, fine, distance(cam.xz, p));
	float R = lod_k * 32.0 * s, d = distance(cam, vec3(p.x, h0, p.y));
	float m = clamp((d - R * 0.70) / (R * 0.24), 0.0, 1.0);
	vec2 q = p - fract(g * 0.5) * 2.0 * s;
	float h = h0;
	if (m > 0.0 && any(notEqual(q, p))) { h = mix(h0, height_at(q, s < 3.9, distance(cam.xz, q)), m); p = mix(p, q, m); }
	VERTEX = vec3(p.x, h, p.y); bp = VERTEX;
	if (skin_end > 0.0 && d < skin_end) {         // the ground steps back behind the fine rock faces
		vec2 nb = textureLod(w_normal, world_uv(p), 0.0).rg * 2.0 - 1.0; float ny = sqrt(max(1.0 - dot(nb, nb), 0.04)); VERTEX.y -= 2.4 * smoothstep(0.20, 0.55, steepness(vec3(nb.x, ny, nb.y), h, distance(cam, bp), skin_end)) / max(ny, 0.35);
	}
	wp = VERTEX; NORMAL = vec3(0.0, 1.0, 0.0); TANGENT = vec3(1.0, 0.0, 0.0); BINORMAL = vec3(0.0, 0.0, -1.0); lvl = s;
}
#endif
vec3 to_lin(vec3 c) { return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, step(c, vec3(0.04045))); }
float bspline(sampler2D t, vec2 uv, float n) {
	vec2 p = uv * n - 0.5, f = fract(p), b = floor(p); vec2 f2 = f * f, f3 = f2 * f;
	vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0, w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0, w3 = f3 / 6.0, w2 = 1.0 - w0 - w1 - w3;
	vec2 g0 = w0 + w1, g1 = w2 + w3, h0 = (b - 0.5 + w1 / g0) / n, h1 = (b + 1.5 + w3 / g1) / n;
	return mix(mix(textureLod(t, vec2(h1.x, h1.y), 0.0).r, textureLod(t, vec2(h0.x, h1.y), 0.0).r, g0.x), mix(textureLod(t, vec2(h1.x, h0.y), 0.0).r, textureLod(t, vec2(h0.x, h0.y), 0.0).r, g0.x), g0.y);
}
void layer(int i, float w, vec2 uv, vec2 dx, vec2 dy, vec3 tint, float keep, inout vec3 A, inout vec3 N, inout vec2 M, inout float W, inout float top) {
	if (w < 0.02) return;
	float k = g_mean[i].w; vec3 l = vec3(uv * k, float(i));
	vec4 a = textureGrad(g_alb, l, dx * k, dy * k), n = textureGrad(g_nrm, l, dx * k, dy * k);
	float hh = w + a.a * 0.42 * min(w * 3.0, 1.0), b = max(hh - max(top - 0.16, 0.0), 0.0) * w; top = max(top, hh);
	vec3 c = a.rgb * mix(vec3(1.0), clamp(tint / g_mean[i].rgb, vec3(0.30), vec3(2.6)), keep);
	A += c * b; N += vec3(n.xy * 2.0 - 1.0, 0.0) * b; M += cavity(a.a, i) * b; W += b;
}
// a close-range layer on a pushed-out rock face, seen from three sides
void sided(int i, float w, vec3 s, vec3 gx, vec3 gy, vec3 tint, float keep, inout vec3 A, inout vec3 T, inout vec2 M, inout float W, inout float top) {
	if (w < 0.02) return; vec3 n = vec3(0.0);
	layer(i, w * s.x, vec2(wp.z, -wp.y), vec2(gx.z, -gx.y), vec2(gy.z, -gy.y), tint, keep, A, n, M, W, top); T += vec3(0.0, -n.y, n.x); n = vec3(0.0);
	layer(i, w * s.z, vec2(wp.x, -wp.y), vec2(gx.x, -gx.y), vec2(gy.x, -gy.y), tint, keep, A, n, M, W, top); T += vec3(n.x, -n.y, 0.0); n = vec3(0.0);
	layer(i, w * s.y, wp.xz, gx.xz, gy.xz, tint, keep, A, n, M, W, top); T += vec3(n.x, 0.0, n.y);
}
// three-way projection of a rock scan; only the sides that matter are read, and high points win where two sides meet
void rock(int i, float k, vec3 p, vec3 gx, vec3 gy, vec3 w, out vec4 a, out vec3 g) {
	float l = float(i), s = 1e-4; p *= k; gx *= k; gy *= k; a = vec4(0.0); g = vec3(0.0);
	if (w.x > 0.05) { vec2 x = vec2(gx.z, -gx.y), y = vec2(gy.z, -gy.y); vec3 u = vec3(p.z, -p.y, l); vec4 c = textureGrad(g_alb, u, x, y); vec2 q = textureGrad(g_nrm, u, x, y).xy * 2.0 - 1.0; float b = w.x * w.x * (0.12 + c.a * c.a); a += c * b; g += vec3(0.0, -q.y, q.x) * b; s += b; }
	if (w.z > 0.05) { vec2 x = vec2(gx.x, -gx.y), y = vec2(gy.x, -gy.y); vec3 u = vec3(p.x, -p.y, l); vec4 c = textureGrad(g_alb, u, x, y); vec2 q = textureGrad(g_nrm, u, x, y).xy * 2.0 - 1.0; float b = w.z * w.z * (0.12 + c.a * c.a); a += c * b; g += vec3(q.x, -q.y, 0.0) * b; s += b; }
	if (w.y > 0.05) { vec2 x = gx.xz, y = gy.xz; vec3 u = vec3(p.xz, l); vec4 c = textureGrad(g_alb, u, x, y); vec2 q = textureGrad(g_nrm, u, x, y).xy * 2.0 - 1.0; float b = w.y * w.y * (0.12 + c.a * c.a); a += c * b; g += vec3(q.x, 0.0, q.y) * b; s += b; }
	a /= s; g /= s;
}
void fragment() {
	vec3 cam = CAMERA_POSITION_WORLD; float dist = distance(cam, wp); vec2 uv = world_uv(wp.xz);
	vec3 rel = mat3(INV_VIEW_MATRIX) * VERTEX, px = dFdx(rel), py = dFdy(rel);           // from the eye: the world position itself is too coarse for slopes between pixels
	vec2 dx = px.xz, dy = py.xz;
	vec4 veg = texture(w_veg, uv), ctl = texture(w_control, uv); vec3 mc = texture(w_macro_c, uv).rgb;
	float my = (hq && dist < 1400.0) ? bspline(w_macro_y, uv, 4096.0) : texture(w_macro_y, uv).r;
	float co = mc.r - 0.50196, cg = mc.g - 0.50196;
	vec3 macro = to_lin(clamp(vec3(my + co - cg, my + cg, my - co - cg), 0.0, 1.0));
	float mown = (1.0 - smoothstep(11.0, 21.0, textureLod(w_paved, uv, 0.0).r * 32.0)) * (1.0 - smoothstep(0.12, 0.40, ctl.b)) * (1.0 - smoothstep(0.65, 0.95, ctl.g)) * (1.0 - smoothstep(0.15, 0.45, ctl.r)) * (1.0 - smoothstep(0.2, 0.6, veg.r)); macro = mix(macro, LAWN * clamp(dot(macro, vec3(0.3, 0.6, 0.1)) / 0.085, 0.8, 1.25), mown * 0.85);
	vec2 nb = texture(w_normal, uv).rg * 2.0 - 1.0;
	vec4 d1 = texture(w_detail, wp.xz / 256.0), d2 = texture(w_detail, wp.xz / 1210.0 + 0.37);
	float amp = veg.b * 2.2;
	nb += (d1.xy * 2.0 - 1.0) * amp * 0.42 * (1.0 - smoothstep(2500.0, 6000.0, dist)) + (d2.xy * 2.0 - 1.0) * (0.05 + amp * 0.12);
	vec3 n = vec3(nb.x, sqrt(max(1.0 - dot(nb, nb), 0.04)), nb.y); n = normalize(n); vec3 n0 = n;
	float slope = 1.0 - n.y, var = d1.b * 0.6 + d2.b * 0.4, var2 = d2.b;
	float mid = 1.0 - smoothstep(detail_end * 2.0, detail_end * 9.0, dist);
	// rock faces: the 48 m scans at two sizes that grow with the distance, beds and joints
	float sl = slope + (var - 0.5) * 0.07, red0 = smoothstep(0.12, 0.42, ctl.b), rk = smoothstep(0.23, 0.30, sl + red0 * 0.03) * (1.0 - smoothstep(0.62, 0.92, ctl.b)) * (hq ? 1.0 - smoothstep(detail_end * 16.0, detail_end * 28.0, dist) : mid), rh = 0.6, cav = 1.0; vec3 rc = vec3(1.0), rn = vec3(0.0), aw = sides(n), av = aw, cp = bp;
#ifdef SKIN
	vec3 gn = normalize(cross(py, px)); if (dot(gn, cam - wp) < 0.0) gn = -gn; av = sides(normalize(mix(n, gn, 0.65))); if (dot(gn, n) < 0.60) { cp = wp; aw = av; }      // close up, the pushed-out faces count
#endif
	if (rk > 0.02) {
		int li = red0 > 0.5 ? 16 : 12; vec3 gx = px, gy = py, m = g_mean[li].rgb, q; vec4 a; float o = hq ? max(log2(max(dist, 1.0) / 130.0) / 2.25, 0.0) : 0.0, i0 = floor(o), fr = o - i0, k = g_mean[li].w * pow(0.21, i0), w0 = min(1.7 * (1.0 - fr), 1.0), w1 = min(1.7 * fr, 1.0);
		rock(li, k, cp, gx, gy, aw, a, q); rc = mix(vec3(1.0), a.rgb / m, w0); rn = q * 1.3 * w0; rh = mix(0.6, a.a, w0); cav = mix(1.0, cavity(a.a, li).x, w0);
		if (w1 > 0.01) { rock(li, k * 0.21, cp + 17.0, gx, gy, aw, a, q); rc *= mix(vec3(1.0), a.rgb / m, w1); rn += q * 1.3 * w1; rh = mix(rh, a.a, w1 * 0.6); cav *= mix(1.0, cavity(a.a, li).x, w1); }
		if (hq && dist < 140.0) { float c = 1.0 - smoothstep(45.0, 140.0, dist); rock(li, k * 4.7, wp + 5.0, px, py, av, a, q); rc *= mix(vec3(1.0), a.rgb / m, c * 0.8); rn += q * 1.1 * c; cav *= mix(1.0, cavity(a.a, li).x, c); rh = mix(rh, a.a, c * 0.35); }
		float y = bed_y(bp, red0), thin = 1.0 - smoothstep(300.0, 1500.0, dist), thick = 1.0 - smoothstep(1800.0, 6000.0, dist); vec3 b1 = beds(y / 15.0), b2 = beds(y / 4.1 + 31.0), am = mix(BED_G, BED_R, red0); float up = b1.y * am.x / 15.0 * thick + b2.y * am.y / 4.1 * thin;
		macro = mix(macro, vec3(0.330, 0.168, 0.090) * (dot(macro, vec3(0.3, 0.6, 0.1)) / 0.2088), rk * red0 * 0.45); rn -= up * (vec3(0.0, 1.0, 0.0) - n * n.y); cav *= 1.0 - clamp(up, 0.0, 1.2) * 0.4; rc = clamp(mix(vec3(dot(rc, vec3(0.3, 0.6, 0.1))), rc, mix(0.4, 0.75, red0)), vec3(0.30), vec3(2.4)) * (1.0 + ((b1.z - 0.5) * 0.42 * thick + (b2.z - 0.5) * 0.30 * thin) * mix(vec3(0.45), vec3(0.85, 1.0, 1.1), red0));
		if (hq && thin > 0.0) { vec3 t = normalize(vec3(n.z, 0.0, -n.x) + 1e-4); float s = aw.x / max(aw.x + aw.z, 1e-3), ld = max(log2(dist / 250.0), 0.0), jw = thin * mix(1.0, 0.45, smoothstep(60.0, 400.0, dist)), j0 = joint(bp, s, ld, y / 15.0); rn -= t * (joint(bp + t * 0.7, s, ld, y / 15.0) - j0) * am.z / 0.7 * 0.6 * jw; cav *= mix(1.0, mix(0.55, 1.0, j0), jw); }
	}
	// the satellite map blurs snow into rock: pull them apart again, let it lie in the hollows and on the ledges, and higher up
	float zone = textureLod(w_control, uv, 3.0).r; ctl.r = max(ctl.r, white(macro) * 0.72 * smoothstep(0.004, 0.03, zone));
	float sr = snow_at(wp.xz, wp.y, slope, ctl.r, ctl.b), sn = 0.0;
	if (sr > 0.02) {
		float brk = (var - 0.5) * 0.9 + (texture(cloud_shadow, wp.xz / 190.0).g - 0.5) * 0.7 + (0.16 - slope) * 0.8, e = mix(0.10, 0.035, max(rk, mid)); if (rk > 0.02) brk += rk * ((0.60 - rh) * 1.1 + clamp(normalize(n + rn).y - n.y, -0.35, 0.35) * 1.5);
		if (rk < 0.98) {                          // a ragged edge, at every distance
			float o = max(log2(max(dist, 1.0) / 40.0) / 2.3, 0.0), i0 = floor(o), fr = o - i0, k0 = pow(0.2, i0), h0 = texture(g_alb, vec3(wp.xz * k0 / 2.6, 3.0)).a - 0.5, h1 = texture(g_alb, vec3(wp.zx * k0 / 13.0, 8.0)).a - 0.5, h2 = texture(g_alb, vec3(wp.xz * k0 / 65.0, 3.0)).a - 0.5;
			brk -= (1.0 - rk) * (mix(h0 * 0.22, h1 * 0.22, fr) + mix(h1 * 0.55, h2 * 0.55, fr) - (textureLod(w_detail, wp.xz / 90.0, 0.0).b - 0.5) * 0.45);
		}
		sn = smoothstep(0.50 - e, 0.50 + e, sr + brk * smoothstep(0.0, 0.30, sr) * smoothstep(1.02, 0.62, sr));
		float thaw = clamp((ctl.r - sn) * 1.7, 0.0, 1.0); macro = mix(macro, vec3(0.205, 0.192, 0.170) * mix(0.75, 1.25, var), max(thaw, smoothstep(0.02, 0.10, zone) * (1.0 - sn) * smoothstep(0.16, 0.34, dot(macro, vec3(0.3, 0.6, 0.1)))));      // wet stone where the picture has a blur of white
		macro = mix(macro, vec3(0.80, 0.83, 0.87) * mix(0.90, 1.0, var), sn * 0.92); ctl.r = sn;
	}
	// what the ground is made of
	float sand = smoothstep(0.62, 0.92, ctl.b), red = smoothstep(0.12, 0.42, ctl.b) * (1.0 - sand), tmp = 1.0 - sand - red;
	float steep = smoothstep(0.17, 0.30, slope + (var - 0.5) * 0.10), sheer = smoothstep(0.30, 0.46, slope + (var2 - 0.5) * 0.12);
	float bare = clamp(ctl.g * 1.15 + (var - 0.5) * 0.35 * ctl.g, 0.0, 1.0), fo = clamp(veg.r * 1.5, 0.0, 1.0);
	float snow = sn;
	float nr = 1.0 - snow; steep *= 1.0 - fo * 0.45 * (1.0 - sheer);
	float near = 1.0 - smoothstep(detail_end * 0.25, detail_end, dist);
	vec3 alb = macro, dn = vec3(0.0); float ao = 1.0, rough = mix(0.92, 0.6, snow);
	vec3 T1 = vec3(0.0); float relief = 0.0;
	if (near > 0.0) {
		vec3 A = vec3(0.0), N = vec3(0.0); vec2 M = vec2(0.0); float W = 1e-4, top = 0.0;
		vec2 u = wp.xz;
		float gr = tmp * (1.0 - bare) * (1.0 - fo) * nr * (1.0 - steep);
		layer(0, gr, u, dx, dy, macro, 0.72, A, N, M, W, top);
		layer(1, tmp * fo * (1.0 - steep) * nr, u, dx, dy, macro * 1.25, 0.35, A, N, M, W, top);
		layer(3, tmp * bare * (1.0 - fo) * (1.0 - steep) * nr, u, dx, dy, macro, 0.70, A, N, M, W, top);
#ifdef SKIN
		sided(8, tmp * steep * (1.0 - sheer) * nr, av, px, py, macro, 0.60, A, T1, M, W, top);
#else
		layer(8, tmp * steep * (1.0 - sheer) * nr, u, dx, dy, macro, 0.60, A, N, M, W, top);
#endif
		layer(4, snow, u, dx, dy, macro, 0.30, A, N, M, W, top);
		layer(5, sand * nr, u, dx, dy, macro, 0.75, A, N, M, W, top);
		layer(6, red * (1.0 - steep) * nr, u, dx, dy, macro, 0.72, A, N, M, W, top);
		float wall = tmp * sheer * nr, rw = red * steep * nr;
		sided(2, wall, av, px, py, macro, 0.62, A, T1, M, W, top); sided(7, rw, av, px, py, macro, 0.72, A, T1, M, W, top);
		A /= W; M /= W; vec3 fl = vec3(N.x, 0.0, N.y) / W + T1 / W;
		dn = fl * (1.0 - 0.85 * snow * smoothstep(12.0, 90.0, dist)); ao = mix(M.x, 1.0, 0.85 * snow); rough = mix(rough, M.y, near); alb = mix(alb, A, near);
	}
	float wr = rk * nr, kf = fo * tmp * nr;
	if (mid > 0.0 && wr < 0.98) {                // aerial scans at their true size fill the gap between the close-ups and the 8 m map
		float cs = sl - 0.13 + bare * 0.08; if (abs(cs) < 0.05) cs += (textureLod(g_alb, vec3(wp.zx / 13.0, 8.0), max(log2(dist * 0.03), 0.0)).a - 0.5) * 0.09;
		int li = snow > 0.5 ? 15 : (sand > 0.5 ? 14 : (tmp > 0.5 ? (cs > 0.0 ? 11 : 10) : 13)); float k = g_mean[li].w, wf = mid * (1.0 - wr);
		vec4 a = textureGrad(g_alb, vec3(wp.xz * k, float(li)), dx * k, dy * k), m = textureGrad(g_nrm, vec3(wp.xz * k, float(li)), dx * k, dy * k);
		if (hq && dist > 170.0) {               // and once more, larger, for what is far away
			float f2 = smoothstep(170.0, 900.0, dist), k2 = k * 0.21; vec2 s2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * wp.xz;
			a = mix(a, textureGrad(g_alb, vec3(s2 * k2, float(li)), dx * k2, dy * k2), f2); vec2 q2 = (textureGrad(g_nrm, vec3(s2 * k2, float(li)), dx * k2, dy * k2).xy * 2.0 - 1.0) * mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)); m.xy = mix(m.xy, q2 * 0.5 + 0.5, f2);
		}
		vec3 f = a.rgb / g_mean[li].rgb; f = clamp(mix(vec3(dot(f, vec3(0.3, 0.6, 0.1))), f, 0.35), vec3(0.35), vec3(2.4)); float ks = li == 15 ? 0.10 : (li == 14 ? 0.5 : 0.85); ks *= mix(1.0, 0.6, near) * (1.0 - 0.75 * kf); alb *= mix(vec3(1.0), f, wf * ks);
		vec2 q = m.xy * 2.0 - 1.0; dn += vec3(q.x, 0.0, q.y) * wf * (li == 15 ? 0.7 : 1.0) * (1.0 - 0.7 * kf); ao *= mix(1.0, cavity(a.a, li).x, wf * 0.7 * nr);
	}
	if (wr > 0.02) { alb *= mix(vec3(1.0), rc, wr * mix(1.0, 0.85, near) * (1.0 - 0.6 * kf)); dn += rn * wr * (1.0 - 0.6 * kf); ao *= mix(1.0, cav, wr * 0.85); }
	if (snow > 0.02 && hq) {                      // drifts and ripples left by the wind
		vec2 r = vec2(wp.x * 0.83 + wp.z * 0.56, wp.z * 0.83 - wp.x * 0.56); vec3 s1 = texture(w_detail, r / vec2(150.0, 58.0)).rgb, s2 = texture(w_detail, r / vec2(34.0, 11.0) + 0.21).rgb; float f1 = 1.0 - smoothstep(400.0, 1500.0, dist), f3 = 1.0 - smoothstep(40.0, 160.0, dist);
		vec2 g = (s1.xy * 2.0 - 1.0) * vec2(0.45, 1.0) * 0.30 * f1 + (s2.xy * 2.0 - 1.0) * vec2(0.35, 1.0) * 0.20 * f3; dn += vec3(g.x * 0.83 - g.y * 0.56, 0.0, g.x * 0.56 + g.y * 0.83) * snow; alb *= mix(vec3(1.0), mix(vec3(0.86, 0.90, 0.95), vec3(1.05), s1.b * 0.6 + s2.b * 0.4), snow * f1 * 0.7);
	}
	// canopy seen from afar
	float far_f = fo * tmp * nr * (1.0 - near) ; vec2 cn = texture(g_nrm, vec3(wp.xz / 58.0, 1.0)).xy * 2.0 - 1.0; dn += vec3(cn.x, 0.0, cn.y) * far_f * 0.9 * mid;
	alb *= 1.0 - fo * tmp * nr * 0.52 * smoothstep(140.0, 420.0, dist) * (1.0 - smoothstep(canopy_end * 0.8, canopy_end * 1.15, dist));      // ground in the shade of far trees
	n = normalize(n + dn);
	if (abs(wp.x + 2222.0) < 236.0 && abs(wp.z - 10752.0) < 384.0 && wp.y > 8.60) {               // gravel walks of the park
		float yd = (texture(w_yards, (wp.xz - vec2(-3760.0, 9720.0)) / vec2(3584.0, 2816.0)).r - 0.50196) * 12.05 + (d1.b - 0.5) * 0.5, k = smoothstep(-0.12, 0.16 + length(dx) * 0.5, yd);
		if (k > 0.0) { vec3 g = texture(g_alb, vec3(wp.xz * g_mean[9].w, 9.0)).rgb / g_mean[9].rgb * vec3(0.30, 0.25, 0.185) * (0.75 + 0.5 * texture(w_detail, wp.xz / 9.0).r); alb = mix(alb, g, k); rough = mix(rough, 0.92, k); }
	}
	// shore: soaked sand and a little gloss
	float soak = smoothstep(1.7, 0.25, wp.y + (var - 0.5) * 1.1) * step(-2.0, wp.y); float w1 = wet * (1.0 - steep * 0.5) * (1.0 - snow), w2 = max(soak, w1);
	alb *= mix(1.0, 0.52, w2); rough = mix(mix(rough, 0.55, w1), 0.28, soak * 0.85);
	if (wp.y < -0.2) alb *= exp(-max(-wp.y, 0.0) * vec3(0.30, 0.075, 0.055));
	float vis = terrain_sun(uv); sunv = vis * clouds_sun(wp) * smoothstep(-0.10, 0.10, dot(n0, sun_dir));            // no sun on ledges of a wall that faces away
	vec3 tint; vec4 ap = aerial(cam, wp, tint);
	ALBEDO = alb * tint; ROUGHNESS = rough; SPECULAR = mix(0.30, 0.5, max(soak, snow)); f0_v = 0.16 * SPECULAR * SPECULAR; METALLIC = 0.0;
	AO = mix(mix(1.0, mc.b, 0.8) * ao * (1.0 - 0.22 * fo * near), 1.0, (1.0 - n0.y) * 0.45); AO_LIGHT_AFFECT = 0.18;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	FOG = ap; trans_k = 0.0;
	if (hq && snow > 0.5 && dist < 16.0) {       // crystals that flash as one walks past
		uvec3 c = uvec3(ivec3(floor(wp * 110.0)) + 4000000); c = c * 1664525u + 1013904223u; c.x += c.y * c.z; c.y += c.z * c.x; c.z += c.x * c.y; float r = float(c.x >> 8u) / 16777216.0;
		EMISSION = sun_rad * smoothstep(0.990, 1.0, fract(r * 5.0 + dot(normalize(cam - wp), vec3(9.7, 6.1, 12.3)))) * step(0.82, float(c.y >> 8u) / 16777216.0) * sunv * 1.6 * (1.0 - dist / 16.0);
	}
}
