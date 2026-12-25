shader_type spatial;
render_mode skip_vertex_transform, cull_back, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// The same houses from afar: a simple hull that wears the baked pictures of the full model.
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 eye = vec3(1e6, 0.0, 0.0); uniform float hide = 60.0;
varying vec3 wp; varying flat vec3 wn; varying flat vec3 tn0; varying flat float seed;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize(mat3(MODEL_MATRIX) * NORMAL); seed = INSTANCE_CUSTOM.y; float t = INSTANCE_CUSTOM.x; tn0 = t < 0.5 ? vec3(1.0) : (t < 1.5 ? vec3(1.10, 1.0, 0.86) : (t < 2.5 ? vec3(0.92, 0.93, 0.95) : (t < 3.5 ? vec3(1.14, 1.08, 0.98) : (t < 4.5 ? vec3(1.08, 0.94, 0.80) : vec3(0.84, 0.82, 0.80))))); NORMAL = mat3(VIEW_MATRIX) * wn; VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz; if (!IN_SHADOW_PASS && distance(MODEL_MATRIX[3].xz, eye.xz) < hide) VERTEX = vec3(0.0, 0.0, 1e5); }
void fragment() {
	vec4 at = texture(atlas, UV); vec3 V = normalize(CAMERA_POSITION_WORLD - wp), n = wn; float win = smoothstep(0.55, 0.85, at.a), occ = min(at.a * 2.22, 1.0), open = city_open(wp + n * 2.0), dist = distance(CAMERA_POSITION_WORLD, wp); vec3 c = floor(wp * 0.55) + seed; float r = h21(c.xy + c.zz * 1.7), lit = night * step(0.5, r); vec3 sk = sky_at(normalize(n + vec3(0.0, 0.7, 0.0)), wp.y) * open; float F = 0.06 + 0.94 * pow(1.0 - max(dot(V, n), 0.0), 5.0); vec3 em = (at.rgb * mix(sk * 0.40, LAMP * (0.8 + r), step(0.01, lit)) * (1.0 - F) + mirror(reflect(-V, n), wp, open) * F) * win; vec3 a = at.rgb * tn0 * (1.0 - win); em += a * LAMP * 1.7 * night * exp(-(wp.y - STREET) * 0.16);
	float sun = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); if (dot(n, sun_dir) > 0.0 && sun > 0.01 && dist > SHADOW_END * 0.6) sun *= mix(1.0, city_sun(wp + n * 1.5, 5.0, 8), smoothstep(SHADOW_END * 0.6, SHADOW_END * 0.85, dist));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = a * tt; EMISSION = em * tt; ROUGHNESS = mix(0.8, 0.15, win); SPECULAR = 0.3 * (1.0 - win); f0_v = 0.03; METALLIC = 0.0; AO = mix(0.25, 1.0, occ) * open; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = sun; trans_k = 0.0;
}
