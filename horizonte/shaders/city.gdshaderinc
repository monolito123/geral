// Hard surfaces of the built world: the shared material layers, city-wide sun shadows and sky occlusion, street lamps, reflections.
#include "atmos.gdshaderinc"
#include "light.gdshaderinc"
#include "citysun.gdshaderinc"
global uniform float wet;
#include "lamps.gdshaderinc"
global uniform sampler2D w_detail : filter_linear_mipmap, repeat_enable;
uniform float SHADOW_END = 240.0;
uniform sampler2DArray c_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray c_nrm : filter_linear_mipmap_anisotropic, repeat_enable;
float h11(float p) { p = fract(p * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
// whole-number hash, the same as in src/fittings.gd
uint pcg(uint v) { uint s = v * 747796405u + 2891336453u, w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u; return (w >> 22u) ^ w; }
float rnd(uint h, uint k) { return float(pcg(h + k * 2654435769u) >> 8u) / 16777216.0; }
float h21(vec2 p) { vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
vec4 mat_c(vec2 uv, float l) { return texture(c_alb, vec3(uv, l)); }
vec3 mat_n(vec2 uv, float l) { return texture(c_nrm, vec3(uv, l)).xyz * 2.0 - 1.0; }
// Asphalt without a visible repeat: two copies of a plain scan, one of them turned, and stretches of old, cracked surface. t: slope (x along x, y along -z)
void asphalt(vec2 p, float big, float small, out vec3 c, out vec3 t) {
	vec2 q = p / 4.0, r = vec2(0.8 * p.x + 0.6 * p.y, 0.8 * p.y - 0.6 * p.x) / 5.1 + 0.37; float k = smoothstep(0.38, 0.62, big), old = smoothstep(0.60, 0.68, small);
	c = mix(mat_c(q, 16.0).rgb, mat_c(r, 16.0).rgb, k); vec3 a = mat_n(q, 16.0), b = mat_n(r, 16.0); b.xy = vec2(0.8 * b.x + 0.6 * b.y, 0.8 * b.y - 0.6 * b.x); t = mix(a, b, k);
	if (old > 0.001) { vec2 u = p.yx / 3.0; vec3 g = mat_n(u, 22.0); c = mix(c, mat_c(u, 22.0).rgb * 0.95, old); t = mix(t, vec3(-g.y, -g.x, g.z), old); }
}
// Slabs whose picture has joints along its edges: every tile is turned by quarters, so that no two neighbours look alike
void slabs(vec2 p, float size, float l, out vec3 c, out vec3 t) {
	vec2 q = p / size, id = floor(q), f = q - id - 0.5; float h = floor(h21(id + 3.0) * 4.0); vec2 r = h < 0.5 ? vec2(1.0, 0.0) : (h < 1.5 ? vec2(0.0, 1.0) : (h < 2.5 ? vec2(-1.0, 0.0) : vec2(0.0, -1.0))); vec2 u = vec2(r.x * f.x - r.y * f.y, r.y * f.x + r.x * f.y) + 0.5, dx = dFdx(q), dy = dFdy(q); dx = vec2(r.x * dx.x - r.y * dx.y, r.y * dx.x + r.x * dx.y); dy = vec2(r.x * dy.x - r.y * dy.y, r.y * dy.x + r.x * dy.y);
	c = textureGrad(c_alb, vec3(u, l), dx, dy).rgb; vec3 n = textureGrad(c_nrm, vec3(u, l), dx, dy).xyz * 2.0 - 1.0; vec2 s = vec2(n.x, -n.y); s = vec2(r.x * s.x + r.y * s.y, -r.y * s.x + r.x * s.y); t = vec3(s.x, -s.y, n.z);
}
#ifdef ROOMS
// Furnished rooms behind the panes (tools/city/rooms.py): pictures taken from one room depth in front of the window; alpha: how deep every point lies.
uniform sampler2DArray rooms : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D signs : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float relief_end = 0.0;
// how deep the picture is at a point of the ray; walls, floor and ceiling lie exactly on the box 2 - 4 max(|u|, |v|) and never stop a ray, so that they stay flat and clean
float room_depth(vec2 x, vec2 g, float b, float l, float lod) { vec2 u = x + g * b, m = abs(u); float d = textureLod(rooms, vec3(0.5 + u.x, 0.5 - u.y, l), lod).a; return d > min(2.0 - 4.0 * max(m.x, m.y), 1.0) - 0.06 ? 2.0 : d; }
// q: where the ray meets the pane, 0..1 from the lower left corner; k: its slope in room sizes per room depth; l: which room, + 100: mirrored; lod: level that fits a pixel on the pane. rgb and the depth reached
vec4 interior(vec2 q, vec2 k, float l, float lod, bool deep) {
	if (l > 99.0) { l -= 100.0; q.x = 1.0 - q.x; k.x = -k.x; }
	k /= sqrt(1.0 + 0.55 * dot(k, k));                                                                  // steep looks are bent towards the front, where the picture was taken: less comes into view that it does not show
	vec2 x = q - 0.5; k = mix(k, vec2(1e-4), lessThan(abs(k), vec2(1e-4))); vec2 e = (0.5 * sign(k) - x) / k, g = (k - x) * 0.5; float s = min(min(e.x, e.y), 1.0), t = 2.0 * s / (1.0 + s);                          // where it leaves the empty box
	vec2 u = x + g * t;
	if (deep) {
		// the relief is read at the level of the pixel too, so that outlines are smooth
		float ld = clamp(lod - 0.6, 0.0, 4.0), tx = exp2(ld), px = length(g * vec2(1024.0, 512.0)), n = clamp(ceil(px * t / (9.0 * max(tx * 0.5, 1.0))), 6.0, 40.0), dt = t / n, a = 0.0, was = 1.0, st = 3.0 * tx / max(px, 20.0); bool hit = false; vec2 back = u;
		for (float i = 0.0; i < n; i++) {
			float b = a + dt, d = room_depth(x, g, b, l, ld) - b;
			if (d < 0.0 && was >= 0.0) {
				float lo = a, hi = b; for (int j = 0; j < 4; j++) { float m = (lo + hi) * 0.5; if (room_depth(x, g, m, l, ld) < m) hi = m; else lo = m; }
				if (room_depth(x, g, hi + st, l, ld) - hi - st > -st * 1.6 - 0.02) { t = hi; u = x + g * t; hit = true; break; }      // a surface; otherwise the ray slips past the edge of something
				back = x + g * max(lo - st, 0.0);                                                      // seen right beside the edge: stands in for what is hidden behind it
			}
			was = d; a = b;
		}
		if (!hit && was < -0.02) { u = back; lod = max(lod, 3.0); }
	}
	return vec4(textureLod(rooms, vec3(0.5 + u.x, 0.5 - u.y, l), max(lod + log2(1.0 - 0.45 * t), 0.0)).rgb, t);
}
// a name of the sign sheet: distance to the edge of the letters in cell widths, positive inside. u: 0..1 across the cell, i: number of the name
float lettering(vec2 u, float i, float fu) { if (any(lessThan(u, vec2(0.0))) || any(greaterThan(u, vec2(1.0)))) return -1.0; return (textureLod(signs, vec2((mod(i, 2.0) + clamp(u.x, 0.002, 0.998)) * 0.5, (floor(i * 0.5) + 1.0 - clamp(u.y, 0.01, 0.99)) / 20.0), log2(max(fu * 512.0, 1.0))).r - 0.5) * 10.0 / 512.0; }
#endif
// sky seen from here, from the mean height of what stands around
float city_open(vec3 p) {
	vec2 u = city_uv(p.xz); if (any(lessThan(u, vec2(0.0))) || any(greaterThan(u, vec2(1.0)))) return 1.0;
	float y = p.y - STREET, a = textureLod(w_city, u, 3.5).r * 255.0, b = textureLod(w_city, u, 5.2).r * 255.0;
	return 1.0 - 0.42 * smoothstep(-2.0, 24.0, a - y) - 0.16 * smoothstep(0.0, 60.0, b * 1.6 - y);
}
vec3 sky_at(vec3 d, float h) { return textureLod(sky_src, sky_uv(d, h), 0.0).rgb; }
// one row of house fronts, or of trees where nothing is built, as a pane mirrors it. The height comes from the roof map once for every lot of 14 m, so that roofs step along straight lines
// h: where the ray crosses the row, behind: from there to the middle of the houses. rgb: colour without light, a: how much passes above it
vec4 row_of(vec3 p, vec3 h, bool ax, vec2 behind, float lod, float side, float fd) {
	float c = ax ? h.z : h.x, lot = floor(c / 14.0), mid = (lot + 0.5) * 14.0, fr = c - lot * 14.0; vec2 at = city_uv(ax ? vec2(h.x + behind.x, mid) : vec2(mid, h.z + behind.y)); bool town = all(greaterThan(at, vec2(0.0))) && all(lessThan(at, vec2(1.0)));
	float roof = town ? textureLod(w_city, at, lod).r * 255.0 : 0.0, built = step(6.0, roof), sd = lot * 3.1 + floor((ax ? p.x : p.z) / 50.0) * 13.0 + side, a = h11(sd), y = h.y - mix(p.y, STREET, built);
	vec4 d = textureLod(w_detail, vec2(c / 23.0, y / 19.0), 0.0); float top = mix(town ? 5.0 + 5.0 * d.r : 1.5 + 3.0 * a, roof + 0.6, built), up = smoothstep(top - 0.3 - fd - 1.2 * (1.0 - built) * d.g, top + 0.3 + fd, y); vec3 wall = mix(vec3(0.46, 0.38, 0.30), vec3(0.32, 0.33, 0.35), h11(sd * 1.7 + 2.0)) * (0.55 + 0.7 * h11(sd * 2.3 + 5.0));
	vec2 g = fract(vec2(fr / 2.8, (y - 4.2) / 3.3)); float win = smoothstep(0.24, 0.27, g.x) * smoothstep(0.76, 0.73, g.x) * smoothstep(0.22, 0.25, g.y) * smoothstep(0.80, 0.77, g.y); if (y < 3.9) win = smoothstep(0.5, 0.9, y) * smoothstep(3.6, 3.3, y) * step(0.08, g.x) * step(g.x, 0.92);
	win = mix(win, 0.25, smoothstep(0.35, 1.2, fd)); vec3 leaf = vec3(0.045, 0.062, 0.030) * (0.45 + 1.3 * d.g), b = mix(leaf, mix(wall, vec3(0.09, 0.11, 0.13), win), built); return vec4(mix(vec3(0.11, 0.11, 0.115), b, smoothstep(-0.05, 0.05, y)), up);
}
// what a pane mirrors: the near row across the street and, above it, the one behind. rgb: what stands there, a: how much of it is sky
vec4 across(vec3 r, vec3 p, float open) {
	vec3 lit = sky_at(vec3(0.0, 1.0, 0.0), p.y) * 0.42 + sun_rad * 0.07 * max(sun_dir.y, 0.0); bool ax = abs(r.x) > abs(r.z); vec3 g3 = r / max(ax ? abs(r.x) : abs(r.z), 0.05), h1 = p + g3 * 18.0, h2 = p + g3 * 36.0; float side = r.x + r.z > 0.0 ? 7.0 : 0.0, f1 = min(fwidth(ax ? h1.z : h1.x), 0.5), f2 = min(fwidth(ax ? h2.z : h2.x), 0.5);
	vec4 m = row_of(p, h1, ax, sign(r.xz) * 5.0, 1.3, side, f1); if (m.a > 0.01) { vec4 q = row_of(p, h2, ax, sign(r.xz) * 6.0, 1.6, side + 3.0, f2); float a = m.a * q.a; m = vec4(mix(m.rgb, q.rgb, m.a * (1.0 - q.a) / max(1.0 - a, 1e-3)), a); }
	return vec4(m.rgb * lit, m.a);
}
vec3 mirror(vec3 r, vec3 p, float open) { vec4 m = across(r, p, open); return mix(m.rgb, sky_at(vec3(r.x, max(r.y, 0.02), r.z), p.y), m.a); }
// normal map without stored tangents
vec3 bump(vec3 n, vec3 p, vec2 uv, vec3 t) {
	vec3 px = dFdx(p), py = dFdy(p); vec2 ux = dFdx(uv), uy = dFdy(uv); vec3 a = cross(py, n), b = cross(n, px), T = a * ux.x + b * uy.x, B = a * ux.y + b * uy.y; float m = inversesqrt(max(max(dot(T, T), dot(B, B)), 1e-12)); return normalize(T * m * t.x + B * m * t.y + n * max(t.z, 0.2));
}
// where water stands: hollows of the ground, first of all along the kerb. sd: metres inside the kerb line, lev: 0 street, 1 pavement
float puddle(float hollow, float small, float sd, float lev) { float g = lev < 0.5 ? 0.13 * smoothstep(-1.1, -0.05, sd) : 0.0; return smoothstep(0.55, 0.625, hollow + 0.20 * small + g - 0.05 * lev); }
float box1(float x, float hw, float f) { return clamp((hw - abs(x)) / max(f, 1e-4) + 0.5, 0.0, 1.0); }
