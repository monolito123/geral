class_name Statics
extends RefCounted
## One immovable physics body with many shapes, without a scene node for each.
var body: RID
var _s: Array[RID] = []
func _init(layer := 1) -> void: body = PhysicsServer3D.body_create(); PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC); PhysicsServer3D.body_set_collision_layer(body, layer); PhysicsServer3D.body_set_collision_mask(body, 0)
func box(at: Transform3D, h: Vector3) -> void: var s := PhysicsServer3D.box_shape_create(); PhysicsServer3D.shape_set_data(s, h); PhysicsServer3D.body_add_shape(body, s, at.orthonormalized()); _s.append(s)
func solid(b: Solid, at := Transform3D.IDENTITY) -> void:
	for x: Array in b.shapes: box(at * x[0], x[1])
func faces(f: PackedVector3Array, at := Transform3D.IDENTITY) -> void: var s := PhysicsServer3D.concave_polygon_shape_create(); PhysicsServer3D.shape_set_data(s, {faces = f, backface_collision = true}); PhysicsServer3D.body_add_shape(body, s, at); _s.append(s)
func enter(n: Node3D) -> void: PhysicsServer3D.body_set_space(body, n.get_world_3d().space)
func free_all() -> void:
	if body.is_valid(): PhysicsServer3D.free_rid(body)
	for s in _s: PhysicsServer3D.free_rid(s)
	_s.clear(); body = RID()
