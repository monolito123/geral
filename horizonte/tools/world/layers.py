#!/usr/bin/env python3
"""Bends the roads that lead to the bridge so that they run straight onto it, and gives every country road a layer (0, 1, 2 ...) so that two roads that touch or cross never lie at the same height. Run last, after finish.py."""
import json, os, numpy as np
from scipy.spatial import cKDTree
def dense_xyz(p): return [[a[i] + (c[i] - a[i]) * u / 8 for i in range(3)] for a, c in zip(p[:-1], p[1:]) for u in range(9)]
P = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../data/world/world.json'); j = json.load(open(P)); R = j['roads']
b = j['bridge']
for r in R:      # the last 60 m before the bridge become one smooth curve whose first metres lie straight under the end of the ribbon of the bridge
    for back in (False, True):
        p = [list(q) for q in (r['pts'][::-1] if back else r['pts'])]
        for x, d in ((b['x0'], -1.0), (b['x1'], 1.0)):
            if abs(p[0][0] - x) > .5 or abs(p[0][2] - b['z']) > .5: continue
            k = next(i for i in range(len(p)) if np.hypot(p[i][0] - x, p[i][2] - b['z']) > 62); a = np.array([x + 7.2 * d, b['z']]); e = np.array([p[k][0], p[k][2]]); t = np.array([p[k + 1][0] - p[k - 1][0], p[k + 1][2] - p[k - 1][2]]); L = np.hypot(*(e - a)); t = t / np.hypot(*t) * L; s = np.array([d, 0.]) * L; new = []
            for i in range(k): u = i / k; c = (2 * u**3 - 3 * u**2 + 1) * a + (u**3 - 2 * u**2 + u) * s + (3 * u**2 - 2 * u**3) * e + (u**3 - u**2) * t; new.append([round(float(c[0]), 2), round(float(np.interp(np.hypot(*(c - a)), [np.hypot(q[0] - a[0], q[2] - a[1]) for q in p[1:k + 1]], [q[1] for q in p[1:k + 1]])), 3), round(float(c[1]), 2)])
            print('bridge approach', r['name'], 'moved by up to', round(max(min(np.hypot(n[0] - q[0], n[2] - q[2]) for q in dense_xyz(p[:k + 1])) for n in new), 2), 'm'); p[:k] = [[x + 3 * d, new[0][1], b['z']]] + new; r['pts'] = p[::-1] if back else p
def dense(p):
    p = np.array(p, float)[:, [0, 2]]; out = [p[:1]]
    for a, b in zip(p[:-1], p[1:]): n = max(int(np.hypot(*(b - a)) / 3), 1); out.append(a + (b - a) * (np.arange(1, n + 1) / n)[:, None])
    return np.concatenate(out)
pts = [dense(r['pts']) for r in R]; pts.append(dense([[b['x0'] - 7, 0, b['z']], [b['x1'] + 7, 0, b['z']]])); trees = [cKDTree(p) for p in pts]; n = len(pts)
near = [{k for k in range(n) if k != i and trees[i].query(pts[k], distance_upper_bound=14)[0].min() < 14} for i in range(n)]; lay = {}
for i in sorted(range(n), key=lambda i: -len(near[i])): lay[i] = next(k for k in range(99) if all(lay.get(q) != k for q in near[i]))
for i, r in enumerate(R): r['k'] = lay[i]
b['k'] = lay[n - 1]; json.dump(j, open(P, 'w'), separators=(',', ':')); print('layers', max(lay.values()) + 1, [(r['name'], r['k'], sorted(near[i])) for i, r in enumerate(R)], 'bridge', b['k'])
