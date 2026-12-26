class_name Grass
extends Node3D
## Rings of grass tiles around the camera: dense small tufts close by, wider ones further out.
var _rings := []
static var paved := PackedByteArray()          # metres to the nearest paved surface * 8, one byte every 8 m
func setup(quality: int) -> void:
	var pv := World.gray("res://data/world/paved.webp"); paved = pv.get_data(); World._set_global(&"w_paved", World._tex(pv, false))
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/flora/plants.json")); var mean := PackedVector3Array()
	for c: Array in info.ground: mean.append(Vector3(c[0], c[1], c[2]))
	#            tile, patches per tile, from, to, smallest and largest size
	var R: Array = [[[8.0, 360, 0.0, 20.0, 0.80, 1.25]], [[8.0, 640, 0.0, 22.0, 0.72, 1.15], [16.0, 620, 15.0, 46.0, 1.1, 1.7]], [[8.0, 1000, 0.0, 26.0, 0.66, 1.10], [16.0, 1100, 18.0, 68.0, 1.05, 1.65]], [[8.0, 1500, 0.0, 34.0, 0.62, 1.05], [16.0, 1800, 25.0, 100.0, 1.0, 1.65]]][quality]
	for r: Array in R:
		var m := ShaderMaterial.new(); m.shader = load("res://shaders/tuft.gdshader" if quality < 2 else "res://shaders/tuft_shade.gdshader"); m.set_shader_parameter("tile", r[0]); m.set_shader_parameter("band", Vector2(r[2], r[3])); m.set_shader_parameter("size", Vector2(r[4], r[5])); m.set_shader_parameter("mean_col", mean); m.set_shader_parameter("atlas", Tex.load2d("res://data/flora/ground_a.ktx2"))
		var mesh := _tile(r[0], r[1]); mesh.surface_set_material(0, m); var M := 2 * ceili(r[3] / r[0]) + 1; var n := []
		for i in M * M: var o := MeshInstance3D.new(); o.mesh = mesh; o.visible = false; o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; o.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(o); n.append(o)
		_rings.append({nodes = n, M = M, tile = r[0], from = r[2], to = r[3], last = Vector2i(1 << 30, 0)})

func _tile(T: float, count: int) -> ArrayMesh:
	var g := RandomNumberGenerator.new(); g.seed = int(T * 100) + count; var v := PackedVector3Array(); var u := PackedVector2Array(); var u2 := PackedVector2Array(); var ix := PackedInt32Array(); var side := ceili(sqrt(count))
	for q in count:
		var x := (q % side + g.randf()) / side * T; var z := (q / side + g.randf()) / ceilf(float(count) / side) * T; var a := g.randf(); var rk := g.randf(); var b := v.size()
		for c: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)]: v.append(Vector3(x, c.y, z)); u.append(Vector2(c.x, 0)); u2.append(Vector2(a, rk))
		ix.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_TEX_UV] = u; arr[Mesh.ARRAY_TEX_UV2] = u2; arr[Mesh.ARRAY_INDEX] = ix; var nn := PackedVector3Array(); nn.resize(v.size()); nn.fill(Vector3.UP); arr[Mesh.ARRAY_NORMAL] = nn
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr); return m

## true where nothing can grow on the whole tile: streets, runways, open water
func _bare(x: float, z: float, T: float) -> bool:
	var a := clampi(floori(x / 8.0 + 2048.0), 0, 4094); var b := clampi(floori(z / 8.0 + 2048.0), 0, 4094); var n := int(T / 8.0) + 1; var dry := 0
	for j in n + 1:
		for i in n + 1:
			if paved[mini(b + j, 4095) * 4096 + mini(a + i, 4095)] < 28: dry += 1
			elif World.base_height((a + i - 2048) * 8.0, (b + j - 2048) * 8.0) > 0.8: return false
	return true

func update(cam: Vector3) -> void:
	var low := cam.y - World.base_height(cam.x, cam.z) < 45.0; visible = low
	if not low: return
	for r: Dictionary in _rings:
		var T: float = r.tile; var c := Vector2i(floori(cam.x / T * 2.0), floori(cam.z / T * 2.0))
		if c == r.last: continue
		r.last = c; var M: int = r.M; var h := M / 2; c = Vector2i(floori(cam.x / T), floori(cam.z / T))
		for j in M:
			for i in M:
				var ti := c.x + i - h; var tj := c.y + j - h; var o: MeshInstance3D = r.nodes[posmod(tj, M) * M + posmod(ti, M)]; var x := ti * T; var z := tj * T
				var nx := clampf(cam.x, x, x + T) - cam.x; var nz := clampf(cam.z, z, z + T) - cam.z; var fx := maxf(absf(x - cam.x), absf(x + T - cam.x)); var fz := maxf(absf(z - cam.z), absf(z + T - cam.z))
				o.visible = nx * nx + nz * nz < pow(r.to + T * 0.5, 2) and fx * fx + fz * fz > pow(maxf(r.from * 0.9 - T * 0.5, 0.0), 2)
				if o.visible and _bare(x, z, T): o.visible = false
				if o.visible: var y := World.base_height(x + T * 0.5, z + T * 0.5); o.position = Vector3(x, 0, z); o.custom_aabb = AABB(Vector3(-1, y - T - 2.5, -1), Vector3(T + 2, T * 2 + 5.5, T + 2))
