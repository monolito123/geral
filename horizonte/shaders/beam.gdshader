shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled, world_vertex_coords;
#include "atmos.gdshaderinc"
// Light of a pair of headlights on the road in front of a car. INSTANCE_CUSTOM.x: strength.
varying float k; varying vec3 wq;
void vertex() { k = INSTANCE_CUSTOM.x; VERTEX += normalize(MAIN_CAM_INV_VIEW_MATRIX[3].xyz - VERTEX) * 0.07; wq = VERTEX; }
void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y); float w = 0.16 + 0.62 * p.y, x = p.x / w; float a = exp(-x * x * 2.2) * (1.0 - smoothstep(0.65, 1.0, abs(p.x))) * smoothstep(0.0, 0.10, p.y) * (1.0 - smoothstep(0.45, 1.0, p.y)) / (0.35 + 3.2 * p.y);
	vec3 tt; vec4 f = aerial(CAMERA_POSITION_WORLD, wq, tt); ALBEDO = vec3(1.0, 0.90, 0.74) * 0.0042 * a * k * tt;
}
