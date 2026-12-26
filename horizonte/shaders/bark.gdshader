shader_type spatial;
render_mode world_vertex_coords, cull_back, diffuse_lambert, specular_schlick_ggx;
#include "flora.gdshaderinc"
#include "light.gdshaderinc"
#include "lamps.gdshaderinc"
// Trunks, rocks and logs: anything solid that is scattered.
uniform sampler2D alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nrm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_n = true;
uniform vec2 band = vec2(-10.0, 28.0);
uniform float blend = 1.6;
uniform float sway_k = 1.0;
uniform bool grow = false;
uniform vec3 gain = vec3(1.0);
uniform float tint_k = 0.0;                   // rocks take on the colour of the ground
uniform vec3 mean_col = vec3(0.12);
uniform float rough = 0.9;
varying flat vec4 rot; varying flat vec3 tint; varying float ao; varying float up;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz, cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz; float d = distance(cam, o);
	if (grow) VERTEX = o + (VERTEX - o) * (1.0 - smoothstep(band.y * 0.8, band.y, d));
	VERTEX += sway(o, VERTEX.y - o.y, 0.0, 0.0) * sway_k; rot = vec4(0.0, 0.0, d, INSTANCE_CUSTOM.w); ao = COLOR.r; up = VERTEX.y - o.y;
	sunv = terrain_sun(world_uv(o.xz)) * clouds_sun(o); trans_k = 0.0; vec3 m = macro_at(o.xz, 1.0); tint = mix(vec3(1.0), clamp(m / mean_col, vec3(0.45), vec3(2.6)), tint_k) * gain;
	NORMAL = normalize(NORMAL);
}
vec3 bump(vec3 N, vec3 V, vec2 uv, vec3 m) {
	vec3 dp1 = dFdx(V), dp2 = dFdy(V); vec2 d1 = dFdx(uv), d2 = dFdy(uv); vec3 a = cross(dp2, N), b = cross(N, dp1), T = a * d1.x + b * d2.x, B = a * d1.y + b * d2.y;
	float k = inversesqrt(max(max(dot(T, T), dot(B, B)), 1e-12)); return normalize(N * m.z + (T * m.x - B * m.y) * k);
}
void fragment() {
	if (!grow) { float g = ign(FRAGCOORD.xy); if (g < 1.0 - smoothstep(band.x, band.x + blend, rot.z) || g >= 1.0 - smoothstep(band.y, band.y + blend, rot.z)) discard; }
	vec3 c = texture(alb, UV).rgb, n = NORMAL; if (has_n) { vec3 t = texture(nrm, UV).xyz * 2.0 - 1.0; n = bump(NORMAL, VERTEX, UV, vec3(t.xy, sqrt(max(1.0 - dot(t.xy, t.xy), 0.05)))); }
	vec3 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, p, tt); float foot = smoothstep(-0.1, 0.9, up);
	ALBEDO = c * tint * tt; EMISSION = ALBEDO * lamplight(p, vec3(0.0)) * ao; ROUGHNESS = rough; SPECULAR = 0.35; f0_v = 0.025; METALLIC = 0.0; AO = ao * mix(0.45, 1.0, foot); AO_LIGHT_AFFECT = 0.4; NORMAL = n; FOG = ap;
}
