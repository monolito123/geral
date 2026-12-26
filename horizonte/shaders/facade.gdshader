shader_type spatial;
render_mode skip_vertex_transform, cull_back, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// Every ordinary building: a stretched shell whose mouldings keep their size, with windows cut in by ray casting.
// VERTEX: corner of the unit box. CUSTOM0: offset in metres, part (0 wall, 1 roof, 2 trim, 3 roof unit, 4 pitched roof and gables, 5 door, 6 garage door, 7 zinc, 9 pane). Instance custom: style, tint, seed, sides with windows.
uniform float detail_end = 160.0;
varying vec3 wp; varying flat vec3 N0; varying flat vec3 T0; varying vec2 fuv; varying flat vec4 dim; varying flat vec4 P0; varying flat vec4 P1; varying flat vec4 P2; varying flat vec3 tint; varying flat vec3 trim; varying flat float part; varying flat float blind; varying flat float snowy;
vec3 pal(int s, float t) {
	int i = int(t + 0.5);
	if (s == 0) return i < 2 ? vec3(1.0) : (i < 4 ? vec3(1.35, 1.05, 0.95) : (i < 6 ? vec3(0.8) : vec3(1.7, 1.5, 1.3)));
	if (s == 1) return i < 3 ? vec3(1.25, 1.2, 1.15) : (i < 5 ? vec3(1.5, 1.4, 1.25) : vec3(1.0));
	if (s == 2 || s == 6) { if (i == 0) return vec3(1.55, 1.50, 1.38); if (i == 1) return vec3(1.45, 1.12, 0.72); if (i == 2) return vec3(1.30, 0.78, 0.55); if (i == 3) return vec3(1.05, 1.15, 1.15); if (i == 4) return vec3(1.6, 1.38, 1.02); if (i == 5) return vec3(0.95, 1.05, 0.85); if (i == 6) return vec3(1.7, 1.68, 1.62); return vec3(1.25, 1.0, 0.95); }
	if (s == 3) return i < 3 ? vec3(0.85) : (i < 6 ? vec3(1.1, 1.06, 1.0) : vec3(0.6, 0.62, 0.65));
	return vec3(0.9 + 0.08 * t);
}
void vertex() {
	vec3 sz = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)); mat3 R = mat3(MODEL_MATRIX[0].xyz / sz.x, MODEL_MATRIX[1].xyz / sz.y, MODEL_MATRIX[2].xyz / sz.z);
	vec3 p = VERTEX * sz + CUSTOM0.xyz; part = floor(CUSTOM0.w + 0.5); p.y += (1.0 - 2.0 * abs(VERTEX.z)) * sz.z * 0.36 * step(0.5, UV2.x);
	wp = R * p + MODEL_MATRIX[3].xyz; N0 = normalize(R * NORMAL); vec3 tl = abs(NORMAL.x) > 0.5 ? vec3(0.0, 0.0, -sign(NORMAL.x)) : vec3(NORMAL.z < -0.5 ? -1.0 : 1.0, 0.0, 0.0); T0 = R * tl; bool sx = abs(NORMAL.x) > 0.5; float w = sx ? sz.z : sz.x;
	fuv = vec2(dot(p, tl) + w * 0.5, p.y); dim = vec4(w, sz.y, sz.z, sx ? 1.0 : 0.0); int s = int(INSTANCE_CUSTOM.x + 0.5); float sd = INSTANCE_CUSTOM.z; tint = pal(s, INSTANCE_CUSTOM.y); trim = vec3(1.0); int fl = int(INSTANCE_CUSTOM.w + 0.5); blind = sx ? ((NORMAL.x > 0.0 ? (fl / 2) % 2 : fl % 2) == 0 ? 1.0 : 0.0) : 0.0; float r1 = h11(sd * 7.1 + 1.0), r2 = h11(sd * 3.7 + 5.0), r3 = h11(sd * 1.9 + 11.0); bool upper = (fl & 4) != 0; snowy = (fl & 8) != 0 ? 1.0 : 0.0;
	// bay, floor height, window width, window height | sill, recess, frame, ground floor | wall layer, scale, frame tone, seed
	if (s == 0) { P0 = vec4(2.9 + r1 * 0.9, 3.15, 1.15 + r2 * 0.5, 1.65); P1 = vec4(0.85, 0.20, 0.055, 4.2); P2 = vec4(r3 < 0.6 ? 4.0 : 5.0, 0.62, r1 < 0.55 ? 0.75 : 0.03, sd); }
	else if (s == 1) { P0 = vec4(2.8 + r1 * 0.8, 3.5, 1.15 + r2 * 0.2, 2.15); P1 = vec4(0.65, 0.30, 0.06, 4.2); P2 = vec4(r3 < 0.5 ? 2.0 : (r3 < 0.75 ? 3.0 : 6.0), 0.48, r2 < 0.5 ? 0.7 : 0.05, sd); }
	else if (s == 2) { P0 = vec4(3.0 + r1 * 1.2, 3.1, 1.25 + r2 * 0.6, 1.5); P1 = vec4(0.9, 0.17, 0.055, 4.2); P2 = vec4(r3 < 0.7 ? 0.0 : 7.0, 0.45, r2 < 0.7 ? 0.78 : 0.10, sd); }
	else if (s == 3) { float b = 3.2 + r1 * 2.4; P0 = vec4(b, 3.3, r2 < 0.5 ? b - 0.35 : b * 0.62, 1.75); P1 = vec4(0.85, 0.28, 0.05, 4.2); P2 = vec4(r3 < 0.6 ? 1.0 : 6.0, 0.45, r2 < 0.5 ? 0.05 : 0.35, sd); }
	else if (s == 4 || s == 7) { P0 = vec4(1.5 + floor(r1 * 3.0) * 0.25, 3.9, 0.0, 0.0); P0.z = P0.x - 0.08; P0.w = s == 7 ? 2.3 : 3.0 + 0.85 * step(r2, 0.4); P1 = vec4(s == 7 ? 1.0 : 0.45 - 0.42 * step(r2, 0.4), 0.05, 0.035, 5.4); P2 = vec4(s == 7 ? 1.0 : 11.0, 0.4, r3 < 0.5 ? 0.04 : 0.45, sd); tint = s == 7 ? vec3(0.42, 0.40, 0.38) : mix(vec3(0.20, 0.22, 0.24), vec3(1.25, 1.24, 1.20), step(0.45, r3) * (0.35 + 0.65 * r2)); }
	else if (s == 5) { P0 = vec4(5.0, 4.5, 3.6, 1.1); P1 = vec4(3.0, 0.1, 0.05, 0.0); P2 = vec4(r3 < 0.5 ? 6.0 : 9.0, 0.35, 0.3, sd); tint = r3 < 0.5 ? vec3(1.1) : mix(vec3(10.0, 12.0, 14.0), vec3(18.0, 15.0, 12.0), r1); }
	else { P0 = vec4(3.2 + r1 * 1.4, 2.75, 1.3 + r2 * 0.6, 1.25); P1 = vec4(0.95, 0.12, 0.06, 0.35); P2 = vec4(r3 < 0.45 ? 0.0 : (r3 < 0.7 ? 10.0 : (r3 < 0.85 ? 4.0 : 7.0)), 0.45, 0.78, sd); if (P2.x == 10.0) tint *= vec3(0.9, 1.1, 1.4); if (P2.x == 4.0) tint = vec3(1.5, 1.4, 1.3); }
	if (upper) { P1.w = 0.0; } if (s == 6 || s == 5) trim = vec3(1.3); else trim = s == 0 ? vec3(0.95, 0.9, 0.8) : tint;
	NORMAL = mat3(VIEW_MATRIX) * N0; VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
}
// a furnished box behind the pane; q from the lower left corner of the room, d.z into it
vec3 room(vec2 q, vec3 d, vec3 r, float s, float lit) {
	d.xy = mix(d.xy, vec2(d.x < 0.0 ? -1e-3 : 1e-3, d.y < 0.0 ? -1e-3 : 1e-3), lessThan(abs(d.xy), vec2(1e-3))); vec3 a = vec3(d.x > 0.0 ? r.x - q.x : -q.x, d.y > 0.0 ? r.y - q.y : -q.y, r.z) / d; float t = min(a.x, min(a.y, a.z)); vec3 h = vec3(q, 0.0) + d * t; float dp = h.z / r.z; vec3 wall = mix(vec3(0.62, 0.56, 0.46), vec3(0.50, 0.53, 0.55), h11(s * 5.3)) * (0.75 + 0.4 * h11(s * 2.1)); vec3 c;
	if (t == a.z) { vec2 e = h.xy / r.xy; c = mix(textureLod(c_alb, vec3(vec2(h11(s) > 0.5 ? e.x : 1.0 - e.x, 1.0 - e.y) * vec2(0.98, 0.96) + 0.01, 16.0), 1.0).rgb * 3.2, wall, 0.25); }
	else if (t == a.y) c = d.y > 0.0 ? wall * 1.15 : vec3(0.20, 0.13, 0.08) * (0.7 + 0.5 * step(0.5, fract(h.x * 1.6)));
	else c = wall * (0.72 + 0.2 * step(0.35, fract(h.z * 0.9)));
	float day = mix(0.75, 0.10, sqrt(clamp(dp, 0.0, 1.0))); vec2 lp = h.xz - vec2(r.x * 0.5, r.z * 0.5); float lamp = 1.1 / (1.0 + dot(lp, lp) * 0.35 + pow(r.y - h.y, 2.0) * 0.3) + 0.25; return c * mix(day, lamp, lit);
}
void fragment() {
	vec3 V = normalize(CAMERA_POSITION_WORLD - wp), n = N0, U = vec3(0.0, 1.0, 0.0); float dist = distance(CAMERA_POSITION_WORLD, wp); vec2 f = fuv, fw = max(fwidth(fuv), vec2(1e-4)); float open = city_open(wp + n * 2.0); vec4 d1 = texture(w_detail, vec2(f.x, f.y * 0.35) / 11.0 + P2.w * 0.13), d2 = texture(w_detail, (wp.xz + wp.y * vec2(0.7, 0.4)) / 47.0);
	vec3 alb, em = vec3(0.0); float rough = 0.85, spec = 0.35, occ = 1.0, metal = 0.0; vec2 tuv = f * vec2(P2.y, -P2.y); vec4 w0 = mat_c(tuv, P2.x); vec3 wall = w0.rgb * tint; vec3 tn = vec3(0.0, 0.0, 1.0); if (dist < detail_end) tn = mat_n(tuv, P2.x);
	float W = dim.x, HH = dim.y;
	if (part < 0.5) {
		float cw = W / max(floor(W / P0.x + 0.5), 1.0), gh = P1.w, nf = floor((HH - gh + (gh < 1.0 && gh > 0.1 ? 0.1 : -0.5)) / P0.y); float col = floor(f.x / cw), lx = f.x - (col + 0.5) * cw, vy = f.y - gh, fl = floor(vy / P0.y), ly = vy - fl * P0.y; bool up = vy > 0.0 && fl < nf; vec2 hf = vec2(min(P0.z, cw - 0.10), P0.w) * 0.5, c = vec2(lx, ly - P1.x - hf.y); float sd = h21(vec2(col + P2.w * 13.0, fl + dim.w * 31.0)); float shop = 0.0, rec = P1.y, frame = P1.z; bool ribbon = P0.x < 2.4;
		if (!up && vy < 0.0 && gh > 1.0) { float sw = W / max(floor(W / (ribbon ? 3.0 : 5.4) + 0.5), 1.0); col = floor(f.x / sw); lx = f.x - (col + 0.5) * sw; hf = vec2(sw * 0.5 - (ribbon ? 0.06 : 0.38), ribbon ? 2.3 : 1.42); c = vec2(lx, f.y - (ribbon ? 2.45 : 1.72)); shop = 1.0; rec = 0.35; frame = 0.07; sd = h21(vec2(col, P2.w * 3.0)); cw = sw; up = true; }
		up = up && blind < 0.5; float cov = 0.0;
		if (up) { cov = box1(c.x, hf.x, fw.x) * box1(c.y, hf.y, fw.y); float far = smoothstep(0.30, 0.9, max(fw.x / cw, fw.y / P0.y) * 1.6); cov = mix(cov, 4.0 * hf.x * hf.y / (cw * (shop > 0.5 ? gh : P0.y)), far); }
		// the wall itself
		alb = wall * (0.80 + 0.40 * d1.r) * (0.88 + 0.24 * d2.g); float stain = 0.0;
		if (up && blind < 0.5) {
			bool stone = P2.x == 4.0 || P2.x == 5.0; float under = -c.y - hf.y;
			if (shop < 0.5 && !ribbon) {
				float sill = box1(under - 0.06, 0.06, fw.y) * box1(c.x, hf.x + 0.10, fw.x), lint = box1(c.y - hf.y - 0.12, 0.12, fw.y) * box1(c.x, hf.x + 0.14, fw.x) * (stone ? 1.0 : 0.0), sur = P2.x == 2.0 || P2.x == 3.0 || P2.x == 7.0 ? box1(c.x, hf.x + 0.16, fw.x) * box1(c.y, hf.y + 0.16, fw.y) : 0.0; float s = max(max(sill, lint), sur); alb = mix(alb, vec3(0.36, 0.345, 0.31) * (0.8 + 0.4 * d1.g), s); tn = mix(tn, vec3(0.0, 0.0, 1.0), s);
				if (P1.w < 1.0 && P1.w > 0.1) {                                              // houses: white boards around the windows, shutters on some
					float bd = box1(c.x, hf.x + 0.11, fw.x) * box1(c.y - 0.02, hf.y + 0.13, fw.y); if (P2.x != 4.0) { alb = mix(alb, vec3(0.60, 0.60, 0.57) * (0.85 + 0.25 * d1.g), bd); tn = mix(tn, vec3(0.0, 0.0, 1.0), bd); }
					float hs = h11(P2.w * 6.1); if (hs < 0.55 && cw > 2.0 * hf.x + 1.5) { float sw_ = min(hf.x * 0.5, 0.42), sx = abs(c.x) - hf.x - 0.13 - sw_ * 0.5, sh = box1(sx, sw_ * 0.5, fw.x) * box1(c.y, hf.y + 0.06, fw.y), lv = fract(c.y / 0.075); vec3 sc = hs < 0.14 ? vec3(0.020, 0.050, 0.035) : (hs < 0.27 ? vec3(0.022, 0.036, 0.070) : (hs < 0.40 ? vec3(0.13, 0.030, 0.022) : vec3(0.05, 0.05, 0.052))); alb = mix(alb, sc * (0.8 + 0.4 * d1.r) * mix(0.75, mix(0.55, 1.1, lv), smoothstep(0.03, 0.01, fw.y) * box1(sx, sw_ * 0.5 - 0.05, fw.x)), sh); tn = mix(tn, vec3(0.0, 0.0, 1.0), sh); occ *= 1.0 - 0.35 * (box1(sx, sw_ * 0.5 + 0.05, 0.05) - sh); }
				}
				occ *= 1.0 - 0.45 * exp(-max(under - 0.12, 0.0) * 5.0) * step(0.12, under) * box1(c.x, hf.x + 0.10, 0.1); stain = exp(-max(under, 0.0) * 1.3) * step(0.0, under) * smoothstep(0.05, 0.0, abs(abs(c.x) - hf.x - 0.02) - 0.05) * smoothstep(0.35, 0.7, d1.b);
				if (P2.x < 3.5 && P2.x > 1.5) { float belt = box1(ly - 0.10, 0.10, fw.y); alb = mix(alb, vec3(0.36, 0.345, 0.31), belt * 0.8); occ *= 1.0 - 0.4 * smoothstep(P0.y - 0.5, P0.y, ly); }
			} else if (shop > 0.5 && !ribbon) { float fas = box1(f.y - 3.62, 0.36, fw.y); float hs = h11(sd * 9.0); vec3 sg = hs < 0.2 ? vec3(0.022, 0.024, 0.028) : (hs < 0.36 ? vec3(0.020, 0.060, 0.042) : (hs < 0.5 ? vec3(0.018, 0.035, 0.085) : (hs < 0.62 ? vec3(0.13, 0.018, 0.022) : (hs < 0.76 ? vec3(0.42, 0.39, 0.33) : (hs < 0.9 ? vec3(0.16, 0.10, 0.06) : vec3(0.10, 0.11, 0.12)))))); alb = mix(alb, sg, fas * step(0.25, sd)); em += sg * LAMP * 5.0 * fas * night * step(0.55, sd); occ *= 1.0 - 0.35 * smoothstep(3.0, 3.24, f.y) * step(f.y, 3.24); }
		}
		alb *= 1.0 - 0.45 * stain - 0.30 * smoothstep(1.4, 0.0, f.y) * (0.4 + 0.6 * d1.b) * step(0.5, P1.w); 
		float streak = smoothstep(0.55, 0.8, texture(w_detail, vec2(f.x / 3.1, f.y / 46.0) + P2.w).g) * smoothstep(HH - 7.0, HH, f.y); alb *= 1.0 - 0.35 * streak;
		n = normalize(N0 * max(tn.z, 0.3) + (T0 * tn.x + U * tn.y) * 0.9);
		if (cov > 0.002) {
			vec3 td = vec3(dot(-V, T0), -V.y, max(dot(V, N0), 0.06)); vec2 q = c, o = td.xy / td.z * rec; float side = 0.0, dp = 1.0; vec3 sn = N0; bool near = fw.x < 0.22 && fw.y < 0.22 && dist < detail_end * 1.6;
			if (near) { vec2 ss = vec2(td.x < 0.0 ? -1.0 : 1.0, td.y < 0.0 ? -1.0 : 1.0), k = (hf * ss - c) / (o + ss * 1e-4); dp = min(min(k.x, k.y), 1.0); if (dp < 1.0) { side = 1.0; sn = k.x < k.y ? -ss.x * T0 : vec3(0.0, -ss.y, 0.0); } q = c + o * dp; }
			vec3 wc; vec3 wn = N0; float wr = 0.7, wo = 1.0;
			if (side > 0.5) { wc = mix(wall * 0.9, vec3(0.34, 0.325, 0.29), 0.5); wn = sn; wo = mix(0.9, 0.42, dp); alb = mix(alb, wc, cov); n = normalize(mix(n, wn, cov)); occ *= mix(1.0, wo, cov); rough = 0.85; }
			else {
				// frames, then glass
				vec2 e = hf - abs(q); float wide = hf.x * 2.0, m = clamp((frame - min(e.x, e.y)) / max(max(fw.x, fw.y), 0.004) + 0.5, 0.0, 1.0); if (!ribbon) { float mu = wide > 2.4 ? abs(abs(q.x) - wide / 6.0) : abs(q.x); m = max(m, box1(mu, frame * 0.5, fw.x)); m = max(m, box1(q.y - hf.y * (shop > 0.5 ? 0.55 : 0.34), frame * 0.45, fw.y)); } m = mix(m, 0.18, smoothstep(0.12, 0.4, fw.x));
				float lit = night * step(shop > 0.5 ? 0.25 : (ribbon ? 0.52 : 0.60), h11(sd * 17.0 + 3.0)); vec3 rs = vec3(ribbon ? cw * 3.0 : cw, shop > 0.5 ? 3.3 : (ribbon ? 3.0 : 2.7), ribbon ? 7.0 : 4.6); float rx = ribbon ? (mod(col, 3.0) + 0.5) * cw + q.x : q.x + cw * 0.5; float cs = ribbon ? h21(vec2(floor(col / 3.0) + P2.w * 13.0, fl + 7.0)) : sd; if (ribbon) lit = night * step(0.45, h11(cs * 17.0 + 3.0));
				vec3 skyl = sky_at(normalize(N0 + vec3(0.0, 0.7, 0.0)), wp.y) * open, inr; skyl = mix(skyl, vec3(dot(skyl, vec3(0.25, 0.6, 0.15))), 0.65); float warm = h11(sd * 23.0); vec3 lamp = mix(LAMP, LAMP.rrr * vec3(0.95, 1.0, 1.0), ribbon ? 0.8 : warm * 0.5) * (0.6 + 1.2 * h11(sd * 31.0));
				if (near) inr = room(vec2(rx, clamp(q.y + hf.y + (shop > 0.5 ? 0.25 : P1.x), 0.02, rs.y - 0.02)), normalize(td), rs, cs, step(0.01, lit)); else inr = vec3(0.16);
				inr *= mix(skyl * 0.30, lamp * 1.6, step(0.01, lit));
				// curtains and blinds just behind the pane
				if (shop < 0.5) { float bl = h11(sd * 41.0), ct = h11(sd * 53.0); float y01 = (hf.y - q.y) / (2.0 * hf.y); vec3 cl = vec3(0.62, 0.60, 0.55); float cc = 0.0; if (bl < 0.35) cc = smoothstep(0.01, 0.0, y01 - bl * 2.2 - 0.12); else if (ct < 0.55 && !ribbon) { float cx = abs(q.x) / hf.x; cc = smoothstep(0.0, 0.03, cx - 0.35 - ct); vec3 cv = textureLod(c_alb, vec3(vec2(fract(q.x * 0.35 + ct * 3.0) * 0.45 + 0.02, y01 * 0.72 + 0.03), 15.0), 1.5).rgb; cl = cv; } inr = mix(inr, cl * mix(skyl * 0.42 + sun_rad * max(dot(sun_dir, N0), 0.0) * 0.10 * open, lamp * 1.1, step(0.01, lit)), cc); }
				float nv = max(dot(V, N0), 0.0), F0 = ribbon && P2.x == 11.0 ? 0.24 : 0.075, F = F0 + (1.0 - F0) * pow(1.0 - nv, 5.0); vec3 wob = (vec3(h11(sd * 61.0), h11(sd * 67.0), h11(sd * 71.0)) - 0.5) * 0.02; vec3 rn = normalize(N0 + wob + (texture(w_detail, f * 0.12).rgb - 0.5) * 0.012); vec3 rf = mirror(reflect(-V, rn), wp, open); if (ribbon && P2.x == 11.0) rf *= mix(vec3(0.85, 0.95, 1.0), vec3(0.95, 0.9, 0.8), h11(P2.w * 77.0));
				vec3 glass = inr * (1.0 - F) * (ribbon ? vec3(0.55, 0.62, 0.62) : vec3(0.9)) + rf * F; float g = cov * (1.0 - m), sh = dp < 1.0 ? 1.0 : 1.0; em = mix(em, glass, g); vec3 fc = vec3(P2.z) * (0.8 + 0.3 * d1.g); alb = mix(alb, fc, cov * m); alb *= 1.0 - g; n = normalize(mix(n, N0, cov)); rough = mix(rough, mix(0.5, 0.08, g / max(cov, 1e-3)), cov); spec = mix(spec, 0.0, g); occ *= mix(1.0, 0.62, cov * m);
			}
		}
		occ *= mix(1.0, 0.55, smoothstep(0.9, 0.0, HH - f.y) * step(0.5, P1.w));
	} else if (part < 1.5) {                                                              // flat roof: gravel, membrane, stains
		vec2 q = wp.xz; alb = mat_c(q / 3.1, 1.0).rgb * mix(0.45, 0.95, h11(P2.w * 3.3)) * (0.6 + 0.8 * texture(w_detail, q / 9.0).r); float seam = box1(mod(q.x, 4.0) - 2.0, 0.03, fwidth(q.x)); alb *= 1.0 - 0.25 * seam; rough = 0.9; n = normalize(N0 + vec3(mat_n(q / 3.1, 1.0).xy, 0.0).xzy * 0.6);
	} else if (part < 2.5) { alb = mat_c(tuv, P2.x == 11.0 ? 1.0 : 0.0).rgb * mix(trim, vec3(1.1), 0.4) * (0.75 + 0.5 * d1.r) * (N0.y < -0.5 ? 0.6 : 1.0); if (P2.x == 11.0) alb *= tint * 1.6; }
	else if (part < 3.5) { alb = vec3(0.30, 0.31, 0.32) * (0.6 + 0.6 * d1.r) * (0.75 + 0.25 * step(0.5, fract(f.y * 7.0)) * step(abs(N0.y), 0.5)); rough = 0.6; }
	else if (part > 4.5) {
		float sd = P2.w; if (part < 5.5) { vec2 q = vec2(f.x - W * 0.5 - 0.2, f.y - 1.38); float h = h11(sd * 1.31); vec3 c = h < 0.22 ? vec3(0.018, 0.045, 0.030) : (h < 0.4 ? vec3(0.015, 0.030, 0.075) : (h < 0.55 ? vec3(0.16, 0.018, 0.014) : (h < 0.75 ? vec3(0.52, 0.51, 0.48) : vec3(0.17, 0.085, 0.035)))); float pan = box1(abs(q.x) - 0.23, 0.15, fw.x) * max(box1(q.y + 0.62, 0.28, fw.y), box1(q.y + 0.02, 0.22, fw.y)), rim = box1(abs(q.x) - 0.23, 0.17, fw.x) * max(box1(q.y + 0.62, 0.30, fw.y), box1(q.y + 0.02, 0.24, fw.y)) - pan, gl = box1(abs(q.x) - 0.21, 0.15, fw.x) * box1(q.y - 0.62, 0.24, fw.y) * step(0.3, h11(sd * 2.7)); alb = c * (0.85 + 0.3 * d1.r) * (1.0 - 0.55 * max(rim, 0.0)); rough = 0.38; if (gl > 0.01) { float F = 0.06 + 0.94 * pow(1.0 - max(dot(V, N0), 0.0), 5.0); em = mix(vec3(0.0), mirror(reflect(-V, N0), wp, open) * F + LAMP * 0.9 * night, gl); alb *= 1.0 - gl; rough = 0.1; } alb = mix(alb, vec3(0.45, 0.36, 0.2), box1(q.x + 0.42, 0.018, fw.x) * box1(q.y + 0.02, 0.07, fw.y)); }
		else if (part < 6.5) { float k = fract(f.y / 0.52), g = smoothstep(0.03 + fw.y * 2.0, 0.0, min(k, 1.0 - k)) * smoothstep(0.6, 0.1, fw.y / 0.52); alb = (h11(sd * 4.3) < 0.7 ? vec3(0.56, 0.56, 0.54) : vec3(0.10, 0.105, 0.11)) * (0.86 + 0.25 * d1.r) * (1.0 - 0.5 * g) * (1.0 - 0.25 * smoothstep(0.5, 0.0, f.y)); rough = 0.45; }
		else if (part < 7.5) { alb = vec3(0.30, 0.31, 0.32) * (0.8 + 0.4 * d1.r); metal = 0.55; rough = 0.45; }
		else { float F = 0.07 + 0.93 * pow(1.0 - max(dot(V, N0), 0.0), 5.0); alb = vec3(0.012); em = mirror(reflect(-V, N0), wp, open) * F + LAMP * 1.2 * night * step(0.5, h11(sd * 8.3)); rough = 0.08; }
	}
	else { vec2 q = vec2(dot(wp, T0), wp.y * 1.6 + dot(wp, cross(T0, U)) * 0.9); float l = P2.w > 170.0 ? 9.0 : 8.0; if (abs(N0.y) < 0.25) { alb = wall; } else { float rk = h11(P2.w * 5.0); vec3 rc = P2.x == 4.0 || rk < 0.36 ? vec3(3.4, 1.35, 0.85) : (rk < 0.52 ? vec3(1.75, 1.05, 0.75) : (rk < 0.68 ? vec3(0.78, 0.84, 0.95) : vec3(1.1))); alb = mat_c(q * 0.45, 8.0).rgb * rc * (0.7 + 0.6 * d2.r); n = bump(N0, wp, q * 0.45, mat_n(q * 0.45, 8.0)); } rough = 0.8; }
	if (snowy > 0.5) { float sn = smoothstep(0.35, 0.6, N0.y + (d2.r - 0.5) * 0.25) * smoothstep(0.18, 0.42, d1.r + 0.25); alb = mix(alb, vec3(0.80, 0.84, 0.90), sn); rough = mix(rough, 0.75, sn); n = normalize(mix(n, N0, sn * 0.8)); }
	// street lamps wash the lowest floors
	if (night > 0.01 && part < 0.5) em += alb * LAMP * 1.6 * night * exp(-f.y * 0.16) * step(0.5, P1.w);
	float wt = wet * 0.6; alb *= 1.0 - 0.3 * wt; rough = mix(rough, 0.4, wt * 0.6);
	float sun = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); if (dot(N0, sun_dir) > 0.0 && sun > 0.01 && dist > SHADOW_END * 0.6) sun *= mix(1.0, city_sun(wp + N0 * 1.5, 5.0, 8), smoothstep(SHADOW_END * 0.6, SHADOW_END * 0.85, dist));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = alb * tt; EMISSION = em * tt; ROUGHNESS = rough; SPECULAR = spec; f0_v = mix(0.02, 0.10, step(rough, 0.2)); METALLIC = metal; AO = occ * open; AO_LIGHT_AFFECT = 0.0; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = sun; trans_k = 0.0;
}
