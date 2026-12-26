shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// Wrought iron, cut out of its texture.
uniform sampler2D iron : filter_linear_mipmap, repeat_enable;
varying vec3 wp; varying vec3 wn;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize(mat3(MODEL_MATRIX) * NORMAL); NORMAL = mat3(VIEW_MATRIX) * wn; VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz; }
void fragment() {
	float a = texture(iron, UV).a; vec2 g = fwidth(UV * 512.0); a = clamp((a - 0.5) * (1.0 + 0.7 * max(log2(max(max(g.x, g.y), 1.0)), 0.0)) + 0.5, 0.0, 1.0); if (a < 0.4) discard;
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = vec3(0.022, 0.022, 0.025) * tt; EMISSION = ALBEDO * lamplight(wp, vec3(0.0)); METALLIC = 0.0; ROUGHNESS = 0.45; SPECULAR = 0.5; f0_v = 0.05; AO = city_open(wp); if (!FRONT_FACING) NORMAL = -NORMAL; FOG = ap; sunv = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); trans_k = 0.0;
}
