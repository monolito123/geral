"""rooms.py: furnishes the rooms behind the windows with scanned models of polyhaven.com (CC0) and renders each from the front, with its depth.
usage: blender -b --python rooms.py -- <models> <textures> <people pictures> <poses> <pictures for screens> <out> <size> <samples> [room ...]
The eye stands one room depth in front of the window, so that the shader can lay the picture back onto the walls of the room (interior() in city.gdshaderinc)."""
import bpy, sys, os, math, random, numpy as np
from mathutils import Vector, Matrix
A = sys.argv[sys.argv.index("--") + 1:]; MD, TX, PEOPLE, POSES, SCREENS, OUT, SIZE, SPP = *A[:6], int(A[6]), int(A[7]); ONLY = A[8:]
bpy.ops.wm.read_factory_settings(use_empty=True); SC = bpy.context.scene; LIB = {}; R = random.Random(1)

def lib(n):
    """parts of a model as (mesh object, world matrix); loaded once and kept out of the scene"""
    if n in LIB: return LIB[n]
    was = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=f"{MD}/{n}/{n}.gltf"); bpy.context.view_layer.update(); O = [o for o in bpy.data.objects if o not in was]; P = []
    for o in O:
        if o.type == "MESH": P.append((o.data, o.matrix_world.copy(), o.name))
    for o in O: bpy.data.objects.remove(o, do_unlink=True)
    LIB[n] = P; return P
def box(P):
    lo = Vector((1e9,) * 3); hi = -lo
    for d, m, _ in P:
        for v in d.vertices: q = m @ v.co; lo = Vector(map(min, lo, q)); hi = Vector(map(max, hi, q))
    return lo, hi
SIZES = {}
def put(n, x, y, z=0.0, rot=0.0, s=1.0, part=None, hang=False):
    """stands a model (or one of its parts) with the middle of its foot at x y z; hang: its top there. returns width, depth and height"""
    P = lib(n); P = P if part is None else [P[part % len(P)]]; k = (n, part)
    if k not in SIZES: SIZES[k] = box(P)
    lo, hi = SIZES[k]; c = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, hi.z if hang else lo.z)); M = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(rot), 4, "Z") @ Matrix.Scale(s, 4) @ Matrix.Translation(-c)
    for d, m, _ in P: o = bpy.data.objects.new(n, d); o.matrix_world = M @ m; SC.collection.objects.link(o)
    return (hi - lo) * s
def mat(name, col=(.8, .8, .8), tex=None, scale=1.0, rough=.6, emit=0.0, metal=0.0):
    m = bpy.data.materials.new(name); m.use_nodes = True; N = m.node_tree.nodes; L = m.node_tree.links; b = N["Principled BSDF"]; b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Roughness"].default_value = rough; b.inputs["Metallic"].default_value = metal
    if emit: b.inputs["Emission Color"].default_value = (*col, 1); b.inputs["Emission Strength"].default_value = emit
    if tex:
        i = N.new("ShaderNodeTexImage"); i.image = bpy.data.images.load(f"{TX}/{tex}/diffuse_1k.jpg", check_existing=True); u = N.new("ShaderNodeMapping"); u.inputs["Scale"].default_value = (scale,) * 3; c = N.new("ShaderNodeTexCoord"); x = N.new("ShaderNodeMix"); x.data_type = "RGBA"; x.blend_type = "MULTIPLY"; x.inputs[0].default_value = 1.0; x.inputs[7].default_value = (*col, 1)
        L.new(c.outputs["UV"], u.inputs["Vector"]); L.new(u.outputs["Vector"], i.inputs["Vector"]); L.new(i.outputs["Color"], x.inputs[6]); L.new(x.outputs[2], b.inputs["Base Color"])
    return m
def quad(p, m, uv):
    d = bpy.data.meshes.new("q"); d.from_pydata(p, [], [(0, 1, 2, 3)]); l = d.uv_layers.new()
    for i, t in enumerate(uv): l.data[i].uv = t
    d.materials.append(m); o = bpy.data.objects.new("q", d); SC.collection.objects.link(o); return o
def block(x0, x1, y0, y1, z0, z1, m):
    v = [(x, y, z) for z in (z0, z1) for x, y in ((x0, y0), (x1, y0), (x1, y1), (x0, y1))]; d = bpy.data.meshes.new("b"); d.from_pydata(v, [], [(0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7), (4, 5, 6, 7), (3, 2, 1, 0)]); d.materials.append(m); o = bpy.data.objects.new("b", d); SC.collection.objects.link(o); return o
def shell(w, d, h, wall, floor, ceil=None, back=None, skirt=(.9, .9, .88)):
    h2 = w / 2; q = lambda a, b: [(0, 0), (a, 0), (a, b), (0, b)]; ceil = ceil or mat("ceil", (.86, .85, .82), rough=.9)
    quad([(-h2, 0, 0), (h2, 0, 0), (h2, d, 0), (-h2, d, 0)], floor, q(w, d)); quad([(-h2, d, h), (h2, d, h), (h2, 0, h), (-h2, 0, h)], ceil, q(w, d)); quad([(-h2, d, 0), (h2, d, 0), (h2, d, h), (-h2, d, h)], back or wall, q(w, h)); quad([(-h2, 0, 0), (-h2, d, 0), (-h2, d, h), (-h2, 0, h)], wall, q(d, h)); quad([(h2, d, 0), (h2, 0, 0), (h2, 0, h), (h2, d, h)], wall, q(d, h))
    if skirt: k = mat("skirt", skirt, rough=.5); block(-h2, h2, d - .02, d, 0, .11, k); block(-h2, -h2 + .02, 0, d, 0, .11, k); block(h2 - .02, h2, 0, d, 0, .11, k)
def lamp(x, y, z, watt, col=(1, .80, .58), r=.10):
    l = bpy.data.lights.new("p", "POINT"); l.energy = watt; l.color = col; l.shadow_soft_size = r; o = bpy.data.objects.new("p", l); o.location = (x, y, z); SC.collection.objects.link(o)
def panel(x, y, z, sx, sy, watt, col=(1, .95, .88)):
    """a flat ceiling light one can see"""
    l = bpy.data.lights.new("a", "AREA"); l.shape = "RECTANGLE"; l.size = sx; l.size_y = sy; l.energy = watt; l.color = col; o = bpy.data.objects.new("a", l); o.location = (x, y, z - .03); SC.collection.objects.link(o); block(x - sx / 2, x + sx / 2, y - sy / 2, y + sy / 2, z - .02, z - .005, mat("glow", col, emit=5.0))
def levels(x, y, z0, z1, gap=.17):
    """heights of the boards of a shelf under one point"""
    bpy.context.view_layer.update(); g = bpy.context.evaluated_depsgraph_get(); z = z1; r = []; top = None
    while z > z0:
        ok, p, n, *_ = SC.ray_cast(g, Vector((x, y, z)), Vector((0, 0, -1)), distance=z - z0 + .001)
        if not ok: break
        if n.z > .7: r.append(p.z)
        z = p.z - .004
    r = sorted(r); return [(a, (r[i + 1] - a if i + 1 < len(r) else z1 - a)) for i, a in enumerate(r) if (r[i + 1] - a if i + 1 < len(r) else z1 - a) > gap]
SPINES = [(.32, .05, .04), (.05, .10, .24), (.04, .17, .10), (.55, .47, .33), (.08, .08, .09), (.60, .58, .52), (.42, .20, .06), (.10, .22, .28), (.45, .36, .08), (.20, .07, .16), (.62, .12, .06), (.30, .30, .32)]
def spines(x, y, z, w, room, rot=0.0, deep=.17):
    """a row of books of all sizes and colours, now and then a gap or a leaning one"""
    a = math.radians(rot); t = -w / 2; run = 0; hh = .22; col = (.5, .5, .5); V_ = []; F = []; C = []
    while t < w / 2 - .02:
        if run <= 0:
            run = R.randint(1, 9); hh = min(R.uniform(.17, .30), room - .02); col = R.choice(SPINES)
            if R.random() < .13: t += R.uniform(.03, .16); continue
        run -= 1; b = R.uniform(.014, .052); c = tuple(max(.01, k * R.uniform(.75, 1.25)) for k in (col if R.random() < .6 else R.choice(SPINES))); h_ = hh * R.uniform(.93, 1.0); f = R.uniform(0, .025); n = len(V_)
        for dx, dy, dz in ((0, 0, 0), (b, 0, 0), (b, deep, 0), (0, deep, 0), (0, 0, h_), (b, 0, h_), (b, deep, h_), (0, deep, h_)): lx, ly = t + dx, dy + f - deep / 2; V_.append((x + math.cos(a) * lx - math.sin(a) * ly, y + math.sin(a) * lx + math.cos(a) * ly, z + dz))
        for q in ((0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7), (4, 5, 6, 7)): F.append([n + k for k in q]); C.append(c)
        # the label: a light band across the spine
        if R.random() < .7:
            n = len(V_); z0, z1 = h_ * R.uniform(.62, .72), h_ * R.uniform(.78, .86)
            for dx, dz in ((b * .12, z0), (b * .88, z0), (b * .88, z1), (b * .12, z1)): lx, ly = t + dx, f - deep / 2 - .0012; V_.append((x + math.cos(a) * lx - math.sin(a) * ly, y + math.sin(a) * lx + math.cos(a) * ly, z + dz))
            F.append([n, n + 1, n + 2, n + 3]); C.append(R.choice([(.70, .62, .42), (.72, .70, .64), (.05, .05, .05), (.45, .33, .10)]))
        t += b + .0015
    if not F: return
    d = bpy.data.meshes.new("s"); d.from_pydata(V_, [], F); A_ = d.color_attributes.new("Col", "FLOAT_COLOR", "CORNER"); i = 0
    for f_, c in zip(F, C):
        for _ in f_: A_.data[i].color = (*c, 1); i += 1
    m = bpy.data.materials.get("spines")
    if m is None: m = mat("spines", rough=.55); N = m.node_tree.nodes; v = N.new("ShaderNodeVertexColor"); v.layer_name = "Col"; m.node_tree.links.new(v.outputs["Color"], N["Principled BSDF"].inputs["Base Color"])
    d.materials.append(m); o = bpy.data.objects.new("s", d); SC.collection.objects.link(o)
def fill(x, y, w, z1, goods, rot=0.0, gap=.02, depth=0.0, probe=0.0, full=1.0, zmin=.05, step=None):
    """sets goods side by side on every board of the shelf whose middle is at x y; rot as the shelf"""
    a = math.radians(rot); ux, uy = math.cos(a), math.sin(a); vx, vy = math.sin(a), -math.cos(a)
    for z, room in levels(x + ux * probe + vx * depth, y + uy * probe + vy * depth, zmin, z1):
        t = -w / 2 + .03; g = R.choice(goods)
        while t < w / 2 - .05:
            if step is None or R.random() < step: g = R.choice(goods)
            if g[0] == "#":
                b = min(R.uniform(.25, .75) if len(goods) > 1 else 9.0, w / 2 - .02 - t); c = t + b / 2; spines(x + ux * c + vx * depth, y + uy * c + vy * depth, z + .001, b, room, rot); t += b + .04
                if step is not None: g = R.choice(goods)
                continue
            n, part, s = g[:3]; tr = g[3] if len(g) > 3 else 0; P = lib(n); k = (n, part)
            if k not in SIZES: SIZES[k] = box(P if part is None else [P[part % len(P)]])
            lo, hi = SIZES[k]; e = (hi - lo) * s; bw, bd = (e.y, e.x) if tr in (90, -90) else (e.x, e.y)
            if e.z > room - .015 or t + bw > w / 2: t += .06; continue
            if R.random() < full: c = t + bw / 2; put(n, x + ux * c + vx * depth, y + uy * c + vy * depth, z + .001, rot + tr + R.uniform(-4, 4), s, part)
            t += bw + gap
PPL = {}
def person(n, clip, ph, x, y, rot=0.0, z=0.0, doll=False, s=1.0):
    """one of the game's people, posed by tools/city/pose.gd; faces the window at rot 0. doll: a shop dummy, the skin plain white and no hair"""
    k = (n, clip, ph, doll)
    if k not in PPL:
        b = open(f"{POSES}/{n}_{clip}_{ph}.pose", "rb").read(); ns = int.from_bytes(b[:4], "little"); o = 4; O = []
        for si in range(ns if not doll else 1):
            nv, ni = np.frombuffer(b, np.uint32, 2, o); o += 8; P = np.frombuffer(b, np.float32, nv * 3, o).reshape(-1, 3); o += nv * 12; Q = np.frombuffer(b, np.float32, nv * 3, o).reshape(-1, 3); o += nv * 12; U = np.frombuffer(b, np.float32, nv * 2, o).reshape(-1, 2); o += nv * 8; C = np.frombuffer(b, np.float32, nv * 4, o).reshape(-1, 4); o += nv * 16; I = np.frombuffer(b, np.int32, ni, o).reshape(-1, 3); o += ni * 4
            if doll: I = I[(C[I][:, :, 1].max(1) < .5)]
            d = bpy.data.meshes.new(n); d.from_pydata(np.stack([P[:, 0], -P[:, 2], P[:, 1]], 1).tolist(), [], I[:, ::-1].tolist()); u = d.uv_layers.new(); J = I[:, ::-1].reshape(-1); u.data.foreach_set("uv", np.stack([U[J, 0], 1 - U[J, 1]], 1).ravel()); A_ = d.color_attributes.new("Col", "FLOAT_COLOR", "CORNER"); A_.data.foreach_set("color", C[J].ravel()); d.polygons.foreach_set("use_smooth", [True] * len(I))
            m = bpy.data.materials.get(f"{n}{doll}")
            if m is None:
                m = mat(f"{n}{doll}", rough=.75 if not doll else .45); N = m.node_tree.nodes; L = m.node_tree.links; t = N.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(f"{PEOPLE}/{n}_c.png", check_existing=True); q = N["Principled BSDF"]
                if doll:
                    v = N.new("ShaderNodeVertexColor"); v.layer_name = "Col"; e = N.new("ShaderNodeSeparateColor"); L.new(v.outputs["Color"], e.inputs[0]); g = N.new("ShaderNodeMath"); g.operation = "MAXIMUM"; L.new(e.outputs[0], g.inputs[0]); h = N.new("ShaderNodeMath"); h.operation = "GREATER_THAN"; h.inputs[1].default_value = .75; L.new(e.outputs[2], h.inputs[0]); L.new(h.outputs[0], g.inputs[1]); mx = N.new("ShaderNodeMix"); mx.data_type = "RGBA"; L.new(g.outputs[0], mx.inputs[0]); L.new(t.outputs["Color"], mx.inputs[6]); mx.inputs[7].default_value = (.78, .77, .74, 1); L.new(mx.outputs[2], q.inputs["Base Color"])
                else: L.new(t.outputs["Color"], q.inputs["Base Color"]); L.new(t.outputs["Alpha"], q.inputs["Alpha"]); m.blend_method = "CLIP"
            d.materials.append(m); O.append(d)
        PPL[k] = O
    for d in PPL[k]: o = bpy.data.objects.new(n, d); o.matrix_world = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(rot), 4, "Z") @ Matrix.Scale(s, 4); SC.collection.objects.link(o)
def picture(x, y, z, w, h, file, rot=0.0, emit=1.5, rim=.012):
    """a flat screen with a picture on it"""
    M = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(rot), 4, "Z"); m = mat("scr", (0, 0, 0), rough=.15); N = m.node_tree.nodes; t = N.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(file, check_existing=True); q = N["Principled BSDF"]; m.node_tree.links.new(t.outputs["Color"], q.inputs["Emission Color"]); q.inputs["Emission Strength"].default_value = emit
    a, b = w / 2, h / 2; o = quad([(-a, -.021, -b), (a, -.021, -b), (a, -.021, b), (-a, -.021, b)], m, [(0, 0), (1, 0), (1, 1), (0, 1)]); o.matrix_world = M; o = block(-a - rim, a + rim, -.02, .02, -b - rim, b + rim, mat("case", (.02, .02, .022), rough=.3)); o.matrix_world = M
def monitor(x, y, z, rot=0.0, w=.56):
    """a computer screen with windows and lines of text, on a stand"""
    n = f"desk{R.randint(0, 3)}"; im = bpy.data.images.get(n)
    if im is None:
        g = np.zeros((108, 192, 4), np.float32); g[..., 3] = 1; r = np.random.default_rng(int(n[-1])); g[..., :3] = [(.05, .10, .20), (.80, .82, .85), (.10, .11, .13), (.86, .86, .84)][int(n[-1])]
        for _ in range(3): a_, b_ = r.integers(4, 60), r.integers(10, 50); w_, h_ = r.integers(60, 125), r.integers(35, 56); g[b_:b_ + h_, a_:a_ + w_, :3] = r.choice([.93, .16, .97]); [g.__setitem__((slice(k, k + 1), slice(a_ + 4, a_ + 4 + int(r.integers(8, w_ - 8))), slice(0, 3)), r.choice([.30, .45, .6])) for k in range(b_ + 4, b_ + h_ - 3, 3)]
        im = bpy.data.images.new(n, 192, 108); im.pixels.foreach_set((g ** np.array([1 / 2.2] * 3 + [1])).astype(np.float32).ravel()); im.filepath_raw = f"{OUT}/{n}.png"; im.file_format = "PNG"; im.save()
    h = w * .5625; picture(x, y, z + .13 + h / 2, w, h, f"{OUT}/{n}.png", rot, .9, .008); k = mat("st", (.05, .05, .055), rough=.4); o = block(-.02, .02, .0, .03, 0, .2, k); o.matrix_world = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(rot), 4, "Z"); o = block(-.11, .11, -.08, .09, 0, .012, k); o.matrix_world = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(rot), 4, "Z")
    block(x - .22, x + .2, y - .33, y - .20, z, z + .02, mat("kb", (.06, .06, .065) if R.random() < .6 else (.75, .75, .74)))
CLOTH = [(.70, .69, .66), (.03, .03, .035), (.035, .05, .11), (.16, .17, .19), (.45, .37, .27), (.34, .05, .05), (.10, .15, .11), (.42, .47, .55), (.55, .33, .20), (.60, .50, .48), (.12, .09, .07), (.62, .56, .40)]
def sheet(P, F, c, name="cloth"):
    d = bpy.data.meshes.new("c"); d.from_pydata(P, [], F); m = mat(name, c, rough=.95); d.materials.append(m); d.polygons.foreach_set("use_smooth", [True] * len(F)); o = bpy.data.objects.new("c", d); SC.collection.objects.link(o); return o
def garment(x, y, z, rot, c, long=.72, wide=.44, thick=.05):
    """a shirt, jacket or dress on its hanger, hem slightly waved; z is the rail"""
    nu, nv = 13, 12; P = []; F = []; a = math.radians(rot); ph = R.uniform(0, 6)
    for side in (1, -1):
        for j in range(nv):
            t = j / (nv - 1); w = wide * (min(1.0, .25 + t * 6) if t < .13 else 1.0 + .10 * (t - .13)) / 2; zz = z - .05 - t * long
            for i in range(nu): u = i / (nu - 1) * 2 - 1; q = side * thick * .5 * math.sqrt(max(0, 1 - u * u)) * (.7 + .5 * t) + .014 * t * math.sin(u * 7 + ph); lx = u * w; dz = -.05 * abs(u) if t < .13 else 0; P.append((x + math.cos(a) * lx - math.sin(a) * q, y + math.sin(a) * lx + math.cos(a) * q, zz + dz))
    for s_ in range(2):
        for j in range(nv - 1):
            for i in range(nu - 1): k = s_ * nu * nv + j * nu + i; F.append((k, k + 1, k + nu + 1, k + nu))
    sheet(P, F, c); m = mat("wire", (.7, .7, .7), rough=.3, metal=1.0); block(x - .004, x + .004, y - .004, y + .004, z - .06, z + .01, m)
def rail(x0, y0, x1, y1, z=1.62, full=1.0, feet=True):
    """a clothes rail with garments hanging side by side"""
    m = mat("rail", (.03, .03, .03), rough=.35, metal=.8); L = math.hypot(x1 - x0, y1 - y0); a = math.degrees(math.atan2(y1 - y0, x1 - x0)); o = block(0, L, -.013, .013, -.013, .013, m); o.matrix_world = Matrix.Translation((x0, y0, z)) @ Matrix.Rotation(math.radians(a), 4, "Z")
    if feet:
        for x, y in ((x0, y0), (x1, y1)): block(x - .013, x + .013, y - .013, y + .013, 0, z, m)
    t = .06; c = R.choice(CLOTH); lg = R.uniform(.62, .95)
    while t < L - .05:
        if R.random() < .3: c = R.choice(CLOTH); lg = R.choice([.62, .7, .75, .95, 1.05])
        if R.random() < full: garment(x0 + (x1 - x0) * t / L, y0 + (y1 - y0) * t / L, z, a + 90 + R.uniform(-7, 7), tuple(min(.8, k * R.uniform(.85, 1.15)) for k in c), lg)
        t += R.uniform(.045, .085)
def folded(x, y, z, n, c, w=.27, d=.32):
    """a pile of folded shirts"""
    for i in range(n):
        e = .012; h = .026; z0 = z + i * h; j = R.uniform(-.006, .006); P = []; F = []
        for zz, k in ((z0, 1.0), (z0 + .006, 1.03), (z0 + h - .007, 1.03), (z0 + h, .97)): P += [(x + j + sx * (w / 2) * k, y + sy * (d / 2) * k, zz) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        for l_ in range(3): F += [(l_ * 4 + q, l_ * 4 + (q + 1) % 4, l_ * 4 + 4 + (q + 1) % 4, l_ * 4 + 4 + q) for q in range(4)]
        F.append((12, 13, 14, 15)); k = c if not isinstance(c, list) else R.choice(c); o = sheet(P, F, tuple(min(.8, v * R.uniform(.9, 1.1)) for v in k)); o.data.polygons.foreach_set("use_smooth", [False] * len(F))
V = [("ceramic_vase_01", None, .8), ("ceramic_vase_02", None, .9), ("ceramic_vase_04", None, .8), ("brass_vase_01", None, .42), ("antique_ceramic_vase_01", None, .75)]
BOOKS = [("#",)]
WINE = [("wine_bottles_01", i, 1.0) for i in range(4)]; FRUIT = [("food_apple_01", None, 1.0), ("food_lime_01", None, 1.1), ("lemon", None, 1.1), ("food_pomegranate_01", None, 1.0)]
CANS = [("russian_food_cans_01", i, 1.15) for i in range(3)] + [("long_life_food", i, 1.0) for i in range(4)]
def heap(x, y, z, w, d, n, s=1.0, layers=2):
    f = [g for g in FRUIT if g[0] == n][0]; e = .085 * s
    for k in range(layers):
        for i in range(int((w - k * e) / e)):
            for j in range(int((d - k * e) / e)): put(n, x - w / 2 + (i + .5 + k * .5) * e + R.uniform(-.008, .008), y - d / 2 + (j + .5 + k * .5) * e + R.uniform(-.008, .008), z + k * e * .75, R.uniform(0, 360), s * R.uniform(.9, 1.08))
def crate(x, y, z, fruit, rot=0): put("plastic_crate_02", x, y, z, rot); heap(x, y, z + .13, .44, .34, fruit, 1.0, 2)

# ---- the rooms: x to the right, y into the room, z up; the window is at y = 0
def cafe(w, d, h):
    shell(w, d, h, mat("w", (.42, .50, .44), rough=.8), mat("f", tex="herringbone_parquet", scale=.55, rough=.35), back=mat("b", (1, .97, .92), tex="interior_tiles", scale=.8, rough=.25)); c = mat("c", (.10, .065, .045), rough=.4); t = mat("t", tex="marble_01" if os.path.exists(f"{TX}/marble_01/diffuse_1k.jpg") else "marble_tiles", rough=.2)
    block(-1.9, 2.3, d - 1.75, d - 1.15, 0, 1.02, c); block(-1.95, 2.35, d - 1.8, d - 1.1, 1.02, 1.06, t); put("CashRegister_01", 1.75, d - 1.45, 1.06, 12, .75); put("CoffeeCart_01", -1.55, d - .45, 0, 0, 1.0)
    for i, x in enumerate((-1.4, -1.0, -.6, -.2, .2, .6)): put(["carrot_cake", "strawberry_chocolate_cake", "croissant"][i % 3], x, d - 1.5, 1.07, i * 40, [1.1, 1.1, 1.3][i % 3])
    for i in range(5): put("croissant", .85 + (i % 3) * .17, d - 1.55 + (i // 3) * .15, 1.07, 20 + i * 9, 1.2)
    for z in (1.55, 1.95): block(-.4, 2.4, d - .28, d - .02, z, z + .03, c)
    for i in range(17): put(*[("wine_bottles_01", .9), ("ceramic_vase_04", .55), ("ceramic_vase_02", .5), ("brass_vase_01", .3)][i % 4][:1], -.3 + i * .16, d - .15, 1.58 if i % 2 else 1.98, i * 50, [.9, .6, .6, .38][i % 4], part=i if i % 4 == 0 else None)
    for x, y in ((-1.7, 1.2), (1.35, 1.05), (.1, 2.75), (2.0, 3.1)):
        put("round_wooden_table_01", x, y, 0, 0, .62); put("dining_chair_02", x - .62, y + .1, 0, 95 + R.uniform(-9, 9), .92); put("dining_chair_02", x + .62, y - .05, 0, -88 + R.uniform(-12, 12), .92); put("tea_set_01", x, y, .625, R.uniform(0, 300), .5); lamp(x, y, h - 1.0, 28)
        put("hanging_industrial_lamp", x, y, h, 0, .72, hang=True)
    put("potted_plant_01", -2.35, .5, 0, 0, 1.0); put("potted_plant_02", 2.35, .45, 0, 60, 1.1); put("standing_chalkboard_01", -.4, .62, 0, 8, .75); panel(0, d - 1.4, h, 2.2, .3, 90)
    person("f0", "sit", "0.3", -1.7 + .62, 1.2 - .05, 270); person("m1", "sit", "0.5", 1.35 - .62, 1.15, 95); person("f2", "sit", "0.7", .1 - .62, 2.85, 95); person("m5", "sit", "0.2", .1 + .62, 2.7, 268); person("f6", "idle", "0.2", .6, d - .75, 0)
def books(w, d, h):
    shell(w, d, h, mat("w", (.62, .50, .36), rough=.9), mat("f", tex="wood_floor_worn", scale=.5, rough=.5))
    for x in (-1.85, -.42, 1.01): put("wooden_bookshelf_worn", x, d - .33, 0, 0, 1.05); fill(x, d - .33, 1.36, 2.35, BOOKS, depth=.08, full=.97)
    put("vintage_grandfather_clock_01", 2.15, d - .3)
    for s, r in ((-1, 90), (1, -90)):
        for y in (2.0, 3.45, 4.9): put("wooden_bookshelf_worn", s * (w / 2 - .33), y, 0, r, 1.05); fill(s * (w / 2 - .33), y, 1.36, 2.35, BOOKS, rot=r, depth=.08, full=.97)
    for x, y in ((-.7, 1.35), (.75, 3.2)):
        put("WoodenTable_01", x, y, 0, 0, 1.15); 
        for i in range(5):
            for j in (-.17, .15):                                                          # piles of the same title, covers up
                c = mat("cv", R.choice(SPINES), rough=.4); px, py, n = x - .82 + i * .41 + R.uniform(-.03, .03), y + j, R.randint(1, 7); block(px - .075, px + .075, py - .11, py + .11, .64, .64 + n * .028, c); block(px - .045, px + .045, py - .02, py + .05, .64 + n * .028, .641 + n * .028, mat("lb", (.7, .66, .5)))
    put("ArmChair_01", 1.35, 1.35, 0, -25); put("side_table_tall_01" if os.path.isdir(f"{MD}/side_table_tall_01") else "side_table_01", 2.05, 1.0, 0, 0, .9); put("industrial_pipe_lamp", 2.05, 1.0, .5, 0, 1.0); lamp(2.05, .95, 1.0, 14)
    for x, y in ((-1.2, 1.6), (1.2, 1.6), (0, 3.9)): put("modern_ceiling_lamp_01", x, y, h, 0, .8, hang=True); lamp(x, y, h - 1.0, 60)
    person("f5", "look", "0.4", -1.2, 4.6, 170); person("m7", "text", "0.5", .55, 4.4, 30)
def wine(w, d, h):
    shell(w, d, h, mat("w", (.9, .82, .74), tex="red_brick_03", scale=.45, rough=.9), mat("f", (.8, .75, .7), tex="wood_floor_worn", scale=.45, rough=.45), ceil=mat("c", (.20, .15, .12), rough=.8))
    for x in (-1.45, .95): put("steel_frame_shelves_03", x, d - .4, 0, 0, 1.0); fill(x, d - .4, 2.2, 2.6, WINE, full=.93, step=.25, gap=.015); fill(x, d - .4, 2.2, 2.6, WINE, full=.9, step=.25, gap=.015, depth=.2, probe=.4)
    for s, r in ((-1, 90), (1, -90)):
        for y in (2.6, 4.2): put("wooden_bookshelf_worn", s * (w / 2 - .32), y, 0, r); fill(s * (w / 2 - .32), y, 1.28, 2.3, WINE, rot=r, full=.95, step=.2, depth=.1, gap=.02)
    for x, y in ((-1.7, 1.0), (1.75, 1.2), (.2, 3.0)): put("wine_barrel_01", x, y, 0, R.uniform(0, 90)); [put("wine_bottles_01", x + .2 * math.cos(k * 1.26), y + .2 * math.sin(k * 1.26), .872, k * 40, 1, part=k) for k in range(5)]
    for x, y in ((-.6, .75), (.35, .95)): put("wooden_crate_01", x, y, 0, R.uniform(-15, 15), .9); [put("wine_bottles_01", x - .25 + k * .1, y, .32, k * 50, 1, part=k) for k in range(6)]
    for x, y in ((-1.6, 1.4), (0, 2.6), (1.6, 1.6), (0, 4.6)): put("hanging_industrial_lamp", x, y, h, 0, .7, hang=True); lamp(x, y, h - 1.05, 46, (1, .72, .45))
    person("m4", "talk", "0.3", .9, 4.3, -60); person("f3", "stand", "0.2", 1.6, 4.35, 60)
def plants(w, d, h):
    shell(w, d, h, mat("w", (.93, .93, .90), tex="white_plaster_02", scale=.4, rough=.9), mat("f", tex="terrazzo_tiles", scale=.5, rough=.35), back=mat("b", (.95, .88, .84), tex="red_brick_03", scale=.45, rough=.9)); P = [("potted_plant_01", 1.0), ("potted_plant_02", 1.0), ("potted_plant_04", 1.7), ("potted_plant_01", 1.35), ("potted_plant_02", 1.4)]
    for x in (-1.5, 1.1): put("steel_frame_shelves_03", x, d - .4); fill(x, d - .4, 2.2, 2.6, [("potted_plant_04", None, 1.2), ("potted_plant_04", None, 1.5), ("planter_pot_clay", None, .9), ("ceramic_vase_02", None, .9), ("potted_plant_02", None, .42), ("potted_plant_01", None, .30)], full=.95, step=.8, gap=.05)
    for i in range(15): n, s = R.choice(P); put(n, -2.3 + (i % 8) * .66 + R.uniform(-.1, .1), .55 + (i // 8) * .75 + R.uniform(-.15, .15), 0, R.uniform(0, 360), s * R.uniform(.8, 1.1))
    put("WoodenTable_01", 0, 3.0, 0, 0, 1.2)
    for i in range(7): n, s = R.choice(P); put(n, -.9 + i * .3, 3.0 + R.uniform(-.1, .1), .66, R.uniform(0, 360), s * .55)
    for y in (2.2, 3.1, 4.0): put("planter_box_01", -2.15, y, 0, 90); put("potted_plant_02", -2.15, y - .2, .3, 40 * y, .9); put("potted_plant_02", -2.15, y + .22, .3, 90 * y, .8); put("potted_plant_01", 2.2, y, 0, 60 * y, 1.25)
    put("watering_can_metal_01", .9, 2.2, 0, 30, 1.4); put("wicker_basket_01", -.9, 2.2)
    for x in (-1.3, 1.3): panel(x, 2.4, h, .3, 3.4, 150, (1, .97, .92))
    person("f1", "idle", "0.4", 1.15, 3.9, 20)
def furniture(w, d, h):
    shell(w, d, h, mat("w", (.80, .76, .70), rough=.9), mat("f", tex="laminate_floor_02", scale=.4, rough=.35), back=mat("b", (.16, .22, .26), rough=.9)); r = mat("r", (.55, .50, .44), tex="dirty_carpet", scale=.5, rough=1.0); block(-1.9, 1.6, .5, 2.6, 0, .015, r)
    put("sofa_03", -.3, 2.15, 0, 0, .92); put("coffee_table_round_01", -.2, 1.05, 0, 0, .8); put("mid_century_lounge_chair", 1.75, 1.0, 0, -140 + 180, .95); put("modern_arm_chair_01", -2.0, 1.1, 0, 60, .95); put("ceramic_vase_01", -.2, 1.05, .4, 0, .7); put("throw_pillows_01", -.3, 2.0, .45, 0, .6)
    put("modern_wooden_cabinet", -.9, d - .35); put("ceramic_vase_02", -1.7, d - .35, .69); put("industrial_pipe_lamp", -.3, d - .35, .69, 20, 1.2); put("drawer_cabinet", 1.75, d - .35); fill(1.75, d - .35, 1.0, 2.0, V + BOOKS, zmin=.9, full=.7, gap=.08)
    put("sofa_02", 1.4, 3.6, 0, -35); put("side_table_01", 2.3, 2.9, 0, 0); put("vintage_day_bed", -1.75, 3.9, 0, 40, .95); put("modern_coffee_table_01", -.2, 3.5, 0, 60)
    for x, n, z in ((-1.7, "fancy_picture_frame_01", 1.9), (-.6, "fancy_picture_frame_02", 1.75), (.35, "hanging_picture_frame_03", 1.9)): put(n, x, d - .05, z, 0, 1.15)
    put("potted_plant_01", 2.35, .5, 0, 0, 1.3); put("Chandelier_01", -.2, 1.5, h, 0, 1.1, hang=True); lamp(-.2, 1.5, h - .95, 120)
    for x, y in ((-1.6, 4.0), (1.5, 4.2), (1.9, 1.9)): put("modern_ceiling_lamp_01", x, y, h, 0, .9, hang=True); lamp(x, y, h - 1.1, 60)
    person("m8", "look", "0.2", .55, 4.9, 150); person("f4", "stand", "0.6", 1.1, 5.0, 190)
def electro(w, d, h):
    shell(w, d, h, mat("w", (.72, .74, .77), rough=.8), mat("f", (.75, .75, .78), tex="floor_tiles_06", scale=.5, rough=.3), back=mat("b", (.05, .06, .09), rough=.7)); G = [("boombox", None, .85), ("vintage_radio_transceiver", None, .7), ("gaming_console", None, 1.1), ("Camera_01", None, 1.7), ("cassette_player", None, 1.4), ("vintage_microwave", None, .5), ("Camera_01", None, 1.5)]; T = sorted(os.listdir(SCREENS)); k = mat("k", (.86, .87, .88), rough=.4); ti = lambda i: f"{SCREENS}/{T[i % len(T)]}"
    for i in range(6): sz = [1.45, 1.22, 1.45, 1.1, 1.3, 1.1][i]; picture(-1.72 + (i % 3) * 1.72, d - .05, 2.05 if i < 3 else 1.12, sz, sz * .5625, ti(i))
    block(-2.5, 2.5, d - .45, d - .04, 0, .55, k); [put(g[0], -2.1 + i * .62, d - .28, .55, R.uniform(-8, 8), g[2]) for i, g in enumerate(G)]
    for x, y in ((-1.25, 1.35), (1.15, 1.2), (-.05, 3.2)):
        block(x - .8, x + .8, y - .3, y + .3, 0, .86, k); block(x - .82, x + .82, y - .32, y + .32, .86, .885, mat("t", (.12, .12, .13), rough=.25))
        for j in range(4):
            u = x - .58 + j * .39
            if (j + int(y)) % 3: M = mat("lap", (.62, .63, .65), rough=.3, metal=.8); block(u - .15, u + .15, y - .16, y + .06, .886, .9, M); picture(u, y + .10, 1.0, .29, .185, ti(j + int(y * 5)), 0, 1.2, .006)
            else: g = R.choice(G); put(g[0], u, y, .886, R.uniform(-14, 14), g[2] * .9)
    for s_, r in ((-1, 90), (1, -90)):
        for y in (2.3, 4.0): put("steel_frame_shelves_02", s_ * (w / 2 - .3), y - .35, 0, r); fill(s_ * (w / 2 - .3), y - .35, .58, 2.4, G, rot=r, full=1, step=.9); put("steel_frame_shelves_02", s_ * (w / 2 - .3), y + .3, 0, r); fill(s_ * (w / 2 - .3), y + .3, .58, 2.4, G, rot=r, full=1, step=.9)
    person("m2", "idle", "0.5", 1.0, 4.4, 160); person("f4", "stand", "0.6", .25, 4.35, 200)
    for x in (-1.4, 1.4): panel(x, 1.6, h, .25, 1.8, 110, (.92, .96, 1)); panel(x, 4.3, h, .25, 1.8, 110, (.92, .96, 1))
def fashion(w, d, h):
    shell(w, d, h, mat("w", (.84, .82, .78), rough=.9), mat("f", tex="laminate_floor_02", scale=.4, rough=.3), back=mat("b", (.90, .84, .80), tex="red_brick_03", scale=.45, rough=.9)); T = mat("t", tex="wood_floor", scale=.7, rough=.5)
    for x, n, c, p, r in ((-1.75, "f3", "stand", "0.2", 12), (-1.05, "m0", "stand", "0.4", -8), (1.55, "f7", "stand", "0.8", -14)): block(x - .3, x + .3, .55, 1.1, 0, .07, mat("pl", (.86, .85, .83), rough=.5)); person(n, c, p, x, .82, r, .07, doll=True)
    block(-.75, 1.05, 2.05, 2.95, .78, .83, T); [block(x - .03, x + .03, y - .03, y + .03, 0, .78, T) for x in (-.68, .98) for y in (2.12, 2.88)]
    for i in range(5): [folded(-.52 + i * .335, 2.28 + j * .42, .83, R.randint(3, 8), R.choice(CLOTH)) for j in range(2)]
    rail(-w / 2 + .42, 1.7, -w / 2 + .42, 3.4); rail(-w / 2 + .42, 3.7, -w / 2 + .42, 5.6); rail(w / 2 - .42, 1.6, w / 2 - .42, 3.3); rail(w / 2 - .42, 3.6, w / 2 - .42, 5.6); rail(-1.4, d - .5, .1, d - .5, 1.75)
    for z in (.5, .95, 1.4, 1.85): block(.45, 2.15, d - .42, d - .02, z, z + .03, T); [folded(.62 + i * .33, d - .22, z + .03, R.randint(3, 9), R.choice(CLOTH)) for i in range(5)]
    put("ornate_mirror_01", w / 2 - .05, 5.9, 1.2, -90, 2.0) if 0 else None; block(-.4, .5, 4.6, 5.0, 0, .95, mat("ct", (.10, .10, .11), rough=.4)); person("f6", "idle", "0.2", .05, 5.25, 0); person("f2", "talk", "0.6", 1.3, 3.7, 70); put("potted_plant_01", 2.35, .5, 0, 0, 1.2)
    for x, y in ((-1.6, .9), (.1, 1.5), (1.6, .9), (-1.3, 3.4), (1.3, 3.4), (0, 5.2)): lamp(x, y, h - .12, 46, (1, .90, .78), .05); block(x - .05, x + .05, y - .05, y + .05, h - .1, h - .01, mat("sp", (.04, .04, .04)))
def barber(w, d, h):
    shell(w, d, h, mat("w", (.88, .86, .82), rough=.7), mat("f", (.9, .9, .9), tex="marble_tiles", scale=.5, rough=.2), back=mat("b", (.12, .20, .20), rough=.5)); m = mat("m", (.95, .95, .95), rough=.02, metal=1.0); k = mat("k", (.09, .06, .045), rough=.35)
    for i, x in enumerate((-1.75, -.15, 1.45)): put("BarberShopChair_01", x, d - 2.0, 0, 180 + R.uniform(-12, 12), .95); block(x - .45, x + .45, d - .42, d - .02, .78, .84, k); block(x - .36, x + .36, d - .03, d - .015, 1.1, 2.15, m); block(x - .40, x + .40, d - .015, d - .005, 1.06, 2.19, k); put("spray_paint_bottles", x - .28, d - .2, .84, 20, .8); put("ceramic_vase_04", x + .28, d - .2, .84, 0, .6); lamp(x, d - .5, 2.45, 26, (1, .88, .74))
    put("sofa_02", -1.35, 1.35, 0, 160); put("coffee_table_round_01", .35, 1.35, 0, 0, .6); put("GreenChair_01", 1.7, 1.3, 0, 200); put("vintage_cabinet_01", w / 2 - .36, 2.6, 0, -90, .9); put("potted_plant_01", 2.3, .5, 0, 0, 1.2); put("potted_plant_02", -2.35, .5); put("wall_clock", 2.25, d - .05, 1.9, 0, 1.4); [put("fancy_picture_frame_02", -w / 2 + .06, y, 1.5, 90, .9) for y in (2.0, 3.0, 4.0)]
    for x, y in ((-1.4, 1.4), (1.4, 1.4), (0, 3.3)): put("modern_ceiling_lamp_01", x, y, h, 0, .9, hang=True); lamp(x, y, h - 1.1, 62)
    person("m0", "stand", "0.4", .45, d - 1.55, 120); person("m5", "sit", "0.2", -1.35, 1.42, 180)
def grocer(w, d, h):
    shell(w, d, h, mat("w", (.90, .89, .84), tex="white_plaster_02", scale=.4, rough=.8), mat("f", (.95, .92, .88), tex="brown_floor_tiles", scale=.45, rough=.4)); b = mat("b", tex="wood_floor", scale=.6, rough=.7); F = ["food_apple_01", "food_lime_01", "lemon", "food_pomegranate_01"]
    for row, y in enumerate((.75, 1.25)):
        block(-2.4, 2.0, y - .26, y + .24, 0, .38 + row * .24, b)
        for i in range(8): crate(-2.12 + i * .545, y, .385 + row * .24, F[(i // 2 + row) % 4])
    put("bananas", -.2, 1.75, .62, 0, 1.0)
    for x in (-1.55, 1.0): put("steel_frame_shelves_03", x, d - .4); fill(x, d - .4, 2.25, 2.7, CANS, full=1.0, step=.12, gap=.012); fill(x, d - .4, 2.25, 2.7, CANS, full=1.0, step=.12, gap=.012, depth=.22, probe=.5)
    for s, r in ((-1, 90), (1, -90)):
        for y in (2.9, 4.3): put("wooden_bookshelf_worn", s * (w / 2 - .32), y, 0, r); fill(s * (w / 2 - .32), y, 1.28, 2.3, CANS + WINE, rot=r, full=1, step=.12, depth=.12, gap=.012)
    put("painted_wooden_cabinet", .5, 3.3, 0, 0, .95); put("CashRegister_01", .5, 3.3, 1.12, 0, .8); put("cardboard_box_01", -1.3, 3.2, 0, 20); put("cardboard_box_01", -1.25, 3.25, .34, -10, .9); put("wicker_basket_01", 1.6, 2.4, 0, 20, 1.3); put("plastic_crate_01", 1.65, 2.9, 0, 5)
    for x in (-1.3, 1.3): panel(x, 1.6, h, .22, 2.4, 140, (1, .98, .94)); panel(x, 4.6, h, .22, 2.0, 100, (1, .98, .94))
    person("f2", "talk", "0.6", .5, 4.0, 0); person("m2", "idle", "0.5", -.9, 2.6, 150)
def antiques(w, d, h):
    shell(w, d, h, mat("w", (.30, .10, .09), rough=.9), mat("f", tex="herringbone_parquet", scale=.5, rough=.35)); put("vintage_cabinet_01", -1.6, d - .4); fill(-1.6, d - .4, 1.7, 2.2, V, zmin=.8, full=.6); put("GothicBed_01", .4, 3.9, 0, 0, .95) if 0 else None
    put("ClassicConsole_01", .35, d - .35); put("mantel_clock_01", .35, d - .35, .95, 0, 1.3); put("marble_bust_01", -.15, d - .35, .95); put("brass_vase_01", .85, d - .35, .95, 0, .8); put("vintage_grandfather_clock_01", 1.55, d - .3); put("Shelf_01", 2.2, d - .25, 0, 0, 1.0); fill(2.2, d - .25, .9, 2.1, V + BOOKS, full=.9)
    for x, z, n, s in ((-.45, 1.85, "fancy_picture_frame_01", 1.4), (.45, 1.75, "fancy_picture_frame_02", 1.0), (1.05, 2.4, "hanging_picture_frame_03", 1.0), (-.35, 2.45, "fancy_picture_frame_02", .8)): put(n, x, d - .05, z, 0, s)
    for y, z, n, s in ((2.0, 1.6, "fancy_picture_frame_01", 1.7), (3.2, 1.5, "ornate_mirror_01", 1.4), (4.4, 1.6, "fancy_picture_frame_02", 1.3)): put(n, -w / 2 + .06, y, z, 90, s); put(n, w / 2 - .06, y + .3, z, -90, s)
    put("ArmChair_01", -1.7, 1.35, 0, 30); put("Sofa_01", .3, 2.6, 0, -8); put("CoffeeTable_01", .15, 1.45, 0, 0, .9); put("tea_set_01", .15, 1.45, .47, 0, .8); put("GreenChair_01", 1.85, 1.5, 0, -40); put("marble_bust_01", -2.2, .55, 0, 0, 1.3); put("antique_ceramic_vase_01", 2.25, .6, 0, 0, 1.6); put("vintage_suitcase", -.9, .6, 0, 10, .8, part=0); put("Ukulele_01", 1.2, .6, 0, 10, 1.4); put("brass_vase_01", .55, .5, 0, 0, 1.2)
    for x, y in ((0, 1.8), (0, 4.2)): put("Chandelier_01", x, y, h, 0, 1.0, hang=True); lamp(x, y, h - .95, 130, (1, .78, .52))
def lobby(w, d, h):
    shell(w, d, h, mat("w", (.86, .85, .82), rough=.4), mat("f", tex="marble_tiles", scale=.4, rough=.12), back=mat("b", (.42, .27, .17), tex="wood_floor", scale=.5, rough=.4)); k = mat("k", (.06, .06, .065), rough=.3); block(-1.3, 1.3, d - 1.7, d - 1.0, 0, 1.08, k); block(-1.4, 1.4, d - 1.75, d - .95, 1.08, 1.12, mat("t", tex="marble_tiles", rough=.15)); put("classic_laptop", .5, d - 1.3, 1.12, 180, .6)
    put("sofa_02", -1.5, 1.7, 0, 90 + 0); put("sofa_02", 1.6, 1.7, 0, -90); put("coffee_table_round_01", .05, 1.7, 0, 0, .8); put("potted_plant_02", .05, 1.7, .39, 0, .5)
    for x in (-2.2, 2.2): put("potted_plant_01", x, .5, 0, x * 40, 1.5); put("potted_plant_01", x, d - .6, 0, x * 70, 1.6)
    for x in (-1.6, 0, 1.6): panel(x, 1.8, h, .9, .9, 95, (1, .97, .93)); panel(x, 4.4, h, .9, .9, 95, (1, .97, .93))
    person("f3", "stand", "0.2", -.3, d - .75, 0); person("m6", "stand", "0.7", .35, d - 2.3, 170); person("m3", "sit", "0.8", -1.45, 1.75, 90)
def living(w, d, h):
    shell(w, d, h, mat("w", (.78, .74, .66), rough=.9), mat("f", tex="laminate_floor_02", scale=.45, rough=.4)); block(-1.1, 1.2, 1.6, 3.1, 0, .012, mat("r", (.35, .40, .48), tex="dirty_carpet", scale=.6, rough=1)); put("sofa_03", .2, d - .75, 0, 0, .85); put("modern_coffee_table_01", .1, 2.3, 0, 90, 1.0); put("drawer_cabinet", -1.35, d - .3, 0, 0, .85); fill(-1.35, d - .3, .85, 1.75, V + BOOKS, zmin=.7, full=.8, gap=.05); put("modern_arm_chair_01", 1.35, 1.6, 0, -60, .9); put("potted_plant_01", 1.5, d - .5, 0, 0, 1.15); put("fancy_picture_frame_01", .3, d - .05, 1.55, 0, 1.6); put("potted_plant_04", -.1, 2.3, .4)
    put("modern_ceiling_lamp_01", .1, 2.4, h, 0, .75, hang=True); lamp(.1, 2.4, h - .9, 90); put("industrial_pipe_lamp", -1.3, 1.2, .55, 60, 1.1); put("side_table_01", -1.35, 1.2); lamp(-1.3, 1.15, 1.05, 20)
    person("f1", "sit", "0.1", .6, d - .72, 0)
def parlour(w, d, h):
    shell(w, d, h, mat("w", (.36, .44, .40), rough=.9), mat("f", tex="herringbone_parquet", scale=.5, rough=.35)); put("Sofa_01", -.3, d - .6); put("vintage_cabinet_01", 1.3, d - .36, 0, 0, .75); put("CoffeeTable_01", -.3, 2.6, 0, 0, .75); put("ArmChair_01", -1.35, 2.0, 0, 50, .9); put("wooden_bookshelf_worn", w / 2 - .3, 2.2, 0, -90, .95); fill(w / 2 - .3, 2.2, 1.2, 2.1, BOOKS, rot=-90, depth=.08, full=.95); put("fancy_picture_frame_01", -.8, d - .05, 1.5, 0, 1.3); put("fancy_picture_frame_02", .1, d - .05, 1.45, 0, .9); put("vintage_grandfather_clock_01", -1.5, d - .28, 0, 0, .95); put("Chandelier_01", 0, 2.3, h, 0, .75, hang=True); lamp(0, 2.3, h - .8, 95, (1, .78, .52)); put("ceramic_vase_01", -.3, 2.6, .4, 0, .8)
def kitchen(w, d, h):
    shell(w, d, h, mat("w", (.90, .88, .80), rough=.8), mat("f", tex="brown_floor_tiles", scale=.5, rough=.4), back=mat("b", tex="interior_tiles", scale=.8, rough=.3)); c = mat("c", (.62, .68, .66), rough=.5); t = mat("t", (.20, .19, .18), rough=.3); put("electric_stove", -.35, d - .35); block(-1.75, -.62, d - .6, d, 0, .86, c); block(-.08, 1.0, d - .6, d, 0, .86, c); block(-1.75, -.61, d - .62, d, .86, .9, t); block(-.09, 1.0, d - .62, d, .86, .9, t); [(block(a + .004, a + .33, d - .34, d, 1.5, 2.2, c), block(a + .16, a + .17, d - .36, d - .34, 1.53, 1.62, t)) for a in (-1.75, -1.41, -1.07, 0, .34, .68)]; [(block(a + .004, a + .36, d - .615, d - .6, .10, .84, c), block(a + .12, a + .24, d - .635, d - .615, .78, .795, t)) for a in (-1.75, -1.38, -1.0, -.08, .29, .65)]; put("vintage_microwave", .5, d - .3, .9, 0, .55); put("wine_bottles_01", -1.0, d - .25, .9, 0, .9, part=0); put("food_apple_01", -1.4, d - .35, .9); put("painted_wooden_cabinet", 1.4, d - 1.4, 0, -90, .9)
    put("dining_table", -.1, 1.9, 0, 0, .78); [put("dining_chair_02", x, y, 0, r, .9) for x, y, r in ((-.6, 1.25, 180), (.4, 1.2, 175), (-.6, 2.6, 5), (.45, 2.6, -8))]; put("potted_plant_04", -.1, 1.9, .68, 0, 1.0); put("hanging_industrial_lamp", -.1, 1.9, h, 0, .6, hang=True); lamp(-.1, 1.9, h - .9, 80); put("wall_clock", -.35, d - .03, 1.75, 0, 1.1)
def bedroom(w, d, h):
    shell(w, d, h, mat("w", (.60, .58, .66), rough=.9), mat("f", tex="wood_floor", scale=.5, rough=.5)); block(-.55, 1.15, d - 2.15, d - .1, .16, .36, mat("bd", (.30, .19, .11), rough=.5)); block(-.60, 1.20, d - .1, d - .02, .0, 1.15, mat("hb", (.33, .30, .28), rough=.9)); block(-.53, 1.13, d - 2.12, d - .12, .36, .56, mat("ma", (.86, .85, .82), rough=.95)); block(-.58, 1.18, d - 2.17, d - .75, .40, .63, mat("du", (.20, .27, .38), rough=.95)); block(-.58, 1.18, d - .95, d - .72, .60, .645, mat("fo", (.88, .87, .84), rough=.95)); put("throw_pillows_01", .3, d - .42, .56, 0, 1.0); block(-.35, .25, d - .33, d - .12, .56, .92, mat("pi", (.9, .89, .86), rough=.95)); block(.36, .96, d - .33, d - .12, .56, .92, mat("pi", (.9, .89, .86), rough=.95)); put("side_table_01", -.85, d - .4, 0, 0, .9); put("industrial_pipe_lamp", -.85, d - .4, .5, 20, 1.0); lamp(-.8, d - .5, .95, 22); put("painted_wooden_cabinet", -1.4, 2.2, 0, 90, 1.0); put("ornate_mirror_01", -w / 2 + .05, 2.2, 1.35, 90, 1.2); put("GreenChair_01", 1.35, 1.5, 0, -60, .9); put("fancy_picture_frame_02", .35, d - .05, 1.65, 0, 1.0); put("hanging_picture_frame_03", -.6, d - .05, 1.6); put("potted_plant_02", 1.5, d - .4, 0, 0, .8); put("lantern_chandelier_01", 0, 2.0, h, 0, .7, hang=True); lamp(0, 2.0, h - .75, 70)
def office(w, d, h):
    shell(w, d, h, mat("w", (.84, .85, .85), rough=.8), mat("f", (.36, .39, .43), tex="dirty_carpet", scale=.4, rough=1), ceil=mat("c", (.88, .88, .87), rough=.9)); t = mat("t", (.80, .79, .76), rough=.4); q = mat("q", (.10, .10, .11), rough=.4)
    for y in (1.3, 3.3, 5.3):
        for x in (-1.4, 1.2):
            block(x - .8, x + .8, y - .38, y + .38, .71, .74, t); [block(u - .02, u + .02, v - .02, v + .02, 0, .71, q) for u in (x - .76, x + .76) for v in (y - .34, y + .34)]; monitor(x - .30, y + .1, .74, R.uniform(-6, 10)); monitor(x + .31, y + .1, .74, R.uniform(-16, 2)); put("stationery_supplies", x + .68, y - .1, .74, 0, .7) if y < 3 else None; put("mid_century_lounge_chair", x, y - .75, 0, 180 + R.uniform(-25, 25), .8)
    person("m3", "sit", "0.8", -1.4, 2.62, 180); person("f1", "sit", "0.1", 1.2, 4.62, 180); person("m6", "stand", "0.7", .2, 5.9, 40)
    for x in (-1.6, .5): put("steel_frame_shelves_03", x, d - .4, 0, 0, .9); fill(x, d - .4, 2.0, 2.3, BOOKS + [("cardboard_box_01", None, .8)], full=.9)
    put("potted_plant_01", 2.2, .7, 0, 0, 1.4); put("potted_plant_01", -2.25, 4.3, 0, 90, 1.3)
    for x in (-1.3, 1.3):
        for y in (1.2, 3.2, 5.2): panel(x, y, h, .55, 1.1, 60, (.95, .98, 1))
def meeting(w, d, h):
    shell(w, d, h, mat("w", (.82, .82, .80), rough=.8), mat("f", (.45, .42, .40), tex="dirty_carpet", scale=.4, rough=1), back=mat("b", (.19, .27, .33), rough=.8)); put("WoodenTable_01", 0, 3.2, 0, 90, 1.7); block(-.62, .62, 1.6, 4.8, .74, .78, mat("t", (.35, .22, .13), rough=.3))
    for y in (2.0, 2.9, 3.8, 4.6): put("modern_arm_chair_01", -1.15, y, 0, 90 + R.uniform(-8, 8), .85); put("modern_arm_chair_01", 1.15, y, 0, -90 + R.uniform(-8, 8), .85)
    put("classic_laptop", .3, 2.5, .78, -90, .55); put("classic_laptop", -.3, 3.6, .78, 80, .55); put("potted_plant_04", 0, 3.1, .78); block(-1.1, 1.1, d - .05, d - .01, .95, 2.25, mat("wb", (.92, .93, .94), rough=.2)); put("potted_plant_01", 2.1, d - .6, 0, 0, 1.5); put("potted_plant_02", -2.1, .6, 0, 0, 1.3); put("modern_wooden_cabinet", -1.95, 5.3, 0, 90, .8)
    for y in (1.6, 3.4, 5.2): panel(0, y, h, 1.8, .3, 90, (1, .98, .95))
    person("m1", "sit", "0.5", -1.05, 2.9, 90); person("f0", "sit", "0.3", 1.05, 3.8, -90); person("m4", "talk", "0.3", .75, d - .7, 25)
ROOMS = [(cafe, 5.4, 6.5, 3.3), (books, 5.4, 6.5, 3.3), (wine, 5.4, 6.5, 3.3), (plants, 5.4, 6.5, 3.3), (furniture, 5.4, 6.5, 3.3), (electro, 5.4, 6.5, 3.3), (barber, 5.4, 6.5, 3.3), (grocer, 5.4, 6.5, 3.3), (antiques, 5.4, 6.5, 3.3), (lobby, 5.4, 6.5, 3.3), (fashion, 5.4, 6.5, 3.3), (living, 3.6, 4.6, 2.7), (parlour, 3.6, 4.6, 2.7), (kitchen, 3.6, 4.6, 2.7), (bedroom, 3.6, 4.6, 2.7), (office, 5.0, 7.0, 3.0), (meeting, 5.0, 7.0, 3.0)]

def render(i):
    f, w, d, h = ROOMS[i]; global R; R = random.Random(i + 3)
    for o in list(SC.collection.objects): bpy.data.objects.remove(o, do_unlink=True)
    f(w, d, h); s = SC; s.render.engine = "CYCLES"; s.cycles.samples = SPP; s.cycles.max_bounces = 6; s.cycles.use_denoising = True; s.cycles.caustics_reflective = False; s.cycles.caustics_refractive = False; s.cycles.sample_clamp_indirect = 3.0; s.render.threads_mode = "FIXED"; s.render.threads = int(os.environ.get("TH", "2"))
    try: s.cycles.denoiser = "OPENIMAGEDENOISE"
    except Exception as e: s.cycles.use_denoising = False
    s.render.resolution_x = SIZE; s.render.resolution_y = int(round(SIZE * h / w)); c = bpy.data.cameras.new("c"); o = bpy.data.objects.new("c", c); s.collection.objects.link(o); s.camera = o; o.location = (0, -d, h / 2); o.rotation_euler = (math.pi / 2, 0, 0); c.sensor_fit = "HORIZONTAL"; c.sensor_width = 36; c.lens = 36 * d / w; c.clip_start = d + .001; c.clip_end = 40
    W = s.world or bpy.data.worlds.new("w"); s.world = W; W.use_nodes = True; W.node_tree.nodes["Background"].inputs[0].default_value = (.75, .85, 1, 1); W.node_tree.nodes["Background"].inputs[1].default_value = .35      # daylight through the window
    s.view_settings.view_transform = "Standard"; s.render.image_settings.file_format = "OPEN_EXR"; s.render.image_settings.color_depth = "16"; s.view_layers[0].use_pass_z = True; s.view_layers[0].use_pass_normal = True; s.view_layers[0].use_pass_diffuse_color = True; s.use_nodes = True; T = s.node_tree; T.nodes.clear(); a = T.nodes.new("CompositorNodeRLayers"); z = T.nodes.new("CompositorNodeOutputFile"); z.base_path = OUT; z.format.file_format = "OPEN_EXR"; z.format.color_depth = "32"; z.file_slots[0].path = f"{f.__name__}_z"; T.links.new(a.outputs["Depth"], z.inputs[0]); z.file_slots.new(f"{f.__name__}_n"); z.file_slots.new(f"{f.__name__}_a"); T.links.new(a.outputs["Normal"], z.inputs[1]); T.links.new(a.outputs["DiffCol"], z.inputs[2]); k = T.nodes.new("CompositorNodeComposite"); T.links.new(a.outputs["Image"], k.inputs[0])
    s.render.filepath = f"{OUT}/{f.__name__}.exr"; bpy.ops.render.render(write_still=True); I = []
    for q in [f"{OUT}/{f.__name__}.exr"] + [f"{OUT}/{f.__name__}_{t}0001.exr" for t in "zna"]: b = bpy.data.images.load(q); b.colorspace_settings.name = "Non-Color"; a_ = np.empty(b.size[0] * b.size[1] * 4, np.float32); b.pixels.foreach_get(a_); I.append(a_.reshape(b.size[1], b.size[0], 4)[::-1, :, :3]); bpy.data.images.remove(b)
    np.savez_compressed(f"{OUT}/{f.__name__}.npz", c=I[0].astype(np.float32), z=I[1][..., 0], n=I[2].astype(np.float16), a=I[3].astype(np.float16)); print("ROOM", f.__name__, len(s.collection.objects), flush=True)
os.makedirs(OUT, exist_ok=True)
for i, r in enumerate(ROOMS):
    if not ONLY or r[0].__name__ in ONLY: render(i)
