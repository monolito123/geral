class_name Scatter
extends Node3D
## Ferns, bushes, saplings, rocks and logs around the player, listed by a worker thread from the ground-plant map.
#            mesh, texture, foliage, smallest, largest, follows the slope, tint by the ground, radius for collisions
const K := [["fern_0", "fern", true, 0.9, 1.5, 0.7, 0.35, 0.0], ["fern_1", "fern", true, 0.8, 1.3, 0.7, 0.35, 0.0], ["fern_2", "fern", true, 0.8, 1.4, 0.7, 0.35, 0.0], ["bush", "", true, 0.6, 1.25, 0.2, 0.5, 0.0], ["sage", "", true, 0.6, 1.3, 0.2, 0.25, 0.0], ["fir_s", "", true, 0.22, 0.60, 0.0, 0.5, 0.0],
	["rock_0", "rocks", false, 0.7, 2.4, 0.9, 0.55, 0.15], ["rock_1", "rocks", false, 0.8, 2.6, 0.9, 0.55, 0.12], ["rock_2", "rocks", false, 0.7, 2.2, 0.9, 0.55, 0.13], ["rock_3", "rocks", false, 0.6, 1.6, 0.9, 0.55, 0.13], ["rock_4", "rocks", false, 0.6, 1.6, 0.9, 0.55, 0.13],
	["stone_0", "stones", false, 0.7, 1.8, 0.9, 0.6, 0.0], ["stone_1", "stones", false, 0.7, 1.8, 0.9, 0.6, 0.0], ["stone_2", "stones", false, 0.7, 2.0, 0.9, 0.6, 0.0], ["log_0", "log", false, 0.9, 1.5, 0.95, 0.0, 0.3], ["log_1", "dead", false, 0.9, 1.7, 0.95, 0.0, 0.14], ["root_0", "root", false, 0.9, 1.5, 0.95, 0.0, 0.0],
	["boulder_0", "@", false, 0.45, 2.6, 0.35, 0.0, 0.85], ["boulder_1", "@", false, 0.45, 2.3, 0.35, 0.0, 0.85], ["boulder_2", "@", false, 0.5, 2.8, 0.5, 0.0, 0.9]]
const MEAN := {rocks = Vector3(0.072, 0.054, 0.026), stones = Vector3(0.090, 0.082, 0.046)}
# per layer: cell size, reach by quality, scale, table class -> 16 kinds (-1 none)
const LAYERS := [[3.0, [26.0, 36.0, 50.0, 70.0], 1.0, {1: [0, 0, 1, 1, 1, 2, 2, 3, 5, 5, 6, 10, 15, 16, 12, -1], 2: [3, 3, 11, 12, 13, 8, 2, -1, -1, -1, -1, -1, -1, -1, -1, -1], 3: [4, 4, 4, 4, 4, 4, 4, 4, 11, 12, 7, 8, 9, 10, 4, 4], 4: [6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 12, 13, 6, 7, 11, 12], 5: [11, 12, 13, 9, 10, 15, 7, -1, -1, -1, -1, -1, -1, -1, 4, -1]}],
	[13.0, [80.0, 130.0, 190.0, 260.0], 1.0, {1: [17, 18, 19, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1], 2: [17, 19, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1], 3: [17, 18, 19, 19, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1], 4: [17, 17, 17, 18, 18, 18, 19, 19, 19, 19, 17, 18, -1, -1, -1, -1], 5: [17, 18, 19, 19, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1]}]]
const B := 8
var flora: Flora
var _paved: PackedByteArray
var _mm := []                                  # [layer][kind]
var _blocks := [{}, {}]
var _out := {}
var _task := -1
var _last := Vector3(1e9, 0, 0)
var _q := 2
var _lock := Mutex.new()

func setup(quality: int, f: Flora) -> void:
	_q = quality; flora = f; _paved = World.gray("res://data/world/paved.webp").get_data(); var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Flora.DIR + "flora.json")); var tree := load("res://shaders/tree.gdshader"); var bark := load("res://shaders/bark.gdshader")
	for l in LAYERS.size():
		var row := []; var reach: float = LAYERS[l][1][quality]
		for w in K.size() * 2:                      # the second half holds the far versions of boulders
			var k: Array = K[w % K.size()]; var far := w >= K.size()
			var used := false
			for t: Array in LAYERS[l][3].values(): used = used or t.has(K.find(k))
			if not used or (far and k[1] != "@"): row.append(null); continue
			var src: String = k[0] + (("_0" if quality > 1 else "_1") if k[1] == "" else (("_1" if far else "_0") if k[1] == "@" else "")); var m: ArrayMesh = load(Flora.DIR + src + ".res").duplicate()
			if k[1] == "@":
				var rm := ShaderMaterial.new(); rm.shader = load("res://shaders/rock.gdshader"); rm.set_shader_parameter("g_alb", World.ground.alb); rm.set_shader_parameter("g_nrm", World.ground.nrm); rm.set_shader_parameter("g_mean", World.ground.mean); rm.set_shader_parameter("band", Vector2(-10, reach)); m.surface_set_material(0, rm)
			for s in (m.get_surface_count() if k[1] != "@" else 0):
				var n := m.surface_get_name(s); var card := n == "cards"; var mt := ShaderMaterial.new(); mt.shader = tree if card else bark; var base: String = Flora.DIR + (k[1] if k[1] != "" else (k[0] + "_card" if card else "bark_" + info[k[0]].mats[n]))
				mt.set_shader_parameter("alb", Tex.load2d(base + "_a.ktx2")); var hn: bool = FileAccess.file_exists(base + "_n.ktx2") and k[1] != "fern"; mt.set_shader_parameter("has_n", hn); mt.set_shader_parameter("grow", true); mt.set_shader_parameter("band", Vector2(-10, reach))
				if hn: mt.set_shader_parameter("nrm", Tex.load2d(base + "_n.ktx2"))
				if card: mt.set_shader_parameter("mean_col", Vector3(0.048, 0.060, 0.030)); mt.set_shader_parameter("tint_k", k[6]); mt.set_shader_parameter("leaf", 0.6)
				else:
					mt.set_shader_parameter("sway_k", 0.0); mt.set_shader_parameter("tint_k", k[6] if k[1] != "" else 0.0); mt.set_shader_parameter("mean_col", MEAN.get(k[1], Vector3(0.1, 0.1, 0.1)))
				m.surface_set_material(s, mt)
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = m; var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.visible = false; mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality > 1 and (l == 1 or k[0] in ["bush", "sage", "log_0", "log_1", "rock_0"]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); row.append(mi)
		_mm.append(row)

func paved(x: float, z: float) -> float: return _paved[clampi(roundi(z / 8.0 + 2048.0), 0, 4095) * 4096 + clampi(roundi(x / 8.0 + 2048.0), 0, 4095)] * 0.1255

func _block(l: int, b: Vector2i) -> Array:
	var o := []; var L: Array = LAYERS[l]; var c: float = L[0]
	for j in range(b.y * B, (b.y + 1) * B):
		for i in range(b.x * B, (b.x + 1) * B):
			var r := Flora.hash2(i + 7919 * (l + 1), j - 104729 * (l + 1)); var x := (i + (r & 255) / 256.0) * c; var z := (j + ((r >> 8) & 255) / 256.0) * c; var f := flora.at(x, z, 1)
			if (f & 15) <= ((r >> 16) & 15): continue
			var t: Array = L[3].get(f >> 4, []); var k: int = -1 if t.is_empty() else t[(r >> 20) & 15]
			if k < 0 or paved(x, z) < 6.5 + 2.0 * l: continue
			var q: Array = K[k]; var u := ((r >> 24) & 255) / 255.0; var s: float = lerpf(q[3], q[4], u * u) * L[2]; var a := ((r >> 4) & 1023) / 1023.0 * TAU; var y := World.height(x, z)
			if y < 0.4: continue
			var nn := World.normal(x, z)
			if l == 1 and nn.y < 0.68: continue                                       # nothing rests on a wall
			var up := Vector3.UP.lerp(nn, q[5]).normalized(); var fw := Vector3(-sin(a), 0, cos(a)); var rt := up.cross(fw).normalized(); fw = rt.cross(up); rt *= s; fw *= s; up *= s
			var g := 0.80 + 0.36 * ((r >> 12) & 255) / 255.0; var g2 := Vector3(1.5, 1.35, 1.15) if f >> 4 == 5 and q[1] == "dead" else (Vector3(1.10, 0.92, 3.1) if q[0] == "sage" else Vector3.ONE); o.append([k, Vector3(x, y, z), s, PackedFloat32Array([rt.x, up.x, fw.x, x, rt.y, up.y, fw.y, y - 0.04 * s, rt.z, up.z, fw.z, z, g * g2.x, g * g2.y, g * g2.z, 0.0])])
	return o

func _collect(cam: Vector3) -> void:
	var out := {}; var keep := [{}, {}]
	for l in LAYERS.size():
		var bs: float = LAYERS[l][0] * B; var R: float = LAYERS[l][1][_q]
		for bz in range(floori((cam.z - R) / bs), floori((cam.z + R) / bs) + 1):
			for bx in range(floori((cam.x - R) / bs), floori((cam.x + R) / bs) + 1):
				var id := Vector2i(bx, bz); var a: Array = _blocks[l][id] if _blocks[l].has(id) else _block(l, id); keep[l][id] = a
				for t: Array in a:
					var d := cam.distance_to(t[1])
					if d > R: continue
					var key: int = l * 64 + t[0] + (K.size() if l == 1 and d > 22.0 + 14.0 * t[2] else 0)
					if not out.has(key): out[key] = PackedFloat32Array()
					out[key].append_array(t[3])
	_lock.lock(); _blocks = keep; _out = out; _lock.unlock()

func _apply() -> void:
	for l in LAYERS.size():
		var R: float = LAYERS[l][1][_q] + 8.0
		for k in K.size() * 2:
			var mi: MultiMeshInstance3D = _mm[l][k]
			if mi == null: continue
			var b: PackedFloat32Array = _out.get(l * 64 + k, PackedFloat32Array()); var n := b.size() / 16; mi.visible = n > 0
			if n == 0: continue
			var mm := mi.multimesh
			if mm.instance_count < n: mm.instance_count = nearest_po2(n + 8)
			b.resize(mm.instance_count * 16); mm.buffer = b; mm.visible_instance_count = n; mi.custom_aabb = AABB(_last - Vector3(R, R, R), Vector3(R, R, R) * 2.0)

func update(cam: Vector3, wait := false) -> void:
	if _task >= 0 and (wait or WorkerThreadPool.is_task_completed(_task)): WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _apply()
	if _task < 0 and cam.distance_to(_last) > 2.0:
		_last = cam
		if cam.y - World.base_height(cam.x, cam.z) > LAYERS[1][1][_q]: visible = false; return
		visible = true; _task = WorkerThreadPool.add_task(_collect.bind(cam))
		if wait: WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _apply()

## Solid things within r metres: [position, radius]
func solids(p: Vector3, r: float) -> Array:
	var o := []; _lock.lock(); var bl := _blocks; _lock.unlock()
	for l in LAYERS.size():
		var bs: float = LAYERS[l][0] * B
		for bz in range(floori((p.z - r) / bs), floori((p.z + r) / bs) + 1):
			for bx in range(floori((p.x - r) / bs), floori((p.x + r) / bs) + 1):
				for t: Array in bl[l].get(Vector2i(bx, bz), []):
					var q: float = K[t[0]][7] * t[2]
					if q > 0.28 and Vector2(t[1].x - p.x, t[1].z - p.z).length() < r: o.append([t[1], q])
	return o

func _exit_tree() -> void:
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task)
