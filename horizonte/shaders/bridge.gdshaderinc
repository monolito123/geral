// Live displays on the bridge of the ship: radar, heading and rudder, sea chart, engines, chart of the whole region; round instruments overhead.
uniform vec4 att = vec4(0.0);                  // heading, speed in knots, rudder -1..1, engine -1..1
uniform vec4 geo = vec4(0.0);                  // x, z, depth of water in metres, hour of the day
uniform float sweep = 0.0;                     // aerial of the radar, turns
uniform sampler2D digits : filter_linear_mipmap, repeat_disable;
uniform sampler2D panel : filter_linear_mipmap, repeat_disable;       // fixed lettering of the displays, two by three fields
global uniform sampler2D w_height : filter_nearest, repeat_disable;
global uniform sampler2D w_macro_y : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform sampler2D w_macro_c : filter_linear_mipmap, repeat_disable;
float cell(float d, vec2 p, float lod) { return textureLod(digits, vec2((clamp(d, 0.0, 11.0) + clamp(p.x, 0.02, 0.98)) / 12.0, 1.0 - p.y), lod).r; }
float number(vec2 p, float v, float n, float h) {              // right-aligned: right edge at p.x = 0, foot at p.y = 0
	p /= h; float lod = log2(max(fwidth(p.y) * 64.0, 1.0)), x = -p.x / 0.60, i = floor(x); if (i < 0.0 || i > n || p.y < 0.0 || p.y > 1.0) return 0.0;
	float a = floor(abs(v) + 0.5), s = pow(10.0, i), d = floor(mod(a / s + 0.0005, 10.0)); if (i > 0.5 && a < s - 0.5) { if (v < -0.5 && a >= s * 0.1 - 0.5) d = 10.0; else return 0.0; }
	return cell(d, vec2(1.0 - fract(x), p.y), lod);
}
float dln(float d, float w) { float f = max(fwidth(d), 1e-5); return clamp((w - abs(d)) / f + 0.5, 0.0, 1.0); }
float fill(float d) { return clamp(0.5 - d / max(fwidth(d), 1e-5), 0.0, 1.0); }
float bx(vec2 p, vec2 h) { vec2 d = abs(p) - h; return max(d.x, d.y); }
float sea_h(vec2 w) { vec2 v = textureLod(w_height, world_uv(w), 0.0).rg; return (v.r * 255.0 + v.g * 65280.0) * (2816.0 / 65535.0) - 256.0; }
float hull(vec2 p) { return max(abs(p.x) - 0.30 * (1.0 - smoothstep(0.15, 1.0, p.y)), -p.y - 0.9); }      // plan of a ship, bow at y = 1
vec3 bridge_screen(vec3 lp, float k) {
	vec3 G = vec3(0.20, 1.0, 0.35), W = vec3(0.88, 0.92, 0.95), A = vec3(1.0, 0.62, 0.12), C = vec3(0.15, 0.70, 1.0);
	if (k > 26.5) {                                       // three dials overhead: rudder, clock, speed
		float i = floor(lp.x / 0.24 + 0.5); vec2 q = vec2(lp.x - i * 0.24, lp.y - 6.480) / 0.082; float r = length(q); if (r > 0.98) return vec3(0.0); float a = atan(q.x, q.y); vec3 c = vec3(0.015);
		float n = i == 0.0 ? 60.0 : 48.0, t = (fract(a / 6.2831853 * n + 0.5) - 0.5) * 6.2831853 / n * r, big = step(0.5, fract(floor(a / 6.2831853 * n + 0.5) / (i == 0.0 ? 5.0 : 4.0) + 0.05) < 0.15 ? 1.0 : 0.0); float span = i == 0.0 ? 1.0 : step(abs(a), 2.45);
		c += W * dln(t, mix(0.008, 0.018, big)) * step(mix(0.84, 0.74, big), r) * step(r, 0.93) * span; float h1 = i < 0.0 ? att.z * 2.2 : (i > 0.0 ? clamp(att.y / 20.0, 0.0, 1.0) * 4.6 - 2.3 : mod(geo.w, 1.0) * 6.2831853);
		vec2 d = vec2(sin(h1), cos(h1)); float u = dot(q, d), v = abs(dot(q, vec2(d.y, -d.x))); c = mix(c, i == 0.0 ? W : A, fill(max(v - 0.05 * (1.0 - u * 0.7), max(-u - 0.14, u - 0.82)))); if (i == 0.0) { float h2 = geo.w / 12.0 * 6.2831853; d = vec2(sin(h2), cos(h2)); u = dot(q, d); v = abs(dot(q, vec2(d.y, -d.x))); c = mix(c, W, fill(max(v - 0.065, max(-u - 0.1, u - 0.52)))); }
		return c * 0.7;
	}
	vec2 q = vec2(lp.x - (k - 24.0) * 0.68, (lp.y - 5.585) / 0.9689) / 0.185, uv = clamp(vec2(q.x / 3.352 + 0.5, 0.5 - q.y * 0.5), 0.004, 0.996); vec3 T = texture(panel, (uv + vec2(mod(k, 2.0), floor((k - 22.0) * 0.5))) * vec2(0.5, 1.0 / 3.0)).rgb, c = vec3(0.006, 0.012, 0.022); float cs = cos(att.x), sn = sin(att.x), deg = mod(degrees(att.x) + 360.0, 360.0);
	if (k < 22.5) {                                       // radar, head up
		vec2 a = q - vec2(-0.55, 0.0); float r = length(a), R = 2400.0; c = vec3(0.0, 0.012, 0.02);
		if (r < 0.95) {
			float an = atan(a.x, a.y), ag = fract(sweep - an / 6.2831853); vec2 d = vec2(cs, sn) * a.x + vec2(sn, -cs) * a.y, w = geo.xy + d * R; float h = sea_h(w), h0 = sea_h(w - normalize(d) * 45.0), e = clamp((h - max(h0, 0.0)) * 0.07, 0.0, 1.0) * step(0.5, h) + 0.22 * step(0.5, h); float g = fract(sin(dot(floor(vec2(an * 160.0, r * 120.0)), vec2(12.99, 78.23))) * 43758.55); e = e * (0.45 + 0.8 * g) + step(0.985, g) * (1.0 - smoothstep(0.05, 0.38, r)) * 0.8;
			c += mix(vec3(0.05, 0.55, 0.18), vec3(1.0, 0.85, 0.15), clamp(e * 1.2 - 0.3, 0.0, 1.0)) * clamp(e, 0.0, 1.0) * (0.45 + 0.55 * exp(-ag * 3.0)) + vec3(0.03, 0.30, 0.14) * exp(-ag * 26.0) * 0.8; c += vec3(0.05, 0.38, 0.30) * (dln(r - 0.31, 0.004) + dln(r - 0.62, 0.004)) + vec3(0.10, 0.6, 0.45) * dln(r - 0.935, 0.008) + G * 0.6 * dln(a.x, 0.004) * step(0.0, a.y);
		}
		c += G * number(q - vec2(1.42, 0.42), deg, 3.0, 0.30) + G * (number(q - vec2(1.22, -0.17), floor(att.y), 2.0, 0.30) + number(q - vec2(1.50, -0.17), fract(att.y) * 10.0 - 0.5, 1.0, 0.30) + cell(11.0, (q - vec2(1.19, -0.17)) / vec2(0.18, 0.30), 1.0) * step(abs(q.x - 1.28), 0.088) * step(abs(q.y + 0.02), 0.15)) + G * number(q - vec2(1.42, -0.75), max(geo.z, 0.0), 4.0, 0.30);
	} else if (k < 23.5) {                                // heading, speed, rudder
		vec2 a = q - vec2(0.0, -0.02); float r = length(a), an = atan(a.x, a.y) + att.x, t = (fract(degrees(an) / 10.0 + 0.5) - 0.5) * 0.1745 * r, big = step(fract(floor(degrees(an) / 10.0 + 0.5) / 3.0 + 0.05), 0.15); c += W * dln(t, 0.008) * step(mix(0.80, 0.74, big), r) * step(r, 0.86) + C * dln(r - 0.875, 0.012); c = mix(c, vec3(0.10, 0.16, 0.22), fill(hull(a * vec2(1.9, 1.75)) * 0.5)); c += W * dln(hull(a * vec2(1.9, 1.75)) * 0.55, 0.008);
		c += A * fill(max(abs(a.x) - 0.05 * (0.97 - a.y) / 0.09, abs(a.y - 0.925) - 0.045)); vec2 nn = vec2(sin(-att.x), cos(-att.x)); c += vec3(1.0, 0.2, 0.12) * fill(max(abs(dot(a, vec2(nn.y, -nn.x))) - 0.035, abs(dot(a, nn) - 0.67) - 0.045));
		c = mix(c, vec3(0.0), fill(bx(q - vec2(0.0, 0.03), vec2(0.27, 0.15)))); c += W * number(q - vec2(0.21, -0.08), deg, 3.0, 0.22); c += W * number(q - vec2(-1.10, 0.30), att.y, 2.0, 0.34) + W * number(q - vec2(-1.10, -0.42), max(geo.z, 0.0), 4.0, 0.30);
		float x = (q.x - 1.28) / 0.30; c += W * dln(bx(q - vec2(1.28, 0.42), vec2(0.32, 0.07)), 0.010) + mix(vec3(1.0, 0.15, 0.1), G, step(0.0, att.z)) * fill(max(abs(q.y - 0.42) - 0.045, max(min(att.z, 0.0) - x, x - max(att.z, 0.0)))) + W * dln(q.x - 1.28, 0.008) * step(abs(q.y - 0.42), 0.10); c += W * number(q - vec2(1.46, -0.02), abs(att.z) * 35.0, 2.0, 0.22) + A * number(q - vec2(1.50, -0.60), abs(att.w) * 100.0, 3.0, 0.24);
	} else if (k < 24.5) {                                // sea chart, north up
		float R = 1500.0; vec2 w = geo.xy + vec2(q.x, -q.y) * R; float h = sea_h(w), hx = sea_h(w + vec2(24.0, 0.0)), hy = sea_h(w + vec2(0.0, 24.0)); vec3 sea = h < -30.0 ? vec3(0.72, 0.84, 0.92) : (h < -10.0 ? vec3(0.50, 0.72, 0.90) : vec3(0.28, 0.55, 0.85)); c = h > 0.2 ? vec3(0.78, 0.62, 0.32) * (0.85 + 0.15 * clamp((h - hx) * 0.08 + 0.5, 0.0, 1.0)) : sea; float s = step(0.2, h); c *= 1.0 - 0.75 * max(abs(step(0.2, hx) - s), abs(step(0.2, hy) - s)); c *= 1.0 - 0.18 * max(dln(fract(w.x / 1000.0) - 0.5, 0.0035), dln(fract(w.y / 1000.0) - 0.5, 0.0035));
		vec2 e = vec2(q.x * cs + q.y * -sn, q.x * sn + q.y * cs); c = mix(c, vec3(0.05), dln(hull(e * 9.0) * 0.08, 0.010)); c = mix(c, vec3(0.75, 0.05, 0.05), dln(e.x, 0.006) * step(0.1, e.y) * step(e.y, 0.1 + att.y * 0.045)); c *= 0.62;
	} else if (k < 25.5) {                                // engines
		for (float i = -1.0; i < 2.0; i += 2.0) { vec2 a = q - vec2(i * 0.80, 0.20); float r = length(a), t = atan(a.x, a.y) / 2.4 * 0.5 + 0.5, e = clamp(0.18 + abs(att.w) * 0.72, 0.0, 1.0); c += (t < e ? (t > 0.90 ? vec3(1.0, 0.2, 0.05) : G) : vec3(0.05, 0.10, 0.10)) * dln(r - 0.50, 0.045) * step(0.0, t) * step(t, 1.0) + W * dln((fract(t * 10.0 + 0.5) - 0.5) * 0.24, 0.006) * step(0.56, r) * step(r, 0.62) * step(-0.02, t) * step(t, 1.02); c += W * number(a - vec2(0.30, -0.13), 620.0 + abs(att.w) * 1230.0 + i * 2.0, 4.0, 0.26); }
		for (float i = 0.0; i < 6.0; i += 1.0) { vec2 a = q - vec2(-1.30 + i * 0.52, -0.66); float v = clamp(0.42 + 0.10 * sin(i * 2.4) + 0.22 * abs(att.w) * (i < 3.0 ? 1.0 : 0.6), 0.0, 1.0); c += vec3(0.06, 0.10, 0.12) * fill(bx(a, vec2(0.18, 0.05))) + G * 0.9 * fill(bx(a - vec2(-0.18 + 0.18 * v, 0.0), vec2(0.18 * v, 0.05))); }
	} else {                                              // the whole region from above
		vec2 a = q - vec2(-0.55, 0.0); if (max(abs(a.x), abs(a.y)) < 0.93) { vec2 u = a * vec2(0.5, -0.5) / 0.93 + 0.5; float y = texture(w_macro_y, u).r; vec3 m = texture(w_macro_c, u).rgb; float co = m.r - 0.502, cg = m.g - 0.502, t = y - cg; c = pow(clamp(vec3(t + co, y + cg, t - co), 0.0, 1.0), vec3(1.5)) * 1.5; vec2 p = (world_uv(geo.xy) - 0.5) * vec2(2.0, -2.0) * 0.93, d = a - p; float r = length(d); c = mix(c, A, max(dln(r - 0.055 - 0.02 * sin(TIME * 4.0), 0.009), fill(r - 0.016))); }
		c += G * number(q - vec2(1.46, 0.30), abs(geo.x) * 0.01, 3.0, 0.24) + G * number(q - vec2(1.46, -0.22), abs(geo.y) * 0.01, 3.0, 0.24);
	}
	return c + W * T.r + C * T.g * 0.8;
}
