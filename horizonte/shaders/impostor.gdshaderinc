// Far trees, included by impostor.gdshader (placed by the grid hash) and city_tree.gdshader (listed one by one).
#include "flora.gdshaderinc"
#include "light.gdshaderinc"
#include "lamps.gdshaderinc"
#ifdef LISTED
#include "citysun.gdshaderinc"
#endif
// Every quad looks up its own cell in the species map, so the CPU only moves tiles around.
uniform sampler2DArray alb : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray nrm : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_control : filter_linear, repeat_disable;
uniform float cell = 6.0;
uniform int side = 16;                         // cells per tile edge
uniform vec4 band = vec4(58.0, 6.0, 700.0, 250.0);   // appears at, blend, thins out from, over
uniform int kinds[128];                        // class * 16 + roll -> layer
uniform vec4 dim[16];                          // half width, half height, centre height, smallest scale
uniform vec4 look[16];                         // largest scale, tint strength, mean luminance, 1 = grey-green in dry land
uniform bool patch = false;                    // one quad stands for a whole group of trees
varying flat vec4 rot; varying flat vec3 tint; varying flat float layer; varying float up;
vec2 to_oct(vec3 d) { d /= abs(d.x) + abs(d.y) + abs(d.z); return vec2(d.x + d.z, d.x - d.z) * 0.5 + 0.5; }
void vertex() {
	vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
#ifdef LISTED
	// trees of the city: one instance each, custom = species, scale, angle, random
	vec2 xz = MODEL_MATRIX[3].xz; float rk = INSTANCE_CUSTOM.w, d2 = distance(cam.xz, xz); uint r = uint(rk * 65535.0) * 0x9E37u; bool on = (IN_SHADOW_PASS || d2 > band.x - 24.0) && d2 < band.z + band.w * rk;
#else
	ivec2 c = ivec2(round(MODEL_MATRIX[3].xz / cell)) + ivec2((VERTEX_ID / 4) % side, (VERTEX_ID / 4) / side); uint r = hash2(c);
	vec2 xz = (vec2(c) + 0.06 + 0.88 * vec2(float(r & 255u), float((r >> 8u) & 255u)) / 256.0) * cell;
	int f = flora_at(xz, 0), cls = f >> 4, den = f & 15; float d2 = distance(cam.xz, xz), rk = float((r >> 24u) & 255u) / 255.0;
	bool on = patch ? (cls > 0 && cls < 6 && den > 2 && float(den) + 1.0 > float((r >> 16u) & 15u) * 0.8) : den > int((r >> 16u) & 15u);
	on = on && (IN_SHADOW_PASS || d2 > band.x - (patch ? 0.0 : 24.0) + (patch ? rk * band.y : 0.0)) && d2 < band.z + band.w * rk;
#endif
	if (!on) { VERTEX = vec3(xz.x, -2000.0, xz.y); layer = 0.0; }
	else {
#ifdef LISTED
		int k = int(INSTANCE_CUSTOM.x + 0.5); vec4 D = dim[k]; float s = INSTANCE_CUSTOM.y, a = INSTANCE_CUSTOM.z, ca = cos(a), sa = sin(a); vec3 o = MODEL_MATRIX[3].xyz, m = o + vec3(0.0, D.z * s, 0.0);
#else
		int k = patch ? cls - 1 : kinds[(cls << 4) | int((r >> 20u) & 15u)]; vec4 D = dim[k]; float s = mix(D.w, look[k].x, float((r >> 24u) & 255u) / 255.0) * (patch ? 1.0 : 0.72 + 0.28 * float(den) / 15.0);
		float a = float((r >> 4u) & 1023u) / 1023.0 * TAU, ca = cos(a), sa = sin(a); vec3 o = vec3(xz.x, coarse_h(xz) - 0.10, xz.y), m = o + vec3(0.0, D.z * s, 0.0);
#endif

		vec3 v = IN_SHADOW_PASS ? sun_dir : normalize(cam - m); vec3 l = vec3(v.x * ca + v.z * sa, max(v.y, 0.0), -v.x * sa + v.z * ca); l.y = max(l.y, 0.001);
		vec2 q = clamp(floor(to_oct(normalize(l)) * 7.0 + 0.5 + (rk - 0.5) * 0.5), 0.0, 7.0), e = q / 7.0 * 2.0 - 1.0; vec3 F = vec3((e.x + e.y) * 0.5, 0.0, (e.x - e.y) * 0.5); F.y = max(1.0 - abs(F.x) - abs(F.z), 0.0); F = normalize(F);
		vec3 U = vec3(0.0, 1.0, 0.0) - F * F.y; U = dot(U, U) < 1e-6 ? vec3(0.0, 0.0, -1.0) : normalize(U); vec3 R = cross(U, F);
		vec2 x = UV * 2.0 - 1.0; vec3 w = (R * x.x * D.x + U * x.y * D.y) * s; w = vec3(w.x * ca - w.z * sa, w.y, w.x * sa + w.z * ca);
		VERTEX = m + w; up = D.z * s + w.y;
		// the shadow is cast by a quad behind the crown, so a tree darkens the ground and its neighbours but not its own sunny side
		if (IN_SHADOW_PASS) VERTEX -= sun_dir * min(D.x * s, max(up, 0.0) / max(sun_dir.y, 0.15) * 0.8 + 0.32 * s); UV = (q + vec2(UV.x, 1.0 - UV.y) * 0.992 + 0.004) / 8.0; layer = float(k); rot = vec4(ca, sa, distance(cam, o), 0.0);
#ifdef LISTED
		tint = vec3(0.86, 0.92, 0.86) * (0.82 + 0.36 * rk); sunv = terrain_sun(world_uv(xz)) * clouds_sun(o) * city_sun(m, max(6.0, IN_SHADOW_PASS ? 6.0 : 240.0 - rot.z), 5); trans_k = 0.35; layer = float(k);
#else
		vec3 M = macro_at(xz, patch ? 2.0 : 1.0); float y = dot(M, vec3(0.3, 0.6, 0.1)); vec3 hue = M / max(y, 1e-3) / vec3(0.93, 1.09, 0.67); float lum = clamp(y / max(look[k].z, 1e-3), 0.65, 1.35);
		vec3 ctl = textureLod(w_control, world_uv(xz), 0.0).rgb; tint = mix(mix(vec3(1.0), clamp(hue, vec3(0.7), vec3(1.4)) * lum, look[k].y), ARID, look[k].w * smoothstep(0.2, 0.55, ctl.b)) * (0.86 + 0.28 * float((r >> 12u) & 255u) / 255.0);
		sunv = terrain_sun(world_uv(xz)) * clouds_sun(o); trans_k = 0.35; rot.w = smoothstep(0.30, 0.85, ctl.r);
#endif
	}
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	vec4 c = texture(alb, vec3(UV, layer)); float mip = textureQueryLod(alb, UV).x;
	if (c.a * (1.0 + max(mip, 0.0) * 0.38) < 0.40) discard;
	if (!IN_SHADOW_PASS && !patch && ign(FRAGCOORD.xy) < 1.0 - smoothstep(band.x, band.x + band.y, rot.z)) discard;
	vec3 t = texture(nrm, vec3(UV, layer)).xyz * 2.0 - 1.0, n = normalize(vec3(t.x * rot.x - t.z * rot.y, t.y + 0.05, t.x * rot.y + t.z * rot.x));
	vec3 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, p, tt); float dk = mix(0.62, 1.0, smoothstep(0.0, 7.0, up));
	float hi = max(c.r, max(c.g, c.b)), wood = smoothstep(0.44, 0.30, (hi - min(c.r, min(c.g, c.b))) / max(hi, 0.01)); vec3 a = leafy(c.rgb * mix(tint, vec3(0.62, 0.55, 0.48), wood), 0.80) * 1.14; a = mix(a, vec3(0.80, 0.85, 0.92), 0.88 * rot.w * smoothstep(0.02, 0.50, n.y + (c.g - 0.3) * 0.8) * smoothstep(0.0, 3.0, up));
	ALBEDO = a * tt; EMISSION = ALBEDO * (lamplight(p, -n) * 0.6 + through(sunv, dk)); ROUGHNESS = 0.75; SPECULAR = 0.0; f0_v = 0.010; METALLIC = 0.0; AO = dk; AO_LIGHT_AFFECT = 0.4; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap;
}
