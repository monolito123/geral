class_name SkySystem
extends Node3D
## Sun, moon, atmosphere tables, volumetric clouds and exposure. All GPU work runs on the main rendering device.

const F16 := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
const SUN_E := 1.0
var time := 10.5                                   # hours
var day_speed := 0.0                               # game hours per real second
var coverage := 0.42
var haze := 1.0
var storm := 0.0
var cirrus := 0.55
var mist := 0.0
var flurry := 0.0                              # 1 where the rain falls as snow
var wetness := 0.0
var cloud_res := 768
var tiles_per_frame := 2
var sun := DirectionalLight3D.new()
var env := Environment.new()
var we := WorldEnvironment.new()
var sky_mat := ShaderMaterial.new()
var exposure := 1.0; var gain := 1.0; var _adapt := true        # the eye needs a moment after a jump in time, and so does the light map of the sky
var post: Post
var _seen := 0
var _ev := 0.0                                 # stops the light meter adds to the exposure
var _ev_t := 0.0
var shade := 0.0                               # 0 open ground .. 1 deep in a forest or a tunnel; the eye adapts
var dir := Vector3.UP                              # towards the sun
var light_dir := Vector3.UP
var day := 1.0                                     # 0 at night, 1 by day
var dark := 0.0                                    # 1 when lamps are lit
var flash := 0.0                                   # lightning
var closed := 0.0                                  # 1 under an unbroken deck of clouds
var _deck := Vector3.ZERO                          # radiance of that deck seen from below
var _top := 0.0                                    # light falling on it from above
var _hz := 1.0                                     # haze in use
var _floor := 0.0                                  # level of the valley: mist lies on it
var _rd: RenderingDevice
var _t := {}
var _sv := {}
var _sc := {}
var _tr: PackedByteArray
var _drift := Vector2.ZERO
var _tile := 0
var _cur := 0                                      # map being shown as "b"; the next one is being drawn
var _cam_at := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _max_at := [4.0, 4.0, 4.0]                  # brightest value each cloud map can hold
var _start := 0.0
var _period := 1.0
var _wrap := []
var _amb := Vector3.ZERO
var _gnd := Vector3.ZERO

func setup(quality: int) -> void:
	cloud_res = [640, 1024, 1536, 2048][quality]; tiles_per_frame = [1, 1, 2, 2][quality]
	_rd = RenderingServer.get_rendering_device(); _tr = World.bytes("res://data/sky/transmittance.bin")
	RenderingServer.call_on_render_thread(_init_rd)
	RenderingServer.directional_shadow_atlas_set_size([2048, 2048, 4096, 4096][quality], true); RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][quality])
	sun.shadow_enabled = true; sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if quality > 1 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = [90.0, 140.0, 240.0, 340.0][quality]; sun.directional_shadow_split_1 = 0.055; sun.directional_shadow_split_2 = 0.17; sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = quality > 1; sun.directional_shadow_fade_start = 0.85; sun.directional_shadow_pancake_size = 0.0; sun.shadow_bias = 0.04; sun.shadow_normal_bias = 1.2; sun.light_angular_distance = 0.0; sun.shadow_blur = 1.0; add_child(sun)
	sky_mat.shader = load("res://shaders/sky.gdshader")
	var s := Sky.new(); s.sky_material = sky_mat; s.radiance_size = Sky.RADIANCE_SIZE_128 if quality < 2 else Sky.RADIANCE_SIZE_256; s.process_mode = Sky.PROCESS_MODE_INCREMENTAL if quality < 2 else Sky.PROCESS_MODE_INCREMENTAL
	env.background_mode = Environment.BG_SKY; env.sky = s; env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX; env.fog_enabled = false
	env.glow_enabled = quality > 0; env.glow_intensity = 0.55; env.glow_strength = 1.0; env.glow_bloom = 0.0; env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE; env.glow_hdr_threshold = 1.15; env.glow_hdr_scale = 1.2; env.glow_hdr_luminance_cap = 10.0
	for i in 7: env.set_glow_level(i, [0.0, 0.35, 0.8, 1.0, 0.6, 0.35, 0.0][i])
	env.adjustment_enabled = true; env.adjustment_contrast = 1.06; env.adjustment_saturation = 1.10
	we.environment = env; add_child(we); post = Post.new(); post.full = quality > 1; post.lite = quality == 2; var cm := Compositor.new(); cm.compositor_effects = [post]; we.compositor = cm
	if post.full: var o := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(0.01, 0.01); var dm := ShaderMaterial.new(); dm.shader = load("res://shaders/depth_on.gdshader"); qm.material = dm; o.mesh = qm; o.position = Vector3(0, -900, 0); add_child(o)

func _rdtex(w: int, h: int, fmt := F16, usage := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT, data := []) -> RID:
	var f := RDTextureFormat.new(); f.width = w; f.height = h; f.format = fmt; f.usage_bits = usage
	return _rd.texture_create(f, RDTextureView.new(), data)

func _vol(path: String, n: int, cols: int) -> RID:
	var a := World.webp(path); a.convert(Image.FORMAT_L8); var d := PackedByteArray()
	for i in n: d.append_array(a.get_region(Rect2i((i % cols) * n, (i / cols) * n, n, n)).get_data())
	var f := RDTextureFormat.new(); f.width = n; f.height = n; f.depth = n; f.texture_type = RenderingDevice.TEXTURE_TYPE_3D; f.format = RenderingDevice.DATA_FORMAT_R8_UNORM; f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	return _rd.texture_create(f, RDTextureView.new(), [d])

func _uni(type: int, bind: int, ids: Array) -> RDUniform:
	var u := RDUniform.new(); u.uniform_type = type; u.binding = bind
	for i: RID in ids: u.add_id(i)
	return u

func _init_rd() -> void:
	var smp := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	_t.trans = _rdtex(256, 64, F16, smp, [_tr]); _t.ms = _rdtex(32, 32, F16, smp, [World.bytes("res://data/sky/multiscatter.bin")])
	_t.rad = _rdtex(256, 144); _t.src = _rdtex(256, 144)
	for i in 3: _t["c%d" % i] = _rdtex(cloud_res, cloud_res, RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM); _rd.texture_clear(_t["c%d" % i], Color(0, 0, 0, 1), 0, 1, 0, 1)
	_t.shape = _vol("res://data/sky/cloud_shape.webp", 128, 16); _t.detail = _vol("res://data/sky/cloud_detail.webp", 32, 8)
	var c := RDSamplerState.new(); c.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; c.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; _sv.clamp = _rd.sampler_create(c)
	var r := RDSamplerState.new(); r.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; r.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; r.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT; r.repeat_v = r.repeat_u; r.repeat_w = r.repeat_u; _sv.rep = _rd.sampler_create(r)
	var S := RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE; var I := RenderingDevice.UNIFORM_TYPE_IMAGE
	for n: String in ["skyview", "clouds"]:
		var sf: RDShaderFile = load("res://shaders/%s.glsl" % n); _sc[n] = _rd.shader_create_from_spirv(sf.get_spirv()); _sc[n + "_p"] = _rd.compute_pipeline_create(_sc[n])
	_sc.sky_set = _rd.uniform_set_create([_uni(I, 0, [_t.rad]), _uni(I, 1, [_t.src]), _uni(S, 2, [_sv.clamp, _t.trans]), _uni(S, 3, [_sv.clamp, _t.ms])], _sc.skyview, 0)
	var weather := RenderingServer.texture_get_rd_texture(World.tex[&"cloud_shadow"].get_rid())
	for i in 3: _sc["c%d" % i] = _rd.uniform_set_create([_uni(I, 0, [_t["c%d" % i]]), _uni(S, 1, [_sv.rep, _t.shape]), _uni(S, 2, [_sv.rep, _t.detail]), _uni(S, 3, [_sv.rep, weather]), _uni(S, 4, [_sv.clamp, _t.src]), _uni(S, 5, [_sv.clamp, _t.trans])], _sc.clouds, 0)
	for n: String in ["rad", "src", "c0", "c1", "c2"]:
		var w := Texture2DRD.new(); w.texture_rd_rid = _t[n]; _wrap.append(w)
	sky_mat.set_shader_parameter("sky_rad", _wrap[0]); RenderingServer.global_shader_parameter_set("sky_src", _wrap[1]); _bind_maps()

func _bind_maps() -> void:
	sky_mat.set_shader_parameter("cloud_a", _wrap[2 + (_cur + 2) % 3]); sky_mat.set_shader_parameter("cloud_b", _wrap[2 + _cur])
	sky_mat.set_shader_parameter("cam_a", _cam_at[(_cur + 2) % 3]); sky_mat.set_shader_parameter("cam_b", _cam_at[_cur]); sky_mat.set_shader_parameter("cloud_max", Vector2(_max_at[(_cur + 2) % 3], _max_at[_cur]))

## Colour of sunlight after crossing the air, from the same table the shaders use.
func transmittance(hkm: float, mu: float) -> Vector3:
	var x := clampf((0.5 + 0.5 * signf(mu) * sqrt(absf(mu))) * 255.0, 0, 254.99); var y := clampf(sqrt(clampf(hkm, 0, 100) / 100.0) * 63.0, 0, 62.99); var xi := int(x); var yi := int(y); var fx := x - xi; var fy := y - yi; var o := Vector3.ZERO
	for c in 3:
		var a := lerpf(_tr.decode_half((yi * 256 + xi) * 8 + c * 2), _tr.decode_half((yi * 256 + xi + 1) * 8 + c * 2), fx); var b := lerpf(_tr.decode_half((yi * 256 + 256 + xi) * 8 + c * 2), _tr.decode_half((yi * 256 + 256 + xi + 1) * 8 + c * 2), fx); o[c] = lerpf(a, b, fy)
	return o

static func sun_vector(h: float) -> Vector3:
	var a := (h - 6.0) / 12.0 * PI; var t := deg_to_rad(28.0)
	return Vector3(cos(a), sin(a) * cos(t), sin(a) * sin(t)).normalized()

var _ha: Image; var _hb: Image; var _wt: Image; var _hw := Vector4.ZERO
## share of the sun that reaches a place, past mountains and clouds; the same sums as in atmos.gdshaderinc
func sunlit(p: Vector3) -> float:
	if _ha == null: _ha = World.keep.a; _hb = World.keep.b; _wt = World.keep.w
	var u := (p.x / 8.0 + 2048.5) / 4096.0; var v := (p.z / 8.0 + 2048.5) / 4096.0; var n := _ha.get_width(); var x := clampi(int(u * n), 0, n - 1); var y := clampi(int(v * n), 0, n - 1); var a := _ha.get_pixel(x, y); var b := _hb.get_pixel(x, y).r; var t := (a.r * a.r * _hw.x + a.g * a.g * _hw.y + a.b * a.b * _hw.z + b * b * _hw.w) * 0.7853982; var land := smoothstep(-0.012, 0.012, asin(clampf(light_dir.y, -1.0, 1.0)) - t)
	var q := Vector2(p.x, p.z) + Vector2(light_dir.x, light_dir.z) / maxf(light_dir.y, 0.12) * (3600.0 - p.y); var c := _w_at((q + _drift) / 26000.0).r * 0.72 + _w_at((q + _drift * 1.2) / 7300.0).g * 0.28; return land * (1.0 - lerpf(0.86, 1.0, closed) * smoothstep(1.0 - coverage - 0.10, 1.0 - coverage + 0.16, c))
func _w_at(u: Vector2) -> Color: var n := _wt.get_width(); return _wt.get_pixel(posmod(int(floorf(u.x * n)), n), posmod(int(floorf(u.y * n)), n))
## how far the eye has to open at a place: woods and streets, cloud shadow, the far side of a mountain
func gloom(p: Vector3, fwd: Vector3, open: float) -> float:
	var h := p.y - World.height(p.x, p.z); var near := 1.0 - smoothstep(30.0, 400.0, h); var f := Vector3(fwd.x, 0, fwd.z).normalized(); var s := 0.0
	for d: float in [0.0, 18.0, 45.0, 90.0]: s += sunlit(p + f * d) * 0.25
	var g := p + f * 60.0; var k: Image = World.keep.y; var dim := 1.0 - smoothstep(0.24, 0.62, k.get_pixel(clampi(int((g.x + 16384.0) / 64.0), 0, 511), clampi(int((g.z + 16384.0) / 64.0), 0, 511)).r)   # dark land asks for more
	return maxf(maxf(clampf(1.0 - open, 0.0, 1.0) * 1.15, World.forest(p.x, p.z) * 1.7 * (1.0 - smoothstep(6.0, 22.0, h))), lerpf(1.3, 3.3, dim) * (1.0 - s) * near * day * (1.0 - 0.7 * storm))

var _push := PackedByteArray()
var _bounce := Vector3(0.12, 0.13, 0.08)
## what the land around sends back up: orange in the desert, blinding on snow, grey between houses
func _land(cam: Vector3, dt: float) -> void:
	var c := Vector3.ZERO
	for o: Vector2 in [Vector2.ZERO, Vector2(130, 0), Vector2(-130, 0), Vector2(0, 130), Vector2(0, -130)]: c += World.land_colour(cam.x + o.x, cam.z + o.y) * 0.2
	var town := 1.0 - smoothstep(-40.0, 200.0, maxf(absf(cam.x + 1984.0) - 1720.0, absf(cam.z - 11136.0) - 1360.0)); c = c.lerp(Vector3(0.20, 0.19, 0.175), town * 0.8); _bounce = c if dt <= 0.0 else _bounce.lerp(c, 1.0 - exp(-dt * 0.8))
var _white := 0.0
func update(cam: Vector3, dt: float) -> void:
	_white = smoothstep(0.3, 0.8, World.snow(cam.x, cam.z))
	_land(cam, dt); time = fposmod(time + day_speed * dt, 24.0); dir = sun_vector(time); var hk := maxf(cam.y, 0.0) / 1000.0
	var moon := -dir; day = smoothstep(-0.10, 0.06, dir.y); var use_moon := dir.y < -0.055; light_dir = moon if use_moon else dir
	var T := transmittance(hk, light_dir.y); var E := Vector3.ZERO
	if use_moon: E = T * Vector3(0.55, 0.72, 1.0) * 0.0022 * smoothstep(-0.055, -0.16, dir.y)
	else: E = T * SUN_E * PI * smoothstep(-0.03, 0.012, dir.y)
	# weather in the air: rain fills it with haze, mist lies in the valley and swallows part of the sunlight
	closed = smoothstep(0.55, 0.90, coverage) * (1.0 - smoothstep(2900.0, 4300.0, cam.y)); _hz = haze * (1.0 + 9.0 * closed) + 95.0 * storm * wetness
	if dt <= 0.0 or Engine.get_process_frames() % 12 == 0: flurry = move_toward(flurry, 1.0 if World.snow(cam.x, cam.z) > 0.25 or cam.y > 900.0 else 0.0, 1.0 if dt <= 0.0 else dt * 4.0)
	var thick := maxf(mist, 0.95 * flurry * storm * wetness); _hz += 14.0 * thick; var mx := thick * 0.012; var mh := lerpf(60.0, 300.0, storm)
	if thick > 0.0 and (dt <= 0.0 or Engine.get_process_frames() % 12 == 0):
		var lo := World.height(cam.x, cam.z)
		for i in 8: lo = minf(lo, World.height(cam.x + cos(i * TAU / 8.0) * 350.0, cam.z + sin(i * TAU / 8.0) * 350.0))
		_floor = maxf(lo, 0.0) if dt <= 0.0 else lerpf(_floor, maxf(lo, 0.0), 1.0 - exp(-dt * 12.0 / 6.0))
	E *= lerpf(1.0, 0.25, storm) * exp(-0.6 * mx * mh * exp(-maxf(cam.y - _floor, 0.0) / mh) / maxf(light_dir.y, 0.12)); var m := maxf(maxf(E.x, E.y), maxf(E.z, 1e-6))
	var up := Vector3.UP if absf(light_dir.y) < 0.99 else Vector3.RIGHT; sun.global_transform = Transform3D(Basis.looking_at(-light_dir, up), Vector3.ZERO)
	sun.light_color = Color(E.x / m, E.y / m, E.z / m).linear_to_srgb(); sun.light_energy = m / PI * 1.0; sun.visible = m > 2e-5
	# ambient estimates for the clouds
	var s := clampf(dir.y, 0.0, 1.0); var tw := smoothstep(-0.16, 0.12, dir.y) * lerpf(1.0, 0.22, smoothstep(-0.02, -0.11, dir.y)); _amb = Vector3(0.105, 0.155, 0.26) * Vector3.ONE.lerp(Vector3(0.44, 0.31, 0.32), smoothstep(0.10, -0.03, dir.y)) * (0.18 + 0.82 * sqrt(s)) * tw * 0.72 + Vector3(0.00012, 0.00018, 0.0003); _gnd = _bounce * (E / PI * maxf(light_dir.y, 0.0) + _amb)
	var qt := maxf(absf(cam.x + 1984.0) - 1720.0, absf(cam.z - 11136.0) - 1360.0); var lamps := Vector3(1.0, 0.66, 0.40) * 0.00016 * (1.0 - smoothstep(-0.10, 0.02, dir.y)) * (1.0 - smoothstep(-400.0, 5000.0, qt))      # the city lights its own clouds
	var Tc := transmittance(4.8, light_dir.y) * (SUN_E * smoothstep(-0.06, 0.03, dir.y) if not use_moon else 0.0022 / PI); _top = (Tc.x + Tc.y + Tc.z) / 3.0 * maxf(light_dir.y, 0.0) + (_amb.x + _amb.y + _amb.z) / 3.0; _deck = Vector3(0.97, 1.0, 1.04) * _top * lerpf(0.38, 0.13, storm) + lamps * closed; _gnd += lamps * 1.5
	_drift += Vector2(6.5, 2.4) * dt
	RenderingServer.global_shader_parameter_set("sun_dir", light_dir); RenderingServer.global_shader_parameter_set("sun_az", dir); RenderingServer.global_shader_parameter_set("sun_rad", E / PI); RenderingServer.global_shader_parameter_set("atm", Vector4(_hz, mx, mh, _floor))
	RenderingServer.global_shader_parameter_set("cloud_off", Vector4(_drift.x, _drift.y, coverage, lerpf(0.86, 1.0, closed))); RenderingServer.global_shader_parameter_set("wet", wetness)
	var az := fposmod(rad_to_deg(atan2(light_dir.x, -light_dir.z)), 360.0); var w := Vector4.ZERO; var hz := [90.0, 150.0, 210.0, 270.0]
	if az <= 90.0 or az >= 315.0: w.x = 1.0
	elif az >= 270.0: w.w = 1.0
	else:
		var i := clampi(int((az - 90.0) / 60.0), 0, 2); var f: float = (az - hz[i]) / 60.0; w[i] = 1.0 - f; w[i + 1] = f
	RenderingServer.global_shader_parameter_set("horizon_w", w); _hw = w
	sky_mat.set_shader_parameter("cam", cam); sky_mat.set_shader_parameter("ground_rgb", _gnd); sky_mat.set_shader_parameter("moon_dir", moon); sky_mat.set_shader_parameter("stars", smoothstep(-0.05, -0.16, dir.y)); sky_mat.set_shader_parameter("star_turn", time / 24.0 * TAU)
	var Td := transmittance(hk, dir.y); sky_mat.set_shader_parameter("sun_disc", Td * 90.0 * smoothstep(-0.02, 0.004, dir.y) * (1.0 - storm)); sky_mat.set_shader_parameter("moon_disc", transmittance(hk, moon.y) * lerpf(0.030, 0.30, day))
	# exposure follows the light the way a camera would
	var ev := smoothstep(-0.13, 0.40, dir.y); var base := lerpf(lerpf(260.0, 5.2, smoothstep(-0.20, 0.0, dir.y)), 1.70, sqrt(ev)); var ex := base * lerpf(lerpf(0.8, 1.5, day), 1.0, 1.0 - storm) * lerpf(1.0, 2.1, shade); ex *= lerpf(1.0, 0.45, (1.0 - smoothstep(-20.0, 600.0, qt)) * (1.0 - smoothstep(150.0, 1100.0, cam.y)) * (1.0 - smoothstep(-0.14, 0.03, dir.y))); exposure = ex if dt <= 0.0 or _adapt else exp(move_toward(log(exposure), log(ex), dt * (2.6 if ex > exposure else 7.0))); _adapt = false; flash = move_toward(flash, 0.0, dt * 3.2); if post.count != _seen: _seen = post.count; _meter()
	_ev = _ev_t if dt <= 0.0 else lerpf(_ev, _ev_t, 1.0 - exp(-dt * (0.9 if _ev_t > _ev else 2.0))); env.tonemap_exposure = exposure * pow(2.0, _ev) * gain * (1.0 + flash * (0.5 + 0.5 * sin(flash * 40.0)) * lerpf(0.9, 3.0, 1.0 - day))
	post.water = World.water_level(cam.x, cam.z, 80.0); post.expo = env.tonemap_exposure; post.sun = light_dir; post.light = E / PI * (0.055 if dir.y > -0.02 else 0.0)
	dark = 1.0 - smoothstep(-0.08, 0.06, dir.y); var cg := clampf(base / 3.4, 1.0, 80.0); var bm := lerpf(1.0, 2.1, smoothstep(0.0, -0.14, dir.y)) / cg; env.background_energy_multiplier = bm; sky_mat.set_shader_parameter("cube_gain", cg / bm); sky_mat.set_shader_parameter("eye_gain", 1.0 / bm); RenderingServer.global_shader_parameter_set("night", dark)
	# clouds: a few tiles per frame, then cross-fade
	var tn := (cloud_res + 127) / 128; var tot := tn * tn; var now := Time.get_ticks_msec() / 1000.0
	sky_mat.set_shader_parameter("cloud_mix", clampf((now - _start) / maxf(_period, 0.05), 0.0, 1.0))
	if _tile == 0: _cam_at[(_cur + 1) % 3] = cam; _max_at[(_cur + 1) % 3] = 4.0 * 1.7 / base
	var a := [dir, light_dir, hk, E, cam, _tile]
	RenderingServer.call_on_render_thread(_dispatch.bind(a, tn, tiles_per_frame)); _tile += tiles_per_frame
	if _tile >= tot: _tile = 0; _cur = (_cur + 1) % 3; _period = now - _start; _start = now; _bind_maps()

## The meter of the image effects tells how bright the picture came out; dark woods and streets are opened up, snow is held back.
## The light meter: opens up in the shade, closes a little in the glare; snow may stay bright.
func _meter() -> void:
	var L := post.lum; var g := 0.0; var w := 0.0
	if L.size() < 576: return
	for j in 18:
		var a := lerpf(0.35, 1.0, smoothstep(0.0, 9.0, float(j)))
		for i in 32: var k := a * (1.0 - absf(i - 15.5) * 0.03); g += log(maxf(L[j * 32 + i] * exposure, 1e-4)) * k; w += k
	var m := log(exp(g / w) / 0.20) / log(2.0); var nt := smoothstep(0.02, -0.12, dir.y); _ev_t = clampf(-0.62 * minf(m + 0.20, 0.0), 0.0, lerpf(1.7, 1.5, nt)) - clampf(lerpf(0.36, 0.20, _white) * maxf(m - 0.40, 0.0), 0.0, 0.9)

func _dispatch(a: Array, tn: int, count: int) -> void:
	var d: Vector3 = a[0]; var l: Vector3 = a[1]; var cam: Vector3 = _cam_at[(_cur + 1) % 3]; var moonE := 0.0022 if d.y < 0.0 else 0.0
	var b := Gpu.bytes([d.x, d.y, d.z, a[2], PI * SUN_E, _hz, moonE, closed, _deck.x, _deck.y, _deck.z, storm])
	var cl := _rd.compute_list_begin(); _rd.compute_list_bind_compute_pipeline(cl, _sc.skyview_p); _rd.compute_list_bind_uniform_set(cl, _sc.sky_set, 0); _rd.compute_list_set_push_constant(cl, b, b.size()); _rd.compute_list_dispatch(cl, 32, 18, 1); _rd.compute_list_end()
	var E := PI * SUN_E if d.y > -0.055 else 0.0022
	cl = _rd.compute_list_begin(); _rd.compute_list_bind_compute_pipeline(cl, _sc.clouds_p); _rd.compute_list_bind_uniform_set(cl, _sc["c%d" % ((_cur + 1) % 3)], 0)
	var gm := (_gnd.x + _gnd.y + _gnd.z) / 3.0; var gr := _gnd.lerp(Vector3(gm, gm, gm), 0.65)      # clouds see the ground of a whole region
	for i in count:
		var t: int = a[5] + i
		if t >= tn * tn: break
		var p := Gpu.bytes([l.x, l.y, l.z, E, cam.x, cam.y, cam.z, _hz, coverage, lerpf(1.0, 1.6, storm), storm, cirrus, _drift.x, _drift.y, time * 40.0, 0.0, (t % tn) * 128, (t / tn) * 128, 128, cloud_res, d.x, d.y, d.z, _max_at[(_cur + 1) % 3], _amb.x, _amb.y, _amb.z, closed, gr.x, gr.y, gr.z, _top])
		_rd.compute_list_set_push_constant(cl, p, p.size()); _rd.compute_list_dispatch(cl, 16, 16, 1)
	_rd.compute_list_end()

## Draw a whole cloud map at once (start-up, fast travel, screenshots).
func flush(cam: Vector3) -> void:
	var keep := tiles_per_frame; tiles_per_frame = 100000; _tile = 0; update(cam, 0.0); tiles_per_frame = keep; _start = 0.0; _period = 0.05; sky_mat.set_shader_parameter("cloud_mix", 1.0)
	env.sky.process_mode = Sky.PROCESS_MODE_QUALITY; env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL      # a new light map is filled in one frame

## Everything made on the rendering device by hand has to be given back by hand.
func _exit_tree() -> void:
	for w: Texture2DRD in _wrap: w.texture_rd_rid = RID()
	RenderingServer.global_shader_parameter_set("sky_src", null); var rd := _rd; var L: Array[RID] = []
	for n: String in ["sky_set", "c0", "c1", "c2", "skyview_p", "clouds_p", "skyview", "clouds"]: if _sc.has(n): L.append(_sc[n])
	for r: RID in _t.values(): L.append(r)
	for r: RID in _sv.values(): L.append(r)
	RenderingServer.call_on_render_thread(func() -> void: for r in L: if r.is_valid(): rd.free_rid(r))
