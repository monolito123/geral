shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_lambert, specular_schlick_ggx, shadows_disabled;
#include "flora.gdshaderinc"
#include "light.gdshaderinc"
// Tufts of grass. A tile only holds random numbers; height, kind, colour and wind are worked out per tuft from the maps.
global uniform sampler2D w_local : filter_nearest, repeat_enable;
global uniform sampler2D w_yards : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_paved : filter_linear, repeat_disable;
global uniform sampler2D w_control : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_normal : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 mean_col[8];
uniform float tile = 8.0;
uniform vec2 band = vec2(0.0, 24.0);           // metres
uniform vec2 size = vec2(0.62, 1.05);
uniform float keep = 1.0;
varying flat vec3 tint; varying flat float cut; varying float up;
float node(ivec2 n) { return texelFetch(w_local, n & ivec2(127), 0).r; }
float local_h(vec2 xz) { vec2 g = xz * 0.5; ivec2 i = ivec2(floor(g)); vec2 f = g - vec2(i); float b = node(i + ivec2(1, 0)), c = node(i + ivec2(0, 1)); if (f.x + f.y <= 1.0) { float a = node(i); return a + (b - a) * f.x + (c - a) * f.y; } float d = node(i + ivec2(1, 1)); return d + (c - d) * (1.0 - f.x) + (b - d) * (1.0 - f.y); }
void vertex() {
	vec2 org = MODEL_MATRIX[3].xz, q = VERTEX.xz - org; uint r = hash2(ivec2(round(org / tile)));
	if ((r & 1u) != 0u) q.x = tile - q.x; if ((r & 2u) != 0u) q.y = tile - q.y; if ((r & 4u) != 0u) q = q.yx;
	vec2 p = org + q; vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz; float t = VERTEX.y, e = UV.x, rk = UV2.y, k1 = fract(rk * 13.7), k2 = fract(rk * 57.3), k3 = fract(rk * 191.1), d = distance(cam.xz, p); vec2 u = world_uv(p);
	vec4 veg = textureLod(w_veg, u, 0.0), ctl = textureLod(w_control, u, 0.0); float pv = textureLod(w_paved, u, 0.0).r * 32.0; vec2 sl = textureLod(w_normal, u, 0.0).rg * 2.0 - 1.0; float steep = dot(sl, sl);
	float n1 = textureLod(cloud_shadow, p / 97.0, 0.0).g, n2 = textureLod(cloud_shadow, p / 23.0 + 0.3, 0.0).g, wood = smoothstep(0.2, 0.7, veg.r), dry = smoothstep(0.10, 0.45, ctl.b);
	float dens = clamp(veg.g * 1.3 + 0.45 * (1.0 - ctl.g) + 0.15, 0.0, 1.0) * (1.0 - 0.62 * wood) * (1.0 - smoothstep(0.18, 0.40, ctl.r)) * (1.0 - 0.90 * dry) * (1.0 - 0.75 * smoothstep(0.35, 0.85, ctl.g)) * (1.0 - smoothstep(0.30, 0.50, steep));
	dens *= smoothstep(0.10, 0.50, n1 + n2 * 0.6 + dens * 0.45); dens *= smoothstep(5.0, 8.0, pv + (n2 - 0.5) * 3.0); float y = local_h(p); dens *= smoothstep(0.9, 1.8, y);
	if (abs(p.x + 2222.0) < 236.0 && abs(p.y - 10752.0) < 384.0) dens *= 1.0 - smoothstep(-0.4, 0.1, (textureLod(w_yards, (p - vec2(-3760.0, 9720.0)) / vec2(3584.0, 2816.0), 0.0).r - 0.50196) * 12.05);
	float far = 1.0 - smoothstep(band.y * (0.62 + 0.25 * k1), band.y * (0.75 + 0.25 * k1), d); bool on = rk < dens * keep && far > 0.0 && d > band.x * (0.9 + 0.2 * k2);
	if (!on) { VERTEX = vec3(p.x, -2000.0, p.y); tint = vec3(0.0); }
	else {
		// which tuft: meadow kinds, forest floor, dry country, high ground
		int kind = k2 < 0.52 ? 0 : (k2 < 0.80 ? 1 : (k2 < 0.93 ? 2 : 3)); float arid = clamp(dry + 0.65 * smoothstep(0.45, 0.75, n1) * (1.0 - wood) + 0.5 * ctl.g, 0.0, 1.0);
		if (k3 < wood) kind = k2 < 0.75 ? 6 : 0; else if (k3 * 0.98 < arid) kind = dry > 0.5 ? (k2 < 0.45 ? 5 : 7) : (k2 < 0.6 ? 4 : (k2 < 0.85 ? 5 : 7));
		if (pv < 15.0 && kind < 4) kind = k2 < 0.7 ? 0 : 1;                                       // mown: verges, parks, airfields
		float s = mix(size.x, size.y, k1) * mix(1.0, 0.78, wood) * (0.72 + 0.5 * n2) * (1.0 - 0.45 * smoothstep(900.0, 1700.0, y)), lawn = 1.0 - smoothstep(11.0, 21.0, pv), hh = s * mix(0.55, 1.0, n1) * far * mix(1.0, 0.24, lawn); s *= mix(1.0, 0.62, lawn);
		// turn each card part of the way towards the viewer, so that none is seen edge-on
		vec2 to = normalize(cam.xz - p + 1e-4); float a = (fract(UV2.x + float(r >> 8u & 255u) / 256.0) - 0.5) * PI * 0.62; vec2 f = vec2(to.x * cos(a) - to.y * sin(a), to.x * sin(a) + to.y * cos(a)), side = vec2(-f.y, f.x);
		float gt = loop_time * TAU / 120.0, w = wind.z * (0.5 + 0.5 * sin(gt * 11.0 - dot(p, wind.xy) * 0.35 + n2 * 4.0)); vec2 lean = wind.xy * w * 0.30 + vec2(sin(gt * 90.0 + rk * 40.0), cos(gt * 78.0 + rk * 31.0)) * w * 0.045 + (vec2(k1, k3) - 0.5) * 0.25 - sl * 0.25;
		VERTEX = vec3(p.x, y - 0.03, p.y) + vec3(side.x, 0.0, side.y) * e * s * 0.5 + vec3(lean.x, 1.0, lean.y) * hh * t; up = t;
		float fl = k3 > 0.5 ? -e : e; cut = lawn; UV = (vec2(float(kind & 3), float(kind >> 2)) + vec2(mix(fl * 0.5, fl * 0.27, lawn) + 0.5, 1.0 - t * mix(1.0, 0.40, lawn)) * 0.992 + 0.004) * vec2(0.25, 0.5);
		vec3 m = macro_at(p, 0.0), c = mean_col[kind]; float lm = dot(m, vec3(0.3, 0.6, 0.1)), lc = dot(c, vec3(0.3, 0.6, 0.1)); vec3 hue = clamp((m / max(lm, 1e-3)) / (c / lc), vec3(0.6), vec3(1.6));
		tint = mix(vec3(1.0), hue, 0.30) * clamp(lm * 1.05 / lc, 0.28, 1.3) * (0.80 + 0.4 * k3) * mix(1.0, 1.06, lawn);
		vec3 n = normalize(vec3(sl.x, 1.0, sl.y) + vec3(f.x, 0.0, f.y) * 0.35 + vec3(side.x, 0.0, side.y) * e * 0.25); NORMAL = n; sunv = terrain_sun(u) * clouds_sun(vec3(p.x, y, p.y)); trans_k = 0.5;
	}
}
void fragment() {
	if (cut > 0.5) { float x = UV.x * 430.0, k = fract(sin(floor(x) * 12.9898) * 43758.5453), w = fwidth(x); if (up > 0.40 + 0.60 * k - abs(fract(x) - 0.5) * 0.7 * smoothstep(1.2, 0.5, w)) discard; }       // blades end at different heights
	vec4 c = texture(atlas, UV); float mip = textureQueryLod(atlas, UV).x; if (c.a * (1.0 + max(mip, 0.0) * 0.45) < 0.40) discard;
	vec3 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, p, tt); float ao = mix(0.45, 1.0, smoothstep(0.0, 0.45, up));
	ALBEDO = c.rgb * tint * tt; ROUGHNESS = 0.7; SPECULAR = 0.0; f0_v = 0.016 * ao; METALLIC = 0.0; AO = ao; AO_LIGHT_AFFECT = 0.5; NORMAL = normalize(NORMAL); FOG = ap;
}
