shader_type spatial;
render_mode world_vertex_coords, cull_back, diffuse_lambert, specular_schlick_ggx;
#include "atmos.gdshaderinc"
#include "light.gdshaderinc"
#include "relief.gdshaderinc"
global uniform sampler2D w_normal : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform sampler2D w_yards : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_macro_y : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform sampler2D w_macro_c : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_control : filter_linear_mipmap, repeat_disable;
global uniform float wet;
uniform sampler2DArray g_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray g_nrm : filter_linear_mipmap_anisotropic, repeat_enable;
#include "ground.gdshaderinc"
uniform vec4 g_mean[LAYERS];                      // mean colour, w = tiles per metre
uniform float lod_k = 2.5;                   // split distance in node sizes
uniform float detail_end = 420.0;
uniform bool hq = true;
uniform float canopy_end = 5200.0;
varying vec3 wp;
varying flat float lvl;

void vertex() {
	float s = MODEL_MATRIX[0].x; vec2 p = VERTEX.xz; vec3 cam = CAMERA_POSITION_WORLD; bool fine = s < 7.9;
	vec2 g = round((p - MODEL_MATRIX[3].xz) / s);
	float h0 = height_at(p, fine, distance(cam.xz, p));
	float R = lod_k * 32.0 * s, d = distance(cam, vec3(p.x, h0, p.y));
	float m = clamp((d - R * 0.70) / (R * 0.24), 0.0, 1.0);
	vec2 q = p - fract(g * 0.5) * 2.0 * s;
	float h = h0;
	if (m > 0.0 && any(notEqual(q, p))) { h = mix(h0, height_at(q, s < 3.9, distance(cam.xz, q)), m); p = mix(p, q, m); }
	VERTEX = vec3(p.x, h, p.y); wp = VERTEX; NORMAL = vec3(0.0, 1.0, 0.0); TANGENT = vec3(1.0, 0.0, 0.0); BINORMAL = vec3(0.0, 0.0, -1.0); lvl = s;
}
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
void fragment() {
	vec3 cam = CAMERA_POSITION_WORLD; float dist = distance(cam, wp); vec2 uv = world_uv(wp.xz);
	vec2 dx = dFdx(wp.xz), dy = dFdy(wp.xz);
	vec4 veg = texture(w_veg, uv), ctl = texture(w_control, uv); vec3 mc = texture(w_macro_c, uv).rgb;
	float my = (hq && dist < 1400.0) ? bspline(w_macro_y, uv, 4096.0) : texture(w_macro_y, uv).r;
	float co = mc.r - 0.50196, cg = mc.g - 0.50196;
	vec3 macro = to_lin(clamp(vec3(my + co - cg, my + cg, my - co - cg), 0.0, 1.0));
	vec2 nb = texture(w_normal, uv).rg * 2.0 - 1.0;
	vec4 d1 = texture(w_detail, wp.xz / 256.0), d2 = texture(w_detail, wp.xz / 1210.0 + 0.37);
	float amp = veg.b * 2.2;
	nb += (d1.xy * 2.0 - 1.0) * amp * 0.42 * (1.0 - smoothstep(2500.0, 6000.0, dist)) + (d2.xy * 2.0 - 1.0) * (0.05 + amp * 0.12);
	vec3 n = vec3(nb.x, sqrt(max(1.0 - dot(nb, nb), 0.04)), nb.y); n = normalize(n); vec3 n0 = n;
	float slope = 1.0 - n.y, var = d1.b * 0.6 + d2.b * 0.4, var2 = d2.b;
	// the satellite map blurs snow into rock: pull them apart again, and let snow lie higher up
	float sr = clamp(ctl.r + smoothstep(780.0, 1500.0, wp.y + (d2.b - 0.5) * 420.0) * (0.75 - smoothstep(0.10, 0.34, slope) * 0.9) * (1.0 - ctl.b), 0.0, 1.0), sn = 0.0;
	if (sr > 0.02) {
		float brk = (var - 0.5) * 0.9 + (texture(cloud_shadow, wp.xz / 190.0).g - 0.5) * 0.7 + (0.16 - slope) * 0.8; sn = smoothstep(0.40, 0.60, sr + brk * smoothstep(0.0, 0.30, sr) * smoothstep(1.02, 0.62, sr));
		macro = clamp(macro + (sn - ctl.r) * vec3(0.66, 0.70, 0.76), vec3(0.030, 0.028, 0.026), vec3(0.90)); macro = mix(macro, vec3(0.80, 0.83, 0.87) * mix(0.90, 1.0, var), sn * 0.65); ctl.r = sn;
	}
	// what the ground is made of
	float sand = smoothstep(0.62, 0.92, ctl.b), red = smoothstep(0.12, 0.42, ctl.b) * (1.0 - sand), tmp = 1.0 - sand - red;
	float steep = smoothstep(0.17, 0.30, slope + (var - 0.5) * 0.10), sheer = smoothstep(0.30, 0.46, slope + (var2 - 0.5) * 0.12);
	float bare = clamp(ctl.g * 1.15 + (var - 0.5) * 0.35 * ctl.g, 0.0, 1.0), fo = clamp(veg.r * 1.5, 0.0, 1.0);
	float snow = sn;
	float nr = 1.0 - snow; steep *= 1.0 - fo * 0.45 * (1.0 - sheer);
	float near = 1.0 - smoothstep(detail_end * 0.25, detail_end, dist);
	float mid = 1.0 - smoothstep(detail_end * 2.0, detail_end * 9.0, dist);
	vec3 alb = macro, dn = vec3(0.0); float ao = 1.0, rough = mix(0.92, 0.6, snow);
	vec3 T1 = vec3(0.0); float relief = 0.0;
	if (near > 0.0) {
		vec3 A = vec3(0.0), N = vec3(0.0); vec2 M = vec2(0.0); float W = 1e-4, top = 0.0;
		// side projection for walls, chosen per pixel and dithered at the change-over
		bool sx = abs(n.x) > abs(n.z); vec2 su = sx ? wp.zy : wp.xy; vec2 sdx = dFdx(su), sdy = dFdy(su); su.y = -su.y; sdx.y = -sdx.y; sdy.y = -sdy.y;
		vec2 u = wp.xz, u2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * wp.xz * 0.31 + 7.3;
		float gr = tmp * (1.0 - bare) * (1.0 - fo) * nr * (1.0 - steep);
		layer(0, gr, u, dx, dy, macro, 0.72, A, N, M, W, top);
		layer(1, tmp * fo * (1.0 - steep) * nr, u, dx, dy, macro * 1.25, 0.35, A, N, M, W, top);
		layer(3, tmp * bare * (1.0 - fo) * (1.0 - steep) * nr, u, dx, dy, macro, 0.70, A, N, M, W, top);
		layer(8, tmp * steep * (1.0 - sheer) * nr, u, dx, dy, macro, 0.60, A, N, M, W, top);
		layer(4, snow, u, dx, dy, macro, 0.30, A, N, M, W, top);
		layer(5, sand * nr, u, dx, dy, macro, 0.75, A, N, M, W, top);
		layer(6, red * (1.0 - steep) * nr, u, dx, dy, macro, 0.72, A, N, M, W, top);
		float wall = tmp * sheer * nr, rw = red * steep * nr;
		if (wall + rw > 0.02) {
			vec3 A2 = vec3(0.0), N2 = vec3(0.0); vec2 M2 = vec2(0.0); float W2 = 0.0;
			layer(2, wall, su, sdx, sdy, macro, 0.62, A2, N2, M2, W2, top); layer(7, rw, su, sdx, sdy, macro, 0.72, A2, N2, M2, W2, top);
			vec3 sN = sx ? vec3(0.0, -N2.y, N2.x) : vec3(N2.x, -N2.y, 0.0);
			A += A2; M += M2; W += W2; T1 = sN;
		}
		A /= W; M /= W; vec3 fl = vec3(N.x, 0.0, N.y) / W + T1 / W;
		dn = fl * (1.0 - 0.85 * snow * smoothstep(12.0, 90.0, dist)); ao = M.x; rough = mix(rough, M.y, near); alb = mix(alb, A, near);
	}
	if (mid > 0.0) {                            // aerial scans at their true size fill the gap between the close-ups and the 8 m map
		bool sx = abs(n.x) > abs(n.z), up = slope > 0.27; vec2 su = up ? (sx ? wp.zy : wp.xy) : wp.xz; su.y *= up ? -1.0 : 1.0; float sl = slope + (var - 0.5) * 0.07;
		int li = snow > 0.5 ? 15 : (sand > 0.5 ? 14 : (tmp > 0.5 ? (sl > 0.27 ? 12 : (sl > 0.13 - bare * 0.08 ? 11 : 10)) : (sl > 0.20 ? 7 : 13)));
		float k = li == 7 ? 1.0 / 19.0 : g_mean[li].w; vec2 gx = up ? (sx ? dFdx(wp.zy) : dFdx(wp.xy)) : dx, gy = up ? (sx ? dFdy(wp.zy) : dFdy(wp.xy)) : dy;
		vec4 a = textureGrad(g_alb, vec3(su * k, float(li)), gx * k, gy * k), m = textureGrad(g_nrm, vec3(su * k, float(li)), gx * k, gy * k);
		if (hq && dist > 170.0) {               // and once more, larger, for what is far away
			float f2 = smoothstep(170.0, 900.0, dist), k2 = k * 0.21; vec2 s2 = up ? su : mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * su;
			a = mix(a, textureGrad(g_alb, vec3(s2 * k2, float(li)), gx * k2, gy * k2), f2); vec2 q2 = textureGrad(g_nrm, vec3(s2 * k2, float(li)), gx * k2, gy * k2).xy * 2.0 - 1.0; if (!up) q2 = q2 * mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)); m.xy = mix(m.xy, q2 * 0.5 + 0.5, f2);
		}
		vec3 f = a.rgb / g_mean[li].rgb; f = clamp(mix(vec3(dot(f, vec3(0.3, 0.6, 0.1))), f, li == 7 ? 0.75 : 0.35), vec3(0.35), vec3(2.4)); float ks = li == 15 ? 0.10 : (li == 14 ? 0.5 : (up ? 0.95 : 0.85)); ks *= mix(1.0, 0.6, near) * (1.0 - 0.75 * fo * tmp * nr); alb *= mix(vec3(1.0), f, mid * ks);
		vec2 q = m.xy * 2.0 - 1.0; dn += (up ? (sx ? vec3(0.0, -q.y, q.x) : vec3(q.x, -q.y, 0.0)) : vec3(q.x, 0.0, q.y)) * mid * (up ? 1.35 : (li == 15 ? 0.7 : 1.0)) * (1.0 - 0.7 * fo * tmp * nr); ao *= mix(1.0, cavity(a.a, li).x, mid * 0.7 * nr);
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
	float soak = smoothstep(1.7, 0.25, wp.y + (var - 0.5) * 1.1) * step(-2.0, wp.y); float w2 = max(soak, wet * (1.0 - steep * 0.5) * (1.0 - snow));
	alb *= mix(1.0, 0.52, w2); rough = mix(rough, 0.28, w2 * 0.85);
	if (wp.y < -0.2) alb *= exp(-max(-wp.y, 0.0) * vec3(0.30, 0.075, 0.055));
	float vis = terrain_sun(uv); sunv = vis * clouds_sun(wp) * smoothstep(-0.10, 0.10, dot(n0, sun_dir));            // no sun on ledges of a wall that faces away
	vec3 tint; vec4 ap = aerial(cam, wp, tint);
	ALBEDO = alb * tint; ROUGHNESS = rough; SPECULAR = mix(0.30, 0.5, max(w2, snow)); f0_v = 0.16 * SPECULAR * SPECULAR; METALLIC = 0.0;
	AO = mix(mix(1.0, mc.b, 0.8) * ao * (1.0 - 0.22 * fo * near), 1.0, (1.0 - n0.y) * 0.45); AO_LIGHT_AFFECT = 0.18;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	FOG = ap; trans_k = 0.0;
	if (hq && snow > 0.5 && dist < 16.0) {       // crystals that flash as one walks past
		uvec3 c = uvec3(ivec3(floor(wp * 110.0)) + 4000000); c = c * 1664525u + 1013904223u; c.x += c.y * c.z; c.y += c.z * c.x; c.z += c.x * c.y; float r = float(c.x >> 8u) / 16777216.0;
		EMISSION = sun_rad * smoothstep(0.990, 1.0, fract(r * 5.0 + dot(normalize(cam - wp), vec3(9.7, 6.1, 12.3)))) * step(0.82, float(c.y >> 8u) / 16777216.0) * sunv * 1.6 * (1.0 - dist / 16.0);
	}
}
