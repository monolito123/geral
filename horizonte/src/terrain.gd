class_name Terrain
extends Node3D
## Continuous level-of-detail terrain: a quadtree of 32 x 32 patches whose vertices read the height map on the GPU.

var k := 2.5
var mat: ShaderMaterial
var _full: ArrayMesh
var _quart: ArrayMesh
var _pool: Array[RID] = []
var _used := 0
var _last := Vector3.INF
var _lv: Array[PackedInt32Array] = []           # min/max pyramid

func setup(quality: int) -> void:
	k = [1.7, 2.1, 2.7, 3.4][quality]
	mat = ShaderMaterial.new(); mat.shader = load("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("g_alb", World.ground.alb); mat.set_shader_parameter("g_nrm", World.ground.nrm); mat.set_shader_parameter("g_mean", World.ground.mean)
	mat.set_shader_parameter("lod_k", k); mat.set_shader_parameter("detail_end", [160.0, 260.0, 420.0, 620.0][quality]); mat.set_shader_parameter("hq", quality > 0)
	_full = _patch(32); _quart = _patch(16); _pyramid()

func _patch(n: int) -> ArrayMesh:
	var v := PackedVector3Array(); var ix := PackedInt32Array()
	for y in n + 1: for x in n + 1: v.append(Vector3(x, 0, y))
	for y in n: for x in n:
		var a := y * (n + 1) + x; ix.append_array([a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1])
	var a := []; a.resize(Mesh.ARRAY_MAX); a[Mesh.ARRAY_VERTEX] = v; a[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES if false else 0); m.surface_set_material(0, mat); return m

func _pyramid() -> void:
	var n := 512; var b := World.bounds; var L := PackedInt32Array(); L.resize(n * n)
	for i in n * n: L[i] = b.decode_u16(i * 4) | (b.decode_u16(i * 4 + 2) << 16)
	_lv.append(L)
	while n > 1:
		var p := _lv[-1]; var m := n / 2; var o := PackedInt32Array(); o.resize(m * m)
		for y in m: for x in m:
			var i := y * 2 * n + x * 2; var a := p[i]; var c := p[i + 1]; var d := p[i + n]; var e := p[i + n + 1]
			o[y * m + x] = mini(mini(a & 0xffff, c & 0xffff), mini(d & 0xffff, e & 0xffff)) | (maxi(maxi((a >> 16) & 0xffff, (c >> 16) & 0xffff), maxi((d >> 16) & 0xffff, (e >> 16) & 0xffff)) << 16)
		_lv.append(o); n = m

func update(cam: Vector3) -> void:
	if cam.distance_squared_to(_last) < 9.0: return
	_last = cam; var was := _used; _used = 0
	_visit(9, 0, 0, cam)
	for i in range(_used, was): RenderingServer.instance_set_visible(_pool[i], false)

func _visit(l: int, x: int, y: int, c: Vector3) -> bool:
	var s := 64.0 * (1 << l); var q := _lv[l][y * (512 >> l) + x]; var lo := (q & 0xffff) * World.Q + World.LO - 2.5; var hi := ((q >> 16) & 0xffff) * World.Q + World.LO + 2.5
	var x0 := x * s - World.HALF; var z0 := y * s - World.HALF
	var d := Vector3(maxf(maxf(x0 - c.x, c.x - x0 - s), 0.0), maxf(maxf(lo - c.y, c.y - hi), 0.0), maxf(maxf(z0 - c.z, c.z - z0 - s), 0.0)).length()
	if l < 9 and d > k * s: return false
	if hi < -45.0 and l > 1: return true          # deep sea floor is never seen
	if l == 0 or d > k * s * 0.5: _emit(_full, x0, z0, s / 32.0, 32, lo, hi); return true
	for j in 2: for i in 2:
		if not _visit(l - 1, x * 2 + i, y * 2 + j, c): _emit(_quart, x0 + i * s * 0.5, z0 + j * s * 0.5, s / 32.0, 16, lo, hi)
	return true

func _emit(m: ArrayMesh, x0: float, z0: float, s: float, n: int, lo: float, hi: float) -> void:
	var r: RID
	if _used < _pool.size(): r = _pool[_used]
	else:
		r = RenderingServer.instance_create(); RenderingServer.instance_set_scenario(r, get_world_3d().scenario); RenderingServer.instance_geometry_set_cast_shadows_setting(r, RenderingServer.SHADOW_CASTING_SETTING_OFF); _pool.append(r)
	RenderingServer.instance_set_base(r, m.get_rid()); RenderingServer.instance_set_transform(r, Transform3D(Basis.from_scale(Vector3(s, 1, s)), Vector3(x0, 0, z0)))
	RenderingServer.instance_set_custom_aabb(r, AABB(Vector3(0, lo, 0), Vector3(n, hi - lo, n))); RenderingServer.instance_set_visible(r, true); _used += 1

func _exit_tree() -> void:
	for r in _pool: RenderingServer.free_rid(r)
