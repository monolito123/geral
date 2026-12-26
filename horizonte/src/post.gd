class_name Post
extends CompositorEffect
## Own image effects on the finished 3D picture (shaders/post): ambient occlusion, light shafts, sharpening, vignette and grain,
## and a light meter that tells the sky how bright the picture is. Runs on the render thread.
var full := true                               # false: only the light meter
var lite := false                              # one blended pass instead of sharpening
var amount := 0.85                             # strength of the occlusion
var sharp := 0.55
var vig := 0.24
var grain := 0.018
var expo := 1.7
var sun := Vector3.UP                          # direction to the light
var light := Vector3.ZERO                      # colour of the shafts, zero: none
var water := 0.0                               # level of the sea or of the lake near the camera
var show := false                              # draws only the occlusion (tests)
var lum := PackedFloat32Array()                # last reading, 32 x 18 fields
var count := 0
var _rd: RenderingDevice
var _sh := {}
var _pipe := {}
var _near: RID
var _lin: RID
var _buf: RID
var _busy := 0
var _t := 0
var every := 6                                 # frames between two readings of the meter

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT; access_resolved_color = true; RenderingServer.call_on_render_thread(_setup)

func _setup() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null: return
	for n: String in ["ao", "blur", "shaft", "meter", "mix"]:
		var f: RDShaderFile = load("res://shaders/post/%s.glsl" % n); _sh[n] = _rd.shader_create_from_spirv(f.get_spirv())
		if n != "mix": _pipe[n] = _rd.compute_pipeline_create(_sh[n])
	var s := RDSamplerState.new(); s.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE; s.repeat_v = s.repeat_u; _near = _rd.sampler_create(s)
	s.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; s.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; _lin = _rd.sampler_create(s); _buf = _rd.storage_buffer_create(576 * 4)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for r: RID in _sh.values() + [_near, _lin, _buf]: if r.is_valid(): RenderingServer.free_rid(r)

func _tex(slot: int, smp: RID, t: RID) -> RDUniform: var u := RDUniform.new(); u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE; u.binding = slot; u.add_id(smp); u.add_id(t); return u
func _img(slot: int, t: RID, kind := RenderingDevice.UNIFORM_TYPE_IMAGE) -> RDUniform: var u := RDUniform.new(); u.uniform_type = kind; u.binding = slot; u.add_id(t); return u

func _run(n: String, us: Array[RDUniform], push: Array, g: Vector2i) -> void:
	var cl := _rd.compute_list_begin(); _rd.compute_list_bind_compute_pipeline(cl, _pipe[n]); _rd.compute_list_bind_uniform_set(cl, UniformSetCacheRD.get_cache(_sh[n], 0, us), 0)
	if not push.is_empty(): var b := PackedFloat32Array(push).to_byte_array(); _rd.compute_list_set_push_constant(cl, b, b.size())
	_rd.compute_list_dispatch(cl, g.x, g.y, 1); _rd.compute_list_end()

func _draw(to: RID, us: Array[RDUniform], push: PackedByteArray, over := false) -> void:
	var fb := FramebufferCacheRD.get_cache_multipass([to], [], 1); var f := _rd.framebuffer_get_format(fb); var key := "mix%d%s" % [f, over]
	if not _pipe.has(key):
		var at := RDPipelineColorBlendStateAttachment.new(); var cb := RDPipelineColorBlendState.new(); cb.attachments = [at]
		if over: at.enable_blend = true; at.src_color_blend_factor = RenderingDevice.BLEND_FACTOR_ONE; at.dst_color_blend_factor = RenderingDevice.BLEND_FACTOR_SRC_ALPHA; at.src_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ZERO; at.dst_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
		_pipe[key] = _rd.render_pipeline_create(_sh["mix"], f, RenderingDevice.INVALID_FORMAT_ID, RenderingDevice.RENDER_PRIMITIVE_TRIANGLES, RDPipelineRasterizationState.new(), RDPipelineMultisampleState.new(), RDPipelineDepthStencilState.new(), cb)
	var dl := _rd.draw_list_begin(fb, RenderingDevice.DRAW_DEFAULT_ALL if over else RenderingDevice.DRAW_IGNORE_COLOR_ALL); _rd.draw_list_bind_render_pipeline(dl, _pipe[key]); _rd.draw_list_bind_uniform_set(dl, UniformSetCacheRD.get_cache(_sh["mix"], 0, us), 0)
	_rd.draw_list_set_push_constant(dl, push, push.size()); _rd.draw_list_draw(dl, false, 1, 3); _rd.draw_list_end()

func _got(b: PackedByteArray) -> void: lum = b.to_float32_array(); count += 1; _busy = 0

func _render_callback(type: int, data: RenderData) -> void:
	if _rd == null or type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT: return
	var b := data.get_render_scene_buffers() as RenderSceneBuffersRD; var sd := data.get_render_scene_data() as RenderSceneDataRD
	if b == null or sd == null: return
	var s := b.get_internal_size(); var col := b.get_color_layer(0); _t += 1
	if s.x < 16 or s.y < 16: return
	if (_busy == 0 and _t % every == 0) or _busy > 30: _busy = 1; _run("meter", [_tex(0, _lin, col), _img(1, _buf, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER)], [], Vector2i(4, 2)); _rd.buffer_get_data_async(_buf, _got)
	elif _busy > 0: _busy += 1
	if not full: return
	var dep := b.get_depth_layer(0)
	if b.get_msaa_3d() != RenderingServer.VIEWPORT_MSAA_DISABLED and _rd.texture_get_format(dep).format == RenderingDevice.DATA_FORMAT_R32_SFLOAT: full = false; return      # this chip cannot hand over the depth
	var P := sd.get_cam_projection(); var n := P.w.z / (1.0 + P.z.z); var f := P.w.z / maxf(P.z.z, 1e-9)      # the depth that is stored: B / distance - A
	if P.z.z < -0.5: n = P.get_z_near(); f = P.get_z_far()      # not turned round yet
	var tn := Vector2(1.0 / P.x.x, 1.0 / P.y.y).abs(); var h := (s + Vector2i.ONE) / 2; var q := (s + Vector2i(3, 3)) / 4
	var st := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT; var c := &"horizonte"
	if not b.has_texture(c, &"ao"):
		for k: Array in [[&"ao", h], [&"ao2", h], [&"s1", q], [&"s2", q]]: b.create_texture(c, k[0], RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM, st, RenderingDevice.TEXTURE_SAMPLES_1, k[1], 1, 1, true, false)
	if not lite and not b.has_texture(c, &"tmp"): b.create_texture(c, &"tmp", _rd.texture_get_format(col).format, RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT, RenderingDevice.TEXTURE_SAMPLES_1, s, 1, 1, true, false)
	var ao := b.get_texture(c, &"ao"); var ao2 := b.get_texture(c, &"ao2"); var s1 := b.get_texture(c, &"s1"); var s2 := b.get_texture(c, &"s2");
	_run("ao", [_tex(0, _near, dep), _img(1, ao)], [h.x, h.y, tn.x, tn.y, n, f, h.y / (2.0 * tn.y), 3.0 if lite else 4.0], (h + Vector2i(7, 7)) / 8); _run("blur", [_tex(0, _near, ao), _img(1, ao2)], [h.x, h.y, 0.0, 0.0], (h + Vector2i(7, 7)) / 8)
	var v := sd.get_cam_transform().basis.inverse() * sun; var uv := Vector2(0.5, 0.5); var on := 0.0
	if v.z < -0.05 and light != Vector3.ZERO: uv = Vector2(v.x / -v.z / tn.x * 0.5 + 0.5, 0.5 - v.y / -v.z / tn.y * 0.5); on = 1.0 - smoothstep(0.35, 0.9, maxf(absf(uv.x - 0.5), absf(uv.y - 0.5)) - 0.5)
	if on > 0.0:
		var g := (q + Vector2i(7, 7)) / 8; var a := float(s.x) / s.y
		_run("shaft", [_tex(0, _near, dep), _img(1, s1)], [q.x, q.y, uv.x, uv.y, 1.0, 0.75, a, 0.0], g); _run("shaft", [_tex(0, _lin, s1), _img(1, s2)], [q.x, q.y, uv.x, uv.y, 0.0, 0.75, a, 0.0], g)
	var up := sd.get_cam_transform().basis.inverse() * Vector3.UP
	var push := PackedFloat32Array([s.x, s.y, uv.x, uv.y, light.x, light.y, light.z, on, tn.x, tn.y, n, f, amount, sharp, expo, fmod(_t * 7.31, 91.0), vig, grain, float(show), 0.0, up.x, up.y, up.z, sd.get_cam_transform().origin.y - water]).to_byte_array()
	if lite: push.encode_float(76, 2.0); _draw(col, [_tex(0, _near, ao2), _tex(1, _near, ao2), _tex(2, _lin, s2), _tex(3, _near, dep)], push, true); return
	var tmp := b.get_texture(c, &"tmp"); _draw(tmp, [_tex(0, _lin, col), _tex(1, _near, ao2), _tex(2, _lin, s2), _tex(3, _near, dep)], push); push.encode_float(76, 1.0); _draw(col, [_tex(0, _near, tmp), _tex(1, _near, ao2), _tex(2, _lin, s2), _tex(3, _near, dep)], push)
