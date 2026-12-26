// Sea and lakes. Included by ocean.gdshader (plain) and ocean_mirror.gdshader (reflects what is on the screen, too).
#include "atmos.gdshaderinc"
global uniform sampler2D w_height : filter_nearest, repeat_disable;
global uniform sampler2D w_normal : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform sampler2D w_macro_y : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform sampler2D w_macro_c : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_veg : filter_linear_mipmap, repeat_disable;
global uniform float loop_time;
uniform sampler3D disp0 : filter_linear_mipmap, repeat_enable;
uniform sampler3D disp1 : filter_linear_mipmap, repeat_enable;
uniform sampler3D slope0 : filter_linear_mipmap, repeat_enable;
uniform sampler3D slope1 : filter_linear_mipmap, repeat_enable;
uniform sampler3D slope2 : filter_linear_mipmap, repeat_enable;
uniform sampler2D sea_tex : filter_linear, repeat_disable;      // r exposure, g distance to the shore
uniform sampler2D low_h : filter_linear, repeat_disable;
uniform sampler2D foam_tex : filter_linear_mipmap, repeat_enable;
uniform int reflect_steps = 12;
uniform bool lake = false;
uniform float sea = 1.0;                      // state of the sea: 1 a fresh breeze, 1.75 a storm
instance uniform vec3 water : source_color = vec3(0.151, 0.293, 0.280);      // colour of the shallows
uniform vec4 wake[16];                        // path of the stern: xz, age in seconds, strength
uniform vec4 boat;                            // ship: xz and heading
uniform vec4 boat_k = vec4(0.0, 18.6, 20.0, 4.0);   // speed 0..1, bow, stern, half beam
uniform vec4 wake_box;
varying vec3 wp; varying vec2 base; varying float amp; varying float crest; varying float lit;

float hraw(ivec2 t) { vec2 v = texelFetch(w_height, clamp(t, ivec2(0), ivec2(4095)), 0).rg; return v.r * 255.0 + v.g * 65280.0; }
float ground(vec2 xz) { vec2 g = xz / 8.0 + 2048.0; ivec2 i = ivec2(floor(g)); vec2 f = g - vec2(i); return mix(mix(hraw(i), hraw(i + ivec2(1, 0)), f.x), mix(hraw(i + ivec2(0, 1)), hraw(i + ivec2(1, 1)), f.x), f.y) * (2816.0 / 65535.0) - 256.0; }
void vertex() {
	vec2 p = VERTEX.xz; vec2 r = p - CAMERA_POSITION_WORLD.xz; float d = length(r), sp = lake ? 8.0 : max(d * 0.035, 0.3);
	float ex = lake ? 0.0 : textureLod(sea_tex, (p + 16384.0) / 32768.0, 0.0).r; if (abs(p.x) > 16300.0 || abs(p.y) > 16300.0) ex = 1.0;
	amp = lake ? 0.05 : mix(0.10, 1.0, ex); base = p;
	float fade = 1.0 - smoothstep(1800.0, 5200.0, d); vec3 o = vec3(0.0); lit = 1.0;
	if (fade > 0.0) {
		o = textureLod(disp0, vec3(p / 251.0, loop_time / 24.0), max(log2(sp / 1.96), 0.0)).xyz * amp * sea;
		if (d < 260.0) o += textureLod(disp1, vec3(p / 47.0, loop_time / 12.0), max(log2(sp / 0.367), 0.0)).xyz * mix(0.35, 1.0, amp) * (0.4 + 0.6 * sea) * (1.0 - smoothstep(160.0, 260.0, d));
		o *= fade;
	}
	crest = o.y; VERTEX += o; wp = VERTEX; NORMAL = vec3(0.0, 1.0, 0.0);
	lit = terrain_sun(world_uv(p)) * clouds_sun(wp);
}
vec3 to_lin(vec3 c) { return pow(max(c, vec3(0.0)), vec3(2.2)); }
#ifdef MIRROR
uniform sampler2D scr : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D dep : hint_depth_texture, filter_nearest, repeat_disable;
/* What the picture itself shows of the far shore, of ships and houses: the mirrored ray is followed through the depth buffer. */
vec4 mirror(vec3 o, vec3 R, mat4 vp, vec2 iz, float dist, float j) {
	vec4 c0 = vp * vec4(o, 1.0), c1 = vp * vec4(R, 0.0); float t0 = clamp(dist * 0.03, 0.7, 60.0), g = pow(6000.0 / t0, 1.0 / 22.0), t = t0 * pow(g, j), pt = 0.0;
	for (int i = 0; i < 22; i++) {
		vec4 c = c0 + c1 * t; vec2 u = c.xy / c.w * 0.5 + 0.5; if (c.w <= 0.0 || u.x < 0.0 || u.x > 1.0 || u.y < 0.0 || u.y > 1.0) return vec4(0.0);
		float raw = textureLod(dep, u, 0.0).r, dz = c.w - 1.0 / (raw * iz.x + iz.y);
		if (raw > 0.0 && dz > 0.0 && dz < 0.8 + (t - pt) * 1.1 + c.w * 0.004) {
			float a = pt, b = t; for (int k = 0; k < 6; k++) { float m = (a + b) * 0.5; c = c0 + c1 * m; float r2 = textureLod(dep, c.xy / c.w * 0.5 + 0.5, 0.0).r; if (r2 > 0.0 && c.w > 1.0 / (r2 * iz.x + iz.y)) b = m; else a = m; }
			// a surface really met lies right at the ray; far off it the ray only slipped behind an edge and goes on
			c = c0 + c1 * b; u = c.xy / c.w * 0.5 + 0.5; float r3 = textureLod(dep, u, 0.0).r, off = c.w - 1.0 / (max(r3, 1e-7) * iz.x + iz.y), tol = 0.3 + (b - a) * 1.5 + min(c.w * 0.06, 6.0);      // crowns of trees are some metres deep
			if (r3 > 0.0 && off < tol * 2.5) { vec2 e = min(u, 1.0 - u); return vec4(min(textureLod(scr, u, 0.0).rgb, vec3(40.0)), smoothstep(0.0, 0.07, min(e.x, e.y * 1.4)) * (1.0 - smoothstep(tol, tol * 2.5, off))); }
		}
		pt = t; t *= g;
	}
	return vec4(0.0);
}
#endif
void fragment() {
	vec3 cam = CAMERA_POSITION_WORLD, V = normalize(cam - wp); float dist = distance(cam, wp);
	float e = mix(0.45, 1.0, amp);
	vec2 s0 = (texture(slope0, vec3(base / 251.0, loop_time / 24.0)).rg * 2.0 - 1.0) * 0.55 * amp * sea;
	vec2 s1 = (texture(slope1, vec3(base / 47.0, loop_time / 12.0)).rg * 2.0 - 1.0) * 0.60 * e;
	vec2 s2 = (texture(slope2, vec3(base / 9.1, loop_time / 5.0)).rg * 2.0 - 1.0) * 0.70 * e;
	float gust = textureLod(cloud_shadow, base / 2300.0 + loop_time * 0.0 + 0.2, 0.0).g * 0.6 + textureLod(cloud_shadow, base / 640.0, 0.0).r * 0.4;
	float g2 = mix(0.55, 1.35, smoothstep(0.25, 0.75, gust)) * (0.55 + 0.45 * sea); s1 *= g2; s2 *= g2;
	float wk = 0.0; vec2 ws = vec2(0.0);
	if (boat_k.x > 0.01 && all(greaterThan(wp.xz, wake_box.xy)) && all(lessThan(wp.xz, wake_box.zw))) {
		for (int i = 0; i < 15; i++) {
			vec4 a = wake[i], b = wake[i + 1]; vec2 ab = b.xy - a.xy; float L2 = dot(ab, ab); if (L2 < 0.04 || max(a.w, b.w) <= 0.0) continue; float t = dot(wp.xz - a.xy, ab) / L2; if (t < 0.0 || t > 1.0) continue;
			float d = length(wp.xz - a.xy - ab * t), age = mix(a.z, b.z, t), w = boat_k.w * 0.55 + age * 0.42; wk = max(wk, smoothstep(w, w * 0.25, d) * exp(-age / 16.0) * mix(a.w, b.w, t));
		}
		vec2 q = wp.xz - boat.xy, f = boat.zw, sd = vec2(-f.y, f.x); float al = dot(q, f), la = dot(q, sd), x = boat_k.y - al, hb = boat_k.w * sqrt(clamp(1.0 - pow(max(al, 0.0) / boat_k.y, 2.2), 0.0, 1.0)), dl = abs(la) - hb;
		if (x > -1.0 && al > -boat_k.z) wk = max(wk, boat_k.x * exp(-max(dl, 0.0) / (0.35 + boat_k.x * 1.1 + x * 0.035)) * (0.55 + 0.6 * exp(-x * 0.16)));
		if (x > 0.0 && x < 170.0) { float arm = abs(la) - x * 0.33 - 0.6, g = exp(-arm * arm / (2.0 + x * 0.10)) * exp(-x / 70.0) * boat_k.x; vec2 dir = normalize(f * 0.82 + sd * sign(la) * 0.57); float ph = dot(q, dir) * TAU / (3.0 + 9.0 * boat_k.x); ws = dir * cos(ph) * g * 0.42; wk = max(wk, smoothstep(0.35, 1.0, sin(ph)) * g * 0.8 * exp(-x / 30.0)); }
		s1 *= 1.0 - 0.6 * min(wk, 1.0);
	}
	vec2 s = s0 + s1 + s2 + ws; float lost = smoothstep(20.0, 900.0, dist);             // slopes too small to see become roughness
	vec3 n = normalize(vec3(-s.x, 1.0, -s.y)); float nv = max(dot(n, V), 0.02);
	n = normalize(n + V * max(0.03 - dot(n, V), 0.0));
	float gh = dist < 6000.0 ? ground(wp.xz) : texture(low_h, world_uv(wp.xz)).r; if (abs(wp.x) > 16350.0 || abs(wp.z) > 16350.0) gh = -180.0;
	float depth = max(wp.y - gh, 0.0);
	// body colour: clear cold water over a pale scatter, greener and brighter near land
	float shal = exp(-depth * 0.10); vec3 deep = vec3(0.0035, 0.0150, 0.0220), near_c = water; vec3 body = mix(deep, near_c, shal * 0.8 + 0.12 * (1.0 - amp));
	vec3 L = sun_dir; float back = pow(max(dot(-V, normalize(L * vec3(1.0, 0.25, 1.0))), 0.0), 3.0);
	body += vec3(0.010, 0.050, 0.040) * max(crest, 0.0) * back * 1.6 * amp;
	// foam: folding crests and the wash along the beach
	float foam = 0.0; float ft = texture(foam_tex, base / 13.0 + s1 * 0.12).r * 0.55 + texture(foam_tex, base / 3.7 - s2 * 0.05).r * 0.45;
	if (!lake) {
		// crests that fold over break; what they leave behind lies on the water for a while, drawn out by the wind when it blows hard
		float s_ = sqrt(sea), a = 0.85 + 0.13 * (sea - 1.0), b = 0.68 + 0.08 * (sea - 1.0), lv = clamp(log2(dist / 300.0), 0.0, 1.6); vec2 q = base / 251.0; float t = loop_time / 24.0, cap = smoothstep(a, b, 1.0 + (textureLod(disp0, vec3(q, t), lv).a - 1.0) * amp * s_), old = max(smoothstep(a, b, 1.0 + (textureLod(disp0, vec3(q, t - 0.022), lv).a - 1.0) * amp * s_), 0.7 * smoothstep(a, b, 1.0 + (textureLod(disp0, vec3(q, t - 0.055), lv).a - 1.0) * amp * s_));
		foam = max(cap * smoothstep(0.66, 0.24, ft * (1.2 - cap * 0.7)), old * 0.62 * smoothstep(0.46, 0.20, ft));
		if (sea > 1.02) { vec2 r = vec2(0.929 * base.x + 0.371 * base.y, 0.929 * base.y - 0.371 * base.x); float st = texture(foam_tex, r / vec2(95.0, 9.0)).r * 0.6 + texture(foam_tex, r / vec2(31.0, 4.1) + 0.3).r * 0.4; foam = max(foam, (sea - 1.0) * 0.55 * smoothstep(0.30, 0.08, st) * smoothstep(0.25, 0.7, gust) * (0.5 + ft)); }
		foam *= smoothstep(0.30, 0.9, amp);
	}
	float bank = depth; float swash = sin(bank * 3.2 + loop_time * TAU / 6.0 + gust * 7.0) * 0.5 + 0.5;
	float wash = smoothstep(1.9, 0.05, bank) * (0.30 + 0.70 * swash) * (lake ? 0.25 : mix(0.45, 1.0, amp)); foam = max(foam, smoothstep(0.42, 0.95, wash + (0.55 - ft) * 0.75));
	foam = max(foam, smoothstep(0.30, 0.85, wk * 1.05 + (0.52 - ft) * 0.9 * step(0.02, wk)) * 0.92); foam *= 1.0 - smoothstep(2500.0, 6000.0, dist);
	// reflection: the real sky map, then the relief marched on the height map
	vec3 R = reflect(-V, normalize(mix(n, vec3(0.0, 1.0, 0.0), lost * 0.72))); float under = smoothstep(0.03, -0.10, R.y); R.y = abs(R.y) + 0.002; R = normalize(R);
	vec4 refl = vec4(0.0);
	if (reflect_steps > 0 && R.y < 0.75) {
		int steps = lake ? 12 : reflect_steps; float t = lake ? 14.0 : 40.0, gf = pow(150.0, 1.0 / float(steps)) - 1.0, pd = 0.0, pt = 0.0, km = 1e3; int left = -1; vec3 q, qm = wp + R * 40.0, qh = qm;
		for (int i = 0; i < steps + 2; i++) {
			q = wp + R * t; if (q.y > 2330.0 || left == 0 || (left < 0 && i >= steps)) break; float hh; if (lake) { hh = ground(q.xz) - 0.5; hh += 9.0 * (abs(wp.x + 2215.0) < 260.0 && abs(wp.z - 10610.0) < 260.0 ? smoothstep(-0.3, 0.1, hh - wp.y) : smoothstep(1.0, 7.0, hh - wp.y)); } else { hh = textureLod(low_h, world_uv(q.xz), 0.0).r; hh -= 6.0 + 16.0 * exp(-max(hh, 0.0) / 18.0); }      // low coasts only show as a thin line
			float dd = q.y - hh, k = dd / t;
			if (k < km) { km = k; qm = q; }
			if (left > 0) left--; else if (dd < 0.0) { left = 2; qh = wp + R * mix(pt, t, lake ? clamp(pd / max(pd - dd, 1e-3), 0.0, 1.0) : 1.0); }
			pd = dd; pt = t; t += max(dd * 0.75, t * gf);
		}
		float w = 0.022 + 0.075 * smoothstep(10.0, 500.0, dist), cov = smoothstep(w, -w, km);      // km: clearance above the relief as an angle
		if (cov > 0.004) {
			q = left >= 0 ? qh : qm; vec2 u = world_uv(q.xz + normalize(R.xz + 1e-5) * (lake ? 60.0 : 75.0));      // a little inland, past the water's own colour
			 float my = textureLod(w_macro_y, u, 2.0).r; vec3 mc = textureLod(w_macro_c, u, 1.0).rgb; float co = mc.r - 0.502, cg = mc.g - 0.502;
			vec3 al = to_lin(vec3(my + co - cg, my + cg, my - co - cg)) * (1.0 - 0.52 * textureLod(w_veg, u, 2.0).r); vec2 nn = textureLod(w_normal, u, 2.0).rg * 2.0 - 1.0; vec3 tn = vec3(nn.x, sqrt(max(1.0 - dot(nn, nn), 0.05)), nn.y);
			vec3 J = textureLod(sky_src, vec2(0.5, 0.80), 0.0).rgb; vec3 tint; vec4 ap = aerial(wp, q, tint);
			vec3 c = al * (max(dot(tn, L), 0.0) * terrain_sun(u) * sun_rad + J * 1.15 * mc.b); refl = vec4(mix(c * tint, ap.rgb, ap.a), cov);
		}
	}
#ifdef MIRROR
	// the four pixels of a block take their steps along the ray at different places and share what they find; if three of them meet something the fourth has only missed it
	vec2 px = floor(FRAGCOORD.xy), qd = mod(px, 2.0), qs = 0.5 - qd; qs.y *= sign(dFdyFine(FRAGCOORD.y)); vec4 m = vec4(0.0);
	if (foam < 0.95) { m = mirror(wp, R, PROJECTION_MATRIX * VIEW_MATRIX, vec2(INV_PROJECTION_MATRIX[2][3], INV_PROJECTION_MATRIX[3][3]), dist, 0.25 * (qd.x * 2.0 + abs(qd.x - qd.y) + fract(52.9829189 * fract(dot(floor(px * 0.5), vec2(0.06711056, 0.00583715))) + floor(TIME * 60.0) * 0.618034))); m.rgb *= m.a; }
	vec4 mq = m + dFdxFine(m) * qs.x; mq += dFdyFine(mq) * qs.y; float reach = length(fwidthFine(wp.xz)), px_m = abs(INV_PROJECTION_MATRIX[1][1]) * 2.0 / VIEWPORT_SIZE.y * dist;
	if (reach < 4.0 * px_m * max(dist / max(cam.y - wp.y, 0.5), 1.0)) m = mq;      // not where a crest is seen edge-on and its neighbours lie metres away
	{ float a1 = smoothstep(0.0, 0.74, m.a), a2 = a1 + refl.a * (1.0 - a1); refl = vec4((m.rgb / max(m.a, 1e-4) * a1 + refl.rgb * refl.a * (1.0 - a1)) / max(a2, 1e-4), a2); }
#endif
	if (under > 0.0) { vec3 J = textureLod(sky_src, sky_uv(vec3(R.x, max(R.y, 0.02), R.z), cam.y), 0.0).rgb * 0.75; refl = vec4(mix(J, refl.rgb, refl.a), mix(refl.a, 1.0, under)); }      // steep waves mirror other waves, not the land
	RADIANCE = refl;                            // where nothing is hit the engine's sky reflection is used
	float fr = 0.02 + 0.98 * pow(1.0 - nv, 5.0) ;
	vec3 tint; vec4 ap = aerial(cam, wp, tint);
	ALBEDO = mix(body, vec3(0.80, 0.84, 0.86), foam) * tint; ROUGHNESS = mix(mix(0.06, 0.24, lost) * mix(0.8, 1.15, gust), 0.75, foam); SPECULAR = 0.36; METALLIC = 0.0;
	// what lies under water is hidden by all the water on the way to it, not only by what is straight below the surface
	float thru = depth;
#ifdef MIRROR
	{ float raw = textureLod(dep, SCREEN_UV, 0.0).r; thru = raw > 0.0 ? max((1.0 / (raw * INV_PROJECTION_MATRIX[2][3] + INV_PROJECTION_MATRIX[3][3]) / max(-VERTEX.z, 1e-3) - 1.0) * dist * max(V.y, 0.0), 0.0) : 1e3; }
#else
	if (dist < 400.0 && V.y > 0.0) thru = max(depth, wp.y - ground(wp.xz - V.xz / max(V.y, 0.06) * min(depth, 25.0)));
#endif
	float murk = mix(0.46, 1.30, smoothstep(3.0, 14.0, depth)) * inversesqrt(1.0 - (1.0 - V.y * V.y) * 0.5625);      // open water is less clear than the shallows; the ray below is bent downwards
	float a = 1.0 - exp(-thru * murk); a = max(a, fr); a = max(a, foam); a *= smoothstep(0.0, 0.10, depth); if (wp.y < cam.y - 60000.0) a = 1.0;
	ALPHA = dist > 5000.0 ? max(a, smoothstep(5000.0, 8000.0, dist)) : a;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(mix(n, vec3(0.0, 1.0, 0.0), lost * 0.55)), 0.0)).xyz); FOG = ap;
}
void light() {
	float v = LIGHT_IS_DIRECTIONAL ? lit : 1.0; vec3 irr = LIGHT_COLOR * ATTENUATION * v; float l = max(dot(NORMAL, LIGHT), 0.0);
	DIFFUSE_LIGHT += irr * l * 0.31830989;
	vec3 h = normalize(VIEW + LIGHT); float nh = max(dot(NORMAL, h), 0.0), nv = max(dot(NORMAL, VIEW), 0.02), a = max(ROUGHNESS * ROUGHNESS, 0.012);
	float k = a / (1.0 - nh * nh + nh * nh * a * a), D = min(k * k * 0.31830989, 400.0), Vis = 0.5 / mix(2.0 * l * nv, l + nv, a), u = 1.0 - max(dot(LIGHT, h), 0.0), u2 = u * u;
	SPECULAR_LIGHT += irr * l * D * Vis * (0.02 + 0.98 * u2 * u2 * u);
}
