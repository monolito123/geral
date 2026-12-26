// Skin of the utility aircraft: panes, doors, stripes, registration and instruments, all from the local position in metres.
uniform sampler2D decal : filter_linear_mipmap_anisotropic, repeat_disable;       // r: registration, g: maker's name
uniform sampler2D board : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 att = vec4(0.0);                  // roll, pitch, heading, engine speed 0..1
uniform vec4 gau = vec4(0.0);                  // speed km/h, altitude m, climb m/s, power 0..1
uniform float beacon = 0.0;
uniform float closed = 0.0;                    // 1: far model with painted panes
instance uniform vec3 part_at = vec3(0.0);
const float TL = 1.38;
float edge(vec2 p, vec2 a, vec2 b) { vec2 d = normalize(b - a); return dot(p - a, vec2(d.y, -d.x)); }
float smax(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return max(a, b) + h * h * k * 0.25; }
float quad4(vec2 p, vec2 a, vec2 b, vec2 c, vec2 d, float k) { return smax(smax(edge(p, a, b), edge(p, b, c), k), smax(edge(p, c, d), edge(p, d, a), k), k); }
// distance to the nearest window, negative on the glass
float pane(vec3 p) {
	vec2 q = vec2(p.z, p.y - TL); float d = 9.0;
	if (abs(p.x) > 0.42) { d = quad4(q, vec2(-0.93, 0.17), vec2(0.40, 0.17), vec2(0.40, 0.80), vec2(-0.50, 0.80), 0.12); d = min(d, quad4(q, vec2(0.52, 0.17), vec2(1.30, 0.19), vec2(1.20, 0.785), vec2(0.52, 0.80), 0.12)); d = min(d, quad4(q, vec2(1.42, 0.22), vec2(2.02, 0.29), vec2(1.80, 0.60), vec2(1.42, 0.72), 0.14)); }
	float side = max(d, 0.42 - abs(p.x)), w = smax(smax(-(q.x + 1.155), q.x + 0.50, 0.12), smax(abs(p.x) - 0.535, 0.468 - q.y, 0.10), 0.12), b = smax(smax(1.56 - q.x, q.x - 2.24, 0.1), smax(abs(p.x) - 0.37, 0.60 - q.y, 0.1), 0.1); return min(d, min(max(w, 0.042 - side), b));
}
float ln1(float d, float w) { float f = max(fwidth(d), 1e-5); return clamp((w - abs(d)) / f + 0.5, 0.0, 1.0) * min(1.0, w * 2.0 / f); }
float dial(vec2 p, vec2 c, float r, float a) { vec2 q = p - c; float s = sin(a), k = cos(a); q = vec2(q.x * k - q.y * s, q.x * s + q.y * k); return max(abs(q.x) - r * 0.035 * (1.2 - q.y / r), abs(q.y - r * 0.33) - r * 0.45); }
void skin(vec3 p, vec3 N, float dist, vec4 d1, inout vec3 alb, inout float rough, inout vec3 em, inout float ao) {
	if (kind == 17.0) {                          // instruments
		vec2 u = vec2(p.x / 0.94 + 0.5, (p.y - TL - 0.035) / 0.34); vec3 t = texture(board, vec2(u.x, 1.0 - u.y)).rgb; vec2 q = vec2(p.x, p.y - TL - 0.035); alb = t * 1.5; ao = 0.8; em += t * t * 0.16 * (1.0 - night); float fw = fwidth(q.x), n = 0.0; vec2 h = q - vec2(-0.255, 0.215);
		if (abs(h.x) < 0.078 && abs(h.y) < 0.058) { float c = cos(att.x), s = sin(att.x), y = dot(h, vec2(-s, c)) + att.y * 0.10; vec3 a = y > 0.0 ? vec3(0.03, 0.16, 0.48) : vec3(0.17, 0.085, 0.03); a = mix(a, vec3(0.8), clamp((0.0008 - abs(y)) / fw + 0.5, 0.0, 1.0)); a = mix(a, vec3(0.9, 0.7, 0.05), step(abs(h.y), 0.0012) * step(0.012, abs(h.x)) * step(abs(h.x), 0.03)); em += a * (LAMP.r * 14.0 * night + 0.30 * (1.0 - night)); alb = vec3(0.01); }
		float v = dial(q, vec2(-0.385, 0.255), 0.036, gau.x / 340.0 * 5.2); v = min(v, dial(q, vec2(-0.125, 0.255), 0.036, gau.y / 1000.0 * TAU)); v = min(v, dial(q, vec2(-0.125, 0.255), 0.024, gau.y / 10000.0 * TAU)); v = min(v, dial(q, vec2(-0.125, 0.115), 0.036, -1.5708 + clamp(gau.z / 10.0, -1.0, 1.0) * 2.8)); v = min(v, dial(q, vec2(-0.255, 0.105), 0.036, att.z)); v = min(v, dial(q, vec2(-0.385, 0.115), 0.036, -2.3 + att.w * 4.6)); n = clamp(-v / fw + 0.5, 0.0, 1.0); alb = mix(alb, vec3(0.75), n); em += (t * smoothstep(0.35, 0.7, max(t.r, max(t.g, t.b))) + n) * LAMP.r * 5.0 * night; rough = 0.25; return;
	}
	vec3 pp = p; if (kind == 19.0) pp.x /= 0.955;
	float w = 9.0; if (kind != 16.0) { w = pane(pp); if (w < 0.0) { if (closed > 0.5) { alb = vec3(0.012, 0.016, 0.018); rough = 0.03; return; } discard; } }
	if (kind == 19.0) { alb *= 0.75 + 0.4 * d1.r; ao *= 0.55 + 0.45 * smoothstep(-0.6, 0.6, p.y - TL); return; }
	vec2 q = vec2(p.z, p.y - TL); float side = smoothstep(0.35, 0.6, abs(ln.x)), fine = 1.0 - smoothstep(9.0, 26.0, dist), line = 0.0; alb = vec3(0.78, 0.775, 0.755);
	if (kind == 15.0) {
		float y0 = -0.17 + 0.03 * sin(q.x * 0.8) + 0.40 * smoothstep(1.2, 5.2, q.x), s = q.y - y0, f = fwidth(s); alb = mix(alb, paint1, clamp((0.085 - abs(s)) / f + 0.5, 0.0, 1.0)); alb = mix(alb, paint2, clamp((0.020 - abs(s + 0.125)) / f + 0.5, 0.0, 1.0)); alb = mix(alb, paint1, clamp((-0.185 - s) / f + 0.5, 0.0, 1.0));
		vec2 t = vec2((q.x - 2.42) / 1.42, 1.0 - (q.y - y0 - 0.115) / 0.215); if (p.x > 0.0) t.x = 1.0 - t.x; if (all(greaterThan(t, vec2(0.0))) && all(lessThan(t, vec2(1.0)))) alb = mix(alb, vec3(0.02, 0.022, 0.03), texture(decal, t).r * side);
		float dr = quad4(q, vec2(-0.98, -0.50), vec2(0.455, -0.50), vec2(0.455, 0.87), vec2(-0.56, 0.87), 0.14), rd = quad4(q, vec2(0.465, -0.46), vec2(1.36, -0.40), vec2(1.27, 0.86), vec2(0.465, 0.87), 0.14); line = max(ln1(dr, 0.0022), ln1(rd, 0.0022)) * side;
		line = max(line, ln1(mod(q.x + 0.35, 0.62) - 0.31, 0.0014) * step(1.4, q.x) * 0.7); line = max(line, ln1(q.x + 1.22, 0.002)); line = max(line, ln1(q.y + 0.02, 0.0014) * step(q.x, -1.22) * side); line = max(line, ln1(q.x + 2.05, 0.0014) * 0.6);
		vec2 g = vec2(mod(q.x, 0.034) - 0.017, 0.0); float rv = step(1.4, q.x) * step(abs(mod(q.x + 0.35, 0.62) - 0.31), 0.03) + step(abs(q.x + 1.22), 0.025); g = vec2(abs(abs(mod(q.x + 0.35, 0.62) - 0.31) - 0.012), mod(p.y, 0.034) - 0.017); line = max(line, smoothstep(0.0032, 0.0018, length(g)) * 0.35 * step(1.4, q.x) * fine);
		float seal = clamp((0.016 - w) / max(fwidth(w), 1e-4) + 0.5, 0.0, 1.0); alb = mix(alb, vec3(0.02), seal); rough = mix(rough, 0.6, seal);
	} else {
		bool up = abs(p.x) < 0.14 && p.y > TL + 0.30; float sp = up ? p.y - TL : abs(p.x);
		if (up) { float s = q.y - 0.95 + (q.x - 4.9) * 0.55, f = fwidth(s); alb = mix(alb, paint1, clamp((0.24 - abs(s)) / f + 0.5, 0.0, 1.0)); alb = mix(alb, paint2, clamp((0.03 - abs(s + 0.32)) / f + 0.5, 0.0, 1.0)); }
		else if (p.z < 2.5) { float f = fwidth(sp); alb = mix(alb, paint1, clamp((sp - 4.72) / f + 0.5, 0.0, 1.0)); alb = mix(alb, paint2, clamp((0.035 - abs(sp - 4.64)) / f + 0.5, 0.0, 1.0)); if (sp < 0.62) alb = mix(alb, vec3(0.05), 0.0); }
		float r = mod(sp, 0.42) - 0.21; line = max(ln1(r, 0.0012) * 0.55, ln1(p.z - (p.z < 2.5 ? -0.10 : 4.6), 0.0012) * 0.55 * (up ? 0.0 : 1.0)); vec2 g = vec2(abs(abs(r) - 0.012), mod(up ? p.z : p.z, 0.036) - 0.018); line = max(line, smoothstep(0.0032, 0.0018, length(g)) * 0.30 * fine);
	}
	alb *= 1.0 - 0.75 * line * (0.35 + 0.65 * fine); rough = mix(0.13, 0.20, d1.g); alb *= 0.93 + 0.10 * d1.r;
	if (kind == 15.0) { float soot = smoothstep(0.30, 0.0, abs(p.x - 0.22)) * smoothstep(-0.35, -0.62, q.y) * smoothstep(-1.3, -0.9, q.x) * smoothstep(3.0, -0.5, q.x); alb *= 1.0 - 0.45 * soot * d1.g; rough += soot * 0.3; }
}
