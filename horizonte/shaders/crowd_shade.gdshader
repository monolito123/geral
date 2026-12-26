shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled;
// People of the next simpler model that only throw shadows, a little thinner than the visible ones.
#define CROWD
#define SHADE
#include "person.gdshaderinc"
void fragment() { ALBEDO = vec3(0.0); }
