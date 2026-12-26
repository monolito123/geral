"""make.py out/ [names] : synthesises every sound of the game. Loops are built with circular filters, so they have no seam."""
import sys, os, numpy as np, soundfile as sf
R = 32000; OUT = sys.argv[1]; WANT = set(sys.argv[2:]); rng = np.random.default_rng(11); os.makedirs(OUT, exist_ok=True)
def T(s): return np.arange(int(s * R)) / R
def shape(n, pts, seed=None):
    """noise of n samples with a spectrum given as (Hz, dB) points"""
    g = np.random.default_rng(seed) if seed is not None else rng; f = np.fft.rfftfreq(n, 1 / R); p = np.array(pts, float); a = 10 ** (np.interp(np.log(np.maximum(f, 1)), np.log(p[:, 0]), p[:, 1]) / 20); a[0] = 0
    x = np.fft.irfft(a * np.exp(2j * np.pi * g.random(len(f))) * np.sqrt(-np.log(np.maximum(g.random(len(f)), 1e-9))), n); return x / np.sqrt((x ** 2).mean())
def filt(x, pts): f = np.fft.rfftfreq(len(x), 1 / R); p = np.array(pts, float); a = 10 ** (np.interp(np.log(np.maximum(f, 1)), np.log(p[:, 0]), p[:, 1]) / 20); a[0] = 0; return np.fft.irfft(np.fft.rfft(x) * a, len(x))
def slow(n, k, depth, seed): """periodic random swell with up to k cycles in the loop"""; g = np.random.default_rng(seed); t = np.arange(n) / n * 2 * np.pi; x = sum(np.cos(t * i + g.random() * 6.28) * g.normal() / np.sqrt(i) for i in range(1, k + 1)); x = x / np.abs(x).max(); return 1 + depth * x
def add(b, x, at, a=1.):
    i = (int(at * R) + np.arange(len(x))) % len(b); np.add.at(b, i, x * a)
def room(x, s=1.2, wet=.3, bright=3000, seed=5): n = len(x); g = np.random.default_rng(seed); h = np.zeros(n); m = min(int(s * 3 * R), n); h[:m] = g.normal(size=m) * np.exp(-np.arange(m) / R / s * 4.6); h = filt(h, [(20, -20), (200, 0), (bright, 0), (bright * 3, -24), (16000, -50)]); h /= np.sqrt((h ** 2).sum()); return x + wet * np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(h), n)
def save(n, x, peak=.8, q=.35):
    if WANT and n not in WANT: return
    x = np.asarray(x); x = x / np.abs(x).max() * peak; sf.write(f"{OUT}/{n}.ogg", x.astype(np.float32), R, format="OGG", subtype="VORBIS", compression_level=1 - q); os.replace(f"{OUT}/{n}.ogg", f"{OUT}/{n}.oga")
def comp(x, k=1.6): return np.tanh(x / np.sqrt((x ** 2).mean()) * k * .35)
# --- engines: a train of firing pulses, each cylinder a little different, through the resonances of the exhaust
def engine(rpm, cyl, sec, bright, rough, seed, sub=.35):
    g = np.random.default_rng(seed); cyc = rpm / 120; nc = max(int(round(sec * cyc)), 1); n = int(nc / cyc * R); x = np.zeros(n); amp = 1 + g.normal(size=cyl) * .13; tim = g.normal(size=cyl) * .010; L = int(.030 * R); t = np.arange(L) / R
    for c in range(nc):
        k = 1 + g.normal() * .05
        for i in range(cyl):
            at = (c + (i + tim[i]) / cyl) / cyc; p = np.exp(-t * 260) * np.sin(2 * np.pi * 190 * t) + .7 * np.exp(-t * 700) * np.sin(2 * np.pi * 610 * t + .4) + bright * np.exp(-t * 1500) * np.sin(2 * np.pi * 1750 * t); p += rough * g.normal(size=L) * np.exp(-t * 420) * .5; add(x, p, at, amp[i] * k * (1 + g.normal() * rough * .3))
    t = np.arange(n) / R; x = x / np.sqrt((x ** 2).mean()); f0 = rpm / 60; x = x + sub * np.sin(2 * np.pi * f0 * t) + sub * .8 * np.sin(2 * np.pi * f0 * 1.5 * t + 1) if abs((f0 * n / R) % .5) < 1e-6 or True else x
    return comp(filt(x, [(20, -14), (60, 0), (140, 3), (330, 1), (700, -2), (1600, -5 + 6 * bright), (4200, -16 + 9 * bright), (12000, -40)]))
save("car_lo", engine(1500, 6, 4, .25, .35, 1, .5)); save("car_mid", engine(3200, 6, 4, .5, .28, 2, .3)); save("car_hi", engine(5800, 6, 4, .95, .25, 3, .12))
n = int(4 * R / 45) * 45; n = int(round(180 / 45 * R)); t = np.arange(n) / R; x = np.zeros(n); L = int(.02 * R); tt = np.arange(L) / R; g = np.random.default_rng(4); blade = [1, .93, 1.06]
for k in range(int(n / R * 135)): add(x, (np.exp(-tt * 330) * np.sin(2 * np.pi * 118 * tt) + .55 * np.exp(-tt * 900) * np.sin(2 * np.pi * 420 * tt) + .5 * g.normal(size=L) * np.exp(-tt * 380)), k / 135, blade[k % 3] * (1 + g.normal() * .04))
save("prop", comp(filt(x / x.std() + .35 * shape(n, [(30, -10), (120, 0), (600, -4), (2500, -14), (9000, -34)], 5), [(25, -12), (80, 0), (300, 1), (900, -3), (3000, -12), (9000, -34)])))
n = 6 * R; t = np.arange(n) / R; roar = shape(n, [(20, -8), (60, 0), (180, 2), (500, -2), (1500, -10), (5000, -20), (14000, -36)], 6) * slow(n, 40, .22, 7); wh = sum(np.sin(2 * np.pi * round(f * 6) / 6 * t + .6 * np.sin(2 * np.pi * k / 6 * t)) * a for f, a, k in ((1830, .20, 1), (2745, .30, 2), (3660, .16, 1), (5490, .08, 3)))
save("jet", comp(roar * .75 + wh * .45 + .5 * shape(n, [(500, -30), (1500, -8), (3000, 0), (6000, -6), (14000, -26)], 8) * .5)); cr = shape(n, [(20, -6), (50, 2), (140, 4), (400, 0), (1200, -7), (4000, -16), (14000, -30)], 9); cr = np.sign(cr) * np.abs(cr) ** 1.5 + .35 * np.maximum(cr, 0) ** 2.4; save("burner", comp(cr * slow(n, 60, .30, 10), 1.4))
x = engine(1800 / 2, 12, 5, .05, .5, 12, 1.1); n = len(x); save("diesel", comp(filt(x, [(20, 0), (70, 6), (160, 0), (400, -9), (1200, -22), (4000, -44)]) / 1. + .25 * shape(n, [(30, -4), (150, 0), (500, -8), (2000, -26), (9000, -50)], 13) * slow(n, 30, .4, 14)))
# --- rolling, rushing, squealing
n = 5 * R; save("tyre", shape(n, [(30, -12), (90, 0), (260, 1), (700, -3), (1400, -8), (4000, -24), (12000, -46)], 20) * slow(n, 14, .12, 21)); x = shape(n, [(40, -10), (200, -2), (900, 0), (3000, -3), (8000, -14), (15000, -28)], 22) * .5; g = np.random.default_rng(23)
for k in range(1500): L = int(g.uniform(.002, .010) * R); add(x, g.normal(size=L) * np.exp(-np.arange(L) / L * 5), g.random() * 5, g.exponential(1.1))
save("gravel", comp(x)); t = np.arange(n) / R; ph = 2 * np.pi * np.cumsum(1020 * slow(n, 30, .035, 24)) / R; ph *= round(ph[-1] / 2 / np.pi) * 2 * np.pi / ph[-1]; sq = sum(np.sin(ph * k) * a for k, a in ((1, 1), (2, .45), (3, .30), (4, .12))); save("skid", comp((sq * slow(n, 50, .35, 25) + .8 * shape(n, [(100, -30), (500, -8), (1100, 0), (2600, -5), (7000, -20), (15000, -36)], 26) * slow(n, 60, .4, 27))))
n = 7 * R; save("wind", shape(n, [(25, -4), (80, 0), (250, -2), (700, -5), (1800, -13), (5000, -26), (14000, -48)], 30) * slow(n, 16, .28, 31)); save("wash", comp(shape(n, [(40, -10), (150, 0), (600, -1), (2200, -5), (6000, -14), (15000, -30)], 32) * slow(n, 46, .34, 33)))
# --- places
n = 18 * R; x = .30 * shape(n, [(30, -4), (90, 0), (300, -6), (900, -16), (3000, -34), (12000, -60)], 40); g = np.random.default_rng(41)
for k in range(8):
    L = int(g.uniform(4.5, 7.5) * R); u = np.arange(L) / L; env = np.sin(np.pi * np.minimum(u / .34, 1) / 2) ** 3 * np.exp(-np.maximum(u - .30, 0) * 6.5); lo = shape(L, [(40, -6), (140, 0), (500, -3), (1500, -12), (5000, -30), (14000, -50)], 42 + k); hi = shape(L, [(100, -30), (700, -8), (2200, 0), (6000, -5), (14000, -18)], 60 + k); add(x, env * (lo * np.exp(-u * 2.) + hi * .55 * np.clip(u * 3.2, 0, 1)), k * 18 / 8 + g.uniform(-.5, .5), g.uniform(.55, 1.))
save("sea", comp(x, 1.2)); n = 16 * R; gust = np.clip(slow(n, 9, .75, 71), .12, None) ** 1.6; save("breeze", shape(n, [(30, -6), (100, 0), (300, -4), (900, -14), (3000, -32), (12000, -60)], 72) * .55 * gust + .30 * shape(n, [(200, -40), (1200, -12), (3200, 0), (7000, -5), (14000, -20)], 73) * gust ** 1.7 * slow(n, 220, .5, 74)); save("rain", comp(shape(n, [(60, -20), (400, -8), (1500, -3), (5000, 0), (12000, -5)], 75) + .0))
n = 20 * R; x = shape(n, [(25, -3), (60, 0), (160, -5), (500, -14), (1500, -26), (5000, -46), (14000, -70)], 80) * slow(n, 12, .25, 81); g = np.random.default_rng(82)
for k in range(9):
    L = int(g.uniform(4, 8) * R); u = np.arange(L) / L; add(x, np.exp(-((u - .5) / .17) ** 2) * shape(L, [(40, -8), (120, 0), (600, -3), (1500, -9), (4000, -25), (14000, -50)], 90 + k), g.random() * 20, g.uniform(.35, .9))
tt = T(.5)
for k, (at, f) in enumerate(((3.2, 415), (3.75, 415), (11.6, 350), (16.9, 494))): h = sum(np.sign(np.sin(2 * np.pi * f * m * tt)) * a for m, a in ((1, .5), (1.26, .5))) * np.minimum(tt * 40, 1) * np.minimum((.5 - tt) * 30, 1); h = np.concatenate([h, np.zeros(R * 2)]); add(x, filt(room(h, 1.6, .9), [(100, -20), (400, 0), (900, -4), (2500, -22), (9000, -60)]), at, .10)
save("city", x)
# --- birds, crickets
def note(f0, f1, d, vib=0., vf=30., harm=.12, curve=1.): u = T(d) / d; f = f0 + (f1 - f0) * u ** curve + vib * np.sin(2 * np.pi * vf * u * d); p = 2 * np.pi * np.cumsum(f) / R; return (np.sin(p) + harm * np.sin(2 * p) + harm * .3 * np.sin(3 * p)) * np.sin(np.pi * np.clip(u, 0, 1)) ** .7 * (1 - .35 * u)
n = 26 * R; x = np.zeros(n); g = np.random.default_rng(100)
def phrase(kind, at, a):
    if kind == 0: add(x, note(3250, 3050, .22), at, a); add(x, note(2650, 2500, .34), at + .30, a)
    elif kind == 1:
        f = g.uniform(4100, 5200)
        for i in range(int(g.integers(9, 16))): add(x, note(f * 1.16, f * .92, .045, harm=.05), at + i * .068, a * min(1, .3 + i * .12))
    elif kind == 2:
        c = at
        for i in range(int(g.integers(5, 9))): d = g.uniform(.06, .20); f = g.uniform(2300, 4400); add(x, note(f, f * g.uniform(.75, 1.35), d, g.uniform(0, 260), g.uniform(18, 45), .10), c, a * g.uniform(.6, 1)); c += d + g.uniform(.02, .10)
    elif kind == 3:
        for i, (o, d) in enumerate(((0, .22), (.36, .55), (1.10, .24), (1.50, .24))): add(x, note(470, 500 if i == 1 else 460, d, 5, 6, .05), at + o, a * .9)
    else:
        for i in range(int(g.integers(2, 5))): add(x, note(6600, 5200, .035, harm=.03), at + i * g.uniform(.16, .34), a * .6)
for k in range(30): phrase(int(g.choice([0, 1, 2, 3, 4], p=[.16, .20, .30, .14, .20])), g.random() * 26, g.uniform(.10, .9) ** 1.4)
save("birds", filt(room(x, 1.5, .55, 4500), [(100, -20), (400, 0), (6000, 0), (14000, -8)]), .8, .3); n = 12 * R; t = np.arange(n) / R; x = np.zeros(n)
for k in range(7): f = round(g.uniform(4100, 5000) * 12) / 12; per = 12 / round(12 / g.uniform(.42, .85)); u = (t / per + g.random()) % 1; pul = (np.sin(2 * np.pi * round(g.uniform(28, 36) * 12) / 12 * t) > -.2) * 1.; pul = filt(pul - pul.mean(), [(1, 0), (120, 0), (400, -30), (2000, -80)]) + .5; x += np.sin(2 * np.pi * f * t) * pul * (u < .45) * np.sin(np.pi * np.clip(u / .45, 0, 1)) ** .5 * g.uniform(.15, 1) ** 1.5
save("crickets", x + .02 * shape(n, [(200, -30), (3000, 0), (9000, -6)], 101), .7, .25)
# --- feet
for v in range(4):
    g = np.random.default_rng(200 + v); L = int(.32 * R); t = np.arange(L) / R; nz = lambda s, a, d, p: shape(L, p, s) * np.minimum(t / a, 1) * np.exp(-t / d); r = lambda lo, hi: g.uniform(lo, hi)
    toe = np.roll(np.pad(np.zeros(1), (0, L - 1)), 0); k = int(r(.055, .085) * R); d2 = lambda y: np.concatenate([np.zeros(k), y[:-k]])
    hard = nz(210 + v, .0008, .012, [(100, -14), (500, -3), (1600, 0), (4000, -7), (12000, -26)]) + .9 * np.sin(2 * np.pi * r(95, 125) * t) * np.exp(-t / .018); save(f"step_hard{v}", hard + .55 * d2(nz(220 + v, .002, .030, [(100, -14), (600, -4), (2200, 0), (6000, -9), (14000, -24)])), .7)
    soil = nz(230 + v, .004, .035, [(50, -6), (140, 0), (500, -5), (2000, -13), (8000, -30)]) + .5 * nz(240 + v, .012, .06, [(300, -20), (1500, -4), (4000, 0), (9000, -10)]); save(f"step_soil{v}", soil + .5 * d2(soil), .7)
    save(f"step_sand{v}", nz(250 + v, .020, .065, [(80, -12), (400, -4), (1800, 0), (5000, -5), (14000, -20)]) + .45 * nz(260 + v, .004, .03, [(50, -4), (120, 0), (400, -14), (2000, -34)]), .6); cru = np.zeros(L)
    for q in range(230): at = abs(g.normal(.09, .055)); m = int(r(.0010, .0045) * R); i = int(np.clip(at, 0, .29) * R); cru[i:i + m] += (g.normal(size=m) * np.exp(-np.arange(m) / m * 4) * g.exponential(1.))[:max(L - i, 0)][:m]
    save(f"step_snow{v}", filt(cru, [(100, -18), (600, -4), (1800, 0), (4500, -4), (12000, -18)]) + .25 * nz(270 + v, .01, .05, [(50, -4), (150, 0), (500, -12), (3000, -34)]) * 3, .7)
# --- single events
L = int(1.6 * R); t = np.arange(L) / R; g = np.random.default_rng(300); x = shape(L, [(30, 0), (100, 3), (400, 0), (1500, -4), (6000, -12), (14000, -26)], 301) * np.exp(-t / .16) * 1.6
for k in range(26): f = g.uniform(240, 4200); x += np.sin(2 * np.pi * f * t + g.random() * 6) * np.exp(-t / g.uniform(.04, .30)) * g.uniform(.05, .4)
for k in range(60): at = .05 + g.exponential(.28); m = int(.05 * R); i = int(at * R); u = np.arange(m) / R; i < L - m and np.add.at(x, np.arange(i, i + m), np.sin(2 * np.pi * g.uniform(3200, 9000) * u) * np.exp(-u * 130) * g.uniform(.04, .25))
save("crash", room(np.concatenate([x, np.zeros(R)]), .7, .3), .9); L = int(1.3 * R); t = np.arange(L) / R; x = shape(L, [(80, -10), (300, 0), (1200, 0), (4000, -5), (12000, -16)], 310) * np.minimum(t / .015, 1) * np.exp(-t / .22)
for k in range(50): at = .08 + g.exponential(.25); m = int(.06 * R); i = int(at * R); u = np.arange(m) / R; f = g.uniform(350, 1300); i < L - m and np.add.at(x, np.arange(i, i + m), np.sin(2 * np.pi * (f * u + f * 4 * u * u)) * np.exp(-u * 70) * g.uniform(.1, .5))
save("splash", x); 
for v in range(2): L = int(.8 * R); t = np.arange(L) / R; save(f"stroke{v}", shape(L, [(80, -14), (300, -2), (900, 0), (3000, -6), (10000, -20)], 320 + v) * np.sin(np.pi * np.clip(t / .8, 0, 1)) ** 2 * slow(L, 30, .6, 330 + v), .6)
def tones(fs, d, harm, seed): t = T(d); g = np.random.default_rng(seed); return sum(sum(np.sin(2 * np.pi * f * k * t * (1 + 0 * t) + g.random() * 6) * a for k, a in enumerate(harm, 1)) for f in fs) * np.minimum(t / .03, 1) * np.minimum((d - t) / .06, 1)
save("horn_car", room(np.concatenate([tones((408, 512), .55, (1, .8, .7, .5, .45, .3, .2, .12), 1), np.zeros(R)]), .8, .22)); x = tones((92, 138.5), 2.6, (1, .9, .75, .6, .42, .3, .2, .14, .1, .06), 2) + .15 * shape(int(2.6 * R), [(50, -10), (300, 0), (1500, -8), (6000, -26)], 340); save("horn_ship", room(np.concatenate([comp(x), np.zeros(4 * R)]), 2.6, .55, 1500), .9)
t = T(.05); save("click", np.sin(2 * np.pi * 1350 * t) * np.exp(-t * 130) + .3 * np.sin(2 * np.pi * 2700 * t) * np.exp(-t * 260), .35); t = T(.5); save("door", shape(len(t), [(40, 0), (120, 3), (400, -2), (1500, -10), (6000, -24)], 350) * np.exp(-t / .045) + .35 * np.roll(shape(len(t), [(300, -12), (1500, 0), (5000, -8)], 351) * np.exp(-t / .012), int(.03 * R)), .8)
L = 7 * R; t = np.arange(L) / R; env = sum(np.where(t > a, np.exp(-(t - a) / d) * np.minimum((t - a) / .03, 1), 0) * k for a, d, k in ((0, .25, 1), (.35, .7, .8), (1.1, .9, .65), (2.1, 1.4, .5))); save("thunder", comp(shape(L, [(20, -2), (45, 2), (110, 0), (300, -9), (900, -20), (4000, -44)], 360) * env, 1.2), .95)
print(sum(os.path.getsize(f"{OUT}/{f}") for f in os.listdir(OUT)) // 1024, "KB", len(os.listdir(OUT)), "files")
