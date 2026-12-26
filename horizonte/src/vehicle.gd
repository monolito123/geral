class_name Vehicle
extends RigidBody3D
## Common to everything that can be driven, sailed or flown.
var title := ""
var driven := false                            # the player sits in it
var seat := Vector3(0.36, 0.95, -0.05)         # eyes of the driver
var door := Vector3(1.9, 0.3, 0.0)             # where one stands before getting in
var chase := Vector3(0.0, 1.25, 5.6)           # look-at height and distance of the outside camera
var reach := 4.0                               # how close one has to be to get in
var throttle := 0.0; var brake := 0.0; var steer := 0.0; var hand := false; var lift := 0.0
var speed := 0.0
var vis := Node3D.new()                        # everything that is seen
static var game: Node                          # main.gd

func input(_dt: float) -> void: pass
func enter() -> void: driven = true; sleeping = false; freeze = false
func leave() -> void: driven = false; throttle = 0.0; brake = 0.0; steer = 0.0
func info() -> Dictionary: return {}
## how the driver sits or stands, see Walker._controls; and the change between inside and outside view
func stance() -> Dictionary: return {}
func view(_inside: bool) -> void: pass
func place(t: Transform3D) -> void:
	freeze = false; global_transform = t; linear_velocity = Vector3.ZERO; angular_velocity = Vector3.ZERO; PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, t); reset_physics_interpolation()

static var _dg: Texture2D
static func digits() -> Texture2D:
	if _dg == null: var i := World.webp("res://data/veh/digits.webp"); i.convert(Image.FORMAT_R8); i.generate_mipmaps(); _dg = ImageTexture.create_from_image(i)
	return _dg
static func mesh(p: String) -> Mesh: return load("res://data/veh/%s.res" % p)
static func paint(shader := "vehicle") -> ShaderMaterial: return Surf.mat(shader)
static func inst(m: Mesh, parent: Node3D, mats: Array, from := 0.0, to := 0.0, shadow := true) -> MeshInstance3D:
	var n := MeshInstance3D.new(); n.mesh = m
	for i in m.get_surface_count(): n.set_surface_override_material(i, mats[mini(i, mats.size() - 1)])
	n.visibility_range_begin = from; n.visibility_range_end = to
	if from > 0.0: n.visibility_range_begin_margin = from * 0.04
	if to > 0.0: n.visibility_range_end_margin = to * 0.04
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; parent.add_child(n); return n
static func contact(parent: Node3D, half: Vector2, soft: float, strength: float, y := 0.02) -> MeshInstance3D:
	var n := MeshInstance3D.new(); var q := PlaneMesh.new(); q.size = (half + Vector2(soft, soft)) * 2.0; n.mesh = q; var m := ShaderMaterial.new(); m.shader = load("res://shaders/contact.gdshader"); m.set_shader_parameter("half_size", half); m.set_shader_parameter("soft", soft); m.set_shader_parameter("strength", strength); m.render_priority = -2
	n.material_override = m; n.position.y = y; n.visibility_range_end = 70.0; n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; parent.add_child(n); return n
## kind of ground at a place: 0 asphalt, 1 gravel and rock, 2 grass and earth, 3 sand, 4 snow
static func surface(x: float, z: float) -> int:
	if City.inside(x, z) or game == null or game.scatter.paved(x, z) < 4.6: return 0
	if World.snow(x, z) > 0.30: return 4
	if World.desert(x, z) > 0.45: return 3
	return 1 if World.bare(x, z) > 0.55 else 2
