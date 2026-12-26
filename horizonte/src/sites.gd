class_name Sites
extends Node3D
## Everything built outside the city grid: four airfields, the harbour, the lighthouse, the suspension bridge and the towns.
const P := Vector3(1, 1, 1)
var glow := Glow.new()
var st := Statics.new()
var q := 2
var spawn := {}                                # name -> Transform3D, -Z looks forward
var beam_node: Node3D
var _t := []                                   # {c, near, far, on}

func setup(quality: int) -> void:
	q = quality; add_child(glow)
	for a: Dictionary in World.info.airports: _airfield(a)
	_bridge(); _harbour(); _lighthouse(Vector3(-2592.0, 0, 12879.0)); _towns(); st.enter(self)

func _exit_tree() -> void: st.free_all()

# ---- airfields -------------------------------------------------------------------------------------------------
func _strip(b: Surf.Builder, w: Vector4, along: bool, y: float, type: float, num := 0.0) -> void:
	var n := ceili((w.y - w.x if along else w.w - w.z) / 60.0); var hw := (w.w - w.z if along else w.y - w.x) * 0.5; var L := w.y - w.x if along else w.w - w.z; var v := b.V.size(); var k := Vector4(hw, L, type, num)
	for i in n + 1:
		var s := L * i / n
		for e: float in [-1.0, 0.0, 1.0]:
			var p := Vector3((w.z + w.w) * 0.5 + e * hw, y, -(w.x + s)) if along else Vector3(w.z + s, y, -((w.x + w.y) * 0.5 - e * hw)); b.vert(p, Vector3.UP, k, Vector2.ZERO, Vector2(e * hw, s))
	for i in n:
		for j in 2: var c := v + i * 3 + j; b.quad(c, c + 1, c + 4, c + 3)

func _hangar(s: Solid, at: Vector3, w: float, d: float, h: float, tint: Vector3, yaw := 0.0) -> void:
	var keep := s.xf; s.xf = keep * Transform3D(Basis(Vector3.UP, yaw), at); var x := w * 0.5; var z := d * 0.5; s.look(9, tint, 0.55, 0.2, 0.22)
	s.quad(Vector3(-x, 0, -z), Vector3(-x, 0, z), Vector3(-x, h, z), Vector3(-x, h, -z), Vector3.LEFT); s.quad(Vector3(x, 0, -z), Vector3(x, 0, z), Vector3(x, h, z), Vector3(x, h, -z), Vector3.RIGHT); var arc := PackedVector2Array(); var n := 12
	for i in n + 1: var t := PI * i / n; arc.append(Vector2(-cos(t) * (x + 0.4), h + sin(t) * w * 0.17))
	for i in n:
		var a := arc[i]; var b := arc[i + 1]; var m := (a + b) * 0.5; var nn := Vector3(m.x / (x * x), (m.y - h + w * 0.05) / (w * w * 0.05), 0); s.look(9, tint * 0.85, 0.5, 0.3, 0.22); s.quad(Vector3(a.x, a.y, -z - 0.5), Vector3(b.x, b.y, -z - 0.5), Vector3(b.x, b.y, z + 0.5), Vector3(a.x, a.y, z + 0.5), nn)
		s.look(9, tint, 0.55, 0.2, 0.22)
		for e: float in [-1.0, 1.0]: s.tri(Vector3(clampf(a.x, -x, x), a.y, z * e), Vector3(clampf(b.x, -x, x), b.y, z * e), Vector3(0, h, z * e), Vector3(0, 0, e))
	s.quad(Vector3(-x, 0, -z), Vector3(x, 0, -z), Vector3(x, h, -z), Vector3(-x, h, -z), Vector3.FORWARD); s.quad(Vector3(-x, h * 0.92, z), Vector3(x, h * 0.92, z), Vector3(x, h, z), Vector3(-x, h, z), Vector3.BACK); var np := 6
	for i in np: var c := -x + w * (i + 0.5) / np; s.look(-1, (Vector3(0.42, 0.45, 0.47) if i % 2 == 0 else Vector3(0.36, 0.39, 0.41)), 0.5, 0.1); s.box(Vector3(c, h * 0.46, z - (0.15 if i % 2 == 0 else 0.35)), Vector3(w / np * 0.5 + 0.05, h * 0.46, 0.08)); s.look(-1, Vector3(0.03, 0.04, 0.05), 0.08); s.box(Vector3(c, h * 0.68, z - (0.07 if i % 2 == 0 else 0.27)), Vector3(w / np * 0.36, h * 0.07, 0.02))
	s.look(-1, Vector3(0.9, 0.88, 0.8), 0.5, 0.0, 0.4, 0.9); s.box(Vector3(0, h * 0.985, z + 0.25), Vector3(0.5, 0.12, 0.2)); s.shapes.append([s.xf * Transform3D(Basis.IDENTITY, Vector3(0, h * 0.6, 0)), Vector3(x, h * 0.6, z)]); s.xf = keep

func _tower(s: Solid, at: Vector3, h: float) -> void:
	s.look(1, P * 1.7, 0.8, 0.0, 0.3); s.box(at + Vector3(0, 2.6, 0), Vector3(7, 2.6, 5), Basis.IDENTITY, true); s.lathe(at, PackedVector2Array([Vector2(3.2, 0), Vector2(2.7, h * 0.5), Vector2(2.6, h - 5.0), Vector2(5.6, h - 1.4), Vector2(5.6, h - 0.4), Vector2(4.3, h - 0.4)]), 20); s.shapes.append([s.xf * Transform3D(Basis.IDENTITY, at + Vector3(0, h * 0.5, 0)), Vector3(2.6, h * 0.5, 2.6)])
	s.look(-1, Vector3(0.025, 0.05, 0.055), 0.04); s.lathe(at, PackedVector2Array([Vector2(4.1, h - 0.4), Vector2(5.1, h + 3.0)]), 8); s.look(-1, P * 0.62, 0.5)
	for i in 8: var t := TAU * i / 8; s.beam(at + Vector3(sin(t) * 4.12, h - 0.4, cos(t) * 4.12), at + Vector3(sin(t) * 5.12, h + 3.0, cos(t) * 5.12), 0.12, 0.12)
	s.lathe(at, PackedVector2Array([Vector2(5.2, h + 3.0), Vector2(5.7, h + 3.2), Vector2(5.5, h + 3.7), Vector2(0.0, h + 4.2)]), 16); s.look(-1, P * 0.4, 0.4, 0.8); s.cyl(at + Vector3(0, h + 4, 0), at + Vector3(0, h + 10, 0), 0.08, 0.04, 6); s.cyl(at + Vector3(1.6, h + 4, 1), at + Vector3(1.6, h + 7, 1), 0.05, 0.03, 6); s.box(at + Vector3(-1.5, h + 5.0, 0), Vector3(1.4, 0.35, 0.1))
	s.look(1, P * 1.2, 0.8, 0.0, 0.3)
	for i in 5: s.look(-1, Vector3(0.03, 0.04, 0.05), 0.06); s.box(at + Vector3(-5.2 + i * 2.6, 3.0, 5.01), Vector3(0.9, 0.8, 0.02))

func _airfield(a: Dictionary) -> void:
	var f := Transform3D(Basis(Vector3.UP, -deg_to_rad(a.deg)), Vector3(a.x, a.level, a.z)); var b := Surf.Builder.new(); var num := roundi(fposmod(float(a.deg), 360.0) / 10.0); num = 36 if num == 0 else num
	var L := func(al: float, ac: float, y := 0.0) -> Vector3: return Vector3(ac, y, -al)
	var rw := []
	for r: Array in a.strips:
		var w := Vector4(r[1], r[2], r[3], r[4]); var t: int = r[0]; _strip(b, w, t != 2, [0.10, 0.075, 0.07, 0.06, 0.06][t], 1.0 if t == 2 else float(t), num); if t == 0: rw = r
		if t == 1 or t == 2:                                                 # blue lights along the taxiways
			var n := ceili((w.y - w.x if t == 1 else w.w - w.z) / 45.0)
			for i in n + 1:
				for e: float in [-1.0, 1.0]: var p: Vector3 = L.call(lerpf(w.x, w.y, float(i) / n), (w.z + w.w) * 0.5 + e * ((w.w - w.z) * 0.5 + 0.8)) if t == 1 else L.call((w.x + w.y) * 0.5 + e * ((w.y - w.x) * 0.5 + 0.8), lerpf(w.z, w.w, float(i) / n)); glow.add(f * (p + Vector3.UP * 0.3), Color(0.03, 0.12, 1.0), 0.28, 0.035)
	var mt := Surf.mat("tarmac"); Wet.pair(mt, "tarmac_wet", q); Solid.place(self, b.commit(1, mt), f, 9000.0, false); var c0 := (float(rw[3]) + float(rw[4])) * 0.5; var hw := (float(rw[4]) - float(rw[3])) * 0.5; var lamps := []; var n := int((rw[2] - rw[1]) / 60.0)
	for i in n + 1:
		for e: float in [-1.0, 1.0]: var p: Vector3 = L.call(lerpf(rw[1], rw[2], float(i) / n), c0 + e * (hw + 1.2)); lamps.append(f * Transform3D(Basis.IDENTITY, p)); glow.add(f * (p + Vector3.UP * 0.35), Color(1.0, 0.85, 0.6), 0.4, 0.07)
	for e: float in [-1.0, 1.0]:                                              # threshold: green towards the approach; red bars behind; approach line
		var al: float = rw[1] if e < 0 else rw[2]
		for i in 9: glow.add(f * L.call(al + e * 1.5, c0 + (i - 4) * hw / 4.4, 0.3), Color(0.05, 1.0, 0.25), 0.4, 0.06)
		if hw > 20.0:
			for i in 10: glow.add(f * L.call(al + e * (30.0 + i * 30.0), c0, 0.6), Color(1.0, 0.95, 0.85), 0.5, 0.09)
		for i in 4: glow.add(f * L.call(al - e * 300.0, c0 - e * -1.0 * (hw + 8.0 + i * 4.0), 0.8), Color(1.0, 0.95, 0.9) if i < 2 else Color(1.0, 0.03, 0.02), 0.5, 0.12, 0.0, 0.35)
	var s := Solid.new(); s.look(-1, Vector3(0.75, 0.62, 0.08), 0.5); s.cyl(Vector3.ZERO, Vector3(0, 0.26, 0), 0.07, 0.07, 6); s.look(-1, P * 0.7, 0.2); s.cyl(Vector3(0, 0.26, 0), Vector3(0, 0.40, 0), 0.08, 0.05, 6); Solid.many(self, s.mesh(Solid.material()), lamps, 220.0, PackedColorArray(), false)
	s = Solid.new(); var big: bool = a.name == "city"; var white := Vector3(3.2, 3.25, 3.3); var sock: Vector3
	match a.name:
		"city":
			for i in 4: _hangar(s, L.call(-250.0 + i * 78.0, -222.0), 62.0, 46.0, 13.0, [white, Vector3(1.6, 2.2, 2.8), white, Vector3(2.6, 2.5, 2.3)][i], PI * 0.5)
			_tower(s, L.call(120.0, -214.0), 38.0); var fm := Surf.mat("facade"); fm.set_shader_parameter("detail_end", 200.0)
			for e: Array in [[470.0, -221.0, 300.0, 30.0, 13.5, 4, 3], [470.0, -216.0, 90.0, 46.0, 18.0, 4, 1]]: var m := Transform3D(f.basis * Basis(Vector3.UP, PI * 0.5), f * L.call(e[0], e[1])); m.basis = m.basis * Basis.from_scale(Vector3(e[2], e[4], e[3])); _shell(City.shell(1, true, fm), m, Color(e[5], e[6], 151, 3)); st.box(Transform3D(f.basis * Basis(Vector3.UP, PI * 0.5), f * L.call(e[0], e[1], e[4] * 0.5)), Vector3(e[2], e[4], e[3]) * 0.5)
			for i in 4:                                                          # boarding bridges
				var al := 365.0 + i * 70.0; s.look(9, P * 2.9, 0.5, 0.2, 0.3); s.beam(L.call(al, -207.0, 5.4), L.call(al, -176.0, 4.6), 3.0, 3.0, true); s.box(L.call(al, -174.0, 4.5), Vector3(2.4, 1.7, 2.6)); s.look(-1, Vector3(0.03, 0.04, 0.05), 0.08); s.box(L.call(al, -171.5, 5.0), Vector3(0.05, 0.5, 2.0)); s.look(1, P * 1.4); s.cyl(L.call(al, -204.0, 0.0), L.call(al, -204.0, 4.0), 0.9, 0.9, 12); s.look(-1, P * 0.35, 0.5, 0.6); s.cyl(L.call(al, -178.0, 0.0), L.call(al, -178.0, 3.2), 0.35, 0.35, 8)
			for i in 6:                                                          # floodlight masts
				var p: Vector3 = L.call(-250.0 + i * 190.0, -52.0 - 143.0); s.look(-1, P * 0.45, 0.4, 0.8); s.cyl(p, p + Vector3.UP * 22.0, 0.22, 0.12, 8); s.look(-1, P * 0.9, 0.4, 0.0, 0.4, 1.0); s.box(p + Vector3(0.3, 22.0, 0), Vector3(0.25, 0.35, 1.6)); glow.add(f * (p + Vector3(0.6, 22, 0)), Color(1, 0.92, 0.8), 1.2, 0.16)
			glow.add(f * L.call(120.0, -214.0, 48.5), Color(1.0, 0.05, 0.03), 0.7, 0.14, 2.0, 0.2); sock = L.call(-360.0, 40.0); spawn.jet = f * Transform3D(Basis(Vector3.UP, -PI * 0.5), L.call(-60.0, -120.0)); spawn.airport = f * Transform3D(Basis(Vector3.UP, -PI * 0.5), L.call(560.0, -120.0)); spawn.runway_city = f * Transform3D(Basis.IDENTITY, L.call(-1200.0, 90.0))
		"desert":
			for i in 3: _hangar(s, L.call(-300.0 + i * 38.0, -108.0 + 26.0 - 22.0), 32.0, 26.0, 7.5, [Vector3(2.6, 2.3, 1.9), white, Vector3(2.0, 1.6, 1.2)][i], PI * 0.5)
			_tower(s, L.call(-170.0, -100.0), 15.0); s.look(-1, P * 1.0, 0.5); for i in 2: s.cyl(L.call(-125.0 + i * 9.0, -96.0), L.call(-125.0 + i * 9.0, -96.0, 5.0), 3.6, 3.6, 24)
			sock = L.call(-100.0, 0.0); spawn.desert_airfield = f * Transform3D(Basis(Vector3.UP, -PI * 0.5), L.call(-222.0, -52.0))
		"glacier":
			for i in 2: _hangar(s, L.call(-238.0 + i * 36.0, 44.0), 30.0, 22.0, 7.0, [Vector3(2.4, 0.5, 0.35), white][i], -PI * 0.5)
			_tower(s, L.call(-160.0, 40.0), 11.0); sock = L.call(-60.0, 10.0); spawn.glacier_airfield = f * Transform3D(Basis(Vector3.UP, PI * 0.5), L.call(-184.0, 6.0))
		"forest":
			for i in 2: _hangar(s, L.call(-460.0 + i * 36.0, 28.0), 30.0, 22.0, 7.0, [Vector3(0.9, 1.5, 0.9), white][i], -PI * 0.5)
			_tower(s, L.call(-380.0, 26.0), 13.0); sock = L.call(-300.0, -8.0); spawn.forest_airfield = f * Transform3D(Basis(Vector3.UP, PI * 0.5), L.call(-404.0, -13.0))
	var wd := Vector3(0.8, 0, 0.6); s.look(-1, P * 0.7, 0.4, 0.3); s.cyl(sock, sock + Vector3.UP * 6.2, 0.06, 0.05, 8); var dir := (f.basis.inverse() * wd).normalized()
	for i in 5: s.look(-1, Vector3(0.95, 0.22, 0.02) if i % 2 == 0 else P * 0.8, 0.9); s.cyl(sock + Vector3.UP * (6.0 - i * i * 0.05) + dir * i * 0.7, sock + Vector3.UP * (6.0 - (i + 1) * (i + 1) * 0.05) + dir * (i + 1) * 0.7, 0.42 - i * 0.05, 0.37 - i * 0.05, 12, false)
	Solid.place(self, s.mesh(Solid.material()), f, 7000.0 if big else 4500.0); st.solid(s, f)

func _shell(m: Mesh, x: Transform3D, c: Color) -> void:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = m; mm.instance_count = 1; mm.set_instance_transform(0, x); mm.set_instance_custom_data(0, c); var n := MultiMeshInstance3D.new(); n.multimesh = mm; n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; n.custom_aabb = (x * AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)).grow(6.0); add_child(n)

# ---- suspension bridge -------------------------------------------------------------------------------------------
func _bridge() -> void:
	var b: Dictionary = World.info.bridge; var y: float = b.deck; var z: float = b.z; var s := Solid.new(); var red := Vector3(0.62, 0.115, 0.055); var top := y + 66.0; var hz := 7.6
	s.look(-1, red, 0.55); s.box(Vector3((b.x0 + b.x1) * 0.5, y - 1.35, z), Vector3((b.x1 - b.x0) * 0.5, 1.1, 5.6)); s.look(1, P * 1.1, 0.85); s.box(Vector3((b.x0 + b.x1) * 0.5, y - 0.12, z), Vector3((b.x1 - b.x0) * 0.5, 0.14, 7.2)); st.box(Transform3D(Basis.IDENTITY, Vector3((b.x0 + b.x1) * 0.5, y - 0.95, z)), Vector3((b.x1 - b.x0) * 0.5 + 6.0, 1.0, 7.2))
	for x: float in [b.wa, b.wb]:
		var g := minf(World.height(x, z - hz), World.height(x, z + hz)) - 6.0; var ft := maxf(5.0, g + 7.5); s.look(1, P * 1.5, 0.85, 0.0, 0.25); s.box(Vector3(x, (g + ft) * 0.5, z), Vector3(9.0, (ft - g) * 0.5, 15.0), Basis.IDENTITY, true); s.look(-1, red, 0.5)
		for e: float in [-1.0, 1.0]:
			for k: Array in [[ft, y + 18.0, 2.6, 2.0], [y + 18.0, y + 42.0, 2.2, 1.75], [y + 42.0, top, 1.8, 1.5]]: s.box(Vector3(x, (k[0] + k[1]) * 0.5, z + e * hz), Vector3(k[2], (k[1] - k[0]) * 0.5, k[3]), Basis.IDENTITY, true); s.box(Vector3(x, k[1] - 0.4, z + e * hz), Vector3(k[2] + 0.35, 0.4, k[3] + 0.35))
			s.box(Vector3(x, top + 0.8, z + e * hz), Vector3(1.4, 1.0, 1.0)); glow.add(Vector3(x, top + 3.0, z + e * hz), Color(1.0, 0.03, 0.02), 0.9, 0.2, 2.0, 0.25)
		for k: float in [y - 6.0, y + 20.0, y + 43.0, top - 2.0]: s.box(Vector3(x, k, z), Vector3(1.5, 1.9 if k > y else 1.5, hz)); for e: float in [-1.0, 1.0]: s.box(Vector3(x + 1.5 * e, k, z), Vector3(0.12, 1.2, hz - 2.4))
	for x: float in [b.x0 + 2.0, b.x1 - 2.0]: var g := World.height(x, z) - 8.0; s.look(1, P * 1.4, 0.9, 0.0, 0.25); s.box(Vector3(x, (g + y - 0.3) * 0.5, z), Vector3(9.0, (y - 0.3 - g) * 0.5, 9.5), Basis.IDENTITY, true)
	var rope := []; var hang := Solid.new(); hang.look(-1, red * 0.9, 0.5, 0.2); var cab := func(x: float) -> float:
		if x < b.wa: var t: float = (x - b.x0) / (b.wa - b.x0); return lerpf(y + 1.0, top + 1.0, t) - 12.0 * t * (1.0 - t)
		if x > b.wb: var t: float = (b.x1 - x) / (b.x1 - b.wb); return lerpf(y + 1.0, top + 1.0, t) - 12.0 * t * (1.0 - t)
		var u: float = (x - (b.wa + b.wb) * 0.5) / ((b.wb - b.wa) * 0.5); return y + 3.4 + (top - y - 2.4) * u * u
	s.look(-1, red, 0.5)
	for e: float in [-1.0, 1.0]:
		var p := PackedVector3Array(); var x: float = b.x0
		while x <= b.x1 + 0.1: p.append(Vector3(x, cab.call(x), z + e * hz)); x += 10.0 if x < b.x1 - 10.0 else maxf(b.x1 - x, 0.2)
		s.tube(p, 0.34, 7); x = b.x0 + 12.0
		while x < b.x1 - 6.0:
			var c: float = cab.call(x); if absf(x - b.wa) > 4.0 and absf(x - b.wb) > 4.0 and c - y > 0.8: rope.append([Vector3(x, y - 0.5, z + e * hz), Vector3(x, c, z + e * hz), 0.075, red * 0.9])
			x += 10.0
		s.box(Vector3((b.x0 + b.x1) * 0.5, y + 0.05, z + e * 7.25), Vector3((b.x1 - b.x0) * 0.5, 0.2, 0.12)); hang.box(Vector3((b.x0 + b.x1) * 0.5, y + 1.15, z + e * 7.25), Vector3((b.x1 - b.x0) * 0.5, 0.06, 0.05)); hang.box(Vector3((b.x0 + b.x1) * 0.5, y + 0.7, z + e * 7.25), Vector3((b.x1 - b.x0) * 0.5, 0.03, 0.03)); x = b.x0 + 2.0; st.box(Transform3D(Basis.IDENTITY, Vector3((b.x0 + b.x1) * 0.5, y + 0.7, z + e * 7.3)), Vector3((b.x1 - b.x0) * 0.5, 0.8, 0.15))
		while x < b.x1: hang.box(Vector3(x, y + 0.6, z + e * 7.25), Vector3(0.05, 0.6, 0.05)); x += 4.0
		x = b.x0 + 20.0
		while x < b.x1: glow.add(Vector3(x, y + 7.6, z + e * 5.6), Color(1.0, 0.62, 0.3), 0.6, 0.06); hang.beam(Vector3(x, y, z + e * 7.0), Vector3(x, y + 7.8, z + e * 7.0), 0.14, 0.14); hang.beam(Vector3(x, y + 7.8, z + e * 7.0), Vector3(x, y + 7.75, z + e * 5.4), 0.1, 0.1); x += 40.0
	Solid.place(self, s.mesh(Solid.material())); Solid.place(self, hang.mesh(Solid.material()), Transform3D.IDENTITY, 1400.0, q > 1); Solid.ropes(self, rope, 7000.0); st.solid(s); spawn.bridge = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(b.x1 + 30.0, y + 0.6, z + 1.8))

# ---- harbour -----------------------------------------------------------------------------------------------------
func _harbour() -> void:
	var h: Dictionary = World.info.harbour; var y: float = h.level; var s := Solid.new(); var b := Surf.Builder.new(); var x0: float = h.x0; var x1: float = h.x1; var z0: float = h.z0; var z1: float = h.z1; _strip(b, Vector4(-z1, -z0, x0, x1), false, y, 5.0)
	s.look(1, Vector3(1.0, 0.97, 0.9), 0.9, 0.0, 0.3); s.box(Vector3((x0 + x1) * 0.5, y - 8.02, z1 - 1.0), Vector3((x1 - x0) * 0.5, 8.0, 1.0)); s.box(Vector3((x0 + x1) * 0.5, y - 0.35, z1 + 0.02), Vector3((x1 - x0) * 0.5, 0.36, 0.25)); st.box(Transform3D(Basis.IDENTITY, Vector3((x0 + x1) * 0.5, y - 6.0, (z0 + z1) * 0.5)), Vector3((x1 - x0) * 0.5, 6.0, (z1 - z0) * 0.5))
	for x: float in [x0, x1]: s.box(Vector3(x, y - 6.0, (z0 + z1) * 0.5), Vector3(0.6, 6.02, (z1 - z0) * 0.5))
	# ramp from the avenue
	var rx := -2745.0; var ya := City.STREET; s.look(22, P * 1.1, 0.9, 0.0, 0.38)
	for r: Array in [[12490.5, ya, 12512.0, ya], [12512.0, ya, 12562.0, y + 0.03]]:
		var A := Vector3(rx, r[1], r[0]); var B := Vector3(rx, r[3], r[2]); var w := Vector3(5.5, 0, 0); s.look(22, P * 1.1, 0.9, 0.0, 0.38); s.quad(A - w, A + w, B + w, B - w, Vector3.UP); var d := (B - A).normalized(); var ba := Basis(Vector3.RIGHT, -atan2(d.y, d.z)); st.box(Transform3D(ba, (A + B) * 0.5 - ba.y * 0.5), Vector3(5.6, 0.5, A.distance_to(B) * 0.5)); s.look(1, P * 1.2, 0.9, 0.0, 0.3)
		for e: float in [-1.0, 1.0]: var o := Vector3(5.7 * e, 0, 0); s.quad(A + o + Vector3.UP * 0.7, B + o + Vector3.UP * 0.7, B + o - Vector3.UP * 7.0, A + o - Vector3.UP * 7.0, Vector3(e, 0, 0)); s.quad(A + o * 0.965 + Vector3.UP * 0.7, B + o * 0.965 + Vector3.UP * 0.7, B + o * 0.965 - Vector3.UP * 0.1, A + o * 0.965 - Vector3.UP * 0.1, Vector3(-e, 0, 0)); s.quad(A + o + Vector3.UP * 0.7, B + o + Vector3.UP * 0.7, B + o * 0.965 + Vector3.UP * 0.7, A + o * 0.965 + Vector3.UP * 0.7, Vector3.UP); st.box(Transform3D(ba, (A + B) * 0.5 + o * 0.98 + ba.y * 0.35), Vector3(0.12, 0.5, A.distance_to(B) * 0.5))
	# finger piers on piles
	for px: float in [-2900.0, -2640.0]:
		var L := 118.0; _strip(b, Vector4(-z1 - L, -z1, px - 4.5, px + 4.5), true, y + 0.01, 3.0); s.look(1, P * 1.1, 0.9, 0.0, 0.3); s.box(Vector3(px, y - 0.52, z1 + L * 0.5), Vector3(4.6, 0.5, L * 0.5), Basis.IDENTITY, true)
		for i in 12:
			for e: float in [-1.0, 1.0]: s.cyl(Vector3(px + e * 3.6, -13.0, z1 + 6.0 + i * 9.8), Vector3(px + e * 3.6, y - 0.8, z1 + 6.0 + i * 9.8), 0.42, 0.42, 8, false); if i % 2 == 0: _bollard(s, Vector3(px + e * 4.0, y, z1 + 8.0 + i * 9.8)); s.look(-1, P * 0.02, 0.9); s.box(Vector3(px + e * 4.75, y - 1.0, z1 + 12.0 + i * 9.8), Vector3(0.18, 0.9, 0.4)); s.look(1, P * 1.1, 0.9, 0.0, 0.3)
		for i in 3: _post(s, Vector3(px - 3.9, y, z1 + 20.0 + i * 40.0), 7.0)
	for i in 14: _bollard(s, Vector3(x0 + 30.0 + i * 41.0, y, z1 - 0.9))
	for i in 12: _post(s, Vector3(x0 + 25.0 + i * 50.0, y, z0 + 8.0), 9.0)
	# sheds, containers and two gantry cranes
	for i in 2: _hangar(s, Vector3(-2520.0 + i * 70.0, y, 12568.0), 58.0, 24.0, 8.0, [Vector3(1.7, 2.0, 2.3), Vector3(2.4, 2.2, 1.9)][i])
	Solid.place(self, s.mesh(Solid.material()), Transform3D.IDENTITY, 6000.0); st.solid(s); var mt := Surf.mat("tarmac"); Wet.pair(mt, "tarmac_wet", q); Solid.place(self, b.commit(1, mt), Transform3D.IDENTITY, 6000.0, false)
	var c := Solid.new(); c.look(9, P * 4.0, 0.5, 0.0, 0.4); c.box(Vector3(0, 1.3, 0), Vector3(6.05, 1.24, 1.19)); c.look(-1, P * 0.8, 0.5)
	for e: float in [-1.0, 1.0]:
		for g: float in [-1.0, 1.0]: c.box(Vector3(6.04 * e, 1.3, 1.17 * g), Vector3(0.09, 1.3, 0.07)); c.box(Vector3(0, 1.3 + 1.24 * g, 1.17 * e), Vector3(6.1, 0.07, 0.06))
	var at := []; var cl := PackedColorArray(); var pal := [Color(0.50, 0.10, 0.06), Color(0.05, 0.16, 0.36), Color(0.06, 0.26, 0.16), Color(0.55, 0.30, 0.05), Color(0.42, 0.43, 0.43), Color(0.32, 0.08, 0.07), Color(0.10, 0.28, 0.42)]
	for bx in 3:
		for row in 5:
			for i in 2:
				var hgt := (bx * 7 + row * 5 + i * 3) % 4 + (1 if (row + bx) % 2 == 0 else 0)
				for k in hgt: at.append(Transform3D(Basis(Vector3.UP, 0.004 * ((k * 7 + row) % 5 - 2)), Vector3(-2990.0 + 14.0 + bx * 34.0 + i * 12.8, y + k * 2.62, 12563.0 + row * 2.75))); var t: Color = pal[(bx * 5 + row * 3 + i * 2 + k * 4) % 7]; cl.append(Color(sqrt(t.r), sqrt(t.g), sqrt(t.b)))
				if hgt > 0: st.box(Transform3D(Basis.IDENTITY, Vector3(-2976.0 + bx * 34.0 + i * 12.8, y + hgt * 1.31, 12563.0 + row * 2.75)), Vector3(6.1, hgt * 1.31, 1.22))
	Solid.many(self, c.mesh(Solid.material()), at, 2500.0, cl); var g := Solid.new(); _crane(g); var gm := g.mesh(Solid.material())
	for x: float in [-2965.0, -2795.0]: var t := Transform3D(Basis.IDENTITY, Vector3(x, y, z1 - 13.0)); Solid.place(self, gm, t, 7000.0); st.solid(g, t); glow.add(t * Vector3(0, 62, -2), Color(1, 0.03, 0.02), 0.8, 0.16, 3.0, 0.2)
	spawn.pier = Transform3D(Basis(Vector3.UP, PI), Vector3(-2640.0, y + 0.05, z1 + 40.0)); spawn.ship = Transform3D(Basis(Vector3.UP, PI), Vector3(-2640.0 + 18.0, 0, z1 + 62.0)); spawn.quay = Transform3D(Basis(Vector3.UP, PI * 0.9), Vector3(-2700.0, y + 0.05, z1 - 14.0))

func _bollard(s: Solid, p: Vector3) -> void: s.look(-1, Vector3(0.05, 0.05, 0.055), 0.6, 0.3); s.lathe(p, PackedVector2Array([Vector2(0.24, 0), Vector2(0.16, 0.08), Vector2(0.15, 0.38), Vector2(0.27, 0.46), Vector2(0.25, 0.58), Vector2(0.0, 0.62)]), 10)

func _post(s: Solid, p: Vector3, h: float, yaw := 0.0) -> void:
	var d := Vector3(sin(yaw), 0, cos(yaw)); s.look(-1, P * 0.42, 0.45, 0.7); s.cyl(p, p + Vector3.UP * h, 0.10, 0.06, 7, false); s.cyl(p + Vector3.UP * h, p + Vector3.UP * (h + 0.25) + d * 1.5, 0.05, 0.045, 6, false); s.box(p, Vector3(0.18, 0.12, 0.18)); s.box(p + Vector3.UP * (h + 0.24) + d * 1.75, Vector3(0.16, 0.06, 0.34), Basis(Vector3.UP, yaw)); s.look(-1, Vector3(1.0, 0.8, 0.55), 0.3, 0.0, 0.4, 1.0); s.box(p + Vector3.UP * (h + 0.17) + d * 1.75, Vector3(0.13, 0.015, 0.28), Basis(Vector3.UP, yaw)); s.shapes.append([s.xf * Transform3D(Basis.IDENTITY, p + Vector3.UP * h * 0.5), Vector3(0.1, h * 0.5, 0.1)]); glow.add(s.xf * (p + Vector3.UP * (h + 0.1) + d * 1.75), Color(1.0, 0.62, 0.30), 0.55, 0.055)

func _crane(g: Solid) -> void:
	var c := Vector3(0.05, 0.22, 0.50); g.look(-1, c, 0.5, 0.1)
	for x: float in [-9.0, 9.0]:
		for z: float in [-9.0, 9.0]: g.box(Vector3(x, 20.0, z), Vector3(0.75, 20.0, 0.6), Basis.IDENTITY, true); g.look(-1, P * 0.08, 0.7); g.box(Vector3(x, 0.6, z), Vector3(2.2, 0.6, 0.45)); g.look(-1, c, 0.5, 0.1)
		g.beam(Vector3(x, 10.0, -9.0), Vector3(x, 10.0, 9.0), 1.1, 1.2); g.beam(Vector3(x, 10.0, -9.0), Vector3(x, 39.0, 9.0), 0.6, 0.6); g.beam(Vector3(x * 0.33, 41.0, -28.0), Vector3(x * 0.33, 41.0, 52.0), 0.9, 1.6); g.beam(Vector3(x * 0.8, 40.0, 7.0), Vector3(x * 0.3, 62.0, 0.0), 0.8, 0.8); g.beam(Vector3(x * 0.8, 40.0, -8.0), Vector3(x * 0.3, 62.0, 0.0), 0.8, 0.8); g.beam(Vector3(x * 0.3, 62.0, 0.0), Vector3(x * 0.33, 42.0, 46.0), 0.35, 0.35); g.beam(Vector3(x * 0.3, 62.0, 0.0), Vector3(x * 0.33, 42.0, 24.0), 0.35, 0.35); g.beam(Vector3(x * 0.3, 62.0, 0.0), Vector3(x * 0.33, 42.0, -26.0), 0.35, 0.35)
	for z: float in [-9.0, 9.0]: g.beam(Vector3(-9, 39.5, z), Vector3(9, 39.5, z), 1.2, 1.6); g.beam(Vector3(-9, 10, z), Vector3(9, 10, z), 0.9, 1.0) if z < 0 else null
	for i in 9: g.beam(Vector3(-3, 41.0, -26.0 + i * 9.6), Vector3(3, 41.0, -26.0 + i * 9.6), 0.5, 0.7)
	g.beam(Vector3(-3, 62, 0), Vector3(3, 62, 0), 0.8, 0.8); g.look(9, P * 3.0, 0.5); g.box(Vector3(0, 44.0, -19.0), Vector3(3.4, 2.4, 6.0)); g.look(-1, P * 0.75, 0.5); g.box(Vector3(2.2, 38.0, 20.0), Vector3(1.1, 1.3, 1.4)); g.look(-1, Vector3(0.03, 0.05, 0.06), 0.06); g.box(Vector3(2.2, 37.9, 21.2), Vector3(0.95, 0.9, 0.25)); g.look(-1, P * 0.1, 0.6); g.box(Vector3(0, 39.6, 20.0), Vector3(2.6, 0.4, 2.0)); g.look(-1, Vector3(0.7, 0.42, 0.03), 0.6); g.box(Vector3(0, 22.0, 20.0), Vector3(1.0, 0.35, 5.9), Basis(Vector3.UP, PI * 0.5)); g.look(-1, P * 0.05, 0.6)
	for x: float in [-1.8, 1.8]:
		for z: float in [18.8, 21.2]: g.beam(Vector3(x, 22.2, z), Vector3(x * 0.9, 39.4, z), 0.06, 0.06)

func _lighthouse(p: Vector3) -> void:
	p.y = World.height(p.x, p.z) - 1.0; var s := Solid.new(); s.look(2, P * 1.4, 0.9, 0.0, 0.4); s.lathe(Vector3.ZERO, PackedVector2Array([Vector2(6.5, -4.0), Vector2(6.2, 2.0), Vector2(5.6, 2.2), Vector2(0.0, 2.2)]), 20); var w := Vector3(0.72, 0.71, 0.67); var r := Vector3(0.50, 0.03, 0.025)
	for i in 6: s.look(-1, w if i % 2 == 0 else r, 0.7); s.lathe(Vector3.ZERO, PackedVector2Array([Vector2(3.1 - i * 0.2, 2.2 + i * 3.4), Vector2(2.9 - i * 0.2, 2.2 + (i + 1) * 3.4)]), 24)
	s.look(-1, P * 0.12, 0.5, 0.5); s.lathe(Vector3.ZERO, PackedVector2Array([Vector2(1.9, 22.0), Vector2(2.9, 22.7), Vector2(2.9, 22.95), Vector2(1.5, 22.95)]), 20)
	for i in 20: var t := TAU * i / 20; s.beam(Vector3(sin(t) * 2.8, 22.9, cos(t) * 2.8), Vector3(sin(t) * 2.8, 24.0, cos(t) * 2.8), 0.05, 0.05)
	s.lathe(Vector3.ZERO, PackedVector2Array([Vector2(2.78, 24.0), Vector2(2.86, 24.03), Vector2(2.78, 24.06)]), 20)
	for i in 8: var t := TAU * i / 8; s.beam(Vector3(sin(t) * 1.45, 22.9, cos(t) * 1.45), Vector3(sin(t) * 1.45, 25.6, cos(t) * 1.45), 0.07, 0.07)
	s.lathe(Vector3.ZERO, PackedVector2Array([Vector2(1.55, 25.6), Vector2(1.7, 25.7), Vector2(0.4, 26.9), Vector2(0.1, 27.8), Vector2(0.0, 28.0)]), 16); s.look(-1, Vector3(1.0, 0.95, 0.8), 0.2, 0.0, 0.4, 1.0); s.lathe(Vector3.ZERO, PackedVector2Array([Vector2(0.35, 23.4), Vector2(0.62, 24.3), Vector2(0.35, 25.2)]), 12); s.look(-1, Vector3(0.05, 0.10, 0.14), 0.4); s.box(Vector3(0, 3.4, 3.0), Vector3(0.55, 1.15, 0.15))
	for i in 3: s.box(Vector3(0, 8.0 + i * 5.0, 2.72 - i * 0.29), Vector3(0.3, 0.5, 0.1))
	Solid.place(self, s.mesh(Solid.material()), Transform3D(Basis.IDENTITY, p), 9000.0); st.box(Transform3D(Basis.IDENTITY, p + Vector3(0, 12, 0)), Vector3(2.4, 12, 2.4)); st.box(Transform3D(Basis.IDENTITY, p + Vector3(0, -1.0, 0)), Vector3(4.6, 3.2, 4.6)); glow.add(p + Vector3(0, 24.3, 0), Color(1.0, 0.93, 0.75), 3.2, 0.7, 5.0, 0.1); spawn.lighthouse = Transform3D(Basis.IDENTITY, p + Vector3(0, 2.4, 5.0))

# ---- towns -------------------------------------------------------------------------------------------------------
func _towns() -> void:
	var t := World.bytes("res://data/city/towns.bin").to_float32_array(); var fm := Surf.mat("facade"); fm.set_shader_parameter("detail_end", [60.0, 90.0, 140.0, 220.0][q]); var by := {}
	for i in range(0, t.size(), 12):
		var k := Vector2i(int(t[i + 11]), int(t[i + 10]) % 16); if not by.has(k): by[k] = []
		by[k].append(i)
	for k: Vector2i in by:
		var L: Array = by[k]; var info: Dictionary = World.info.towns[k.x]; var c := Vector3(info.x, info.level, info.z); var pair := []
		for lv in 2:
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = City.shell(k.y, lv == 0, fm); mm.instance_count = L.size(); var n := MultiMeshInstance3D.new(); n.multimesh = mm; n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; n.custom_aabb = AABB(c - Vector3(340, 10, 340), Vector3(680, 50, 680))
			for j in L.size(): var i: int = L[j]; var B := Basis(Vector3.UP, t[i + 7]); var at := Vector3(t[i], t[i + 5] - 0.1, t[i + 1]); mm.set_instance_transform(j, Transform3D(B * Basis.from_scale(Vector3(t[i + 2], t[i + 4], t[i + 3])), at)); mm.set_instance_custom_data(j, Color(t[i + 6], t[i + 8], t[i + 9], 3)); if lv == 0: st.box(Transform3D(B, at + Vector3.UP * t[i + 4] * 0.5), Vector3(t[i + 2], t[i + 4], t[i + 3]) * 0.5)
			n.visible = lv == 1; n.visibility_range_end = 5200.0; add_child(n); pair.append(n)
		_t.append({c = c, near = pair[0], far = pair[1], on = -1})
	var s := Solid.new()
	for info: Dictionary in World.info.towns:
		spawn[info.name] = Transform3D(Basis.IDENTITY, Vector3(info.x, info.level + 0.1, info.z)); if info.has("church"): _church(s, Transform3D(Basis(Vector3.UP, info.church[2]), Vector3(info.church[0], info.level - 0.1, info.church[1])), false)
		for r: Dictionary in World.info.roads:                                 # lamps along the main street
			var acc := 20.0; var pp: Array = r.pts
			for i in range(1, pp.size()):
				if absf(pp[i][0] - info.x) > info.hw * 8 or absf(pp[i][2] - info.z) > info.hl * 8: continue
				var A := Vector3(pp[i - 1][0], pp[i - 1][1], pp[i - 1][2]); var B := Vector3(pp[i][0], pp[i][1], pp[i][2]); acc += A.distance_to(B)
				if acc > 38.0: acc = 0.0; var d := (B - A).normalized(); var n := Vector3(-d.z, 0, d.x); var at := B + n * 5.2; if _clear_of(r, at): _post(s, at, 6.0, atan2(-n.x, -n.z))
	Solid.place(self, s.mesh(Solid.material())); st.solid(s)

## is a place beside road r clear of all other roads
func _clear_of(r: Dictionary, p: Vector3) -> bool:
	for o: Dictionary in World.info.roads:
		if is_same(o, r): continue
		var L: Array = o.pts
		for i in L.size(): if absf(L[i][0] - p.x) < 40.0 and absf(L[i][2] - p.z) < 40.0 and i > 0 and Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), Vector2(L[i - 1][0], L[i - 1][2]), Vector2(L[i][0], L[i][2])).distance_to(Vector2(p.x, p.z)) < 5.6: return false
	return true

func _church(s: Solid, at: Transform3D, snow: bool) -> void:
	var keep := s.xf; s.xf = at; var wall := Vector3(3.2, 3.15, 3.0); var roof := Vector3(0.62, 0.68, 0.75) if not snow else Vector3(0.9, 0.93, 1.0); var glass := Vector3(0.03, 0.04, 0.06)
	s.look(1, P * 1.1, 0.9, 0.0, 0.3); s.box(Vector3(0, 0.25, -4.0), Vector3(4.7, 0.5, 9.2)); s.look(0, wall, 0.85, 0.0, 0.4); s.box(Vector3(0, 3.4, -4.0), Vector3(4.4, 3.4, 9.0), Basis.IDENTITY, true)
	for z: float in [-13.0, 5.0]: s.tri(Vector3(-4.4, 6.8, z), Vector3(4.4, 6.8, z), Vector3(0, 12.0, z), Vector3(0, 0, signf(z)))
	s.look(8, roof * 1.5, 0.75, 0.0, 0.45)
	for e: float in [-1.0, 1.0]: s.quad(Vector3(e * 5.0, 6.2, -13.5), Vector3(e * 5.0, 6.2, 5.5), Vector3(0, 12.15, 5.5), Vector3(0, 12.15, -13.5), Vector3(e * 0.76, 0.64, 0)); s.quad(Vector3(e * 5.0, 6.05, -13.5), Vector3(e * 5.0, 6.05, 5.5), Vector3(0, 12.0, 5.5), Vector3(0, 12.0, -13.5), Vector3(-e * 0.76, -0.64, 0))
	s.look(0, wall, 0.85, 0.0, 0.4); s.box(Vector3(0, 8.0, 7.2), Vector3(2.4, 8.0, 2.4), Basis.IDENTITY, true); s.look(0, P * 2.4, 0.85, 0.0, 0.4); for y: float in [6.0, 11.4, 16.0]: s.box(Vector3(0, y, 7.2), Vector3(2.55, 0.16, 2.55))
	s.look(8, roof * 1.4, 0.7, 0.0, 0.45); var a := Vector3(0, 26.5, 7.2)
	for i in 4: var t := PI * 0.5 * i; var u := Vector3(cos(t), 0, sin(t)); var w := Vector3(-sin(t), 0, cos(t)); var c := Vector3(0, 16.1, 7.2); s.tri(c + (u + w) * 2.75, c + (u - w) * 2.75, a, u * 0.97 + Vector3.UP * 0.25)
	s.look(-1, Vector3(0.8, 0.6, 0.15), 0.3, 0.9); s.cyl(a - Vector3.UP * 0.3, a + Vector3.UP * 1.6, 0.05, 0.04, 6); s.box(a + Vector3.UP * 1.1, Vector3(0.45, 0.05, 0.05)); s.look(-1, glass, 0.1)
	for e: float in [-1.0, 1.0]:
		for i in 5: var z := -11.4 + i * 3.3; s.look(-1, P * 0.62, 0.7); s.box(Vector3(e * 4.42, 3.7, z), Vector3(0.05, 1.35, 0.62)); s.look(-1, glass, 0.08, 0.0, 0.4, 0.25); s.box(Vector3(e * 4.46, 3.7, z), Vector3(0.05, 1.2, 0.46))
	for i in 4: var t := PI * 0.5 * i; var bb := Basis(Vector3.UP, t); s.look(-1, P * 0.08, 0.8); s.box(Vector3(0, 13.6, 7.2) + bb * Vector3(0, 0, 2.41), Vector3(0.75, 1.35, 0.04), bb); s.look(-1, P * 0.75, 0.6); s.cyl(Vector3(0, 9.6, 7.2) + bb * Vector3(0, 0, 2.40), Vector3(0, 9.6, 7.2) + bb * Vector3(0, 0, 2.48), 0.95, 0.95, 20); s.look(-1, P * 0.03, 0.6); s.box(Vector3(0, 9.9, 7.2) + bb * Vector3(0, 0, 2.5), Vector3(0.05, 0.36, 0.02), bb); s.box(Vector3(0, 9.6, 7.2) + bb * Vector3(0.22, 0, 2.5), Vector3(0.28, 0.05, 0.02), bb)
	s.look(10, Vector3(0.9, 0.6, 0.45), 0.7, 0.0, 0.5); s.box(Vector3(0, 1.7, 9.62), Vector3(1.0, 1.6, 0.06)); s.look(2, P * 1.5, 0.8); s.box(Vector3(0, 0.15, 10.4), Vector3(1.9, 0.18, 0.8)); s.xf = keep

func update(cam: Vector3, _wait := false) -> void:
	for d: Dictionary in _t:
		var on := 1 if cam.distance_to(d.c) < [330.0, 420.0, 560.0, 800.0][q] else 0
		if on != d.on: d.on = on; d.near.visible = on == 1; d.far.visible = on == 0
