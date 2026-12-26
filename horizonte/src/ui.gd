class_name UI
extends CanvasLayer
## Everything drawn over the world: touch controls, instruments, menus and the map.
const I := {directions_walk = 0, directions_run = 1, directions_car = 2, flight = 3, directions_boat = 4, login = 5, logout = 6, cameraswitch = 7, map = 8, pause = 9, photo_camera = 10, settings = 11, close = 12, play_arrow = 13, home = 14, volume_up = 15, wb_sunny = 16, nights_stay = 17, cloud = 18, water_drop = 19, ac_unit = 20, landscape = 21, location_city = 22, terrain = 23, navigation = 24, place = 25, explore = 26, my_location = 27, add = 28, remove = 29, arrow_back = 30, arrow_upward = 31, keyboard_double_arrow_up = 32, local_parking = 33, campaign = 34, speed = 35, height = 36, info = 37, visibility_off = 38, visibility = 39, flight_takeoff = 40, flight_land = 41, unfold_more = 42, album = 43, highlight = 44, refresh = 45, person = 46, anchor = 47, pool = 48, schedule = 49, hd = 50, touch_app = 51, check = 52, chevron_left = 53, chevron_right = 54, hiking = 55, sailing = 56, toys = 57, rocket_launch = 58, park = 59, wb_twilight = 60, help_outline = 61, fast_forward = 62, tune = 63, public = 64, swap_vert = 65, keyboard_arrow_up = 66, keyboard_arrow_down = 67, air = 68, thunderstorm = 69, grain = 70, restart_alt = 71, man = 72, woman = 73, open_with = 74, zoom_in = 75, vibration = 76, speaker_phone = 77, sports_esports = 78, light_mode = 79, dark_mode = 80}
const VI := {walk = "directions_walk", car = "directions_car", bush = "flight_takeoff", jet = "flight", ship = "directions_boat"}
const ACC := Color(1.0, 0.72, 0.32); const INK := Color(0.96, 0.97, 0.98); const DIM := Color(0.96, 0.97, 0.98, 0.62); const GLASS := Color(0.03, 0.045, 0.065, 0.55)
var game: Game; var stick := Vector2.ZERO; var held := {}; var lever := 0.0; var warn := ""; var mode := "load"; var bare := false
var f_text: Font; var f_bold: Font; var f_light: Font; var f_icon: Font; var th := Theme.new(); var pad: Pad; var screens := {}; var black := ColorRect.new(); var root := Control.new(); var _look := Vector2.ZERO; var _hint := Label.new(); var _hint_t := 0.0; var _toast := VBoxContainer.new(); var _toast_t := 0.0; var bar: ProgressBar; var margin := Vector4(28, 20, 28, 20); var map: MapView; var _fps := Label.new()

func _init() -> void: layer = 5; process_mode = Node.PROCESS_MODE_ALWAYS
static func icon(n: String) -> String: return String.chr(0xE000 + I[n])
static func box(c: Color, r := 18, m := 16, line := Color(1, 1, 1, 0.10)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = c; s.set_corner_radius_all(r); s.set_content_margin_all(m); s.anti_aliasing_size = 1.2; s.corner_detail = 10
	if line.a > 0.0: s.set_border_width_all(1); s.border_color = line
	return s

func setup(g: Game) -> void:
	game = g; f_text = load("res://assets/ui/text.ttf"); f_bold = load("res://assets/ui/bold.ttf"); f_light = load("res://assets/ui/light.ttf"); f_icon = load("res://assets/ui/icons.ttf"); th.default_font = f_text; th.default_font_size = 30
	th.set_stylebox("normal", "Button", box(Color(1, 1, 1, 0.07))); th.set_stylebox("hover", "Button", box(Color(1, 1, 1, 0.11))); th.set_stylebox("pressed", "Button", box(Color(1.0, 0.72, 0.32, 0.85), 18, 16, Color.TRANSPARENT)); th.set_stylebox("focus", "Button", StyleBoxEmpty.new()); th.set_stylebox("disabled", "Button", box(Color(1, 1, 1, 0.03)))
	th.set_color("font_color", "Button", INK); th.set_color("font_hover_color", "Button", INK); th.set_color("font_pressed_color", "Button", Color(0.05, 0.04, 0.03)); th.set_color("font_hover_pressed_color", "Button", Color(0.05, 0.04, 0.03)); th.set_color("font_color", "Label", INK); th.set_stylebox("panel", "PanelContainer", box(Color(0.03, 0.045, 0.065, 0.82), 26, 30)); th.set_constant("separation", "VBoxContainer", 14); th.set_constant("separation", "HBoxContainer", 14)
	var g1 := box(Color(1, 1, 1, 0.14), 6, 0, Color.TRANSPARENT); g1.content_margin_top = 5; g1.content_margin_bottom = 5; var g2 := box(ACC, 6, 0, Color.TRANSPARENT); g2.content_margin_top = 5; g2.content_margin_bottom = 5; th.set_stylebox("slider", "HSlider", g1); th.set_stylebox("grabber_area", "HSlider", g2); th.set_stylebox("grabber_area_highlight", "HSlider", g2); var gi := _dot(34, INK)
	for k: String in ["grabber", "grabber_highlight", "grabber_disabled"]: th.set_icon(k, "HSlider", gi)
	th.set_stylebox("background", "ProgressBar", box(Color(1, 1, 1, 0.12), 3, 0, Color.TRANSPARENT)); th.set_stylebox("fill", "ProgressBar", box(ACC, 3, 0, Color.TRANSPARENT))
	root.set_anchors_preset(Control.PRESET_FULL_RECT); root.theme = th; root.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(root); pad = Pad.new(); pad.ui = self; pad.set_anchors_preset(Control.PRESET_FULL_RECT); pad.mouse_filter = Control.MOUSE_FILTER_IGNORE; root.add_child(pad)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; _hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; _hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP); _hint.custom_minimum_size = Vector2(980, 0); _hint.position = Vector2(-490, 110); _hint.add_theme_stylebox_override("normal", box(GLASS, 16, 18)); _hint.modulate.a = 0.0; _hint.mouse_filter = Control.MOUSE_FILTER_IGNORE; root.add_child(_hint)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER); _toast.alignment = BoxContainer.ALIGNMENT_CENTER; _toast.mouse_filter = Control.MOUSE_FILTER_IGNORE; _toast.modulate.a = 0.0; root.add_child(_toast)
	_build(); black.color = Color.BLACK; black.set_anchors_preset(Control.PRESET_FULL_RECT); black.mouse_filter = Control.MOUSE_FILTER_IGNORE; black.modulate.a = 0.0; root.add_child(black); _fps.position = Vector2(28, 1030); _fps.add_theme_font_size_override("font_size", 22); _fps.modulate.a = 0.7; root.add_child(_fps); _safe(); get_viewport().size_changed.connect(_safe); show_mode("load")
func _dot(n: int, c: Color) -> ImageTexture:
	var i := Image.create(n, n, false, Image.FORMAT_RGBA8); var r := n * 0.5
	for y in n:
		for x in n: i.set_pixel(x, y, Color(c, clampf(r - 1.0 - Vector2(x + 0.5 - r, y + 0.5 - r).length() + 0.5, 0.0, 1.0)))
	return ImageTexture.create_from_image(i)
## keeps clear of camera holes and rounded corners
func _safe() -> void:
	var win := Vector2(DisplayServer.window_get_size()); var a := Rect2(DisplayServer.get_display_safe_area()); var k := pad.get_viewport_rect().size.x / maxf(win.x, 1.0) if pad.is_inside_tree() else 1.0
	if OS.has_feature("mobile") and a.size.x > 100.0: margin = Vector4(maxf(28.0, a.position.x * k + 8.0), 20.0, maxf(28.0, (win.x - a.end.x) * k + 8.0), 20.0)
	pad.layout()

# ---- pieces -----------------------------------------------------------------------------------------------------------
func label(t: String, size := 30, c := INK, f: Font = null) -> Label:
	var l := Label.new(); l.text = t; l.add_theme_font_size_override("font_size", size); l.add_theme_color_override("font_color", c); l.mouse_filter = Control.MOUSE_FILTER_IGNORE; if f: l.add_theme_font_override("font", f)
	return l
func button(t: String, cb: Callable, ic := "", w := 0.0) -> Button:
	var b := Button.new(); b.focus_mode = Control.FOCUS_NONE; b.pressed.connect(func() -> void: click(); cb.call()); b.custom_minimum_size = Vector2(w, 76); b.alignment = HORIZONTAL_ALIGNMENT_LEFT if ic != "" and t != "" else HORIZONTAL_ALIGNMENT_CENTER
	if ic == "": b.text = t
	else:
		var h := HBoxContainer.new(); h.set_anchors_preset(Control.PRESET_FULL_RECT); h.offset_left = 22; h.offset_right = -18; h.mouse_filter = Control.MOUSE_FILTER_IGNORE; h.alignment = BoxContainer.ALIGNMENT_CENTER if t == "" else BoxContainer.ALIGNMENT_BEGIN; h.add_theme_constant_override("separation", 16); h.add_child(label(icon(ic), 40, INK, f_icon)); if t != "": h.add_child(label(t))
		b.add_child(h); b.custom_minimum_size.x = maxf(w, 76.0 if t == "" else 96.0 + f_text.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x)
	return b
func click() -> void: if game and game.snd: game.snd.ui()
func option(names: Array, get_: Callable, set_: Callable) -> HBoxContainer:
	var h := HBoxContainer.new(); h.add_theme_constant_override("separation", 8); var bs := []
	for i in names.size():
		var b := Button.new(); b.text = names[i]; b.focus_mode = Control.FOCUS_NONE; b.toggle_mode = true; b.custom_minimum_size = Vector2(0, 60); b.add_theme_font_size_override("font_size", 26); bs.append(b); h.add_child(b); b.pressed.connect(func() -> void: click(); set_.call(i); for k in bs.size(): bs[k].button_pressed = k == get_.call())
	for k in bs.size(): bs[k].button_pressed = k == get_.call()
	return h
func slider(lo: float, hi: float, v: float, cb: Callable, w := 420.0) -> HSlider: var s := HSlider.new(); s.min_value = lo; s.max_value = hi; s.step = (hi - lo) / 200.0; s.value = v; s.custom_minimum_size = Vector2(w, 60); s.size_flags_vertical = Control.SIZE_SHRINK_CENTER; s.focus_mode = Control.FOCUS_NONE; s.value_changed.connect(cb); return s
func row(t: String, c: Control, ic := "") -> HBoxContainer:
	var h := HBoxContainer.new()
	if ic != "": h.add_child(label(icon(ic), 36, ACC, f_icon))
	var l := label(t); l.size_flags_horizontal = Control.SIZE_EXPAND_FILL; l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; h.add_child(l); h.add_child(c); return h
func screen(n: String, dim := 0.0) -> Control:
	var c := Control.new(); c.set_anchors_preset(Control.PRESET_FULL_RECT); c.visible = false; root.add_child(c); screens[n] = c
	if dim > 0.0: var r := ColorRect.new(); r.color = Color(0.01, 0.015, 0.025, dim); r.set_anchors_preset(Control.PRESET_FULL_RECT); c.add_child(r)
	return c
func shade(c: Control, top: bool, h: float, a := 0.8) -> void:
	var g := Gradient.new(); g.set_color(0, Color(0.005, 0.01, 0.02, a if top else 0.0)); g.set_color(1, Color(0.005, 0.01, 0.02, 0.0 if top else a)); var t := GradientTexture2D.new(); t.gradient = g; t.fill_from = Vector2(0, 0); t.fill_to = Vector2(0, 1); t.width = 4; t.height = 128; var r := TextureRect.new(); r.texture = t; r.mouse_filter = Control.MOUSE_FILTER_IGNORE; r.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE); r.offset_top = 0.0 if top else -h; r.offset_bottom = h if top else 0.0; r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; r.stretch_mode = TextureRect.STRETCH_SCALE; c.add_child(r)
func title(size: int) -> Label: var v := FontVariation.new(); v.base_font = f_bold; v.spacing_glyph = int(size * 0.16); return label("HORIZONTE", size, INK, v)

# ---- screens ----------------------------------------------------------------------------------------------------------
func _build() -> void:
	for k: String in screens: screens[k].queue_free()
	screens.clear(); var c := screen("load"); var pic := TextureRect.new(); pic.set_anchors_preset(Control.PRESET_FULL_RECT); pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED; if ResourceLoader.exists("res://assets/ui/load.webp"): pic.texture = load("res://assets/ui/load.webp")
	var bg := ColorRect.new(); bg.color = Color(0.02, 0.03, 0.045); bg.set_anchors_preset(Control.PRESET_FULL_RECT); c.add_child(bg); c.add_child(pic); shade(c, false, 460, 0.92); var v := VBoxContainer.new(); v.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT); v.position = Vector2(96, -290); v.add_child(title(92)); v.add_child(label(Lang.t("sub"), 30, DIM)); bar = ProgressBar.new(); bar.show_percentage = false; bar.custom_minimum_size = Vector2(1728, 6); bar.max_value = 1.0; var sp := Control.new(); sp.custom_minimum_size.y = 26; v.add_child(sp); v.add_child(bar); c.add_child(v)
	# main menu
	c = screen("menu"); shade(c, true, 420, 0.62); shade(c, false, 620, 0.88); v = VBoxContainer.new(); v.position = Vector2(96, 64); v.add_theme_constant_override("separation", 2); v.add_child(title(104)); v.add_child(label(Lang.t("sub"), 32, Color(INK, 0.85))); c.add_child(v)
	var tr := HBoxContainer.new(); tr.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT); tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN; tr.position = Vector2(-96, 64); tr.add_child(button("", func() -> void: show_mode("options"), "settings")); tr.add_child(button("", func() -> void: show_mode("credits"), "info")); c.add_child(tr)
	var low := VBoxContainer.new(); low.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE); low.offset_left = 96; low.offset_right = -96; low.offset_top = -470; low.offset_bottom = -56; low.alignment = BoxContainer.ALIGNMENT_END; low.add_theme_constant_override("separation", 22); var hh := HBoxContainer.new(); var ch := label(Lang.t("choose"), 36, INK, f_bold); ch.size_flags_horizontal = Control.SIZE_EXPAND_FILL; hh.add_child(ch); if game and not game.saved().is_empty(): hh.add_child(button(Lang.t("resume"), func() -> void: game.start("saved"), "play_arrow"))
	low.add_child(hh); var cards := HBoxContainer.new(); cards.add_theme_constant_override("separation", 18)
	for x: Array in [["city", "directions_walk"], ["desert", "directions_car"], ["forest", "park"], ["ice", "ac_unit"], ["sea", "sailing"], ["jet", "flight"]]: cards.add_child(_card(x[0], x[1]))
	low.add_child(cards); c.add_child(low)
	# pause
	c = screen("pause", 0.35); var p := PanelContainer.new(); p.set_anchors_and_offsets_preset(Control.PRESET_CENTER); p.grow_horizontal = Control.GROW_DIRECTION_BOTH; p.grow_vertical = Control.GROW_DIRECTION_BOTH; v = VBoxContainer.new(); v.add_child(label(Lang.t("paused"), 44, INK, f_bold))
	for x: Array in [["resume", "play_arrow", func() -> void: game.resume()], ["map", "map", func() -> void: show_mode("map"); game.mode = "map"], ["photo", "photo_camera", func() -> void: game.press("photo")], ["call", "directions_car", func() -> void: game.resume(); game.call_car()], ["settings", "settings", func() -> void: show_mode("options")], ["menu", "home", func() -> void: game.menu()]]: v.add_child(button(Lang.t(x[0]), x[2], x[1], 520))
	var tb := VBoxContainer.new(); tb.custom_minimum_size.x = 640; tb.add_child(label(Lang.t("time"), 30, DIM)); tb.add_child(slider(0.0, 24.0, 12.0, func(x: float) -> void: game.set_time(x), 640)); tb.name = "Sky"; tb.add_child(label(Lang.t("flow"), 30, DIM)); tb.add_child(option([Lang.t("still"), Lang.t("slow"), Lang.t("quick")], func() -> int: return game.cfg.flow, func(i: int) -> void: game.cfg.flow = i)); tb.add_child(label(Lang.t("weather"), 30, DIM)); var ws := ["w_clear", "w_fair", "w_over", "w_mist", "w_storm"]; tb.add_child(option(ws.map(func(k: String) -> String: return Lang.t(k)), func() -> int: return ws.find(game.weather), func(i: int) -> void: game.set_weather(ws[i], true)))
	var hb := HBoxContainer.new(); hb.add_theme_constant_override("separation", 56); hb.add_child(v); tb.add_theme_constant_override("separation", 16); hb.add_child(tb); p.add_child(hb); c.add_child(p)
	c = screen("map"); map = MapView.new(); map.ui = self; map.set_anchors_preset(Control.PRESET_FULL_RECT); c.add_child(map); map.build()
	_options(); _credits(); _photo()
func _card(id: String, ic: String) -> Control:
	var b := Button.new(); b.focus_mode = Control.FOCUS_NONE; b.custom_minimum_size = Vector2(0, 270); b.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b.clip_contents = true; b.pressed.connect(func() -> void: click(); game.start(id)); var path := "res://assets/ui/card_%s.webp" % id; var m := ColorRect.new(); m.set_anchors_preset(Control.PRESET_FULL_RECT); m.offset_left = 3; m.offset_top = 3; m.offset_right = -3; m.offset_bottom = -3; m.mouse_filter = Control.MOUSE_FILTER_IGNORE; var sm := ShaderMaterial.new(); sm.shader = load("res://shaders/card.gdshader"); m.material = sm; if ResourceLoader.exists(path): sm.set_shader_parameter("pic", load(path))
	m.resized.connect(func() -> void: sm.set_shader_parameter("size", m.size)); b.add_child(m); var v := VBoxContainer.new(); v.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE); v.offset_left = 20; v.offset_top = -92; v.offset_bottom = -14; v.add_theme_constant_override("separation", -4); v.mouse_filter = Control.MOUSE_FILTER_IGNORE; var h := HBoxContainer.new(); h.add_theme_constant_override("separation", 8); h.add_child(label(icon(ic), 32, ACC, f_icon)); h.add_child(label(Lang.t("x_" + id), 32, INK, f_bold)); v.add_child(h); v.add_child(label(Lang.t("x_" + id + "2"), 23, Color(INK, 0.8))); b.add_child(v); return b
func _options() -> void:
	var c := screen("options", 0.45); var p := PanelContainer.new(); p.set_anchors_and_offsets_preset(Control.PRESET_CENTER); p.grow_horizontal = Control.GROW_DIRECTION_BOTH; p.grow_vertical = Control.GROW_DIRECTION_BOTH; var v := VBoxContainer.new(); v.custom_minimum_size.x = 1240; v.add_theme_constant_override("separation", 10); var hd := HBoxContainer.new(); var tl := label(Lang.t("settings"), 44, INK, f_bold); tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL; hd.add_child(tl); hd.add_child(button("", back, "close")); v.add_child(hd); if game == null: return
	var S := game.cfg; var oo := [Lang.t("off"), Lang.t("on")]; var note := HBoxContainer.new(); note.visible = false; var nl := label(Lang.t("restart_note"), 26, ACC); nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL; note.add_child(nl); note.add_child(button(Lang.t("reload"), func() -> void: game.save_cfg(); game.save_place(); game.w.restart()))
	v.add_child(row(Lang.t("quality"), option([Lang.t("q_auto"), Lang.t("q0"), Lang.t("q1"), Lang.t("q2"), Lang.t("q3")], func() -> int: return S.quality + 1, func(i: int) -> void: S.quality = i - 1; note.visible = true), "tune")); v.add_child(note)
	v.add_child(row(Lang.t("res"), slider(0.5, 1.0, S.res, func(x: float) -> void: S.res = x; game.w.apply_scale()), "hd")); v.add_child(row(Lang.t("dyn"), option(oo, func() -> int: return int(S.dyn), func(i: int) -> void: S.dyn = i == 1; game.w.apply_scale()), "open_with")); v.add_child(row(Lang.t("fps"), option(["30", "60", "120"], func() -> int: return [30, 60, 120].find(S.fps), func(i: int) -> void: S.fps = [30, 60, 120][i]; Engine.max_fps = S.fps), "speed"))
	v.add_child(row(Lang.t("sound"), slider(0.0, 1.0, S.sound, func(x: float) -> void: S.sound = x; AudioServer.set_bus_volume_db(0, linear_to_db(maxf(x * x, 0.0001)))), "volume_up")); v.add_child(row(Lang.t("sens"), slider(0.3, 2.5, S.sens, func(x: float) -> void: S.sens = x), "touch_app")); v.add_child(row(Lang.t("assist"), option(oo, func() -> int: return int(S.assist), func(i: int) -> void: S.assist = i == 1; if game.veh is Aircraft: (game.veh as Aircraft).assist = S.assist), "flight")); v.add_child(row(Lang.t("invert"), option(oo, func() -> int: return int(S.invert), func(i: int) -> void: S.invert = i == 1), "swap_vert"))
	v.add_child(row(Lang.t("person"), option([Lang.t("male"), Lang.t("female")], func() -> int: return int(S.sex == "f"), func(i: int) -> void: S.sex = ["m", "f"][i]; if game.me: game.me.dress(S.sex)), "person")); v.add_child(row(Lang.t("show_fps"), option(oo, func() -> int: return int(S.show_fps), func(i: int) -> void: S.show_fps = i == 1), "info")); v.add_child(row(Lang.t("language"), option(["Português", "English"], func() -> int: return int(Lang.en), func(i: int) -> void: S.lang = ["pt", "en"][i]; Lang.setup(S.lang); game.save_cfg(); rebuild.call_deferred()), "public")); p.add_child(v); c.add_child(p)
func rebuild() -> void: var m := mode; _build(); root.move_child(black, -1); mode = ""; show_mode(m)
var _long: VBoxContainer
func _para(to: Control, t: String, s: int) -> void: var l := label(t, s, Color(INK, 0.85)); l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.size_flags_horizontal = Control.SIZE_EXPAND_FILL; l.mouse_filter = Control.MOUSE_FILTER_PASS; to.add_child(l)
## licences of the engine and its components: long, so only made when somebody opens the page
func _engine_licences() -> void:
	if _long == null or _long.get_child_count() > 1: return
	_para(_long, "\n\nGODOT ENGINE\n" + Engine.get_license_text(), 20); var t := "\n"
	for c: Dictionary in Engine.get_copyright_info():
		for p: Dictionary in c.parts: t += "%s: © %s — %s\n" % [c.name, "; ".join(PackedStringArray(p.copyright)), p.license]
	_para(_long, t, 20); var L := Engine.get_license_info()
	for k: String in L: _para(_long, "\n%s\n%s" % [k, L[k]], 18)
	for f: String in ["OFL", "APACHE-2.0"]: _para(_long, "\n" + FileAccess.get_file_as_string("res://assets/ui/%s.txt" % f), 18)
func _credits() -> void:
	var c := screen("credits", 0.55); var p := PanelContainer.new(); p.set_anchors_and_offsets_preset(Control.PRESET_CENTER); p.grow_horizontal = Control.GROW_DIRECTION_BOTH; p.grow_vertical = Control.GROW_DIRECTION_BOTH; var v := VBoxContainer.new(); v.custom_minimum_size = Vector2(1400, 820); var hd := HBoxContainer.new(); var tl := label(Lang.t("credits"), 44, INK, f_bold); tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL; hd.add_child(tl); hd.add_child(button("", back, "close")); v.add_child(hd); var sc := ScrollContainer.new(); sc.size_flags_vertical = Control.SIZE_EXPAND_FILL; sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; var body := VBoxContainer.new(); body.name = "Body"; body.size_flags_horizontal = Control.SIZE_EXPAND_FILL; body.mouse_filter = Control.MOUSE_FILTER_PASS; _para(body, FileAccess.get_file_as_string("res://assets/ui/credits.txt"), 25); sc.add_child(body); v.add_child(sc); _long = body; p.add_child(v); c.add_child(p)
func _photo() -> void:
	var c := screen("photo"); shade(c, false, 260, 0.6); var h := HBoxContainer.new(); h.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE); h.offset_left = 520; h.offset_right = -60; h.offset_top = -120; h.offset_bottom = -24; h.alignment = BoxContainer.ALIGNMENT_END; h.add_theme_constant_override("separation", 26); h.name = "Bar"
	h.add_child(row(Lang.t("time"), slider(0.0, 24.0, 12.0, func(x: float) -> void: game.set_time(x), 340), "schedule")); h.add_child(row(Lang.t("fov"), slider(-90.0, -14.0, -62.0, func(x: float) -> void: game._pf = -x, 260), "zoom_in")); h.add_child(button("", func() -> void: bare = true; c.get_node("Bar").visible = false; pad.queue_redraw(), "visibility_off")); h.add_child(button("", func() -> void: game.resume(), "close")); c.add_child(h)

func show_mode(m: String) -> void:
	if mode == "options" and m != "options" and game: game.save_cfg()
	mode = m; held.clear(); stick = Vector2.ZERO; pad.reset(); bare = false
	for k: String in screens: screens[k].visible = k == m
	pad.visible = m in ["play", "photo"]; warn = ""
	if m == "map": map.open()
	if m == "pause": var s := (screens.pause as Control).find_child("Sky", true, false); (s.get_child(1) as HSlider).set_value_no_signal(game.w.sky.time)
	if m == "photo": var b := (screens.photo as Control).get_node("Bar") as Control; b.visible = true; (b.get_child(0).get_child(2) as HSlider).set_value_no_signal(game.w.sky.time); (b.get_child(1).get_child(2) as HSlider).set_value_no_signal(-game._pf); hint(Lang.t("photo_note"))
	if m == "credits": _engine_licences()
func back() -> void:
	match mode:
		"play": game.pause("pause")
		"photo", "pause", "map": game.resume()
		"options", "credits": show_mode("menu" if game.mode == "menu" else "pause")
		"menu": get_tree().quit()
func fade(on: bool) -> void: var t := create_tween(); t.tween_property(black, "modulate:a", 1.0 if on else 0.0, 0.35 if on else 0.7); await t.finished
func hint(t: String) -> void: _hint.text = t; _hint_t = 7.0
## what was said about the last vehicle no longer holds
func unhint() -> void: _hint_t = 0.0
func toast(a: String, b: String) -> void:
	for x in _toast.get_children(): x.queue_free()
	var l := label(a, 64, INK, f_bold); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; _toast.add_child(l); var k := label(b, 32, DIM); k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; _toast.add_child(k); _toast_t = 2.6; _toast.position = root.size * 0.5 - Vector2(0, 160); _toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
func progress(f: float) -> void: bar.value = maxf(bar.value, f)
func take_look() -> Vector2: var l := _look; _look = Vector2.ZERO; return l
func _process(dt: float) -> void:
	_hint_t -= dt; _hint.modulate.a = move_toward(_hint.modulate.a, 1.0 if _hint_t > 0.0 and mode in ["play", "photo"] and not bare else 0.0, dt * 3.0); _toast_t -= dt; _toast.modulate.a = move_toward(_toast.modulate.a, 1.0 if _toast_t > 0.0 else 0.0, dt * 4.0); _hint.position.x = (root.size.x - _hint.size.x) * 0.5; _hint.position.y = 24.0
	if game and game.cfg.show_fps: _fps.text = "%d FPS · %d%%" % [Engine.get_frames_per_second(), roundi(get_viewport().scaling_3d_scale * 100.0)]; _fps.position = Vector2(margin.x, root.size.y - 40.0); _fps.visible = true
	else: _fps.visible = false
	if pad.visible: pad.queue_redraw()
	if mode == "map": map.queue_redraw()
func _unhandled_key_input(e: InputEvent) -> void: if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_ESCAPE: back()
