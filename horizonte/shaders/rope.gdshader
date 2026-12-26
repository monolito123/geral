shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx, blend_mix, depth_draw_never, shadows_disabled;
#include "city.gdshaderinc"
// Ropes and wires: ribbons that turn to the eye. Where one is thinner than a pixel it stays a pixel wide and becomes transparent instead, so that it never breaks up into dots.
// VERTEX: on the axis, NORMAL: the axis, UV: side -1 / +1 and radius, COLOR.rgb: sqrt(colour)
varying vec3 wp; varying vec4 sx; varying vec3 vd; varying float cov;
void vertex() {
	vec3 c = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, ax = normalize(mat3(MODEL_MATRIX) * NORMAL), v = CAMERA_POSITION_WORLD - c; float d = length(v), px = 2.0 * d / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1])), R = max(UV.y, px * 0.6); vec3 s = normalize(cross(ax, v) + 1e-6);
	wp = c + s * UV.x * R; sx = vec4(s, UV.x); vd = normalize(cross(s, ax)); vd *= sign(dot(vd, v) + 1e-6); cov = clamp(UV.y / R * 1.3, 0.0, 1.0); VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}
void fragment() {
	vec3 n = normalize(sx.xyz * sx.w + vd * sqrt(max(1.0 - sx.w * sx.w, 0.02))); vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); vec3 a = COLOR.rgb * COLOR.rgb;
	ALBEDO = a * tt; EMISSION = ALBEDO * lamplight(wp, n); ROUGHNESS = 0.55; METALLIC = 0.0; SPECULAR = 0.4; f0_v = 0.03; NORMAL = normalize(mat3(VIEW_MATRIX) * n); FOG = ap; sunv = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); trans_k = 0.0; ALPHA = cov;
}
