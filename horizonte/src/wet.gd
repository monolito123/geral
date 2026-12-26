class_name Wet
extends Object
## Rain on hard ground. While it is wet, roads, pavements and aprons get a second pass (shaders/wet.gdshaderinc) that mirrors the picture,
## the street lamps and the lights of the cars. Lights are given to it one by one, with their real strength.
const MAX := 28; const T := 64.0
const LAMP := Vector3(1.0, 0.62, 0.30) * 0.0062
static var on := false; static var active := false
static var _pairs := []                        # [ground material, the pass laid over it]
static var _heads := {}                        # lamp heads per tile
static var _lamps: Array[Vector4] = []; static var _at := Vector3(1e9, 0, 0)
static var cars := []                          # [place, radiant intensity], filled by the traffic every frame

static func reset() -> void: _pairs.clear(); _heads.clear(); _lamps.clear(); cars.clear(); on = false; _at = Vector3(1e9, 0, 0)
static func pair(base: ShaderMaterial, shader: String, q: int) -> void:
	if q == 0: return
	var s: Shader = load("res://shaders/%s.gdshader" % shader)
	if q > 1: var c := s.code.replace("//SSR", "#define SSR").replace("#include \"", "#include \"res://shaders/"); s = Shader.new(); s.code = c
	var m := ShaderMaterial.new(); m.shader = s; Surf.bind(m); m.render_priority = -20; m.set_shader_parameter("steps", [0, 0, 13, 18][q]); _pairs.append([base, m])
static func head(p: Vector3, i := 1.0) -> void: var k := Vector2i(floori(p.x / T), floori(p.z / T)); (_heads.get_or_add(k, []) as Array).append(Vector4(p.x, p.y, p.z, i))

static func update(sky: SkySystem, cam: Vector3, fwd: Vector3) -> void:
	var w := sky.wetness > 0.04
	if w != on:
		on = w
		for p: Array in _pairs: (p[0] as ShaderMaterial).next_pass = p[1] if w else null; (p[0] as ShaderMaterial).set_shader_parameter("over", 1.0 if w else 0.0)
	active = w and sky.dark > 0.05 and not _pairs.is_empty()
	if not w: return
	var P := PackedVector4Array(); var C := PackedVector4Array()
	if active:
		if cam.distance_squared_to(_at) > 16.0:
			_at = cam; _lamps.clear(); var c := Vector2i(floori(cam.x / T), floori(cam.z / T))
			for x in range(-3, 4): for z in range(-3, 4): for h: Vector4 in _heads.get(c + Vector2i(x, z), []): _lamps.append(h)
		var L := []; var f := Vector2(fwd.x, fwd.z).normalized()
		for h in _lamps:
			var v := Vector2(h.x - cam.x, h.z - cam.z); var d := v.length(); var a := v.dot(f)
			if a > -6.0 and d < 190.0 and absf(v.cross(f)) < 14.0 + maxf(a, 0.0) * 0.9: L.append([d, Vector3(h.x, h.y, h.z), LAMP * 470.0 * h.w * sky.dark])
		for k: Array in cars: L.append([k[0].distance_to(cam) * 0.8, k[0], k[1]])
		L.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
		for i in mini(L.size(), MAX): var q: Vector3 = L[i][1]; var c: Vector3 = L[i][2]; P.append(Vector4(q.x, q.y, q.z, 0)); C.append(Vector4(c.x, c.y, c.z, 0))
	var n := P.size(); var am := smoothstep(0.35, 0.95, sky.wetness) * smoothstep(0.1, 0.5, sky.storm); P.resize(MAX); C.resize(MAX)
	for p: Array in _pairs: var m: ShaderMaterial = p[1]; m.set_shader_parameter("ln", n); m.set_shader_parameter("rain", am); m.set_shader_parameter("lp", P); m.set_shader_parameter("lc", C)
