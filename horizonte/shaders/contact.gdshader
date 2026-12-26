shader_type spatial;
render_mode unshaded, blend_mul, depth_draw_never, shadows_disabled, fog_disabled, world_vertex_coords;
// The darkness below a vehicle or a person, which the sun's shadow map cannot give in the shade.
uniform vec2 half_size = vec2(0.9, 2.1);
uniform float soft = 0.5;
uniform float strength = 0.75;
varying vec2 q;
void vertex() { q = UV * 2.0 - 1.0; VERTEX += normalize(MAIN_CAM_INV_VIEW_MATRIX[3].xyz - VERTEX) * 0.06; }
void fragment() { vec2 p = abs(q) * (half_size + soft) - half_size + soft * 0.6; float d = length(max(p, 0.0)); float a = 1.0 - smoothstep(0.0, soft * 1.5, d); ALBEDO = vec3(1.0 - strength * a * a); }
