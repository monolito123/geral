shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;
// Dust, powder snow, spray and smoke: soft balls that always face the viewer, lit by the sun from the side it stands on.
#include "atmos.gdshaderinc"
global uniform sampler2D w_detail : filter_linear_mipmap, repeat_enable;
uniform vec4 floor_ = vec4(0.0, 1.0, 0.0, -10000.0);       // plane of the ground: the puff fades out before it cuts into it
uniform float dense = 0.5;                                  // how much structure is in it: 0 fog, 1 droplets
uniform float glow = 0.0;                                   // fire
varying vec3 lit; varying float above; varying vec2 ofs; varying vec3 sunv3; varying vec4 fogv;
void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz; float s = length(MODEL_MATRIX[0].xyz), a = INSTANCE_CUSTOM.x + float(INSTANCE_ID) * 1.7, ca = cos(a), sa = sin(a); vec2 q = VERTEX.xy * s; q = vec2(q.x * ca - q.y * sa, q.x * sa + q.y * ca);
	vec3 r = INV_VIEW_MATRIX[0].xyz, u = INV_VIEW_MATRIX[1].xyz, w = c + r * q.x + u * q.y; above = dot(w, floor_.xyz) - floor_.w; ofs = vec2(fract(float(INSTANCE_ID) * 0.377), fract(float(INSTANCE_ID) * 0.713));
	vec3 L = sun_dir, vl = (VIEW_MATRIX * vec4(L, 0.0)).xyz; sunv3 = vec3(vl.x * ca + vl.y * sa, -vl.x * sa + vl.y * ca, vl.z); vec3 V = normalize(w - CAMERA_POSITION_WORLD); float m = pow(max(dot(V, L), 0.0), 6.0); vec3 up = textureLod(sky_src, sky_uv(vec3(0.0, 1.0, 0.0), 10.0), 0.0).rgb, hz = textureLod(sky_src, sky_uv(vec3(V.x, 0.05, V.z), 10.0), 0.0).rgb;
	float sv = terrain_sun(world_uv(c.xz)) * clouds_sun(c); lit = sun_rad * sv * (0.42 + 1.3 * m); fogv.rgb = (up + hz) * 0.55 + 0.0002; vec3 t; vec4 f = aerial(CAMERA_POSITION_WORLD, w, t); fogv.a = f.a; VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0; float r2 = dot(p, p); if (r2 > 1.0) discard; float n = texture(w_detail, UV * 0.33 + ofs).b, n2 = texture(w_detail, UV * 1.35 + ofs.yx + n * 0.12).b; vec3 N = vec3(p.x, -p.y, sqrt(1.0 - r2)); float wrap = clamp(dot(N, sunv3) * 0.45 + 0.62 + (n - 0.5) * 0.7, 0.1, 1.4);
	float a = pow(1.0 - r2, 1.4) * mix(1.0, smoothstep(0.25, 0.75, n * 0.65 + n2 * 0.55 - r2 * 0.25), dense); ALBEDO = COLOR.rgb * (lit * wrap + fogv.rgb) + glow * COLOR.rgb; ALPHA = clamp(a * COLOR.a * smoothstep(0.0, 0.5, above) * (1.0 - fogv.a * 0.6), 0.0, 1.0);
}
