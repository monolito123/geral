class_name Sound
extends Node
## All that is heard. Loops are mixed by speed, height and place; short sounds go through a small pool of players.
const LOOPS := ["car_lo", "car_mid", "car_hi", "prop", "jet", "burner", "diesel", "tyre", "gravel", "skid", "wash", "wind", "sea", "breeze", "rain", "city", "birds", "crickets"]
const OWN := 11                                # the first of them belong to the vehicle, the others to the world
var g: Game; var loop := {}; var want := {}; var now := {}; var shots := {}; var pool: Array[AudioStreamPlayer] = []; var lp: Array[AudioEffectLowPassFilter] = []
var near_sea := 0.0; var town := 0.0; var wood := 0.0; var green := 0.0; var _t := 0.0; var _steps := 0; var _v := Vector3.ZERO; var _veh: Vehicle; var _swim := false; var _half := false; var _clap := 6.0; var _late := -1.0; var _air := 0.0; var _deep := false

func setup(game: Game) -> void:
	g = game; process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 2:
		if AudioServer.bus_count < i + 2: AudioServer.add_bus(); AudioServer.set_bus_name(i + 1, ["Vehicle", "World"][i]); AudioServer.add_bus_effect(i + 1, AudioEffectLowPassFilter.new())
		lp.append(AudioServer.get_bus_effect(i + 1, 0)); lp[i].cutoff_hz = 20000.0
	if AudioServer.get_bus_effect_count(0) == 0: AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())
	volume(g.cfg.sound)
	for n: String in LOOPS:
		var s := stream(n); s.loop = true; var p := AudioStreamPlayer.new(); p.stream = s; p.bus = "Vehicle" if LOOPS.find(n) < OWN else "World"; p.volume_db = -80.0; add_child(p); loop[n] = p; now[n] = 0.0; want[n] = 0.0
	for n: String in ["crash", "splash", "stroke0", "stroke1", "horn_car", "horn_ship", "click", "door", "thunder"]: shots[n] = stream(n)
	for k: String in ["hard", "soil", "sand", "snow"]:
		for i in 4: shots["step_%s%d" % [k, i]] = stream("step_%s%d" % [k, i])
	for i in 8: var p := AudioStreamPlayer.new(); add_child(p); pool.append(p)
	for i in 6:                                                                   # engine and tyres of the three nearest cars
		var s := stream("car_mid" if i % 2 == 0 else "tyre"); s.loop = true; _others.append(_at(s))
	_toot = _at(shots.horn_car); g.w.traffic.horn = func(p: Vector3) -> void: if not _toot.playing: _toot.global_position = p + Vector3.UP; _toot.pitch_scale = randf_range(0.84, 1.12); _toot.volume_db = -2.0; _toot.play()
var _others: Array[AudioStreamPlayer3D] = []; var _toot: AudioStreamPlayer3D; var _who: Array = [null, null, null]; var _cam := Vector3.ZERO
func _at(s: AudioStream) -> AudioStreamPlayer3D: var p := AudioStreamPlayer3D.new(); p.stream = s; p.bus = "World"; p.unit_size = 5.5; p.max_distance = 120.0; p.attenuation_filter_cutoff_hz = 20500.0; p.volume_db = -60.0; p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; g.w.add_child(p); return p
## passing cars, with the change of pitch as they go by
func _traffic(p: Vector3, dt: float, live: bool) -> void:
	var L: Array = g.w.traffic.loudest(p, 3) if live and g.mode in ["play", "photo"] else []; var cv := (p - _cam) / maxf(dt, 0.001); _cam = p; if cv.length() > 120.0: cv = Vector3.ZERO
	for i in 3: if _who[i] != null and not L.has(_who[i]): _who[i] = null
	for a: Traffic.Auto in L: if not _who.has(a) and _who.has(null): _who[_who.find(null)] = a
	for i in 3:
		var a: Traffic.Auto = _who[i]; var e := _others[i * 2]; var t := _others[i * 2 + 1]
		if a == null:
			for q: AudioStreamPlayer3D in [e, t]: q.volume_db = move_toward(q.volume_db, -60.0, dt * 90.0); if q.playing and q.volume_db < -55.0: q.stop()
			continue
		var d := a.f + Vector3.UP * 0.6 - p; var vr := (a.fwd * a.v - cv).dot(d.normalized()); var k := clampf(343.0 / (343.0 + vr), 0.82, 1.2); var big := 0.72 if a.kind > 4 else 1.0; e.global_position = p + d; t.global_position = p + d
		_ease(e, 0.16 + 0.26 * clampf(a.v / 14.0, 0.0, 1.0), dt); _ease(t, 0.75 * clampf(a.v / 18.0, 0.0, 1.0), dt); e.pitch_scale = clampf((0.42 + fposmod(a.v, 9.0) / 22.0 + a.v / 60.0) * k * big, 0.3, 1.6); t.pitch_scale = clampf((0.7 + a.v / 60.0) * k, 0.4, 1.6)
func _ease(q: AudioStreamPlayer3D, vol: float, dt: float) -> void:
	q.volume_db = lerpf(q.volume_db, linear_to_db(maxf(vol, 0.0012)), 1.0 - exp(-dt * 5.0)); if not q.playing: q.play(randf() * q.stream.get_length())
static func stream(n: String) -> AudioStreamOggVorbis: return AudioStreamOggVorbis.load_from_file("res://data/snd/%s.oga" % n)
static func volume(x: float) -> void: AudioServer.set_bus_volume_db(0, linear_to_db(maxf(x * x, 0.0001)))

func shot(n: String, vol := 1.0, pitch := 1.0, bus := "World") -> void:
	if vol < 0.01 or not shots.has(n): return
	var b := pool[0]
	for p in pool:
		if not p.playing: b = p; break
		if p.get_playback_position() > b.get_playback_position(): b = p
	b.stream = shots[n]; b.bus = bus; b.volume_db = linear_to_db(vol); b.pitch_scale = clampf(pitch, 0.2, 3.0); b.play()
func ui() -> void: shot("click", 0.45, 1.0, "Master")
func horn(v: Vehicle) -> void: shot("horn_ship" if v is Ship else "horn_car", 0.75, 1.0, "Vehicle")
func crash(x: float) -> void: shot("crash", clampf(x, 0.1, 1.0), randf_range(0.85, 1.12), "Master"); if x > 0.25 and OS.has_feature("mobile"): Input.vibrate_handheld(int(60 + 120 * clampf(x, 0.0, 1.0)))
func start(v: Vehicle) -> void: _veh = v; _v = v.linear_velocity; if not v is Ship: shot("door", 0.6, 0.9 if v is Car else 1.15)
func stop() -> void:
	if not _veh is Ship: shot("door", 0.6)
	_veh = null

## what is around the listener, looked up three times a second
func _place(p: Vector3) -> void:
	var gy := maxf(World.base_height(p.x, p.z), World.water_level(p.x, p.z)); var h := p.y - gy; var low := 1.0 - smoothstep(12.0, 190.0, h); var a := 0.0
	for k: Array in [[25.0, 0.30], [80.0, 0.32], [200.0, 0.26], [450.0, 0.12]]:
		var c := 0
		for i in 6: var u := i * TAU / 6.0; if World.base_height(p.x + cos(u) * k[0], p.z + sin(u) * k[0]) < 0.0: c += 1
		a += k[1] * c / 6.0
	near_sea = a * (0.30 + 0.70 * g.w.ocean.exposure(p.x, p.z)) * low; var d := Vector2(maxf(maxf(-3720.0 - p.x, p.x + 250.0), 0.0), maxf(maxf(9760.0 - p.z, p.z - 12500.0), 0.0)).length(); town = (1.0 - smoothstep(0.0, 420.0, d)) * (1.0 - smoothstep(60.0, 700.0, h))
	var snow := World.snow(p.x, p.z); var hush := (1.0 - smoothstep(0.1, 0.5, snow)) * (1.0 - smoothstep(20.0, 110.0, h)); wood = World.forest(p.x, p.z) * hush; green = maxf(World.meadow(p.x, p.z) * 0.6, 0.35 if town > 0.9 else 0.0) * hush

func update(dt: float) -> void:
	if g.w == null: return
	var p := g.cam.global_position; _t -= dt
	if _t < 0.0: _t = 0.35; _place(p)
	for n: String in LOOPS: want[n] = 0.0
	var s: SkySystem = g.w.sky; var live: bool = not get_tree().paused; var dry := 1.0 - 0.8 * s.wetness; var up := clampf(p.y / 2400.0, 0.0, 1.0); var closed := g.inside and g.veh != null
	want.sea = 0.85 * near_sea; want.city = 0.75 * town * (1.0 - 0.55 * s.dark); want.birds = clampf(wood * 0.95 + green * 0.7, 0.0, 0.85) * smoothstep(0.0, 0.5, 1.0 - s.dark) * dry; want.crickets = 0.32 * clampf(wood + green * 1.4, 0.0, 1.0) * s.dark * dry
	want.breeze = (0.22 + 0.5 * up + 0.35 * wood) * (1.0 + 1.2 * s.storm) * (1.0 - 0.6 * town); want.rain = 0.55 * smoothstep(0.35, 0.95, s.wetness) * s.storm; _mix("breeze", 0.0, 0.85 + 0.35 * up + 0.2 * s.storm)
	_traffic(p, dt, live)
	if s.storm > 0.55 and live:
		_clap -= dt
		if _clap < 0.0: _clap = randf_range(9.0, 26.0); _late = randf_range(0.4, 3.6); s.flash = randf_range(0.6, 1.0)
		if _late > 0.0:
			_late -= dt
			if _late <= 0.0: shot("thunder", randf_range(0.45, 0.95), randf_range(0.75, 1.15))
	if g.mode in ["play", "pause", "photo", "map"]:
		if g.veh != null: _vehicle(g.veh, dt, live)
		elif g.me.visible: _foot(g.me)
	var cut := 20000.0 if not closed else (1900.0 if g.veh is Car else (2600.0 if g.veh is Aircraft else 5000.0)); lp[0].cutoff_hz = lerpf(lp[0].cutoff_hz, cut, 1.0 - exp(-dt * 8.0)); lp[1].cutoff_hz = lerpf(lp[1].cutoff_hz, 20000.0 if not closed else 700.0, 1.0 - exp(-dt * 8.0))
	for n: String in LOOPS:
		var own := LOOPS.find(n) < OWN; var x: float = want[n] * (1.0 if live or not own else 0.0) * (0.45 if closed and not own else 1.0); now[n] = lerpf(now[n], x, 1.0 - exp(-dt * (9.0 if own else 1.6))); var q: AudioStreamPlayer = loop[n]; var on: bool = now[n] > 0.004
		if on:
			q.volume_db = linear_to_db(now[n]); q.stream_paused = false
			if not q.playing: q.play(randf() * q.stream.get_length())
		elif q.playing: q.stream_paused = true

func _mix(n: String, vol: float, pitch: float) -> void:
	if vol > 0.0: want[n] = vol
	var q: AudioStreamPlayer = loop[n]; q.pitch_scale = clampf(pitch, 0.25, 2.5)

func _vehicle(v: Vehicle, dt: float, live: bool) -> void:
	var sp := v.linear_velocity.length(); var hit := (v.linear_velocity - _v).length(); _v = v.linear_velocity
	if hit > 2.6 and live and not g.busy and dt < 0.09 and not (v is Aircraft and (v as Aircraft).crashed): crash(clampf(hit / 11.0, 0.12, 1.0))
	var wind := clampf(sp / (62.0 if v is Car else (95.0 if v is Aircraft and not (v as Aircraft).jet else (260.0 if v is Aircraft else 60.0))), 0.0, 1.0); _mix("wind", 0.62 * wind * wind * (0.6 if g.inside else 1.0) + 0.001, 0.7 + 0.75 * wind)
	if v is Car:
		var c := v as Car; var r := c.rpm; var load_ := 0.42 + 0.58 * maxf(c.throttle, c.brake if c._rev else 0.0); var a := 1.0 - smoothstep(1700.0, 2900.0, r); var b := smoothstep(1700.0, 2900.0, r) * (1.0 - smoothstep(3900.0, 5400.0, r)); var h := smoothstep(3900.0, 5400.0, r)
		_mix("car_lo", a * load_ * 0.42 + 0.001, r / 1500.0); _mix("car_mid", b * load_ * 0.40 + 0.001, r / 3200.0); _mix("car_hi", h * load_ * 0.40 + 0.001, r / 5800.0); var on := 1.0 if c.air < 0.05 else 0.0; var soft := c._surf > 0; _mix("tyre", (0.0 if soft else 0.55) * clampf(sp / 38.0, 0.0, 1.0) * on + 0.001, 0.75 + sp / 80.0); _mix("gravel", ([0.0, 0.55, 0.30, 0.38, 0.30][c._surf]) * clampf(sp / 16.0, 0.0, 1.0) * on + 0.001, 0.8 + sp / 90.0); _mix("skid", (0.5 if not soft else 0.0) * smoothstep(0.30, 0.95, c.skid) * smoothstep(3.0, 9.0, sp) + 0.001, 0.85 + 0.15 * c.skid)
		var deep := World.water_level(v.global_position.x, v.global_position.z) - v.global_position.y > 0.45; if deep and not _deep and sp > 2.0: shot("splash", clampf(sp / 12.0, 0.3, 1.0), 0.9)
		_deep = deep; if deep: _mix("wash", 0.4 * clampf(sp / 8.0, 0.0, 1.0) + 0.001, 1.2)
	elif v is Ship:
		var s := v as Ship; var e := absf(s.engine); _mix("diesel", 0.30 + 0.34 * e, 0.62 + 0.55 * e); _mix("wash", 0.62 * clampf(absf(s.speed) / 8.5, 0.0, 1.0) + 0.001, 0.8 + absf(s.speed) / 30.0)
	else:
		var a := v as Aircraft; if a.on_ground: _mix("tyre", 0.4 * clampf(sp / 50.0, 0.0, 1.0) + 0.001, 0.7 + sp / 120.0)
		if a.jet: _mix("jet", (0.20 + 0.55 * a.engine) * (0.75 if g.inside else 1.0) if a.engine > 0.01 else 0.12, 0.55 + 0.55 * a.engine); _mix("burner", 0.70 * clampf((a.engine - 0.9) * 10.0, 0.0, 1.0) + 0.001, 0.9 + 0.15 * a.engine)
		else: _mix("prop", smoothstep(0.02, 0.22, a._spin / 45.0) * (0.30 + 0.42 * a.engine) + 0.001, clampf(a._spin / 40.0, 0.25, 1.2))

func _foot(m: Walker) -> void:
	if m.swim and not _swim: shot("splash", 0.55, 1.1)
	_swim = m.swim
	var half := m._ph > 0.5
	if m.swim and half != _half: shot("stroke%d" % int(half), 0.25 + 0.3 * clampf(m.v / 1.5, 0.0, 1.0), randf_range(0.9, 1.1))
	_half = half
	if m.stepped != _steps or (_air > 0.45 and m.air == 0.0):
		var land := _air > 0.45 and m.air == 0.0; _steps = m.stepped; var hard := g.w.structure_below(m.global_position + Vector3(0, 0.3, 0)) as bool; var k: String = "hard" if hard else ["hard", "soil", "soil", "sand", "snow"][m.surf]; var vol := lerpf(0.16, 0.5, clampf(m.v / 6.0, 0.0, 1.0)) + (0.35 if land else 0.0)
		if m.depth > 0.10: shot("stroke%d" % (randi() % 2), vol * 0.9, randf_range(1.3, 1.6))
		else: shot("step_%s%d" % [k, randi() % 4], vol, randf_range(0.92, 1.08) * (0.85 if land else 1.0))
	_air = m.air; if m.air > 0.8: _mix("wind", clampf((m.air - 0.8) * 0.3, 0.0, 0.5), 1.0)
