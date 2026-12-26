class_name Surf
extends Object
## Textures shared by all built surfaces, and a small mesh builder.
static var alb: Texture2DArray
static var nrm: Texture2DArray
static var rooms: Texture2DArray; static var signs: Texture2D; static var quality := 2; static var relief := 0.0            # interiors behind windows, names of shops
static var shadow_end := 240.0

static func load_all(small: bool) -> void:
	var a := []; var n := []
	for i in 32: a.append("res://data/city/a_%02d.ktx2" % i); n.append("res://data/city/n_%02d.ktx2" % i)
	alb = Tex.array(a, 1 if small else 0); nrm = Tex.array(n, 1 if small else 0)
	var r := []; for i in 17: r.append("res://data/city/room_%02d.ktx2" % i)
	rooms = Tex.array(r, 1 if small else 0); var g := World.gray("res://data/city/signs.webp"); g.generate_mipmaps(); signs = ImageTexture.create_from_image(g)

static func bind(m: ShaderMaterial) -> ShaderMaterial:
	m.set_shader_parameter("c_alb", alb); m.set_shader_parameter("c_nrm", nrm); m.set_shader_parameter("SHADOW_END", shadow_end); m.set_shader_parameter("rooms", rooms); m.set_shader_parameter("signs", signs); m.set_shader_parameter("relief_end", relief); return m

static func mat(shader: String) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load("res://shaders/%s.gdshader" % shader); return bind(m)

## Collects quads; every vertex may carry up to three float4 custom channels.
class Builder:
	var V := PackedVector3Array(); var N := PackedVector3Array(); var U := PackedVector2Array(); var U2 := PackedVector2Array(); var C := [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]; var I := PackedInt32Array()
	func vert(p: Vector3, n: Vector3, a := Vector4.ZERO, u2 := Vector2.ZERO, u := Vector2.ZERO) -> int:
		V.append(p); N.append(n); U.append(u); U2.append(u2); C[0].append_array([a.x, a.y, a.z, a.w]); return V.size() - 1
	func more(b: Vector4, c: Vector4, count: int) -> void:
		for i in count: C[1].append_array([b.x, b.y, b.z, b.w]); C[2].append_array([c.x, c.y, c.z, c.w])
	## four corners in order around the face; the winding is corrected from the normal
	func quad(a: int, b: int, c: int, d: int, w := []) -> void:
		var p: Vector3 = V[b] - V[a] if w.is_empty() else w[1] - w[0]; var q: Vector3 = V[c] - V[a] if w.is_empty() else w[2] - w[0]
		if p.cross(q).dot(N[a]) > 0.0: I.append_array([a, c, b, a, d, c])
		else: I.append_array([a, b, c, a, c, d])
	func commit(custom: int, m: Material, into: ArrayMesh = null) -> ArrayMesh:
		var A := []; A.resize(Mesh.ARRAY_MAX); A[Mesh.ARRAY_VERTEX] = V; A[Mesh.ARRAY_NORMAL] = N; A[Mesh.ARRAY_TEX_UV] = U; A[Mesh.ARRAY_TEX_UV2] = U2; A[Mesh.ARRAY_INDEX] = I; var f := 0
		for i in custom: A[Mesh.ARRAY_CUSTOM0 + i] = C[i]; f |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << (Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + i * Mesh.ARRAY_FORMAT_CUSTOM_BITS)
		var r := into if into != null else ArrayMesh.new(); r.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, A, [], {}, f); r.surface_set_material(r.get_surface_count() - 1, m); return r
