#include "flora.gdshaderinc"
#include "light.gdshaderinc"
// The ground layer: patches of real plants, photographed from 24 degrees above and laid out as slanted cards (tools/veg/floor.py).
// A tile only holds random numbers; height, kind, colour and wind are worked out per patch from the maps.
// Kinds: 0-3 meadow (plain, tall, yellow, white), 4 5 7 dry, 6 nettles, 8 ferns, 9 celandine, 10 sorrel, 11 moss, 12 broad leaves, 13 thin grass, 14 15 lawn
global uniform sampler2D w_local : filter_nearest, repeat_enable;
global uniform sampler2D w_yards : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_paved : filter_linear, repeat_disable;
global uniform sampler2D w_control : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_normal : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 mean_col[16];
uniform float tile = 8.0;
uniform vec2 band = vec2(0.0, 24.0);           // metres
uniform vec2 size = vec2(0.62, 1.05);
varying flat vec3 tint; varying flat float dark; varying float up;
float node(ivec2 n) { return texelFetch(w_local, n & ivec2(127), 0).r; }
float local_h(vec2 xz) { vec2 g = xz * 0.5; ivec2 i = ivec2(floor(g)); vec2 f = g - vec2(i); float b = node(i + ivec2(1, 0)), c = node(i + ivec2(0, 1)); if (f.x + f.y <= 1.0) { float a = node(i); return a + (b - a) * f.x + (c - a) * f.y; } float d = node(i + ivec2(1, 1)); return d + (c - d) * (1.0 - f.x) + (b - d) * (1.0 - f.y); }
void vertex() {
	vec2 org = MODEL_MATRIX[3].xz, q = VERTEX.xz - org; uint r = hash2(ivec2(round(org / tile)));
	if ((r & 1u) != 0u) q.x = tile - q.x; if ((r & 2u) != 0u) q.y = tile - q.y; if ((r & 4u) != 0u) q = q.yx;
	vec2 p = org + q; vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz; float t = VERTEX.y, e = UV.x, rk = UV2.y, k1 = fract(rk * 13.7), k2 = fract(rk * 57.3), k3 = fract(rk * 191.1), d = distance(cam.xz, p); vec2 u = world_uv(p);
	vec4 veg = textureLod(w_veg, u, 0.0), ctl = textureLod(w_control, u, 0.0); float pv = textureLod(w_paved, u, 0.0).r * 32.0; vec2 sl = textureLod(w_normal, u, 0.0).rg * 2.0 - 1.0; float steep = dot(sl, sl), y0 = local_h(p);
	float n1 = textureLod(cloud_shadow, p / 97.0, 0.0).g, n2 = textureLod(cloud_shadow, p / 23.0 + 0.3, 0.0).g, n3 = textureLod(cloud_shadow, p / 9.0 + 0.7, 0.0).g, wood = smoothstep(0.2, 0.7, veg.r), dry = smoothstep(0.10, 0.45, ctl.b);
	int fc = flora_at(p, 0) >> 4; float conifer = wood * (fc == 1 || fc == 2 ? 1.0 : (fc == 3 ? 0.5 : 0.0));
	float dens = clamp(veg.g * 1.3 + 0.45 * (1.0 - ctl.g) + 0.15, 0.0, 1.0) * (1.0 - smoothstep(0.18, 0.40, max(ctl.r, snow_at(p, y0, 1.0 - sqrt(max(1.0 - steep, 0.0)), ctl.r, ctl.b) - 0.1))) * (1.0 - 0.90 * dry) * (1.0 - 0.75 * smoothstep(0.35, 0.85, ctl.g)) * (1.0 - smoothstep(0.30, 0.50, steep));
	dens *= smoothstep(0.10, 0.50, n1 + n2 * 0.6 + dens * 0.45) * mix(1.0, mix(0.72, 0.46, conifer) * smoothstep(0.30, 0.55, n3 * 0.7 + n2 * 0.4), wood); dens *= smoothstep(5.0, 8.0, pv + (n2 - 0.5) * 3.0); float y = y0; dens *= smoothstep(0.9, 1.8, y);
	if (abs(p.x + 2222.0) < 236.0 && abs(p.y - 10752.0) < 384.0) dens *= 1.0 - smoothstep(-0.4, 0.1, (textureLod(w_yards, (p - vec2(-3760.0, 9720.0)) / vec2(3584.0, 2816.0), 0.0).r - 0.50196) * 12.05);
	float far = 1.0 - smoothstep(band.y * (0.62 + 0.25 * k1), band.y * (0.75 + 0.25 * k1), d); bool on = rk < dens && far > 0.0 && d > band.x * (0.9 + 0.2 * k2);
	if (!on) { VERTEX = vec3(p.x, -2000.0, p.y); tint = vec3(0.0); }
	else {
		// which patch: plants of one kind grow together, so a slow noise chooses and a little chance blurs the borders
		float g = fract(n3 * 1.9 + n1 * 2.3 + (k2 - 0.5) * 0.22), arid = clamp(dry + 0.65 * smoothstep(0.45, 0.75, n1) * (1.0 - wood) + 0.5 * ctl.g, 0.0, 1.0); int kind = g < 0.46 ? 0 : (g < 0.68 ? 1 : (g < 0.86 ? 2 : 3));
		if (k3 < wood) { if (k1 < conifer) kind = g < 0.42 ? 11 : (g < 0.58 ? 8 : (g < 0.86 ? 13 : 10)); else kind = g < 0.24 ? 9 : (g < 0.40 ? 8 : (g < 0.56 ? 12 : (g < 0.70 ? 10 : (g < 0.84 ? 13 : 6)))); }
		else if (k3 * 0.98 < arid) kind = dry > 0.5 ? (k2 < 0.35 ? 5 : 7) : (g < 0.55 ? 4 : (g < 0.88 ? 5 : 7));
		float alp = smoothstep(0.45, 0.85, ctl.g) * (1.0 - dry); if (alp > k1) kind = k3 < 0.50 ? 13 : (k3 < 0.72 ? 5 : (k3 < 0.88 ? 11 : 4));      // thin growth between the stones
		float lawn = (1.0 - smoothstep(11.0, 21.0, pv)) * (1.0 - smoothstep(0.12, 0.40, ctl.b)) * (1.0 - smoothstep(0.65, 0.95, ctl.g)) * (1.0 - smoothstep(0.2, 0.6, veg.r)); if (lawn > k1) kind = k2 < 0.94 - 0.30 * smoothstep(0.5, 0.7, n2) ? 14 : 15;                  // mown: verges, parks, airfields
		bool low = kind > 7; float s = mix(size.x, size.y, k1) * (kind > 13 ? 1.0 : (0.78 + 0.44 * n2) * (1.0 - 0.40 * smoothstep(900.0, 1700.0, y)) * (1.0 - 0.42 * alp)) * far;
		// each patch turns its front edge towards the viewer, not quite the same way
		vec2 to = normalize(cam.xz - p + 1e-4); float a = (fract(UV2.x + float(r >> 8u & 255u) / 256.0) - 0.5) * PI * 0.50; vec2 f = vec2(to.x * cos(a) - to.y * sin(a), to.x * sin(a) + to.y * cos(a)), side = vec2(-f.y, f.x);
		vec2 o = side * e * s * 0.5 + f * (low ? mix(0.26, -0.26, t) : mix(0.22, -0.10, t)) * s; float hh = (low ? 0.303 : 0.666) * s * t * (kind > 13 ? 0.80 : 1.0);
		float gt = loop_time * TAU / 120.0, w = wind.z * (0.5 + 0.5 * sin(gt * 11.0 - dot(p, wind.xy) * 0.35 + n2 * 4.0)); vec2 lean = wind.xy * w * 0.26 + vec2(sin(gt * 90.0 + rk * 40.0), cos(gt * 78.0 + rk * 31.0)) * w * 0.045 - sl * 0.20;
		o += lean * hh; VERTEX = vec3(p.x + o.x, y - 0.012 - clamp(dot(sl, o) / sqrt(max(1.0 - steep, 0.2)), -0.5, 0.5) + hh, p.y + o.y); up = t;
		float fl = k3 * 7.0 - floor(k3 * 7.0) > 0.5 ? -e : e; vec2 at = low ? vec2(float(kind & 3) * 0.25, 0.6 + float((kind - 8) >> 2) * 0.2) : vec2(float(kind & 3) * 0.25, float(kind >> 2) * 0.3); UV = at + (vec2(fl * 0.5 + 0.5, 1.0 - t) * 0.988 + 0.006) * vec2(0.25, low ? 0.2 : 0.3);
		vec3 m = macro_at(p, 0.0), c = mean_col[kind]; if (white(m) > 0.4) VERTEX.y = -2000.0; float lm = dot(m, vec3(0.3, 0.6, 0.1)), lc = dot(c, vec3(0.3, 0.6, 0.1)); vec3 hue = clamp((m / max(lm, 1e-3)) / (c / lc), vec3(0.6), vec3(1.5));
		tint = mix(vec3(1.0), hue, low && kind < 14 ? 0.10 : 0.30) * mix(clamp(lm * 1.05 / lc, 0.30, 1.4), 0.95, 0.75 * wood) * (0.84 + 0.32 * k3); if (kind > 13) tint = mix(tint, LAWN * clamp(lm / 0.085, 0.8, 1.25) / c * (0.88 + 0.24 * k3), 0.85);
		vec3 n = normalize(vec3(sl.x, 1.0, sl.y) + vec3(f.x, 0.0, f.y) * 0.35 + vec3(side.x, 0.0, side.y) * e * 0.25); NORMAL = n; sunv = terrain_sun(u) * clouds_sun(vec3(p.x, y, p.y)); trans_k = 0.5; dark = wood;
#ifndef TREE_SHADE
		sunv *= 1.0 - 0.80 * wood;
#endif
	}
}
void fragment() {
	float mip = max(textureQueryLod(atlas, UV).x, 0.0); vec4 c = texture(atlas, UV); if (c.a * (1.0 + mip * 0.45) < 0.40) discard;
	vec3 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, p, tt); float ao = mix(0.62, 1.0, smoothstep(0.0, 0.45, up)) * (1.0 - 0.25 * dark);
	ALBEDO = c.rgb * tint * tt; ROUGHNESS = 0.62; SPECULAR = 0.0; f0_v = 0.018 * ao; METALLIC = 0.0; AO = ao; AO_LIGHT_AFFECT = 0.35; NORMAL = normalize(NORMAL); FOG = ap;
}
