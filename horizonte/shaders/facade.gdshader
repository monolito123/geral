shader_type spatial;
render_mode skip_vertex_transform, cull_back, diffuse_lambert, specular_schlick_ggx;
#define ROOMS
#include "city.gdshaderinc"
// Every ordinary building: a stretched shell whose mouldings keep their size, with windows cut in by ray casting.
// VERTEX: corner of the unit box. CUSTOM0: offset in metres, part (0 wall, 1 roof, 2 trim, 3 roof unit, 4 pitched roof and gables, 5 door, 6 garage door, 7 zinc, 9 pane). Instance custom: style, tint, seed, sides with windows.
uniform float detail_end = 160.0;
varying vec3 wp; varying flat vec3 N0; varying flat vec3 T0; varying vec2 fuv; varying flat vec4 dim; varying flat vec4 P0; varying flat vec4 P1; varying flat vec4 P2; varying flat vec3 tint; varying flat vec3 trim; varying flat vec4 md;
#define part md.x
#define blind md.y
#define snowy md.z
#define lap md.w                    // walls of overlapping boards
// dim: width, height, French windows with balconies (0 none, 1 and 2 every other bay, 3 all; the same in src/fittings.gd), side of the house
vec3 pal(int s, float t) {
	int i = int(t + 0.5);
	if (s == 0) return i < 2 ? vec3(1.0) : (i < 4 ? vec3(1.35, 1.05, 0.95) : (i < 6 ? vec3(0.8) : vec3(1.7, 1.5, 1.3)));
	if (s == 1) return i < 3 ? vec3(1.25, 1.2, 1.15) : (i < 5 ? vec3(1.5, 1.4, 1.25) : vec3(1.0));
	if (s == 2 || s == 6) { if (i == 0) return vec3(1.55, 1.50, 1.38); if (i == 1) return vec3(1.45, 1.12, 0.72); if (i == 2) return vec3(1.30, 0.78, 0.55); if (i == 3) return vec3(1.05, 1.15, 1.15); if (i == 4) return vec3(1.6, 1.38, 1.02); if (i == 5) return vec3(0.95, 1.05, 0.85); if (i == 6) return vec3(1.7, 1.68, 1.62); return vec3(1.25, 1.0, 0.95); }
	if (s == 3) return i < 3 ? vec3(0.85) : (i < 6 ? vec3(1.1, 1.06, 1.0) : vec3(0.6, 0.62, 0.65));
	return vec3(0.9 + 0.08 * t);
}
vec3 boards(float t) { int i = int(t + 0.5); if (i == 0) return vec3(0.60, 0.60, 0.575); if (i == 1) return vec3(0.57, 0.52, 0.40); if (i == 2) return vec3(0.30, 0.365, 0.41); if (i == 3) return vec3(0.33, 0.375, 0.30); if (i == 4) return vec3(0.42, 0.43, 0.43); if (i == 5) return vec3(0.235, 0.058, 0.042); if (i == 6) return vec3(0.62, 0.615, 0.60); return vec3(0.56, 0.45, 0.235); }
void vertex() {
	md = vec4(0.0); vec3 sz = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)); mat3 R = mat3(MODEL_MATRIX[0].xyz / sz.x, MODEL_MATRIX[1].xyz / sz.y, MODEL_MATRIX[2].xyz / sz.z);
	vec3 p = VERTEX * sz + CUSTOM0.xyz; part = floor(CUSTOM0.w + 0.5); if (part == 8.0 || part == 10.0) { int k = int(INSTANCE_CUSTOM.x + 0.5); if (k > 3 || (int(INSTANCE_CUSTOM.w + 0.5) & 4) != 0) p = vec3(0.0, 1.0, 0.0); part = part == 8.0 ? 0.0 : 2.0; } p.y += (1.0 - 2.0 * abs(VERTEX.z)) * sz.z * 0.36 * step(0.5, UV2.x);
	wp = R * p + MODEL_MATRIX[3].xyz; N0 = normalize(R * NORMAL); vec3 tl = abs(NORMAL.x) > 0.5 ? vec3(0.0, 0.0, -sign(NORMAL.x)) : vec3(NORMAL.z < -0.5 ? -1.0 : 1.0, 0.0, 0.0); T0 = R * tl; bool sx = abs(NORMAL.x) > 0.5; float w = sx ? sz.z : sz.x;
	fuv = vec2(dot(p, tl) + w * 0.5, p.y); dim = vec4(w, sz.y, sz.z, sx ? (NORMAL.x > 0.0 ? 0.0 : 1.0) : (NORMAL.z > 0.0 ? 2.0 : 3.0)); int s = int(INSTANCE_CUSTOM.x + 0.5); float sd = INSTANCE_CUSTOM.z; tint = pal(s, INSTANCE_CUSTOM.y); trim = vec3(1.0); int fl = int(INSTANCE_CUSTOM.w + 0.5); blind = sx ? ((NORMAL.x > 0.0 ? (fl / 2) % 2 : fl % 2) == 0 ? 1.0 : 0.0) : 0.0; uint b = uint(sd + 0.5); float r1 = rnd(b, 1u), r2 = rnd(b, 2u), r3 = rnd(b, 3u), r7 = rnd(b, 7u), r8 = rnd(b, 8u); bool upper = (fl & 4) != 0; snowy = (fl & 8) != 0 ? 1.0 : 0.0;
	// bay, floor height, window width, window height | sill, recess, frame, ground floor | wall layer, scale, frame tone, seed
	if (s == 0) { P0 = vec4(2.9 + r1 * 0.9, 3.15, 1.15 + r2 * 0.5, 1.65); P1 = vec4(0.85, 0.20, 0.055, 4.2); P2 = vec4(r3 < 0.28 ? 4.0 : (r3 < 0.52 ? 5.0 : (r3 < 0.76 ? 27.0 : 26.0)), 0.62, r1 < 0.55 ? 0.75 : 0.03, sd); if (P2.x > 25.0) { P2.y = P2.x > 26.5 ? 0.526 : 0.5; tint = mix(vec3(1.0), tint, 0.4) * (P2.x > 26.5 ? 1.45 : 0.95); } dim.z = r7 < 0.13 ? 1.0 + floor(r8 * 2.0) : 0.0; }
	else if (s == 1) { P0 = vec4(2.8 + r1 * 0.8, 3.5, 1.15 + r2 * 0.2, 2.15); P1 = vec4(0.65, 0.30, 0.06, 4.2); P2 = vec4(r3 < 0.30 ? 2.0 : (r3 < 0.48 ? 3.0 : (r3 < 0.82 ? 25.0 : 6.0)), 0.48, r2 < 0.5 ? 0.7 : 0.05, sd); if (P2.x == 25.0) { P2.y = 0.333; tint *= 0.80; } dim.z = r7 < 0.34 ? 1.0 + floor(r8 * 2.0) : 0.0; }
	else if (s == 2) { P0 = vec4(3.0 + r1 * 1.2, 3.1, 1.25 + r2 * 0.6, 1.5); P1 = vec4(0.9, 0.17, 0.055, 4.2); P2 = vec4(r3 < 0.36 ? 0.0 : (r3 < 0.56 ? 7.0 : 30.0), 0.45, r2 < 0.7 ? 0.78 : 0.10, sd); if (P2.x == 30.0) { P2.y = 0.556; tint *= 0.64; } else if (P2.x == 7.0) tint *= 0.78; dim.z = r7 < 0.62 ? 1.0 + floor(r8 * 3.0) : 0.0; }
	else if (s == 3) { float b = 3.2 + r1 * 2.4; P0 = vec4(b, 3.3, r2 < 0.5 ? b - 0.35 : b * 0.62, 1.75); P1 = vec4(0.85, 0.28, 0.05, 4.2); P2 = vec4(r3 < 0.40 ? 1.0 : (r3 < 0.64 ? 6.0 : 29.0), 0.45, r2 < 0.5 ? 0.05 : 0.35, sd); if (P2.x == 29.0) { P2.y = 0.125; tint *= 1.05; } dim.z = r7 < 0.34 ? 1.0 + floor(r8 * 3.0) : 0.0; }
	else if (s == 4 || s == 7) { P0 = vec4(1.5 + floor(r1 * 3.0) * 0.25, 3.9, 0.0, 0.0); P0.z = P0.x - 0.08; P0.w = s == 7 ? 2.3 : 3.0 + 0.85 * step(r2, 0.4); P1 = vec4(s == 7 ? 1.0 : 0.45 - 0.42 * step(r2, 0.4), 0.05, 0.035, 5.4); P2 = vec4(s == 7 ? 1.0 : 11.0, 0.4, r3 < 0.5 ? 0.04 : 0.45, sd); tint = s == 7 ? vec3(0.42, 0.40, 0.38) : mix(vec3(0.20, 0.22, 0.24), vec3(1.25, 1.24, 1.20), step(0.45, r3) * (0.35 + 0.65 * r2)); }
	else if (s == 5) { P0 = vec4(5.0, 4.5, 3.6, 1.1); P1 = vec4(3.0, 0.1, 0.05, 0.0); P2 = vec4(r3 < 0.5 ? 6.0 : 9.0, 0.35, 0.3, sd); tint = r3 < 0.5 ? vec3(1.1) : mix(vec3(10.0, 12.0, 14.0), vec3(18.0, 15.0, 12.0), r1); }
	else { P0 = vec4(3.2 + r1 * 1.4, 2.75, 1.3 + r2 * 0.6, 1.25); P1 = vec4(0.95, 0.12, 0.06, 0.35); P2 = vec4(r3 < 0.44 ? 11.0 : (r3 < 0.55 ? 26.0 : (r3 < 0.66 ? 5.0 : (r3 < 0.88 ? 30.0 : 7.0))), 0.45, 0.78, sd); if (P2.x == 11.0) { lap = 1.0; tint = boards(INSTANCE_CUSTOM.y); } else if (P2.x == 26.0) { P2.y = 0.5; tint = vec3(0.95); } else if (P2.x == 5.0) { P2.y = 0.62; tint = vec3(0.95, 0.90, 0.90); } else if (P2.x == 30.0) { P2.y = 0.556; tint *= 0.64; } else tint *= 0.78; }
	if (upper) { P1.w = 0.0; dim.z = 0.0; } if (floor((sz.y - P1.w - 0.5) / P0.y) < 1.5) dim.z = 0.0; if (s == 6 || s == 5) trim = vec3(1.3); else trim = s == 0 ? vec3(0.95, 0.9, 0.8) : tint;
	NORMAL = mat3(VIEW_MATRIX) * N0; VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
}
// colours of shop fronts: woodwork and board, letters
void shop_paint(float h, out vec3 c, out vec3 l) {
	int i = int(h * 12.0);
	if (i == 0) { c = vec3(0.018, 0.050, 0.034); l = vec3(0.66, 0.46, 0.17); } else if (i == 1) { c = vec3(0.016, 0.028, 0.070); l = vec3(0.80, 0.78, 0.72); } else if (i == 2) { c = vec3(0.022, 0.022, 0.024); l = vec3(0.70, 0.52, 0.24); } else if (i == 3) { c = vec3(0.110, 0.014, 0.018); l = vec3(0.82, 0.76, 0.60); }
	else if (i == 4) { c = vec3(0.42, 0.395, 0.335); l = vec3(0.045, 0.040, 0.036); } else if (i == 5) { c = vec3(0.17, 0.095, 0.045); l = vec3(0.80, 0.72, 0.55); } else if (i == 6) { c = vec3(0.060, 0.066, 0.072); l = vec3(0.82, 0.82, 0.80); } else if (i == 7) { c = vec3(0.070, 0.118, 0.128); l = vec3(0.84, 0.82, 0.74); }
	else if (i == 8) { c = vec3(0.50, 0.49, 0.465); l = vec3(0.10, 0.016, 0.018); } else if (i == 9) { c = vec3(0.050, 0.085, 0.060); l = vec3(0.78, 0.74, 0.62); } else if (i == 10) { c = vec3(0.028, 0.028, 0.030); l = vec3(0.82, 0.82, 0.81); } else { c = vec3(0.19, 0.078, 0.034); l = vec3(0.86, 0.80, 0.66); }
}
void fragment() {
	vec3 V = normalize(CAMERA_POSITION_WORLD - wp), n = N0, U = vec3(0.0, 1.0, 0.0); float dist = distance(CAMERA_POSITION_WORLD, wp); vec2 f = fuv, fw = max(fwidth(fuv), vec2(1e-4)); float open = city_open(wp + n * 2.0); vec4 d1 = texture(w_detail, vec2(f.x, f.y * 0.35) / 11.0 + P2.w * 0.13), d2 = texture(w_detail, (wp.xz + wp.y * vec2(0.7, 0.4)) / 47.0);
	vec3 alb, em = vec3(0.0); float rough = 0.85, spec = 0.35, occ = 1.0, metal = 0.0; vec2 tuv = f * vec2(P2.y, -P2.y); vec4 w0 = mat_c(tuv, P2.x); vec3 wall = w0.rgb * tint; if (lap > 0.5) wall = tint * mix(vec3(1.0), w0.rgb / 0.264, 0.35); vec3 tn = vec3(0.0, 0.0, 1.0); if (dist < detail_end) tn = mat_n(tuv, P2.x);
	float W = dim.x, HH = dim.y;
	if (part < 0.5) {
		float cw = W / max(floor(W / P0.x + 0.5), 1.0), gh = P1.w, nf = floor((HH - gh + (gh < 1.0 && gh > 0.1 ? 0.1 : -0.5)) / P0.y); float col = floor(f.x / cw), lx = f.x - (col + 0.5) * cw, vy = f.y - gh, fl = floor(vy / P0.y), ly = vy - fl * P0.y; bool up = vy > 0.0 && fl < nf; vec2 hf = vec2(min(P0.z, cw - 0.10), P0.w) * 0.5, c = vec2(lx, ly - P1.x - hf.y); uint bs = uint(P2.w + 0.5), hs = uint(max(col, 0.0)) + uint(dim.w) * 64u + uint(max(fl, 0.0)) * 256u + bs * 65536u; float sd = rnd(hs, 0u), sl = P1.x; if (up && dim.z > 0.5 && (dim.z > 2.5 || mod(col + dim.z, 2.0) < 0.5)) { sl = 0.03; hf = vec2(max(hf.x, 0.62), min(1.12, P0.y * 0.5 - 0.22)); c.y = ly - sl - hf.y; } float shop = 0.0, rec = P1.y, frame = P1.z; bool ribbon = P0.x < 2.4; vec3 sc_ = vec3(0.1), lc_ = vec3(0.8); float sk = 0.0, name_ = 0.0;
		if (!up && vy < 0.0 && gh > 1.0) { float sw = W / max(floor(W / (ribbon ? 3.0 : 5.4) + 0.5), 1.0); col = floor(f.x / sw); lx = f.x - (col + 0.5) * sw; hf = vec2(sw * 0.5 - (ribbon ? 0.06 : 0.28), ribbon ? 2.3 : 1.52); c = vec2(lx, f.y - (ribbon ? 2.45 : 1.54)); shop = 1.0; rec = ribbon ? 0.35 : 0.20; frame = 0.07; hs = uint(max(col, 0.0)) + uint(dim.w) * 64u + bs * 256u; sd = rnd(hs, 0u); cw = sw; up = true; }
		if (shop > 0.5) { float hk = rnd(hs, 1u); sk = ribbon ? 9.0 : (hk < 0.09 ? -1.0 : floor((hk - 0.09) / 0.91 * 11.0)); if (sk == 9.0 && !ribbon && rnd(hs, 2u) > 0.35) sk = 10.0; }
		up = up && blind < 0.5; float cov = 0.0;
		if (up) { cov = box1(c.x, hf.x, fw.x) * box1(c.y, hf.y, fw.y); float far = smoothstep(0.30, 0.9, max(fw.x / cw, fw.y / P0.y) * 1.6); cov = mix(cov, 4.0 * hf.x * hf.y / (cw * (shop > 0.5 ? gh : P0.y)), far); }
		// the wall itself
		bool house = P1.w < 1.0 && P1.w > 0.1; alb = wall * (house ? 0.94 + 0.12 * d2.r : 0.80 + 0.40 * d1.r) * (0.88 + 0.24 * d2.g); float stain = 0.0;
		if (lap > 0.5) {                                                                  // boards overlap by 17 cm: a shadow under each, joints here and there, white boards at the corners
			float v = f.y / 0.17, k = fract(v), i = floor(v), s = smoothstep(0.55, 0.12, fw.y / 0.17), j = mod(f.x + h11(i * 3.1 + P2.w) * 3.6, 3.6); alb *= mix(0.92, (1.0 - 0.62 * smoothstep(0.86, 0.97, k)) * (0.94 + 0.10 * h11(i * 7.7 + P2.w)), s) * (1.0 - 0.45 * s * box1(j - 1.8, 0.004, fw.x)); tn = mix(vec3(0.0, 0.10, 1.0), vec3(0.0, 0.0, 1.0), 1.0 - s); rough = 0.55;
			float cb = 1.0 - box1(f.x - W * 0.5, W * 0.5 - 0.13, fw.x); alb = mix(alb, vec3(0.60, 0.60, 0.575) * (0.9 + 0.2 * d1.g), cb); tn = mix(tn, vec3(0.0, 0.0, 1.0), cb);
		}
		if (up && blind < 0.5) {
			bool stone = P2.x == 4.0 || P2.x == 5.0 || P2.x > 25.5 && P2.x < 27.5; float under = -c.y - hf.y;
			if (shop < 0.5 && !ribbon) {
				float sill = box1(under - 0.06, 0.06, fw.y) * box1(c.x, hf.x + 0.10, fw.x), lint = box1(c.y - hf.y - 0.12, 0.12, fw.y) * box1(c.x, hf.x + 0.14, fw.x) * (stone ? 1.0 : 0.0), sur = P2.x == 2.0 || P2.x == 3.0 || P2.x == 7.0 || P2.x == 25.0 || P2.x == 30.0 && dim.z > 0.5 ? box1(c.x, hf.x + 0.16, fw.x) * box1(c.y, hf.y + 0.16, fw.y) : 0.0; float s = max(max(sill, lint), sur); alb = mix(alb, vec3(0.36, 0.345, 0.31) * (0.8 + 0.4 * d1.g), s); tn = mix(tn, vec3(0.0, 0.0, 1.0), s);
				if (house) {                                                                // houses: white boards around the windows, shutters on some
					float bd = box1(c.x, hf.x + 0.11, fw.x) * box1(c.y - 0.02, hf.y + 0.13, fw.y); if (!stone) { alb = mix(alb, vec3(0.60, 0.60, 0.57) * (0.85 + 0.25 * d1.g), bd); tn = mix(tn, vec3(0.0, 0.0, 1.0), bd); }
					float hs = h11(P2.w * 6.1); if (hs < 0.55 && cw > 2.0 * hf.x + 1.5) { float sw_ = min(hf.x * 0.5, 0.42), sx = abs(c.x) - hf.x - 0.13 - sw_ * 0.5, sh = box1(sx, sw_ * 0.5, fw.x) * box1(c.y, hf.y + 0.06, fw.y), lv = fract(c.y / 0.075); vec3 sc = hs < 0.14 ? vec3(0.020, 0.050, 0.035) : (hs < 0.27 ? vec3(0.022, 0.036, 0.070) : (hs < 0.40 ? vec3(0.13, 0.030, 0.022) : vec3(0.05, 0.05, 0.052))); alb = mix(alb, sc * (0.8 + 0.4 * d1.r) * mix(0.75, mix(0.55, 1.1, lv), smoothstep(0.03, 0.01, fw.y) * box1(sx, sw_ * 0.5 - 0.05, fw.x)), sh); tn = mix(tn, vec3(0.0, 0.0, 1.0), sh); occ *= 1.0 - 0.35 * (box1(sx, sw_ * 0.5 + 0.05, 0.05) * box1(c.y, hf.y + 0.10, 0.05) - sh); }
				}
				occ *= 1.0 - 0.45 * exp(-max(under - 0.12, 0.0) * 5.0) * step(0.12, under) * box1(c.x, hf.x + 0.10, 0.1); stain = exp(-max(under, 0.0) * 1.3) * step(0.0, under) * smoothstep(0.05, 0.0, abs(abs(c.x) - hf.x - 0.02) - 0.05) * smoothstep(0.35, 0.7, d1.b);
				if (P2.x < 3.5 && P2.x > 1.5) { float belt = box1(ly - 0.10, 0.10, fw.y); alb = mix(alb, vec3(0.36, 0.345, 0.31), belt * 0.8); occ *= 1.0 - 0.4 * smoothstep(P0.y - 0.5, P0.y, ly); }
			} else if (shop > 0.5 && !ribbon) {
				// woodwork beside the panes, the board above them with the name of the shop
				shop_paint(rnd(hs, 3u), sc_, lc_); float timber = step(h11(sd * 11.0 + 2.0), 0.62), side_ = box1(f.y - 1.55, 1.62, fw.y) * timber, top_ = box1(f.y - 3.58, 0.41, fw.y), edge = box1(abs(f.y - 3.58) - 0.385, 0.028, fw.y); float grain = 0.86 + 0.28 * d1.g, cell = min(cw - 0.5, 4.5); vec2 lu = vec2(c.x / cell + 0.5, (f.y - 3.575) * 8.0 / cell + 0.5); name_ = sk < 0.0 ? 33.0 + floor(h11(sd * 77.0) * 4.99) : sk * 3.0 + floor(h11(sd * 77.0) * 2.99);
				float ld = lettering(lu, name_, fw.x / cell) * cell, ls = lettering(lu + vec2(-0.010, 0.016 * 8.0) / cell, name_, fw.x / cell) * cell, on = clamp(ld / max(max(fw.x, fw.y), 0.002) + 0.5, 0.0, 1.0), sha = clamp(ls / 0.02 + 0.5, 0.0, 1.0);
				float pan = side_ * smoothstep(0.012 + fw.x, 0.0, abs(abs(abs(c.x) - hf.x - 0.14) - 0.085)) * step(0.45, f.y) * step(f.y, 2.95); alb = mix(alb, sc_ * grain * (1.0 - 0.45 * pan), max(side_, top_)); tn = mix(tn, vec3(0.0, 0.0, 1.0), max(side_, top_)); rough = mix(rough, 0.42, max(side_, top_)); alb = mix(alb, sc_ * 1.7 + 0.02, edge * top_ * 0.7); alb *= 1.0 - 0.55 * sha * (1.0 - on) * top_; alb = mix(alb, lc_ * (0.9 + 0.2 * d1.g), on * top_); rough = mix(rough, 0.35, on * top_);
				float glow = step(0.45, h11(sd * 19.0)) * night * step(0.0, sk); em += (lc_ * on * 13.0 * glow + sc_ * (3.0 * (1.0 - glow) * night + 1.6 * glow * exp(min(ld, 0.0) * 16.0)) + lc_ * on * (1.0 - glow) * night * 2.5) * LAMP * top_;
				occ *= 1.0 - 0.45 * smoothstep(2.95, 3.16, f.y) * step(f.y, 3.17); }
		}
		alb *= 1.0 - 0.45 * stain - 0.30 * smoothstep(1.4, 0.0, f.y) * (0.4 + 0.6 * d1.b) * step(0.5, P1.w); 
		float streak = smoothstep(0.55, 0.8, texture(w_detail, vec2(f.x / 3.1, f.y / 46.0) + P2.w).g) * smoothstep(max(HH - 7.0, HH * 0.55), HH, f.y); alb *= 1.0 - (house ? 0.12 : 0.35) * streak;
		n = normalize(N0 * max(tn.z, 0.3) + (T0 * tn.x + U * tn.y) * 0.9);
		if (cov > 0.002) {
			vec3 td = vec3(dot(-V, T0), -V.y, max(dot(V, N0), 0.06)); vec2 q = c, o = td.xy / td.z * rec; float side = 0.0, dp = 1.0; vec3 sn = N0; bool near = fw.x < 0.22 && fw.y < 0.22 && dist < detail_end * 1.6;
			if (near) { vec2 ss = vec2(td.x < 0.0 ? -1.0 : 1.0, td.y < 0.0 ? -1.0 : 1.0), k = (hf * ss - c) / (o + ss * 1e-4); dp = min(min(k.x, k.y), 1.0); if (dp < 1.0) { side = 1.0; sn = k.x < k.y ? -ss.x * T0 : vec3(0.0, -ss.y, 0.0); } q = c + o * dp; }
			vec3 wc; vec3 wn = N0; float wr = 0.7, wo = 1.0;
			if (side > 0.5) { wc = mix(wall * 0.9, vec3(0.34, 0.325, 0.29), 0.5); wn = sn; wo = mix(0.9, 0.42, dp); alb = mix(alb, wc, cov); n = normalize(mix(n, wn, cov)); occ *= mix(1.0, wo, cov); rough = 0.85; }
			else {
				// frames, then glass
				vec2 e = hf - abs(q); float wide = hf.x * 2.0, fa = max(max(fw.x, fw.y), 0.004), m; vec3 fc = vec3(P2.z) * (0.8 + 0.3 * d1.g), over = vec3(0.0); float oa = 0.0, fr = 0.5;
				if (shop > 0.5 && !ribbon) {
					fc = sc_ * (0.85 + 0.3 * d1.g); fr = 0.42; float yy = q.y + 1.54, hd = h11(sd * 29.0), dx = cw > 4.6 && hd > 0.66 ? 0.0 : (hd < 0.33 ? -1.0 : 1.0) * (hf.x - 0.60), xd = q.x - dx, ind = box1(xd, 0.52, fa), a0 = q.x < dx ? -hf.x : dx + 0.56, a1 = q.x < dx ? dx - 0.56 : hf.x, nn = max(floor((a1 - a0) / 1.7 + 0.5), 1.0), mu = (q.x - a0) / max((a1 - a0) / nn, 0.1); mu = abs(mu - floor(mu + 0.5)) * max((a1 - a0) / nn, 0.1);
					float riser = (1.0 - ind) * box1(yy, 0.44, fa), bars = max(max(box1(e.x, 0.06, fa), box1(yy - 3.04, 0.07, fa)), max(box1(yy - 2.44, 0.032, fa), (1.0 - ind) * max(box1(mu, 0.026, fa), box1(yy - 0.45, 0.04, fa)))), leaf = max(box1(abs(xd) - 0.54, 0.045, fa), ind * step(yy, 2.44) * max(max(box1(abs(xd) - 0.47, 0.055, fa), box1(yy - 2.36, 0.055, fa)), box1(yy, 0.24, fa)));
					m = clamp(max(max(riser, bars), leaf), 0.0, 1.0); float gr = riser * smoothstep(0.012 + fa, 0.0, abs(max(abs(mod(mu, 10.0) - 0.0) * -1.0 + 0.11, abs(yy - 0.21) - 0.13))); fc *= 1.0 - 0.45 * gr; float han = box1(xd - 0.40 * (dx > 0.0 ? -1.0 : 1.0), 0.014, fa) * box1(yy - 1.10, 0.27, fa); oa = han; over = vec3(0.32, 0.31, 0.29); fc = mix(fc, vec3(0.20, 0.19, 0.175), box1(yy, 0.035, fa));
					if (sk < 0.0) { float sl = fract(yy / 0.095); fc = mix(vec3(0.36, 0.37, 0.38), vec3(0.17, 0.20, 0.22), step(0.5, h11(sd * 83.0))) * (0.75 + 0.5 * d1.r) * (1.0 - 0.45 * smoothstep(0.80, 1.0, sl) * smoothstep(0.030, 0.012, fw.y)); m = max(m * 0.0, 1.0); wn = normalize(N0 + U * (0.5 - sl) * 0.5 * smoothstep(0.030, 0.012, fw.y)); fr = 0.5; oa = 0.0; }
				} else { m = clamp((frame - min(e.x, e.y)) / fa + 0.5, 0.0, 1.0); if (!ribbon) { float mu = wide > 2.4 ? abs(abs(q.x) - wide / 6.0) : abs(q.x); m = max(m, box1(mu, frame * 0.5, fw.x)); m = max(m, box1(q.y - hf.y * 0.34, frame * 0.45, fw.y)); } }
				m = mix(m, shop > 0.5 && !ribbon ? 0.26 : 0.18, smoothstep(0.12, 0.4, fw.x));
				float lit = night * step(shop > 0.5 ? 0.16 : (ribbon ? 0.52 : 0.60), h11(sd * 17.0 + 3.0)); vec3 rs = vec3(ribbon ? cw * 3.0 : cw, shop > 0.5 ? (ribbon ? 5.2 : 3.3) : (ribbon ? 3.0 : 2.7), shop > 0.5 ? 6.5 : (ribbon ? 7.0 : 4.6)); float rx = ribbon ? (mod(col, 3.0) + 0.5) * cw + q.x : q.x + cw * 0.5; float cs = ribbon ? h21(vec2(floor(col / 3.0) + P2.w * 13.0, fl + 7.0)) : sd; if (ribbon) lit = night * step(0.45, h11(cs * 17.0 + 3.0));
				vec3 skyl = sky_at(normalize(N0 + vec3(0.0, 0.7, 0.0)), wp.y) * open, inr; skyl = mix(skyl, vec3(dot(skyl, vec3(0.25, 0.6, 0.15))), 0.65); float warm = h11(sd * 23.0); vec3 lamp = mix(LAMP, LAMP.rrr * vec3(0.95, 1.0, 1.0), ribbon ? 0.8 : (shop > 0.5 ? 0.35 + 0.35 * warm : warm * 0.5)) * (0.6 + 1.2 * h11(sd * 31.0));
				vec2 ry = vec2(rx, q.y + hf.y + (shop > 0.5 ? (ribbon ? 0.15 : 0.02) : sl)) / rs.xy; float rl = shop > 0.5 ? max(sk, 0.0) : (ribbon ? 15.0 + step(0.72, h11(cs * 5.0)) : 11.0 + floor(h11(cs * 5.0) * 3.999)); if (fract(cs * 91.7) > 0.5) rl += 100.0;
				vec4 pic = vec4(0.26, 0.25, 0.23, 0.6); if (near) { vec3 dn = td; pic = interior(clamp(ry, vec2(0.004), vec2(0.996)), dn.xy / dn.z * rs.z / rs.xy, rl, log2(max(max(fw.x * 1024.0 / rs.x, fw.y * 512.0 / rs.y) * 0.8, 1.0)), dist < relief_end); }
				inr = pic.rgb * mix(skyl * (shop > 0.5 ? mix(0.62, 0.26, pic.a) : mix(0.46, 0.13, pic.a)), lamp * (ribbon ? 1.5 : (shop > 0.5 ? 2.3 : 2.4)), step(0.01, lit));
				// curtains and blinds just behind the pane
				if (shop < 0.5) { float bl = h11(sd * 41.0), ct = h11(sd * 53.0); float y01 = (hf.y - q.y) / (2.0 * hf.y); vec3 cl = vec3(0.62, 0.60, 0.55); float cc = 0.0; if (bl < 0.30) { cc = smoothstep(0.01, 0.0, y01 - bl * 2.5 - 0.12); cl *= ribbon || bl < 0.12 ? 0.80 + 0.28 * smoothstep(0.02, 0.008, fw.y) * smoothstep(0.2, 0.8, fract(q.y / 0.05)) : 1.0; } else if (ct < 0.55 && !ribbon) { float cx = abs(q.x) / hf.x; cc = smoothstep(0.0, 0.03, cx - 0.35 - ct); vec3 cv = textureLod(c_alb, vec3(vec2(fract(q.x * 0.35 + ct * 3.0) * 0.45 + 0.02, y01 * 0.72 + 0.03), 15.0), 1.5).rgb; cl = cv; } inr = mix(inr, cl * mix(skyl * 0.42 + sun_rad * max(dot(sun_dir, N0), 0.0) * 0.10 * open, lamp * 1.1, step(0.01, lit)), cc); }
				// the name once more on the pane, in small letters
				else if (!ribbon && sk > -0.5 && h11(sd * 59.0) < 0.45) { float vl = lettering(vec2(q.x / 1.7 + 0.5, (q.y + 1.54 - 2.72) * 8.0 / 1.7 + 0.5), name_, fw.x / 1.7) * 1.7; inr = mix(inr, vec3(0.75) * (skyl * 0.8 + lamp * 1.5 * lit), clamp(vl / fa + 0.5, 0.0, 1.0) * 0.9); }
				float nv = max(dot(V, N0), 0.0), F0 = ribbon && P2.x == 11.0 ? 0.24 : 0.075, F = F0 + (1.0 - F0) * pow(1.0 - nv, 5.0); vec3 wob = (vec3(h11(sd * 61.0), h11(sd * 67.0), h11(sd * 71.0)) - 0.5) * 0.02; vec3 rn = normalize(N0 + wob + (texture(w_detail, f * 0.12).rgb - 0.5) * 0.012); vec3 rf = mirror(reflect(-V, rn), wp, open); if (ribbon && P2.x == 11.0) rf *= mix(vec3(0.85, 0.95, 1.0), vec3(0.95, 0.9, 0.8), h11(P2.w * 77.0));
				vec3 glass = inr * (1.0 - F) * (ribbon ? vec3(0.55, 0.62, 0.62) : vec3(0.9)) + rf * F; m = max(m, oa); fc = mix(fc, over, oa); float g = cov * (1.0 - m); em = mix(em, glass, g) * mix(1.0, 1.0 - cov, m); alb = mix(alb, fc, cov * m); alb *= 1.0 - g; n = normalize(mix(n, wn, cov)); rough = mix(rough, mix(mix(fr, 0.25, oa), 0.08, g / max(cov, 1e-3)), cov); spec = mix(spec, 0.0, g); occ *= mix(1.0, 0.62, cov * m);
			}
		}
		occ *= mix(1.0, 0.55, smoothstep(0.9, 0.0, HH - f.y) * step(0.5, P1.w));
	} else if (part < 1.5) {                                                              // flat roof: gravel, membrane, stains
		vec2 q = wp.xz; alb = mat_c(q / 3.1, 1.0).rgb * mix(0.45, 0.95, h11(P2.w * 3.3)) * (0.6 + 0.8 * texture(w_detail, q / 9.0).r); float seam = box1(mod(q.x, 4.0) - 2.0, 0.03, fwidth(q.x)); alb *= 1.0 - 0.25 * seam; rough = 0.9; n = normalize(N0 + vec3(mat_n(q / 3.1, 1.0).xy, 0.0).xzy * 0.6);
	} else if (part < 2.5) { alb = mat_c(tuv, P2.x == 11.0 && lap < 0.5 ? 1.0 : 0.0).rgb * mix(trim, vec3(1.1), 0.4) * (0.75 + 0.5 * d1.r) * (N0.y < -0.5 ? 0.6 : 1.0); if (P2.x == 11.0 && lap < 0.5) alb *= tint * 1.6; }
	else if (part < 3.5) { alb = vec3(0.30, 0.31, 0.32) * (0.6 + 0.6 * d1.r) * (0.75 + 0.25 * step(0.5, fract(f.y * 7.0)) * step(abs(N0.y), 0.5)); rough = 0.6; }
	else if (part > 4.5) {
		float sd = P2.w; if (part < 5.5) { vec2 q = vec2(f.x - W * 0.5 - 0.2, f.y - 1.38); float h = h11(sd * 1.31); vec3 c = h < 0.22 ? vec3(0.018, 0.045, 0.030) : (h < 0.4 ? vec3(0.015, 0.030, 0.075) : (h < 0.55 ? vec3(0.16, 0.018, 0.014) : (h < 0.75 ? vec3(0.52, 0.51, 0.48) : vec3(0.17, 0.085, 0.035)))); float pan = box1(abs(q.x) - 0.23, 0.15, fw.x) * max(box1(q.y + 0.62, 0.28, fw.y), box1(q.y + 0.02, 0.22, fw.y)), rim = box1(abs(q.x) - 0.23, 0.17, fw.x) * max(box1(q.y + 0.62, 0.30, fw.y), box1(q.y + 0.02, 0.24, fw.y)) - pan, gl = box1(abs(q.x) - 0.21, 0.15, fw.x) * box1(q.y - 0.62, 0.24, fw.y) * step(0.3, h11(sd * 2.7)); alb = c * (0.85 + 0.3 * d1.r) * (1.0 - 0.55 * max(rim, 0.0)); rough = 0.38; if (gl > 0.01) { float F = 0.06 + 0.94 * pow(1.0 - max(dot(V, N0), 0.0), 5.0); em = mix(vec3(0.0), mirror(reflect(-V, N0), wp, open) * F + LAMP * 0.9 * night, gl); alb *= 1.0 - gl; rough = 0.1; } alb = mix(alb, vec3(0.45, 0.36, 0.2), box1(q.x + 0.42, 0.018, fw.x) * box1(q.y + 0.02, 0.07, fw.y)); }
		else if (part < 6.5) { float k = fract(f.y / 0.52), g = smoothstep(0.03 + fw.y * 2.0, 0.0, min(k, 1.0 - k)) * smoothstep(0.6, 0.1, fw.y / 0.52); alb = (h11(sd * 4.3) < 0.7 ? vec3(0.56, 0.56, 0.54) : vec3(0.10, 0.105, 0.11)) * (0.86 + 0.25 * d1.r) * (1.0 - 0.5 * g) * (1.0 - 0.25 * smoothstep(0.5, 0.0, f.y)); rough = 0.45; }
		else if (part < 7.5) { alb = vec3(0.30, 0.31, 0.32) * (0.8 + 0.4 * d1.r); metal = 0.55; rough = 0.45; }
		else { float F = 0.07 + 0.93 * pow(1.0 - max(dot(V, N0), 0.0), 5.0); alb = vec3(0.012); em = mirror(reflect(-V, N0), wp, open) * F + LAMP * 1.2 * night * step(0.5, h11(sd * 8.3)); rough = 0.08; }
	}
	else { vec3 S = normalize(U - N0 * N0.y + vec3(1e-5)); vec2 q = vec2(dot(wp, T0), -dot(wp, S)); if (abs(N0.y) < 0.25) { alb = wall; if (lap > 0.5) { float k = fract(f.y / 0.17), s = smoothstep(0.55, 0.12, fw.y / 0.17); alb *= mix(0.92, 1.0 - 0.62 * smoothstep(0.86, 0.97, k), s); } } else { float rk = h11(P2.w * 5.0); vec3 rc = P2.x == 4.0 || rk < 0.36 ? vec3(3.4, 1.35, 0.85) : (rk < 0.52 ? vec3(1.75, 1.05, 0.75) : (rk < 0.68 ? vec3(0.78, 0.84, 0.95) : vec3(1.1))); bool clay = rc.r > 3.0; vec2 u = q * (clay ? 0.4 : 0.45); float l = clay ? 28.0 : 8.0; alb = mat_c(u, l).rgb * (clay ? mix(vec3(0.80, 0.86, 0.90), vec3(1.05), h11(P2.w * 8.3)) : rc) * (0.78 + 0.44 * d2.r) * (0.86 + 0.28 * texture(w_detail, q / 5.7).g); if (dist < detail_end) { vec3 t = mat_n(u, l); n = normalize(N0 * max(t.z, 0.3) + (T0 * t.x + S * t.y) * 0.9); } } rough = 0.8; }
	if (snowy > 0.5) { float sn = smoothstep(0.35, 0.6, N0.y + (d2.r - 0.5) * 0.25) * smoothstep(0.18, 0.42, d1.r + 0.25); alb = mix(alb, vec3(0.80, 0.84, 0.90), sn); rough = mix(rough, 0.75, sn); n = normalize(mix(n, N0, sn * 0.8)); }
	// street lamps wash the lowest floors
	if (night > 0.01 && f.y < 30.0) { float lp_ = lamp_pool(wp.xz + N0.xz * 3.6); em += alb * LAMP * night * (0.10 + 5.2 * lp_ * (0.75 + 0.25 * N0.y)) * smoothstep(17.0, 4.0, f.y) * (0.35 + 0.65 * smoothstep(12.0, 7.0, f.y)) * occ; }
	float wt = wet * 0.6; alb *= 1.0 - 0.3 * wt; rough = mix(rough, 0.4, wt * 0.6);
	float sun = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); if (dot(N0, sun_dir) > 0.0 && sun > 0.01 && dist > SHADOW_END * 0.6) sun *= mix(1.0, city_sun(wp + N0 * 1.5, 5.0, 8), smoothstep(SHADOW_END * 0.6, SHADOW_END * 0.85, dist));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = alb * tt; EMISSION = em * tt; ROUGHNESS = rough; SPECULAR = spec; f0_v = mix(0.02, 0.10, step(rough, 0.2)); METALLIC = metal; AO = occ * open; AO_LIGHT_AFFECT = 0.0; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = sun; trans_k = 0.0;
}
