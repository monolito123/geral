"""plane.py out/ : a high-wing utility aircraft for six, modelled here. Nose to -z, wheels on y = 0, thrust line at y = 1.38.
Kind 15 is the skin of the fuselage: windows, doors and livery are cut and painted by the shader from local coordinates."""
import json; from kit import *
OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True); TL = 1.38; K = Kit(); WHITE = (1, 1, 1)
# --- fuselage: z, half width, top, bottom, exponent, centre
F = [(-2.62, .235, .20, .28, 2.5), (-2.56, .345, .285, .40, 2.6), (-2.44, .425, .335, .485, 2.7), (-2.1, .50, .375, .565, 2.8), (-1.6, .555, .42, .62, 2.9), (-1.22, .575, .45, .645, 3.0), (-1.0, .585, .60, .65, 3.0), (-.72, .59, .82, .655, 3.0), (-.46, .592, .965, .66, 3.1), (-.2, .592, 1.0, .66, 3.2), (.5, .592, 1.0, .66, 3.2), (1.1, .585, .985, .64, 3.1), (1.5, .555, .93, .59, 2.9), (1.95, .49, .77, .52, 2.7), (2.4, .415, .62, .445, 2.5), (3.2, .29, .475, .30, 2.3), (4.2, .165, .375, .135, 2.2), (5.0, .075, .315, .01, 2.1), (5.32, .03, .29, -.04, 2.0)]
z = np.unique(np.concatenate([np.linspace(-2.62, -2.4, 7), np.linspace(-2.4, -1.25, 9), np.linspace(-1.25, -.2, 15), np.linspace(-.2, 1.1, 8), np.linspace(1.1, 2.6, 14), np.linspace(2.6, 5.32, 14)])); c = curve(F, z); n = 44; S = []
for zi, (w, t, b, e) in zip(z, c):
    a = (np.arange(n) + .5) / n * 2 * np.pi; sx, cy = np.sin(a), np.cos(a); x = np.sign(sx) * np.abs(sx) ** (2 / e) * w; y = np.sign(cy) * np.abs(cy) ** (2 / e); S.append(np.stack([x, TL + np.where(y > 0, y * t, y * b), np.full(n, zi)], 1))
K.look(WHITE, .12, 15); K.grid(S, True, (False, True), 60., tag="fus"); fus = np.array(S)
# inside skin, floor, firewall
K.look((.30, .285, .26), .8, 19); I = fus.copy(); cx = np.array([0, TL + .1, 0]); I[:, :, 0] *= .955; I[:, :, 1] = (I[:, :, 1] - cx[1]) * .965 + cx[1]; k = (z > -1.3) & (z < 2.7); K.grid(I[k][:, ::-1], True, (False, False), 60., orient=False, tag="in"); K.look((.05, .05, .055), .95); K.box((0, TL - .52, .35), (.50, .02, 1.6), tag="in"); K.look((.03, .03, .033), .8); K.box((0, TL - .02, -1.22), (.5, .42, .015), tag="in"); K.box((0, TL + .06, 2.26), (.27, .34, .015), tag="in")
# --- cowling: air inlets, spinner ring, exhaust, cooling flaps
K.look((.008,) * 3, .9); K.mir = True; K.lathe((.215, TL - .02, -2.60), (0, 0, 1), [(-.028, .0), (-.026, .118), (.06, .10), (.061, 0)], 18, tag="cowl"); K.look((.75, .76, .78), .25, 3); K.lathe((.215, TL - .02, -2.62), (0, 0, 1), [(.01, .118), (-.012, .126), (-.016, .134), (0, .142), (.05, .145)], 24, 60.); K.mir = False
K.look((.008,) * 3, .9); K.box((0, TL - .36, -2.52), (.14, .07, .06), bev=.03); K.look((.30, .24, .20), .45, 3); K.tube([(.2, TL - .55, -1.55), (.21, TL - .70, -1.48), (.22, TL - .77, -1.36), (.225, TL - .79, -1.16)], .042, 10, tag="exh"); K.look((.01,) * 3, .9); K.tube([(.2246, TL - .789, -1.18), (.225, TL - .79, -1.155)], .035, 10)
K.look(WHITE, .12, 14); K.lathe((0, TL, -2.62), (0, 0, 1), [(-.06, .19), (.04, .205)], 28)
# --- windscreen frame, door steps, handles
K.look((.02,) * 3, .5); K.mir = True; K.look((.78, .79, .8), .25, 3); K.box((.602, TL + .02, .28), (.010, .014, .07), bev=.006); K.box((.602, TL + .02, 1.02), (.010, .014, .06), bev=.006); K.look((.03,) * 3, .8, 8); K.box((.74, TL - .72, .10), (.10, .012, .06), bev=.008); K.look((.25,) * 3, .5, 3); K.tube([(.55, TL - .60, .10), (.68, TL - .72, .10)], .014, 6); K.mir = False
# --- wing. sections: span x, leading edge z, chord, thickness, twist; the aerofoil sits on the roof
YW = TL + 1.035; HING = .74
def section(x, chord, zle, t, inc, x0=0., x1=1., n=17):
    a = naca(n, t, .02, .4); A = a.copy()
    if x1 < 1: A = A[A[:, 0] <= x1 + 1e-6]
    q = np.stack([A[:, 0] * chord, A[:, 1] * chord], 1); s_, c_ = np.sin(np.radians(inc)), np.cos(np.radians(inc)); p = q - [.3 * chord, 0]; y = p[:, 1] * c_ - p[:, 0] * s_; zz = p[:, 0] * c_ + p[:, 1] * s_ + .3 * chord; return np.stack([np.full(len(q), x), YW + y + x * .022, zle + zz], 1)
def wingpos(x): f = np.clip((x - 3.1) / 2.3, 0, 1); return 1.62 - .48 * f, -.52 + .13 * f, .13 - .02 * f, 2.2 - 1.6 * x / 5.4      # chord, leading edge, thickness, incidence
def cutfoil(x, a, b, gap=.0):
    """aerofoil section between two chord fractions, closed"""
    ch, le, t, inc = wingpos(x); n_ = 60; f = naca(n_, t, .02, .4); up, lo = f[:n_][::-1], f[n_ - 1:]; xs = a + (b - a) * (.5 - .5 * np.cos(np.linspace(0, np.pi, 14))) if a == 0 else np.linspace(a, b, 7)
    U = np.stack([xs, np.interp(xs, up[:, 0], up[:, 1])], 1); L = np.stack([xs, np.interp(xs, lo[:, 0], lo[:, 1])], 1); q = np.concatenate([U[::-1], L if a > 0 else L[1:]])
    if a > 0: q = q  # blunt nose of a flap, closed by the loop itself
    q = q * ch; s_, c_ = np.sin(np.radians(inc)), np.cos(np.radians(inc)); p = q - [.3 * ch, 0]; return np.stack([np.full(len(q), x), YW + p[:, 1] * c_ - p[:, 0] * s_ + x * .022, le + p[:, 0] * c_ + p[:, 1] * s_ + .3 * ch], 1)
K.look(WHITE, .14, 16); K.mir = True
xs = [.0, .3, .6, 1.2, 1.9, 2.5, 3.1, 3.7, 4.3, 4.85, 5.2]; K.grid([cutfoil(x, 0, HING) for x in xs], True, (False, False), 40., tag="wing")
tip = [cutfoil(5.2, 0, 1.)]; ch, le, t, inc = wingpos(5.2)
K.grid([cutfoil(x, 0, 1.) for x in (5.13, 5.2)], True, (True, False), 40., tag="wing")
base = cutfoil(5.2, 0, 1.); cen = base.mean(0)
R = []
for a in np.linspace(0, 1, 7): f = np.cos(a * np.pi / 2); q = base.copy(); q[:, 1] = cen[1] + .02 + (base[:, 1] - cen[1] - .02) * max(f, .02); q[:, 2] = cen[2] + .12 * a + (base[:, 2] - cen[2]) * (.25 + .75 * f); q[:, 0] = 5.2 + .26 * np.sin(a * np.pi / 2); R.append(q)
K.grid(R, True, (False, True), 60., tag="wing")
K.box((.30, YW - .03, .56), (.34, .02, .36), tag="wing")
def flap(x0, x1, name, a=HING + .012, top=1.):
    k = len(K.parts); K.grid([cutfoil(x, a, 1.) for x in np.linspace(x0, x1, 4)], True, (True, True), 40., tag=name); return k
K.mir = False; piv = {}
for name, x0, x1 in (("flap", .64, 2.86), ("ail", 2.90, 5.11)):
    for s_ in (1, -1):
        K.M = np.diag([s_, 1, 1, 1.]); flap(x0, x1, f"{name}_{'r' if s_ > 0 else 'l'}"); A, B = cutfoil(x0, HING, 1.), cutfoil(x1, HING, 1.); g = lambda Q: np.array([Q[0, 0] * s_, Q[[6, 7], 1].mean(), Q[6, 2]]); piv[f"{name}_{'r' if s_ > 0 else 'l'}"] = (g(A).tolist(), g(B).tolist())
K.M = np.eye(4); K.mir = True
K.look((.55, .56, .57), .35, 3); K.lathe((1.35, YW + .19, .05), (0, 1, 0), [(-.03, .055), (.004, .055), (.008, .05)], 16); K.look((.02,) * 3, .3, 11); K.box((3.42, YW + .055, -.50), (.13, .042, .035), np.eye(3), .02)       # filler cap, landing light
for x in (1.0, 2.5, 3.3, 4.7): K.look(WHITE, .2, 16); ch, le, t, inc = wingpos(x); K.box((x, YW - .075 + x * .02, le + HING * ch - .02), (.012, .045, .12), bev=.008)
# struts with fairings
K.look(WHITE, .14, 14); a, b = np.array([.575, TL - .50, -.06]), np.array([2.86, YW - .06, .12]); d = b - a; L = np.linalg.norm(d); u = d / L; e2 = np.array([0, 0, 1.]) - u * u[2]; e2 /= np.linalg.norm(e2); e3 = np.cross(u, e2); fo = naca(9, .30, 0) - [.4, 0]
K.grid([a + d * f + (fo[:, :1] * e2 + fo[:, 1:] * e3) * w for f, w in ((0, .15), (.03, .115), (.5, .115), (.97, .115), (1, .15))], True, (True, True), 40., tag="strut")
# --- tail
def fin(rows, name, vertical=False, piv_=None, a=0., b=1.):
    """rows: span, leading edge z, chord, thickness, y or x offset"""
    G = []
    for s_, zl, ch, t in rows:
        n_ = 40; f = naca(n_, t, 0); up = f[:n_][::-1]; xs_ = a + (b - a) * (.5 - .5 * np.cos(np.linspace(0, np.pi, 11))) if a == 0 else np.linspace(a, b, 6); y = np.interp(xs_, up[:, 0], up[:, 1]); q = np.concatenate([np.stack([xs_, y], 1)[::-1], np.stack([xs_, -y], 1)[(1 if a == 0 else 0):]]) * ch
        G.append(np.stack([q[:, 1], np.full(len(q), s_), zl + q[:, 0]], 1) if vertical else np.stack([np.full(len(q), s_), q[:, 1] + YT, zl + q[:, 0]], 1))
    K.grid(G, True, (True, True), 40., tag=name)
YT = TL + .235; st = [(0.0, 4.08, 1.30, .10), (.1, 4.09, 1.29, .10), (1.0, 4.20, 1.11, .10), (1.72, 4.29, .97, .10), (1.84, 4.36, .80, .09), (1.88, 4.46, .58, .07)]; K.look(WHITE, .14, 16); fin([r for r in st], "stab", a=0., b=.60); K.mir = False
el = [(x, a_, c_, t) for x, a_, c_, t in st if x < 1.8]
for s_ in (1, -1): K.M = np.diag([s_, 1, 1, 1.]); fin([(.12, *el[1][1:])] + el[2:], "elev_" + ("r" if s_ > 0 else "l"), a=.615, b=1.)
K.M = np.eye(4); h0 = lambda r: r[1] + .61 * r[2]; piv["elev_r"] = ([.12, YT, h0(el[1])], [1.72, YT, h0(el[3])]); piv["elev_l"] = ([-.12, YT, h0(el[1])], [-1.72, YT, h0(el[3])])
vt = [(TL + .10, 3.98, 1.46, .09), (TL + .50, 4.10, 1.40, .095), (TL + 1.0, 4.36, 1.18, .095), (TL + 1.38, 4.56, 1.01, .095), (TL + 1.46, 4.66, .84, .08), (TL + 1.50, 4.80, .58, .06)]
fin(vt, "fin", True, a=0., b=.61); fin([(TL + .02, 3.95, 1.485, .08)] + vt[1:4], "rudder", True, a=.625, b=1.); piv["rudder"] = ([0, TL + .02, 3.95 + .62 * 1.485], [0, TL + 1.38, 4.56 + .62 * 1.01])
q = np.linspace(0, 1, 9); K.grid([[(-.035 * (1 - .6 * f), TL + .30 + .02, 2.6 + 1.75 * f), (0, TL + .47 - .02 + .30 * f ** 2.2, 2.55 + 1.75 * f), (.035 * (1 - .6 * f), TL + .32, 2.6 + 1.75 * f)] for f in q], False, (False, False), 60., orient=False, tag="fin")
# --- landing gear
def wheel(at, r, w, name, side=1):
    K.look((.018,) * 3, .9, 8); hw = w / 2; pr = [(-hw * .72, r * .50), (-hw * .95, r * .62), (-hw, r * .80), (-hw * .86, r * .93), (-hw * .5, r * .985), (0, r), (hw * .5, r * .985), (hw * .86, r * .93), (hw, r * .80), (hw * .95, r * .62), (hw * .72, r * .50)]; K.lathe(at, (1, 0, 0), pr, 30, 60., tag=name)
    K.look((.62, .63, .64), .3, 3); K.lathe(at, (1, 0, 0), [(-hw * .70, r * .52), (-hw * .74, r * .47), (-hw * .30, r * .42), (-hw * .34, r * .20), (-hw * .75, r * .17), (-hw * .77, .0)], 24, tag=name); K.lathe(at, (1, 0, 0), [(hw * .70, r * .52), (hw * .74, r * .47), (hw * .30, r * .42), (hw * .34, r * .20), (hw * .75, r * .17), (hw * .77, .0)], 24, tag=name)
K.mir = False
for s_, nm in ((1, "wheel_r"), (-1, "wheel_l")):
    wheel((s_ * 1.28, .33, .42), .33, .22, nm); K.look((.35,) * 3, .4, 3); K.lathe((s_ * 1.13, .33, .42), (1, 0, 0), [(-.008, .10), (.008, .10)], 20, tag=nm)
K.mir = True; K.look(WHITE, .16, 14); K.grid([[(x - .5 * w * nx, y - .5 * w * ny, zc - .5 * c_), (x + .5 * w * nx, y + .5 * w * ny, zc - .5 * c_), (x + .5 * w * nx, y + .5 * w * ny, zc + .5 * c_), (x - .5 * w * nx, y - .5 * w * ny, zc + .5 * c_)] for x, y, zc, c_, w, nx, ny in [(.40, TL - .60, .34, .22, .035, .3, .95), (.62, TL - .68, .35, .20, .033, .45, .9), (.88, TL - .83, .38, .16, .030, .6, .8), (1.05, TL - .98, .41, .13, .028, .75, .66), (1.10, TL - 1.05, .42, .12, .026, .9, .4)]], True, (True, True), 50., tag="gear"); K.look((.5,) * 3, .35, 3); K.tube([(1.08, .33, .42), (1.17, .33, .42)], .035, 10); K.look((.03,) * 3, .6); K.tube([(.98, TL - .90, .47), (1.06, TL - 1.0, .5), (1.12, .42, .52)], .008, 5); K.look((.25, .02, .02), .5, 3); K.box((1.13, .42, .42), (.03, .035, .05), bev=.01)
K.mir = False; ZN = -1.98
wheel((0, .27, ZN), .27, .17, "wheel_n"); K.look(WHITE, .16, 14); K.mir = True; K.tube([(.115, .27, ZN), (.12, .40, ZN), (.10, .60, ZN + .02), (.04, .68, ZN + .03)], [.026, .024, .024, .028], 8, tag="fork"); K.mir = False; K.look((.80, .81, .82), .12, 3); K.tube([(0, .66, ZN + .03), (0, .90, ZN + .05)], .030, 12, tag="fork"); K.look((.35,) * 3, .45, 3); K.tube([(0, .86, ZN + .05), (0, 1.02, ZN + .06)], .048, 12, tag="fork"); K.look((.3,) * 3, .4, 3); K.tube([(0, .72, ZN + .09), (0, .80, ZN + .20), (0, .90, ZN + .11)], .016, 6, tag="fork")
# --- propeller: three twisted blades and the spinner
K.look((.02,) * 3, .30, 0); P0 = np.array([0, TL, -2.735])
for b in range(3):
    Rz = rot((0, 0, 1), b * 2 * np.pi / 3); G = []
    for r, ch, t, tw in ((.10, .07, .9, 62), (.17, .085, .75, 58), (.26, .14, .24, 48), (.40, .175, .15, 38), (.60, .18, .105, 29), (.80, .165, .085, 23), (.95, .135, .075, 19.5), (1.02, .09, .07, 18.5), (1.045, .03, .07, 18)):
        f = (naca(9, t, .02 if t < .3 else 0) - [.35, 0]) * ch; f[:, 0] *= -1; a = np.radians(tw); x = f[:, 0] * np.cos(a) + f[:, 1] * np.sin(a); zz = f[:, 0] * np.sin(a) - f[:, 1] * np.cos(a); G.append(np.stack([x, np.full(len(f), r), zz], 1) @ Rz.T + P0)
    K.grid(G, True, (True, True), 50., tag="prop")
K.look((.80, .81, .83), .12, 3); K.lathe(P0, (0, 0, 1), [(-.36, .0), (-.352, .028), (-.32, .068), (-.25, .118), (-.15, .158), (-.03, .182), (.085, .188)], 30, 60., tag="prop")
# --- cabin: panel, yokes, seats, headrests
K.look((.035, .036, .04), .8); K.box((0, TL + .20, -1.02), (.50, .19, .035), rot((1, 0, 0), -.10), .02, tag="in"); K.look((.028, .028, .03), .9); K.box((0, TL + .405, -1.06), (.52, .02, .13), rot((1, 0, 0), .06), .015, tag="in"); K.look((1, 1, 1), .3, 17); K.grid([[(.47, TL + .035, -.952), (-.47, TL + .035, -.952)], [(.47, TL + .375, -.986), (-.47, TL + .375, -.986)]], False, orient=False, tag="panel")
for sx in (-.25, .25):
    K.look((.06,) * 3, .5, 3); K.tube([(sx, TL + .15, -.98), (sx, TL + .16, -.74)], .013, 8, tag="in"); K.look((.02,) * 3, .6); a = np.linspace(-2.5, .64 - 1.27, 8); K.tube([(sx - .13, TL + .27, -.72), (sx - .15, TL + .20, -.72), (sx - .10, TL + .155, -.72), (sx, TL + .15, -.725), (sx + .10, TL + .155, -.72), (sx + .15, TL + .20, -.72), (sx + .13, TL + .27, -.72)], .016, 8, tag="in")
for zc in (-.22, .82):
    for sx in (-.265, .265):
        K.look((.10, .055, .03), .55, 10); K.box((sx, TL - .16, zc), (.215, .065, .235), rot((1, 0, 0), .08), .035, tag="in"); K.box((sx, TL + .19, zc + .25), (.205, .32, .055), rot((1, 0, 0), .20), .035, tag="in"); K.box((sx, TL + .58, zc + .345), (.11, .075, .035), rot((1, 0, 0), .20), .025, tag="in"); K.look((.10,) * 3, .6, 3); K.box((sx, TL - .36, zc), (.17, .14, .17), tag="in")
K.look((.05,) * 3, .7); K.box((0, TL - .02, -.88), (.07, .16, .10), bev=.02, tag="in"); K.look((.35, .02, .02), .5); K.lathe((.03, TL + .10, -.80), (0, .3, 1), [(-.02, .008), (.0, .02), (.02, .0)], 10, tag="in"); K.look((.02,) * 3, .5); K.lathe((-.03, TL + .10, -.80), (0, .3, 1), [(-.02, .008), (.0, .02), (.02, .0)], 10, tag="in")
# --- aerials, beacon, pitot
K.look(WHITE, .2, 16); K.box((0, TL + 1.13, 1.0), (.012, .11, .06), rot((1, 0, 0), .5), .01); K.box((0, TL + .98, 1.75), (.010, .09, .05), rot((1, 0, 0), .5), .008); K.look((.6,) * 3, .3, 3); K.tube([(-3.9, YW + .0, -.25), (-3.9, YW - .08, -.27), (-3.9, YW - .085, -.55)], .011, 6); K.look((.5, .01, .01), .15, 5); K.lathe((0, TL + 1.50, 5.0), (0, 1, 0), [(0, .035), (.05, .03), (.075, .0)], 12, tag="fin"); K.look((.5, .01, .01), .2, 18); K.lathe((-5.43, YW + .11, .02), (0, 0, -1), [(-.06, .028), (.02, .024), (.05, 0)], 10); K.look((.01, .4, .04), .2, 18); K.lathe((5.43, YW + .11, .02), (0, 0, -1), [(-.06, .028), (.02, .024), (.05, 0)], 10)
# --- output: fixed body, moving parts around their hinges
G = {}; ALL = ("flap_l", "flap_r", "ail_l", "ail_r", "elev_l", "elev_r", "rudder", "prop", "wheel_l", "wheel_r", "wheel_n", "fork")
for p in K.parts: G.setdefault(p["tag"] if p["tag"] in ALL else ("in" if p["tag"] in ("in", "panel") else "body"), []).append(p)
P, T = solid(K.parts); V = Vis(P, T, res=900); skin = [p for p in K.parts if p["tag"] not in ("in", "panel", "prop")]; VO = Vis(*solid(skin), res=900); inside = [p for p in K.parts if p["tag"] in ("in", "panel")]
B = bake(G["body"], VO); IN = [(p["P"], p["N"], p["T"], p["k"][0], p["k"][1], p["k"][2], np.clip(.18 + .5 * np.clip((p["P"][:, 1] - TL + .5) / 1.2, 0, 1) * (.6 + .4 * p["N"][:, 1]), 0, 1)) for p in inside]
def out(n, *surf): hm(f"{OUT}/{n}.hm", [(nm, *join(s_)[:4], join(s_)[4]) for nm, s_ in surf if s_]); print(n, [sum(len(p[2]) for p in s_) for _, s_ in surf])
sk = [b for b in B if b[5] == 15]; rest = [b for b in B if b[5] != 15]; out("body_0", ("skin", sk), ("body", rest)); out("cabin", ("body", IN))
AX = {}
for n_ in ALL:
    b = bake(G[n_], V if n_ == "prop" else VO)
    if n_ in piv: a0, a1 = np.array(piv[n_][0]), np.array(piv[n_][1]); o = (a0 + a1) / 2; ax = (a1 - a0) / np.linalg.norm(a1 - a0)
    elif n_ == "prop": o, ax = P0, np.array([0, 0, 1.])
    elif n_ == "fork": o, ax = np.array([0, .9, ZN + .05]), np.array([0, 1., 0])
    else: Q = np.concatenate([p["P"] for p in G[n_]]); o = (Q.min(0) + Q.max(0)) / 2; ax = np.array([1., 0, 0]); o[0] = {"wheel_l": -1.28, "wheel_r": 1.28, "wheel_n": 0}[n_]
    AX[n_] = dict(at=o.tolist(), axis=ax.tolist()); out(n_, ("body", [(p - o, *r) for p, *r in b]))
L1 = lod([b for b in bake([p for p in skin], VO)], .012); out("body_1", ("body", L1 + lod(bake([p for p in K.parts if p["tag"] == "in" and p["P"][:, 1].max() > TL], V), .05))); L2 = lod(bake(skin, VO), .05); out("body_2", ("body", L2)); json.dump(dict(parts=AX, tl=TL, prop=P0.tolist()), open(f"{OUT}/plane.json", "w")); print("bounds", P.min(0).round(2), P.max(0).round(2))
