"""ship.py out/ : a 42 m expedition yacht, modelled here. Bow to -z, waterline at y = 0. Kind 20 is the hull (boot top, antifouling and name from the shader)."""
import json; from kit import *
OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True); K = Kit(); W = (.80, .80, .78); WH = (W, .22, 0); STEEL = ((.70, .71, .72), .22, 3); BLK = ((.02,) * 3, .5, 0); GL = ((.012, .016, .018), .03, 11); TEAK = ((.34, .22, .125), .6, 13)
# --- hull: z, half beam at the rail, at the waterline, keel, rail height
H = np.array([(-21.0, .06, .0, 4.7, 5.35), (-20.3, .62, .0, 2.9, 5.27), (-19.5, 1.20, .0, 1.2, 5.18), (-18.7, 1.68, .0, .0, 5.10), (-17.6, 2.22, .42, -1.10, 4.98), (-16.0, 2.80, 1.05, -1.85, 4.82), (-13.0, 3.50, 2.15, -2.35, 4.58), (-9.5, 3.95, 3.15, -2.55, 4.36), (-6.0, 4.12, 3.72, -2.6, 4.22), (-4.6, 4.16, 3.85, -2.6, 3.95), (-3.2, 4.18, 3.93, -2.6, 3.35), (-1.8, 4.2, 3.98, -2.6, 2.80), (-.4, 4.2, 4.02, -2.6, 2.58), (4., 4.2, 4.05, -2.55, 2.50), (10., 4.18, 4.0, -2.2, 2.45), (15., 4.08, 3.88, -1.55, 2.42), (19.2, 3.92, 3.66, -.85, 2.42)])
zs = np.unique(np.concatenate([np.linspace(-21, -17.6, 15), np.linspace(-17.6, -6, 24), np.linspace(-6, 0, 14), np.linspace(0, 19.2, 20)])); C = curve(H, zs); rows = []; NV = 26
def half(zq, y):
    b, w, k, r = curve(H, np.atleast_1d(zq))[0]; y = np.asarray(y, float)
    if k >= 0: return np.maximum(b * np.clip((y - k) / max(r - k, 1e-3), 0, 1) ** .72, .0)
    return np.where(y < 0, w * np.maximum(1 - np.clip(y / k, 0, 1) ** 2.4, 0) ** .55, w + (b - w) * np.clip(y / r, 0, 1) ** 1.35)
for z, (b, w, k, r) in zip(zs, C):
    lo = np.linspace(0, 1, 11) ** .8; y = np.concatenate([k + (0 - k) * lo, np.linspace(0, r, NV - 10)[1:]]) if k < -.02 else np.linspace(k, r, NV); rows.append(np.stack([half(z, y), y, np.full(len(y), z)], 1))
HULL = np.array(rows); K.mir = True; K.look((1, 1, 1), .10, 20); K.grid(HULL, False, deg=50., orient=True, tag="hull")
# bulwark inside, cap rail
def deck(z): return 3.30 if z < -4.4 else 1.45
t = .10; IN = []
for z, (b, w, k, r) in zip(zs, C):
    if z > -20.97: y0 = deck(z) - .02; IN.append([(max(half(z, r) - t, .02), r, z), (max(half(z, (r + y0) / 2) - t, .02), (r + y0) / 2, z), (max(half(z, y0) - t, .02), y0, z)])
f = [q for q in IN if q[0][2] < -4.4]; a = [q for q in IN if q[0][2] >= -4.4]; K.look(*WH); K.grid(f, False, deg=50., orient=False, tag="deckw"); K.grid(a, False, deg=50., orient=False, tag="deckw")
K.look((.30, .17, .085), .25, 0); K.grid([[(half(z, r) + .035, r, z), (half(z, r) + .035, r + .05, z), (max(half(z, r) - .15, 0), r + .05, z), (max(half(z, r) - .15, 0), r, z)] for z, (b, w, k, r) in zip(zs, C)], True, (True, True), 30., tag="rail")
K.look((.08,) * 3, .7, 8); K.grid([[(half(z, 1.62) + dx, 1.62 + dy, z) for dx, dy in ((-.02, -.10), (.075, -.06), (.075, .06), (-.02, .10))] for z in np.linspace(-1.5, 19.2, 24)], True, (True, True), 60., tag="fend")
K.mir = False
# transom and swim platform
e = HULL[-1]; ring = np.concatenate([e, e[::-1] * [-1, 1, 1]]); K.look((1, 1, 1), .10, 20); cen = ring.mean(0); K.add(np.concatenate([ring, [cen]]), [(i, (i + 1) % len(ring), len(ring)) for i in range(len(ring))], 20., orient=False, tag="hull"); P_ = K.parts[-1]
if P_["N"][:, 2].mean() < 0: P_["T"] = P_["T"][:, ::-1]; P_["N"] = -P_["N"]
K.look(*TEAK); K.slab([(-3.7, 19.1), (3.7, 19.1), (3.7, 20.3), (3.3, 20.9), (-3.3, 20.9), (-3.7, 20.3)], .42, .52, .03, tag="deck"); K.look(*WH); K.slab([(-3.68, 19.1), (3.68, 19.1), (3.68, 20.28), (3.28, 20.86), (-3.28, 20.86), (-3.68, 20.28)], .20, .42, tag="deckw")
K.mir = True
for i in range(5): K.look(*TEAK); K.box((2.95, .68 + i * .19, 19.75 - i * .28), (.62, .03, .16), tag="deck"); K.look(*WH); K.box((2.95, .30 + i * .19, 19.75 - i * .28), (.62, .35, .14), tag="deckw")
K.mir = False
# --- decks
def outline(z0, z1, ins, y, n=22): zq = np.linspace(z0, z1, n); hb = np.array([max(half(z, y) - ins, .03) for z in zq]); return np.concatenate([np.stack([hb, zq], 1), np.stack([-hb, zq], 1)[::-1]])
K.look(*TEAK); K.slab(outline(-20.0, -4.4, .10, 3.3), 3.22, 3.30, tag="deck"); K.slab(outline(-4.5, 19.15, .10, 1.45), 1.37, 1.45, tag="deck"); K.look(*WH); K.box((0, 2.36, -4.42), (4.0, .92, .05), tag="deckw")
# --- superstructure
def house(z0, z1, hw, y0, y1, front=0., back=0., r=.5, col=WH, tag="house", curveb=0.):
    """walls with rounded corners; front/back: rake in metres over the height"""
    S = []
    for f in (0, 1):
        a, b = z0 + front * f, z1 + back * f; c = [];
        for sx, sz, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
            for q in np.linspace(0, 90, 6): g = np.radians(a0 + q); c.append((sx * (hw - r) + r * np.cos(g), (b if sz > 0 else a) + (-sz * r) + r * np.sin(g)))
        c = np.array(c); c[:, 1] += np.where(c[:, 1] < (a + b) / 2, curveb * (c[:, 0] / hw) ** 2, 0); S.append(np.stack([c[:, 0], np.full(len(c), y0 + (y1 - y0) * f), c[:, 1]], 1))
    K.look(*col); K.grid(S, True, deg=35., tag=tag); return S
def window(c, h, n, frame=.05, tilt=0.):
    """pane with a frame on a wall; n: 'x+', 'z-', ..."""
    ax = 0 if n[0] == "x" else 2; s = 1 if n[1] == "+" else -1; R = np.eye(3)
    if tilt: R = rot((1, 0, 0), tilt) if ax == 2 else rot((0, 0, 1), tilt)
    hv = np.zeros(3); hv[ax] = .03; hv[1] = h[1]; hv[2 - ax] = h[0]; o = np.zeros(3); o[ax] = s * .006; K.look(*GL); K.box(np.asarray(c) + o, hv, R, .02, tag="win"); hv2 = hv.copy(); hv2[ax] = .022; hv2[1] += frame; hv2[2 - ax] += frame; K.look((.05,) * 3, .3, 0); K.box(c, hv2, R, .02, tag="win")
house(-5.2, 9.2, 3.12, 1.45, 4.15, r=.35)
K.mir = True
for z in np.arange(-3.6, 8.0, 2.12): window((3.13, 3.02, z), (.88, .62), "x+")
K.mir = False
for x in (-1.9, 1.9): window((x, 2.75, 9.21), (.95, 1.18), "z+", .06)
K.look(*GL); K.box((0, 2.62, 9.22), (.86, 1.10, .03), tag="win"); K.look(*STEEL); K.box((0, 2.62, 9.25), (.03, 1.1, .02), tag="win")
# upper deck slab with overhang, posts, soffit lights
K.look(*WH); up = [(-3.9, -8.4), (-2.6, -9.6), (2.6, -9.6), (3.9, -8.4), (4.15, -5.5), (4.15, 12.2), (3.7, 13.0), (-3.7, 13.0), (-4.15, 12.2), (-4.15, -5.5)]; K.slab(up, 4.10, 4.32, .06, tag="house"); K.look(*TEAK); K.slab([(x * .965, z * .985 + .06) for x, z in up], 4.32, 4.345, tag="deck")
K.look(*STEEL); K.mir = True
for z in (10.4, 12.2): K.tube([(3.55, 1.45, z), (3.55, 4.1, z)], .055, 10, tag="fit")
K.mir = False; K.look((1, .95, .85), .4, 21)
for z in np.arange(-3.5, 12.5, 2.0):
    for x in (-3.6, 3.6): K.lathe((x, 4.098, z), (0, -1, 0), [(0, .07), (.006, .06)], 10, tag="lite")
# --- bridge deck house: closed part behind, open wheelhouse with real panes in front
house(-4.2, 6.4, 3.05, 4.32, 6.75, r=.35); K.mir = True
for z in np.arange(-2.7, 5.8, 2.15): window((3.06, 5.62, z), (.88, .55), "x+")
K.mir = False
for x in (-1.5, 1.5): window((x, 5.45, 6.41), (1.2, .98), "z+", .06)
WZ0, WZ1, HWB = -8.0, -4.2, 3.25; K.look(*WH); K.box((0, 4.85, WZ0 + .10), (HWB - .55, .53, .06), tag="house"); K.mir = True; K.box((HWB, 4.85, -5.85), (.06, .53, 1.66), tag="house"); a = np.array([HWB, 0, -7.52]); b = np.array([HWB - .56, 0, WZ0 + .10]); K.grid([[(a[0], y, a[2]), (b[0], y, b[2])] for y in (4.32, 5.38)], False, orient=False, tag="house"); K.grid([[(b[0] - .05, y, b[2] + .1), (a[0] - .1, y, a[2])] for y in (4.32, 5.38)], False, orient=False, tag="house")
RK = -.42                                                                 # the top of the panes leans forward
posts = [(HWB, -7.52), (HWB - .56, WZ0 + .10), (HWB - 1.65, WZ0 + .06), (.55, WZ0 + .04)]
for i, (x, z) in enumerate(posts): K.look(*WH); K.beam = None; K.tube([(x, 5.36, z), (x + (.0 if i else 0), 6.62, z + RK * (1 if i else .75))], .055, 6, tag="house")
for z in (-5.9, -4.3): K.tube([(HWB, 5.36, z), (HWB, 6.62, z + RK * .4)], .055, 6, tag="house")
glass = []
def pane(a, b, da=RK, db=RK): glass.append([(a[0], 5.38, a[1]), (b[0], 5.38, b[1]), (b[0], 6.62, b[1] + db), (a[0], 6.62, a[1] + da)])
pane((HWB, -4.25), (HWB, -5.9), RK * .4, RK * .4); pane((HWB, -5.9), posts[0], RK * .4, RK * .75); pane(posts[0], posts[1], RK * .75, RK); pane(posts[1], posts[2]); pane(posts[2], posts[3]); K.mir = False
gl = [q for q in glass] + [[(-x, y, z) for x, y, z in q][::-1] for q in glass] + [[(.55, 5.38, posts[3][1]), (-.55, 5.38, posts[3][1]), (-.55, 6.62, posts[3][1] + RK), (.55, 6.62, posts[3][1] + RK)]]
roof = [(-3.5, -8.3), (-2.9, -8.95), (2.9, -8.95), (3.5, -8.3), (3.6, -5.), (3.6, 7.6), (3.2, 8.2), (-3.2, 8.2), (-3.6, 7.6), (-3.6, -5.)]; K.look(*WH); K.slab(roof, 6.62, 6.86, .07, tag="house"); K.look((.52, .53, .53), .8, 0); K.slab([(x * .93, z * .97) for x, z in roof], 6.86, 6.875, tag="house")
# wheelhouse interior: helm in the middle, five displays, overhead panel, chairs, side consoles, door and settee behind
def bx_(c, h, R=np.eye(3), bev=0., t=1.): K.box(c, h, R, bev, tag="in", taper=t)
LIN = ((.60, .58, .53), .55); WAL = ((.17, .088, .042), .30); DRK = ((.030, .031, .035), .5); LEA = ((.060, .052, .047), .55, 10); TI = rot((1, 0, 0), -.25)
K.look((.050, .062, .085), .9, 10); bx_((0, 4.36, -6.1), (3.15, .02, 1.85)); K.look(*LIN); bx_((0, 5.5, -4.27), (3.12, 1.12, .03)); K.slab([(-3.2, -8.1), (-2.7, -8.62), (2.7, -8.62), (3.2, -8.1), (3.2, -4.25), (-3.2, -4.25)], 6.578, 6.60, tag="in")
for z in (-4.95, -5.75, -6.55): K.look((.42, .41, .38), .6); bx_((0, 6.576, z), (3.15, .003, .008))
for x in (-1.05, 1.05): K.look((.42, .41, .38), .6); bx_((x, 6.576, -5.8), (.008, .003, 1.6))
for x in (-2.1, 0, 2.1):
    for z in (-5.35, -6.75): K.look(*STEEL); K.lathe((x, 6.578, z), (0, -1, 0), [(0, .085), (.010, .080), (.012, .062)], 18, tag="in"); K.look((1, .93, .80), .4, 21); K.lathe((x, 6.570, z), (0, -1, 0), [(0, .062), (.006, .05), (.008, 0)], 14, tag="in")
K.look(*STEEL); K.tube([(-2.5, 6.44, -6.95), (2.5, 6.44, -6.95)], .018, 8, tag="in"); [K.tube([(x, 6.58, -6.95), (x, 6.44, -6.95)], .011, 6, tag="in") for x in (-2.4, -.8, .8, 2.4)]
K.look(*DRK); bx_((0, 6.485, -7.90), (1.02, .092, .24), bev=.03); K.look(*STEEL)
for x in (-.24, 0, .24): K.look(*STEEL); K.lathe((x, 6.480, -7.66), (0, 0, 1), [(0, .094), (.010, .092), (.013, .082)], 24, tag="in"); K.look((.02,) * 3, .3, 27); K.lathe((x, 6.480, -7.646), (0, 0, 1), [(0, .082), (.002, 0)], 24, tag="in")
for x in (-.64, .64):                                                      # VHF sets and switches
    K.look((.014,) * 3, .45); bx_((x, 6.485, -7.655), (.24, .066, .012), bev=.006); K.look((.02, .34, .12) if x < 0 else (.42, .24, .03), .2, 7); bx_((x - .07, 6.497, -7.643), (.10, .030, .003)); K.look((.10,) * 3, .4); [K.lathe((x + q, 6.477, -7.643), (0, 0, 1), [(0, .020), (.022, .017), (.024, 0)], 12, tag="in") for q in (.09, .16)]; K.look((.012,) * 3, .6); bx_((x + (.31 if x > 0 else -.31), 6.470, -7.64), (.028, .080, .03), bev=.012)
K.look(*WAL); bx_((0, 4.87, -7.44), (2.62, .47, .26)); K.look(*DRK); bx_((0, 4.44, -7.40), (2.56, .06, .25))
for x in np.arange(-2.2, 2.3, .88): K.look(*WAL); bx_((x, 4.90, -7.175), (.40, .36, .012), bev=.008); K.look(*STEEL); bx_((x + .30, 5.17, -7.155), (.05, .008, .010))
K.look(*DRK); bx_((0, 5.355, -7.38), (2.68, .028, .40), rot((1, 0, 0), .06), .015); K.look(*WAL); K.tube([(-2.66, 5.335, -6.985), (2.66, 5.335, -6.985)], .030, 10, tag="in"); K.look(*WAL); bx_((0, 5.395, -7.80), (2.60, .016, .11))
for i, x in enumerate((-1.36, -.68, 0, .68, 1.36)):
    n = TI @ np.array([0, 0, 1.]); c = np.array([x, 5.585, -7.42]); K.look((.016,) * 3, .42); bx_(c - n * .024, (.330, .208, .022), TI, .010); K.look((.02,) * 3, .1, 22 + i); bx_(c, (.310, .185, .0025), TI); K.look(*DRK); bx_((x, 5.385, -7.46), (.09, .03, .06))
r = np.random.default_rng(3)
for i, x in enumerate((-1.36, -.68, 0, .68, 1.36)):                        # keys and trackballs in front of the displays
    K.look((.055, .057, .062), .45); bx_((x, 5.392, -7.12), (.27, .009, .085), rot((1, 0, 0), .06), .005); K.look((.012,) * 3, .3); K.lathe((x + .20, 5.399, -7.12), (0, 1, 0), [(0, .034), (.012, .030), (.024, .014), (.027, 0)], 12, tag="in")
    for a_ in range(3):
        for b_ in range(6): e = r.uniform(); K.look(*(((.02, .40, .10), .3, 7) if e < .10 else (((.50, .20, .02), .3, 7) if e < .16 else ((.16, .165, .17), .5)))); bx_((x - .22 + b_ * .058, 5.403 + (a_ - 1) * -.003, -7.165 + a_ * .042), (.021, .004, .014))
# helm stand with wheel, levers and compass
K.look(*WAL); bx_((0, 4.80, -6.56), (.36, .42, .13), bev=.02); K.look(*DRK); bx_((0, 5.245, -6.54), (.50, .035, .19), rot((1, 0, 0), .30), .02); K.look(*STEEL); K.tube([(0, 5.24, -6.46), (0, 5.32, -6.27)], .026, 10, tag="in"); q_ = np.linspace(0, 2 * np.pi, 33); tl = .42; ring = lambda R_, q: (R_ * np.cos(q), 5.32 + R_ * np.sin(q) * np.cos(tl), -6.25 - R_ * np.sin(q) * np.sin(tl))
K.look((.10, .048, .022), .28); K.tube([ring(.245, q) for q in q_], .0165, 9, False, tag="in"); K.look(*STEEL); K.lathe((0, 5.32, -6.25), (0, np.sin(tl), np.cos(tl)), [(-.02, .045), (.012, .045), (.020, .030), (.022, 0)], 16, tag="in")
for a_ in np.arange(5) * 2 * np.pi / 5 + np.pi / 2: K.tube([(0, 5.32, -6.25), ring(.24, a_)], .0085, 6, tag="in")
for x in (.36, .43): K.look((.020,) * 3, .4); bx_((x, 5.285, -6.50), (.028, .02, .10), rot((1, 0, 0), .30), .008); K.look(*STEEL); K.tube([(x, 5.29, -6.50), (x, 5.43, -6.55)], .0085, 6, tag="in"); K.look((.55, .03, .02) if x < .4 else (.02, .28, .06), .35); K.lathe((x, 5.42, -6.548), (0, 1, -.3), [(0, .012), (.012, .021), (.034, .021), (.046, 0)], 12, tag="in")
K.look((.020,) * 3, .4); K.lathe((-.38, 5.27, -6.52), (0, 1, .25), [(0, .075), (.05, .07), (.055, .055)], 16, tag="in"); K.look((.45, .47, .48), .08, 9); K.lathe((-.38, 5.32, -6.51), (0, 1, .25), [(0, .055), (.025, .046), (.045, .024), (.052, 0)], 16, tag="in"); K.look((.012,) * 3, .5); [K.lathe((-.20 + .06 * i, 5.30, -6.60), (0, 1, .25), [(0, .014), (.02, .011), (.022, 0)], 8, tag="in") for i in range(6)]
for sx in (-1, 1):                                                        # pilot chairs
    x = sx * 1.28; K.look(*STEEL); K.lathe((x, 4.38, -5.75), (0, 1, 0), [(0, .27), (.02, .27), (.04, .06), (.46, .05), (.48, .16)], 20, tag="in"); K.tube([(x + .20 * np.cos(a_), 4.62, -5.80 - .24 * np.sin(a_)) for a_ in np.linspace(0, np.pi, 9)], .013, 6, tag="in"); K.look(*LEA); bx_((x, 4.93, -5.75), (.27, .065, .26), rot((1, 0, 0), .05), .05); bx_((x, 5.32, -5.46), (.26, .36, .065), rot((1, 0, 0), .16), .055); bx_((x, 5.78, -5.37), (.15, .10, .05), rot((1, 0, 0), .16), .04)
    for a_ in (-1, 1): K.look(*LEA); bx_((x + a_ * .30, 5.12, -5.74), (.038, .028, .19), bev=.02); K.look(*STEEL); K.tube([(x + a_ * .29, 4.93, -5.58), (x + a_ * .30, 5.10, -5.66)], .014, 6, tag="in")
    K.look(*WAL); bx_((sx * 2.96, 4.82, -6.0), (.20, .44, 1.45)); K.look(*DRK); bx_((sx * 2.93, 5.28, -6.0), (.25, .02, 1.48), bev=.01); K.look(*WAL); K.tube([(sx * 2.68, 5.28, -7.4), (sx * 2.68, 5.28, -4.6)], .020, 8, tag="in")
K.look((.70, .69, .64), .8); bx_((-2.90, 5.303, -6.15), (.17, .002, .24), rot((0, 1, 0), .12)); K.look((.10, .22, .40), .7); bx_((-2.92, 5.306, -6.12), (.12, .001, .16), rot((0, 1, 0), .12)); K.look((.02,) * 3, .5); [K.lathe((2.90 + d, 5.30, -6.5), (0, 1, .15), [(0, .036), (.10, .030), (.16, .022), (.165, 0)], 12, tag="in") for d in (-.036, .036)]; K.look((.62, .60, .56), .35); K.lathe((2.92, 5.30, -5.75), (0, 1, 0), [(0, .036), (.09, .040), (.088, .034), (.01, .03)], 16, tag="in")
K.look(*WAL); bx_((-1.75, 5.36, -4.31), (.46, .98, .02), bev=.008); K.look((.22, .12, .06), .3); bx_((-1.75, 5.02, -4.331), (.34, .50, .006), bev=.005); K.look(*STEEL); K.lathe((-1.75, 5.95, -4.325), (0, 0, -1), [(-.005, .20), (.012, .20), (.018, .165)], 24, tag="in", caps=False); K.look(*GL); K.lathe((-1.75, 5.95, -4.331), (0, 0, -1), [(.0, .165), (.004, 0)], 24, tag="in"); K.look(*STEEL); K.tube([(-1.38, 5.30, -4.315), (-1.38, 5.30, -4.345), (-1.50, 5.30, -4.345)], .012, 8, tag="in")
K.look(*WAL); bx_((1.35, 4.50, -4.62), (1.40, .12, .32)); K.look((.30, .24, .17), .6, 10); [bx_((.45 + .92 * i, 4.70, -4.62), (.45, .085, .31), bev=.05) for i in range(3)]; [bx_((.45 + .92 * i, 5.02, -4.39), (.45, .24, .085), rot((1, 0, 0), .12), .05) for i in range(3)]
K.look(*WAL); bx_((1.35, 5.85, -4.317), (.62, .40, .012), bev=.006); K.look((.66, .70, .72), .7); bx_((1.35, 5.85, -4.331), (.57, .35, .003)); K.look((.46, .38, .20), .7); [bx_((1.35 + dx, 5.85 + dy, -4.3355), (a_, b_, .001), rot((0, 0, 1), t_)) for dx, dy, a_, b_, t_ in ((-.38, .12, .16, .18, .3), (.30, -.16, .22, .12, -.2), (.05, .20, .10, .06, .5), (.42, .22, .07, .09, 0))]
for x in (.18, .46): K.look((.50, .33, .10), .25, 3); K.lathe((x, 5.95, -4.30), (0, 0, -1), [(0, .105), (.048, .105), (.056, .088)], 22, tag="in", caps=False); K.look((.78, .77, .72), .4); K.lathe((x, 5.95, -4.347), (0, 0, -1), [(0, .088), (.002, 0)], 22, tag="in"); K.look((.02,) * 3, .5); bx_((x + .02, 5.97, -4.353), (.004, .034, .001), rot((0, 0, 1), -.6)); bx_((x - .015, 5.965, -4.353), (.004, .024, .001), rot((0, 0, 1), .8))
K.look((.45, .015, .012), .3); K.lathe((-2.72, 4.42, -4.40), (0, 1, 0), [(0, .07), (.02, .075), (.40, .075), (.46, .035), (.50, .03)], 16, tag="in"); K.look((.02,) * 3, .5); bx_((-2.72, 4.95, -4.42), (.035, .03, .05), bev=.01)
# --- foredeck: windlass, hatches, bollards, anchor, hand rails
K.look((.30, .31, .32), .5, 3); K.box((0, 3.45, -17.2), (.42, .15, .30), bev=.05, tag="fit"); K.mir = True; K.lathe((.42, 3.62, -17.2), (1, 0, 0), [(0, .20), (.05, .20), (.06, .12), (.17, .12), (.18, .20), (.23, .20)], 16, tag="fit"); K.look(*STEEL); K.tube([(.45, 3.62, -17.4), (.50, 3.48, -18.1), (.52, 3.42, -18.6)], .045, 6, tag="fit")
for z, y, xo in ((-15.6, 3.3, .55), (-6.4, 3.3, .5), (1.2, 1.45, .45), (17.6, 1.45, .55)):
    x = half(z, y) - xo
    for d in (-.22, .22): K.look(*STEEL); K.lathe((x, y, z + d), (0, 1, 0), [(0, .10), (.02, .075), (.26, .07), (.28, .11), (.34, .11), (.35, .0)], 14, tag="fit")
K.look((.10, .11, .12), .6, 3); xa = float(half(-17.9, 3.4)); K.lathe((xa + .02, 3.35, -17.9), (1, 0, .3), [(-.05, .24), (.06, .25), (.08, .17), (.0, .15)], 18, tag="fit"); K.box((xa + .10, 2.98, -17.92), (.06, .42, .06), rot((0, 0, 1), -.42), .02, tag="fit"); K.box((xa - .03, 2.62, -17.95), (.07, .10, .36), rot((0, 0, 1), -.42), .04, tag="fit"); K.mir = False
K.look(*WH); K.box((0, 3.38, -13.2), (.55, .08, .55), bev=.05, tag="fit"); K.look(*GL); K.box((0, 3.47, -13.2), (.44, .015, .44), bev=.01, tag="fit"); K.look((.62, .60, .55), .8); K.box((0, 3.52, -10.4), (2.0, .22, .85), bev=.12, tag="fit"); K.box((0, 3.95, -9.72), (2.0, .30, .14), rot((1, 0, 0), .2), .08, tag="fit")
def rail(pts, y, h=1.02, step=1.35, tag="rails"):
    pts = np.asarray(pts, float); d = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]); n = max(int(round(d[-1] / step)), 1); q = np.linspace(0, d[-1], n + 1); X = np.interp(q, d, pts[:, 0]); Z = np.interp(q, d, pts[:, 1]); K.look(*STEEL)
    for x, z in zip(X, Z): K.tube([(x, y, z), (x, y + h, z)], .020, 6, tag=tag)
    for i, f in enumerate((1., .68, .36)): K.tube([(x, y + h * f, z) for x, z in pts], .024 if i == 0 else .011, 6 if i == 0 else 4, tag=tag)
ud = [(3.0, 12.75), (3.55, 12.75), (3.98, 12.05), (3.98, 0.), (3.98, -5.4), (3.72, -8.3), (2.5, -9.4)]; rail(ud, 4.34); rail([(-x, z) for x, z in ud], 4.34); rail([(-3.0, 12.75), (3.0, 12.75)], 4.34); rail([(-2.5, -9.4), (0, -9.42), (2.5, -9.4)], 4.34)
sd = [(3.30, -7.9), (3.42, -5), (3.42, 7.5), (3.05, 8.0), (0, 8.02), (-3.05, 8.0), (-3.42, 7.5), (-3.42, -5), (-3.30, -7.9)]; rail(sd, 6.86, .95); hs = [(half(z, H[8, 4]) - .06, z) for z in np.linspace(-.2, 18.9, 16)]
K.mir = True; K.look(*STEEL); zr = np.linspace(-.2, 18.9, 16); K.tube([(half(z, 2.45) - .06, 2.92, z) for z in zr], .024, 6, tag="rails")
for z in np.linspace(-.2, 18.9, 15): K.tube([(half(z, 2.45) - .06, 2.45, z), (half(z, 2.45) - .06, 2.92, z)], .018, 5, tag="rails")
# port holes
for z in list(np.arange(-14.5, -5.5, 1.7)) + list(np.arange(-2.0, 13.5, 2.2)):
    y = 1.75 if z < -5 else 1.0; x = float(half(z, y)); nx = np.array([1, -(float(half(z, y + .3)) - float(half(z, y - .3))) / .6, -(float(half(z + .3, y)) - float(half(z - .3, y))) / .6]); K.look(*STEEL); K.lathe((x - .01, y, z), nx, [(0, .21), (.025, .205), (.03, .165)], 18, tag="fit"); K.look(*GL); K.lathe((x - .01, y, z), nx, [(.0, .17), (.012, .165)], 18, tag="fit")
K.mir = False
# --- sun deck: mast, radars, domes, funnels, hard top, sun beds
K.look(*WH); K.grid([[(-w_, y, z - d), (w_, y, z - d), (w_ * .9, y, z + d), (-w_ * .9, y, z + d)] for y, z, w_, d in ((6.86, .6, 1.15, .75), (8.2, .85, .72, .55), (9.7, 1.15, .42, .40), (10.4, 1.3, .30, .30))], True, (False, True), 25., tag="mast"); K.box((0, 8.75, .15), (.85, .05, .40), bev=.03, tag="mast"); K.box((0, 9.75, 1.15), (1.75, .06, .22), bev=.03, tag="mast"); K.look((.86,) * 3, .3); K.box((0, 8.93, .10), (.16, .12, .16), bev=.04, tag="mast"); K.look((.85,) * 3, .25)
for x, y, z, r in ((-1.35, 10.02, 1.15, .30), (1.35, 10.02, 1.15, .30), (0, 10.62, 1.3, .16)): K.lathe((x, y - .25, z), (0, 1, 0), [(0, r * .8), (.06, r)] + [(.06 + r * 1.2 * np.sin(q) + .08, r * np.cos(q)) for q in np.linspace(0, np.pi / 2, 8)], 20, 60., tag="mast")
K.look(*STEEL); K.tube([(.25, 10.4, 1.3), (.25, 12.8, 1.35)], .018, 5, tag="mast"); K.tube([(-.25, 10.4, 1.3), (-.25, 12.2, 1.35)], .018, 5, tag="mast"); K.tube([(1.0, 9.8, 1.15), (1.0, 11.4, 1.15)], .014, 5, tag="mast"); K.tube([(-1.0, 9.8, 1.15), (-1.0, 11.4, 1.15)], .014, 5, tag="mast"); K.look((.9, .88, .8), .2, 21); K.lathe((0, 10.95, 1.3), (0, 1, 0), [(-.05, .05), (.06, .05), (.08, 0)], 10, tag="lite")
K.mir = True; K.look(*WH); K.grid([[(1.7, y, z0), (2.65, y, z0), (2.6, y, z1), (1.75, y, z1)] for y, z0, z1 in ((6.86, 2.6, 4.6), (8.3, 3.2, 4.8))], True, (False, True), 25., tag="mast"); K.look(*BLK); K.tube([(2.0, 8.2, 4.0), (2.0, 8.6, 4.25)], .12, 12, tag="mast"); K.tube([(2.38, 8.2, 4.0), (2.38, 8.6, 4.25)], .12, 12, tag="mast"); K.box((2.68, 7.5, 3.8), (.02, .32, .55), bev=.0, tag="mast"); K.look((.70, .68, .62), .85); K.box((2.0, 7.10, 6.3), (.42, .16, .95), bev=.08, tag="fit"); K.look((.86,) * 3, .35)
for z in (-6.2, -5.0): K.lathe((3.05, 7.18, z - .5), (0, 0, 1), [(0, .0), (.02, .20), (.08, .26), (.92, .26), (.98, .20), (1., 0)], 16, tag="fit")
K.look((.02, .5, .06), .2, 21); K.mir = False; K.box((3.47, 6.53, -7.0), (.05, .09, .12), bev=.02, tag="lite"); K.look((.6, .02, .01), .2, 21); K.box((-3.47, 6.53, -7.0), (.05, .09, .12), bev=.02, tag="lite")
K.look(*STEEL); K.lathe((0, 7.15, -7.6), (0, 0, -1), [(-.16, .12), (.06, .16), (.10, .16)], 16, tag="fit"); K.tube([(0, 6.86, -7.5), (0, 7.05, -7.5)], .05, 8, tag="fit"); K.look((.95,) * 3, .1, 9); K.lathe((0, 7.15, -7.6), (0, 0, -1), [(.09, .15), (.095, 0)], 16, tag="fit")
# --- after deck: crane, tender on its cradle, lockers, table and seats under the overhang
K.look(*WH); K.lathe((-2.7, 1.45, 14.2), (0, 1, 0), [(0, .30), (.05, .30), (.06, .20), (2.0, .18), (2.02, .24), (2.25, .24), (2.3, 0)], 16, tag="fit"); K.tube([(-2.7, 3.55, 14.2), (-1.6, 4.35, 15.0), (.3, 4.15, 16.4)], [.14, .12, .08], 8, tag="fit"); K.look(*STEEL); K.tube([(-2.65, 2.9, 14.25), (-1.7, 4.15, 14.95)], .05, 8, tag="fit"); K.look(*BLK); K.tube([(.3, 4.1, 16.4), (.3, 3.2, 16.4)], .010, 4, tag="fit")
TZ = 16.0; K.look((.10, .11, .12), .7, 8); s_ = np.linspace(0, 1, 15); path = [(1.0, 2.35, TZ + 2.05)] + [(1.0, 2.35 + .12 * max(q - .5, 0), TZ + 2.0 - 3.0 * q) for q in s_[1:11]] + [(.92, 2.45, TZ - 1.35), (.66, 2.52, TZ - 1.80), (.3, 2.56, TZ - 2.08), (0, 2.58, TZ - 2.16)]; M_ = np.eye(4); M_[0, 3] = .9; K.M = M_; full = path + [(-x, y, z) for x, y, z in path[::-1][1:]]; K.tube(full, .24, 12, tag="tender"); K.look((.70,) * 3, .3); G_ = [[(-.80 * f, y0 + .05, z), (0, y0 - .32 * f, z), (.80 * f, y0 + .05, z)] for z, f, y0 in ((TZ + 1.9, 1, 2.15), (TZ - .8, 1, 2.15), (TZ - 1.5, .75, 2.25), (TZ - 2.0, .15, 2.40))]; K.grid(G_, False, orient=False, tag="tender"); K.grid([r[::-1] for r in G_], False, orient=False, tag="tender"); K.look((.25,) * 3, .6); K.box((0, 2.24, TZ + .2), (.72, .02, 1.7), tag="tender"); K.look(*WH); K.box((0, 2.62, TZ + .1), (.26, .38, .24), bev=.06, tag="tender"); K.look((.05,) * 3, .3, 11); K.box((0, 3.10, TZ - .06), (.24, .16, .015), rot((1, 0, 0), .35), tag="tender"); K.look((.04,) * 3, .35); K.box((0, 2.75, TZ + 2.05), (.19, .34, .22), bev=.08, tag="tender"); K.look((.30, .29, .27), .7); K.box((0, 2.45, TZ + 1.0), (.60, .16, .24), bev=.06, tag="tender"); K.M = np.eye(4); K.look((.3,) * 3, .5, 3)
for z in (TZ - .9, TZ + 1.1): K.box((.9, 1.62, z), (.75, .17, .08), bev=.02, tag="fit"); 
K.look((.36, .24, .13), .4); K.box((0, 2.18, 11.2), (1.0, .035, .55), bev=.02, tag="fit"); K.look(*STEEL); K.tube([(0, 1.45, 11.2), (0, 2.15, 11.2)], .07, 10, tag="fit"); K.look((.60, .57, .50), .85); K.box((0, 1.72, 12.35), (1.5, .24, .34), bev=.07, tag="fit"); K.box((0, 2.12, 12.62), (1.5, .26, .10), bev=.06, tag="fit")
for x in (-1.6, 1.6): K.box((x, 1.72, 10.9), (.32, .24, .34), bev=.07, tag="fit"); K.box((x * 1.18, 2.08, 10.9), (.07, .22, .34), bev=.05, tag="fit")
K.look((.75, .16, .02), .6)
for x, y, z, ax in ((3.16, 3.0, 8.4, 0), (-3.16, 3.0, 8.4, 0), (2.4, 4.95, 12.78, 2)):
    q = np.linspace(0, 2 * np.pi, 21); K.tube([(x, y + .33 * np.sin(a_), z + .33 * np.cos(a_)) if ax == 0 else (x + .33 * np.cos(a_), y + .33 * np.sin(a_), z) for a_ in q], .055, 7, False, tag="fit")
K.look((.40, .30, .06), .5, 3); K.mir = True; K.lathe((1.35, -1.55, 17.6), (0, 0, 1), [(-.25, 0), (-.2, .09), (.15, .12), (.3, 0)], 12, tag="hull")
for a_ in range(4): R_ = rot((0, 0, 1), a_ * np.pi / 2); K.grid([(np.array([[w_ * q * np.cos(tw), r, w_ * q * np.sin(tw)] for q in (-1, 0, 1)]) @ R_.T + [1.35, -1.55, 17.6]) for r, w_, tw in ((.1, .10, .9), (.35, .24, .7), (.62, .20, .5), (.72, .06, .45))], False, orient=False, deg=60., tag="hull")
K.look((1, 1, 1), .2, 20); K.box((1.35, -1.45, 18.5), (.05, .75, .36), bev=.04, tag="hull"); K.mir = False
# --- output
parts = K.parts; P, T = solid(parts); V = Vis(P, T, res=1100); B = [(p, b) for p, b in zip(parts, bake(parts, V, low=.45))]; GP = []; 
for q in gl: q = np.array(q); n = np.cross(q[1] - q[0], q[2] - q[0]); n /= np.linalg.norm(n); c = q.mean(0) - [0, 0, -5.5]; f = n @ (q.mean(0) - np.array([0, 5.9, -5.8])) > 0; GP.append((q, np.tile(n if f else -n, (4, 1)), np.array([[0, 1, 2], [0, 2, 3]]) if f else np.array([[0, 2, 1], [0, 3, 2]]), (0, 0, 0), .03, 0, np.ones(4)))
def out(n, *surf): hm(f"{OUT}/{n}.hm", [(nm, *join(s_)[:4], join(s_)[4]) for nm, s_ in surf if s_]); print(n, [sum(len(p[2]) for p in s_) for _, s_ in surf])
b0 = [b if p["tag"] != "in" else (*b[:6], np.maximum(b[6], .22)) for p, b in B]; out("ship_0", ("body", b0), ("glass", GP))
far = [b for p, b in B if p["tag"] not in ("in",)]; wh = [((q[0]), q[1], q[2], (.012, .016, .018), .03, 11, q[6]) for q in GP]
out("ship_1", ("body", lod([b for p, b in B if p["tag"] not in ("in", "lite")], .02) + wh)); out("ship_2", ("body", lod([b for p, b in B if p["tag"] not in ("in", "rails", "lite", "win", "tender")], .10) + [b for p, b in B if p["tag"] == "win"] + wh))
radar = Kit(); radar.look((.88,) * 3, .3); radar.box((0, 0, 0), (1.05, .06, .07), bev=.03); x = bake(radar.parts, Vis(*solid(radar.parts), res=200)); out("radar", ("body", x))
json.dump(dict(radar=[0, 9.12, .10], hull=[[float(z), float(b), float(w), float(k), float(r)] for z, (b, w, k, r) in zip(np.linspace(-20.5, 19.2, 14), curve(H, np.linspace(-20.5, 19.2, 14)))], screw=[1.35, -1.55, 17.6]), open(f"{OUT}/ship.json", "w")); print(P.min(0).round(2), P.max(0).round(2), sum(len(p["T"]) for p in parts))
