"""blender -b --python acfront.py -- <exterior_aircon_unit.gltf> <out>: the two scanned air conditioners seen straight from the front, lit by an even sky -> ac_0.png (clean), ac_1.png (rusty), 0.80 x 0.56 m"""
import bpy, sys, math, numpy as np
A = sys.argv[sys.argv.index("--") + 1:]; bpy.ops.wm.read_factory_settings(use_empty=True); s = bpy.context.scene; s.render.engine = "CYCLES"; s.cycles.samples = 64; s.cycles.use_denoising = False; s.render.resolution_x = 800; s.render.resolution_y = 560; s.render.film_transparent = True; s.view_settings.view_transform = "Standard"
w = bpy.data.worlds.new("w"); s.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1); bpy.ops.import_scene.gltf(filepath=A[0])
for i, x in ((0, -.49), (1, .51)):
    c = bpy.data.cameras.new("c"); c.type = "ORTHO"; c.ortho_scale = .80; o = bpy.data.objects.new("c", c); side = float(A[2]) if len(A) > 2 else -1.; o.location = (x, 3 * side, .335); o.rotation_euler = (math.pi / 2, 0, 0 if side < 0 else math.pi); s.collection.objects.link(o); s.camera = o; s.render.filepath = f"{A[1]}/ac_{i}.png"; bpy.ops.render.render(write_still=True)
