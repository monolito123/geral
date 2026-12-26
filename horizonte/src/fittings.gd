class_name Fittings
extends RefCounted
## What hangs on the house fronts of the city: awnings, projecting signs, balconies, fire escapes, air conditioners, down pipes, and tables in front of cafés. Bays, shops and windows follow from
## the same whole-number hash as in shaders/facade.gdshader, so everything sits where the shader draws the windows. Worked out house by house when the viewer comes near.
const M := 0xffffffff
const TS := 120.0
const WOOD := [Color(0.018, 0.050, 0.034), Color(0.016, 0.028, 0.070), Color(0.022, 0.022, 0.024), Color(0.110, 0.014, 0.018), Color(0.42, 0.395, 0.335), Color(0.17, 0.095, 0.045), Color(0.060, 0.066, 0.072), Color(0.070, 0.118, 0.128), Color(0.50, 0.49, 0.465), Color(0.050, 0.085, 0.060), Color(0.028, 0.028, 0.030), Color(0.19, 0.078, 0.034)]
const CLOTH := [Color(0.030, 0.105, 0.060), Color(0.030, 0.052, 0.150), Color(0.050, 0.050, 0.055), Color(0.230, 0.026, 0.032), Color(0.56, 0.50, 0.39), Color(0.37, 0.180, 0.065), Color(0.150, 0.155, 0.165), Color(0.085, 0.210, 0.225), Color(0.32, 0.036, 0.034), Color(0.120, 0.205, 0.130), Color(0.036, 0.036, 0.040), Color(0.38, 0.125, 0.052)]
var city: City; var props: Props; var reach := 230.0
var _grid := {}; var _cells := {}; var _todo := PackedInt32Array(); var _at := Vector3(1e9, 0, 0); var _solid := []; var _town: PackedFloat32Array

static func pcg(v: int) -> int: var s := (v * 747796405 + 2891336453) & M; var w := (((s >> ((s >> 28) + 4)) ^ s) * 277803737) & M; return ((w >> 22) ^ w) & M
static func rnd(h: int, k: int) -> float: return float(pcg((h + k * 2654435769) & M) >> 8) / 16777216.0

func _init(c: City, p: Props, r: float) -> void:
	city = c; props = p; reach = r; var b := c.blds
	for i in range(0, b.size(), 11):
		if b[i + 6] > 3.5 or b[i + 5] > 0.5: continue
		var k := Vector2i(floori(b[i] / TS), floori(b[i + 1] / TS))
		if not _grid.has(k): _grid[k] = PackedInt32Array()
		_grid[k].append(i)
	_town = World.bytes("res://data/city/towns.bin").to_float32_array()                              # houses of the towns: numbers below zero
	for i in range(0, _town.size(), 12):
		if _town[i + 6] > 3.5: continue
		var k := Vector2i(floori(_town[i] / TS), floori(_town[i + 1] / TS))
		if not _grid.has(k): _grid[k] = PackedInt32Array()
		_grid[k].append(-i - 1)
	for i in c.n_cells:
		var k := i * 12
		for x in range(floori(c.cells[k] / TS), floori(c.cells[k + 1] / TS) + 1):
			for z in range(floori(c.cells[k + 2] / TS), floori(c.cells[k + 3] / TS) + 1):
				var t := Vector2i(x, z)
				if not _cells.has(t): _cells[t] = PackedInt32Array()
				_cells[t].append(k)
func free_all() -> void:
	for s: Statics in _solid: s.free_all()
	_solid.clear()

func update(cam: Vector3) -> void:
	if cam.distance_squared_to(_at) > 400.0:
		var jump := cam.distance_squared_to(_at) > 1e4; _at = cam; var r := reach + 30.0; var found := []
		for x in range(floori((cam.x - r) / TS), floori((cam.x + r) / TS) + 1):
			for z in range(floori((cam.z - r) / TS), floori((cam.z + r) / TS) + 1):
				var k := Vector2i(x, z)
				if not _grid.has(k): continue
				var dx := maxf(maxf(x * TS - cam.x, cam.x - (x + 1) * TS), 0.0); var dz := maxf(maxf(z * TS - cam.z, cam.z - (z + 1) * TS), 0.0); var d := dx * dx + dz * dz
				if d < r * r: found.append([d, k])
		found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])                   # the nearest are taken first, from the end
		for f: Array in found: _todo.append_array(_grid[f[1]]); _grid.erase(f[1])
		if jump:
			for i in _todo: _house(i)
			_todo.clear()
	if _todo.is_empty(): return
	var t0 := Time.get_ticks_usec()
	while not _todo.is_empty() and Time.get_ticks_usec() - t0 < 700: _house(_todo[-1]); _todo.resize(_todo.size() - 1)
	if _todo.is_empty(): props.refresh()

func _small(i: int) -> void:
	var b := _town; var a := b[i + 7]; var sd := int(b[i + 9]); var y0 := b[i + 5] - 0.1; var m := Vector2(b[i], b[i + 1]); var X := Vector2(cos(a), -sin(a)); var Z := Vector2(sin(a), cos(a)); _shops(m + Z * b[i + 3] * 0.5 - X * b[i + 2] * 0.5, X, Z, b[i + 2], a, 2, sd, y0, 4.0, 0.0)
	for side in 2:
		if rnd(sd, 40 + side) < 0.55: var n := X if side == 0 else -X; var q := m + n * b[i + 2] * 0.5 + Z * (rnd(sd, 42 + side) - 0.5) * (b[i + 3] - 2.0); props.put3("acrust" if rnd(sd, 44) < 0.5 else "aircon", q.x, y0 + 3.05, q.y, atan2(n.x, n.y), 1.0, 1.0, 1.0, Color(0, 0, 0, 0))
func _house(i: int) -> void:
	if i < 0: _small(-i - 1); return
	var b := city.blds; var x := b[i]; var z := b[i + 1]; var w := b[i + 2]; var d := b[i + 3]; var h := b[i + 4]; var style := int(b[i + 6]); var rot := int(b[i + 7]) & 3; var sd := int(b[i + 9]); var sides := int(b[i + 10]) / 16; var y0 := City.STREET + City.WALK - 0.05
	var r1 := rnd(sd, 1); var r2 := rnd(sd, 2); var r3 := rnd(sd, 3); var r7 := rnd(sd, 7); var r8 := rnd(sd, 8); var bay := 3.0; var st := 3.15; var ww := 1.2; var sill := 0.85; var code := 0
	match style:
		0: bay = 2.9 + r1 * 0.9; ww = 1.15 + r2 * 0.5; code = 1 + int(r8 * 2.0) if r7 < 0.13 else 0
		1: bay = 2.8 + r1 * 0.8; st = 3.5; ww = 1.15 + r2 * 0.2; sill = 0.65; code = 1 + int(r8 * 2.0) if r7 < 0.34 else 0
		2: bay = 3.0 + r1 * 1.2; st = 3.1; ww = 1.25 + r2 * 0.6; sill = 0.9; code = 1 + int(r8 * 3.0) if r7 < 0.62 else 0
		3: bay = 3.2 + r1 * 2.4; st = 3.3; ww = bay - 0.35 if r2 < 0.5 else bay * 0.62; code = 1 + int(r8 * 3.0) if r7 < 0.34 else 0
	var nf := floori((h - 4.7) / st); if nf < 2: code = 0
	var ca: float = [1.0, 0.0, -1.0, 0.0][rot]; var sa: float = [0.0, 1.0, 0.0, -1.0][rot]; var cell := -1
	for k in _cells.get(Vector2i(floori(x / TS), floori(z / TS)), PackedInt32Array()): if x >= city.cells[k] and x <= city.cells[k + 1] and z >= city.cells[k + 2] and z <= city.cells[k + 3]: cell = k; break
	var out := "balcony"; var paint := Color(0.50, 0.49, 0.46); if style == 3 or (style == 2 and rnd(sd, 12) < 0.5): out = "glass" if rnd(sd, 13) < 0.45 else "loggia"
	if style == 3: paint = [Color(0.46, 0.45, 0.42), Color(0.30, 0.30, 0.29), Color(0.62, 0.61, 0.58)][int(rnd(sd, 14) * 3.0)]
	var cool: float = [0.16, 0.06, 0.13, 0.11][style] * (0.0 if rnd(sd, 10) < 0.4 else 1.8); var stairs := style == 0 and code == 0 and r7 > 0.5 and h < 45.0 and nf > 1
	for side in 4:
		if side < 2 and not (sides >> (1 if side == 0 else 0)) & 1: continue
		var n: Vector2 = [Vector2(ca, -sa), Vector2(-ca, sa), Vector2(sa, ca), Vector2(-sa, -ca)][side]; var t := Vector2(n.y, -n.x); var W := d if side < 2 else w; var o := Vector2(x, z) + n * (w if side < 2 else d) * 0.5 - t * W * 0.5; var yaw := atan2(n.x, n.y); var gap := 1e9; var hw := 0.0
		if cell >= 0:
			var c := city.cells; var f := o + t * W * 0.5
			if n.x > 0.5: hw = c[cell + 5]; gap = c[cell + 1] - hw - f.x
			elif n.x < -0.5: hw = c[cell + 4]; gap = f.x - c[cell] - hw
			elif n.y > 0.5: hw = c[cell + 7]; gap = c[cell + 3] - hw - f.y
			else: hw = c[cell + 6]; gap = f.y - c[cell + 2] - hw
		var street := gap < 9.0; var nc := maxi(floori(W / bay + 0.5), 1); var cw := W / nc; var at := -9
		if stairs and street and nc > 1 and h > 9.0:
			stairs = false; at = maxi(nc / 2, 1); var p := o + t * cw * at
			for f in nf: props.put3("escape", p.x, y0 + 4.90 + f * st, p.y, yaw, 1.0, 1.0, 1.0, Color(0, 0, 0, 0))
		if street and rnd(sd + side, 9) < 0.7 and h > 9.0: var p := o + t * 0.18; props.put3("pipe", p.x, y0 + 4.28, p.y, yaw, 1.0, h - 4.6, 1.0, Color(0, 0, 0, 0))
		if street: _shops(o, t, n, W, yaw, side, sd, y0, gap, hw)
		for c in nc:
			var p := o + t * (c + 0.5) * cw; var half := (minf(ww, cw - 0.10)) * 0.5
			if code > 0 and (code > 2 or (c + code) % 2 == 0):
				var sx := (minf(maxf(half, 0.62) * 2.0 + 0.55, cw - 0.16)) / 2.1
				if style == 3 and code > 2: sx = (cw - 0.10) / 2.1
				for f in nf: props.put3(out, p.x, y0 + 4.2 + f * st, p.y, yaw, sx, 1.0, 1.0, paint)
				for f in nf:
					var key := (c + side * 64 + f * 256 + sd * 65536) & M; var u := rnd(key, 7)
					if u < 0.22: var q := p + t * (sx - 0.42) * (1.0 if u < 0.11 else -1.0) + n * 0.55; props.put3("planter", q.x, y0 + 4.2 + f * st, q.y, u * 40.0, 0.55, 0.62, 0.55, Color(0, 0, 0, 0))
				continue
			if cool <= 0.0 or c == at or c == at - 1: continue
			for f in mini(nf, 12):
				var key := (c + side * 64 + f * 256 + sd * 65536) & M
				if rnd(key, 6) < cool: var q := p + t * (half - 0.40) * (rnd(key, 7) * 2.0 - 1.0); props.put3("acrust" if rnd(key, 8) < 0.3 else "aircon", q.x, y0 + 4.2 + f * st + sill - 0.76, q.y, yaw, 1.0, 1.0, 1.0, Color(0, 0, 0, 0))

func _shops(o: Vector2, t: Vector2, n: Vector2, W: float, yaw: float, side: int, sd: int, y0: float, gap: float, hw: float) -> void:
	var ns := maxi(floori(W / 5.4 + 0.5), 1); var sw := W / ns
	for c in ns:
		var hs := (c + side * 64 + sd * 256) & M; var hk := rnd(hs, 1); var kind := -1 if hk < 0.09 else floori((hk - 0.09) / 0.91 * 11.0); if kind == 9 and rnd(hs, 2) > 0.35: kind = 10
		var p := o + t * (c + 0.5) * sw; var look := int(rnd(hs, 3) * 12.0)
		if kind != 9 and rnd(hs, 11) < (0.85 if kind == 0 else (0.15 if kind < 0 else 0.42)): var C: Color = CLOTH[look]; C.a = 1.0 if rnd(hs, 13) < 0.42 else 0.0; props.put3("awning", p.x, y0, p.y, yaw, (sw - 0.46) / 4.86, 1.0, 1.0 if gap > 2.9 else 0.8, C)
		if kind >= 0 and rnd(hs, 12) < 0.40: var q := o + t * (c * sw + 0.16); var C: Color = WOOD[look]; C.a = kind; props.put3("emblem", q.x, y0, q.y, yaw, 1.0, 1.0, 1.0, C)
		if kind == 0 and hw > 8.0 and gap > 4.6:                                                  # tables beside the door
			var hd := rnd(hs, 5); var hx := sw * 0.5 - 0.28; var door := 0.0 if sw > 4.6 and hd > 0.66 else (-1.0 if hd < 0.33 else 1.0) * (hx - 0.60); var s := Statics.new()
			for u: float in [-sw * 0.31, 0.0, sw * 0.31]:
				if absf(u - door) < 1.45: continue
				var q := p + t * u + n * 0.80; var a := yaw + PI / 2 + (rnd(hs, 20 + int(u)) - 0.5) * 0.3; props.put3("terrace", q.x, y0 + 0.05, q.y, a, 1.0, 1.0, 1.0, Color(0, 0, 0, 0)); s.box(Transform3D(Basis(Vector3.UP, a), Vector3(q.x, y0 + 0.47, q.y)), Vector3(0.5, 0.42, 0.95))
			var m := p + t * (door + (1.0 if door < 0.0 else -1.0) * 0.95) + n * 0.75; props.put3("menu", m.x, y0 + 0.05, m.y, yaw + (hd - 0.5) * 0.7, 1.0, 1.0, 1.0, Color(0, 0, 0, 0)); s.enter(props); _solid.append(s)
