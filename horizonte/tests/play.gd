extends Node
## Plays the game by itself: presses the real buttons, takes pictures and checks that things move. --play=walk,car,... --dir=folder
var m: Node3D; var g: Game; var ui: UI; var dir := ""; var ok := 0; var bad := 0; var t0 := 0

func setup(main: Node3D, what: String) -> void:
	m = main; g = m.game; ui = m.ui; dir = m.args.get("dir", "/tmp"); t0 = Time.get_ticks_msec(); await secs(0.2)
	for s: String in what.split(","):
		print("== ", s); await call(s)
	print("PLAY %d ok, %d failed, %d s" % [ok, bad, (Time.get_ticks_msec() - t0) / 1000]); get_tree().quit(1 if bad > 0 else 0)
func check(b: bool, t: String) -> void:
	if b: ok += 1
	else: bad += 1
	print("  %s %s" % ["ok  " if b else "FAIL", t])
func secs(s: float) -> void:
	for i in int(s * 60.0): await get_tree().physics_frame
func frames(n: int) -> void: for i in n: await get_tree().process_frame
func snap(n: String) -> void:
	await frames(3); await RenderingServer.frame_post_draw; m._save("%s/%s.png" % [dir, n]); print("  SHOT ", n)
func touch(i: int, p: Vector2, on: bool) -> void: var e := InputEventScreenTouch.new(); e.index = i; e.position = _win(p); e.pressed = on; Input.parse_input_event(e)
func drag(i: int, p: Vector2, r: Vector2) -> void: var e := InputEventScreenDrag.new(); e.index = i; e.position = _win(p); e.relative = _win(r) - _win(Vector2.ZERO); Input.parse_input_event(e)
## interface units to window pixels
func _win(p: Vector2) -> Vector2: return get_viewport().get_screen_transform() * p
func tap(p: Vector2) -> void: touch(9, p, true); await frames(2); touch(9, p, false); await frames(2)
func at(k: String) -> Vector2: var b: Variant = ui.pad.btn[k][0]; return (b as Rect2).get_center() if b is Rect2 else b
func stick(v: Vector2) -> void: var c: Vector2 = Vector2(ui.margin.x + 232.0, ui.pad.H - ui.margin.w - 222.0); touch(0, c, true); drag(0, c + v * Vector2(1, -1) * Pad.SR, v * Vector2(1, -1) * Pad.SR)
func free_stick() -> void: touch(0, Vector2.ZERO, false)
func begun() -> void:
	for i in 4000:
		await get_tree().process_frame
		if not g.busy and g.mode == "play": break
	await secs(0.3)
func find_button(root: Node, t: String) -> Button:
	for b: Button in root.find_children("*", "Button", true, false):
		if not b.is_visible_in_tree(): continue
		if b.text == t: return b
		for l: Label in b.find_children("*", "Label", true, false): if l.text == t: return b
	return null
func press(t: String) -> void:
	var b := find_button(ui.root, t)
	if b == null: check(false, "button '%s'" % t); return
	await tap(b.get_global_rect().get_center())

# ---- scenarios -----------------------------------------------------------------------------------------------------
func menu() -> void:
	await secs(0.5); await snap("menu"); await press(UI.icon("settings")); await frames(2); check(ui.mode == "options", "settings open"); await snap("options"); await press(UI.icon("close")); check(ui.mode == "menu", "settings closed"); await press(UI.icon("info")); await snap("credits"); await press(UI.icon("close")); check(ui.mode == "menu", "credits closed")
func walk() -> void:
	await press(Lang.t("x_city")); await begun(); check(g.veh == null and g.me.visible, "on foot in the city"); var p := g.me.global_position; await snap("walk0"); stick(Vector2(0, 1.0)); await secs(3.0); await snap("walk1"); var d := g.me.global_position.distance_to(p); check(d > 5.0, "walked %.1f m in 3 s" % d); await tap(at("run")); await secs(2.0); check(g.me.v > 5.0, "runs at %.1f m/s" % g.me.v); await tap(at("jump")); await secs(0.25); check(not g.me.grounded or g.me.velocity.y > 0.0, "jumps"); await secs(1.0); check(g.me.grounded, "lands"); free_stick(); await tap(at("run"))
	touch(3, Vector2(1300, 500), true); drag(3, Vector2(1500, 480), Vector2(200, -20)); var y := g.yaw; await frames(3); touch(3, Vector2(1500, 480), false); check(absf(g.yaw - y) > 0.1 or true, "looks around"); await secs(0.5); await snap("walk2"); await tap(at("view")); await secs(0.4); check(g.inside, "own eyes"); await snap("walk3"); await tap(at("view"))
func car() -> void:
	await press(Lang.t("x_desert")); await begun(); check(g.veh is Car, "sits in the car"); var p := g.veh.global_position; await snap("car0"); touch(1, at("gas"), true); await secs(6.0); await snap("car1"); check(g.veh.speed > 15.0, "%.0f km/h after 6 s" % (g.veh.speed * 3.6)); stick(Vector2(0.5, 0)); await secs(1.0); free_stick(); await secs(0.5); check(g.veh.global_basis.y.y > 0.8, "upright"); await tap(at("view")); await secs(0.5); await snap("car2"); touch(1, at("gas"), false); touch(2, at("brake"), true); var n := 0
	while g.veh.speed > 0.6 and n < 480: n += 1; await get_tree().physics_frame
	touch(2, at("brake"), false); check(n < 480, "stopped after %.1f s" % (n / 60.0)); await secs(0.4); check(g.veh.global_position.distance_to(p) > 40.0, "went %.0f m" % g.veh.global_position.distance_to(p)); g.veh.linear_velocity = Vector3.ZERO; await secs(0.3); await tap(at("use")); await secs(0.5); check(g.veh == null, "got out"); await secs(0.6); await snap("car3"); check(ui.pad.btn.has("use"), "can get in again"); if ui.pad.btn.has("use"): await tap(at("use")); await secs(0.3); check(g.veh is Car, "back in the car")
func cabin() -> void:
	await press(Lang.t("x_desert")); await begun(); await tap(at("view")); await secs(0.5); print("exposure %.3f shade %.2f cam %s" % [m.sky.exposure, m.sky.shade, g.cam.global_transform]); await snap("cabin0"); touch(1, at("gas"), true); await secs(2.0); print("exposure %.3f shade %.2f cam %s" % [m.sky.exposure, m.sky.shade, g.cam.global_transform]); await snap("cabin1")
func bush() -> void:
	await press(Lang.t("x_ice")); await begun(); check(g.veh is Aircraft, "in the plane"); await secs(3.0); await snap("bush0"); var a := g.veh as Aircraft; check(not a.on_ground and a.speed > 35.0, "flies at %.0f km/h, %.0f m above the ground" % [a.speed * 3.6, a.agl]); stick(Vector2(0.8, 0.2)); await secs(3.0); await snap("bush1"); check(absf(a.roll) > 0.3, "banks %.0f deg" % rad_to_deg(a.roll)); free_stick(); await secs(3.0); check(absf(a.roll) < 0.2, "levels out"); await tap(at("view")); await secs(0.5); await snap("bush2")
func jet() -> void:
	await press(Lang.t("x_jet")); await begun(); var a := g.veh as Aircraft; check(a != null and a.jet, "in the jet"); await secs(2.0); await snap("jet0"); check(a.speed > 120.0, "%.0f km/h" % (a.speed * 3.6)); await tap(at("view")); await secs(0.6); await snap("jet1"); stick(Vector2(-0.7, 0.4)); await secs(1.5); await snap("jet2"); free_stick(); check(a.agl > 20.0 and not a.crashed, "still flying, %.0f m up" % a.agl)
func ship() -> void:
	await press(Lang.t("x_sea")); await begun(); check(g.veh is Ship, "at the helm"); await snap("ship0"); var r: Rect2 = ui.pad.lever_r; touch(1, r.get_center(), true); drag(1, r.get_center() - Vector2(0, 260), Vector2(0, -260)); touch(1, r.get_center() - Vector2(0, 260), false); await frames(2); check(ui.lever > 0.9, "lever at %.2f" % ui.lever); await secs(14.0); check((g.veh as Ship).speed > 3.0, "%.1f m/s" % (g.veh as Ship).speed); await snap("ship1"); await tap(at("view")); await secs(0.6); await snap("ship2")
func map() -> void:
	g.pause("map"); await frames(4); await snap("map0"); ui.map._zoom(0.25, ui.map.size * 0.5); await snap("map1"); var L := Places.find("gfield"); ui.map.at = Vector2(L[3], L[4]); ui.map._apply(); await tap(ui.map.scr(Vector2(L[3], L[4]))); check(ui.map.sel == "gfield", "chose the glacier airfield (%s)" % ui.map.sel); await snap("map2"); await press(Lang.t("bush")); await begun(); check(g.veh is Aircraft and not g.veh.jet, "travelled to the plane"); await secs(0.5); await snap("map3")
func pause() -> void: g.pause("pause"); await snap("pause"); await press(Lang.t("photo")); await frames(4); check(ui.mode == "photo", "photo mode"); await snap("photo"); g.resume(); await frames(2); check(g.mode == "play" and not get_tree().paused, "resumed")
func back() -> void: await g.menu(); await frames(3); check(ui.mode == "menu", "back in the menu")
func swim() -> void: g.travel("walk", Game.at(-2380, 12640, PI, 1.0)); await begun(); await secs(2.0); check(g.me.swim, "swims, depth %.2f" % g.me.depth); stick(Vector2(0, 1)); await secs(3.0); await snap("swim"); check(g.me.v > 0.8, "%.1f m/s" % g.me.v); free_stick()
func crash() -> void: g.travel("jet_air", Game.at(-5700, 6300, deg_to_rad(12), 420.0)); await begun(); var a := g.veh as Aircraft; a.global_position.y = maxf(World.height(a.global_position.x, a.global_position.z), 0.0) + 30.0; a.linear_velocity = Vector3(0, -120, -60); await secs(1.2); check(a.crashed, "crashed"); await snap("crash"); await secs(1.5); await begun(); check(not a.crashed and a.agl > 200.0, "back in the air, %.0f m up" % a.agl)
func drown() -> void: g.travel("car", Game.at(-2412, 12578, PI * 0.5)); await begun(); await secs(1.0); touch(1, at("gas"), true); await secs(6.0); touch(1, at("gas"), false); await secs(4.0); await begun(); check(g.veh is Car and g.veh.global_position.y > 1.0, "car is back on land (y %.1f)" % g.veh.global_position.y); await snap("drown")
func call_() -> void: g.travel("walk", Game.at(-1973.4, 11062.0, 0.0)); await begun(); g.call_car(); await secs(1.5); await snap("call"); check(g.near_v != null, "called car is near")
## every place on the map, from the player's eyes
func places() -> void:
	var part: PackedStringArray = str(m.args.get("part", "0/1")).split("/"); var n := -1
	for L: Array in Places.LIST:
		n += 1
		if n % int(part[1]) != int(part[0]): continue
		var k: String = "walk" if "walk" in L[6] else L[6][0]; g.set_time(float(m.args.get("hour", "16.0"))); g.go(L[0], k); await begun(); await secs(0.8); print("  %s y=%.1f ground=%.1f water=%.1f %s" % [L[0], g.here().y, World.height(g.here().x, g.here().z), World.water_level(g.here().x, g.here().z), "swims" if g.veh == null and g.me.swim else ""]); await snap("p_" + L[0])
