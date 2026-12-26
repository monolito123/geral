shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// Street furniture, see tools/city/props.py for the kinds. COLOR.rgb: sqrt(base colour), COLOR.a: occlusion; UV: roughness, kind; UV2: place in the atlas. INSTANCE_CUSTOM of signals: phase, axis; of scooters: colour.
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D poster : source_color, filter_linear_mipmap, repeat_disable, hint_default_white;
uniform float clock = 0.0;
uniform sampler2D covers : source_color, filter_linear_mipmap_anisotropic, repeat_disable; uniform sampler2D covers_n : filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 wp; varying vec3 wn; varying vec3 lp; varying vec4 col; varying flat float kind; varying flat float rgh; varying flat vec2 inst;
void vertex() { lp = VERTEX; wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize(mat3(MODEL_MATRIX) * NORMAL); col = vec4(COLOR.rgb * COLOR.rgb, COLOR.a); rgh = UV.x; kind = floor(UV.y + 0.5); inst = INSTANCE_CUSTOM.xy; if (kind == 26.0 || kind == 27.0) VERTEX.y += min(distance(CAMERA_POSITION_WORLD, wp) * 0.0014, 1.2); }
float man(vec2 q, float go) {                 // the figure in the lights for people on foot
	float d = length(q - vec2(0.0, 0.62)) - 0.17; vec2 b = abs(q - vec2(0.0, 0.12)) - vec2(0.17 + 0.05 * go, 0.28); d = min(d, max(b.x, b.y)); float s = go * 0.55; vec2 l = vec2(abs(q.x) - 0.09 - s * clamp(-0.1 - q.y, 0.0, 0.8), q.y + 0.48); return smoothstep(0.06, 0.0, min(d, max(abs(l.x) - 0.075, abs(l.y) - 0.36)));
}
void fragment() {
	vec3 N = normalize(wn), V = normalize(CAMERA_POSITION_WORLD - wp), alb = col.rgb, em = vec3(0.0); float rough = rgh, metal = 0.0, ao = col.a, lampk = LAMP.r * night, day = 1.0 - night; f0_v = 0.04;
	if (kind >= 12.0 && kind <= 14.0) { vec4 t = texture(atlas, UV2); if (kind == 13.0) { if (t.a * (1.0 + max(textureQueryLod(atlas, UV2).x, 0.0) * 0.3) < 0.42) discard; if (!FRONT_FACING) N = -N; }
		alb = t.rgb * col.rgb * mix(vec3(1.0), mix(vec3(0.78, 0.96, 0.84), vec3(1.16, 1.08, 0.80), inst.y), step(1e-4, inst.y)); if (kind == 14.0) { float b = smoothstep(0.04, 0.12, t.b - t.r); vec3 c = inst.x < 0.30 ? t.rgb : (inst.x < 0.50 ? vec3(0.30, 0.022, 0.018) : (inst.x < 0.68 ? vec3(0.55, 0.53, 0.46) : (inst.x < 0.82 ? vec3(0.13, 0.26, 0.19) : vec3(0.030, 0.032, 0.036)))); alb = mix(alb, c * (0.55 + 1.2 * t.g / 0.17 * 0.35), b); rough = mix(0.42, 0.14, b); f0_v = 0.045; } }
	else if (kind == 23.0) { float fw = fwidth(lp.x) / 0.12, g = abs(fract(lp.x / 0.12) - 0.5), top = 0.925 - max(g - 0.0, 0.0) * 0.22; if (fw < 0.6 && (g > 0.30 || lp.y > top) && abs(N.y) < 0.5) discard; alb *= mix(1.0, 0.72, smoothstep(0.4, 0.9, fw)); }
	else if (kind == 25.0) { vec2 q = wp.xz; vec4 a = texture(w_detail, q / 3.1 + TIME * vec2(0.021, 0.013)), b = texture(w_detail, q / 1.7 - TIME * vec2(0.017, 0.024)); N = normalize(vec3((a.r + b.r - 1.0) * 0.16, 1.0, (a.g + b.g - 1.0) * 0.16)); float op = city_open(wp + vec3(0.0, 1.0, 0.0)), F = 0.02 + 0.98 * pow(1.0 - max(dot(V, N), 0.0), 5.0), ca = pow(1.0 - abs(texture(w_detail, q / 2.3 + (a.rg - 0.5) * 0.25).g - 0.5) * 2.0, 6.0); em = mirror(reflect(-V, N), wp, op) * F; alb = (col.rgb * (0.85 + 0.55 * ca)) * (1.0 - F); rough = 0.08; }
	else if (kind == 26.0) { vec4 d1 = texture(w_detail, wp.xz / 7.0), d2 = texture(w_detail, wp.xz / 1.9 + 0.3); float m = floor(inst.x * 3.0), e = min(0.5 - abs(lp.x), 0.5) * 3.0; if (m > 1.5 && e < d2.g * 0.35 + d1.r * 0.2 - 0.10) discard; vec2 u = wp.xz / (m > 1.5 ? 1.7 : 2.4); alb = mat_c(u, m < 0.5 ? 16.0 : 1.0).rgb * (m < 0.5 ? vec3(1.0) : (m < 1.5 ? vec3(0.82) : vec3(0.74, 0.66, 0.54))) * (0.6 + 0.65 * d1.r) * (m > 1.5 ? 0.6 + 0.9 * d2.b : 1.0); vec3 t = mat_n(u, m < 0.5 ? 16.0 : 1.0); N = normalize(vec3(t.x * 0.9, 1.0, -t.y * 0.9)); }
	else if (kind == 27.0) { vec2 u = vec2((clamp(UV2.x, 0.01, 0.99) + 2.0) * 0.25, clamp(UV2.y, 0.01, 0.99)), g = fwidth(UV2) * 256.0; float lod = log2(max(max(g.x, g.y), 1.0)); alb = textureLod(covers, u, lod).rgb * 1.2; vec3 t = textureLod(covers_n, u, lod).xyz * 2.0 - 1.0; N = normalize(vec3(t.x * 1.2, 1.0, -t.y * 1.2)); float r = length(UV2 - 0.5); ao *= mix(0.55, 1.0, smoothstep(0.10, 0.24, r)); rough = 0.6; }
	else if (kind == 3.0) { metal = 0.75; rough = clamp(rough + 0.2 * (texture(w_detail, wp.xy * 1.7 + wp.z).g - 0.5), 0.2, 0.9); }
	else if (kind == 21.0) { em = col.rgb * lampk * 70.0; alb = vec3(0.55); rough = 0.25; }
	else if (kind == 22.0) { vec2 u = vec2((lp.z + 0.58) / 1.08, 1.0 - (lp.y - 0.32) / 1.80); if (lp.x < 1.9) u.x = 1.0 - u.x; vec3 c = texture(poster, vec2((u.x + mod(floor(wp.x / 97.0) + floor(wp.z / 61.0), 4.0)) * 0.25, u.y)).rgb; alb = c * 0.7; em = c * lampk * 10.0; rough = 0.08; }
	else if (kind >= 31.0) {
		float t = mod(clock + 48.0 * inst.x - 24.0 * inst.y + 48.0, 48.0), on = kind == 31.0 ? step(24.0, t) : (kind == 32.0 ? step(20.0, t) * step(t, 24.0) : step(t, 20.0)); vec3 c = kind == 31.0 ? vec3(1.0, 0.035, 0.02) : (kind == 32.0 ? vec3(1.0, 0.42, 0.02) : vec3(0.03, 1.0, 0.42));
		if (kind >= 34.0) { float go = step(24.0, t) * step(t, 36.0), fl = step(36.0, t) * step(t, 41.0); on = kind == 34.0 ? 1.0 - go - fl : go + fl * step(0.5, fract(clock)); c = kind == 34.0 ? vec3(1.0, 0.035, 0.02) : vec3(0.03, 1.0, 0.42); on *= man(vec2(lp.z, lp.y - (kind == 34.0 ? 2.35 : 2.15)) / 0.085, kind - 34.0); alb = vec3(0.01); }
		em = c * on * (lampk * 55.0 + 0.85 * day); alb *= 1.0 - on; rough = 0.2;
	}
	alb *= 1.0 - 0.25 * wet; float open = city_open(wp + N), sun = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp), dist = distance(CAMERA_POSITION_WORLD, wp); if (dist > SHADOW_END * 0.6) sun *= mix(1.0, city_sun(wp + N, 4.0, 5), smoothstep(SHADOW_END * 0.6, SHADOW_END * 0.85, dist));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = alb * tt; EMISSION = (em + alb * lamplight(wp, N) * ao) * tt; ROUGHNESS = rough; METALLIC = metal; SPECULAR = 0.5; AO = ao * open; AO_LIGHT_AFFECT = 0.2; NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz); FOG = ap; sunv = sun; trans_k = 0.0;
}
