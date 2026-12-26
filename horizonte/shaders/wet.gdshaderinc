// Rain on hard ground, drawn over the finished surface (src/wet.gd): what the film of water and the puddles mirror - followed through the picture itself -,
// the streaks of lamps and headlights and the rings of the drops. Needs city.gdshaderinc. SSR is switched on from quality 2.
#ifdef SSR
uniform sampler2D scr : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D dep : hint_depth_texture, filter_nearest, repeat_disable;
#endif
uniform int steps = 16; uniform float rain = 0.0;
uniform int ln = 0; uniform vec4 lp[28]; uniform vec4 lc[28];                       // lights: place, colour and strength (radiant intensity)

// slope of the rings on standing water, z: 1 where a drop has just hit
vec3 rings(vec2 p, float f) {
	vec3 s = vec3(0.0); if (rain < 0.02 || f > 0.03) return s; float fine = 1.0 - smoothstep(0.012, 0.03, f);
	for (int l = 0; l < 3; l++) {
		vec2 q = p * (2.6 + 1.3 * float(l)) + float(l) * 0.37, id = floor(q); float h = h21(id + float(l) * 19.0), tm = TIME * (1.1 + 0.6 * h) + h * 9.0, n = floor(tm), ph = tm - n; if (h21(id * 1.7 + n) > rain) continue;
		vec2 o = vec2(h21(id + n * 3.1), h21(id.yx + n * 5.3)) * 0.4 + 0.3, d = q - id - o; float r = length(d), w = ph * 0.34, e = (r - w) * 15.0; s.xy += d / max(r, 1e-3) * sin((r - w) * 62.0) * exp(-e * e) * (1.0 - ph) * (1.0 - ph) * 0.5; s.z = max(s.z, smoothstep(0.05, 0.01, r) * step(ph, 0.10));
	}
	return s * fine;
}
#ifdef SSR
// The ray o + R t (camera space) against the depth of the picture. rgb: what it meets, smeared up and down by sp (a rough film draws long streaks); a: distance, -1 if it leaves the picture
vec4 follow(vec3 o, vec3 nv, vec3 R, mat4 pm, vec2 iz, float j, float sp, float rows) {
	vec4 c0 = pm * vec4(o, 1.0), c1 = pm * vec4(R, 0.0); float t0 = clamp(-o.z * 0.02, 0.10, 3.0), g = pow(240.0 / t0, 1.0 / float(steps)), t = t0 * pow(g, j), pt = 0.0;
	for (int i = 0; i < steps; i++) {
		vec4 c = c0 + c1 * t; vec2 u = c.xy / c.w * 0.5 + 0.5; if (c.w < 0.05 || u.x < 0.0 || u.x > 1.0 || u.y < 0.0 || u.y > 1.0) break;
		float raw = textureLod(dep, u, 0.0).r, zd = 1.0 / (raw * iz.x + iz.y), dz = c.w - zd; bool hit = raw > 0.0 && dz > 0.02 && dz < 0.5 + (t - pt) * 1.2 + c.w * 0.004;
		if (hit) { vec2 ts = vec2(textureSize(dep, 0)), uc = (floor(u * ts) + 0.5) / ts * 2.0 - 1.0; hit = dot(vec3(uc.x / pm[0][0], uc.y / pm[1][1], -1.0) * zd - o, nv) > 0.05; }      // not the ground itself, of which one pixel can span metres
		if (hit) {
			float a = pt, b = t; for (int k = 0; k < 5; k++) { float m = (a + b) * 0.5; c = c0 + c1 * m; float r2 = textureLod(dep, c.xy / c.w * 0.5 + 0.5, 0.0).r; if (r2 > 0.0 && c.w > 1.0 / (r2 * iz.x + iz.y)) b = m; else a = m; }
			c = c0 + c1 * b; u = c.xy / c.w * 0.5 + 0.5; float y = sp * b / (b - o.z) * abs(pm[1][1]) * 0.5, lod = clamp(log2(max(y * rows / 4.0, 1.0)), 0.0, 5.0), w = 0.0; vec3 s = vec3(0.0);
			for (int k = 0; k < 6; k++) { float q = (float(k) + j) / 3.0 - 1.0, e = exp(-2.2 * q * q); vec2 v = u + vec2((fract(j * 7.0 + float(k) * 0.618) - 0.5) * y * 0.10, q * y); e *= step(0.0, min(v.y, 1.0 - v.y)); s += min(textureLod(scr, v, lod).rgb, vec3(30.0)) * e; w += e; }
			return vec4(s / max(w, 1e-3), b);
		}
		pt = t; t *= g;
	}
	return vec4(0.0, 0.0, 0.0, -1.0);
}
#endif
// a lamp in a rough film: GGX with the normal n; a: roughness squared
float glint(vec3 L, vec3 V, vec3 n, float a) {
	float r2 = dot(L, L); vec3 l = L * inversesqrt(r2), h = normalize(l + V); float nh = max(dot(n, h), 0.0), nl = max(dot(n, l), 0.0), nv = max(dot(n, V), 0.01), k = a / (1.0 - nh * nh + nh * nh * a * a), u = 1.0 - max(dot(l, h), 0.0), u2 = u * u;
	return min(k * k * 0.31830989, 400.0) * 0.5 / mix(2.0 * nl * nv, nl + nv, a) * (0.02 + 0.98 * u2 * u2 * u) * nl / r2;
}
// town: houses stand across the street; film: share of the ground under a film of water, pud: standing water, tn: slope of the ground under the film. Returns what has to be laid over the ground
vec4 soak(bool town, vec3 wp, vec3 rel, vec3 n0, vec2 tn, float film, float pud, float f, float open, vec2 px, vec3 vo, mat4 pm, mat4 vm, vec2 iz, float rows) {
	float dist = length(rel), j = fract(52.9829189 * fract(dot(px, vec2(0.06711056, 0.00583715))) + floor(TIME * 60.0) * 0.618034); vec3 V = -rel / dist, dr = rings(wp.xz, f), n = normalize(n0 + vec3(tn.x, 0.0, tn.y) * film * (1.0 - pud) * 0.22 + vec3(dr.x, 0.0, dr.y) * mix(0.10 * film, 0.9, pud));
	n = normalize(n + V * max(0.015 - dot(n, V), 0.0)); float nv = max(dot(n, V), 0.0), F = 0.02 + 0.98 * pow(1.0 - nv, 5.0), k = mix(0.62 * film, 1.0, pud), a = mix(0.085, 0.012, pud);
	float j2 = fract(j * 13.7 + 0.31), sm = 1.0 - pud; vec3 side = normalize(vec3(V.z, 0.0, -V.x) + 1e-5), R = reflect(-V, normalize(n + (side * (j2 - 0.5) * 0.030 + normalize(vec3(V.x, 0.0, V.z) + 1e-5) * (j - 0.5) * 0.085) * sm + side * (j2 - 0.5) * 0.006)); R.y = max(R.y, 0.006); R = normalize(R);
	vec3 c = vec3(0.0); float far = 1e4;
#ifdef SSR
	float lost = smoothstep(town ? 90.0 : 50.0, town ? 200.0 : 120.0, dist); vec4 m = lost < 1.0 ? follow(vo, mat3(vm) * n0, mat3(vm) * R, pm, iz, j, mix(0.17, 0.012, pud), rows) : vec4(0.0); if (m.a > 0.0) far = m.a; else lost = 1.0;
	if (lost > 0.0)
#endif
	c = town ? mirror(R, wp, open) : sky_at(vec3(R.x, max(R.y, 0.03), R.z), wp.y);
#ifdef SSR
	c = mix(m.rgb, c, lost);
#endif
	float al = F * k; vec3 s = c * al;
	for (int i = 0; i < ln; i++) { vec3 L = lp[i].xyz - wp; if (dot(L.xz, V.xz) > 0.0 || L.y < 0.02) continue; float g = glint(L, V, n, a); if (g > 1e-7) s += lc[i].rgb * g * k * mix(0.45, 1.0, smoothstep(0.25, 0.80, far / length(L))); }
	s += (sky_at(vec3(0.0, 1.0, 0.0), wp.y) * 0.35 + 0.02 * sun_rad) * dr.z * film; al = clamp(al + 0.3 * dr.z * film, 0.004, 1.0); return vec4(s / al, al);
}
