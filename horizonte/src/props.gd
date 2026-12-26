class_name Props
extends Node3D
## Street furniture: lamps, signals, signs, benches, bins, shelters, café terraces, scooters. Positions follow from the blocks; tiles near the camera are copied into one MultiMesh per kind and detail.
## name -> reach of the detailed and of the simple mesh at quality 2, half size of the collision box (0: none), height
const KIND := {lamp = [55.0, 430.0, 0.11, 8.0], lantern = [26.0, 210.0, 0.12, 4.0], signals = [38.0, 230.0, 0.09, 3.6], gantry = [42.0, 330.0, 0.13, 6.0], bench = [22.0, 95.0, 0.0, 0.0], bin = [22.0, 95.0, 0.26, 1.0], shelter = [42.0, 210.0, 0.0, 0.0], cross = [30.0, 110.0, 0.05, 2.9], park = [30.0, 110.0, 0.05, 2.9], stop = [30.0, 110.0, 0.05, 2.9], limit = [30.0, 110.0, 0.05, 2.9], terrace = [16.0, 80.0, 0.0, 0.0], menu = [16.0, 70.0, 0.28, 1.0], vespa = [15.0, 90.0, 0.0, 0.0], planter = [20.0, 90.0, 0.33, 1.0], flowers = [16.0, 80.0, 0.0, 0.0], bollard = [16.0, 80.0, 0.16, 0.6], cabinet = [18.0, 80.0, 0.12, 1.2],
	hedge = [30.0, 210.0, 0.0, 0.0], fence = [24.0, 180.0, 0.0, 0.0], picket = [20.0, 130.0, 0.0, 0.0], shrub = [26.0, 150.0, 0.0, 0.0], pool = [45.0, 520.0, 0.0, 0.0], shed = [32.0, 300.0, 0.0, 0.0], mail = [18.0, 80.0, 0.06, 1.2], drive = [200.0, 620.0, 0.0, 0.0], pit = [30.0, 150.0, 0.0, 0.0],
	awning = [24.0, 230.0, 0.0, 0.0], emblem = [16.0, 110.0, 0.0, 0.0], balcony = [13.0, 240.0, 0.0, 0.0], loggia = [24.0, 240.0, 0.0, 0.0], glass = [24.0, 240.0, 0.0, 0.0], escape = [18.0, 240.0, 0.0, 0.0], pipe = [18.0, 120.0, 0.0, 0.0], aircon = [15.0, 130.0, 0.0, 0.0], acrust = [15.0, 130.0, 0.0, 0.0],
	hydrant = [11.0, 70.0, 0.15, 0.8], aged = [11.0, 70.0, 0.15, 0.8], box1 = [13.0, 90.0, 0.24, 1.1], box2 = [13.0, 90.0, 0.34, 1.1], bags = [13.0, 90.0, 0.0, 0.0], cover = [24.0, 170.0, 0.0, 0.0]}
const GARDEN := ["hedge", "fence", "picket", "shrub", "pool", "shed", "drive", "", "terrace", "bench", "bin", "mail", "lantern"]
var city: City; var crowd: Crowd; var mat: ShaderMaterial; var quality := 2; var glows := Glow.new(); var seats := []; var st := Statics.new()
const HEAVY := ["bench", "bin", "bollard", "chair", "flowers", "gantry", "lantern", "terrace", "vespa", "menu", "shelter", "signals", "lamp", "awning", "balcony", "loggia", "glass", "escape", "hydrant", "aged", "box1", "box2", "bags", "cover"]
var _k := {}; var _names := []; var _turn := 0; var _cam := Vector3(1e9, 0, 0); var _fwd := Vector3.ZERO; var _dirty := 0; var _rng := RandomNumberGenerator.new(); var _rb := RandomNumberGenerator.new(); var fit: Fittings

func setup(q: int, c: City, cr: Crowd, t: Traffic) -> void:
	city = c; crowd = cr; quality = q; _rng.seed = 21; _rb.seed = 5; physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; mat = Surf.mat("street"); mat.set_shader_parameter("atlas", Tex.load2d("res://data/city/props.ktx2", 0)); mat.set_shader_parameter("fit", Tex.load2d("res://data/city/fit.ktx2", 0)); mat.set_shader_parameter("poster", Tex.load2d("res://data/city/posters.ktx2")); mat.set_shader_parameter("covers", Tex.load2d("res://data/city/covers_a.ktx2", 0)); mat.set_shader_parameter("covers_n", Tex.load2d("res://data/city/covers_n.ktx2", 0)); var pane := Surf.mat("pane"); var g: float = [0.45, 0.7, 1.0, 1.4][q]; var shade := ShaderMaterial.new(); shade.shader = load("res://shaders/shade.gdshader"); shade.set_shader_parameter("inset", 0.004); var bars := ShaderMaterial.new(); bars.shader = load("res://shaders/shade_rail.gdshader")
	for n: String in KIND:
		var K: Array = KIND[n]; var e := {r0 = K[0] * g, r1 = K[1] * g, ts = clampf(K[1] * g / 5.0, 24.0, 96.0), tiles = {}, mm = [], cap = [0, 0, 0]}; _names.append(n); _k[n] = e
		for l in 2:
			var me: ArrayMesh = _flat(1.5, 27.0) if n == "pit" else Tex.mesh("res://data/city/props/%s_%d" % [n, l])
			for s in me.get_surface_count(): me.surface_set_material(s, pane if me.surface_get_name(s) == "pane" else mat)
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = me; mm.custom_aabb = AABB(Vector3(-16400, -10, -16400), Vector3(32800, 400, 32800)); var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if l == 0 and q > 0 and n != "drive" and n != "pit" and not n in HEAVY else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(mi); e.mm.append(mm)
			if l == 1 and n in HEAVY and q > 0: var sm := mm.duplicate() as MultiMesh; var si := MultiMeshInstance3D.new(); si.multimesh = sm; si.material_override = bars if n == "balcony" or n == "escape" else shade; si.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY; si.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(si); e.mm.append(sm)
	_streets(); _signals(t); _squares(); _trunks(); _gardens(t); st.enter(self); add_child(glows); glows.build(); fit = Fittings.new(c, self, 240.0 * g)
func _exit_tree() -> void: st.free_all(); fit.free_all()
func refresh() -> void: _dirty = _names.size()
## a square lying on the ground, for grates
static func _flat(size: float, kind: float) -> ArrayMesh:
	var a := []; a.resize(Mesh.ARRAY_MAX); var h := size * 0.5; a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-h, 0, -h), Vector3(h, 0, -h), Vector3(h, 0, h), Vector3(-h, 0, h)]); a[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]); a[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
	var u := Vector2(0.6, kind); a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([u, u, u, u]); a[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]); a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3]); var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a); return m

## yaw: where the local +z points, as angle from +z towards +x
func put(kind: String, x: float, z: float, yaw := 0.0, s := 1.0, custom := Color(0, 0, 0, 0), y := City.STREET + City.WALK) -> void:
	var e: Dictionary = _k[kind]; var k := Vector2i(floori(x / e.ts), floori(z / e.ts)); if not e.tiles.has(k): e.tiles[k] = PackedFloat32Array()
	var c := cos(yaw) * s; var n := sin(yaw) * s; e.tiles[k].append_array([c, 0.0, n, x, 0.0, s, 0.0, y, -n, 0.0, c, z, custom.r, custom.g, custom.b, custom.a])
	var K: Array = KIND[kind]; if K[2] > 0.0: st.box(Transform3D(Basis(Vector3.UP, yaw), Vector3(x, y + K[3] * s * 0.5, z)), Vector3(K[2], K[3] * s * 0.5, K[2]))
## the same with a different scale along each axis
func put3(kind: String, x: float, y: float, z: float, yaw: float, sx: float, sy: float, sz: float, custom: Color) -> void:
	var e: Dictionary = _k[kind]; var k := Vector2i(floori(x / e.ts), floori(z / e.ts)); if not e.tiles.has(k): e.tiles[k] = PackedFloat32Array()
	var c := cos(yaw); var n := sin(yaw); e.tiles[k].append_array([c * sx, 0.0, n * sz, x, 0.0, sy, 0.0, y, -n * sx, 0.0, c * sz, z, custom.r, custom.g, custom.b, custom.a])
## hedges, fences, drives, sheds and cars at home, from tools/city/houses.py
func _gardens(t: Traffic) -> void:
	var g := World.bytes("res://data/city/gardens.bin").to_float32_array()
	for i in range(0, g.size(), 8):
		var k := int(g[i]); var x := g[i + 1]; var y := g[i + 2]; var z := g[i + 3]; var a := g[i + 4]; var sx := g[i + 5]; var sz := g[i + 6]; var v := g[i + 7]
		if k == 30: st.box(Transform3D(Basis(Vector3.UP, a), Vector3(x, y + v * 0.5, z)), Vector3(sx, v * 0.5, sz)); continue
		if k == 7:
			if _rb.randf() < 0.07: put("cover", x, z, a, 1.0, Color(0, 0, 0, 0), y); st.box(Transform3D(Basis(Vector3.UP, a), Vector3(x, y + 0.65, z)), Vector3(0.85, 0.65, 2.1))
			else: t.add_home(Vector3(x, y, z), a, v)
			continue
		if k > 19: st.box(Transform3D(Basis.IDENTITY, Vector3(x, y + 1.6, z)), Vector3(0.15, 1.6, 0.15)); continue
		var n: String = GARDEN[k]; var e: Dictionary = _k[n]; var key := Vector2i(floori(x / e.ts), floori(z / e.ts)); if not e.tiles.has(key): e.tiles[key] = PackedFloat32Array()
		var c := cos(a); var s := sin(a); var sy := sx if k == 3 else 1.0; e.tiles[key].append_array([c * sx, 0.0, s * sz, x, 0.0, sy, 0.0, y, -s * sx, 0.0, c * sz, z, v if k == 6 else 0.0, 0.35 + v * 0.45 if k == 1 else v, 0.0, 0.0])
		if k == 12: glows.add(Vector3(x, y + 4.40, z), Color(1.0, 0.70, 0.40), 0.42, 0.045); st.box(Transform3D(Basis.IDENTITY, Vector3(x, y + 2.0, z)), Vector3(0.12, 2.0, 0.12))
		elif k == 9: st.box(Transform3D(Basis(Vector3.UP, a), Vector3(x, y + 0.42, z)), Vector3(0.9, 0.42, 0.28)); if _rng.randf() < 0.6: seats.append([Vector2(x, z), a, 1, y])
		elif k == 10: st.box(Transform3D(Basis.IDENTITY, Vector3(x, y + 0.5, z)), Vector3(0.26, 0.5, 0.26))
var _ty := City.STREET                                                              # ground level of the place around the camera
func _place(cam: Vector3) -> bool:
	if maxf(absf(cam.x + 1984.0) - 1720.0, absf(cam.z - 11136.0) - 1360.0) < 450.0: _ty = City.STREET; return cam.y < 700.0
	for w: Dictionary in World.info.towns: if absf(cam.x - w.x) < w.hw * 8.0 + 500.0 and absf(cam.z - w.z) < w.hl * 8.0 + 500.0: _ty = w.level; return cam.y - _ty < 600.0
	return false
func _solid(x: float, z: float, yaw: float, h: Vector3, off := Vector3.ZERO) -> void: var B := Basis(Vector3.UP, yaw); st.box(Transform3D(B, Vector3(x, City.STREET + City.WALK + h.y, z) + B * off), h)

func _streets() -> void:
	var c := city.cells
	for i in city.n_cells:
		var k := i * 12; var a0 := c[k] + c[k + 4]; var a1 := c[k + 1] - c[k + 5]; var b0 := c[k + 2] + c[k + 6]; var b1 := c[k + 3] - c[k + 7]; var zone := int(c[k + 8]); var spec := int(c[k + 10])
		for s in 4:
			var hw := c[k + 4 + s]; var L := (b1 - b0) if s < 2 else (a1 - a0); var n := maxi(roundi(L / 30.0), 1); var st := L / n; var yaw: float = [-PI / 2, PI / 2, PI, 0.0][s]; var old := hw < 4.0
			var at := func(t: float, o: float) -> Vector2: return Vector2(a0 + o, b0 + t) if s == 0 else (Vector2(a1 - o, b0 + t) if s == 1 else (Vector2(a0 + t, b0 + o) if s == 2 else Vector2(a0 + t, b1 - o)))
			for j in n:
				var p: Vector2 = at.call((j + 0.5) * st, 0.6); var sc := 1.0 if hw > 8.0 else 0.76
				if old: put("lantern", p.x, p.y, yaw); Wet.head(Vector3(p.x, City.STREET + 4.55, p.y), 0.45); glows.add(Vector3(p.x, City.STREET + 4.55, p.y), Color(1.0, 0.70, 0.40), 0.42, 0.045)
				else: put("lamp", p.x, p.y, yaw, sc); Wet.head(Vector3(p.x + sin(yaw) * 2.05 * sc, City.STREET + 0.1 + 8.80 * sc, p.y + cos(yaw) * 2.05 * sc)); glows.add(Vector3(p.x + sin(yaw) * 2.05 * sc, City.STREET + 0.1 + 8.80 * sc, p.y + cos(yaw) * 2.05 * sc), Color(1.0, 0.66, 0.34), 0.55, 0.05)
				if old or L < 24.0: continue
				var u := _rng.randf(); var busy := zone == 1 or zone == 2 or zone == 4
				if u < (0.62 if busy else 0.28): p = at.call((j + 0.61) * st, 0.62); put("bin", p.x, p.y, yaw)
				u = _rng.randf()
				if u < (0.42 if zone == 4 else (0.26 if busy and hw > 8.0 else 0.06)): p = at.call((j + 0.38) * st, 0.95); put("bench", p.x, p.y, yaw + PI); _solid(p.x, p.y, yaw + PI, Vector3(0.9, 0.42, 0.28)); if busy: seats.append([p, yaw + PI, 1])
				if j > 0 and hw > 8.0 and L > 80.0 and j == n / 2 and _rng.randf() < (0.7 if busy else 0.4) and zone != 5: p = at.call(j * st, 1.35); put("shelter", p.x, p.y, yaw); _shelter(p, yaw)
				elif j > 0 and _rng.randf() < 0.30 and zone != 4: p = at.call(j * st + 0.8, 0.55); var bx := _rb.randf(); put("cabinet" if bx < 0.4 else ("box1" if bx < 0.72 else "box2"), p.x, p.y, yaw)
				if j % 3 == 1 and _rb.randf() < 0.8: p = at.call((j + 0.24) * st, 0.42); put("hydrant" if _rb.randf() < 0.6 else "aged", p.x, p.y, yaw + _rb.randf_range(-0.3, 0.3))
				if (busy or zone == 5) and zone != 4 and _rb.randf() < 0.09: p = at.call((j + 0.72) * st, 0.80); put("bags", p.x, p.y, yaw + (PI if _rb.randf() < 0.5 else 0.0) + _rb.randf_range(-0.2, 0.2))
			if old or L < 40.0: continue
			var q: Vector2 = at.call(L - 9.0, 0.45) if s == 1 or s == 2 else at.call(9.0, 0.45); var face: float = [0.0, PI, -PI / 2, PI / 2][s]              # faces the cars on this side
			if _rng.randf() < 0.55: put(["park", "park", "limit"][_rng.randi() % 3], q.x, q.y, face)
func _shelter(p: Vector2, yaw: float) -> void: _solid(p.x, p.y, yaw, Vector3(1.95, 1.2, 0.04), Vector3(0, 0, -0.70)); _solid(p.x, p.y, yaw, Vector3(0.08, 1.2, 0.66), Vector3(1.9, 0, 0)); _solid(p.x, p.y, yaw, Vector3(0.05, 1.2, 0.66), Vector3(-1.9, 0, 0)); _solid(p.x, p.y, yaw, Vector3(2.1, 0.05, 0.92), Vector3(0, 2.4, 0)); seats.append([p + Vector2(sin(yaw), cos(yaw)) * 0.2, yaw, 2])

func _signals(t: Traffic) -> void:
	for n in t.N_pos.size():
		if not t.lights(n):
			for k in 4:
				var e := t.N_adj[n * 4 + k]
				if e < 0 or t.N_deg[n] < 3 or t.E_hw[e] < 4.0: continue
				var d := (k + 2) & 3; var p := t.N_pos[n] - Traffic.DIR[d] * (t._half(n, d) + 5.0) + Traffic.DIR[(d + 1) & 3] * (t.E_hw[e] + 0.45); put("cross", p.x, p.y, -d * PI / 2)
			continue
		var o := fposmod(sin(roundf(t.N_pos[n].x) * 0.37 + roundf(t.N_pos[n].y) * 0.71) * 43.7, 1.0)
		for k in 4:
			var e := t.N_adj[n * 4 + k]
			if e < 0: continue
			var d := (k + 2) & 3; var hw := t.E_hw[e]; var p := t.N_pos[n] - Traffic.DIR[d] * (t._half(n, d) + 5.3) + Traffic.DIR[(d + 1) & 3] * (hw + 0.5); put("gantry" if hw > 8.0 else "signals", p.x, p.y, -d * PI / 2, 1.0, Color(o, float(d & 1), 0, 0))

func _trunks() -> void:
	var t := World.bytes("res://data/city/trees.bin").to_float32_array()
	for i in range(0, t.size(), 5): st.box(Transform3D(Basis.IDENTITY, Vector3(t[i], City.STREET + 1.6, t[i + 1])), Vector3(0.15, 1.6, 0.15))
	# iron grates around the trees that stand in paving
	var c := city.cells; var ts := 64.0; var grid := {}
	for i in range(0, t.size(), 5):
		var key := Vector2i(floori(t[i] / ts), floori(t[i + 1] / ts))
		if not grid.has(key): grid[key] = []
		grid[key].append(i)
	for i in city.n_cells:
		var k := i * 12; var a0 := c[k] + c[k + 4]; var a1 := c[k + 1] - c[k + 5]; var b0 := c[k + 2] + c[k + 6]; var b1 := c[k + 3] - c[k + 7]; var paved := int(c[k + 10]) == 2 or (int(c[k + 10]) == 1 and int(c[k + 8]) == 3)
		for gx in range(floori(a0 / ts), floori(a1 / ts) + 1):
			for gz in range(floori(b0 / ts), floori(b1 / ts) + 1):
				for j: int in grid.get(Vector2i(gx, gz), []):
					var x := t[j]; var z := t[j + 1]; var d := [x - a0, a1 - x, z - b0, b1 - z]; var s := 0
					for v in 4: if d[v] < d[s]: s = v
					if d[s] < 0.3: continue
					var hw := c[k + 4 + s]; var sw := 5.0 if hw > 8.0 else (3.4 if hw > 4.0 else 2.3)
					if d[s] < sw - 0.5 or paved: put("pit", x, z, 0.0, 1.0 if hw > 8.0 or paved else 0.8, Color(0, 0, 0, 0), City.STREET + City.WALK + 0.004)

## squares: benches and lanterns around the middle; in the old quarter terraces under the trees, planters and bollards; scooters in the lanes
func _squares() -> void:
	var c := city.cells
	for i in city.n_cells:
		var k := i * 12; var a0 := c[k] + c[k + 4]; var a1 := c[k + 1] - c[k + 5]; var b0 := c[k + 2] + c[k + 6]; var b1 := c[k + 3] - c[k + 7]; var sp := int(c[k + 10]); var old := int(c[k + 8]) == 3; var m := Vector2((a0 + a1) * 0.5, (b0 + b1) * 0.5)
		if sp == 2 or (sp == 1 and old):
			for v in 8: var a := v * TAU / 8 + PI / 8; var p := m + Vector2(sin(a), cos(a)) * 11.0; put("bench", p.x, p.y, a + PI); _solid(p.x, p.y, a + PI, Vector3(0.9, 0.42, 0.28)); seats.append([p, a + PI, 1])
			for v in 4: var a := v * TAU / 4 + PI / 4; var p := m + Vector2(sin(a), cos(a)) * 13.4; put("lantern", p.x, p.y, a); glows.add(Vector3(p.x, City.STREET + 4.55, p.y), Color(1.0, 0.70, 0.40), 0.42, 0.045); put("bin", p.x + 1.4, p.y); put("planter", m.x + sin(a) * 6.5, m.y + cos(a) * 6.5, a, 1.25)
		if not old: continue
		if sp == 1:
			for x in range(int(a0) + 3, int(a1) - 2, 3): put("bollard", x, b0 + 0.40); put("bollard", x, b1 - 0.40)
			for z in range(int(b0) + 3, int(b1) - 2, 3): put("bollard", a0 + 0.40, z); put("bollard", a1 - 0.40, z)
			for row: Array in [[b0 + 11.6, 1.0, 0.0], [b1 - 11.6, -1.0, PI]]:                                  # two cafés face each other
				var x := a0 + 12.0; var j := 0
				while x < a1 - 11.0:
					j += 1
					if j % 6 != 0:
						for v in 2:
							var tx := x + _rng.randf_range(-0.25, 0.25); var tz: float = row[0] + row[1] * v * 2.9 + _rng.randf_range(-0.2, 0.2); var a := _rng.randf_range(-0.5, 0.5) + (PI / 2 if _rng.randf() < 0.4 else 0.0); put("terrace", tx, tz, a); _solid(tx, tz, a, Vector3(0.5, 0.42, 0.5)); seats.append([Vector2(tx, tz), a, 0])
					else: put("planter", x, row[0] - row[1] * 0.3); put("menu", x + 0.2, row[0] - row[1] * 1.9, row[2] + PI + _rng.randf_range(-0.3, 0.3)); put("planter", x, row[0] + row[1] * 3.2)
					x += 3.1
				for v in 9: var fx := lerpf(a0 + 12.0, a1 - 12.0, v / 8.0); put("flowers", fx, row[0] + row[1] * 4.9); _solid(fx, row[0] + row[1] * 4.9, 0.0, Vector3(1.1, 0.5, 0.15))
		for s in 4:
			var L := (b1 - b0) if s < 2 else (a1 - a0); var t := 7.0; var yaw: float = [-PI / 2, PI / 2, PI, 0.0][s]; var st_ := L / maxi(roundi(L / 30.0), 1)
			if c[k + 4 + s] > 4.0 or sp == 1: continue
			while t < L - 9.0:
				if _rng.randf() < 0.16:
					for v in 1 + _rng.randi() % 3:
						if absf(fposmod(t, st_) - st_ * 0.5) > 1.3:
							var q := Vector2(a0 + 0.52, b0 + t) if s == 0 else (Vector2(a1 - 0.52, b0 + t) if s == 1 else (Vector2(a0 + t, b0 + 0.52) if s == 2 else Vector2(a0 + t, b1 - 0.52))); var a := yaw + PI / 2 + _rng.randf_range(-0.10, 0.10) + (PI if _rng.randf() < 0.5 else 0.0); put("vespa", q.x, q.y, a, 1.0, Color(_rng.randf(), 0, 0, 0)); _solid(q.x, q.y, a, Vector3(0.22, 0.5, 0.85))
						t += 2.15
				t += 5.0
## people on the chairs and benches of the squares and at a few bus stops
func populate(n: int) -> void:
	var mid := Vector2(-2785, 12124); seats.sort_custom(func(a: Array, b: Array) -> bool: return a[0].distance_squared_to(mid) < b[0].distance_squared_to(mid)); var y := City.STREET + City.WALK; var j := 0
	for s: Array in seats:
		if n <= 0: return
		if s[2] == 0 and _rng.randf() < 0.55:
			for v in 2: if v == 0 or _rng.randf() < 0.6: var h: float = s[1] + (PI + 0.12 if v == 0 else -0.15); var q := Vector2(0.05, 0.74).rotated(-s[1]) if v == 0 else Vector2(-0.08, -0.76).rotated(-s[1]); crowd.add_fixed(j, Vector3(s[0].x + q.x, y, s[0].y + q.y), h, 10); j += 1; n -= 1
		elif s[2] == 1 and _rng.randf() < 0.4: var q := Vector2(_rng.randf_range(-0.5, 0.5), -0.02).rotated(-s[1]); crowd.add_fixed(j, Vector3(s[0].x + q.x, y if s.size() < 4 else float(s[3]), s[0].y + q.y), s[1], 10); j += 1; n -= 1

func update(cam: Vector3, fwd: Vector3, night: float) -> void:
	var on := _place(cam)
	for i in get_child_count(): var n: Node3D = get_child(i); if n != glows and n.visible != on: n.visible = on
	glows.visible = night > 0.02
	if not on: return
	mat.set_shader_parameter("clock", fposmod(crowd.clock, 48.0)); fit.update(cam)
	if cam.distance_squared_to(_cam) > 36.0 or fwd.dot(_fwd) < 0.965:
		if cam.distance_squared_to(_cam) > 1e4: _dirty = 0; _cam = cam; _fwd = fwd; for n: String in _names: _fill(n)
		else: _dirty = _names.size(); _cam = cam; _fwd = fwd
	for i in 2: if _dirty > 0: _dirty -= 1; _fill(_names[_turn]); _turn = (_turn + 1) % _names.size()
func _fill(name_: String) -> void:
	var e: Dictionary = _k[name_]; var ts: float = e.ts; var r: float = e.r1; var out := [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]; var fine: bool = e.mm.size() > 2; var rs: float = maxf(e.r0, 45.0)
	for i in range(floori((_cam.x - r) / ts), floori((_cam.x + r) / ts) + 1):
		for j in range(floori((_cam.z - r) / ts), floori((_cam.z + r) / ts) + 1):
			var k := Vector2i(i, j)
			if not e.tiles.has(k): continue
			var dx := maxf(maxf(i * ts - _cam.x, _cam.x - (i + 1) * ts), 0.0); var dz := maxf(maxf(j * ts - _cam.z, _cam.z - (j + 1) * ts), 0.0); var d := Vector3(dx, _cam.y - _ty, dz).length()
			if d > r: continue
			var c := Vector3((i + 0.5) * ts - _cam.x, 0, (j + 0.5) * ts - _cam.z); if d > ts * 0.8 and d > 30.0 and c.dot(_fwd) < 0.2 * c.length() - ts * 0.8: continue
			if fine and d < rs:
				var T: PackedFloat32Array = e.tiles[k]
				for o in range(0, T.size(), 16):
					var a := T.slice(o, o + 16); var dd := Vector3(a[3] - _cam.x, _cam.y - a[7], a[11] - _cam.z).length(); out[0 if dd < e.r0 else 1].append_array(a)
					if dd < rs: out[2].append_array(a)
			else: out[0 if d < e.r0 else 1].append_array(e.tiles[k])
	for l in e.mm.size():
		var mm: MultiMesh = e.mm[l]; var n: int = out[l].size() / 16
		if n > e.cap[l]: e.cap[l] = maxi(int(n * 1.3), 8); mm.instance_count = 0; mm.instance_count = e.cap[l]
		mm.visible_instance_count = n; if n > 0: out[l].resize(e.cap[l] * 16); mm.buffer = out[l]
func report() -> String:
	var o := ""
	for n: String in _names:
		var e: Dictionary = _k[n]; var c := 0
		for k: Vector2i in e.tiles: c += e.tiles[k].size() / 16
		o += "%s %d (%d+%d) " % [n, c, e.mm[0].visible_instance_count, e.mm[1].visible_instance_count]
	var f := 0; var near_ := 1e9; var who := Vector3.ZERO
	for q in crowd.people:
		if q.fixed:
			f += 1; var d := q.pos.distance_to(_cam)
			if d < near_: near_ = d; who = q.pos
	return o + " fixed %d nearest %.1f m at %s, seats %d" % [f, near_, who, seats.size()]
