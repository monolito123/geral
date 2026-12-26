"""blender -b --python covers.py -- <water_manhole_cover.gltf> <out>: metal covers of streets and pavements seen from straight above, four square tiles:
0 scanned manhole cover (0.72 m), 1 gully grate (0.50 m), 2 grate around a tree (1.50 m), 3 service hatch (0.90 m). Writes <out>/covers.npz with colour (lit by an even sky), normal, coverage."""
import bpy, sys, os, math, numpy as np
A = sys.argv[sys.argv.index("--") + 1:]; N = 512; SIZE = (.72, .50, 1.50, .90)
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True); s = bpy.context.scene; s.render.engine = "CYCLES"; s.cycles.samples = 96; s.cycles.use_denoising = False; s.render.resolution_x = s.render.resolution_y = N; s.render.film_transparent = True; s.view_settings.view_transform = "Raw"
    w = bpy.data.worlds.new("w"); s.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1); v = s.view_layers[0]; v.use_pass_normal = True; v.use_pass_z = True; return s
def camera(s, size): c = bpy.data.cameras.new("c"); c.type = "ORTHO"; c.ortho_scale = size; o = bpy.data.objects.new("c", c); o.location = (0, 0, 3); s.collection.objects.link(o); s.camera = o
def mat(name, col, rough=.6, noise=.2, rust=0., scale=40.):
    m = bpy.data.materials.new(name); m.use_nodes = True; t = m.node_tree; b = t.nodes["Principled BSDF"]; n = t.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale; n.inputs["Detail"].default_value = 8; r = t.nodes.new("ShaderNodeValToRGB"); r.color_ramp.elements[0].position = .32; r.color_ramp.elements[1].position = .70; c = np.array(col)
    r.color_ramp.elements[0].color = (*(c * (1 - noise)), 1); r.color_ramp.elements[1].color = (*(c * (1 + noise) + np.array((.060, .026, .010)) * rust), 1); g = t.nodes.new("ShaderNodeTexCoord"); t.links.new(g.outputs["Object"], n.inputs["Vector"]); t.links.new(n.outputs["Fac"], r.inputs["Fac"]); t.links.new(r.outputs["Color"], b.inputs["Base Color"]); b.inputs["Roughness"].default_value = rough; b.inputs["Specular IOR Level"].default_value = .1; return m
def box(c, h, m, a=0., bev=.002):
    bpy.ops.mesh.primitive_cube_add(size=2, location=c, rotation=(0, 0, a)); o = bpy.context.object; o.scale = h; bpy.ops.object.transform_apply(location=False, rotation=False, scale=True); o.data.materials.append(m)
    if bev: d = o.modifiers.new("b", "BEVEL"); d.width = bev; d.segments = 2
    return o
def shot(s, size):
    camera(s, size); p = A[1] + "/t.exr"; s.render.image_settings.file_format = "OPEN_EXR_MULTILAYER"; s.render.filepath = p; bpy.ops.render.render(write_still=True); im = bpy.data.images.load(p)
    # multilayer files are read through the compositor viewer: simpler to render the passes as single pictures
    out = {}
    s.use_nodes = True; t = s.node_tree; t.nodes.clear(); L = t.nodes.new("CompositorNodeRLayers"); F = t.nodes.new("CompositorNodeOutputFile"); F.base_path = A[1]; F.format.file_format = "OPEN_EXR"; F.format.color_depth = "32"; F.file_slots.clear()
    for k, q in (("c", "Image"), ("n", "Normal"), ("a", "Alpha"), ("z", "Depth")): F.file_slots.new(k); t.links.new(L.outputs[q], F.inputs[k])
    bpy.ops.render.render()
    for k in "cnaz": f = f"{A[1]}/{k}{s.frame_current:04d}.exr"; i = bpy.data.images.load(f); a = np.empty(N * N * 4, np.float32); i.pixels.foreach_get(a); out[k] = a.reshape(N, N, 4)[::-1].copy(); bpy.data.images.remove(i)
    return out
R = []
# 0: the scan
s = reset(); bpy.ops.import_scene.gltf(filepath=A[0]); R.append(shot(s, SIZE[0]))
# 1: gully
s = reset(); iron = mat("iron", (.085, .080, .074), rust=.7); dark = mat("dark", (.012, .011, .010)); w = .25
box((0, 0, -.12), (w, w, .01), dark, bev=0)
for x, y, h, k in ((0, .235, .25, .015), (0, -.235, .25, .015)): box((x, y, 0), (h, k, .02), iron)
for x in (-.235, .235): box((x, 0, 0), (.015, .219, .02), iron)
for i in range(9): box((-.196 + .049 * i, 0, -.004), (.0125, .225, .016), iron)
for y in (-.075, .075): box((0, y, -.010), (.225, .008, .012), iron)
R.append(shot(s, SIZE[1]))
# 2: tree grate, two halves, slots in rings, earth in the middle
s = reset(); iron = mat("iron", (.075, .070, .066), rust=.9); soil = mat("soil", (.060, .044, .030), .95, .6, scale=70.); w = .75; box((0, 0, -.06), (w, w, .01), soil, bev=0)
for sx, sy, h, k in ((0, .725, .75, .025), (0, -.725, .75, .025)): box((sx, sy, 0), (h, k, .02), iron)
for x in (-.725, .725): box((x, 0, 0), (.025, .699, .02), iron)
for r in (.30, .46, .62):
    for i in range(48): t = (i + .5) / 48 * 2 * math.pi; box((r * math.cos(t), r * math.sin(t), -.002), (.012, r * math.pi / 48 * 1.06, .018), iron, t, 0)
for r0, r1, n in ((.30, .46, 40), (.46, .62, 56), (.62, 1.02, 72)):
    for i in range(n):
        t = (i + .5) / n * 2 * math.pi; e = min(r1, .71 / max(abs(math.cos(t)), abs(math.sin(t))))
        if e > r0: q = (r0 + e) / 2; box((q * math.cos(t), q * math.sin(t), -.002), ((e - r0) / 2, .0075, .018), iron, t, 0)
box((0, .53, .0), (.004, .21, .021), soil, bev=0); box((0, -.53, .0), (.004, .21, .021), soil, bev=0); R.append(shot(s, SIZE[2]))
# 3: service hatch with a tread pattern
s = reset(); iron = mat("iron", (.115, .112, .106), rust=.35); worn = mat("worn", (.21, .205, .195)); dark = mat("dark", (.012, .011, .010)); w = .45; box((0, 0, -.05), (w, w, .01), dark, bev=0)
for sx, sy, h, k in ((0, .435, .45, .015), (0, -.435, .45, .015)): box((sx, sy, 0), (h, k, .02), iron)
for x in (-.435, .435): box((x, 0, 0), (.015, .419, .02), iron)
for x in (-.2085, .2085):
    box((x, 0, -.004), (.2035, .414, .016), iron)
    for i in range(10):
        for j in range(20): box((x - .18 + .04 * i, -.38 + .04 * j, .0115), (.0145, .0045, .004), worn, math.pi / 4 * (1 if (i + j) % 2 else -1), 0)
    for y in (-.33, .33): box((x, y, .012), (.030, .012, .003), dark, bev=0)
R.append(shot(s, SIZE[3])); np.savez_compressed(A[1] + "/covers.npz", **{k: np.stack([r[k] for r in R]) for k in "cnaz"}); print("covers done")
