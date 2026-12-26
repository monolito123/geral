shader_type spatial;
render_mode skip_vertex_transform, cull_back, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// Streets and blocks. CUSTOM0: centre lines around the cell (x0 x1 z0 z1); CUSTOM1: half carriageways; CUSTOM2: district, special, level (0 street, 1 pavement, 2 kerb face), corner radius.
uniform sampler2DArray g_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray g_nrm : filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2D w_yards : filter_linear_mipmap, repeat_disable;                    // metres inside the edge of drives and paths, 128 = edge
uniform vec4 g_mean[16]; uniform float over = 0.0;                                            // 1: city_wet.gdshader mirrors on top
uniform sampler2D covers : source_color, filter_linear_mipmap_anisotropic, repeat_disable;       // tools/city/covers.py: 0 manhole, 1 gully, 2 tree grate, 3 service hatch
uniform sampler2D covers_n : filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 wp; varying flat vec4 cell; varying flat vec4 hw; varying flat vec4 kd; varying flat vec3 N0;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; cell = CUSTOM0; hw = CUSTOM1; kd = CUSTOM2; N0 = NORMAL; vec3 v = CAMERA_POSITION_WORLD - wp; float d = length(v); vec3 q = wp + v / d * min(d * 0.0012, 1.2); NORMAL = mat3(VIEW_MATRIX) * NORMAL; VERTEX = (VIEW_MATRIX * vec4(q, 1.0)).xyz; }
float rbox(vec2 p, vec4 r, float k) { vec2 c = vec2(r.x + r.y, r.z + r.w) * 0.5, h = vec2(r.y - r.x, r.w - r.z) * 0.5 - k; vec2 q = abs(p - c) - h; return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - k; }
float width_of(float h) { return h > 8.0 ? 5.0 : (h > 4.0 ? 3.4 : 2.3); }
// lamps stand every 30 m along the kerbs: light arriving on the ground from the row on one side
float lamps(float s, float l, float len) { float n = max(floor(len / 30.0 + 0.5), 1.0), st = len / n; float d = mod(l, st) - st * 0.5; float r2 = s * s + d * d + 30.0, e = r2 + st * st - 2.0 * st * abs(d); return 165.0 * (1.0 / (r2 * sqrt(r2)) + 1.0 / (e * sqrt(e))); }
// a metal cover of the sheet at q (-0.5..0.5) lying in the ground; f: size of a pixel in cover widths
void cover(vec2 q, float i, float f, inout vec3 alb, inout vec3 tn, inout float rough, inout float pk) {
	if (max(abs(q.x), abs(q.y)) > 0.56) return; float lod = log2(max(f * 256.0, 1.0)); vec2 u = vec2((clamp(q.x, -0.494, 0.494) + 0.5 + i) * 0.25, clamp(q.y, -0.494, 0.494) + 0.5); vec4 c = textureLod(covers, u, lod); float a = i < 0.5 ? c.a : clamp((0.5 - max(abs(q.x), abs(q.y))) / max(f, 0.004) + 0.5, 0.0, 1.0), e = i < 0.5 ? length(q) - 0.5 : max(abs(q.x), abs(q.y)) - 0.5;
	alb *= 1.0 - 0.45 * smoothstep(0.05, 0.0, e) * step(0.0, e); vec3 t = textureLod(covers_n, u, lod).xyz * 2.0 - 1.0; alb = mix(alb, c.rgb * 1.25, a); tn = mix(tn, vec3(t.xy * 1.2, max(t.z, 0.3)), a); rough = mix(rough, 0.55, a); pk *= 1.0 - 0.8 * a;
}
void fragment() {
	vec2 p = wp.xz, fw = max(fwidth(p), vec2(1e-3)); float f1 = max(fw.x, fw.y), dist = distance(CAMERA_POSITION_WORLD, wp); int kind = int(kd.x + 0.5), sp = int(kd.y + 0.5); vec4 e = vec4(p.x - cell.x, cell.y - p.x, p.y - cell.z, cell.w - p.y); vec4 in_c = vec4(cell.x + hw.x, cell.y - hw.y, cell.z + hw.z, cell.w - hw.w);
	vec4 d1 = texture(w_detail, p / 37.0), d2 = texture(w_detail, p / 5.3 + 0.37), d3 = texture(w_detail, p.yx / 131.0); vec3 alb, n = N0; float rough = 0.86, occ = 1.0, lay = 22.0, sc = 1.0 / 2.6, pud_k = 1.0; vec3 tn = vec3(0.0, 0.0, 1.0); bool old = kind == 3; float near = 1.0 - smoothstep(35.0, 110.0, dist);
	float sd = -rbox(p, in_c, kd.w);                                                    // metres inside the kerb line, negative on the street
	if (kd.z < 0.5) {
		bool nx0 = e.x < hw.x, nx1 = e.y < hw.y, nz0 = e.z < hw.z, nz1 = e.w < hw.w; bool vx = nx0 || nx1, vz = nz0 || nz1; bool stones = old && (vx ? (nx0 ? hw.x : hw.y) : (nz0 ? hw.z : hw.w)) < 4.0; if (old && vx && vz) stones = max(nx0 ? hw.x : hw.y, nz0 ? hw.z : hw.w) < 4.0;
		if (stones) {
			vec2 q = (vx && !vz ? p : p.yx) / 2.3; alb = mat_c(q, 20.0).rgb * vec3(1.35, 1.3, 1.2) * (0.65 + 0.6 * d1.r); tn = mat_n(q, 20.0); tn.xy *= 1.5; rough = 0.72; float s = vx ? min(e.x, e.y) : min(e.z, e.w); alb *= mix(0.72, 1.0, smoothstep(0.0, 0.5, abs(s - 0.0))); occ *= mix(0.6, 1.0, smoothstep(0.0, 0.5, -sd)); pud_k = 0.8;
		} else {
			asphalt(p, d1.g, d3.b * 0.55 + d1.b * 0.45, alb, tn); alb *= (0.74 + 0.42 * d1.r) * (0.86 + 0.28 * d3.g);
			// one street at a time: s across from the centre line, d to the crossing, run along
			float s = 0.0, H = 0.0, d = -1.0, run = 0.0, ap = 0.0; bool cross_ = vx && vz;
			if (!cross_) { if (vx) { s = nx0 ? e.x : e.y; H = nx0 ? hw.x : hw.y; float a = e.z - hw.z, b = e.w - hw.w; d = min(a, b); ap = nx0 ? step(a, b) : step(b, a); run = p.y; } else { s = nz0 ? e.z : e.w; H = nz0 ? hw.z : hw.w; float a = e.x - hw.x, b = e.y - hw.y; d = min(a, b); ap = nz1 ? step(a, b) : step(b, a); run = p.x; } }
			// repairs: rectangles of newer, darker asphalt with a sealed edge, long trenches beside the kerb
			vec2 pc = vec2(p.x / 7.3 + 0.31, p.y / 9.1 + 0.17), pi_ = floor(pc), ph = vec2(h21(pi_ + 5.0), h21(pi_.yx + 9.0)), pr = abs((pc - pi_ - 0.5) * vec2(7.3, 9.1) - (ph - 0.5) * vec2(2.2, 3.0)) - mix(vec2(0.5, 0.6), vec2(1.7, 2.6), ph.yx); float pd = max(pr.x, pr.y), is_ = step(0.70, h21(pi_ + 1.7)), pa = is_ * clamp(-pd / max(f1, 0.01) + 0.5, 0.0, 1.0); alb = mix(alb, vec3(dot(alb, vec3(0.3, 0.6, 0.1))) * vec3(0.66, 0.67, 0.70), pa * 0.85); alb *= 1.0 - 0.55 * is_ * box1(pd, 0.022 + 0.02 * d2.r, f1) * near; tn.xy *= 1.0 - 0.4 * pa; float seam = box1(abs(s) - 0.02, 0.025, f1) * step(0.0, d); alb *= 1.0 - 0.3 * seam;
			if (cross_) { alb *= 0.95; } else {
				bool ave = H > 8.0; float worn = smoothstep(0.25, 0.60, d2.r * 0.55 + d1.g * 0.75), thin = min(1.0, 0.13 / max(f1, 0.13)), c = smoothstep(6.0, 6.2, d), t0 = ave ? 1.75 : 1.6; float tr = exp(-pow((mod(s, ave ? 3.4 : 3.1) - t0 + 0.75) / 0.33, 2.0)) + exp(-pow((mod(s, ave ? 3.4 : 3.1) - t0 - 0.75) / 0.33, 2.0)); alb *= 1.0 - 0.15 * tr * step(s, ave ? 6.8 : 3.1); alb *= 1.0 - 0.18 * exp(-pow((mod(s, ave ? 3.4 : 3.1) - t0) / 0.30, 2.0)) * d1.g * step(s, ave ? 6.8 : 3.1);
				float ds = clamp((0.2 - abs(fract(run / 9.0) - 0.2)) * 9.0 / f1 + 0.5, 0.0, 1.0); ds = mix(ds, 0.4, smoothstep(2.0, 6.0, f1)); float w = ave ? max(box1(s - 3.4, 0.065, f1) * ds, box1(s - 6.8, 0.055, f1)) : box1(s - 3.1, 0.05, f1) * 0.7; float y = ave ? box1(s - 0.16, 0.06, f1) : box1(s, 0.065, f1); float bars = clamp((0.25 - abs(fract(s) - 0.5)) / f1 + 0.5, 0.0, 1.0); bars = mix(bars, 0.5, smoothstep(0.35, 1.0, f1)); float zebra = bars * box1(d - 2.6, 1.6, f1) * step(s, H - 0.35), stop = box1(d - 5.65, 0.22, f1) * ap * step(0.15, s) * step(s, ave ? 6.8 : 3.1);
				float m = max(max(w * c * thin, zebra), stop) * mix(0.45, 0.95, worn); alb = mix(alb, vec3(0.60, 0.60, 0.57) * (0.7 + 0.3 * alb.g / 0.11), m); alb = mix(alb, vec3(0.62, 0.42, 0.06), y * c * thin * mix(0.45, 0.95, worn)); rough = mix(rough, 0.62, m);
				// manholes between the wheels, gullies at the kerb, oil where cars wait
				float cz = 41.0, mi = floor((run + floor(cell.x) * 3.0) / cz), mo = (h21(vec2(mi, floor(cell.z * 0.1) + s * 0.0)) - 0.5) * 22.0; vec2 mq = vec2(s - (ave ? 5.1 : 1.6), mod(run + floor(cell.x) * 3.0, cz) - cz * 0.5 - mo); if (d > 7.0) { cover(vec2(mq.x, mq.y) / 0.72, 0.0, f1 / 0.72, alb, tn, rough, pud_k); }
				float gz = 26.0; vec2 gq = vec2(H - s - 0.27, mod(run + 5.0, gz) - gz * 0.5); if (d > 4.6) cover(vx ? gq / 0.5 : gq / 0.5, 1.0, f1 / 0.5, alb, tn, rough, pud_k);
				float oil = smoothstep(0.52, 0.80, d2.r * 0.6 + d2.g * 0.5) * exp(-pow((mod(s, ave ? 3.4 : 3.1) - t0) / 0.42, 2.0)) * smoothstep(24.0, 7.0, d) * step(5.9, d) * ap * step(s, ave ? 6.8 : 3.1); alb *= 1.0 - 0.55 * oil; rough = mix(rough, 0.55, oil); float park = ave ? smoothstep(6.9, 7.3, s) : smoothstep(3.2, 3.5, s); alb *= 1.0 - 0.30 * park * smoothstep(0.50, 0.85, d2.g * 0.7 + d1.r * 0.5);
			}
			float gut = smoothstep(-0.55, -0.05, sd); alb = mix(alb, vec3(0.16, 0.155, 0.145) * (0.7 + 0.5 * d2.b), gut * 0.55); occ *= mix(1.0, 0.6, smoothstep(-0.35, 0.0, sd));
		}
	} else {
		float wd = hw.x; { vec4 g = vec4(p.x - in_c.x, in_c.y - p.x, p.y - in_c.z, in_c.w - p.y); float mn = min(min(g.x, g.y), min(g.z, g.w)); wd = mn == g.x ? hw.x : (mn == g.y ? hw.y : (mn == g.z ? hw.z : hw.w)); } float sw = width_of(wd); bool houses = kind == 0;
		if (kd.z > 1.5 || sd < 0.24) {                                                         // kerb stones
			vec2 q = p / 2.2 + wp.y; alb = mat_c(q, 1.0).rgb * 0.92 * (0.7 + 0.5 * d2.r); float jn = min(abs(fract(p.x) - 0.5), abs(fract(p.y) - 0.5)); alb *= 1.0 - 0.35 * near * smoothstep(0.02, 0.0, jn); tn = mat_n(q, 1.0); rough = 0.75; if (kd.z > 1.5) { alb *= 0.75; occ = 0.8; tn = vec3(0.0, 0.0, 1.0); }
		} else if (sd < sw || (kind == 2) || (sp > 0 && kind != 4) || (kind == 3)) {
			if (old) { bool sq = sp == 1 && sd > 2.4; vec2 q = sq ? p / 2.5 : p.yx / 2.2; float l = sq ? 19.0 : 21.0; alb = mat_c(q, l).rgb * (sq ? vec3(1.45, 1.35, 1.2) : vec3(0.78, 0.76, 0.72)) * (0.65 + 0.6 * d1.r); tn = mat_n(q, l); rough = 0.75; if (sd > 2.6 && sp == 0) { alb *= 0.75; } }
			else {
				bool ctr = kind == 2 || wd > 8.0, wave = sp == 2; float strip = wd > 8.0 ? 1.95 : (wd > 4.0 ? 1.50 : 0.0), edge = box1(sd - strip, 0.07, f1); vec3 c, t; float wear = 0.80 + 0.32 * d1.r + 0.10 * (d3.g - 0.5);
				if (sd < strip && !wave) { vec2 q = p / 2.6; c = mat_c(q, ctr ? 31.0 : 21.0).rgb * (ctr ? vec3(0.62, 0.62, 0.64) : vec3(0.95, 0.93, 0.90)); t = mat_n(q, ctr ? 31.0 : 21.0); wear *= 1.0 - 0.18 * smoothstep(0.45, 0.8, d2.g); }
				else if (wave) {                                                    // Portuguese pavement: small white and black stones laid in waves
					vec2 q = (floor(p / 0.10) + 0.5) * 0.10; q = mix(q, p, smoothstep(0.03, 0.08, f1)); float w_ = fract(q.y / 3.0 + 0.30 * sin(q.x * TAU / 5.4)), fa = clamp(f1 / 3.0, 0.004, 0.5), bl = smoothstep(-fa, fa, 0.25 - abs(w_ - 0.5)); bl = mix(bl, 0.5, smoothstep(0.35, 0.9, f1)); c = mat_c(p / 3.4, 31.0).rgb * mix(vec3(1.28, 1.26, 1.20), vec3(0.17, 0.175, 0.19), bl); t = mat_n(p / 3.4, 31.0); t.xy *= 1.4;
				} else if (ctr) { slabs(p, 3.0, 23.0, c, t); float v = h21(floor(p)); c *= mix(0.86, 1.12, v); }
				else { slabs(p, 1.8, 24.0, c, t); float v = h21(floor(p / vec2(0.6, 0.3))); c *= mix(0.92, 1.06, v); }
				alb = c * wear; tn = t; rough = 0.80; if (!wave && strip > 0.0) { alb = mix(alb, mat_c(p / 2.2, 1.0).rgb * 0.95, edge); tn.xy *= 1.0 - 0.6 * edge; alb *= 1.0 - 0.4 * box1(abs(sd - strip) - 0.07, 0.008, f1) * near; }
				float gum = smoothstep(0.78, 0.81, texture(w_detail, p * 1.9).g) * near; alb *= 1.0 - 0.28 * gum; float spill = smoothstep(0.62, 0.80, d2.g * 0.55 + d1.b * 0.5); alb *= 1.0 - 0.20 * spill; alb *= 1.0 - 0.22 * smoothstep(1.2, 0.0, sw - sd) * (0.5 + 0.5 * d2.b);
				// service hatches in the strip of the lamps and cabinets
				if (sd > 0.3 && sd < sw && strip > 0.0) { vec4 g = vec4(p.x - in_c.x, in_c.y - p.x, p.y - in_c.z, in_c.w - p.y); bool ax = min(g.x, g.y) < min(g.z, g.w); float al = ax ? p.y : p.x, hz = 53.0, hi_ = floor(al / hz), ho = (h21(vec2(hi_, floor(cell.x * 0.1) + (ax ? 3.0 : 7.0))) - 0.5) * 30.0; vec2 hq = vec2(sd - strip - 0.75, mod(al, hz) - hz * 0.5 - ho); cover(hq / 0.9, 3.0, f1 / 0.9, alb, tn, rough, pud_k); }
			}
		} else {
			// gardens and yards
			bool gr = houses || kind == 4; float path = 0.0; float pav = 0.0; if (houses) { float yd = (texture(w_yards, city_uv(p)).r - 0.50196) * 12.05; path = clamp(yd / max(f1, 0.02) + 0.5, 0.0, 1.0); pav = floor(h21(cell.xz * 0.37) * 3.0); }
			vec3 g = texture(g_alb, vec3(p / 3.0, 0.0)).rgb / g_mean[0].rgb * mix(vec3(0.052, 0.075, 0.022), vec3(0.085, 0.088, 0.032), smoothstep(0.3, 0.7, d1.g)) * (0.75 + 0.5 * d3.r); vec3 c = mat_c(p / (pav > 1.5 ? 2.2 : 2.4), kind == 5 || pav == 1.0 ? 16.0 : (pav > 1.5 ? 21.0 : 1.0)).rgb * (kind == 5 ? 1.25 : (pav == 1.0 ? 1.0 : 0.74)) * (0.6 + 0.6 * d1.r); if (houses && pav < 0.5) { vec2 jq = abs(fract(p / 3.0) - 0.5) * 3.0; c *= 1.0 - 0.35 * near * smoothstep(1.47, 1.495, max(jq.x, jq.y)); } float w = gr ? 1.0 - path : smoothstep(0.60, 0.68, d1.b + 0.25 * d2.r) * 0.8; alb = mix(c, g, w); vec3 gn = vec3(texture(g_nrm, vec3(p / 3.0, 0.0)).xy * 2.0 - 1.0, 0.9); tn = mix(mat_n(p / 2.4, kind == 5 ? 22.0 : 1.0), vec3(gn.xy * 1.4, 1.0), w); rough = mix(0.85, 0.95, w); pud_k = 1.0 - w * 0.7;
		}
		if (kd.z < 1.5 && sd > 0.24) occ *= mix(0.72, 1.0, smoothstep(0.24, 0.6, sd)) ; 
	}
	float open = city_open(wp + vec3(0.0, 0.5, 0.0)); float w = wet * (kd.z > 1.5 ? 0.6 : 1.0), pud = w * pud_k * puddle(d1.r, d2.g * near, sd, kd.z); alb *= 1.0 - 0.42 * w; rough = mix(mix(rough, 0.36, w), 0.035, pud); tn.xy *= (1.0 - pud) * near;
	if (kd.z < 1.5) n = normalize(vec3(tn.x * 0.9, 1.0, -tn.y * 0.9));
	// pools of lamp light
	vec3 em = vec3(0.0); if (night > 0.01) { float LX = in_c.y - in_c.x, LZ = in_c.w - in_c.z; float L = lamps(e.x - hw.x - 0.6, p.y - in_c.z, LZ) + lamps(e.y - hw.y - 0.6, p.y - in_c.z, LZ) + lamps(e.z - hw.z - 0.6, p.x - in_c.x, LX) + lamps(e.w - hw.w - 0.6, p.x - in_c.x, LX); L += lamps(e.x + hw.x + 0.6, p.y - in_c.z, LZ) + lamps(e.y + hw.y + 0.6, p.y - in_c.z, LZ) + lamps(e.z + hw.z + 0.6, p.x - in_c.x, LX) + lamps(e.w + hw.w + 0.6, p.x - in_c.x, LX); em = alb * LAMP * 5.0 * L * night; }
	float sun = terrain_sun(world_uv(p)) * clouds_sun(wp); if (sun > 0.01 && dist > SHADOW_END * 0.6) sun *= mix(1.0, city_sun(wp + vec3(0.0, 0.4, 0.0), 4.0, 9), smoothstep(SHADOW_END * 0.6, SHADOW_END * 0.85, dist));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); vec3 V = normalize(CAMERA_POSITION_WORLD - wp); if (over < 0.5 && (pud > 0.05 || w > 0.4)) { float F = 0.02 + 0.98 * pow(1.0 - max(dot(V, n), 0.0), 5.0); em += mirror(reflect(-V, n), wp, open) * F * mix(0.25 * w, 1.0, pud); }
	ALBEDO = alb * tt; EMISSION = em * tt; ROUGHNESS = rough; SPECULAR = mix(0.35, 0.0, w); f0_v = 0.03; METALLIC = 0.0; AO = occ * open; AO_LIGHT_AFFECT = 0.0; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = sun; trans_k = 0.0;
}
