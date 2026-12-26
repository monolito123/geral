class_name Solid
extends RefCounted
## Builds meshes from boxes, cylinders, tubes and sweeps. Every vertex carries its material, so one draw call covers a whole structure.
var V := PackedVector3Array(); var N := PackedVector3Array(); var C := PackedColorArray(); var U := PackedVector2Array(); var U2 := PackedVector2Array(); var I := PackedInt32Array()
var shapes := []                               # [Transform3D, half extents]
var xf := Transform3D.IDENTITY                 # applied to everything that is added
var _c := Color(0.5, 0.5, 0.5, 0); var _u := Vector2(-1, 0.4); var _u2 := Vector2(0.8, 0.0)

## layer of the city materials (-1 plain paint), tint up to 4, roughness, metal, texture repeats per metre, light at night
func look(layer: int, tint := Vector3.ONE, rough := 0.8, metal := 0.0, scale := 0.45, glow := 0.0) -> Solid:
	_c = Color(sqrt(tint.x * 0.25), sqrt(tint.y * 0.25), sqrt(tint.z * 0.25), glow); _u = Vector2(layer, scale); _u2 = Vector2(rough, metal); return self

func _v(p: Vector3, n: Vector3) -> int: V.append(xf * p); N.append((xf.basis * n).normalized()); C.append(_c); U.append(_u); U2.append(_u2); return V.size() - 1

## corners in order around the face; the winding follows the normal
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n := Vector3.ZERO) -> void:
	var m := (c - a).cross(b - a); if n == Vector3.ZERO: n = m
	if m.length_squared() < 1e-12: m = (d - a).cross(c - a)
	var i := _v(a, n); _v(b, n); _v(c, n); _v(d, n)
	if m.dot(n) >= 0.0: I.append_array([i, i + 1, i + 2, i, i + 2, i + 3])
	else: I.append_array([i, i + 2, i + 1, i, i + 3, i + 2])

func tri(a: Vector3, b: Vector3, c: Vector3, n := Vector3.ZERO) -> void:
	var m := (c - a).cross(b - a); if n == Vector3.ZERO: n = m
	var i := _v(a, n); _v(b, n); _v(c, n); I.append_array([i, i + 1, i + 2] if m.dot(n) >= 0.0 else [i, i + 2, i + 1])

func box(c: Vector3, h: Vector3, b := Basis.IDENTITY, solid := false) -> void:
	for f: Array in [[b.x, b.y, b.z, h.x, h.y, h.z], [-b.x, b.y, b.z, h.x, h.y, h.z], [b.y, b.x, b.z, h.y, h.x, h.z], [-b.y, b.x, b.z, h.y, h.x, h.z], [b.z, b.x, b.y, h.z, h.x, h.y], [-b.z, b.x, b.y, h.z, h.x, h.y]]:
		var o: Vector3 = c + f[0] * f[3]; var p: Vector3 = f[1] * f[4]; var q: Vector3 = f[2] * f[5]; quad(o - p - q, o + p - q, o + p + q, o - p + q, f[0])
	if solid: shapes.append([xf * Transform3D(b, c), h])

## a beam between two points
func beam(a: Vector3, b: Vector3, w: float, h: float, solid := false) -> void:
	var z := (b - a).normalized(); var x := Vector3.UP.cross(z) if absf(z.y) < 0.99 else Vector3.RIGHT; x = x.normalized(); box((a + b) * 0.5, Vector3(w, h, a.distance_to(b)) * 0.5, Basis(x, z.cross(x), z), solid)

func cyl(a: Vector3, b: Vector3, ra: float, rb: float, seg := 10, caps := true) -> void:
	var z := (b - a).normalized(); var x := (Vector3.UP.cross(z) if absf(z.y) < 0.99 else Vector3.RIGHT).normalized(); var y := z.cross(x); var L := a.distance_to(b); var o := V.size()
	for i in seg + 1: var t := TAU * i / seg; var d := x * cos(t) + y * sin(t); var n := (d + z * (ra - rb) / L).normalized(); _v(a + d * ra, n); _v(b + d * rb, n)
	for i in seg: var k := o + i * 2; I.append_array([k, k + 1, k + 2, k + 1, k + 3, k + 2])
	if caps:
		for e: Array in [[a, ra, -z, false], [b, rb, z, true]]:
			if e[1] < 0.004: continue
			var c0 := _v(e[0], e[2])
			for i in seg + 1: var t := TAU * i / seg; _v(e[0] + (x * cos(t) + y * sin(t)) * float(e[1]), e[2])
			for i in seg: I.append_array([c0, c0 + i + 2, c0 + i + 1] if e[3] else [c0, c0 + i + 1, c0 + i + 2])

func tube(p: PackedVector3Array, r: float, seg := 6) -> void:
	var o := V.size(); var up := Vector3.UP
	for i in p.size():
		var z := (p[mini(i + 1, p.size() - 1)] - p[maxi(i - 1, 0)]).normalized(); var x := up.cross(z); x = x.normalized() if x.length_squared() > 1e-4 else Vector3.RIGHT; var y := z.cross(x)
		for k in seg + 1: var t := TAU * k / seg; var d := x * cos(t) + y * sin(t); _v(p[i] + d * r, d)
	for i in p.size() - 1:
		for k in seg: var a := o + i * (seg + 1) + k; var b := a + seg + 1; I.append_array([a, b, a + 1, b, b + 1, a + 1])

## a solid of revolution around the local y axis through c; profile: (radius, height) from the bottom up
func lathe(c: Vector3, prof: PackedVector2Array, seg := 16) -> void:
	for i in prof.size() - 1:
		if prof[i].distance_to(prof[i + 1]) > 0.0: cyl(c + Vector3.UP * prof[i].y, c + Vector3.UP * (prof[i + 1].y + (0.0005 if is_equal_approx(prof[i].y, prof[i + 1].y) else 0.0)), prof[i].x, prof[i + 1].x, seg, false)

func mesh(m: Material, into: ArrayMesh = null, nm := "") -> ArrayMesh:
	var r := into if into != null else ArrayMesh.new()
	if V.is_empty(): return r
	var A := []; A.resize(Mesh.ARRAY_MAX); A[Mesh.ARRAY_VERTEX] = V; A[Mesh.ARRAY_NORMAL] = N; A[Mesh.ARRAY_COLOR] = C; A[Mesh.ARRAY_TEX_UV] = U; A[Mesh.ARRAY_TEX_UV2] = U2; A[Mesh.ARRAY_INDEX] = I
	r.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, A); r.surface_set_material(r.get_surface_count() - 1, m); if nm != "": r.surface_set_name(r.get_surface_count() - 1, nm)
	return r

static var _mat: ShaderMaterial
static func material() -> ShaderMaterial:
	if _mat == null: _mat = Surf.mat("solid")
	return _mat

## thin ropes: [from, to, radius, colour]; they stay smooth lines at any distance
static func ropes(parent: Node3D, list: Array, far := 0.0) -> MeshInstance3D:
	var V := PackedVector3Array(); var N := PackedVector3Array(); var U := PackedVector2Array(); var C := PackedColorArray(); var I := PackedInt32Array()
	for r: Array in list:
		var ax: Vector3 = (r[1] - r[0]).normalized(); var b := V.size(); var c: Vector3 = r[3]; var k := Color(sqrt(c.x), sqrt(c.y), sqrt(c.z))
		for p: Vector3 in [r[0], r[1]]: for e: float in [-1.0, 1.0]: V.append(p); N.append(ax); U.append(Vector2(e, r[2])); C.append(k)
		I.append_array([b, b + 1, b + 2, b + 2, b + 1, b + 3])
	var a := []; a.resize(Mesh.ARRAY_MAX); a[Mesh.ARRAY_VERTEX] = V; a[Mesh.ARRAY_NORMAL] = N; a[Mesh.ARRAY_TEX_UV] = U; a[Mesh.ARRAY_COLOR] = C; a[Mesh.ARRAY_INDEX] = I
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a); m.surface_set_material(0, Surf.mat("rope")); var n := place(parent, m, Transform3D.IDENTITY, far, false); n.extra_cull_margin = 2.0; return n

static func place(parent: Node3D, m: Mesh, at := Transform3D.IDENTITY, far := 0.0, shadow := true) -> MeshInstance3D:
	var n := MeshInstance3D.new(); n.mesh = m; n.transform = at; n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; n.visibility_range_end = far; n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; parent.add_child(n); return n

static func many(parent: Node3D, m: Mesh, at: Array, far := 0.0, colors := PackedColorArray(), shadow := true) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = not colors.is_empty(); mm.mesh = m; mm.instance_count = at.size()
	for i in at.size():
		mm.set_instance_transform(i, at[i]); if mm.use_colors: mm.set_instance_color(i, colors[i])
	var n := MultiMeshInstance3D.new(); n.multimesh = mm; n.visibility_range_end = far; n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; parent.add_child(n); return n
