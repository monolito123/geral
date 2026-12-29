"""Reference filter for the anti-jitter engine, with a simulated check.
Constant-velocity Kalman filter + accuracy-weighted updates + outlier gate + stationary lock."""
import math, sys
import numpy as np

class Track:
    GATE = 13.8                                    # chi-square, 2 degrees of freedom, 99.9 %
    Q = {"still": 0.02, "walk": 0.6, "bike": 1.2, "car": 3.0}   # process noise, m/s^2

    def __init__(s): s.x = None; s.odd = []; s.far = []; s.moved = False; s.anchor = None; s.w = 0.0; s.shown = None

    def publish(s, t, z, acc, activity):
        """What the circle sees: a parked phone does not twitch on the map."""
        p = np.array(s.update(t, z, acc, activity))
        if s.shown is None or activity != "still" or np.linalg.norm(p - s.shown) > max(30.0, acc): s.shown = p
        return s.shown

    def update(s, t, z, acc, activity):
        """z = east/north metres, acc = reported 68 % radius. Returns the position to publish."""
        r = max(acc, 3.0) ** 2 / 2.3               # 68 % radius -> per-axis variance
        if activity == "still":                    # stationary lock: weighted mean, no drift
            if s.anchor is None: s.anchor, s.w = (np.array(s.x[:2]) if s.x is not None else z.copy()), 1 / r
            near = 3 * math.sqrt(2 * r)
            if np.linalg.norm(z - s.anchor) < near: s.w += 1 / r; s.anchor = s.anchor + (z - s.anchor) / (r * s.w); s.far = []
            else:                                  # moved while switched off: agreeing fixes far away, or a quarter of an hour of them
                s.far = [o for o in s.far if np.linalg.norm(z - o[1]) < near] + [(t, z)]
                if len(s.far) >= 3 and (np.linalg.norm(z - s.anchor) > 500 or t - s.far[0][0] > 900): s.anchor, s.w, s.far, s.moved = z.copy(), 1 / r, [], True
            s.t = t; return s.anchor
        if s.x is None or s.anchor is not None:    # first fix, or movement starts from the anchor
            p0 = s.anchor if s.anchor is not None else z
            s.x = np.array([p0[0], p0[1], 0.0, 0.0]); s.P = np.diag([r, r, 25.0, 25.0]); s.t = t if s.anchor is None else s.t; s.anchor = None
        dt = max(t - s.t, 1e-3); s.t = t
        F = np.eye(4); F[0, 2] = F[1, 3] = dt
        q = s.Q[activity] ** 2; a, b, c = dt**4 / 4, dt**3 / 2, dt**2
        Q = q * np.array([[a, 0, b, 0], [0, a, 0, b], [b, 0, c, 0], [0, b, 0, c]])
        s.x, s.P = F @ s.x, F @ s.P @ F.T + Q
        y = z - s.x[:2]; S = s.P[:2, :2] + np.eye(2) * r
        if y @ np.linalg.solve(S, y) > s.GATE:                                    # outlier: coast on the last speed …
            s.odd = [o for o in s.odd if np.linalg.norm(z - o[1]) < 60 * (t - o[0]) + 3 * math.sqrt(r)] + [(t, z)]
            if len(s.odd) < 3: return s.x[:2]
            (t0, z0), (t1, z1) = s.odd[0], s.odd[-1]; v = (z1 - z0) / (t1 - t0)   # … until three odd fixes agree with each other
            if np.linalg.norm(v) > 70 or np.linalg.norm(s.odd[1][1] - (z0 + v * (s.odd[1][0] - t0))) > 4 * math.sqrt(r): s.odd = s.odd[1:]; return s.x[:2]
            s.x = np.array([*z, *v]); s.P = np.diag([r, r, 25.0, 25.0]); s.odd = []; return s.x[:2]
        s.odd = []; K = s.P[:, :2] @ np.linalg.inv(S); s.x = s.x + K @ y; s.P = (np.eye(4) - K @ np.eye(2, 4)) @ s.P
        return s.x[:2]

def noise(rng, st, dt, sig, tau):
    k = math.exp(-dt / tau); st[:] = k * st + math.sqrt(1 - k * k) * sig * rng.standard_normal(2); return st + 2 * rng.standard_normal(2)

def night(rng, hours=8):
    f, st, raw, out, prev = Track(), np.zeros(2), 0.0, 0.0, None; jump = None
    for i in range(hours * 60):
        t = i * 60.0; z = noise(rng, st, 60, 22, 120).copy(); acc = 33 * rng.uniform(.7, 1.4)
        if jump is None and rng.random() < 1 / 120: jump = (i + rng.integers(1, 7), rng.uniform(80, 260), rng.uniform(0, 6.28))
        if jump:
            if i > jump[0]: jump = None
            else: z += jump[1] * np.array([math.cos(jump[2]), math.sin(jump[2])])
        p = np.array(f.publish(t, z, acc, "still"))
        if prev is not None: raw += np.linalg.norm(z - prev[0]); out += np.linalg.norm(p - prev[1])
        prev = (z, p)
    return raw, out

def drive(rng, minutes=20):
    f, st, pos, h, v = Track(), np.zeros(2), np.zeros(2), 0.0, 0.0; er, ek, dt = [], [], 2.0; turn, sign = 0, 1
    for i in range(int(minutes * 60 / dt)):
        if turn == 0 and rng.random() < 0.02: turn, sign = 6, rng.choice([-1, 1])             # brake for 3 steps, then turn for 3
        target = 0 if (i // 60) % 4 == 3 else (5 if turn else 14); v += np.clip(target - v, -3 * dt, 2 * dt)
        if 0 < turn <= 3: h += sign * math.pi / 6
        turn = max(0, turn - 1)
        pos = pos + v * dt * np.array([math.cos(h), math.sin(h)]); z = pos + noise(rng, st, dt, 6, 25); acc = 9 * rng.uniform(.7, 1.4)
        if rng.random() < 0.01: z = z + rng.uniform(60, 200) * rng.standard_normal(2)
        p = f.update(i * dt, z, acc, "car")
        if i > 5: er.append(np.linalg.norm(z - pos)); ek.append(np.linalg.norm(p - pos))
    return er, ek

if __name__ == "__main__":
    rng = np.random.default_rng(7); n = [night(rng) for _ in range(100)]; r, o = np.array(n).T / 1000
    print(f"phone on a bedside table, 8 h, 100 nights: raw fixes walk {r.mean():.1f} km a night, filtered {o.mean():.3f} km")
    er, ek = [], []
    for _ in range(30): a, b = drive(rng); er += a; ek += b
    q = lambda v, p: np.percentile(v, p)
    print(f"city driving, 30 trips: raw error median {q(er,50):.1f} m, 95% {q(er,95):.1f} m, 99.9% {q(er,99.9):.0f} m | filtered median {q(ek,50):.1f} m, 95% {q(ek,95):.1f} m, 99.9% {q(ek,99.9):.0f} m")
