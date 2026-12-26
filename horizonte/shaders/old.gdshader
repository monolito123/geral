shader_type spatial;
render_mode skip_vertex_transform, cull_back, diffuse_lambert, specular_schlick_ggx;
#define ROOMS
#include "city.gdshaderinc"
// Houses of the old quarter, full geometry. COLOR: tint and layer; UV2: place in the baked atlas, whose alpha holds sky occlusion; on windows the place on the front of a furnished room (tools/city/old.py, panes).
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 wp; varying vec3 wn; varying flat vec4 col; varying flat vec3 tn0; varying flat float seed; varying float hgt; varying flat float rm; varying flat vec3 rs;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize(mat3(MODEL_MATRIX) * NORMAL); col = COLOR; hgt = wp.y - MODEL_MATRIX[3].y; seed = INSTANCE_CUSTOM.y; float t = INSTANCE_CUSTOM.x; tn0 = t < 0.5 ? vec3(1.0) : (t < 1.5 ? vec3(1.10, 1.0, 0.86) : (t < 2.5 ? vec3(0.92, 0.93, 0.95) : (t < 3.5 ? vec3(1.14, 1.08, 0.98) : (t < 4.5 ? vec3(1.08, 0.94, 0.80) : vec3(0.84, 0.82, 0.80))))); rm = 0.0; if (UV2.x > 3.0) { float t2 = floor((UV2.x - 4.0) * 0.5); rs = t2 < 0.5 ? vec3(3.6, 2.7, 4.6) : (t2 < 1.5 ? vec3(5.5, 3.0, 4.6) : vec3(5.4, 3.3, 6.5)); vec3 T = cross(vec3(0.0, 1.0, 0.0), wn), b = wp - T * (UV2.x - 4.5 - 2.0 * t2) * rs.x; rm = 1.0 + t2 + 0.99 * h21(vec2(floor(dot(b, T) * 1.7 + 0.31) + floor(dot(b, wn) * 0.9 + 0.17) * 7.0, floor((wp.y - UV2.y * rs.y) * 0.8 + 0.37) + seed)); }
	NORMAL = mat3(VIEW_MATRIX) * wn; VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz; }
void fragment() {
	float l = floor(col.a * 255.0 + 0.5); vec3 V = normalize(CAMERA_POSITION_WORLD - wp), n = normalize(wn); vec4 at = texture(atlas, UV2); float occ = min(at.a * 2.22, 1.0), open = city_open(wp + n * 2.0); vec3 a = mat_c(UV, l).rgb * col.rgb * col.rgb * 4.0; vec4 d1 = texture(w_detail, (wp.xz + wp.y * vec2(0.6, 0.8)) / 9.0); vec3 em = vec3(0.0); float rough = l == 11.0 ? 0.42 : 0.80, spec = 0.4;
	if (l > 14.5 && l < 17.5) {
		// a furnished room behind every window, curtains where the house has them, the street in the glass
		float ty = floor(rm) - 1.0, r = fract(rm) / 0.99, dist = distance(CAMERA_POSITION_WORLD, wp), lit = night * step(ty > 1.5 ? 0.18 : 0.52, fract(r * 9.7)); bool shop = ty > 1.5; vec3 T = cross(vec3(0.0, 1.0, 0.0), n), td = vec3(dot(-V, T), -V.y, max(dot(V, n), 0.06)); vec2 q = vec2(fract((UV2.x - 4.0) * 0.5) * 2.0, UV2.y), fq = fwidth(q);
		float room = shop ? (r < 0.45 ? 0.0 : (r < 0.62 ? 8.0 : (r < 0.80 ? 2.0 : 1.0))) : 11.0 + floor(fract(r * 5.3) * 3.999); if (fract(r * 23.0) > 0.5) room += 100.0; vec4 pic = vec4(0.26, 0.25, 0.23, 0.6);
		if (dist < 90.0) pic = interior(clamp(q, vec2(0.004), vec2(0.996)), td.xy / td.z * rs.z / rs.xy, room, log2(max(max(fq.x * 1024.0, fq.y * 512.0) * 0.8, 1.0)), dist < relief_end);
		vec3 skyl = sky_at(normalize(n + vec3(0.0, 0.7, 0.0)), wp.y) * open; skyl = mix(skyl, vec3(dot(skyl, vec3(0.25, 0.6, 0.15))), 0.65); vec3 lamp = mix(LAMP, LAMP.rrr, shop ? 0.30 : 0.15) * (0.7 + 0.9 * fract(r * 31.0)), in_ = pic.rgb * mix(skyl * (shop ? mix(0.62, 0.26, pic.a) : mix(0.46, 0.13, pic.a)), lamp * (shop ? 2.3 : 2.2), step(0.01, lit));
		if (l < 15.5) { float cl = smoothstep(0.03, 0.10, dot(a, vec3(0.3, 0.6, 0.1))); in_ = mix(in_, a * mix(skyl * 0.40 + sun_rad * max(dot(n, sun_dir), 0.0) * 0.10 * open, lamp * 1.0, step(0.01, lit)), cl); }
		float F = 0.06 + 0.94 * pow(1.0 - max(dot(V, n), 0.0), 5.0); vec3 rn = normalize(n + (vec3(r, fract(r * 7.0), fract(r * 13.0)) - 0.5) * 0.02); em = in_ * 0.92 * (1.0 - F) + mirror(reflect(-V, rn), wp, open) * F; a = vec3(0.0); occ = 1.0; rough = 0.08; spec = 0.0;
	} else { if (l < 7.5) a *= tn0; a *= (0.82 + 0.36 * d1.r) * (1.0 - 0.28 * smoothstep(1.6, 0.0, hgt) * d1.b); n = bump(n, wp, UV * vec2(1.0, 1.0), mat_n(UV, l) * vec3(1.0, 1.0, 1.0)); if (night > 0.01) em = a * LAMP * night * (0.14 + 5.6 * lamp_pool(wp.xz + n.xz * 2.2) * (0.75 + 0.25 * n.y)) * smoothstep(13.0, 2.5, hgt) * (0.5 + 0.5 * occ); }
	float wt = wet * 0.6; a *= 1.0 - 0.3 * wt; rough = mix(rough, 0.35, wt * 0.6); vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = a * tt; EMISSION = em * tt; ROUGHNESS = rough; SPECULAR = spec; f0_v = 0.035; METALLIC = 0.0; AO = mix(0.25, 1.0, occ) * open; AO_LIGHT_AFFECT = 0.12; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); trans_k = 0.0;
}
