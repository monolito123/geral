// People. The vertex shader moves the skin with 23 bones: from a table of baked movement for the crowd, from uniforms for the player.
// COLOR: r skin, g eyes (0.3 leather), b 0 body / 0.5 hair cards / 1 head, a baked occlusion. CUSTOM0/1: bones and weights.
#define OWN_LIGHT
#include "city.gdshaderinc"
uniform sampler2D t_c : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D t_n : filter_linear_mipmap, repeat_disable;
#ifdef CROWD
uniform sampler2D poses : filter_nearest, repeat_disable;     // 69 texels wide: three rows of a matrix per bone; one line per frame
uniform vec4 clips[12];                                       // first line, frames, frames per second
#else
uniform vec4 pose[69];
#endif
varying vec3 wp; varying vec3 wn; varying vec4 col; varying float skin_v;      // skin; below zero: hair
void bone_rows(int b, int l0, out vec4 a, out vec4 d, out vec4 c) {
#ifdef CROWD
	a = texelFetch(poses, ivec2(b * 3, l0), 0); d = texelFetch(poses, ivec2(b * 3 + 1, l0), 0); c = texelFetch(poses, ivec2(b * 3 + 2, l0), 0);
#else
	a = pose[b * 3]; d = pose[b * 3 + 1]; c = pose[b * 3 + 2];
#endif
}
void skin_rows(ivec4 b, vec4 w, int l0, out vec4 a, out vec4 d, out vec4 c) {
	vec4 x, y, z; bone_rows(b.x, l0, x, y, z); a = x * w.x; d = y * w.x; c = z * w.x;
	if (w.y > 0.0) { bone_rows(b.y, l0, x, y, z); a += x * w.y; d += y * w.y; c += z * w.y; }
	if (w.z > 0.0) { bone_rows(b.z, l0, x, y, z); a += x * w.z; d += y * w.z; c += z * w.z; }
	if (w.w > 0.0) { bone_rows(b.w, l0, x, y, z); a += x * w.w; d += y * w.w; c += z * w.w; }
}
#ifdef CROWD
int line_of(float clip, float ph) { vec4 k = clips[int(clip + 0.5)]; return int(k.x + 0.5) + int(mod((TIME + ph) * k.z, k.y)); }
#endif
void vertex() {
	ivec4 b = ivec4(CUSTOM0 * 255.0 + 0.5); vec4 w = CUSTOM1, r0, r1, r2;
#ifdef CROWD
	// INSTANCE_CUSTOM: clip now + 16 × clip coming, share of the coming one, their time offsets
	float pack = floor(INSTANCE_CUSTOM.x + 0.5), c1 = floor(pack / 16.0), c0 = pack - c1 * 16.0, m = INSTANCE_CUSTOM.y; skin_rows(b, w, line_of(m >= 1.0 ? c1 : c0, m >= 1.0 ? INSTANCE_CUSTOM.w : INSTANCE_CUSTOM.z), r0, r1, r2);
	if (m > 0.0 && m < 1.0) { vec4 q0, q1, q2; skin_rows(b, w, line_of(c1, INSTANCE_CUSTOM.w), q0, q1, q2); r0 = mix(r0, q0, m); r1 = mix(r1, q1, m); r2 = mix(r2, q2, m); }
#else
	skin_rows(b, w, 0, r0, r1, r2);
#endif
	vec4 v = vec4(VERTEX, 1.0); VERTEX = vec3(dot(r0, v), dot(r1, v), dot(r2, v)); NORMAL = normalize(vec3(dot(r0.xyz, NORMAL), dot(r1.xyz, NORMAL), dot(r2.xyz, NORMAL)));
#ifdef SHADE
	VERTEX -= NORMAL * 0.012;
#endif
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = mat3(MODEL_MATRIX) * NORMAL; col = COLOR;
}
#ifndef SHADE
void light() {
	float v = LIGHT_IS_DIRECTIONAL ? sunv : 1.0, nl = dot(NORMAL, LIGHT); vec3 irr = LIGHT_COLOR * ATTENUATION * v, w = vec3(0.42, 0.14, 0.07) * max(skin_v, 0.0), d = max((vec3(nl) + w) / ((1.0 + w) * (1.0 + w)), vec3(0.0));
#ifdef HAIR
	d = vec3(max((nl + 0.35) / 1.82, 0.0));
#endif
	DIFFUSE_LIGHT += irr * d * 0.31830989; float strand = max(-skin_v, 0.0);
	if (strand > 0.01) {
		// light glances off the strands: a white band where they face the light, and a second one, tinted by the hair, nearer the tips
		vec3 up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, T = NORMAL * dot(NORMAL, up) - up; float tl = length(T); T = tl > 0.05 ? T / tl : vec3(0.0); vec3 h = normalize(VIEW + LIGHT);
		float a = dot(T, h), s1 = a + 0.07, s2 = a - 0.09, on = clamp(nl * 2.0 + 0.25, 0.0, 1.0) * strand * smoothstep(0.05, 0.3, tl); SPECULAR_LIGHT += irr * on * (vec3(0.013) * exp(-s1 * s1 / 0.012) + ALBEDO * 0.42 * exp(-s2 * s2 / 0.022));
	}
	if (nl > 0.0) {
		vec3 h = normalize(VIEW + LIGHT); float nh = max(dot(NORMAL, h), 0.0), nv = max(dot(NORMAL, VIEW), 1e-3), a = max(ROUGHNESS * ROUGHNESS, 0.004), k = a / (1.0 - nh * nh + nh * nh * a * a), D = k * k * 0.31830989, V = 0.5 / mix(2.0 * nl * nv, nl + nv, a), u = 1.0 - max(dot(LIGHT, h), 0.0), u2 = u * u;
		SPECULAR_LIGHT += min(irr * nl * D * V * (f0_v + (1.0 - f0_v) * u2 * u2 * u * (1.0 - 0.6 * ROUGHNESS)), vec3(4.0));
	}
}
void fragment() {
	vec4 c = texture(t_c, UV); float dist = distance(CAMERA_POSITION_WORLD, wp);
#ifdef HAIR
	if (c.a < 0.42) discard;
#endif
	vec3 N = normalize(wn), V = normalize(CAMERA_POSITION_WORLD - wp), n = N, alb = c.rgb; float ao = col.a, eye = smoothstep(0.6, 0.9, col.g), lum = dot(alb, vec3(0.3, 0.6, 0.1)), metal = 0.0;
#ifdef HAIR
#else
	if (dist < 28.0) { vec3 t = texture(t_n, UV).xyz * 2.0 - 1.0; t.y = -t.y; metal = smoothstep(-0.55, 0.0, t.z) * (1.0 - smoothstep(0.35, 0.65, col.r)); t.xy *= 1.0 - smoothstep(14.0, 28.0, dist); t.z = sqrt(max(1.0 - dot(t.xy, t.xy), 0.05)); n = bump(N, wp, UV, t); }
#endif
	skin_v = smoothstep(0.35, 0.65, col.r) * (1.0 - eye); float rough = mix(0.86 - 0.25 * smoothstep(0.03, 0.0, lum), 0.46, skin_v), hide = smoothstep(0.1, 0.25, col.g) * (1.0 - eye); rough = mix(rough, 0.42, hide);
#ifdef HAIR
	{ float st = lum / max(dot(textureLod(t_c, UV, 5.0).rgb, vec3(0.3, 0.6, 0.1)), 0.003); skin_v = -clamp(st * st, 0.15, 2.0) * 0.8; } rough = 0.7;
#else
	if (col.b > 0.9) { rough = min(rough, 0.6); skin_v -= 0.6 * (1.0 - eye) * smoothstep(0.35, 0.1, col.r); }
#endif
	{ float w = wet * (1.0 - eye); alb *= 1.0 - 0.34 * w * (1.0 - max(skin_v, 0.0)); rough = mix(rough, rough * 0.62, w); }      // soaked
	rough = mix(rough, 0.06, eye); f0_v = mix(mix(0.035, 0.028, max(skin_v, 0.0)), 0.045, eye); if (metal > 0.0) { rough = mix(rough, 0.3, metal); f0_v = mix(f0_v, 0.55, metal); alb *= 1.0 - 0.7 * metal; }
	float open = city_open(wp + N * 0.8), sun = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); if (sun > 0.01 && dist > SHADOW_END * 0.6) sun *= mix(1.0, city_sun(wp + N * 1.5, 5.0, 5), smoothstep(SHADOW_END * 0.6, SHADOW_END * 0.85, dist));
	vec4 m = across(reflect(-V, n), wp, open); RADIANCE = vec4(m.rgb, (1.0 - m.a) * (1.0 - 0.5 * rough));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = alb * tt; EMISSION = alb * lamplight(wp, N) * ao * tt; ROUGHNESS = rough; METALLIC = 0.0; SPECULAR = 0.5; AO = ao * mix(open, 1.0, 0.25); AO_LIGHT_AFFECT = 0.0; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = sun * smoothstep(0.0, 0.3, ao); trans_k = 0.0;
}
#endif
