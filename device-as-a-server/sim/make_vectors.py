"""Writes core/vectors/track.json: the Python filter's answers, which the Rust engine must reproduce."""
import json, math, pathlib
import numpy as np
from track import Track, noise

rng = np.random.default_rng(11)
f, st, pos, h, out, t = Track(), np.zeros(2), np.zeros(2), 0.3, [], 0.0
for phase, steps, dt, v in (("still", 90, 60.0, 0.0), ("car", 200, 2.0, 14.0), ("still", 40, 60.0, 0.0), ("walk", 60, 15.0, 1.3), ("bike", 60, 5.0, 5.0)):
    for i in range(steps):
        t += dt; h += 0.4 * (rng.random() < 0.05); pos = pos + v * dt * np.array([math.cos(h), math.sin(h)])
        z = pos + noise(rng, st, dt, 22 if v == 0 else 6, 120 if v == 0 else 25)
        if rng.random() < 0.04: z = z + 150 * rng.standard_normal(2)
        if phase == "car" and 90 <= i: z = z + np.array([400.0, -250.0])          # a real jump, as after a tunnel
        if phase == "car" and i == 199: pos = pos + np.array([400.0, -250.0])
        acc = float((33 if v == 0 else 9) * rng.uniform(.7, 1.4))
        z, acc = np.round(z, 3), round(acc, 3)
        p = f.update(t, z.copy(), acc, phase)
        out.append([t, *z.tolist(), acc, phase, round(float(p[0]), 6), round(float(p[1]), 6)])
path = pathlib.Path(__file__).parent.parent / "core/vectors/track.json"
path.write_text("[\n" + ",\n".join(json.dumps(r) for r in out) + "\n]\n")
print(len(out), "steps,", path.stat().st_size, "bytes")
