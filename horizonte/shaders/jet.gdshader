shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// Painted airframe with its own texture set. COLOR.a: baked occlusion.
uniform sampler2D t_a : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D t_n : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D t_o : filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 wp; varying float occ;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; occ = COLOR.a; }
void fragment() {
	vec3 a = texture(t_a, UV).rgb, o = texture(t_o, UV).rgb, t = texture(t_n, UV).xyz * 2.0 - 1.0; a = pow(a, vec3(2.2)); vec3 G = FRONT_FACING ? NORMAL : -NORMAL, n = normalize(TANGENT * t.x + BINORMAL * t.y + G * max(t.z, 0.3)), N = (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz, V = normalize(CAMERA_POSITION_WORLD - wp); vec4 d1 = texture(w_detail, UV * 9.0);
	float open = city_open(wp), sun = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp), rough = clamp(o.g * (0.82 + 0.3 * d1.r), 0.12, 1.0); vec4 m = across(reflect(-V, N), wp, open); RADIANCE = vec4(m.rgb, (1.0 - m.a) * (1.0 - 0.6 * rough));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = a * 1.25 * (0.92 + 0.14 * d1.g) * tt; ROUGHNESS = rough; METALLIC = o.b * 0.6; SPECULAR = 0.5; f0_v = 0.045; AO = o.r * occ * open; AO_LIGHT_AFFECT = 0.0; NORMAL = n; FOG = ap; sunv = sun; trans_k = 0.0;
}
