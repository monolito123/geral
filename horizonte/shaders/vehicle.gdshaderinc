// Cars, aircraft and ships. COLOR.rgb: sqrt(base colour), COLOR.a: baked occlusion; UV: roughness and kind of material (see tools/veh/common.py).
#define OWN_LIGHT
#include "city.gdshaderinc"
uniform vec3 paint1 : source_color = vec3(0.55, 0.02, 0.02);
uniform vec3 paint2 : source_color = vec3(0.12, 0.12, 0.13);
uniform float metallic1 = 0.6;                 // share of metal flakes in the paint
uniform vec4 lamps = vec4(0.0);                // headlights, brakes, left and right indicator
uniform float dirt = 0.10;
uniform vec2 low = vec2(0.0, 0.9);             // heights between which road dust fades out
uniform float cabin = 1.0;                     // brightness of what is behind the glass
uniform vec4 tint_mul = vec4(1.0);
#ifdef SHIP
uniform sampler2D decal : filter_linear_mipmap_anisotropic, repeat_disable;
#endif
uniform float inside = 0.0;                    // seen by the driver: lighter cabin
#ifdef DASH
#include "dash.gdshaderinc"
#endif
#ifdef SHIP
#include "bridge.gdshaderinc"
#endif
varying vec3 wp; varying vec3 wn; varying vec3 lp; varying vec3 ln; varying flat float kind; varying flat float rgh; varying vec4 col; varying float flake;
#ifdef MULTI
varying flat vec4 inst; varying flat vec2 pid; varying flat float py;
uniform sampler2D plates : filter_linear_mipmap_anisotropic, repeat_disable;      // letters and digits, tools/veh/plates.py
#endif
#ifdef PLANE
#include "plane.gdshaderinc"
#endif
uniform float tyre = 0.0;                      // radius of the wheel this material belongs to
// rain standing on paint and glass in beads: which way each one bulges
vec3 beads(vec3 p, vec3 nl, float px) {
	vec3 a = abs(nl); vec2 q = a.y > 0.55 ? p.xz : (a.x > a.z ? p.zy : p.xy), o = vec2(0.0); float m = 0.0;
	for (int k = 0; k < 2; k++) {
		float w = k == 0 ? 0.017 : 0.0085; vec2 g = q / w + float(k) * 0.37, c = floor(g); uvec2 u = uvec2(ivec2(c) + 8192); uint h = pcg(u.x * 7919u + pcg(u.y * 104729u + uint(k))); if (rnd(h, 1u) > 0.62) continue;
		float r = 0.16 + 0.24 * rnd(h, 2u), v = clamp(r * w / px * 1.4, 0.0, 1.0); vec2 d = (g - c - r - 0.02 - (0.96 - 2.0 * r) * vec2(rnd(h, 3u), rnd(h, 4u))) / r; if (dot(d, d) < 1.0 && v > m) { m = v; o = d * v; }
	}
	return a.y > 0.55 ? vec3(o.x, 0.0, o.y) : (a.x > a.z ? vec3(0.0, o.y, o.x) : vec3(o, 0.0));
}
// tread and side wall of a tyre: q from the hub, x along the axle; returns brightness and height
vec2 tread(vec3 q, float R, float px) {
	float r = length(q.yz), s = atan(q.z, q.y) * R, f9 = clamp(0.0065 / px - 0.35, 0.0, 1.0), f4 = clamp(0.0032 / px - 0.35, 0.0, 1.0);
	if (r > R * 0.955) { float x = q.x, g = smoothstep(0.0052, 0.0034, abs(abs(x) - 0.026)) + smoothstep(0.0048, 0.0030, abs(abs(x) - 0.070)), l = abs(fract((s + abs(x) * 0.62) / 0.034) - 0.5) * 0.034, t = smoothstep(0.0028, 0.0012, l) * step(0.026, abs(x)), sh = smoothstep(0.0042, 0.0026, abs(fract(s / 0.034 + 0.2) - 0.5) * 0.034) * step(0.076, abs(x)); g = clamp(g, 0.0, 1.0) * f9; t = max(t * f4, sh * f9); return vec2(1.0 - 0.72 * max(g, t), -max(g, t)); }
	float e = r / R, rib = sin(s / R * 180.0) * smoothstep(0.90, 0.92, e) * smoothstep(0.955, 0.94, e), ring = smoothstep(0.005, 0.0, abs(e - 0.895)) + smoothstep(0.005, 0.0, abs(e - 0.80)); return vec2(1.0 + (0.22 * rib + 0.35 * ring) * f4, (0.5 * rib + ring) * f4);
}
void light() {
	float v = LIGHT_IS_DIRECTIONAL ? sunv : 1.0, nl = dot(NORMAL, LIGHT); if (nl <= 0.0) { DIFFUSE_LIGHT += vec3(0.0); }
	else {
		vec3 irr = LIGHT_COLOR * ATTENUATION * v * nl, h = normalize(VIEW + LIGHT); DIFFUSE_LIGHT += irr * 0.31830989; float nh = max(dot(NORMAL, h), 0.0), nv = max(dot(NORMAL, VIEW), 1e-3), s = 1.0 - nh * nh, u = 1.0 - max(dot(LIGHT, h), 0.0), u2 = u * u, fr = u2 * u2 * u;
		float a = max(ROUGHNESS * ROUGHNESS, 0.0025), k = a / (s + nh * nh * a * a), D = k * k * 0.31830989, V = 0.5 / mix(2.0 * nl * nv, nl + nv, a); vec3 F0 = mix(vec3(f0_v), ALBEDO, METALLIC);
		vec3 S = D * V * (F0 + (min(50.0 * F0.g, 1.0) - F0) * fr);
		if (flake > 0.0) { a = 0.13; k = a / (s + nh * nh * a * a); S += k * k * 0.31830989 * 0.5 / mix(2.0 * nl * nv, nl + nv, a) * (ALBEDO * 1.6 + 0.02) * flake; }
		SPECULAR_LIGHT += min(irr * S, vec3(4.0));
	}
}
void vertex() {
	lp = VERTEX; ln = NORMAL; wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize(mat3(MODEL_MATRIX) * NORMAL); rgh = UV.x; kind = floor(UV.y + 0.5); col = vec4(COLOR.rgb * COLOR.rgb, COLOR.a);
#ifdef MULTI
	py = UV2.y; { float c = INSTANCE_CUSTOM.x, sn = floor(c / 262144.0); c -= sn * 262144.0; pid = vec2(sn * 1.37 + 0.31, fract(c * 0.00371) * 97.0); float b = floor(c / 4096.0), g = floor((c - b * 4096.0) / 64.0); vec3 k = vec3(c - b * 4096.0 - g * 64.0, g, b) / 63.0; inst = vec4(k * k, INSTANCE_CUSTOM.w); }
	if (abs(UV2.x) > 0.2) { rgh = min(rgh, 0.86);                   // wheels turn about the centre stored in UV2: z, and x in centimetres with the radius as fraction
		float y = abs(UV2.y), xc = sign(UV2.y) * floor(y) * 0.01, r = fract(y), a = -INSTANCE_CUSTOM.y, ca = cos(a), sa = sin(a), st = UV2.x < 0.0 ? -INSTANCE_CUSTOM.z : 0.0, cs = cos(st), ss = sin(st); mat3 M = mat3(vec3(cs, 0.0, -ss), vec3(0.0, 1.0, 0.0), vec3(ss, 0.0, cs)) * mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, ca, sa), vec3(0.0, -sa, ca));
		vec3 o = vec3(xc, r, UV2.x); VERTEX = o + M * (VERTEX - o); NORMAL = M * NORMAL; wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
	}
#endif
}
void fragment() {
	vec3 N = normalize(wn), n = N, V = normalize(CAMERA_POSITION_WORLD - wp), alb = col.rgb, em = vec3(0.0); float dist = distance(CAMERA_POSITION_WORLD, wp), rough = rgh, metal = 0.0, ao = col.a, nv = max(dot(N, V), 0.0); flake = 0.0; f0_v = 0.04;
#ifdef MULTI
	vec3 P1 = inst.rgb; float lb = floor(inst.a + 0.5); vec4 LP = vec4(floor(lb / 8.0) * 0.1, mod(lb, 2.0), mod(floor(lb / 2.0), 2.0), mod(floor(lb / 4.0), 2.0)); float M1 = 0.55 * (1.0 - smoothstep(0.45, 0.70, min(P1.r, min(P1.g, P1.b))));
#else
	vec3 P1 = paint1; vec4 LP = lamps; float M1 = metallic1;
#endif
	vec4 d1 = texture(w_detail, lp.zy * 0.31 + lp.x * 0.17); float up = smoothstep(low.x, low.y, lp.y);
	float dust = clamp(dirt * (1.25 - up) * (0.35 + 1.1 * d1.r) - 0.05, 0.0, 0.85) * step(kind, 8.5);
	if (kind == 1.0) { alb = P1 * mix(0.62, 1.12, nv * nv); flake = M1; rough = 0.075; f0_v = 0.045; if (dist < 7.0) { float s = h21(floor(lp.zy * 900.0) + floor(lp.x * 900.0) * 7.0); alb *= 1.0 + M1 * (s - 0.5) * 0.35 * (1.0 - smoothstep(2.0, 7.0, dist)); } }
	else if (kind == 2.0) { alb = paint2 * mix(0.7, 1.1, nv); flake = 0.35; rough = 0.16; }
	else if (kind == 3.0) metal = 1.0;
	else if (kind == 4.0) { em = vec3(1.0, 0.94, 0.84) * LP.x * (LAMP.r * 90.0 * night + 0.55 * (1.0 - night)); rough = 0.05; f0_v = 0.06; }
	else if (kind == 5.0) { em = vec3(1.0, 0.03, 0.02) * (LP.y * (LAMP.r * 60.0 * night + 0.6 * (1.0 - night)) + min(LP.x, 1.0) * LAMP.r * 9.0 * night); rough = 0.12; }
	else if (kind == 6.0) { float b = lp.x < 0.0 ? LP.z : LP.w; em = vec3(1.0, 0.35, 0.02) * b * (LAMP.r * 45.0 * night + 0.6 * (1.0 - night)); rough = 0.15; }
	else if (kind == 7.0) { em = col.rgb * (LAMP.r * 5.0 * night + 0.10 * (1.0 - night)); alb = vec3(0.01); }
	else if (kind == 8.0) { alb *= 0.8 + 0.5 * d1.g; f0_v = 0.03;
#ifdef MULTI
		if (abs(UV2.x) > 0.2 && dist < 14.0) { float yy = abs(UV2.y); alb *= tread(lp - vec3(sign(UV2.y) * floor(yy + 0.001) * 0.01, fract(yy), UV2.x), fract(yy), 2.0 * dist / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]))).x; }
#else
		if (tyre > 0.0 && dist < 14.0) { vec2 td = tread(lp, tyre, 2.0 * dist / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]))); alb *= td.x; }
#endif
#ifdef MULTI
		if (abs(rgh - 0.90) < 0.012) { float px = 2.0 * dist / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1])), c = smoothstep(0.25, 1.3, 0.0075 / px); alb = mix(P1 * 0.72, alb, c); rough = mix(0.10, rough, c); }        // panel gaps thinner than a pixel melt into the paint
#endif
	}
	else if (kind == 9.0) { metal = 1.0; rough = 0.03; }
	else if (kind == 10.0) { vec4 t = texture(w_detail, lp.zy * 9.0 + lp.x * 5.0); alb *= 0.8 + 0.4 * t.r; rough = clamp(rough + (t.g - 0.5) * 0.25, 0.2, 1.0); alb *= cabin;
		if (dist < 2.0) { vec3 an = abs(ln); vec2 q = an.y > 0.6 ? lp.xz : (an.x > an.z ? lp.zy : lp.xy); q *= 260.0; vec2 c = floor(q), f = q - c; float d0 = 9.0, d2 = 9.0; for (int i = 0; i < 9; i++) { vec2 o = vec2(float(i % 3 - 1), float(i / 3 - 1)); uvec2 u = uvec2(ivec2(c + o) + 32768); uint h = pcg(u.x * 7919u + pcg(u.y)); vec2 g = o + 0.15 + 0.7 * vec2(rnd(h, 1u), rnd(h, 2u)) - f; float e = dot(g, g); if (e < d0) { d2 = d0; d0 = e; } else if (e < d2) d2 = e; }
			float k = smoothstep(0.05, 0.28, sqrt(d2) - sqrt(d0)), fd = 1.0 - smoothstep(0.7, 2.0, dist); alb *= mix(1.0, 0.62 + 0.42 * k, fd); rough = mix(rough, mix(0.75, rough - 0.06, k), fd); } }        // the grain of leather
	else if (kind == 11.0) {
#ifdef CANOPY
		if (inside > 0.5) discard;
#endif
		rough = 0.03; f0_v = 0.05; }
#ifdef MULTI
	else if (kind == 12.0) {                                        // number plate: three letters, a digit, a letter, two digits
		bool back = ln.z > 0.0; vec2 q = vec2(back ? lp.x : -lp.x, lp.y - py), g = max(fwidth(q), vec2(1e-5)); float x = (q.x + 0.207) / 0.0645, i = floor(x), f = x - i, h = h21(pid + i * 7.31), ch = i < 2.5 || abs(i - 4.0) < 0.5 ? floor(h * 25.99) : 26.0 + floor(h * 9.99);
		float ink = 0.0; if (abs(ln.z) > 0.6 && i >= 0.0 && i < 7.0) { vec2 u = vec2((f - 0.5) * 1.16 + 0.5, 0.5 - q.y / 0.080); if (abs(u.x - 0.5) < 0.47 && abs(u.y - 0.5) < 0.5) ink = textureLod(plates, vec2((ch + u.x) / 36.0, u.y), log2(max(max(g.x / 0.0556 * 32.0, g.y / 0.080 * 64.0), 1.0))).r; }
		float rim = smoothstep(0.0, 0.002 + g.x, max(abs(q.x) - 0.254, abs(q.y) - 0.049)) * step(max(abs(q.x) - 0.257, abs(q.y) - 0.052), 0.0), band = smoothstep(g.x, 0.0, q.x + 0.216); alb = mix(vec3(0.66, 0.665, 0.64), vec3(0.02, 0.05, 0.24), band); alb = mix(alb, vec3(0.012, 0.012, 0.016), max(ink, rim * 0.8)) * mix(1.0, 0.80, dust); rough = 0.35;
		if (LP.x > 0.05 && back) em = alb * LAMP * 10.0 * night;
	}
#endif
	else if (kind == 13.0) { vec2 q = lp.xz; float w = 0.115, i = floor(q.x / w), f = abs(fract(q.x / w) - 0.5) * w; vec4 g = texture(w_detail, vec2(q.y * 0.23 + i * 0.37, q.x * 6.0)); alb *= (0.75 + 0.45 * h11(i + 3.0)) * (0.78 + 0.45 * g.r); float se = smoothstep(w * 0.5 - 0.006, w * 0.5 - 0.003, f); alb = mix(alb, vec3(0.012), se * step(0.7, abs(ln.y))); rough = mix(0.62, 0.28, wet); }
	else if (kind == 14.0) { alb = P1 * (0.94 + 0.10 * d1.r); rough = 0.22; f0_v = 0.045; }        // gloss enamel, no flakes
#ifdef DASH
	if (kind == 7.0 && col.r > 0.7 && col.g < 0.45 && col.b < 0.1) { alb = vec3(0.004); em = car_dash(lp) * (LAMP.r * 16.0 * night + 0.42 * (1.0 - night)); rough = 0.08; }
	else if (kind >= 22.0) { alb = vec3(0.004); em = jet_screen(lp, kind) * (LAMP.r * 13.0 * night + 0.42 * (1.0 - night)); rough = 0.10; }
#endif
#ifdef PLANE
	if (kind == 5.0) em = vec3(1.0, 0.02, 0.01) * beacon * (LAMP.r * 120.0 * night + 1.2 * (1.0 - night)); if (kind == 18.0) em = (col.r > col.g ? vec3(1.0, 0.02, 0.01) : vec3(0.02, 1.0, 0.15)) * LAMP.r * 70.0 * night;
	if (kind == 11.0) em = vec3(1.0, 0.95, 0.85) * lamps.x * (LAMP.r * 120.0 * night + 0.8 * (1.0 - night));
	if (kind >= 15.0 && kind <= 19.0 && kind != 18.0) skin(lp + part_at, N, dist, d1, alb, rough, em, ao);
#endif
#if defined(SHIP) || defined(MULTI)
	if (kind == 21.0) { em = col.rgb * LAMP * 26.0 * night; alb = col.rgb * 0.8; }
#endif
#ifdef SHIP
	// the wheelhouse: light that comes in through the panes and goes from wall to wall
	float room = all(lessThan(abs(lp - vec3(0.0, 5.49, -6.3)), vec3(3.32, 1.14, 2.10))) && dot(ln, vec3(0.0, 5.5, -6.0) - lp) > 0.0 && kind != 20.0 ? 1.0 : 0.0; vec3 indoor = vec3(0.0);
	if (room > 0.5) { indoor = (sky_at(vec3(0.0, 1.0, 0.0), wp.y) * 0.13 + sky_at(vec3(V.z, 0.08, -V.x), wp.y) * 0.21 + sky_at(vec3(-V.z, 0.08, V.x), wp.y) * 0.21 + sun_rad * max(sun_dir.y, 0.0) * 0.07) * (0.75 - 0.25 * N.y) + LAMP * 0.10 * night; if (kind == 21.0) em *= 0.12; if (kind >= 22.0) { alb = vec3(0.004); em = bridge_screen(lp, kind) * (LAMP.r * 9.0 * night + 0.42 * (1.0 - night)); rough = 0.10; } em += (metal > 0.5 ? alb * 0.8 : alb) * indoor * mix(0.40, 1.0, ao); }
	if (kind == 20.0) {
		float f = max(fwidth(lp.y), 1e-4), y = lp.y; alb = P1 * (0.92 + 0.12 * d1.r); rough = 0.10; f0_v = 0.05; alb = mix(alb, vec3(0.62), clamp((0.10 - abs(y - 0.20)) / f + 0.5, 0.0, 1.0)); alb = mix(alb, vec3(0.20, 0.022, 0.018) * (0.7 + 0.5 * d1.g), clamp((0.02 - y) / f + 0.5, 0.0, 1.0)); if (y < 0.0) rough = 0.6;
		vec2 t = vec2(-1.0); float c = 0.0; if (lp.z < -12.0 && abs(ln.x) > 0.3) { t = vec2((lp.z + 17.2) / 4.6, (4.05 - y) / 0.62); if (lp.x < 0.0) t.x = 1.0 - t.x; t.x = 1.0 - t.x; } else if (lp.z > 19.15 && ln.z > 0.5) { t = vec2(lp.x / 3.6 + 0.5, (2.05 - y) / 0.5); if (y < 1.52) { t = vec2(lp.x / 1.7 + 0.5, (1.42 - y) / 0.27); c = 1.0; } }
		if (all(greaterThan(t, vec2(0.0))) && all(lessThan(t, vec2(1.0)))) { vec2 q = texture(decal, t).rg; alb = mix(alb, vec3(0.75, 0.74, 0.70), c < 0.5 ? q.r : q.g); }
		alb *= 1.0 - 0.18 * smoothstep(0.55, 0.8, texture(w_detail, vec2(lp.z * 0.35, lp.y * 0.03)).g) * smoothstep(0.0, 1.5, y);
	}
#endif
	if (kind <= 1.0 || kind == 2.0 || kind == 14.0) alb *= tint_mul.rgb;
	if (dust > 0.0) { alb = mix(alb, vec3(0.17, 0.14, 0.11), dust); rough = mix(rough, 0.85, min(dust * 1.6, 1.0)); flake *= 1.0 - dust; metal *= 1.0 - dust; }
	vec3 Nr = N; if (wet > 0.3 && dist < 8.0 && (kind <= 2.0 || kind == 11.0 || kind == 14.0) && inside < 0.5) { vec3 b = mat3(MODEL_MATRIX) * beads(lp, ln, 2.0 * dist / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]))); if (dot(b, b) > 1e-4) { Nr = normalize(N + b * 0.8); n = Nr; rough = min(rough, 0.06); alb *= 0.85; } }
	float ao0 = ao; ao = mix(ao, 0.26 + 0.74 * ao, inside);
	float open = city_open(wp + N * 1.2), sun = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); if (sun > 0.01 && dist > SHADOW_END * 0.6) sun *= mix(1.0, city_sun(wp + N * 1.5, 5.0, 5), smoothstep(SHADOW_END * 0.6, SHADOW_END * 0.85, dist));
	// dark land and buildings around the horizon, which the sky map does not know
	vec4 m = across(reflect(-V, Nr), wp, open); RADIANCE = vec4(m.rgb, (1.0 - m.a) * (1.0 - 0.5 * rough));
#ifdef SHIP
	if (room > 0.5) RADIANCE = vec4(indoor * 1.2, 0.82);
#endif
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = alb * tt; ROUGHNESS = max(rough, 0.03); METALLIC = metal; SPECULAR = 0.5; AO = ao * mix(open, 1.0, 0.25); AO_LIGHT_AFFECT = 0.0; EMISSION = (em + (metal > 0.5 ? alb * 0.5 : alb) * lamplight(wp, N) * ao) * tt; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = sun * mix(smoothstep(0.0, 0.25, ao0), 1.0, inside); trans_k = 0.0;
}
