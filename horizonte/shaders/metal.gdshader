shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// Roadside furniture. UV.y: 0 galvanised steel, 1 white post, 2 red reflector, 3 white reflector.
varying vec3 wp; varying flat float id;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; id = UV.y; }
void fragment() {
	float k = floor(id + 0.5); vec4 d = texture(w_detail, wp.xz * 0.7 + wp.y * 0.31); vec3 a = k < 0.5 ? vec3(0.40, 0.41, 0.42) * (0.75 + 0.4 * d.r) : (k < 1.5 ? vec3(0.66, 0.66, 0.63) * (0.8 + 0.25 * d.g) : (k < 2.5 ? vec3(0.55, 0.02, 0.02) : vec3(0.8)));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = a * tt; EMISSION = ALBEDO * lamplight(wp, vec3(0.0)); METALLIC = k < 0.5 ? 0.75 : 0.0; ROUGHNESS = k < 0.5 ? 0.42 + 0.2 * d.g : 0.5; SPECULAR = 0.5; f0_v = 0.04; if (!FRONT_FACING) NORMAL = -NORMAL; FOG = ap; sunv = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); trans_k = 0.0;
}
