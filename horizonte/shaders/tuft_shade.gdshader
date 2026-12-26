shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_lambert, specular_schlick_ggx;
#define TREE_SHADE
#include "tuft.gdshaderinc"
