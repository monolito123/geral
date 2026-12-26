shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// Country roads. UV: metres from the centre line, metres along; UV2: metres to the nearest junction, 1 on bridges + 2 * layer: where two roads overlap, the higher layer is seen.
global uniform sampler2D w_control : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_macro_y : filter_linear_mipmap, repeat_disable;
uniform float over = 0.0;                      // 1: road_wet.gdshader mirrors on top
varying vec3 wp; varying vec3 wn; varying float br;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = NORMAL; vec3 v = CAMERA_POSITION_WORLD - wp; float d = length(v), k = floor(UV2.y * 0.5 + 0.01); br = UV2.y - 2.0 * k; wp += v / d * min(d * (0.004 + 0.002 * k), 5.0); VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}
void fragment() {
	vec2 u = UV; float s = abs(u.x), fx = fwidth(u.x), fy = fwidth(u.y); vec2 q = wp.xz / 2.6; float dist = distance(CAMERA_POSITION_WORLD, wp);
	vec4 d1 = texture(w_detail, wp.xz / 37.0), d2 = texture(w_detail, wp.xz / 5.3 + 0.37); vec3 a, tn; asphalt(wp.xz, d1.g, d1.b * 0.7 + d2.b * 0.3, a, tn);
	vec3 alb = a * (0.78 + 0.44 * d1.r); float rough = 0.86, jn = smoothstep(5.0, 13.0, UV2.x + (d2.r - 0.5) * 3.0);        // jn: 0 where roads meet - nothing there may follow one road only
	float track = jn * (exp(-pow((s - 1.25) / 0.36, 2.0)) + exp(-pow((s - 2.85) / 0.36, 2.0))); alb *= 1.0 - 0.16 * track;                       // polished wheel tracks
	float patchy = step(0.86, h21(floor(vec2(u.x / 2.1 + 9.0, u.y / 7.0)))) * step(s, 4.0) * step(13.0, UV2.x); alb *= 1.0 - 0.28 * patchy;                              // repairs
	float crack = smoothstep(0.035, 0.0, abs(d2.g - 0.5 + 0.12 * (d1.g - 0.5))) * smoothstep(0.52, 0.75, d1.b); alb *= 1.0 - 0.55 * crack * step(s, 4.2);
	// markings
	float clear = smoothstep(9.0, 12.0, UV2.x), worn = smoothstep(0.22, 0.62, d2.r * 0.6 + d1.g * 0.7), dash = fract(u.y / 12.0); float ds = clamp((0.25 - abs(dash - 0.25)) * 12.0 / max(fy, 1e-3) + 0.5, 0.0, 1.0); ds = mix(ds, 0.5, smoothstep(3.0, 9.0, fy));
	float line = max(box1(u.x, 0.065, fx) * ds * min(1.0, 0.13 / max(fx, 0.13)), box1(s - 3.62, 0.065, fx) * min(1.0, 0.13 / max(fx, 0.13))) * clear * mix(0.55, 1.0, worn);
	vec3 paint = mix(vec3(0.60, 0.60, 0.57), vec3(0.62, 0.42, 0.06), step(s, 0.5)); alb = mix(alb, paint * (0.75 + 0.35 * a.g / 0.11), line); rough = mix(rough, 0.6, line);
	// broken edge, gravel and dust of the country beside it
	vec2 wu = world_uv(wp.xz); vec4 ctl = texture(w_control, wu); float dry = smoothstep(0.2, 0.6, ctl.b), edge = s + (d2.b - 0.5) * 0.55; vec3 soil = mix(vec3(0.115, 0.095, 0.070), vec3(0.40, 0.255, 0.145), dry) * (0.7 + 0.6 * d2.r); float off = smoothstep(4.02, 4.22, edge) * (1.0 - br) * smoothstep(5.5, 10.0, UV2.x + (d2.r - 0.5) * 3.0);
	alb = mix(alb, soil, off); alb = mix(alb, soil * 1.05, dry * 0.55 * smoothstep(1.6, 4.0, mix(1.9, edge, jn) + d1.r * 1.4) * (1.0 - 0.5 * track)); rough = mix(rough, 0.95, off);
	float sn = smoothstep(0.35, 0.8, ctl.r) * smoothstep(0.35, 0.65, d1.g + 0.55 * smoothstep(0.5, 0.0, track) + off * 0.5); alb = mix(alb, vec3(0.74, 0.78, 0.84), sn); rough = mix(rough, 0.65, sn);
	vec3 n = normalize(wn); float pud = wet * smoothstep(0.52, 0.60, d1.r + 0.22 * track * d2.g + 0.05 * d2.r) * (1.0 - off); float w = wet * (1.0 - sn); alb *= 1.0 - 0.45 * w; rough = mix(mix(rough, 0.34, w), 0.04, pud); tn.xy *= 1.0 - pud; n = normalize(n + vec3(tn.x, 0.0, -tn.y) * (1.0 - smoothstep(30.0, 90.0, dist)) * (1.0 - sn));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = alb * tt; ROUGHNESS = rough; SPECULAR = mix(0.4, 0.5 - 0.5 * over, w); f0_v = 0.16 * SPECULAR * SPECULAR; METALLIC = 0.0; AO = mix(1.0, texture(w_macro_y, wu).b, 0.0); NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = terrain_sun(wu) * clouds_sun(wp); trans_k = 0.0;
}
