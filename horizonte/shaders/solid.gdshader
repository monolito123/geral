shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// Structures made of simple solids. COLOR.rgb: sqrt(tint / 4), COLOR.a: light at night; UV: material layer (-1 paint) and repeats per metre; UV2: roughness, metal.
global uniform sampler2D w_control : filter_linear_mipmap, repeat_disable;
varying vec3 wp; varying vec3 lp; varying vec3 ln; varying vec3 wn; varying flat vec4 m0; varying flat vec4 tint;
void vertex() { lp = VERTEX; ln = NORMAL; wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = mat3(MODEL_MATRIX) * NORMAL; m0 = vec4(UV, UV2); tint = vec4(COLOR.rgb * COLOR.rgb * 4.0, COLOR.a); }
void fragment() {
	vec3 a = abs(ln), N = normalize(wn), n = N; vec2 q = a.y > max(a.x, a.z) ? lp.xz : (a.x > a.z ? vec2(lp.z, -lp.y) : vec2(lp.x, -lp.y)); float dist = distance(CAMERA_POSITION_WORLD, wp);
	vec4 d1 = texture(w_detail, q / 7.3 + vec2(0.0, lp.y * 0.05)), d2 = texture(w_detail, q / 1.9 + 0.31); vec3 alb = tint.rgb; float rough = m0.z, metal = m0.w;
	if (m0.x > -0.5) { vec2 u = q * m0.y; alb *= mat_c(u, m0.x).rgb; if (dist < 90.0) { vec3 t = mat_n(u, m0.x); n = bump(N, wp, u, vec3(t.xy, max(t.z, 0.4))); } }
	alb *= (0.80 + 0.36 * d1.r) * (0.92 + 0.16 * d2.g); float grime = smoothstep(0.55, 0.85, d1.g) * 0.35; alb *= 1.0 - grime; rough = clamp(rough + (d2.r - 0.5) * 0.18 + grime * 0.2, 0.05, 1.0);
	float open = city_open(wp + N * 1.5), snow = smoothstep(0.45, 0.8, texture(w_control, world_uv(wp.xz)).r) * smoothstep(0.55, 0.85, N.y + (d1.r - 0.5) * 0.4); alb = mix(alb, vec3(0.78, 0.82, 0.88), snow); rough = mix(rough, 0.7, snow); metal *= 1.0 - snow;
	float w = wet * smoothstep(0.2, 0.9, N.y) * (1.0 - snow) * open; alb *= 1.0 - 0.35 * w; rough = mix(rough, 0.18, w * 0.8);
	float sun = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); if (sun > 0.01 && dist > SHADOW_END * 0.6) sun *= mix(1.0, city_sun(wp + N * 1.5, 5.0, 6), smoothstep(SHADOW_END * 0.6, SHADOW_END * 0.85, dist));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = alb * tt; EMISSION = tint.rgb * tint.a * (LAMP * 26.0 * night + vec3(0.02) * (1.0 - night)) * tt + ALBEDO * lamplight(wp, N); ROUGHNESS = rough; METALLIC = metal; SPECULAR = 0.5; f0_v = 0.04; AO = open * mix(0.55, 1.0, smoothstep(-1.0, 0.2, N.y)); AO_LIGHT_AFFECT = 0.0; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = sun; trans_k = 0.0;
}
