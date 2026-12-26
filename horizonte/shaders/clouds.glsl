#[compute]
#version 450
// Volumetric clouds marched into a hemisphere map, a few tiles per frame.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba8, set = 0, binding = 0) uniform restrict writeonly image2D out_img;
layout(set = 0, binding = 1) uniform sampler3D shape_tex;
layout(set = 0, binding = 2) uniform sampler3D detail_tex;
layout(set = 0, binding = 3) uniform sampler2D weather_tex;
layout(set = 0, binding = 4) uniform sampler2D src_tex;
layout(set = 0, binding = 5) uniform sampler2D trans_lut;
layout(push_constant, std430) uniform P {
	vec4 sun;      // direction to the light, energy
	vec4 cam;      // position, haze
	vec4 par;      // coverage, density, storm (0..1), cirrus
	vec4 off;      // drift xy, evolution, unused
	ivec4 tile;    // origin, size, map size
	vec4 az;       // sun direction for the sky table, brightest value the map can hold
	vec4 amb;      // ambient from the sky above, share of closed clouds
	vec4 gnd;      // light bounced from the ground, light falling on closed clouds from above
} p;
const float RG = 6360000.0, BASE = 3300.0, TOP = 6900.0, PI = 3.14159265;

float remap(float v, float a, float b, float c, float d) { return c + (v - a) / (b - a) * (d - c); }
float hg(float c, float g) { float k = 1.0 + g * g - 2.0 * g * c; return (1.0 - g * g) / (4.0 * PI * k * sqrt(k)); }
vec3 trans(float hkm, float mu) { vec2 u = vec2(0.5 + 0.5 * sign(mu) * sqrt(abs(mu)), sqrt(clamp(hkm, 0.0, 100.0) / 100.0)); return textureLod(trans_lut, u * vec2(0.996, 0.984) + vec2(0.002, 0.008), 0.0).rgb; }
float cover(vec2 xz) {
	float c = textureLod(weather_tex, (xz + p.off.xy) / 26000.0, 0.0).r * 0.72 + textureLod(weather_tex, (xz + p.off.xy * 1.2) / 7300.0, 0.0).g * 0.28;
	return smoothstep(1.0 - p.par.x - 0.10, 1.0 - p.par.x + 0.24, c);
}
float dens(vec3 q, float alt, int fine) {
	float hh = (alt - BASE) / (TOP - BASE);
	if (hh <= 0.0 || hh >= 1.0) return 0.0;
	float cv = cover(q.xz); if (cv <= 0.01) return 0.0;
	float ty = clamp(textureLod(weather_tex, (q.xz + p.off.xy) / 41000.0, 0.0).b * 1.1 - 0.15 + p.par.z * 0.5, 0.05, 1.0) * (0.16 + 0.84 * cv);
	float g = smoothstep(0.0, 0.055, hh) * smoothstep(0.16 + 0.80 * ty, 0.05 + 0.42 * ty, hh);
	vec3 s = vec3(q.x + p.off.x, alt * 1.45, q.z + p.off.y) / 9200.0;
	float n = textureLod(shape_tex, s, 0.0).r;
	float d = remap(n * g, 1.0 - cv * 0.94, 1.0, 0.0, 1.0);
	if (d <= 0.0) return 0.0;
	d *= cv;
	if (fine > 0) {
		vec3 e = vec3(q.x + p.off.x * 1.3, alt - p.off.z * 6.0, q.z + p.off.y * 1.3);
		float f = textureLod(detail_tex, e / 1350.0, 0.0).r * 0.60 + textureLod(detail_tex, e / 430.0, 0.0).r * 0.40;
		if (fine > 1) f = f * 0.80 + textureLod(detail_tex, e.zxy / 152.0, 0.0).r * 0.20;
		f = mix(f, 1.0 - f, clamp(hh * 6.0, 0.0, 1.0));
		d = clamp(remap(d, f * 0.46 * (1.0 - d * 0.60), 1.0, 0.0, 1.0), 0.0, 1.0);
	}
	return d * mix(0.55, 1.35, hh) * p.par.y;
}
vec2 sky_uv(vec3 d) {
	float hor = -sqrt(max(p.cam.y, 2.0) * 2.0 / RG), el = asin(clamp(d.y, -1.0, 1.0)) - hor;
	float y = 0.5 + 0.5 * sign(el) * sqrt(min(abs(el) / (PI * 0.5 - sign(el) * hor), 1.0));
	return vec2(clamp(acos(clamp(dot(normalize(d.xz + 1e-5), normalize(p.az.xz + 1e-5)), -1.0, 1.0)) / PI, 0.004, 0.996), clamp(y, 0.004, 0.996));
}
float shell(vec3 o, vec3 d, float alt) { float r = RG + o.y, b = r * d.y, c = r * r - (RG + alt) * (RG + alt); return -b + sqrt(max(b * b - c, 0.0)); }

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy) + p.tile.xy;
	if (id.x >= p.tile.w || id.y >= p.tile.w) return;
	vec2 f = (vec2(id) + 0.5) / float(p.tile.w) * 2.0 - 1.0;
	vec2 o = vec2(f.x + f.y, f.x - f.y) * 0.5;
	vec3 d = normalize(vec3(o.x, 1.0 - abs(o.x) - abs(o.y) + 1e-4, o.y));
	vec3 org = vec3(p.cam.x, max(p.cam.y, 0.0), p.cam.z);
	float t0 = shell(org, d, BASE), t1 = shell(org, d, TOP), c = dot(d, p.sun.xyz);
	vec3 L = vec3(0.0); float T = 1.0, depth = 0.0, dw = 0.0;
	vec3 sunE = p.sun.w * trans(4.8, p.sun.y);
	float ph1 = mix(hg(c, 0.80), hg(c, -0.25), 0.28), ph2 = mix(hg(c, 0.40), hg(c, -0.12), 0.3), ph3 = 1.0 / (4.0 * PI);
	float span = min(t1 - t0, 30000.0), big = clamp(span / 34.0, 90.0, 620.0), jit = fract(52.9829189 * fract(dot(vec2(id), vec2(0.06711056, 0.00583715))));
	float t = t0 + big * 0.35 * jit, te = t0 + span; int miss = 0; bool inside = false;
	if (t0 < 150000.0) for (int i = 0; i < 140; i++) {
		if (t > te) break;
		vec3 q = org + d * t; float alt = length(vec3(q.x - org.x, RG + q.y, q.z - org.z)) - RG;
		if (!inside) {                                   // stride through clear air, then step back and refine
			if (dens(q, alt, 0) > 0.0) { inside = true; miss = 0; t = max(t - big, t0); }
			else t += big;
			continue;
		}
		float dt = max(big * 0.2, t * 0.0035), s = dens(q, alt, t < 26000.0 ? 2 : 1);
		if (s <= 0.001) { miss++; t += dt; if (miss > 7) inside = false; continue; }
		miss = 0;
		float od = 0.0, ls = 70.0; vec3 lp = q; float la = alt;
		for (int j = 0; j < 5; j++) { lp += p.sun.xyz * ls; la += p.sun.y * ls; od += dens(lp, la, j < 2 ? 1 : 0) * ls; ls *= 2.05; }
		const float K = 0.028;
		float tau = od * K, hh = clamp((alt - BASE) / (TOP - BASE), 0.0, 1.0);
		vec3 S = sunE * (exp(-tau) * ph1 + 0.52 * exp(-tau * 0.42) * ph2 + 0.30 * exp(-tau * 0.14) * ph3) * (1.0 - 0.55 * exp(-s * 9.0) * step(-0.2, c)) * 1.55;
		S += p.amb.rgb * mix(0.42, 1.0, sqrt(hh)); S = mix(S, vec3(0.97, 1.0, 1.04) * p.gnd.w * (0.03 + 0.95 / (1.0 + 0.10 * tau)), p.amb.w) + p.gnd.rgb * (1.0 - hh) * 0.6;      // light that has wandered through a closed deck is grey
		float tr = exp(-s * K * dt);
		L += T * (1.0 - tr) * S; depth += T * (1.0 - tr) * t; dw += T * (1.0 - tr); T *= tr; t += dt;
		if (T < 0.012) { T = 0.0; break; }
	}
	// high ice clouds
	if (p.par.w > 0.0) {
		float tc = shell(org, d, 10500.0); vec2 q = org.xz + d.xz * tc + p.off.xy * 2.0;
		vec2 wq = q / 52000.0 + 0.035 * (textureLod(weather_tex, q / 90000.0, 0.0).rg - 0.5);
		float n = textureLod(weather_tex, wq * vec2(1.0, 0.42), 0.0).r * 0.6 + textureLod(weather_tex, wq.yx * vec2(1.7, 4.1) + 0.3, 0.0).b * 0.4;
		n = smoothstep(0.52, 0.95, n) * textureLod(weather_tex, q / 130000.0 + 0.5, 0.0).g;
		float tr = exp(-n * p.par.w * 0.9 / max(d.y, 0.16)); vec3 S = p.sun.w * trans(10.5, p.sun.y) * (hg(c, 0.72) * 0.75 + 0.055) + p.amb.rgb * 0.7;
		vec3 C = S * (1.0 - tr); float ap = exp(-tc * 1.1e-5);
		vec3 J = textureLod(src_tex, sky_uv(d), 0.0).rgb; C = mix(J * (1.0 - tr), C, ap);
		L = L + T * C; T *= tr;
	}
	// air between the eye and the cloud
	if (dw > 0.0) {
		float dist = depth / dw, hs = 8000.0; float dy = max(d.y, 0.015);
		vec3 tau = vec3(5.802e-6, 13.558e-6, 33.1e-6) * hs * exp(-org.y / hs) * (1.0 - exp(-dy * dist / hs)) / dy + 4.44e-6 * p.cam.w * 1200.0 * exp(-org.y / 1200.0) * (1.0 - exp(-dy * dist / 1200.0)) / dy;
		vec3 A = exp(-tau * 0.85), J = textureLod(src_tex, sky_uv(d), 0.0).rgb;
		L = L * A + J * (1.0 - A) * dw;
	}
	float fade = smoothstep(0.0, 0.028, d.y);
	float dith = fract(52.9829189 * fract(dot(vec2(id) + 5.7, vec2(0.06711056, 0.00583715)))) - 0.5;      // 8 bits with a square root scale and dither
	imageStore(out_img, id, clamp(vec4(sqrt(L * fade / p.az.w), mix(1.0, T, fade)) + dith / 255.0, 0.0, 1.0));
}
