class_name MapView
extends Control
## The whole island: drag, pinch, tap a place, travel.
var ui: UI; var bg := ColorRect.new(); var mm: ShaderMaterial; var over := Control.new(); var at := Vector2.ZERO; var scale_ := 16.0; var sel := ""; var spot := Vector3.INF; var fingers := {}; var moved := 0.0; var _pd := 0.0; var panel: PanelContainer; var pname: Label; var pinfo: Label; var prow: HBoxContainer; var bmark: Button

func build() -> void:
	mm = ShaderMaterial.new(); mm.shader = load("res://shaders/map.gdshader"); mm.set_shader_parameter("plan", Tex.load2d("res://data/world/plan.ktx2", 0)); bg.material = mm; bg.set_anchors_preset(PRESET_FULL_RECT); bg.mouse_filter = MOUSE_FILTER_IGNORE; add_child(bg); over.set_anchors_preset(PRESET_FULL_RECT); over.mouse_filter = MOUSE_FILTER_IGNORE; over.draw.connect(_paint); add_child(over)
	var top := HBoxContainer.new(); top.set_anchors_and_offsets_preset(PRESET_TOP_WIDE); top.offset_left = 40; top.offset_right = -40; top.offset_top = 28; var t := ui.label(Lang.t("map"), 48, UI.INK, ui.f_bold); t.size_flags_horizontal = SIZE_EXPAND_FILL; top.add_child(t); top.add_child(ui.button("", func() -> void: _zoom(0.6, size * 0.5), "add")); top.add_child(ui.button("", func() -> void: _zoom(1.7, size * 0.5), "remove")); top.add_child(ui.button("", centre, "my_location")); top.add_child(ui.button("", func() -> void: ui.game.resume(), "close")); top.name = "Top"; add_child(top)
	panel = PanelContainer.new(); panel.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE); panel.offset_left = 40; panel.offset_right = -40; panel.offset_top = -170; panel.offset_bottom = -30; var h := HBoxContainer.new(); h.add_theme_constant_override("separation", 18); var v := VBoxContainer.new(); v.size_flags_horizontal = SIZE_EXPAND_FILL; v.add_theme_constant_override("separation", 0); pname = ui.label("", 40, UI.INK, ui.f_bold); pinfo = ui.label("", 26, UI.DIM); v.add_child(pname); v.add_child(pinfo); h.add_child(v); prow = HBoxContainer.new(); h.add_child(prow); panel.add_child(h); add_child(panel)
func open() -> void: sel = ""; spot = Vector3.INF; scale_ = 15.0; centre(); _show()
func centre() -> void: var h := ui.game.here(); at = Vector2(h.x, h.z); _apply()
func _apply() -> void: scale_ = clampf(scale_, 1.2, 34000.0 / maxf(size.y, 100.0)); at = at.clamp(Vector2(-16000, -16000), Vector2(16000, 16000)); mm.set_shader_parameter("centre", at); mm.set_shader_parameter("span", size * scale_); over.queue_redraw()
func _zoom(k: float, p: Vector2) -> void: var w := at + (p - size * 0.5) * scale_; scale_ = clampf(scale_ * k, 1.2, 34000.0 / maxf(size.y, 100.0)); at = w - (p - size * 0.5) * scale_; _apply()
func scr(p: Vector2) -> Vector2: return (p - at) / scale_ + size * 0.5
func _gui_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			fingers[e.index] = e.position; _pd = 0.0; moved = 0.0 if fingers.size() == 1 else 99.0
		else:
			fingers.erase(e.index); _pd = 0.0
			if moved < 16.0: _tap(e.position)
	elif e is InputEventScreenDrag and fingers.has(e.index):
		fingers[e.index] = e.position; moved += e.relative.length()
		if fingers.size() == 1: at -= e.relative * scale_; _apply()
		elif fingers.size() == 2:
			var f := fingers.values(); var d: float = f[0].distance_to(f[1])
			if _pd > 0.0: _zoom(_pd / maxf(d, 1.0), (f[0] + f[1]) * 0.5)
			_pd = d
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP: _zoom(0.8, e.position)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN: _zoom(1.25, e.position)
func _tap(p: Vector2) -> void:
	var best := 62.0; sel = ""; spot = Vector3.INF
	for L: Array in Places.LIST:
		var d := scr(Vector2(L[3], L[4])).distance_to(p)
		if d < best: best = d; sel = L[0]; spot = Vector3(L[3], 0, L[4])
	if sel == "":
		var w := at + (p - size * 0.5) * scale_
		if absf(w.x) < 16300.0 and absf(w.y) < 16300.0: spot = Vector3(w.x, 0, w.y)
	ui.click(); _show()
func _show() -> void:
	for c in prow.get_children(): c.queue_free()
	var g := ui.game; panel.visible = spot != Vector3.INF
	if not panel.visible: return
	var h := g.here(); var d := Vector2(h.x - spot.x, h.z - spot.z).length(); var y := World.height(spot.x, spot.z); pinfo.text = "%.1f km  ·  %d m" % [d / 1000.0, maxi(roundi(y), 0)]
	if sel != "":
		var L := Places.find(sel); pname.text = Lang.t(L[1])
		for k: String in L[6]: var id := sel; prow.add_child(ui.button(Lang.t(k), func() -> void: g.go(id, k), UI.VI[k]))
	else:
		pname.text = "%.1f, %.1f" % [spot.x / 1000.0, -spot.z / 1000.0]; var q := spot
		if y > 0.5: prow.add_child(ui.button(Lang.t("go"), func() -> void: g.travel("walk", Game.at(q.x, q.z, 0.0)), "directions_walk"))
		else: prow.add_child(ui.button(Lang.t("go"), func() -> void: g.travel("ship", Game.at(q.x, q.z, 0.0, 0.0)), "directions_boat"))
	var on: bool = g.mark != Vector3.INF and g.mark.distance_to(spot) < 1.0; var q2 := spot; prow.add_child(ui.button(Lang.t("unmark" if on else "mark"), func() -> void: g.mark = Vector3.INF if on else q2; _show(), "place"))
func _paint() -> void:
	var g := ui.game; if g == null or g.w == null: return
	for r: Dictionary in World.info.roads:
		var o := PackedVector2Array(); var L: Array = r.pts; var st := maxi(1, int(scale_ / 3.0)); var last := Vector2.INF
		for i in range(0, L.size(), st):
			var p := scr(Vector2(L[i][0], L[i][2]))
			if last == Vector2.INF or p.distance_to(last) > 2.0: o.append(p); last = p
		o.append(scr(Vector2(L[-1][0], L[-1][2])))
		if o.size() > 1: over.draw_polyline(o, Color(0, 0, 0, 0.35), 5.0); over.draw_polyline(o, Color(1.0, 0.93, 0.78, 0.85), 2.6, true)
	for s in g.stations:
		if scale_ > 9.0: break
		var q: Vector3 = s.v.global_position if s.v != null else s.at.origin; var p := scr(Vector2(q.x, q.z)); over.draw_circle(p, 17.0, Color(0.02, 0.03, 0.05, 0.8)); g.ui.pad._glyph(over, UI.VI[s.kind], p, 24.0, UI.INK)
	for L: Array in Places.LIST:
		var p := scr(Vector2(L[3], L[4])); if not Rect2(Vector2(-60, -60), size + Vector2(120, 120)).has_point(p): continue
		var on: bool = sel == L[0]; over.draw_circle(p, 25.0 if on else 21.0, Color(UI.ACC, 1.0) if on else Color(0.03, 0.045, 0.065, 0.88)); over.draw_arc(p, 25.0 if on else 21.0, 0, TAU, 32, Color(1, 1, 1, 0.55), 1.5, true); g.ui.pad._glyph(over, L[2], p, 28.0, Color(0.05, 0.04, 0.03) if on else UI.INK)
		if scale_ < 17.0 or on: g.ui.pad._txt(over, Lang.t(L[1]), p + Vector2(0, 50), 24, UI.INK, 1, ui.f_bold)
	if spot != Vector3.INF and sel == "": over.draw_circle(scr(Vector2(spot.x, spot.z)), 9.0, UI.ACC)
	if g.mark != Vector3.INF: g.ui.pad._glyph(over, "place", scr(Vector2(g.mark.x, g.mark.z)) - Vector2(0, 20), 50.0, UI.ACC)
	var h := g.here(); over.draw_set_transform(scr(Vector2(h.x, h.z)), g._heading(-g.veh.global_basis.z) if g.veh else g.me.heading); over.draw_circle(Vector2.ZERO, 26.0, Color(0.03, 0.045, 0.065, 0.5)); over.draw_colored_polygon(PackedVector2Array([Vector2(0, -20), Vector2(14, 15), Vector2(0, 7), Vector2(-14, 15)]), UI.ACC); over.draw_set_transform(Vector2.ZERO)
