"""boulder.py: procedural boulders - an ellipsoid broken along random planes, weathered with noise, reduced to two levels of detail."""
import sys, os, re, subprocess, numpy as np; H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H]; from glbx import hm
import meshoptimizer as mo; S = os.environ.get("SCRATCH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build")); P = os.path.abspath(f"{H}/../.."); O = f"{S}/trees/out/plants"
def ico(n):
    t = (1 + 5 ** .5) / 2; V = np.array([[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t], [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]], float); V /= np.linalg.norm(V, axis=1, keepdims=True)
    F = np.array([[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]])
    for _ in range(n):
        E = np.sort(np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]), 1); u, inv = np.unique(E, axis=0, return_inverse=True); inv = inv.ravel(); m = V[u].sum(1); m /= np.linalg.norm(m, axis=1, keepdims=True); a, b, c = (inv.reshape(3, -1) + len(V)); V = np.concatenate([V, m]); F = np.concatenate([np.stack(x, 1) for x in ((F[:, 0], a, c), (F[:, 1], b, a), (F[:, 2], c, b), (a, b, c))])
    return V, F
def noise(p, f, seed, oct=4):
    g = np.random.default_rng(seed); o = np.zeros(len(p)); a = 1.
    for _ in range(oct):
        for _ in range(7): d = g.normal(size=3); d /= np.linalg.norm(d); o += a * np.sin(p @ d * f * g.uniform(.7, 1.4) + g.uniform(0, 6.28)) / 2.6
        f *= 2.03; a *= .52
    return o
def normals(V, F): n = np.zeros_like(V); w = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); [np.add.at(n, F[:, k], w) for k in range(3)]; return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
def boulder(seed, cuts, stretch):
    g = np.random.default_rng(seed); V, F = ico(5); p = V * np.array(stretch); p *= 1 + .10 * noise(V, 1.7, seed, 2)[:, None]
    for _ in range(cuts):
        d = g.normal(size=3) * [1, .8, 1]; d /= np.linalg.norm(d); r = (p @ d).max() * g.uniform(.62, .90); q = p @ d - r; h = q > 0; p[h] -= np.outer(q[h] * .94, d)
    n = normals(p, F); p += n * (.030 * noise(p, 5., seed + 1, 4) - .035 * np.abs(noise(p, 3.1, seed + 2, 3)) ** 2)[:, None]; b = p[:, 1].min(); c = b + .22 * np.ptp(p[:, 1]); p[:, 1] = np.where(p[:, 1] < c, c - (c - p[:, 1]) * .5, p[:, 1]); p[:, 1] -= c - .06; p[:, [0, 2]] -= (p.max(0) + p.min(0))[[0, 2]] / 2; s = np.abs(p[:, [0, 2]]).max(); return p / s, F
def reduce(V, F, t):
    V = V.astype(np.float32); I = F.astype(np.uint32).ravel(); o = np.zeros_like(I); n = mo.simplify(o, I, V, target_index_count=t * 3, target_error=1.); o = o[:n]; u, inv = np.unique(o, return_inverse=True); return V[u], inv.reshape(-1, 3), u
jobs = []
for i, (seed, cuts, st) in enumerate([(3, 16, (1.25, .85, 1.0)), (8, 11, (1.0, 1.05, .92)), (21, 20, (1.5, .62, 1.1))]):
    V, F = boulder(seed, cuts, st); N = normals(V, F)
    for l, t in enumerate((620, 130)):
        v, f, u = reduce(V, F, t); n = N[u]; ao = np.clip(.45 + 1.1 * v[:, 1], .35, 1); C = np.stack([ao, ao * 0, ao * 0, ao * 0 + 1], 1); hm(f"{O}/boulder_{i}_{l}.hm", [("rock", v, n, v[:, [0, 2]], f.ravel(), C)], dict(lods=0)); jobs.append(f"{O}/boulder_{i}_{l}.hm=res://data/flora/boulder_{i}_{l}.mz")
r = subprocess.run([f"{S}/engine/godot", "--headless", "--path", P, "--script", "res://tools/godot/meshes.gd", "--"] + jobs, capture_output=True, text=True); print("\n".join(l for l in (r.stdout + r.stderr).splitlines() if re.match(r"ok|FAIL|SCRIPT|ERROR", l)))
