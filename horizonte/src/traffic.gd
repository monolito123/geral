class_name Traffic
extends Node3D
## Cars, vans and buses. Moving ones keep to the lanes of the city and to the country roads, stop at red lights, for pedestrians and for the player; parked ones line the kerbs.
const KINDS := ["hatch", "saloon", "estate", "suv", "pickup", "van", "bus"]
const SHARE := [0.27, 0.25, 0.12, 0.20, 0.04, 0.09, 0.03]
const DIR: Array[Vector2] = [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]       # north, east, south, west; the next one is to the right
## linear colours and how common they are
const PAINTS := [[0.80, 0.80, 0.78, 22], [0.42, 0.43, 0.44, 15], [0.135, 0.14, 0.145, 17], [0.010, 0.010, 0.011, 17], [0.012, 0.024, 0.075, 7], [0.030, 0.10, 0.30, 5], [0.33, 0.012, 0.010, 6], [0.11, 0.010, 0.012, 3], [0.36, 0.31, 0.23, 3], [0.020, 0.060, 0.035, 2], [0.42, 0.13, 0.015, 1], [0.05, 0.16, 0.17, 2]]
const FLEET := [[0.80, 0.80, 0.78, 6], [0.62, 0.60, 0.55, 1], [0.03, 0.10, 0.30, 1], [0.42, 0.43, 0.44, 1]]; const BUSES := [[0.33, 0.012, 0.010, 1], [0.020, 0.13, 0.30, 1], [0.80, 0.80, 0.78, 1], [0.04, 0.22, 0.09, 1]]
class Auto:
	var kind := 0; var paint := 0.0; var alive := false; var mode := 0           # 0 on a lane, 1 on a crossing, 2 on a country road
	var e := 0; var d := 0; var lane := 0; var t := 0.0; var L := 1.0; var p0 := Vector2.ZERO; var p1 := Vector2.ZERO; var p2 := Vector2.ZERO; var node := -1; var ne := -1; var nd := 0; var nl := 0
	var v := 0.0; var v0 := 10.0; var acc := 0.0; var f := Vector3.ZERO; var r := Vector3.ZERO; var fwd := Vector3.FORWARD; var roll := 0.0; var steer := 0.0; var wait := 0.0; var drl := 0.0; var ogap := 1e9; var ov := 0.0; var mine := false; var dist := 0.0; var idle := 0.0
var city: City; var roads: Roads; var crowd: Crowd; var horn: Callable; var night := 0.0; var wet := 0.0; var on := true
var dims := []                                 # per kind: front axle z, rear axle z, front bumper, rear bumper, half width, height, wheel radius
var cars: Array[Auto] = []; var reach := 220.0; var near := 14.0; var mid := 45.0; var far := 130.0; var park_r := 120.0; var shadow_r := 60.0
var N_pos := PackedVector2Array(); var N_adj := PackedInt32Array(); var N_h := PackedVector2Array(); var N_deg := PackedInt32Array()
var E_ax := PackedInt32Array(); var E_na := PackedInt32Array(); var E_nb := PackedInt32Array(); var E_hw := PackedFloat32Array()
var _tile := {}; var _q := {}; var _in := {}; var _rng := RandomNumberGenerator.new(); var _frame := 0; var _slots := {}; var _hy := {}; var _taken: Array[Vector3] = []; var _pat := Vector3(1e9, 0, 0); var _road := -1; var _ri := 0; var _rt := 0.0; var _obs := []; var _seen: Array[Transform3D] = []; var _seen_k := PackedInt32Array(); var _first := true
var _mv := []; var _pk := []; var _ms := []; var _ps := []; var _blob: MultiMesh; var _pblob: MultiMesh; var _glow: MultiMesh; var _beam: MultiMesh; var _pool: Array[AnimatableBody3D] = []; var _pool_k := PackedInt32Array(); var _want: Array = []
const CAP := 26

func setup(quality: int, c: City, rd: Roads, cr: Crowd) -> void:
	city = c; roads = rd; crowd = cr; _rng.seed = 11; reach = [105.0, 145.0, 185.0, 250.0][quality]; near = [7.0, 12.0, 18.0, 28.0][quality]; mid = [24.0, 38.0, 55.0, 80.0][quality]; far = [80.0, 125.0, 170.0, 260.0][quality]; park_r = [60.0, 95.0, 135.0, 190.0][quality]; physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var shade := ShaderMaterial.new(); shade.shader = load("res://shaders/shade.gdshader"); shade.set_shader_parameter("inset", 0.05); shadow_r = minf(mid, 60.0)
	var mt := Surf.mat("vehicles"); var pl := World.webp("res://data/veh/plates.webp"); pl.convert(Image.FORMAT_R8); pl.generate_mipmaps(); mt.set_shader_parameter("plates", ImageTexture.create_from_image(pl)); var big := AABB(Vector3(-20000, -100, -20000), Vector3(40000, 3000, 40000))
	for k: String in KINDS:
		var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/veh/traffic/%s.json" % k)); dims.append([j.axles[0], j.axles[-1], -j.lo[2] + j.axles[0], j.hi[2] - j.axles[-1], minf(j.hi[0], 1.28) - (0.0 if k == "bus" else 0.14), j.hi[1], j.r]); var a := []; var b := []
		for l in 3:
			var me: ArrayMesh = load("res://data/veh/traffic/%s_%d.res" % [k, l]); me.surface_set_material(0, mt)
			for s in 2:
				var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = me; mm.instance_count = CAP if s == 0 else ([10, 40, 90][l] if k != "bus" else 1); mm.visible_instance_count = 0; mm.custom_aabb = big; var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); (a if s == 0 else b).append(mm)
				if l == 2: var sm := mm.duplicate() as MultiMesh; sm.instance_count = 0; sm.use_custom_data = false; sm.instance_count = 40; sm.visible_instance_count = 0; var si := MultiMeshInstance3D.new(); si.multimesh = sm; si.material_override = shade; si.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY; si.visible = quality > 0; add_child(si); (_ms if s == 0 else _ps).append(sm)
		_mv.append(a); _pk.append(b)
	_blob = _quads("contact", Vector2(2.72, 5.2), 60, false); _pblob = _quads("contact", Vector2(2.72, 5.2), 200, false); _beam = _quads("beam", Vector2(11.0, 20.0), 30, true); _glow = MultiMesh.new(); _glow.transform_format = MultiMesh.TRANSFORM_3D; _glow.use_colors = true; _glow.use_custom_data = true; _glow.mesh = Glow.quad(); _glow.instance_count = 160; _glow.visible_instance_count = 0; _glow.custom_aabb = big; var gi := MultiMeshInstance3D.new(); gi.multimesh = _glow; gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(gi)
	for i in 12:
		var b := AnimatableBody3D.new(); b.sync_to_physics = false; b.collision_layer = 1; b.collision_mask = 0; b.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; b.process_mode = Node.PROCESS_MODE_ALWAYS
		for k in 2: var s := CollisionShape3D.new(); s.shape = BoxShape3D.new(); b.add_child(s)
		b.position = Vector3(0, -900.0 - i * 10.0, 0); add_child(b); _pool.append(b); _pool_k.append(-1)
	_graph(); for i in [11, 20, 34, 52][quality]: cars.append(Auto.new())

func _quads(shader: String, size: Vector2, n: int, custom: bool) -> MultiMesh:
	var qm := QuadMesh.new(); qm.size = size; qm.orientation = PlaneMesh.FACE_Y; var m := ShaderMaterial.new(); m.shader = load("res://shaders/%s.gdshader" % shader); m.render_priority = 1 if custom else 0; qm.material = m; var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = custom; mm.mesh = qm; mm.instance_count = n; mm.visible_instance_count = 0; mm.custom_aabb = AABB(Vector3(-20000, -100, -20000), Vector3(40000, 3000, 40000))
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); return mm

## streets between crossings, from the outlines of the blocks
func _graph() -> void:
	var ids := {}; var c := city.cells; var lines := [{}, {}]                    # per axis: line -> {spans, stops}
	var nd := func(x: float, z: float) -> int:
		var k := Vector2i(roundi(x * 10.0), roundi(z * 10.0))
		if not ids.has(k): ids[k] = N_pos.size(); N_pos.append(Vector2(x, z)); N_h.append(Vector2.ZERO); N_deg.append(0); N_adj.append_array([-1, -1, -1, -1])
		return ids[k]
	for i in city.n_cells:
		var k := i * 12
		for s: Array in [[0, c[k], c[k + 2], c[k + 3], c[k + 4]], [0, c[k + 1], c[k + 2], c[k + 3], c[k + 5]], [1, c[k + 2], c[k], c[k + 1], c[k + 6]], [1, c[k + 3], c[k], c[k + 1], c[k + 7]]]:
			var g: Dictionary = lines[s[0]]; var key := roundi(s[1] * 10.0)
			if not g.has(key): g[key] = {at = s[1], stops = {}, spans = []}
			g[key].stops[roundi(s[2] * 10.0)] = s[2]; g[key].stops[roundi(s[3] * 10.0)] = s[3]; g[key].spans.append([s[2], s[3], s[4]])
	for ax in 2:
		for key: int in lines[ax]:
			var g: Dictionary = lines[ax][key]; var st: Array = g.stops.values(); st.sort()
			for j in st.size() - 1:
				var m: float = (st[j] + st[j + 1]) * 0.5; var hw := 0.0
				for s: Array in g.spans: if m > s[0] and m < s[1]: hw = maxf(hw, s[2])
				if hw <= 0.0: continue
				var a: int = nd.call(g.at, st[j]) if ax == 0 else nd.call(st[j], g.at); var b: int = nd.call(g.at, st[j + 1]) if ax == 0 else nd.call(st[j + 1], g.at); var e := E_ax.size(); E_ax.append(ax); E_na.append(a); E_nb.append(b); E_hw.append(hw)
				N_adj[a * 4 + (2 if ax == 0 else 1)] = e; N_adj[b * 4 + (0 if ax == 0 else 3)] = e; N_deg[a] += 1; N_deg[b] += 1
				for n: int in [a, b]: N_h[n] = Vector2(maxf(N_h[n].x, hw), N_h[n].y) if ax == 0 else Vector2(N_h[n].x, maxf(N_h[n].y, hw))
				for u in range(0, int(st[j + 1] - st[j]) + 1, 60):
					var p := N_pos[a] + (Vector2(0, u) if ax == 0 else Vector2(u, 0)); var ti := Vector2i(floori(p.x / 80.0), floori(p.y / 80.0))
					if not _tile.has(ti): _tile[ti] = []
					if not e in _tile[ti]: _tile[ti].append(e)

# ---- lanes -------------------------------------------------------------------------------------------------------
static func _offset(hw: float, lane: int) -> float: return (1.75 if lane == 0 else 5.1) if hw > 8.0 else (1.6 if hw > 4.0 else 1.45)
func _from(e: int, d: int) -> int: return E_na[e] if d == 1 or d == 2 else E_nb[e]
func _to(e: int, d: int) -> int: return E_nb[e] if d == 1 or d == 2 else E_na[e]
func _half(n: int, d: int) -> float: return N_h[n].y if d == 0 or d == 2 else N_h[n].x                # of the street that crosses
func _ends(e: int, d: int, lane: int) -> Array:
	var a := _from(e, d); var b := _to(e, d); var L := N_pos[a].distance_to(N_pos[b]); var o := DIR[(d + 1) & 3] * _offset(E_hw[e], lane); var x := minf(_half(a, d) + 4.7, L * 0.5 - 0.6); var y := minf(_half(b, d) + 5.65, L * 0.5 - 0.6); return [N_pos[a] + DIR[d] * x + o, N_pos[b] - DIR[d] * y + o]
func _enter(a: Auto, e: int, d: int, lane: int, t := 0.0) -> void:
	var q := _ends(e, d, lane); a.mode = 0; a.e = e; a.d = d; a.lane = lane; a.p0 = q[0]; a.p2 = q[1]; a.p1 = (a.p0 + a.p2) * 0.5; a.L = maxf(a.p0.distance_to(a.p2), 0.5); a.t = t; a.node = _to(e, d); a.mine = false; var best := -1.0; a.ne = -1; var wide := E_hw[e] > 8.0
	for m: Array in [[d, 0.62], [(d + 1) & 3, 0.20], [(d + 3) & 3, 0.18]]:      # straight on, right, left
		var n := N_adj[a.node * 4 + int(m[0])]
		if n < 0: continue
		var right: bool = m[0] == (d + 1) & 3; var left: bool = m[0] == (d + 3) & 3; var w: float = m[1] * _rng.randf_range(0.05, 1.0)
		if wide and ((lane == 0 and right) or (lane == 1 and left)): w *= 0.004
		if E_hw[n] < 4.0: w *= 0.12
		if a.kind == 6: w *= 1.0 if E_hw[n] > 8.0 else 0.02
		elif E_hw[n] > 8.0: w *= 1.5
		if w > best: best = w; a.ne = n; a.nd = m[0]; a.nl = (1 if right else (0 if left else lane if wide else _rng.randi() % 2)) if E_hw[n] > 8.0 else 0
	if a.ne < 0: a.ne = e; a.nd = (d + 2) & 3; a.nl = 0                          # a dead end: turn round
	var hw := E_hw[e]; a.v0 = (13.2 if hw > 8.0 else (8.6 if hw > 4.0 else 4.8)) * (0.86 + 0.28 * fposmod(a.paint * 0.37, 1.0)) * (0.85 if a.kind == 6 else 1.0)
func _cross(a: Auto) -> void:
	var q := _ends(a.ne, a.nd, a.nl); var over := a.t - a.L; a.mode = 1; a.p0 = a.p2; a.p2 = q[0]; a.p1 = (a.p0 + a.p2) * 0.5 if a.nd == a.d else (Vector2(a.p0.x, a.p2.y) if a.d == 0 or a.d == 2 else Vector2(a.p2.x, a.p0.y))
	if a.nd == (a.d + 2) & 3: a.p1 = (a.p0 + a.p2) * 0.5 + DIR[a.d] * 7.0
	a.L = maxf((2.0 * a.p0.distance_to(a.p2) + a.p0.distance_to(a.p1) + a.p1.distance_to(a.p2)) / 3.0, 0.5); a.t = maxf(over, 0.0)
static func _bez(a: Auto, u: float) -> Vector2: return a.p0.lerp(a.p1, u).lerp(a.p1.lerp(a.p2, u), u)

## crossings with signals: where two real streets meet
func lights(n: int) -> bool: return N_deg[n] > 2 and N_h[n].x > 4.0 and N_h[n].y > 4.0
## colour in 3 x 6 bits; a serial number above them makes the number plates differ
static func _pack(c: Array) -> float: return roundf(sqrt(c[0]) * 63.0) + 64.0 * roundf(sqrt(c[1]) * 63.0) + 4096.0 * roundf(sqrt(c[2]) * 63.0)
static func _pick(list: Array, u: float) -> Array:
	var s := 0.0; for c: Array in list: s += c[3]
	u *= s
	for c: Array in list:
		u -= c[3]; if u <= 0.0: return c
	return list[0]
func _kind(u: float, bus := true) -> int:
	for k in 7:
		if k == 6 and not bus: return 0
		u -= SHARE[k]; if u <= 0.0: return k
	return 0
func _dress(a: Auto) -> void: var u := _rng.randf(); a.paint = _pack(_pick(BUSES if a.kind == 6 else (FLEET if a.kind == 5 else PAINTS), u)) + 262144.0 * (_rng.randi() % 64); a.drl = 4.0 if _rng.randf() < 0.65 or a.kind == 6 else 0.0; a.roll = u * TAU; a.wait = 0.0; a.ogap = 1e9; a.idle = 0.0; a.alive = true

func _place(a: Auto, c: Vector3, fwd: Vector3, R: float) -> void:
	a.alive = false
	for k in 8:
		var ang := _rng.randf() * TAU; var r := R * (_rng.randf() if _first else _rng.randf_range(0.6, 1.0)); var l: Array = _tile.get(Vector2i(floori((c.x + cos(ang) * r) / 80.0), floori((c.z + sin(ang) * r) / 80.0)), [])
		if l.is_empty(): continue
		var e: int = l[_rng.randi() % l.size()]; var hw := E_hw[e]
		if (hw < 8.0 and _rng.randf() < 0.5) or (hw < 4.0 and _rng.randf() < 0.85): continue
		a.kind = _kind(_rng.randf()); if a.kind == 6 and hw < 8.0: a.kind = 0
		var d := (0 if E_ax[e] == 0 else 1) + 2 * (_rng.randi() % 2); var lane := _rng.randi() % 2 if hw > 8.0 else 0; var q := _ends(e, d, lane); var L: float = q[0].distance_to(q[1])
		if L < 16.0: continue
		var t := _rng.randf_range(3.0, L - 7.0); var p: Vector2 = q[0] + DIR[d] * t; var v := Vector3(p.x - c.x, 0, p.y - c.z); var dist := v.length(); var free := true
		if not _first and (dist < R * 0.5 or (dist < R * 0.92 and v.dot(fwd) > 0.35 * dist)): continue
		if _first and dist < 9.0: continue
		for o in cars: if o.alive and Vector2(o.f.x - p.x, o.f.z - p.y).length_squared() < 230.0: free = false; break
		for o: Array in _obs: if (o[0] as Vector2).distance_squared_to(p) < 200.0: free = false; break
		if not free: continue
		_dress(a); _enter(a, e, d, lane, t); a.v = a.v0 * 0.7; a.fwd = Vector3(DIR[d].x, 0, DIR[d].y); a.f = Vector3(p.x, City.STREET, p.y); a.r = a.f - a.fwd * (dims[a.kind][1] - dims[a.kind][0]); return

# ---- country roads -----------------------------------------------------------------------------------------------
## height of the lane next to a road point; kept, because the terrain is slow to ask
func _lane_y(id: int, i: int, d: int) -> float:
	var P: PackedVector3Array = roads.pts[id]
	if not _hy.has(id): var n := PackedFloat32Array(); n.resize(P.size() * 2); n.fill(NAN); _hy[id] = n
	var k := i * 2 + d; var y: float = _hy[id][k]
	if is_nan(y): var p := P[i]; var g := P[mini(i + 1, P.size() - 1)] - P[maxi(i - 1, 0)]; g.y = 0.0; g = g.normalized() * (1.0 if d == 0 else -1.0); var q := p + Vector3(-g.z, 0, g.x) * 1.95; y = (p.y if id == roads._bridge or roads._structure(p) else World.height(q.x, q.z)) + 0.075 + Roads._ramp(q); _hy[id][k] = y
	return y
func _spot(id: int, t: float, d: int) -> Vector3:
	var P: PackedVector3Array = roads.pts[id]; var x := clampf(t / Roads.STEP, 0.0, P.size() - 1.001); var i := int(x); var g := _dir_at(id, i, d); var q := P[i].lerp(P[i + 1], x - i) + Vector3(-g.y, 0, g.x) * 1.95; q.y = lerpf(_lane_y(id, i, d), _lane_y(id, i + 1, d), x - i); return q
func _dir_at(id: int, i: int, d: int) -> Vector2: var P: PackedVector3Array = roads.pts[id]; i = clampi(i, 0, P.size() - 2); return Vector2(P[i + 1].x - P[i].x, P[i + 1].z - P[i].z).normalized() * (1.0 if d == 0 else -1.0)
func _place_road(a: Auto, c: Vector3, fwd: Vector3) -> void:
	a.alive = false
	if _road < 0: return
	var P: PackedVector3Array = roads.pts[_road]; var n := P.size()
	for k in 4:
		var i := _ri + int(_rng.randf_range(45.0 if not _first else 8.0, 170.0)) * (1 if _rng.randf() < 0.5 else -1)
		if i < 3 or i > n - 4: continue
		var p := P[i]; var v := p - c; var dist := v.length(); var free := true
		if City.inside(p.x, p.z) or (not _first and dist < 420.0 and v.dot(fwd) > 0.3 * dist): continue
		for o in cars: if o.alive and o.f.distance_squared_to(p) < 900.0: free = false; break
		if not free: continue
		a.kind = _kind(_rng.randf()); if a.kind == 6: a.kind = 5
		_dress(a); a.mode = 2; a.e = _road; a.d = _rng.randi() % 2; a.L = (n - 1) * Roads.STEP; a.t = i * Roads.STEP if a.d == 0 else a.L - i * Roads.STEP; a.v0 = _rng.randf_range(19.0, 25.0); a.v = a.v0 * 0.8; a.f = _on_road(a, a.t); a.r = _on_road(a, a.t - 2.6); a.fwd = (a.f - a.r).normalized(); return
func _on_road(a: Auto, t: float) -> Vector3: return _spot(a.e, t if a.d == 0 else a.L - t, a.d)
func _find_road(c: Vector3) -> void:
	var best := 330.0; _road = -1
	for id in roads.pts.size():
		var P: PackedVector3Array = roads.pts[id]
		for i in range(0, P.size(), 24):
			var d := Vector2(P[i].x - c.x, P[i].z - c.z).length()
			if d < best: best = d; _road = id; _ri = i

# ---- driving -----------------------------------------------------------------------------------------------------
static func _idm(v: float, v0: float, gap: float, lv: float) -> float:
	var s := (2.0 + v * 1.1 + maxf(v * (v - lv) / 4.4, 0.0)) / maxf(gap, 0.1); var r := v / maxf(v0, 0.1); return clampf(2.0 * (1.0 - r * r * r * r - s * s), -8.0, 2.0)
static func _key(e: int, d: int, lane: int) -> int: return e * 4 + (d >> 1) * 2 + lane
## may this car drive onto the crossing now?
func _free(a: Auto, ds: float) -> bool:
	if lights(a.node):
		var n := N_pos[a.node]; var li := Crowd.light(n.x, n.y, crowd.clock); var ph := int(li.x); var z := a.d == 0 or a.d == 2
		if not (ph == (0 if z else 2) or (ph == (1 if z else 3) and ds < a.v * a.v / 5.0 and li.y < 2.0)): return false
	var turn := (a.nd - a.d) & 3; var tail: Array = _q.get(_key(a.ne, a.nd, a.nl), [])
	if not tail.is_empty():
		var o: Auto = tail[-1]; if o.t - dims[o.kind][1] + dims[o.kind][0] - dims[o.kind][3] < 1.5 and o.v < 3.0: return false
	for o: Auto in _in.get(a.node, []):
		if o == a or (o.mode == 1 and o.t > o.L - 5.0) or o.d == a.d: continue
		var ot := (o.nd - o.d) & 3
		if o.d == (a.d + 2) & 3 and ((turn != 3 and ot != 3) or (turn == 3 and ot == 3)): continue
		return false
	if turn == 3 and N_deg[a.node] > 2:                                          # left turn: oncoming traffic first
		var opp := N_adj[a.node * 4 + a.d]
		if opp >= 0:
			for l in 2:
				for o: Auto in _q.get(_key(opp, (a.d + 2) & 3, l), []): if o.L - o.t < 26.0 and o.v > 2.5 and (o.nd - o.d) & 3 != 3: return false
	return true

func _drive(a: Auto, dt: float, i: int) -> void:
	var D: Array = dims[a.kind]; var fo: float = D[2]; var acc := 2.0; var len_: float = D[1] - D[0] + D[3]
	if (_frame + i) % 3 == 0: _look(a, D)
	if a.ogap < 60.0: acc = minf(acc, _idm(a.v, a.v0, a.ogap, a.ov)); a.ogap -= (a.v - a.ov) * dt
	match a.mode:
		0:
			var l: Array = _q[_key(a.e, a.d, a.lane)]; var k := l.find(a); var ds := a.L - a.t - fo; var turn := (a.nd - a.d) & 3; var vt: float = [30.0, 5.2, 5.0, 6.4][turn] * (0.8 if a.kind == 6 else 1.0); acc = minf(acc, _idm(a.v, minf(a.v0, sqrt(vt * vt + 4.0 * maxf(ds + 1.0, 0.0))), 1e6, 0.0))
			if k > 0: var o: Auto = l[k - 1]; acc = minf(acc, _idm(a.v, a.v0, o.t - (dims[o.kind][1] - dims[o.kind][0] + dims[o.kind][3]) - a.t - fo, o.v))
			elif not a.mine:
				if ds < a.v * a.v / 4.0 + 9.0:
					if _free(a, ds): (_in.get_or_add(a.node, []) as Array).append(a); a.mine = true
					else: acc = minf(acc, _idm(a.v, a.v0, ds + 2.2, 0.0))
			if a.mine:
				var tail: Array = _q.get(_key(a.ne, a.nd, a.nl), [])
				if not tail.is_empty(): var o: Auto = tail[-1]; acc = minf(acc, _idm(a.v, a.v0, ds + 14.0 + o.t - len_, o.v))
				for o: Auto in _in.get(a.node, []): if o != a and o.mode == 1 and o.d == a.d and o.lane == a.lane: acc = minf(acc, _idm(a.v, a.v0, ds + o.t - (dims[o.kind][1] - dims[o.kind][0] + dims[o.kind][3]), o.v))
		1:
			var turn := (a.nd - a.d) & 3; acc = minf(acc, _idm(a.v, [a.v0, 5.2, 4.2, 6.4][turn] * (0.8 if a.kind == 6 else 1.0), 1e6, 0.0)); var tail: Array = _q.get(_key(a.ne, a.nd, a.nl), [])
			if not tail.is_empty(): var o: Auto = tail[-1]; acc = minf(acc, _idm(a.v, a.v0, a.L - a.t - fo + o.t - (dims[o.kind][1] - dims[o.kind][0] + dims[o.kind][3]), o.v))
			for o: Auto in _in.get(a.node, []): if o != a and o.mode == 1 and o.ne == a.ne and o.nl == a.nl and o.L - o.t < a.L - a.t: acc = minf(acc, _idm(a.v, a.v0, (a.L - a.t) - (o.L - o.t) - fo - (dims[o.kind][1] - dims[o.kind][0] + dims[o.kind][3]), o.v))
		2:
			var i0 := int((a.t if a.d == 0 else a.L - a.t) / Roads.STEP); var sg := 1 if a.d == 0 else -1; var x := int((14.0 + a.v) / Roads.STEP); var y := int((34.0 + a.v * 1.6) / Roads.STEP); var k := absf(_dir_at(a.e, i0 + sg * x, a.d).angle_to(_dir_at(a.e, i0 + sg * y, a.d))) / (20.0 + a.v * 0.6); acc = minf(acc, _idm(a.v, minf(a.v0, sqrt(3.2 / maxf(k, 0.002))), 1e6, 0.0))
			for o in cars: if o.alive and o != a and o.mode == 2 and o.e == a.e and o.d == a.d and o.t > a.t: acc = minf(acc, _idm(a.v, a.v0, o.t - a.t - fo - (dims[o.kind][1] - dims[o.kind][0] + dims[o.kind][3]), o.v))
			if a.L - a.t < 90.0: acc = minf(acc, _idm(a.v, a.v0, a.L - a.t - fo, 0.0))
	a.acc = lerpf(a.acc, acc, minf(dt * 9.0, 1.0)); a.v = maxf(a.v + a.acc * dt, 0.0); if a.v < 0.05 and acc <= 0.0: a.v = 0.0
	a.idle = a.idle + dt if a.v < 0.3 else 0.0; a.t += a.v * dt; var g := Vector2.ZERO; var q := Vector3.ZERO
	if a.mode == 0 and a.t >= a.L:
		if not a.mine: (_in.get_or_add(a.node, []) as Array).append(a); a.mine = true
		_cross(a)
	elif a.mode == 1 and a.t >= a.L: (_in[a.node] as Array).erase(a); var over := a.t - a.L; _enter(a, a.ne, a.nd, a.nl, over)
	if a.mode == 2: q = _on_road(a, a.t); g = _dir_at(a.e, int((a.t if a.d == 0 else a.L - a.t) / Roads.STEP), a.d)
	else: var u := clampf(a.t / a.L, 0.0, 1.0); var p := _bez(a, u); q = Vector3(p.x, City.STREET, p.y); g = a.p2 - a.p0 if a.mode == 0 else (a.p1 - a.p0).lerp(a.p2 - a.p1, u)
	a.f = q; var base: float = D[1] - D[0]; var b := a.r - q; b = b.normalized() * base if b.length_squared() > 0.01 else -a.fwd * base; a.r = q + b
	if a.mode == 2: a.r.y = _on_road(a, a.t - base).y
	a.fwd = (a.f - a.r).normalized(); a.steer = lerpf(a.steer, clampf(wrapf(Vector2(a.fwd.x, a.fwd.z).angle_to(g), -PI, PI), -0.6, 0.6), minf(dt * 8.0, 1.0)); a.roll = fposmod(a.roll + a.v * dt / float(D[6]), TAU)

## whoever stands or drives in front of the bonnet
func _look(a: Auto, D: Array) -> void:
	var F := Vector2(a.fwd.x, a.fwd.z); var R := Vector2(-F.y, F.x); var at := Vector2(a.f.x, a.f.z); a.ogap = 1e9; var by_player := false
	for o: Array in _obs:
		var rel: Vector2 = o[0] - at; var al := rel.dot(F)
		if al < -1.0 or al > 55.0: continue
		var la := rel.dot(R); var side: float = o[3] + D[4] + 0.35; var vl: float = o[1].dot(R); var tt := clampf(al / maxf(a.v, 2.0), 0.0, 1.6)
		if absf(la) > side and (la * (la + vl * tt) > 0.0 and absf(la + vl * tt) > side): continue
		var g: float = al - o[2] - D[2]
		if g < a.ogap: a.ogap = g; a.ov = maxf(o[1].dot(F), 0.0); by_player = o[4]
	if by_player and a.ogap < 9.0 and a.v < 0.6:
		a.wait += 0.05
		if a.wait > 2.6 and horn.is_valid(): horn.call(a.f); a.wait = -_rng.randf_range(1.5, 5.0)
	else: a.wait = maxf(a.wait - 0.02, 0.0)

# ---- parked cars -------------------------------------------------------------------------------------------------
static func _h(a: int, b: int) -> float: return fposmod(sin(float(a) * 12.9898 + float(b) * 78.233) * 43758.5453, 1.0)
## nobody parks where one of the player's vehicles waits
func keep_clear(p: Vector3) -> void:
	if City.inside(p.x, p.z): _taken.append(p); _slots.clear(); _pat = Vector3(1e9, 0, 0)
var _homes := {}; var _homes_c := {}
func add_home(p: Vector3, yaw: float, v: float) -> void:
	var u := fposmod(v * 7.13, 1.0); var kind := 0 if u < 0.30 else (1 if u < 0.54 else (2 if u < 0.70 else (3 if u < 0.89 else 4))); var k := Vector2i(floori(p.x / 80.0), floori(p.z / 80.0)); if not _homes.has(k): _homes[k] = PackedFloat32Array()
	_homes[k].append_array([p.x, p.z, yaw, kind, _pack(_pick(PAINTS, fposmod(v * 37.7, 1.0))) + 262144.0 * floorf(fposmod(v * 911.7, 1.0) * 63.99), p.y])
	for i in 9: _homes_c[Vector2i(floori(p.x / 500.0) + i % 3 - 1, floori(p.z / 500.0) + i / 3 - 1)] = true
func _parked(e: int) -> PackedFloat32Array:                                      # x z angle kind paint
	if _slots.has(e): return _slots[e]
	var o := PackedFloat32Array(); var hw := E_hw[e]
	if hw > 4.0:
		for s in 2:
			var d := (0 if E_ax[e] == 0 else 1) + 2 * s; var a := _from(e, d); var b := _to(e, d); var L := N_pos[a].distance_to(N_pos[b]); var x := _half(a, d) + 9.4; var i := 0; var R := DIR[(d + 1) & 3]; var off := 8.05 if hw > 8.0 else 4.18; var m := N_pos[a] + DIR[d] * L * 0.5 + R * (hw + 4.0); var c := crowd.block_at(m.x, m.y); var zone := int(city.cells[c * 12 + 8]) if c >= 0 else 0; var share: float = [0.50, 0.66, 0.55, 0.0, 0.42, 0.40][zone]
			while x < L - _half(b, d) - 9.6:
				var k := e * 97 + s * 31 + i * 7; i += 1; var kind := _kind(_h(k, 2) * 0.97, false); var hl := (float(dims[kind][1]) - float(dims[kind][0]) + float(dims[kind][2]) + float(dims[kind][3])) * 0.5; x += hl
				if _h(k, 1) < share and x + hl < L - _half(b, d) - 7.5:
					var p := N_pos[a] + DIR[d] * x + R * (off + (_h(k, 3) - 0.5) * 0.14 + (0.12 if kind == 5 else 0.0)); var ok := true
					for q in _taken: if Vector2(q.x - p.x, q.z - p.y).length_squared() < 33.0: ok = false; break
					if ok: o.append_array([p.x, p.y, atan2(-DIR[d].x, -DIR[d].y) + (_h(k, 4) - 0.5) * 0.05 + (PI if _h(k, 5) < 0.07 else 0.0), kind, _pack(_pick(FLEET if kind == 5 else PAINTS, _h(k, 6))) + 262144.0 * floorf(_h(k, 8) * 63.99)])
				x += hl + 0.75 + _h(k, 7) * 0.9
	_slots[e] = o; return o
func _park(c: Vector3, fwd: Vector3) -> void:
	_pat = c; _seen.clear(); _seen_k.clear(); var bufs := []; var cnt := []; var nb := 0
	for k in 6:
		var a := []; var n := []
		for l in 3: var b := PackedFloat32Array(); b.resize(_pk[k][l].instance_count * 16); a.append(b); n.append(0)
		bufs.append(a); cnt.append(n)
	var ns := PackedInt32Array(); ns.resize(6)
	if on and c.y < 420.0:
		var R := park_r + clampf(c.y - 40.0, 0.0, 200.0) * 0.5; var used := {}; var n := ceili(R / 80.0); var o := Vector2i(floori(c.x / 80.0), floori(c.z / 80.0)); var list := []
		for i in range(-n, n + 1):
			for j in range(-n, n + 1):
				for e: int in _tile.get(o + Vector2i(i, j), []):
					if used.has(e): continue
					used[e] = true; var S := _parked(e)
					for k in range(0, S.size(), 5):
						var d := Vector2(S[k] - c.x, S[k + 1] - c.z).length()
						if d < R: list.append([d, S[k], S[k + 1], S[k + 2], int(S[k + 3]), S[k + 4], City.STREET])
				var S2: PackedFloat32Array = _homes.get(o + Vector2i(i, j), PackedFloat32Array())
				for k in range(0, S2.size(), 6):
					var d := Vector2(S2[k] - c.x, S2[k + 1] - c.z).length()
					if d < R: list.append([d, S2[k], S2[k + 1], S2[k + 2], int(S2[k + 3]), S2[k + 4], S2[k + 5]])
		list.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for s: Array in list:
			var y: float = s[6]; var d := Vector2(s[0], c.y - y).length(); var l := 0 if d < near * 0.85 else (1 if d < mid else 2); var k: int = s[4]; var mm: MultiMesh = _pk[k][l]
			while l < 2 and cnt[k][l] >= mm.instance_count: l += 1; mm = _pk[k][l]
			if cnt[k][l] >= mm.instance_count: continue
			var i: int = cnt[k][l] * 16; cnt[k][l] += 1; var ca := cos(s[3]); var sa := sin(s[3]); var b: PackedFloat32Array = bufs[k][l]; b[i] = ca; b[i + 2] = sa; b[i + 3] = s[1]; b[i + 5] = 1.0; b[i + 7] = y; b[i + 8] = -sa; b[i + 10] = ca; b[i + 11] = s[2]; b[i + 12] = s[5]; b[i + 13] = s[1]; b[i + 14] = (_h(int(s[1] * 3.0), 9) - 0.5) * 0.5; bufs[k][l] = b
			if d < shadow_r and ns[k] < 40: _ps[k].set_instance_transform(ns[k], Transform3D(Basis(Vector3.UP, s[3]), Vector3(s[1], y, s[2]))); ns[k] += 1
			if d < 70.0 and nb < 200: _pblob.set_instance_transform(nb, Transform3D(Basis(Vector3.UP, s[3]).scaled_local(_blob_scale(k)), Vector3(s[1], y + 0.03, s[2]))); nb += 1
			if s[0] < 60.0: _seen.append(Transform3D(Basis(Vector3.UP, s[3]), Vector3(s[1], y, s[2]))); _seen_k.append(k)
	_pblob.visible_instance_count = nb
	for k in 6:
		_ps[k].visible_instance_count = ns[k]
		for l in 3: _pk[k][l].buffer = bufs[k][l]; _pk[k][l].visible_instance_count = cnt[k][l]
func _blob_scale(k: int) -> Vector3: return Vector3(dims[k][4] / 0.86, 1.0, (float(dims[k][1]) - float(dims[k][0]) + float(dims[k][2]) + float(dims[k][3])) / 4.2)

# ---- every frame -------------------------------------------------------------------------------------------------
func update(c: Vector3, fwd: Vector3, dt: float, focus: Vector3, player: Vector3, vehicles: Array) -> void:
	var ground_y := City.STREET if c.x > -3950.0 and c.x < -20.0 and c.z > 9500.0 and c.z < 12750.0 else World.height(c.x, c.z); var up := c.y - ground_y; visible = on and up < 700.0; _frame += 1; _obs.clear()
	if not visible: return
	if player.x < 1e8: _obs.append([Vector2(player.x, player.z), Vector2.ZERO, 0.4, 0.4, true])
	for v: Vehicle in vehicles:
		if v is Ship or v.global_position.distance_squared_to(c) > 90000.0 or v.global_position.y > ground_y + 30.0: continue
		_obs.append([Vector2(v.global_position.x, v.global_position.z), Vector2(v.linear_velocity.x, v.linear_velocity.z), 2.4 if v is Car else 5.0, 1.0 if v is Car else 5.0, v.driven])
	for p in crowd.people: if p.alive and p.state == Crowd.CROSS and p.way.size() == 1 and p.wait >= 0.0: _obs.append([Vector2(p.pos.x, p.pos.z), Vector2(p.dir.x, p.dir.y) * 1.3, 0.35, 0.35, false])
	var town := c.x > -3950.0 and c.x < -20.0 and c.z > 9500.0 and c.z < 12750.0; _rt -= dt
	if not town and (_rt <= 0.0 or _first): _rt = 1.0; _find_road(c)
	var R := reach + clampf(up - 25.0, 0.0, 300.0); _q.clear()
	for a in cars:
		if a.alive and a.mode == 0: var k := _key(a.e, a.d, a.lane); (_q.get_or_add(k, []) as Array).append(a)
	for k: int in _q: (_q[k] as Array).sort_custom(func(a: Auto, b: Auto) -> bool: return a.t > b.t)
	var n_on := cars.size() if town else (cars.size() * 2) / 5; if night > 0.5: n_on = n_on * 2 / 3
	for i in cars.size():
		var a := cars[i]; var v := a.f - c; a.dist = v.length(); var seen := v.dot(fwd) > 0.35 * a.dist
		if a.alive and (i >= n_on and not seen or (a.mode == 2) == town and not seen or a.dist > (R * 1.2 if a.mode < 2 else 760.0) or (a.idle > 75.0 and not seen) or (a.mode == 2 and a.t > a.L - 3.0 and not seen)): _leave(a)
		if not a.alive:
			if i >= n_on: continue
			if town: _place(a, c, fwd, R)
			else: _place_road(a, c, fwd)
			if not a.alive: continue
			if a.mode == 0:
				var l: Array = _q.get_or_add(_key(a.e, a.d, a.lane), []); l.append(a); l.sort_custom(func(x: Auto, y: Auto) -> bool: return x.t > y.t)
		if dt > 0.0: _drive(a, dt, i)
	_first = false; _draw(c, fwd)
	if c.distance_squared_to(_pat) > 25.0 or (_frame % 40 == 0 and town): _park(c, fwd) if town or _pat.x < 1e8 or _homes_c.has(Vector2i(floori(c.x / 500.0), floori(c.z / 500.0))) else null
	_bodies(focus)
func _leave(a: Auto) -> void: a.alive = false; if a.node >= 0 and _in.has(a.node): (_in[a.node] as Array).erase(a)

func _draw(c: Vector3, fwd: Vector3) -> void:
	var cnt := PackedInt32Array(); cnt.resize(21); var ns := PackedInt32Array(); ns.resize(7); var nb := 0; var ng := 0; var nl := 0; var lit := clampf(maxf(night * 3.0, wet * 1.5), 0.0, 1.0); Wet.cars.clear()
	for a in cars:
		if not a.alive: continue
		var v := a.f - c; var d := v.length(); a.dist = d
		if d > 25.0 and v.dot(fwd) < -0.05 * d: continue
		var D: Array = dims[a.kind]; var x := Vector3(-a.fwd.z, 0, a.fwd.x).normalized(); var B := Basis(x, x.cross(a.fwd).normalized(), -a.fwd); var O := a.f + a.fwd * float(D[0]); var l := 0 if d < near else (1 if d < mid else 2); var k := a.kind * 3 + l
		if cnt[k] >= CAP: continue
		var turn := (a.nd - a.d) & 3; var bl := 0
		if a.mode < 2 and (a.mode == 1 or a.L - a.t < 34.0) and fposmod(crowd.clock * 1.45 + a.paint * 0.013, 1.0) < 0.5: bl = 2 if turn == 3 else (4 if turn == 1 else 0)
		var brake := a.acc < -0.7 or a.v < 0.15; var head := 10.0 if lit > 0.3 else a.drl; var mm: MultiMesh = _mv[a.kind][l]; mm.set_instance_transform(cnt[k], Transform3D(B, O)); mm.set_instance_custom_data(cnt[k], Color(a.paint, a.roll, a.steer, (1.0 if brake else 0.0) + bl + 8.0 * head)); cnt[k] += 1
		if d < shadow_r and ns[a.kind] < 40: _ms[a.kind].set_instance_transform(ns[a.kind], Transform3D(B, O)); ns[a.kind] += 1
		if d < 90.0 and nb < _blob.instance_count: _blob.set_instance_transform(nb, Transform3D(B.scaled_local(_blob_scale(a.kind)), O + B.y * 0.015)); nb += 1
		if lit > 0.02 and d < 900.0:
			var w := float(D[4]) * 0.78; var y := 0.72 if a.kind != 6 else 0.75; var face := clampf(-v.dot(a.fwd) / maxf(d, 1.0) * 1.35, -1.0, 1.0)
			for s: float in [-1.0, 1.0]:
				if ng >= _glow.instance_count: break
				if Wet.active and d < 130.0: var at := O + B * Vector3(s * w, y if face > 0.0 else y + 0.12, float(D[0]) - float(D[2]) - 0.05 if face > 0.0 else float(D[1]) + float(D[3]) + 0.05); Wet.cars.append([at, Wet.LAMP.x * night * absf(face) * (Vector3(1.0, 0.93, 0.80) * 230.0 * absf(face) if face > 0.0 else Vector3(1.0, 0.03, 0.015) * (75.0 if brake else 16.0))])
				var front := face > 0.0; var st := absf(face) * lit * (0.10 if front else (0.05 if brake else 0.018))
				if st < 0.002: continue
				_glow.set_instance_transform(ng, Transform3D(Basis.IDENTITY, O + B * Vector3(s * w, y if front else y + 0.12, float(D[0]) - float(D[2]) - 0.05 if front else float(D[1]) + float(D[3]) + 0.05))); _glow.set_instance_color(ng, Color(1.0, 0.92, 0.78, 0.14) if front else Color(1.0, 0.03, 0.015, 0.10)); _glow.set_instance_custom_data(ng, Color(st, 0, 0, 1)); ng += 1
			if d < 110.0 and nl < _beam.instance_count and night > 0.05: _beam.set_instance_transform(nl, Transform3D(B, O + a.fwd * (10.2 - float(D[0]) + float(D[2])) + B.y * 0.03)); _beam.set_instance_custom_data(nl, Color(night, 0, 0, 0)); nl += 1
	for k in 7:
		_ms[k].visible_instance_count = ns[k]
		for l in 3: _mv[k][l].visible_instance_count = cnt[k * 3 + l]
	_blob.visible_instance_count = nb; _glow.visible_instance_count = ng; _beam.visible_instance_count = nl

## solid boxes for the cars around the player
func _bodies(p: Vector3) -> void:
	var L := []
	for a in cars: if a.alive: var d := a.f.distance_squared_to(p); if d < 1600.0: L.append([d, a.kind, a, 0])
	for i in _seen.size(): var d := _seen[i].origin.distance_squared_to(p); if d < 900.0: L.append([d, _seen_k[i], null, i])
	L.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0]); _want = L.slice(0, _pool.size())
func _physics_process(_dt: float) -> void:
	for i in _pool.size():
		var b := _pool[i]
		if i >= _want.size():
			if b.position.y > -800.0: b.position = Vector3(0, -900.0 - i * 10.0, 0)
			continue
		var w: Array = _want[i]; var D: Array = dims[w[1]]
		if _pool_k[i] != w[1]:
			_pool_k[i] = w[1]; var z0 := float(D[0]) - float(D[2]); var z1 := float(D[1]) + float(D[3]); var h: float = D[5]; var belt := h * (0.60 if w[1] < 5 else 0.5); var s0: CollisionShape3D = b.get_child(0); var s1: CollisionShape3D = b.get_child(1); (s0.shape as BoxShape3D).size = Vector3(D[4] * 2.0, belt - 0.2, z1 - z0); s0.position = Vector3(0, (belt + 0.2) * 0.5, (z0 + z1) * 0.5)
			var c0 := lerpf(z0, z1, 0.30 if w[1] < 5 else 0.12 if w[1] == 5 else 0.0); var c1 := lerpf(z0, z1, 0.66 if w[1] == 4 else (0.84 if w[1] == 1 else 0.96)) if w[1] < 5 else z1; (s1.shape as BoxShape3D).size = Vector3(D[4] * (1.45 if w[1] < 5 else 1.9), h - belt, c1 - c0); s1.position = Vector3(0, (belt + h) * 0.5, (c0 + c1) * 0.5)
		if w[2] == null: b.transform = _seen[w[3]] if w[3] < _seen.size() else b.transform
		else: var a: Auto = w[2]; var x := Vector3(-a.fwd.z, 0, a.fwd.x).normalized(); b.transform = Transform3D(Basis(x, x.cross(a.fwd).normalized(), -a.fwd), a.f + a.fwd * float(D[0]))

## for the crowd: position, velocity, half length, half width, direction. Most of these stop in time, so people only run from the fast ones close by.
func threats(c: Vector3) -> Array:
	var o := []
	for a in cars: if a.alive and a.f.distance_squared_to(c) < 3600.0: var D: Array = dims[a.kind]; var hl := (float(D[1]) - float(D[0]) + float(D[2]) + float(D[3])) * 0.5; o.append([a.f + a.fwd * (float(D[2]) - hl), a.fwd * a.v * 0.3, hl, D[4], a.fwd])
	return o
## the nearest engines, for the sound
func loudest(c: Vector3, n := 2) -> Array[Auto]:
	var L: Array[Auto] = []; for a in cars: if a.alive and a.dist < 70.0: L.append(a)
	L.sort_custom(func(x: Auto, y: Auto) -> bool: return x.dist / (4.0 + x.v) < y.dist / (4.0 + y.v)); return L.slice(0, n)
func report() -> String:
	var n := 0; var go := 0; var st := 0; var x := 0; var v := 0.0; var near_ := 0; var hit := 0
	for a in cars:
		if not a.alive: continue
		n += 1; v += a.v; go += 1 if a.v > 1.0 else 0; st += 1 if a.idle > 25.0 else 0; x += 1 if a.mode == 1 else 0; near_ += 1 if a.dist < 90.0 else 0
		for b in cars: if b != a and b.alive and (a.f + a.r).distance_to(b.f + b.r) < 5.0: hit += 1
	return "%d cars, %d moving, %d on crossings, %d stuck, %d overlapping, mean %.1f km/h, %d within 90 m; %d streets, %d crossings" % [n, go, x, st, hit / 2, v / maxi(n, 1) * 3.6, near_, E_ax.size(), N_pos.size()]
