class_name Pad
extends Control
## Touch controls and instruments, drawn by hand so that any number of fingers can be used at once.
var ui: UI; var btn := {}; var fingers := {}; var W := 1920.0; var H := 1080.0; var stick_at := Vector2.ZERO; var stick_on := false; var lever_r := Rect2(); var mini := ColorRect.new(); var over := Control.new(); var glass := Control.new(); var mm: ShaderMaterial; var R := 118.0; var _pinch := 0.0; var _lay := ""; var _t := 0.0; var _tip := {}
const SR := 150.0

func _ready() -> void:
	mm = ShaderMaterial.new(); mm.shader = load("res://shaders/map.gdshader"); mm.set_shader_parameter("plan", Tex.load2d("res://data/world/plan.ktx2", 0)); mm.set_shader_parameter("round_", 1.0); mm.set_shader_parameter("edge", 0.018); mini.material = mm; mini.mouse_filter = MOUSE_FILTER_IGNORE; add_child(mini); over.mouse_filter = MOUSE_FILTER_IGNORE; over.draw.connect(_draw_mini); add_child(over)
	glass.clip_contents = true; glass.mouse_filter = MOUSE_FILTER_IGNORE; glass.draw.connect(_draw_glass); add_child(glass); layout()
func reset() -> void: fingers.clear(); stick_on = false; _lay = ""
func kind() -> String: return ui.game.veh.title if ui.game and ui.game.veh else "walk"

## where everything is; depends on what is being driven
func layout() -> void:
	if ui == null: return
	W = size.x; H = size.y; btn.clear(); var m := ui.margin; var r := W - m.z; var b := H - m.w; var g := ui.game; var photo := ui.mode == "photo"; mini.visible = not photo and not ui.bare; over.visible = mini.visible; stick_at = Vector2(m.x + 232.0, b - 222.0)
	mini.position = Vector2(m.x, m.y); mini.size = Vector2(R, R) * 2.0; over.position = mini.position + Vector2(R, R)
	if photo or g == null: return
	btn.pause = [Vector2(r - 44, m.y + 44), 40.0, "pause"]; btn.view = [Vector2(r - 144, m.y + 44), 40.0, "cameraswitch"]; btn.photo = [Vector2(r - 244, m.y + 44), 40.0, "photo_camera"]; var k := kind()
	match k:
		"walk":
			btn.jump = [Vector2(r - 104, b - 112), 76.0, "arrow_upward"]; btn.run = [Vector2(r - 282, b - 96), 62.0, "directions_run"]
			if g.near_v != null: btn.use = [Vector2(r - 104, b - 310), 70.0, UI.VI[g.near_v.title]]
		"car":
			btn.gas = [Rect2(r - 180, b - 330, 160, 300), 0.0, "keyboard_arrow_up"]; btn.brake = [Rect2(r - 372, b - 236, 166, 206), 0.0, "keyboard_arrow_down"]; btn.hand = [Vector2(r - 458, b - 92), 56.0, "local_parking"]; btn.horn = [Vector2(r - 240, b - 306), 44.0, "campaign"]
			if g.can_leave(): btn.use = [Vector2(r - 340, b - 306), 44.0, "logout"]
		"ship":
			lever_r = Rect2(r - 134, b - 560, 104, 520); btn.horn = [Vector2(r - 226, b - 96), 54.0, "campaign"]
			if g.can_leave(): btn.use = [Vector2(r - 226, b - 226), 54.0, "logout"]
		_:
			var a := g.veh as Aircraft; lever_r = Rect2(r - 134, b - 560, 104, 520); btn.brake = [Vector2(r - 230, b - 96), 60.0, "album" if a.on_ground else "air"]; btn.flap = [Vector2(r - 372, b - 88), 50.0, "unfold_more"]
			if a.jet and not a.on_ground: btn.gear = [Vector2(r - 230, b - 236), 50.0, "flight_land" if a.gear_want < 0.5 else "flight_takeoff"]
			if g.can_leave(): btn.use = [Vector2(r - 230, b - 236), 50.0, "logout"]

func _over(k: String, p: Vector2, grow := 1.18) -> bool:
	var b: Array = btn[k]; return (b[0] as Rect2).grow(14.0).has_point(p) if b[0] is Rect2 else p.distance_to(b[0]) < b[1] * grow
func _input(e: InputEvent) -> void:
	if not visible or ui.game == null or ui.game.busy: return
	if e is InputEventScreenTouch:
		if e.pressed: _down(e.index, e.position)
		else: _up(e.index)
	elif e is InputEventScreenDrag: _drag(e.index, e.position, e.relative)
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]: ui.game.zoom = clampf(ui.game.zoom * (0.92 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.09), 0.45, 2.4)
func _down(i: int, p: Vector2) -> void:
	if ui.bare: ui.bare = false; (ui.screens.photo as Control).get_node("Bar").visible = true; return
	for k: String in btn:
		if _over(k, p):
			fingers[i] = {kind = "btn", id = k}
			if k in ["gas", "brake", "hand"]: ui.held[k] = true
			elif k == "run":
				if ui.held.has("run"): ui.held.erase("run")
				else: ui.held.run = true
			else:
				if k in ["pause", "view", "photo", "use"]: ui.click()
				ui.game.press(k)
			return
	if mini.visible and p.distance_to(mini.position + Vector2(R, R)) < R: ui.click(); ui.game.press("map"); return
	if kind() not in ["walk", "car"] and ui.mode == "play" and lever_r.grow(24.0).has_point(p): fingers[i] = {kind = "lever", y = p.y, v = ui.lever}; return
	if p.x < W * 0.42 and p.y > H * 0.30 and not stick_on:
		if ui.mode == "photo" and p.y > H - 130.0 and p.x > 500.0: return
		stick_on = true; stick_at = Vector2(clampf(p.x, ui.margin.x + 130.0, W * 0.42), clampf(p.y, H * 0.42, H - 130.0)); fingers[i] = {kind = "stick"}; ui.stick = ((p - stick_at) / SR).limit_length(1.0) * Vector2(1, -1); return
	if ui.mode == "photo" and p.y > H - 150.0: return
	fingers[i] = {kind = "look", p = p}
func _drag(i: int, p: Vector2, rel: Vector2) -> void:
	if not fingers.has(i): return
	var f: Dictionary = fingers[i]
	match f.kind:
		"stick":
			var d := p - stick_at
			if d.length() > SR * 1.35: stick_at += d - d.limit_length(SR * 1.35); d = p - stick_at
			var v := (d / SR).limit_length(1.0); ui.stick = v * Vector2(1, -1) if v.length() > 0.08 else Vector2.ZERO
		"lever": var lo := -1.0 if kind() == "ship" else 0.0; var v: float = clampf(f.v + (f.y - p.y) / lever_r.size.y * (1.0 - lo), lo, 1.0); ui.lever = 0.0 if lo < 0.0 and absf(v) < 0.07 else v
		"look":
			f.p = p; var o := []
			for q: Dictionary in fingers.values():
				if q.kind == "look": o.append(q.p)
			if o.size() == 2:
				var d: float = o[0].distance_to(o[1])
				if _pinch > 0.0: ui.game.zoom = clampf(ui.game.zoom * _pinch / maxf(d, 1.0), 0.45, 2.4)
				_pinch = d
			else: _pinch = 0.0; ui._look += rel * Vector2(1, 1)
		"btn":
			if f.id in ["gas", "brake"]:             # a thumb may slide from one pedal to the other
				for k: String in ["gas", "brake"]:
					if k != f.id and btn.has(k) and _over(k, p): ui.held.erase(f.id); f.id = k; ui.held[k] = true
func _up(i: int) -> void:
	if not fingers.has(i): return
	var f: Dictionary = fingers[i]; fingers.erase(i); _pinch = 0.0
	if f.kind == "stick": stick_on = false; ui.stick = Vector2.ZERO; stick_at = Vector2(ui.margin.x + 232.0, H - ui.margin.w - 222.0)
	elif f.kind == "btn" and f.id in ["gas", "brake", "hand"]: ui.held.erase(f.id)

# ---- drawing ------------------------------------------------------------------------------------------------------------
func _glyph(c: CanvasItem, n: String, p: Vector2, s: float, col: Color) -> void: c.draw_string(ui.f_icon, p + Vector2(-s * 0.5, s * 0.5), UI.icon(n), HORIZONTAL_ALIGNMENT_LEFT, -1, int(s), col)
func _txt(c: CanvasItem, t: String, p: Vector2, s: int, col: Color, al := 0, f: Font = null) -> void:
	var q := f if f else ui.f_text; var w := q.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x; var x := p.x - w * 0.5 * al; c.draw_string_outline(q, Vector2(x, p.y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, s, 6, Color(0, 0, 0, 0.28 * col.a)); c.draw_string(q, Vector2(x, p.y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, s, col)
func _process(dt: float) -> void:
	_t += dt; var g := ui.game
	if not visible or g == null or g.w == null: return
	var a := ""
	if g.veh is Aircraft: a = "%s%s" % [(g.veh as Aircraft).on_ground, (g.veh as Aircraft).gear_want]
	var k := "%s|%s|%s|%s|%s" % [kind(), g.near_v, g.veh != null and g.can_leave(), a, ui.mode]
	if k != _lay: _lay = k; layout()
	if mini.visible: var h := g.here(); var sp: float = clampf(700.0 + (g.veh.linear_velocity.length() * 38.0 if g.veh else 0.0), 700.0, 7000.0); var old: Vector2 = mm.get_shader_parameter("span") if mm.get_shader_parameter("span") != null else Vector2(700, 700); sp = lerpf(old.x, sp, 1.0 - exp(-dt * 1.2)) if old.x < 9000.0 else sp; mm.set_shader_parameter("centre", Vector2(h.x, h.z)); mm.set_shader_parameter("span", Vector2(sp, sp)); mm.set_shader_parameter("turn", g.facing()); over.queue_redraw()
	glass.visible = g.veh is Aircraft and (g.veh as Aircraft).jet and g.inside and ui.mode == "play"
	if glass.visible: _glass_rect(); glass.queue_redraw()

func _draw() -> void:
	if ui.bare or ui.game == null or ui.game._boom != Vector3.INF: return
	var g := ui.game; var wh := UI.INK; var on := stick_on; var c := stick_at; draw_circle(c, SR, Color(0.02, 0.03, 0.05, 0.26 if on else 0.16)); draw_arc(c, SR, 0, TAU, 72, Color(wh, 0.42 if on else 0.24), 2.5, true); var kn := c + ui.stick * Vector2(1, -1) * SR * 0.72; draw_circle(kn, 58.0, Color(wh, 0.34 if on else 0.18)); draw_arc(kn, 58.0, 0, TAU, 48, Color(wh, 0.6 if on else 0.35), 2.0, true)
	if ui.mode == "photo": return
	for k: String in btn:
		var b: Array = btn[k]; var h: bool = ui.held.has(k); var small: bool = k in ["pause", "view", "photo"]; var fill := Color(UI.ACC, 0.55) if h else Color(0.02, 0.03, 0.05, 0.34)
		if k == "use" and g.veh == null: fill = Color(UI.ACC, 0.62 + 0.14 * sin(_t * 4.0))
		if b[0] is Rect2:
			var r: Rect2 = b[0]; draw_style_box(UI.box(fill, 26, 0, Color(wh, 0.34)), r); _glyph(self, b[2], r.get_center(), 84.0, Color(wh, 0.95)); continue
		draw_circle(b[0], b[1], fill); draw_arc(b[0], b[1], 0, TAU, 56, Color(wh, 0.34), 2.0, true); _glyph(self, b[2], b[0], b[1] * (1.05 if small else 1.0), Color(wh, 0.95))
		if k == "use" and g.veh == null and g.near_v: _txt(self, Lang.t("enter_" + g.near_v.title), b[0] + Vector2(-88.0, 11.0), 32, wh, 2, ui.f_bold)
		if k == "flap" and g.veh is Aircraft: _txt(self, ["0", "1", "2"][int((g.veh as Aircraft).flap_want * 2.0 + 0.1)], b[0] + Vector2(34, 44), 24, UI.ACC, 1, ui.f_bold)
	var k := kind(); var i := g.info(); var m := ui.margin; var cx := W * 0.5; var by := H - m.w - 26.0
	var tm: float = g.w.sky.time; _txt(self, "%02d:%02d" % [int(tm), int(fmod(tm, 1.0) * 60.0)], Vector2(W - m.z - 306.0, m.y + 56.0), 34, wh, 2, ui.f_bold)
	if k != "walk" and k != "car": _lever(k)
	match k:
		"car":
			_txt(self, "%d" % roundi(i.speed), Vector2(cx, by - 26.0), 92, wh, 1, ui.f_bold); _txt(self, "km/h", Vector2(cx, by + 6.0), 24, UI.DIM, 1); _txt(self, i.gear, Vector2(cx + 128.0, by - 30.0), 48, UI.ACC, 1, ui.f_bold)
			for j in 26: var f := j / 25.0; draw_rect(Rect2(cx - 150.0 + j * 11.6, by - 122.0, 8.0, 10.0), Color((Color(1.0, 0.25, 0.15) if f > 0.86 else wh), 0.9 if f <= i.rpm else 0.18))
		"ship" when not g.inside:
			_txt(self, "%.1f" % i.speed, Vector2(cx, by - 26.0), 88, wh, 1, ui.f_bold); _txt(self, "nós" if not Lang.en else "knots", Vector2(cx, by + 6.0), 24, UI.DIM, 1); draw_line(Vector2(cx - 150, by - 122), Vector2(cx + 150, by - 122), Color(wh, 0.3), 4.0, true); draw_circle(Vector2(cx + i.rudder * 150.0, by - 122), 10.0, UI.ACC); _txt(self, "%03d°" % int(fposmod(rad_to_deg(g._heading(-g.veh.global_basis.z)), 360.0)), Vector2(cx + 190.0, by - 34.0), 40, wh, 1)
		"bush", "jet":
			var off := W * 0.243 if g.inside else 150.0; var fs := 54 if g.inside else 78; _txt(self, "%d" % roundi(i.speed), Vector2(cx - off, by - 26.0), fs, wh, 1, ui.f_bold); _txt(self, "km/h", Vector2(cx - off, by + 6.0), 24, UI.DIM, 1); _txt(self, "%d" % roundi(i.alt), Vector2(cx + off, by - 26.0), fs, wh, 1, ui.f_bold); _txt(self, "m  " + Lang.t("altitude"), Vector2(cx + off, by + 6.0), 24, UI.DIM, 1); if not g.inside: _txt(self, "%03d°" % int(fposmod(rad_to_deg(g._heading(-g.veh.global_basis.z)), 360.0)), Vector2(cx, by - 58.0), 34, UI.DIM, 1); var cl: float = clampf(i.climb / (8.0 if k == "bush" else 60.0), -1.0, 1.0); draw_line(Vector2(cx, by - 20.0), Vector2(cx, by - 20.0 - cl * 34.0), UI.ACC, 5.0, true); draw_line(Vector2(cx - 12, by - 20), Vector2(cx + 12, by - 20), Color(wh, 0.5), 2.0, true)
			var sink: bool = i.climb < -9.0 and i.agl < -i.climb * 6.0 and i.agl > 3.0
			if (i.stall or sink) and fmod(_t, 0.5) < 0.32: _txt(self, Lang.t("ground" if sink else "stall"), Vector2(cx, H * 0.30), 62, Color(1.0, 0.28, 0.16), 1, ui.f_bold)
	if ui.warn != "": _txt(self, Lang.t(ui.warn), Vector2(cx, H * 0.22), 44, UI.ACC, 1, ui.f_bold)

func _lever(k: String) -> void:
	var r := lever_r; var lo := -1.0 if k == "ship" else 0.0; draw_style_box(UI.box(Color(0.02, 0.03, 0.05, 0.34), 30, 0, Color(UI.INK, 0.30)), r); var a := r.position.y + 46.0; var b := r.end.y - 46.0; var y := lerpf(b, a, (ui.lever - lo) / (1.0 - lo)); var y0 := lerpf(b, a, (0.0 - lo) / (1.0 - lo)); var x := r.get_center().x
	for j in 11: var yy := lerpf(b, a, j / 10.0); draw_line(Vector2(x - (26.0 if j % 5 == 0 else 14.0), yy), Vector2(x + (26.0 if j % 5 == 0 else 14.0), yy), Color(UI.INK, 0.35), 2.0)
	if k == "jet": draw_line(Vector2(r.position.x + 14.0, lerpf(b, a, 0.9)), Vector2(r.end.x - 14.0, lerpf(b, a, 0.9)), Color(1.0, 0.35, 0.1, 0.9), 3.0)
	draw_line(Vector2(x, y0), Vector2(x, y), Color(UI.ACC, 0.9), 8.0); draw_style_box(UI.box(Color(UI.INK, 0.92), 16, 0, Color.TRANSPARENT), Rect2(r.position.x + 9.0, y - 26.0, r.size.x - 18.0, 52.0)); _txt(self, "%d" % roundi(absf(ui.lever) * 100.0), Vector2(x, y + 11.0), 30, Color(0.06, 0.07, 0.09), 1, ui.f_bold)

func _draw_mini() -> void:
	var g := ui.game; if g == null or g.w == null: return
	var h := g.facing(); var sp: Vector2 = mm.get_shader_parameter("span") if mm.get_shader_parameter("span") != null else Vector2(700, 700); var P := g.here(); var k := R * 2.0 / sp.x; var to := func(p: Vector3) -> Vector2: var d := Vector2(p.x - P.x, p.z - P.z).rotated(-h) * k; return d.limit_length(R - 14.0)
	for s in g.stations:
		if s.v == g.veh and g.veh != null: continue
		var q: Vector3 = s.v.global_position if s.v != null else s.at.origin; var d := Vector2(q.x - P.x, q.z - P.z).length() * k
		if d < R - 8.0: var o: Vector2 = to.call(q); over.draw_circle(o, 13.0, Color(0.02, 0.03, 0.05, 0.75)); _glyph(over, UI.VI[s.kind], o, 19.0, UI.INK)
	if g.mark != Vector3.INF:
		var o: Vector2 = to.call(g.mark); over.draw_circle(o, 9.0, UI.ACC); over.draw_arc(o, 13.0, 0, TAU, 24, Color(0, 0, 0, 0.5), 2.0, true); var dd := Vector2(g.mark.x - P.x, g.mark.z - P.z).length(); _txt(over, "%.1f km" % (dd / 1000.0) if dd > 950.0 else "%d m" % roundi(dd), Vector2(0, R + 34.0), 28, UI.ACC, 1, ui.f_bold)
	var n := Vector2(0, -(R - 2.0)).rotated(-h); over.draw_circle(n, 15.0, Color(0.03, 0.045, 0.065, 0.92)); _txt(over, "N", n + Vector2(0, 8.0), 22, UI.INK, 1, ui.f_bold)
	var f := (g._heading(-g.veh.global_basis.z) if g.veh else g.me.heading) - h
	over.draw_set_transform(Vector2.ZERO, f); over.draw_colored_polygon(PackedVector2Array([Vector2(0, -17), Vector2(12, 13), Vector2(0, 6), Vector2(-12, 13)]), UI.ACC); over.draw_polyline(PackedVector2Array([Vector2(0, -17), Vector2(12, 13), Vector2(0, 6), Vector2(-12, 13), Vector2(0, -17)]), Color(0, 0, 0, 0.6), 2.0, true); over.draw_set_transform(Vector2.ZERO)

# ---- head-up display of the jet -------------------------------------------------------------------------------------------
var _gp := PackedVector2Array()
func _glass_rect() -> void:
	var g := ui.game; var X := g.veh.get_global_transform_interpolated(); var o := PackedVector2Array(); var r := Rect2()
	for p: Vector3 in [Vector3(-0.088, 2.660, -5.742), Vector3(0.088, 2.660, -5.742), Vector3(0.086, 2.800, -5.835), Vector3(-0.086, 2.800, -5.835)]:
		var w := X * p
		if g.cam.is_position_behind(w): glass.size = Vector2.ZERO; return
		o.append(g.cam.unproject_position(w))
	r = Rect2(o[0], Vector2.ZERO); for p in o: r = r.expand(p)
	glass.position = r.position; glass.size = r.size; _gp = o
func _draw_glass() -> void:
	if glass.size.x < 20.0: return
	var g := ui.game; var a := g.veh as Aircraft; var cam := g.cam; var o := cam.global_position; var G := Color(0.25, 1.0, 0.35, 0.95); var q := glass.position; var B := a.get_global_transform_interpolated().basis; var f := -B.z; var h := atan2(f.x, -f.z); var s := glass.size.x; var fs := int(clampf(s * 0.085, 12.0, 40.0))
	var pr := func(d: Vector3) -> Vector2: return cam.unproject_position(o + d * 2000.0) - q
	var at := func(az: float, el: float) -> Vector3: return Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
	var poly := PackedVector2Array()
	for p in _gp: poly.append(p - q)
	glass.draw_colored_polygon(poly, Color(0.30, 0.8, 0.45, 0.045)); glass.draw_polyline(poly + PackedVector2Array([poly[0]]), Color(0.7, 1.0, 0.8, 0.10), 1.5, true)
	for e in range(-85, 90, 5):
		var el := deg_to_rad(e); var w := 0.10 if e == 0 else 0.042
		if absf(el - asin(clampf(f.y, -1, 1))) > 0.24: continue
		for sg: float in [-1.0, 1.0]:
			var p0: Vector2 = pr.call(at.call(h + sg * 0.016, el)); var p1: Vector2 = pr.call(at.call(h + sg * w, el)); glass.draw_line(p0, p1, G, 2.0, true)
			if e != 0: glass.draw_string(ui.f_text, p1 + Vector2(4.0 if sg > 0.0 else -fs * 1.2, fs * 0.3), str(absi(e)), HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs * 0.75), G)
	var n: Vector2 = pr.call(f); glass.draw_polyline(PackedVector2Array([n + Vector2(-14, 0), n + Vector2(-7, 7), n, n + Vector2(7, 7), n + Vector2(14, 0)]), G, 2.0, true)
	if a.speed > 20.0:
		var v: Vector2 = pr.call(a.linear_velocity.normalized()); glass.draw_arc(v, 8.0, 0, TAU, 24, G, 2.0, true); glass.draw_line(v + Vector2(8, 0), v + Vector2(20, 0), G, 2.0, true); glass.draw_line(v - Vector2(8, 0), v - Vector2(20, 0), G, 2.0, true); glass.draw_line(v - Vector2(0, 8), v - Vector2(0, 16), G, 2.0, true)
	var c := glass.size * 0.5; glass.draw_string(ui.f_bold, Vector2(s * 0.08, c.y), "%d" % roundi(a.ias * 3.6), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, G); glass.draw_string(ui.f_bold, Vector2(s * 0.68, c.y), "%5d" % roundi(a.global_position.y), HORIZONTAL_ALIGNMENT_RIGHT, s * 0.25, fs, G); glass.draw_string(ui.f_bold, Vector2(0, fs * 1.3), "%03d" % int(fposmod(rad_to_deg(h), 360.0)), HORIZONTAL_ALIGNMENT_CENTER, s, fs, G); glass.draw_string(ui.f_text, Vector2(s * 0.08, glass.size.y - fs * 0.6), "M %.2f   G %.1f" % [a.speed / 335.0, a.load_f], HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs * 0.8), G)
