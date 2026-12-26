shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled, unshaded;
#include "city.gdshaderinc"
// Plain clear glass: what it mirrors, laid over what stands behind it.
varying vec3 wp; varying vec3 wn;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize(mat3(MODEL_MATRIX) * NORMAL); }
void fragment() { vec3 V = normalize(CAMERA_POSITION_WORLD - wp), N = normalize(wn); if (dot(N, V) < 0.0) N = -N; float F = 0.05 + 0.95 * pow(1.0 - max(dot(N, V), 0.0), 5.0); vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = (mirror(reflect(-V, N), wp, city_open(wp)) * F + vec3(0.012, 0.016, 0.015) * sky_at(vec3(0.0, 1.0, 0.0), wp.y)) * tt / max(F + 0.07, 0.01); ALPHA = clamp(F + 0.07, 0.0, 0.9); FOG = ap; }
