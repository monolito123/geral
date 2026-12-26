// Live displays of the car and the jet.
uniform vec4 att = vec4(0.0);                  // roll, pitch, heading, engine speed 0..1
uniform vec4 gau = vec4(0.0);                  // speed km/h, altitude m, climb m/s, gear (car: number of the gear, jet: undercarriage 0..1)
uniform vec4 geo = vec4(0.0);                  // x, z, load factor, mach number
uniform sampler2D digits : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_macro_y : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform sampler2D w_macro_c : filter_linear_mipmap, repeat_disable;
float cell(float d, vec2 p, float lod) { return textureLod(digits, vec2((clamp(d, 0.0, 11.0) + clamp(p.x, 0.02, 0.98)) / 12.0, 1.0 - p.y), lod).r; }
/// right-aligned whole number: its right edge at p.x = 0, its foot at p.y = 0
float number(vec2 p, float v, float n, float h) {
	p /= h; float lod = log2(max(fwidth(p.y) * 64.0, 1.0)), x = -p.x / 0.60, i = floor(x); if (i < 0.0 || i > n || p.y < 0.0 || p.y > 1.0) return 0.0;
	float a = floor(abs(v) + 0.5), s = pow(10.0, i), d = floor(mod(a / s + 0.0005, 10.0)); if (i > 0.5 && a < s - 0.5) { if (v < -0.5 && a >= s * 0.1 - 0.5) d = 10.0; else return 0.0; }
	return cell(d, vec2(1.0 - fract(x), p.y), lod);
}
float dln(float d, float w) { float f = max(fwidth(d), 1e-5); return clamp((w - abs(d)) / f + 0.5, 0.0, 1.0); }
float bx(vec2 p, vec2 h) { vec2 d = abs(p) - h; return max(d.x, d.y); }
vec3 car_dash(vec3 lp) {
	vec2 q = vec2(lp.x - 0.006, (lp.y - 0.740) / 0.943); vec3 c = vec3(0.006, 0.008, 0.012) + vec3(0.03, 0.05, 0.09) * exp(-length(q * vec2(5.0, 14.0)) * 1.5); float n = number(q - vec2(0.052, -0.034), gau.x, 3.0, 0.062); c += vec3(0.95, 0.97, 1.0) * n;
	float r = clamp(att.w, 0.0, 1.0), x = (q.x + 0.15) / 0.30, s = fract(x * 30.0), on = step(floor(x * 30.0) / 30.0, r) * step(0.18, s) * step(0.0, x) * step(x, 1.0); vec3 k = x > 0.86 ? vec3(1.0, 0.06, 0.03) : mix(vec3(0.15, 0.55, 1.0), vec3(1.0, 0.45, 0.08), smoothstep(0.35, 0.8, x)); float b = 1.0 - smoothstep(0.0045, 0.0055, abs(q.y - 0.044)); c += k * b * (on + 0.07 * step(0.18, s) * step(0.0, x) * step(x, 1.0));
	if (gau.w > 0.5) c += vec3(1.0, 0.55, 0.15) * cell(gau.w, (q - vec2(0.088, -0.032)) / vec2(0.022, 0.036), 1.0) * step(0.0, 0.5 - max(abs((q.x - 0.099) / 0.022), abs((q.y + 0.014) / 0.036))); return c;
}
vec3 jet_screen(vec3 lp, float kind) {
	vec2 p = vec2(lp.x, 2.37 + (lp.y - 2.3731) / 0.9872); vec3 c = vec3(0.004, 0.006, 0.008), G = vec3(0.15, 1.0, 0.25), W = vec3(0.9); float cs, sn;
	if (kind == 23.0) {                            // primary flight display
		vec2 q = (p - vec2(-0.205, 2.435)) / 0.078, a = q - vec2(0.0, 0.18); cs = cos(att.x); sn = sin(att.x); vec2 r = vec2(a.x * cs + a.y * sn, -a.x * sn + a.y * cs); float deg = r.y * 28.0 + att.y * 57.29578, m = bx(a, vec2(0.60, 0.72));
		vec3 b = deg > 0.0 ? mix(vec3(0.10, 0.38, 0.95), vec3(0.03, 0.14, 0.55), clamp(deg / 40.0, 0.0, 1.0)) : mix(vec3(0.42, 0.24, 0.09), vec3(0.18, 0.09, 0.03), clamp(-deg / 40.0, 0.0, 1.0)); b = mix(b, W, dln(deg, 0.35));
		float d5 = (fract(deg / 5.0 + 0.5) - 0.5) * 5.0, big = step(0.5, fract(floor(deg / 5.0 + 0.5) * 0.5 + 0.25)); b = mix(b, W, dln(d5, 0.22) * step(abs(r.x), mix(0.22, 0.09, big)) * step(2.5, abs(deg)));
		b = mix(b, vec3(1.0, 0.85, 0.05), max(dln(a.y, 0.022) * step(0.16, abs(a.x)) * step(abs(a.x), 0.40), 1.0 - step(0.03, max(abs(a.x), abs(a.y))))); c = mix(b, c, step(0.0, m));
		c += W * dln(bx(q - vec2(-0.80, 0.18), vec2(0.17, 0.11)), 0.012) + W * dln(bx(q - vec2(0.80, 0.18), vec2(0.17, 0.11)), 0.012) + G * number(q - vec2(-0.66, 0.10), gau.x, 4.0, 0.17) + G * number(q - vec2(0.955, 0.10), gau.y, 5.0, 0.125);
		float h = degrees(att.z), hx = h + q.x * 40.0, t = (fract(hx / 10.0 + 0.5) - 0.5) * 10.0; c += W * dln(t, 0.45) * step(-0.78, q.y) * step(q.y, mix(-0.70, -0.64, step(0.5, fract(floor(hx / 10.0 + 0.5) / 3.0 + 0.17) * 1.5 - 0.5))) * step(abs(q.x), 0.8) + G * number(q - vec2(0.17, -0.99), mod(h + 360.5, 360.0) - 0.5, 3.0, 0.18);
		float v = clamp(gau.z / 60.0, -1.0, 1.0) * 0.6; c += G * step(abs(q.x - 0.665), 0.02) * step(min(v, 0.0), q.y - 0.18) * step(q.y - 0.18, max(v, 0.0)); return c;
	}
	if (kind == 22.0) {                            // moving map, nose up
		vec2 q = (p - vec2(0.205, 2.435)) / 0.078, a = q + vec2(0.0, 0.35); cs = cos(att.z); sn = sin(att.z); vec2 w = geo.xy + (vec2(cs, sn) * a.x + vec2(sn, -cs) * a.y) * 5000.0, u = world_uv(w); float y = textureLod(w_macro_y, u, 1.5).r; vec3 k = textureLod(w_macro_c, u, 0.5).rgb; float co = k.r - 0.502, cg = k.g - 0.502, t = y - cg; c = clamp(vec3(t + co, y + cg, t - co), 0.0, 1.0); c = pow(c, vec3(1.7)) * 1.6;
		float r = length(a); c += G * (dln(r - 0.4, 0.008) + dln(r - 0.8, 0.008) + dln(r - 1.2, 0.008)) * 0.6; float s = max(abs(a.x) * 1.8 + a.y * 0.9 - 0.07, -a.y - 0.07); c = mix(c, W, clamp(0.5 - s / max(fwidth(s), 1e-4), 0.0, 1.0)); c += G * number(q - vec2(0.92, 0.80), geo.x * 0.1, 4.0, 0.12) + G * number(q - vec2(-0.45, 0.80), geo.y * 0.1, 4.0, 0.12); return c;
	}
	vec2 q = (p - vec2(0.0, 2.275)) / 0.078;       // engines, load factor, mach number, undercarriage
	for (float i = -1.0; i < 2.0; i += 2.0) { vec2 a = q - vec2(i * 0.48, 0.55); float r = length(a), t = atan(a.x, a.y) / 2.4 * 0.5 + 0.5; c += (t < att.w ? (t > 0.92 ? vec3(1.0, 0.25, 0.05) : G) : vec3(0.05, 0.10, 0.06)) * (1.0 - smoothstep(0.045, 0.055, abs(r - 0.33))) * step(0.0, t) * step(t, 1.0); c += W * number(a - vec2(0.17, -0.10), att.w * 100.0 + i * 0.4, 3.0, 0.20); }
	float g = geo.z * 10.0; c += G * (number(q - vec2(-0.33, -0.42), floor(abs(g) / 10.0) * sign(g), 2.0, 0.22) + number(q - vec2(-0.16, -0.42), mod(abs(g), 10.0) - 0.5, 1.0, 0.22)) + G * dln(length(q - vec2(-0.305, -0.40)), 0.018); g = geo.w * 100.0; c += G * (number(q - vec2(0.42, -0.42), floor(g / 100.0), 1.0, 0.22) + number(q - vec2(0.72, -0.42), mod(g, 100.0) - 0.5, 2.0, 0.22)) + G * dln(length(q - vec2(0.45, -0.40)), 0.018);
	for (float i = -1.0; i < 2.0; i += 1.0) { float b = bx(q - vec2(i * 0.22, -0.82 + (i == 0.0 ? 0.13 : 0.0)), vec2(0.07, 0.07)); c += (gau.w > 0.97 ? G : (gau.w > 0.03 ? vec3(1.0, 0.1, 0.05) : vec3(0.05, 0.1, 0.06))) * clamp(0.5 - b / max(fwidth(b), 1e-4), 0.0, 1.0); } return c;
}
