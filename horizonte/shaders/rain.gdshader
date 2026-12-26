shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;
// Rain and snowflakes in a box that wraps around the viewer. One quad per drop: VERTEX.xy corner, NORMAL seed.
#include "atmos.gdshaderinc"
uniform vec3 eye; uniform vec3 fall = vec3(0.0, -8.5, 0.0); uniform vec3 moved; uniform vec3 speed; uniform float snow = 0.0; uniform float amount = 1.0; uniform float box = 16.0;
varying float k; varying vec3 lit;
void vertex() {
	vec3 s = NORMAL * 0.5 + 0.5; float sz = mix(0.8, 1.25, fract(s.x * 91.7)); vec3 c = mod(s * box + moved * sz - eye, box) - box * 0.5; if (snow > 0.5) c += vec3(sin(TIME * 1.3 + s.y * 40.0), 0.0, cos(TIME * 1.1 + s.z * 40.0)) * 0.22;
	vec3 w = eye + c, V = normalize(c + 1e-4), rel = fall * sz - speed; float d = length(c); vec3 ax = snow > 0.5 ? normalize(cross(V, vec3(0.3, 1.0, 0.2))) : normalize(rel), side = normalize(cross(V, ax) + 1e-5); if (snow > 0.5) ax = cross(side, V);
	float L = snow > 0.5 ? 0.011 + length(speed) * 0.0012 : length(rel) * 0.0105, W = snow > 0.5 ? 0.011 : max(0.0016, d * 0.00055); w += side * VERTEX.x * W + ax * VERTEX.y * L; k = step(s.y, amount) * smoothstep(0.35, 1.2, d) * smoothstep(box * 0.5, box * 0.36, d);
	vec3 up = textureLod(sky_src, sky_uv(vec3(V.x, max(V.y, 0.15), V.z), 10.0), 0.0).rgb; lit = (up * 0.9 + sun_rad * 0.10) * mix(1.15, 1.6, snow) + 0.0002; VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz; if (k < 0.01) VERTEX = vec3(0.0, 0.0, 1.0);
}
void fragment() { vec2 p = UV * 2.0 - 1.0; float a = snow > 0.5 ? smoothstep(1.0, 0.2, dot(p, p)) * 0.85 : (1.0 - p.x * p.x) * (1.0 - p.y * p.y) * 0.34; ALBEDO = lit; ALPHA = a * k; }
