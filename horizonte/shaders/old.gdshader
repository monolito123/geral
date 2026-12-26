shader_type spatial;
render_mode skip_vertex_transform, cull_back, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// Houses of the old quarter, full geometry. COLOR: tint and layer; UV2: place in the baked atlas, whose alpha holds sky occlusion.
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 wp; varying vec3 wn; varying flat vec4 col; varying flat vec3 tn0; varying flat float seed; varying float hgt;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize(mat3(MODEL_MATRIX) * NORMAL); col = COLOR; hgt = wp.y - MODEL_MATRIX[3].y; seed = INSTANCE_CUSTOM.y; float t = INSTANCE_CUSTOM.x; tn0 = t < 0.5 ? vec3(1.0) : (t < 1.5 ? vec3(1.10, 1.0, 0.86) : (t < 2.5 ? vec3(0.92, 0.93, 0.95) : (t < 3.5 ? vec3(1.14, 1.08, 0.98) : (t < 4.5 ? vec3(1.08, 0.94, 0.80) : vec3(0.84, 0.82, 0.80))))); NORMAL = mat3(VIEW_MATRIX) * wn; VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz; }
void fragment() {
	float l = floor(col.a * 255.0 + 0.5); vec3 V = normalize(CAMERA_POSITION_WORLD - wp), n = normalize(wn); vec4 at = texture(atlas, UV2); float occ = min(at.a * 2.22, 1.0), open = city_open(wp + n * 2.0); vec3 a = mat_c(UV, l).rgb * col.rgb * col.rgb * 4.0; vec4 d1 = texture(w_detail, (wp.xz + wp.y * vec2(0.6, 0.8)) / 9.0); vec3 em = vec3(0.0); float rough = l == 11.0 ? 0.42 : 0.80, spec = 0.4;
	if (l > 14.5 && l < 17.5) {
		vec3 c = floor(wp * 0.55) + seed; float r = h21(c.xy + c.zz * 1.7), lit = night * step(0.5, r); vec3 sk = sky_at(normalize(n + vec3(0.0, 0.7, 0.0)), wp.y) * open; vec3 in_ = a * (l > 15.5 ? 2.0 : 1.0) * mix(sk * 0.40 + sun_rad * max(dot(n, sun_dir), 0.0) * 0.05 * open, mix(LAMP, LAMP.rrr, 0.25) * (0.8 + r), step(0.01, lit)); float F = 0.06 + 0.94 * pow(1.0 - max(dot(V, n), 0.0), 5.0); vec3 rn = normalize(n + (vec3(r, fract(r * 7.0), fract(r * 13.0)) - 0.5) * 0.02); em = in_ * (1.0 - F) + mirror(reflect(-V, rn), wp, open) * F; a = vec3(0.0); rough = 0.08; spec = 0.0;
	} else { if (l < 7.5) a *= tn0; a *= (0.82 + 0.36 * d1.r) * (1.0 - 0.28 * smoothstep(1.6, 0.0, hgt) * d1.b); n = bump(n, wp, UV * vec2(1.0, 1.0), mat_n(UV, l) * vec3(1.0, 1.0, 1.0)); if (night > 0.01) em = a * LAMP * night * (0.14 + 5.6 * lamp_pool(wp.xz + n.xz * 2.2) * (0.75 + 0.25 * n.y)) * smoothstep(13.0, 2.5, hgt) * (0.5 + 0.5 * occ); }
	float wt = wet * 0.6; a *= 1.0 - 0.3 * wt; rough = mix(rough, 0.35, wt * 0.6); vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = a * tt; EMISSION = em * tt; ROUGHNESS = rough; SPECULAR = spec; f0_v = 0.035; METALLIC = 0.0; AO = mix(0.25, 1.0, occ) * open; AO_LIGHT_AFFECT = 0.12; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); trans_k = 0.0;
}
