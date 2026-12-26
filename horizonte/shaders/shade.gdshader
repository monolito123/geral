shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled;
// Simple stand-ins that only throw shadows. They are drawn a little smaller, so that the detailed model in the same place does not get spots from them.
uniform float inset = 0.03;
void vertex() { VERTEX -= NORMAL * inset; }
void fragment() { ALBEDO = vec3(0.0); }
