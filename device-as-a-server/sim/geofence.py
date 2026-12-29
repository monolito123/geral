"""Simulates GPS drift around a 100 m home fence and counts false alerts.
Compares: naive (each fix flips the state) / radius + padding / the full engine from the spec.
Noise model (assumed, not measured): correlated drift (Gauss-Markov, tau 120 s) + white noise + indoor multipath jumps."""
import math, sys
import numpy as np
from track import Track

R, PAD, ENTER_S, EXIT_S = 100.0, 50.0, 60, 120

def day(rng, scenario):
    """truth and fixes for 24 h. Phone reports every 60 s when still, 15 s when moving."""
    t, out = 0.0, []
    commutes = scenario in ("commuter", "neighbour_out")
    trips = [(8*3600, 8.5*3600), (18*3600, 18.5*3600)] if commutes else []
    base = {"home": 0.0, "edge": 85.0, "neighbour": 210.0, "neighbour_out": 210.0, "commuter": 0.0}[scenario]   # metres from centre
    drift = np.zeros(2); jump = None
    while t < 86400:
        moving = any(a <= t < b for a, b in trips); away = commutes and trips[0][1] <= t < trips[1][0]
        if moving:
            a, b = next(p for p in trips if p[0] <= t < p[1]); f = (t - a) / (b - a)
            d = base + 9000 * (f if a == trips[0][0] else 1 - f)
        else: d = base + 9000.0 if away else base
        dt = 15 if moving else 60
        indoor = not moving
        sig, tau = (22.0, 120.0) if indoor else (5.0, 30.0)
        k = math.exp(-dt / tau); drift = k * drift + math.sqrt(1 - k * k) * sig * rng.standard_normal(2)
        if indoor and jump is None and rng.random() < dt / 7200:                         # a multipath jump about every 2 h
            jump = [t + rng.uniform(60, 420), rng.uniform(80, 260), rng.uniform(0, 2 * math.pi), rng.uniform(0.25, 1.0)]
        off = np.zeros(2); acc = 1.5 * sig * rng.uniform(0.7, 1.4)
        if jump:
            if t > jump[0]: jump = None
            else: off = jump[1] * np.array([math.cos(jump[2]), math.sin(jump[2])]); acc = max(acc, jump[1] * jump[3])  # reported accuracy is often optimistic
        p = np.array([d, 0.0]) + drift + off + 3 * rng.standard_normal(2)
        still = not moving and rng.random() > 0.01                                       # motion sensor is right 99 % of the time when still
        wifi_home = scenario in ("home", "edge", "commuter") and d < 100 and rng.random() > 0.02
        out.append((t, float(np.hypot(*p)), float(acc), still, wifi_home, d < R, p)); t += dt
    return out

def truth_flips(fixes): return sum(1 for a, b in zip(fixes, fixes[1:]) if a[5] != b[5])

def naive(fixes):
    s, n = fixes[0][5], 0
    for t, d, acc, still, wifi, tr, _ in fixes:
        if (d < R) != s: s = not s; n += 1
    return n, None

def padded(fixes):
    s, n = fixes[0][5], 0
    for t, d, acc, still, wifi, tr, _ in fixes:
        if s and d > R + PAD: s, n = False, n + 1
        elif not s and d < R: s, n = True, n + 1
    return n, None

def engine(fixes, wifi_on=True):
    s, since, good, n, delays, true_change, run = fixes[0][5], None, 0, 0, [], None, 0
    prev, moved, proof, track = fixes[0][5], [], -1e9, Track()
    for t, d, acc, still, wifi, tr, z in fixes:
        if tr != prev: true_change, prev = t, tr
        run = 0 if still else run + 1 if t else 1
        if not still: moved = moved[-3:] + [t]
        if len(moved) == 4 and t - moved[0] < 300: proof = t                               # four moving readings in five minutes = real motion
        d = float(np.hypot(*track.update(t, z, acc, 'still' if run < 2 else 'car')))       # fence sees the filtered position
        if track.moved: proof, track.moved = t, False                                      # the position itself proves it
        if acc > 100: continue                                                             # gate 1: too vague to judge
        if s:
            want = d - acc > R + PAD and not (wifi_on and wifi); fresh = 300
            need = EXIT_S
        else:
            want = d + 0.5 * acc < R or (wifi_on and wifi); need = 0 if (wifi_on and wifi) else ENTER_S; fresh = 1800
        if not want: since, good = None, 0; continue
        good += 1; since = t if since is None else since
        if t - since >= need and good >= (1 if need == 0 else 3) and (need == 0 or t - proof < fresh):   # nobody arrives or leaves without moving
            s, since, good, n = not s, None, 0, n + 1
            if true_change is not None: delays.append(t - true_change); true_change = None
    return n, delays

CASES = (("home", "asleep at home, centre of fence"), ("edge", "at home, 85 m from the centre"),
         ("neighbour", "next street (210 m), stays in"),
         ("neighbour_out", "next street (210 m), commutes"), ("commuter", "leaves and returns once"))

def run_case(a):
    i, sc, label, days = a; rng = np.random.default_rng([20261228, i]); tot, missed, dw, dg = np.zeros(5), 0, [], []
    for _ in range(days):
        f = day(rng, sc); real = truth_flips(f)
        a, b = naive(f)[0], padded(f)[0]; (c, x), (e, y) = engine(f), engine(f, False)
        tot += (real, max(0, a - real), max(0, b - real), max(0, c - real), max(0, e - real)); missed += max(0, real - c) + max(0, real - e)
        if sc == "commuter": dw += x; dg += y
    return label, tot / days, tot, missed, dw, dg

if __name__ == "__main__":
    from multiprocessing import Pool
    days = int(sys.argv[1]) if len(sys.argv) > 1 else 400
    print(f"{days} simulated days per row; false alerts per day = alerts beyond the real arrivals and departures\n")
    print(f"{'scenario':<34}{'real/day':>9}{'naive':>9}{'padded':>9}{'engine':>9}{'no Wi-Fi':>10}{'missed':>8}{'  engine total':>14}")
    with Pool(4) as p:
        for label, m, tot, missed, dw, dg in p.map(run_case, [(i, a, b, days) for i, (a, b) in enumerate(CASES)]):
            print(f"{label:<34}{m[0]:>9.1f}{m[1]:>9.2f}{m[2]:>9.2f}{m[3]:>9.4f}{m[4]:>10.4f}{missed:>8}{int(tot[3]):>14}")
            for k, v in (("with home Wi-Fi", dw), ("GPS only", dg)):
                if v: print(f"    alert delay {k}: median {np.median(v):.0f} s, 95th percentile {np.percentile(v, 95):.0f} s, n={len(v)}")
