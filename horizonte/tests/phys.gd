extends Node3D
## Physics checks without a screen: godot --headless --fixed-fps 60 --path . -- --test=car|bush|jet|ship[,…]
class FakeSky:
	var wetness := 0.0
	var dark := 0.0
	var mist := 0.0
	var time := 12.0
var sky := FakeSky.new(); var scatter: Scatter; var ground := Ground.new(); var ocean := Ocean.new(); var city := City.new(); var roads := Roads.new(); var sites := Sites.new(); var v: Vehicle; var log_every := 60; var n := 0; var crashes := 0
func crashed(_v: Vehicle) -> void: crashes += 1; print("   CRASH at t=%.1f pos=%s v=%.1f" % [n / 60.0, _v.global_position.round(), _v.linear_velocity.length()])
func structure_below(p: Vector3) -> bool: return not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 30.0, 2)).is_empty()
func setup(which: String) -> void:
	get_viewport().disable_3d = true; Vehicle.game = self; await World.load_all(false); add_child(ground); ocean.setup(0); add_child(ocean); scatter = Scatter.new(); scatter._paved = World.gray("res://data/world/paved.webp").get_data(); Surf.load_all(true); add_child(city); city.setup(0, null); add_child(roads); roads.setup(0); add_child(sites); sites.setup(0); await get_tree().physics_frame
	for t in which.split(","): print("== ", t); await call("t_" + t)
	get_tree().quit()
func put(veh: Vehicle, p: Vector3, heading: float) -> void: v = veh; add_child(v); ground.update(p, true); roads.update(p, true); await get_tree().physics_frame; v.place(Transform3D(Basis(Vector3.UP, -deg_to_rad(heading)), p)); v.enter(); n = 0
func step(sec: float, say := 1.0, f := Callable()) -> void:
	for i in int(sec * 60.0):
		if f.is_valid(): f.call()
		ground.update(v.global_position); roads.update(v.global_position); ocean.update(v.global_position, 1.0 / 60.0); await get_tree().physics_frame; n += 1
		if say > 0.0 and n % int(say * 60.0) == 0: tell()
func tell() -> void:
	var p := v.global_position; var s := "  t=%5.1f pos=(%.0f, %.1f, %.0f) v=%.1f km/h hdg=%.0f" % [n / 60.0, p.x, p.y, p.z, v.linear_velocity.length() * 3.6, fposmod(rad_to_deg(atan2(-v.global_basis.z.x, v.global_basis.z.z)), 360.0)]
	if v is Car: s += " surf=%d gear=%d rpm=%.0f slip=%.2f up=%.2f x=%.3f/%.3f" % [v._surf, v.gear, v.rpm, v.slip, v.global_basis.y.y, v.wheels[0].x, v.wheels[2].x]
	elif v is Aircraft: s += " agl=%.1f climb=%.1f pitch=%.1f roll=%.1f a=%.1f n=%.2f gnd=%s" % [v.agl, v.climb, rad_to_deg(v.pitch), rad_to_deg(v.roll), rad_to_deg(v.alpha), v.load_f, v.on_ground]
	elif v is Ship: s += " eng=%.2f up=%.3f yaw=%.3f" % [v.engine, v.global_basis.y.y, v.angular_velocity.y]
	print(s)
func t_car() -> void:
	await put(Car.new(0), Vector3(906, 9.3, 12300), 0.0); print(" rest"); await step(2.0); print(" full throttle on the runway"); v.throttle = 1.0; await step(12.0, 2.0); var x0: float = v.global_position.x; print(" drift from the line %.2f m" % (x0 - 906)); print(" braking"); v.throttle = 0.0; v.brake = 1.0; var z0: float = v.global_position.z; await step(5.0); print(" stopping distance %.0f m" % absf(v.global_position.z - z0)); v.brake = 0.0
	print(" circle at part throttle"); v.steer = 1.0; await step(10.0, 2.0, func() -> void: v.throttle = clampf((14.0 - v.linear_velocity.length()) * 0.3, 0.0, 1.0)); v.steer = 0.0; v.throttle = 0.0; v.brake = 1.0; await step(3.0, 3.0); v.brake = 0.0; print(" hand brake turn"); v.throttle = 1.0; await step(4.0, 4.0); v.steer = 1.0; v.hand = true; v.throttle = 0.0; await step(2.0, 1.0); v.hand = false; v.steer = 0.0; await step(2.0, 2.0); v.queue_free()
	print(" kerb and slope"); await put(Car.new(1), Vector3(-1984, 9.4, 11010), 90.0); v.throttle = 0.4; await step(4.0, 1.0); v.queue_free(); await put(Car.new(1), Vector3(-9000, World.height(-9000, 8000) + 0.3, 8000), 200.0); await step(3.0, 1.0); print(" slope %.0f%%" % (100.0 * sqrt(1.0 / pow(World.normal(-9000, 8000).y, 2.0) - 1.0))); v.queue_free()
func t_bush() -> void:
	await put(Aircraft.new("bush", 0), Vector3(906, 9.35, 12300), 0.0); await step(1.0); v.power = 1.0; print(" take-off"); await step(10.0, 2.0); v.stick.y = 0.6; await step(8.0, 1.0); v.stick.y = 0.0; print(" level, hands off"); await step(10.0, 2.0); print(" half right stick"); v.stick.x = 0.5; await step(6.0, 2.0); v.stick.x = 0.0; await step(4.0, 2.0); print(" full stick"); v.stick = Vector2(-1, 0.3); await step(6.0, 2.0); v.stick = Vector2.ZERO; await step(4.0, 2.0); print(" no power, stick held back"); v.power = 0.0; v.stick.y = 1.0; await step(14.0, 2.0); v.queue_free()
	print(" landing"); await put(Aircraft.new("bush", 0), Vector3(906, 60, 13100), 0.0); v.launch(Transform3D(Basis.IDENTITY, Vector3(906, 60, 13100)), 38.0); v.power = 0.12; v.flap_want = 1.0; await step(22.0, 2.0, func() -> void: v.power = clampf((36.0 - v.ias) * 0.15 + 0.12, 0.0, 1.0) if v.agl > 3.0 else 0.0; v.stick.y = clampf((-3.2 if v.agl > 9.0 else -0.35 - v.agl * 0.25) / maxf(v.ias, 20.0) / 0.42, -1.0, 1.0); v.brake = 1.0 if v.on_ground and v.ias < 28.0 else 0.0); v.queue_free()
	print(" expert mode: stall and loop"); await put(Aircraft.new("bush", 0), Vector3(0, 900, 11000), 0.0); v.assist = false; v.launch(Transform3D(Basis.IDENTITY, Vector3(0, 900, 11000)), 65.0); v.power = 1.0; v.stick.y = 1.0; await step(9.0, 1.0); v.stick.y = 0.0; await step(3.0, 1.0); v.queue_free()
func t_jet() -> void:
	await put(Aircraft.new("jet", 0), Vector3(906, 9.35, 12300), 0.0); await step(1.0); v.power = 1.0; print(" take-off"); await step(7.5, 1.0); v.stick.y = 0.5; await step(3.0, 1.0); v.gear_want = 0.0; await step(4.0, 1.0); v.stick.y = 0.0; v.power = 0.8; print(" level"); await step(10.0, 2.0); print(" turn"); v.stick = Vector2(1.0, 0.0); await step(8.0, 1.0); v.stick = Vector2.ZERO; await step(4.0, 1.0); v.queue_free()
func t_ship() -> void:
	await put(Ship.new(0), Vector3(-2500, 0.0, 13200), 90.0); print(" at rest"); await step(10.0, 2.0); v.power = 1.0; print(" ahead"); await step(40.0, 8.0); print(" hard to starboard"); v.rudder = 1.0; await step(30.0, 6.0); v.rudder = 0.0; v.power = -1.0; print(" astern"); await step(20.0, 5.0); v.queue_free()
