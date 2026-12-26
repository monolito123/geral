class_name Fx
extends Node3D
## Dust, powder snow, spray, tyre smoke, rain and the fire of a crash.
const DUST := [Color(0.62, 0.62, 0.64), Color(0.42, 0.36, 0.29), Color(0.30, 0.24, 0.16), Color(0.70, 0.52, 0.34), Color(0.90, 0.93, 0.98)]
var dust: Array[GPUParticles3D] = []; var spray: Array[GPUParticles3D] = []; var burst: GPUParticles3D; var fire: GPUParticles3D; var bits: GPUParticles3D; var rain: MeshInstance3D; var rm: ShaderMaterial; var _moved := Vector3.ZERO; var _p := Vector3.ZERO; var _snow := 0.0; var _surf := 0; var _low := false

func setup(q: int) -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; _low = q == 0
	for i in 2: dust.append(_puffs([18, 30, 48, 64][q], 1.7, 0.45, 2.6, 0.55)); spray.append(_puffs([24, 40, 70, 100][q], 1.15, 0.5, 2.4, 1.0))
	burst = _puffs([30, 40, 60, 80][q], 3.4, 2.2, 9.0, 0.45, true); fire = _puffs([14, 18, 26, 34][q], 1.0, 1.6, 4.5, 0.7, true); (fire.draw_pass_1 as QuadMesh).material.set_shader_parameter("glow", 0.9)
	bits = GPUParticles3D.new(); var bm := ParticleProcessMaterial.new(); bm.direction = Vector3.UP; bm.spread = 70.0; bm.initial_velocity_min = 9.0; bm.initial_velocity_max = 26.0; bm.gravity = Vector3(0, -9.8, 0); bm.angular_velocity_min = -420.0; bm.angular_velocity_max = 420.0; bm.angle_max = 360.0; bm.particle_flag_align_y = true; bm.scale_min = 0.25; bm.scale_max = 1.0; bm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; bm.emission_sphere_radius = 1.2
	var box := BoxMesh.new(); box.size = Vector3(0.55, 0.05, 0.38); var dm := StandardMaterial3D.new(); dm.albedo_color = Color(0.09, 0.09, 0.10); dm.metallic = 0.4; dm.roughness = 0.5; box.material = dm; bits.process_material = bm; bits.draw_pass_1 = box; bits.amount = [16, 24, 36, 48][q]; bits.lifetime = 3.0; bits.one_shot = true; bits.explosiveness = 1.0; bits.emitting = false; bits.local_coords = false; bits.visibility_aabb = AABB(Vector3(-90, -40, -90), Vector3(180, 100, 180)); bits.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(bits)
	rm = ShaderMaterial.new(); rm.shader = load("res://shaders/rain.gdshader"); rain = MeshInstance3D.new(); rain.mesh = _drops([700, 1500, 3000, 5000][q]); _flakes = _drops([1600, 3600, 7500, 12000][q]); _wet = rain.mesh; rain.material_override = rm; rain.visible = false; rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; rain.custom_aabb = AABB(Vector3(-3e4, -3e4, -3e4), Vector3(6e4, 6e4, 6e4)); add_child(rain)

func _puffs(n: int, life: float, s0: float, s1: float, dense: float, once := false) -> GPUParticles3D:
	var p := GPUParticles3D.new(); var m := ParticleProcessMaterial.new(); m.direction = Vector3(0, 1, 0); m.spread = 32.0; m.initial_velocity_min = 0.6; m.initial_velocity_max = 1.9; m.gravity = Vector3(0, -0.25, 0); m.damping_min = 0.6; m.damping_max = 1.4; m.angle_min = -180.0; m.angle_max = 180.0; m.scale_min = s1 * 0.7; m.scale_max = s1 * 1.25; m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; m.emission_sphere_radius = 0.22
	var c := Curve.new(); c.add_point(Vector2(0, s0 / s1)); c.add_point(Vector2(0.35, 0.68)); c.add_point(Vector2(1, 1)); var ct := CurveTexture.new(); ct.curve = c; ct.width = 64; m.scale_curve = ct; var g := Gradient.new(); g.offsets = PackedFloat32Array([0.0, 0.08, 0.35, 1.0]); g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.34), Color(1, 1, 1, 0)]); var gt := GradientTexture1D.new(); gt.gradient = g; gt.width = 64; m.color_ramp = gt
	var qm := QuadMesh.new(); qm.size = Vector2(1, 1); var sm := ShaderMaterial.new(); sm.shader = load("res://shaders/puff.gdshader"); sm.set_shader_parameter("dense", dense); qm.material = sm; p.process_material = m; p.draw_pass_1 = qm; p.amount = n; p.lifetime = life; p.randomness = 0.4; p.local_coords = false; p.emitting = false; p.one_shot = once; p.explosiveness = 0.85 if once else 0.0; p.fixed_fps = 0; p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; p.visibility_aabb = AABB(Vector3(-60, -20, -60), Vector3(120, 60, 120)); p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(p); return p
func _mat(p: GPUParticles3D) -> ShaderMaterial: return (p.draw_pass_1 as QuadMesh).material
## no rain falls inside the vehicle one sits in
func shelter(v: Vehicle) -> void:
	if v == null: rm.set_shader_parameter("hold_b", Vector3.ZERO); rm.set_shader_parameter("hold_a", Vector3.ZERO); return
	rm.set_shader_parameter("hold", Projection(v.get_global_transform_interpolated().affine_inverse())); rm.set_shader_parameter("hold_a", v.cab.position); rm.set_shader_parameter("hold_b", v.cab.end)

const FALL := Vector3(1.4, -8.8, 0.6); const DRIFT := Vector3(4.6, -1.9, 2.1)      # rain, driven snow
var _flakes: ArrayMesh; var _wet: ArrayMesh
func freeze(on: bool) -> void: _snow = 1.0 if on else 0.0; rain.mesh = _flakes if on else _wet; rm.set_shader_parameter("snow", _snow)

func _drops(n: int) -> ArrayMesh:
	var r := RandomNumberGenerator.new(); r.seed = 3; var V := PackedVector3Array(); var W := PackedVector2Array(); var U := PackedVector2Array(); var I := PackedInt32Array()
	for i in n:
		var s := Vector3(r.randf(), r.randf(), r.randf())
		for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]: V.append(Vector3(c.x, c.y, s.x)); W.append(Vector2(s.y, s.z)); U.append(c * 0.5 + Vector2(0.5, 0.5))
		I.append_array([i * 4, i * 4 + 1, i * 4 + 2, i * 4, i * 4 + 2, i * 4 + 3])
	var a := []; a.resize(Mesh.ARRAY_MAX); a[Mesh.ARRAY_VERTEX] = V; a[Mesh.ARRAY_TEX_UV2] = W; a[Mesh.ARRAY_TEX_UV] = U; a[Mesh.ARRAY_INDEX] = I; var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a); return m

func _on(p: GPUParticles3D, k: float, at: Vector3, v: Vector3, col: Color, plane: Vector4) -> void:
	p.emitting = k > 0.02
	if k <= 0.02: return
	p.amount_ratio = clampf(k, 0.05, 1.0); p.global_position = at; var m: ParticleProcessMaterial = p.process_material; m.color = Color(col.r, col.g, col.b, col.a * clampf(0.35 + k, 0.0, 1.0)); m.direction = v.normalized() if v.length() > 0.1 else Vector3.UP; m.initial_velocity_min = v.length() * 0.6; m.initial_velocity_max = v.length() * 1.3; _mat(p).set_shader_parameter("floor_", plane)

func boom(at: Vector3, sea: bool, hard := true) -> void:
	if hard: bits.global_position = at + Vector3.UP; bits.restart()
	for p: GPUParticles3D in [burst, fire]:
		if sea and p == fire: continue
		var m: ParticleProcessMaterial = p.process_material; m.initial_velocity_min = 3.0; m.initial_velocity_max = 13.0; m.spread = 75.0; m.emission_sphere_radius = 1.5; m.gravity = Vector3(0, 1.2 if not sea else -6.0, 0); m.color = Color(0.9, 0.95, 1.0, 0.9) if sea else (Color(1.0, 0.36, 0.07, 1.0) if p == fire else Color(0.075, 0.07, 0.065, 1.0)); _mat(p).set_shader_parameter("floor_", Vector4(0, 1, 0, -10000)); p.global_position = at + Vector3.UP; p.restart()

func update(g: Game, dt: float) -> void:
	var s: SkySystem = g.w.sky; var c := g.cam.global_position; var play := g.mode == "play"; var k := [0.0, 0.0]; var w := [0.0, 0.0]
	# rain or snow
	var am := smoothstep(0.35, 0.95, s.wetness) * s.storm; rain.visible = am > 0.02 and c.y < 3200.0
	if rain.visible:
		var v := (c - _p) / maxf(dt, 0.001) if dt > 0.0 else Vector3.ZERO; if v.length() > 400.0: v = Vector3.ZERO
		if (s.flurry > 0.5) != (_snow > 0.5): freeze(s.flurry > 0.5)
		var f := FALL if _snow < 0.5 else DRIFT; _moved += f * dt; _moved = _moved.posmod(16.0 * 20.0); rm.set_shader_parameter("eye", c); rm.set_shader_parameter("moved", _moved); rm.set_shader_parameter("fall", f); rm.set_shader_parameter("speed", v); rm.set_shader_parameter("snow", _snow); rm.set_shader_parameter("amount", am); shelter(g.veh)
	_p = c
	if play and g.veh is Car:
		var a := g.veh as Car; var X := a.get_global_transform_interpolated(); var sp := a.linear_velocity.length(); var sf := a._surf; var n := X.basis.y; var o := X.origin; var pl := Vector4(n.x, n.y, n.z, n.dot(o)); var loose: float = [0.0, 0.55, 0.32, 1.0, 1.0][sf]; var fast := smoothstep(4.0, 24.0, sp) + smoothstep(2.0, 6.0, sp) * a.skid * 0.6; var wet_ := s.wetness; var deep := World.water_level(o.x, o.z) - o.y
		for i in 2:
			var q := X * Vector3(-0.82 if i == 0 else 0.82, 0.12, 1.75); var back := -a.linear_velocity * 0.22 + n * (0.8 + sp * 0.045)
			if deep > 0.05: w[i] = smoothstep(1.0, 9.0, sp); _on(spray[i], w[i], X * Vector3(-0.9 if i == 0 else 0.9, 0.0, -1.2) + Vector3.UP * maxf(deep, 0.0), Vector3(0, 2.2 + sp * 0.18, 0) + X.basis.x * (-1.5 if i == 0 else 1.5) - a.linear_velocity * 0.1, Color(0.92, 0.96, 1.0, 0.8), Vector4(0, 1, 0, -10000))
			elif sf > 0 and a.air < 0.05: k[i] = clampf(loose * fast, 0.0, 1.0) * (1.0 - wet_ * 0.85 if sf < 4 else 1.0); _on(dust[i], k[i], q, back, Color(DUST[sf], 0.75 if sf >= 3 else 0.5), pl)
			elif sf == 0 and a.air < 0.05: var sm := smoothstep(0.55, 1.0, a.skid) * smoothstep(4.0, 10.0, sp); k[i] = maxf(sm, wet_ * smoothstep(8.0, 28.0, sp) * 0.7); _on(dust[i], k[i], q, back * 0.7, Color(0.80, 0.82, 0.85, 0.28 if sm < 0.1 else 0.45), pl)
	elif play and g.veh is Ship:
		var a := g.veh as Ship; var X := a.get_global_transform_interpolated(); var sp := absf(a.speed); var kk := smoothstep(2.5, 8.8, sp) * signf(maxf(a.speed, 0.0))
		for i in 2: var sg := -1.0 if i == 0 else 1.0; w[i] = kk; _on(spray[i], kk, X * Vector3(sg * 1.3, 0.35, -14.5), X.basis.x * sg * (2.4 + sp * 0.18) + Vector3(0, 1.5 + sp * 0.16, 0) + a.linear_velocity * 0.35, Color(0.93, 0.97, 1.0, 0.75), Vector4(0, 1, 0, -10000))
	elif play and g.veh == null and g.me.visible and (g.me.swim or g.me.depth > 0.15): var m := g.me; var kk := clampf(m.v / 3.0, 0.0, 0.7); w[0] = kk; _on(spray[0], kk, m.global_position + Vector3(0, m.depth + 0.05, 0), Vector3(0, 1.1, 0) + m.velocity * 0.4, Color(0.92, 0.96, 1.0, 0.4), Vector4(0, 1, 0, -10000))
	for i in 2:
		if k[i] <= 0.02: dust[i].emitting = false
		if w[i] <= 0.02: spray[i].emitting = false
