shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
#include "atmos.gdshaderinc"
// Points of light. They never get smaller than a pixel or two, but fainter, so lamps are visible from an aircraft. Instance colour: colour and radius in metres; custom: strength, flash period (0 steady), phase, day visibility.
global uniform float night;
global uniform float loop_time;
varying vec3 c; varying vec4 fogv;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz, cam = CAMERA_POSITION_WORLD; float d = distance(cam, o), r = COLOR.a * 4.0, px = 1.6 * d / (VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1]) * 2.0, s = max(r, px); float k = r * r / (s * s); k = max(k, 0.03 * smoothstep(9000.0, 500.0, d));
	float on = mix(INSTANCE_CUSTOM.w, 1.0, night); if (INSTANCE_CUSTOM.y > 0.0) { float t = fract(loop_time / INSTANCE_CUSTOM.y + INSTANCE_CUSTOM.z); on *= smoothstep(0.12, 0.0, t) + (INSTANCE_CUSTOM.w > 0.5 ? 0.0 : 0.02); }
	vec4 v = VIEW_MATRIX * vec4(o, 1.0); v.xy += VERTEX.xy * s; v.z += min(0.6, d * 0.1); vec3 tt; fogv = aerial(cam, o, tt); c = COLOR.rgb * INSTANCE_CUSTOM.x * k * on * tt; if (on < 0.004) v = vec4(0.0, 0.0, 1e5, 1.0); VERTEX = v.xyz; UV = VERTEX_ID == 0 ? vec2(-1.0) : UV;
}
void fragment() { float r = length(UV * 2.0 - 1.0); float g = max(1.0 - r, 0.0); g = g * g * (0.35 + 0.65 * g) + smoothstep(0.34, 0.12, r) * 0.9; ALBEDO = c * g; ALPHA = 1.0; FOG = vec4(0.0); }
