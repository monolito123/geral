class_name Glow
extends Node3D
## Lights that are seen, not lights that light: street lamps, runways, beacons. Everything ends up in one MultiMesh per square kilometre.
var _p := {}
static var _quad: QuadMesh
static func quad() -> QuadMesh:
	if _quad == null: _quad = QuadMesh.new(); _quad.size = Vector2(2, 2); var m := ShaderMaterial.new(); m.shader = load("res://shaders/glow.gdshader"); m.render_priority = 4; _quad.material = m
	return _quad
## colour (linear), radius in metres, strength, flash period in seconds (a divisor of 120), visible by day 0..1
func add(p: Vector3, c: Color, r := 0.35, s := 0.05, flash := 0.0, day := 0.0) -> void:
	var k := Vector2i(floori(p.x / 1000.0), floori(p.z / 1000.0)); if not _p.has(k): _p[k] = PackedFloat32Array()
	_p[k].append_array([1, 0, 0, p.x, 0, 1, 0, p.y, 0, 0, 1, p.z, c.r, c.g, c.b, r * 0.25, s, flash, fposmod(p.x * 0.137 + p.z * 0.071, 1.0), day])
func build() -> void:
	for k: Vector2i in _p:
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.use_custom_data = true; mm.mesh = quad(); mm.instance_count = _p[k].size() / 20; mm.buffer = _p[k]
		var n := MultiMeshInstance3D.new(); n.multimesh = mm; n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; n.visibility_range_end = 11000.0; add_child(n)
	_p.clear()
