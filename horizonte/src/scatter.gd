class_name Scatter
extends Node3D
## Ferns, bushes, saplings, rocks and dead wood around the player, listed by a worker thread from the ground-plant map.
#            mesh, texture, foliage, smallest, largest, follows the slope, tint by the ground, radius for collisions
const K := [["fern_a", "plants", true, 0.9, 1.6, 0.6, 0.2, 0.0], ["fern_b", "plants", true, 0.8, 1.4, 0.6, 0.2, 0.0], ["fern_c", "plants", true, 0.8, 1.5, 0.6, 0.2, 0.0], ["bush", "", true, 0.6, 1.25, 0.2, 0.5, 0.0], ["sage", "", true, 0.6, 1.3, 0.2, 0.25, 0.0],
	["fir_s", "", true, 0.14, 0.42, 0.0, 0.4, 0.0], ["fern_d", "plants", true, 0.9, 1.6, 0.6, 0.2, 0.0], ["nettle_a", "plants", true, 2.6, 4.2, 0.2, 0.2, 0.0], ["nettle_b", "plants", true, 2.6, 4.2, 0.2, 0.2, 0.0], ["celan_a", "plants", true, 1.1, 1.8, 0.8, 0.2, 0.0], ["weed_a", "plants", true, 1.2, 2.1, 0.8, 0.2, 0.0],
	["shrub_a", "plants", true, 0.7, 1.2, 0.2, 0.3, 0.0], ["shrub_b", "plants", true, 0.8, 1.4, 0.2, 0.3, 0.0], ["pine_s", "", true, 0.10, 0.30, 0.0, 0.4, 0.0],
	["trunk_1", "wood", false, 0.9, 1.7, 0.95, 0.0, 0.2], ["trunk_2", "wood", false, 0.8, 1.6, 0.95, 0.0, 0.35], ["stump_1", "wood", false, 0.8, 1.4, 0.9, 0.0, 0.42], ["stump_2", "wood", false, 0.8, 1.3, 0.9, 0.0, 0.42], ["root_1", "wood", false, 0.6, 1.0, 0.95, 0.0, 0.0],
	["branch_a", "wood", false, 0.8, 1.7, 0.95, 0.0, 0.0], ["branch_b", "wood", false, 0.8, 1.7, 0.95, 0.0, 0.0], ["branch_c", "wood", false, 0.8, 1.6, 0.95, 0.0, 0.0], ["debris_a", "wood", false, 0.8, 1.6, 0.95, 0.0, 0.0],
	["rock_m1", "rock", false, 0.35, 1.2, 0.6, 0.35, 0.8], ["rock_m2", "rock", false, 0.4, 1.3, 0.6, 0.35, 0.8], ["rock_m3", "rock", false, 0.35, 1.2, 0.6, 0.35, 0.8], ["rock_m4", "rock", false, 0.4, 1.3, 0.6, 0.35, 0.8],
	["rock_g1", "rock", false, 0.5, 1.8, 0.6, 0.5, 0.55], ["rock_g2", "rock", false, 0.6, 2.2, 0.6, 0.5, 0.45], ["rock_g3", "rock", false, 0.5, 1.8, 0.6, 0.5, 0.6], ["rock_g4", "rock", false, 0.5, 1.7, 0.6, 0.5, 0.5], ["rock_s1", "rock", false, 0.6, 2.0, 0.6, 0.6, 0.55],
	["rock_d1", "rock", false, 0.5, 1.6, 0.6, 0.45, 0.6], ["rock_d2", "rock", false, 0.35, 1.1, 0.6, 0.45, 1.0], ["rock_d3", "rock", false, 0.7, 2.4, 0.6, 0.45, 0.35], ["rock_d4", "rock", false, 0.8, 2.8, 0.6, 0.45, 0.3], ["karoo", "", true, 0.45, 1.15, 0.2, 0.25, 0.3]]
const ROCKS := {1: [23, 24, 25, 26, 27, 29, 23, 25], 2: [27, 28, 29, 30, 27, 24, 29, 31], 3: [32, 33, 34, 35, 32, 33, 34, 35], 0: [27, 28, 29, 30, 31, 27, 30, 29]}      # mossy ones in woods, red ones in dry land, grey ones elsewhere
# per layer: cell size, reach by quality, scale, table class -> 16 kinds (-1 none, 40 a rock)
const LAYERS := [[3.0, [24.0, 34.0, 50.0, 70.0], 0.17, {1: [0, 1, 2, 6, 0, 6, 7, 8, 9, 10, 11, 12, 5, 13, 21, 40], 2: [3, 3, 40, 40, 40, 12, 10, 11, -1, -1, -1, -1, -1, -1, -1, -1], 3: [4, 4, 4, 4, 4, 4, 4, 4, 4, 40, 40, 40, 40, 40, 19, 4], 4: [40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40], 5: [40, 40, 40, 40, 20, 21, -1, -1, -1, -1, -1, -1, -1, -1, 4, -1]}],
	[13.0, [80.0, 130.0, 190.0, 260.0], 1.0, {1: [40, 40, 40, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1], 2: [40, 40, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1], 3: [40, 40, 40, 40, 36, 36, 36, 36, -1, -1, -1, -1, -1, -1, -1, -1], 4: [40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, -1, -1, -1, -1], 5: [40, 40, 40, 40, 14, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1]}],
	[7.0, [36.0, 56.0, 84.0, 120.0], 1.0, {1: [14, 15, 16, 17, 18, 19, 20, 22, 19, -1, -1, -1, -1, -1, -1, -1], 5: [15, 19, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1]}],
	[34.0, [220.0, 340.0, 520.0, 760.0], 3.4, {4: [40, 40, 40, 40, 40, 40, 40, 40, 40, 40, -1, -1, -1, -1, -1, -1], 3: [40, 40, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1]}]]
const B := 8
var flora: Flora
var _paved: PackedByteArray
var _mm := []                                  # [layer][kind]
var _blocks := [{}, {}, {}, {}]
var _out := {}
var _task := -1
var _last := Vector3(1e9, 0, 0)
var _view := Vector2(0, PI)
var _q := 2
var _lock := Mutex.new()

func setup(quality: int, f: Flora) -> void:
	_q = quality; flora = f; _paved = World.gray("res://data/world/paved.webp").get_data(); var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Flora.DIR + "flora.json")); var mean: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Flora.DIR + "plants.json")).mean; var leaf := load("res://shaders/leaf.gdshader"); var tree := load("res://shaders/tree.gdshader"); var bark := load("res://shaders/bark.gdshader")
	for l in LAYERS.size():
		var row := []; var reach: float = LAYERS[l][1][quality]
		for w in K.size() * 2:                      # the second half holds the far versions of boulders
			var k: Array = K[w % K.size()]; var far := w >= K.size()
			var used := false
			for t: Array in LAYERS[l][3].values(): used = used or t.has(w % K.size()) or (k[1] == "rock" and t.has(40))
			var plain: bool = quality == 0 or (k[1] == "" and quality < 2) or (l == 0 and k[1] == "rock") or k[0] in ["fir_s", "pine_s"]      # only the lighter model is used
			if not used or (far and plain): row.append(null); continue
			var own: bool = k[1] == ""; var twig: bool = not own or info[k[0]].has("twig"); var m: ArrayMesh = load(Flora.DIR + k[0] + ("_1" if far or plain else "_0") + ".res").duplicate()
			for s in m.get_surface_count():
				var n := m.surface_get_name(s); var card := n == "cards"; var mt := ShaderMaterial.new(); mt.shader = (leaf if twig else tree) if card else bark; var base: String = Flora.DIR + (k[0] + "_card" if own and card else ("bark_" + info[k[0]].mats[n] if own else k[1]))
				mt.set_shader_parameter("alb", Tex.load2d(base + "_a.ktx2")); var hn: bool = FileAccess.file_exists(base + "_n.ktx2"); mt.set_shader_parameter("has_n", hn); mt.set_shader_parameter("grow", true); mt.set_shader_parameter("band", Vector2(-10, reach))
				if hn: mt.set_shader_parameter("nrm", Tex.load2d(base + "_n.ktx2"))
				var c: Array = mean.get(k[0], info[k[0]].get("mean", [0.048, 0.060, 0.030]) if own else [0.05, 0.05, 0.04]); mt.set_shader_parameter("mean_col", Vector3(c[0], c[1], c[2])); mt.set_shader_parameter("tint_k", k[6] if card or not own else 0.0)
				if card: mt.set_shader_parameter("leaf", 0.6); mt.set_shader_parameter("reach", info[k[0]].half[0] if own else 0.6); mt.set_shader_parameter("gloss", 0.5 if k[0] in ["fir_s", "pine_s"] else 1.0)
				else: mt.set_shader_parameter("sway_k", 0.0); if k[1] == "rock": var ly := 7 if k[0].begins_with("rock_d") else 2; var gm: Vector4 = World.ground.mean[ly]; mt.set_shader_parameter("det", World.ground.alb); mt.set_shader_parameter("det_k", Vector4(ly, 18.0, 0.75, gm.x * 0.3 + gm.y * 0.6 + gm.z * 0.1))
				if not card: mt.set_shader_parameter("snows", true); mt.set_shader_parameter("crown", own and twig)
				m.surface_set_material(s, mt)
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = m; var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.visible = false; mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality > 1 and (l > 0 or (not far and (own or k[0].begins_with("shrub")))) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); row.append(mi)
		_mm.append(row)

func paved(x: float, z: float) -> float: return _paved[clampi(roundi(z / 8.0 + 2048.0), 0, 4095) * 4096 + clampi(roundi(x / 8.0 + 2048.0), 0, 4095)] * 0.1255

func _block(l: int, b: Vector2i) -> Array:
	var o := []; var L: Array = LAYERS[l]; var c: float = L[0]
	for j in range(b.y * B, (b.y + 1) * B):
		for i in range(b.x * B, (b.x + 1) * B):
			var r := Flora.hash2(i + 7919 * (l + 1), j - 104729 * (l + 1)); var x := (i + (r & 255) / 256.0) * c; var z := (j + ((r >> 8) & 255) / 256.0) * c; var f := flora.at(x, z, 1)
			if (f & 15) <= ((r >> 16) & 15): continue
			var t: Array = L[3].get(f >> 4, []); var k: int = -1 if t.is_empty() else t[(r >> 20) & 15]
			if k < 0 or paved(x, z) < [6.5, 8.5, 7.5, 16.0][l]: continue
			var dry := false
			if k == 40:
				var lc := World.land_colour(x, z); dry = lc.x > lc.z * 1.75 and f >> 4 != 1; k = ROCKS[3 if dry else ({1: 1, 2: 2}.get(f >> 4, 0))][(r >> 9) & 7]
			var q: Array = K[k]; var u := ((r >> 24) & 255) / 255.0; var s: float = lerpf(q[3], q[4], u * u) * (L[2] if q[1] == "rock" else 1.0); var a := ((r >> 4) & 1023) / 1023.0 * TAU; var y := World.height(x, z)
			if y < 0.4: continue
			var nn := World.normal(x, z)
			if nn.y < [0.60, 0.68, 0.74, 0.50][l]: continue                           # nothing rests on a wall
			if l == 3: y -= 0.16 * s
			var up := Vector3.UP.lerp(nn, q[5]).normalized(); var fw := Vector3(-sin(a), 0, cos(a)); var rt := up.cross(fw).normalized(); fw = rt.cross(up); rt *= s; fw *= s; up *= s
			var g := 0.80 + 0.36 * ((r >> 12) & 255) / 255.0; var g2 := Vector3(1.5, 1.35, 1.15) if f >> 4 == 5 and q[1] == "wood" else Vector3.ONE; o.append([k, Vector3(x, y, z), s, PackedFloat32Array([rt.x, up.x, fw.x, x, rt.y, up.y, fw.y, y - 0.04 * s, rt.z, up.z, fw.z, z, g * g2.x, g * g2.y, g * g2.z, 0.0])])
	return o

func _collect(cam: Vector3, view: Vector2) -> void:
	var out := {}; var keep := [{}, {}, {}, {}]
	for l in LAYERS.size():
		var bs: float = LAYERS[l][0] * B; var R: float = LAYERS[l][1][_q]
		for bz in range(floori((cam.z - R) / bs), floori((cam.z + R) / bs) + 1):
			for bx in range(floori((cam.x - R) / bs), floori((cam.x + R) / bs) + 1):
				var id := Vector2i(bx, bz); var a: Array = _blocks[l][id] if _blocks[l].has(id) else _block(l, id); keep[l][id] = a
				for t: Array in a:
					var d := cam.distance_to(t[1])
					if d > R or (d > 9.0 and view.y < 3.1 and absf(wrapf(atan2(t[1].x - cam.x, cam.z - t[1].z) - view.x, -PI, PI)) > view.y + 3.0 * maxf(t[2], 0.5) / d): continue
					var key: int = l * 128 + t[0] + (K.size() if d > ([7.0, 9.0, 12.0, 17.0][_q] if l == 0 else 22.0 + 14.0 * t[2]) and _mm[l][t[0] + K.size()] != null else 0)
					if not out.has(key): out[key] = PackedFloat32Array()
					out[key].append_array(t[3])
	_lock.lock(); _blocks = keep; _out = out; _lock.unlock()

func _apply() -> void:
	for l in LAYERS.size():
		var R: float = LAYERS[l][1][_q] + 8.0
		for k in K.size() * 2:
			var mi: MultiMeshInstance3D = _mm[l][k]
			if mi == null: continue
			var b: PackedFloat32Array = _out.get(l * 128 + k, PackedFloat32Array()); var n := b.size() / 16; mi.visible = n > 0
			if n == 0: continue
			var mm := mi.multimesh
			if mm.instance_count < n: mm.instance_count = nearest_po2(n + 8)
			b.resize(mm.instance_count * 16); mm.buffer = b; mm.visible_instance_count = n; mi.custom_aabb = AABB(_last - Vector3(R, R, R), Vector3(R, R, R) * 2.0)

func update(cam: Vector3, wait := false, view := Vector2(0, PI)) -> void:
	if _task >= 0 and (wait or WorkerThreadPool.is_task_completed(_task)): WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _apply()
	if _task < 0 and (cam.distance_to(_last) > 2.0 or Flora.turned(view, _view)):
		_last = cam; _view = view
		if cam.y - World.base_height(cam.x, cam.z) > LAYERS[3][1][_q]: visible = false; return
		visible = true; _task = WorkerThreadPool.add_task(_collect.bind(cam, view))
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
