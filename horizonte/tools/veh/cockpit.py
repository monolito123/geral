"""cockpit.py body_0.hm out/ : cockpit of the jet as seen by the pilot, built inside the canopy of the finished airframe; also the strip of digits for all displays."""
import sys, struct, json; from kit import *
BODY, OUT = sys.argv[1], sys.argv[2]; K = Kit(); E = np.array([0, 2.80, -4.95])
def rd(f):
    b = open(f, "rb").read(); n = struct.unpack("<I", b[:4])[0]; h = json.loads(b[4:4 + n]); o = 4 + n; r = []
    for s in h["surfaces"]:
        nv, ni = s["nv"], s["ni"]; g = lambda k, c: np.frombuffer(b, np.float32, nv * c, k).reshape(nv, c); P = g(o, 3); o += nv * 24; U = g(o, 2); o += nv * 8 + (nv * 16 if s["c"] else 0) + (nv * 8 if s["u2"] else 0); I = np.frombuffer(b, np.int32, ni, o).reshape(-1, 3); o += ni * 4; r.append((P, U, I))
    return r
air, bod = rd(BODY)
def cross(P, I, z):
    d = P[I][:, :, 2] - z; L = []
    for a, b, c in ((0, 1, 2), (1, 2, 0), (2, 0, 1)):
        m = (d[:, a] * d[:, b] < 0) & (d[:, a] * d[:, c] < 0); A, B, C = P[I[m, a]], P[I[m, b]], P[I[m, c]]; L += [A + (B - A) * (d[m, a] / (d[m, a] - d[m, b]))[:, None], A + (C - A) * (d[m, a] / (d[m, a] - d[m, c]))[:, None]]
    return np.concatenate(L)[:, :2]
def upper(q, x): q = q[q[:, 1] > 2.0]; q = q[q[:, 0] >= 0]; o = np.argsort(q[:, 0]); return np.interp(x, q[o, 0], q[o, 1])
k11 = np.round(bod[1][bod[2][:, 0], 1]) == 11; CI = bod[2][k11]; xs = np.linspace(0, .5, 120); Z = np.linspace(-7.1, -3.15, 26); rail = []; top = []
for z in Z:
    c = cross(bod[0], CI, z); f = cross(air[0], air[2], z); c = c[np.abs(c[:, 0]) >= 0]; q = c[c[:, 0] >= 0]; o = np.argsort(-q[:, 1]); q = q[o]; fy = upper(f, q[:, 0]); s = q[:, 1] - fy; i = np.argmax(s < 0) if (s < 0).any() else len(q) - 1; i = max(i, 1); t = s[i - 1] / max(s[i - 1] - s[i], 1e-6); p = q[i - 1] + (q[i] - q[i - 1]) * np.clip(t, 0, 1); rail.append((p[0], p[1], z)); top.append(q[0, 1])
rail = np.array(rail); rail[:, 0] = np.convolve(np.pad(rail[:, 0], 1, "edge"), [.25, .5, .25], "valid"); print("sill", rail[::5].round(2).tolist()); W = lambda z: float(np.interp(z, Z, rail[:, 0])); Y = lambda z: float(np.interp(z, Z, rail[:, 1]))
G1, G2, DK = (.075, .080, .088), (.045, .048, .052), (.018, .018, .020)
# sill rail and the tub below it
K.mir = True; K.look(G2, .55); K.tube(rail + [-.012, .004, 0], .016, 8); K.look(G1, .75)
zz = np.linspace(-6.25, -4.15, 12); K.grid([[(W(z) - .012, Y(z), z), (W(z) - .02, Y(z) - .10, z), (min(W(z) + .02, .42), 2.20, z), (.36, 1.80, z)] for z in zz], False, orient=False, tag="sheet"); K.mir = False
K.grid([[(-.37, 1.80, z), (.37, 1.80, z)] for z in zz[::-1]], False, orient=False, tag="sheet")
z = -6.25; K.grid([[(-.40, y, z), (.40, y, z)] for y in (1.8, 2.44)], False, orient=False, tag="sheet"); z = -4.15; K.grid([[(.40, y, z), (-.40, y, z)] for y in (1.8, 2.52)], False, orient=False, tag="sheet")
# decks between the canopy and the panel, and behind the seat
def deck(z0, z1, n, dy, c):
    K.look(c, .85, 0); S = []
    for z in np.linspace(z0, z1, n): w = max(W(z) - .006, .01); S.append([(x, Y(z) + dy(x / w, z), z) for x in np.linspace(-w, w, 9)])
    K.grid(S[::-1] if z0 < z1 else S, False, orient=False, tag="sheet")
deck(-7.05, -6.2, 6, lambda u, z: .0, DK); deck(-4.2, -3.2, 6, lambda u, z: .0, G2)
# coaming: a hood over the instruments
P = []
for t in np.linspace(0, 1, 7):
    z = -6.22 + t * .60; w = min(W(z) - .02, .345); h = 2.44 + .20 * np.sin(np.clip(t * 1.25, 0, 1) * np.pi / 2); P.append([(w * np.sin(a), Y(z) + (h - Y(z)) * max(np.cos(a), 0) ** .55, z) for a in np.linspace(-np.pi / 2, np.pi / 2, 21)])
K.look(DK, .95, 10); K.grid(P[::-1], False, orient=False, deg=60., tag="sheet"); lip = P[-1]; K.tube(lip, .011, 7)
# panel under it
zp = -5.66; R = rot((1, 0, 0), -.16); at = lambda x, y, d=0.: np.array([0, 2.37, zp]) + R @ np.array([x, y - 2.37, d]); K.look(G1, .6)
edge = [(x, min(y, 2.60)) for x, y, _ in lip]; ring = [at(x, y) for x, y in edge] + [at(.33, 2.16), at(.12, 2.12), at(.12, 1.98), at(-.12, 1.98), at(-.12, 2.12), at(-.33, 2.16)]
import mapbox_earcut as me; r2 = np.array([[q[0], q[1]] for q in ring]); t = me.triangulate_float64(r2, np.array([len(r2)], np.uint32)).reshape(-1, 3).astype(np.int64); u, v = r2[t[:, 1]] - r2[t[:, 0]], r2[t[:, 2]] - r2[t[:, 0]]; a = u[:, 0] * v[:, 1] - u[:, 1] * v[:, 0]; K.add(np.array(ring), np.where((a > 0)[:, None], t, t[:, ::-1]), 20., False, "sheet")
def screen(cx, cy, hw, hh, kind, bezel=.018):
    K.look(DK, .5); K.box(at(cx, cy, .004), (hw + bezel, hh + bezel, .014), R, .006); K.look((1, 1, 1), .12, kind); K.grid([[at(cx - hw, cy - hh, .0195), at(cx + hw, cy - hh, .0195)], [at(cx - hw, cy + hh, .0195), at(cx + hw, cy + hh, .0195)]], False, orient=False, tag="sheet"); K.look((.12, .125, .13), .55)
    for i in range(5):
        o = (i - 2) * hw * .38
        for q in ((cx + o, cy + hh + bezel * .5), (cx + o, cy - hh - bezel * .5), (cx + hw + bezel * .5, cy + o), (cx - hw - bezel * .5, cy + o)): K.box(at(q[0], q[1], .020), (.0062, .0045, .003), R, .0015)
screen(-.205, 2.435, .078, .078, 23); screen(.205, 2.435, .078, .078, 22); screen(0, 2.275, .078, .088, 24)
# up-front keypad below the head-up display
K.look(DK, .5); K.box(at(0, 2.475, .012), (.085, .070, .022), R, .008); K.look((.02, .16, .05), .2, 7); K.box(at(0, 2.522, .034), (.070, .012, .003), R, .002); K.look((.13, .135, .14), .55)
for i in range(4):
    for k in range(3): K.box(at((i - 1.5) * .034, 2.488 - k * .026, .036), (.0125, .0090, .004), R, .002)
for x, y, r in ((-.105, 2.31, .012), (.105, 2.31, .012), (-.105, 2.25, .010), (.105, 2.25, .010), (-.27, 2.30, .016), (.27, 2.30, .016), (-.205, 2.31, .012), (.205, 2.31, .012)): K.look((.09, .095, .10), .45); K.lathe(at(x, y), R @ [0, 0, 1.], [(0, r * 1.25), (.004, r * 1.2), (.005, r), (.020, r * .92), (.021, 0)], 16)
for x in (-.30, .30):
    for k in range(4): K.look((.55, .55, .55), .25, 3); K.lathe(at(x, 2.24 + k * .035), R @ [0, -.35, 1.], [(0, .003), (.018, .0035), (.022, .0)], 8)
K.look((.75, .55, .02), .5); K.box(at(-.30, 2.545, .010), (.016, .010, .008), R, .002); K.look((.55, .02, .02), .4); K.box(at(.30, 2.545, .010), (.014, .010, .008), R, .002)
# head-up display: projector, posts and combiner
K.look(DK, .6); K.box((0, 2.635, -5.80), (.082, .030, .115), rot((1, 0, 0), .05), .010); K.mir = True; K.look(G2, .5); K.tube([(.088, 2.63, -5.735), (.092, 2.70, -5.765), (.088, 2.80, -5.835)], .0058, 7); K.mir = False; K.look((.006, .010, .008), .06, 9); K.box((0, 2.667, -5.80), (.060, .003, .080), rot((1, 0, 0), .05), .002)
# side consoles, throttle, stick
K.mir = True; K.look(G1, .65); K.box((.315, 2.10, -5.02), (.085, .165, .60), bev=.012); K.look(DK, .7); K.box((.315, 2.268, -5.02), (.070, .006, .58), bev=.003); K.mir = False; rng = np.random.default_rng(4)
for sx in (-1, 1):
    for i, zc in enumerate(np.arange(-5.52, -4.52, .125)):
        K.look(G1 if i % 2 else G2, .6); K.box((sx * .315, 2.276, zc), (.062, .004, .056), bev=.002)
        for k in range(4):
            x = sx * .315 + (k % 2 - .5) * .058; z = zc + (k // 2 - .5) * .052; u = rng.random()
            if sx < 0 and -5.30 < zc < -4.98: continue
            if sx > 0 and -5.25 < zc < -5.0: continue
            if u < .4: K.look((.10, .105, .11), .45); K.lathe((x, 2.279, z), (0, 1, 0), [(0, .013), (.004, .012), (.006, .0095), (.018, .009), (.019, 0)], 14)
            elif u < .75: K.look((.6, .6, .6), .25, 3); K.lathe((x, 2.279, z), (.0, 1, .3 if rng.random() < .5 else -.3), [(0, .003), (.017, .0035), (.021, 0)], 8)
            else: K.look([(.05, .30, .06), (.40, .22, .02), (.10, .10, .11)][int(rng.random() * 3)], .3, 7 if rng.random() < .5 else 0); K.box((x, 2.283, z), (.014, .005, .010), bev=.002)
K.look(DK, .5); K.box((-.305, 2.30, -5.14), (.030, .020, .13), bev=.006); K.look(G2, .4); K.tube([(-.305, 2.31, -5.10), (-.300, 2.385, -5.095)], .012, 10); K.look(DK, .55, 10); K.box((-.290, 2.405, -5.10), (.052, .026, .038), rot((0, 0, 1), .12), .018); K.look((.35, .02, .02), .4); K.lathe((-.250, 2.425, -5.118), (0.2, 1, 0), [(0, .007), (.006, .006), (.007, 0)], 10)
K.look(DK, .5); K.lathe((.300, 2.275, -5.12), (0, 1, 0), [(0, .046), (.012, .044), (.030, .026), (.045, .020)], 18); K.look(DK, .55, 10); K.tube([(.300, 2.31, -5.12), (.299, 2.36, -5.124), (.297, 2.41, -5.130), (.294, 2.455, -5.142)], [.019, .023, .021, .024], 14); K.look((.12, .12, .13), .4); K.lathe((.294, 2.465, -5.140), (0, 1, .25), [(0, .008), (.010, .009), (.012, 0)], 12); K.look((.40, .02, .02), .35); K.lathe((.280, 2.460, -5.128), (-.3, .8, .5), [(0, .006), (.006, .006), (.008, 0)], 10)
# seat: pan, back, headrest, side bolsters, firing handle
K.look((.055, .062, .045), .85, 10); K.box((0, 2.00, -4.78), (.20, .045, .24), rot((1, 0, 0), .10), .03); K.box((0, 2.34, -4.47), (.19, .34, .045), rot((1, 0, 0), .24), .03); K.look(DK, .8, 10); K.box((0, 2.77, -4.36), (.145, .115, .055), rot((1, 0, 0), .20), .035); K.look(G2, .6)
K.mir = True; K.box((.215, 2.05, -4.75), (.018, .11, .26), bev=.012); K.box((.205, 2.45, -4.42), (.015, .42, .07), rot((1, 0, 0), .24), .010); K.look((.16, .15, .10), .8, 10); K.tube([(.085, 2.70, -4.40), (.088, 2.62, -4.47), (.075, 2.40, -4.53), (.060, 2.18, -4.60)], .016, 6, flat=.25); K.mir = False
K.look((.70, .55, .02), .5); K.tube([(-.035, 2.045, -5.01), (-.04, 2.10, -5.03), (0, 2.135, -5.04), (.04, 2.10, -5.03), (.035, 2.045, -5.01)], .008, 8)
# bow of the canopy behind the pilot
c = cross(bod[0], CI, -4.28); c = c[np.argsort(np.arctan2(c[:, 1] - 2.45, c[:, 0]))]; c = c[c[:, 1] > Y(-4.28) - .01]; K.look(G2, .5); K.tube([(x * .955, 2.45 + (y - 2.45) * .955, -4.28) for x, y in c[::3]], .020, 8)
for q in K.parts:                                                         # open sheets look at the pilot
    if q["tag"] == "sheet" and ((E - q["P"]) * q["N"]).sum(1).mean() < 0: q["T"] = q["T"][:, ::-1]; q["N"] = -q["N"]
P, T = solid(K.parts); V = Vis(P, T, res=900); B = bake(K.parts, V, low=.35, exp=.8); B = [(*b[:6], np.clip(b[6], .10, 1)) for b in B]; hm(f"{OUT}/cockpit.hm", [("body", *join(B)[:4], join(B)[4])]); print("cockpit", len(T), "triangles", P.min(0).round(2), P.max(0).round(2))
# digits 0-9, minus, point: 12 cells of 40 x 64
from PIL import Image, ImageDraw, ImageFont
f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed-Bold.ttf", 66); im = Image.new("L", (480, 64)); d = ImageDraw.Draw(im)
for i, ch in enumerate("0123456789-."): w = d.textlength(ch, f); d.text((i * 40 + 20 - w / 2, 57), ch, 255, f, anchor="ls")
im.save(sys.argv[3] if len(sys.argv) > 3 else f"{OUT}/digits.webp", lossless=True)
