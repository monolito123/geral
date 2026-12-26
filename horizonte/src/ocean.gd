class_name Ocean
extends Node3D
## Sea and lakes. Three wave bands are baked at load into looping volumes; the same waves are summed on the CPU for floating bodies.

const N := 128
const F := 64
const LEN := [251.0, 47.0, 9.1]
const PERIOD := [24.0, 12.0, 5.0]
const BAND := [[8.0, 125.0], [1.6, 8.0], [0.22, 1.6]]
const SR := [0.55, 0.60, 0.70]
const LOOP := 120.0
var mat: ShaderMaterial
var lake_mat: ShaderMaterial
var t := 0.0
var state := 1.0                               # 1 a fresh breeze, 1.75 a storm; the same for the picture and for whatever floats
var _waves := [[], [], []]
var _cpu := PackedFloat32Array()
var _ring: Node3D
var _sea: Image

func setup(quality: int, wind := 8.5) -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 4242; var disp := []; var slope := []
	for c in 3:
		_make(c, wind, rng); var r := _bake(c, disp.size() < 2); slope.append(r[1])
		if r[0]: disp.append(r[0])
	_cpu.clear()
	var big: Array = _waves[0].duplicate(); big.sort_custom(func(a: Array, b: Array) -> bool: return a[4] > b[4])
	for w: Array in big.slice(0, 22): _cpu.append_array(PackedFloat32Array([w[0], w[1], w[2], w[3], w[4], w[5]]))
	mat = ShaderMaterial.new(); mat.shader = load("res://shaders/ocean_mirror.gdshader" if quality > 1 else "res://shaders/ocean.gdshader"); mat.set_shader_parameter("disp0", disp[0]); mat.set_shader_parameter("disp1", disp[1])
	for c in 3: mat.set_shader_parameter("slope%d" % c, slope[c])
	mat.set_shader_parameter("sea_tex", World.sea_tex()); mat.set_shader_parameter("low_h", World.low_height()); mat.set_shader_parameter("foam_tex", _foam()); mat.set_shader_parameter("reflect_steps", [0, 6, 12, 16][quality])
	_sea = World.sea_img
	lake_mat = mat.duplicate(); lake_mat.set_shader_parameter("lake", true)
	_ring = Node3D.new(); add_child(_ring); var segs: int = [96, 128, 192, 240][quality]
	for i in 12: _ring.add_child(_sector(i, 12, segs / 12, [70, 90, 120, 150][quality]))
	for l: Dictionary in World.info.lakes:
		var p := PlaneMesh.new(); p.size = Vector2(l.x1 - l.x0, l.z1 - l.z0); p.subdivide_width = 24; p.subdivide_depth = 24; p.material = lake_mat
		var m := MeshInstance3D.new(); m.mesh = p; m.position = Vector3((l.x0 + l.x1) * 0.5, l.level, (l.z0 + l.z1) * 0.5); m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; m.extra_cull_margin = 4.0; add_child(m); m.set_instance_shader_parameter("water", Color(0.150, 0.190, 0.140).lerp(Color(0.151, 0.293, 0.280), smoothstep(160.0, 420.0, l.level)))      # clear up in the mountains, brown-green below

func _make(c: int, wind: float, rng: RandomNumberGenerator) -> void:
	var g := 9.81; var L: float = LEN[c]; var lo: float = BAND[c][0]; var hi: float = BAND[c][1]; var cnt: int = [72, 72, 64][c]; var wp := 0.877 * g / wind; var out := []; var dl := log(hi / lo) / cnt
	for i in cnt:
		var lam := hi * exp(-dl * (i + rng.randf())); var spread := lerpf(0.42, 1.15, clampf(log(hi / lam) / log(hi / lo) * 0.5 + c * 0.25, 0, 1)); var a := rng.randfn(0.0, spread) + 0.38
		var k := TAU / lam; var ix := roundi(k * cos(a) * L / TAU); var iz := roundi(k * sin(a) * L / TAU)
		if ix == 0 and iz == 0: ix = 1
		var kx := ix * TAU / L; var kz := iz * TAU / L; k = sqrt(kx * kx + kz * kz); var w := sqrt(g * k); var T: float = PERIOD[c]; var wq: float = maxf(roundf(w * T / TAU), 1.0) * TAU / T
		var S: float = 0.0081 * g * g / pow(w, 5.0) * exp(-1.25 * pow(wp / w, 4.0)); var A: float = sqrt(2.0 * S * w * dl * 0.5) * sqrt(-log(maxf(rng.randf(), 0.02))) * [1.0, 0.92, 0.8][c]
		out.append([kx, kz, wq, rng.randf() * TAU, A, k])
	_waves[c] = out

func _bake(c: int, want_disp: bool) -> Array:
	var b := PackedByteArray()
	for w: Array in _waves[c]: b.append_array(Gpu.bytes([w[0], w[1], w[2], w[3], w[4], w[5], 0.0, 0.0]))
	var dimg: Array[Image] = []; var simg: Array[Image] = []; var n := N; var f := F
	while n >= 1:
		var tot := n * n * f; var r := Gpu.run("res://shaders/waves.glsl", [b], [tot * 8, tot * 4], Gpu.bytes([n, f, _waves[c].size(), 0, LEN[c], PERIOD[c], 1.15, SR[c]]), Vector3i(maxi((n + 7) / 8, 1), maxi((n + 7) / 8, 1), maxi((f + 3) / 4, 1)))
		var sz := n * n
		for i in f:
			if want_disp: dimg.append(Image.create_from_data(n, n, false, Image.FORMAT_RGBAH, r[0].slice(i * sz * 8, (i + 1) * sz * 8)))
			var q := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, r[1].slice(i * sz * 4, (i + 1) * sz * 4)); q.convert(Image.FORMAT_RG8); simg.append(q)
		if n == 1 and f == 1: break
		n = maxi(n / 2, 1); f = maxi(f / 2, 1)
	var d: ImageTexture3D = null
	if want_disp: d = ImageTexture3D.new(); d.create(Image.FORMAT_RGBAH, N, N, F, true, dimg)
	var s := ImageTexture3D.new(); s.create(Image.FORMAT_RG8, N, N, F, true, simg); return [d, s]

func _foam() -> ImageTexture:
	var n := 256; var c := FastNoiseLite.new(); c.noise_type = FastNoiseLite.TYPE_CELLULAR; c.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB; c.frequency = 0.055; c.fractal_type = FastNoiseLite.FRACTAL_FBM; c.fractal_octaves = 3; c.fractal_gain = 0.6; c.domain_warp_enabled = true; c.domain_warp_amplitude = 9.0; c.domain_warp_frequency = 0.03
	var i := c.get_seamless_image(n, n, true, false, 0.2, true); i.convert(Image.FORMAT_L8); i.generate_mipmaps(); return ImageTexture.create_from_image(i)

func _sector(i: int, cnt: int, segs: int, rings: int) -> MeshInstance3D:
	var v := PackedVector3Array(); var ix := PackedInt32Array(); var a0 := TAU * i / cnt; var far := 95000.0
	for r in rings + 1:
		var q := 0.35 * r * pow(1.0 + 0.0, 0) if r < 6 else 2.1 * pow(far / 2.1, float(r - 6) / (rings - 6))
		for s in segs + 1:
			var a := a0 + TAU / cnt * s / segs; v.append(Vector3(cos(a) * q, 0, sin(a) * q))
	for r in rings:
		for s in segs:
			var a := r * (segs + 1) + s; ix.append_array([a, a + 1, a + segs + 1, a + 1, a + segs + 2, a + segs + 1])
	var m := ArrayMesh.new(); var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_INDEX] = ix; m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr); m.surface_set_material(0, mat)
	var o := MeshInstance3D.new(); o.mesh = m; o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; o.extra_cull_margin = 12.0; return o

func update(cam: Vector3, dt: float) -> void:
	t = fposmod(t + dt, LOOP); mat.set_shader_parameter("sea", state); lake_mat.set_shader_parameter("sea", state); RenderingServer.global_shader_parameter_set("loop_time", t); _ring.position = Vector3(cam.x, 0, cam.z)

## Exposure of a place to the open sea, 0 in sheltered water.
func exposure(x: float, z: float) -> float:
	var u := clampi(int((x + World.HALF) / 32.0), 0, 1023); var v := clampi(int((z + World.HALF) / 32.0), 0, 1023); return _sea.get_pixel(u, v).r

## Water surface height and its horizontal drift for buoyancy.
func height(x: float, z: float) -> float:
	var h := 0.0; var amp := lerpf(0.10, 1.0, exposure(x, z)); var i := 0
	while i < _cpu.size(): h += cos(_cpu[i] * x + _cpu[i + 1] * z - _cpu[i + 2] * t + _cpu[i + 3]) * _cpu[i + 4]; i += 6
	return h * amp * state
