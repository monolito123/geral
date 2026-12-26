#include "city.gdshaderinc"
#ifdef PLANE
varying float kind; varying vec3 lp; varying vec3 ln; uniform vec3 paint1; uniform vec3 paint2;
#include "plane.gdshaderinc"
#endif
// Windows of vehicles: a tint over what is behind, plus the full reflection.
uniform vec3 tint = vec3(0.010, 0.016, 0.016);
uniform float density = 0.42;
varying vec3 wp; varying vec3 wn;
void vertex() {
#ifdef PLANE
	lp = VERTEX;
#endif
	 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize(mat3(MODEL_MATRIX) * NORMAL); }
void fragment() {
#ifdef PLANE
	if (pane(lp) > 0.0) discard;
#endif
	vec3 V = normalize(CAMERA_POSITION_WORLD - wp), N = normalize(wn); if (!FRONT_FACING) N = -N; float nv = max(dot(N, V), 0.0), f = 0.04 + 0.96 * pow(1.0 - nv, 5.0), open = city_open(wp), sun = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp);
	vec4 m = across(reflect(-V, N), wp, open); RADIANCE = vec4(m.rgb, 1.0 - m.a);
	ALBEDO = tint; ALPHA = 1.0 - (1.0 - density) * (1.0 - f); ROUGHNESS = 0.03; METALLIC = 0.0; SPECULAR = 0.5; f0_v = 0.045; sunv = sun; trans_k = 0.0; NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz); FOG = vec4(0.0);
}
