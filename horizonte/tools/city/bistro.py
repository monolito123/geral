"""bistro.py: reads the Amazon Lumberyard Bistro buildings (CC BY 4.0) from a clone of Jamsers/Bistro-Demo-Tweaked, with the materials its scenes assign."""
import sys, os, re, glob, numpy as np; H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H + "/../veg"]; from glbx import G
R = os.environ.get("BISTRO", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build") + "/src/bistro")
def scene(name):
    """node name -> {surface index: material name}"""
    p = glob.glob(f"{R}/Scenes/**/{name}.tscn", recursive=True)[0]; t = open(p).read(); ext = {m[1]: os.path.basename(m[0])[:-5] for m in re.findall(r'\[ext_resource type="Material"[^\]]*path="([^"]+)" id="([^"]+)"', t)}; out = {}
    for h, q, b in re.findall(r'\[node name="([^"]+)"[^\]]*?parent="([^"]*)"[^\]]*\]\n(.*?)(?=\n\[|\Z)', t, re.S):
        if "ColOcc" not in q: out.setdefault(h, {}).update({int(i): ext.get(e, "?") for i, e in re.findall(r'surface_material_override/(\d+) = ExtResource\("([^"]+)"\)', b)})
    return out
def building(name):
    """[(material, P, N, UV, I)] in metres, world space of the Bistro scene"""
    g = G(glob.glob(f"{R}/Meshes/**/{name}.glb", recursive=True)[0]); mats = scene(name); nm = {i: n.get("name", "") for i, n in enumerate(g.g["nodes"])}; out = []
    for i, m, M in g.world():
        for s, p in enumerate(g.g["meshes"][m]["primitives"]):
            a = p["attributes"]; P = g.acc(a["POSITION"]).astype(np.float64); N = g.acc(a["NORMAL"]).astype(np.float64); uv = g.acc(a["TEXCOORD_0"]).astype(np.float32); I = g.acc(p["indices"]).ravel().astype(np.int64); A = M[:3, :3]; n = N @ np.linalg.inv(A); n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9); d = mats.get(nm[i]) or mats.get(nm[i].replace(".", "_")) or {}
            out.append((d.get(s, "?"), (P @ A.T + M[:3, 3]).astype(np.float32), n.astype(np.float32), uv, I))
    return out
def names(): return sorted(os.path.basename(f)[:-4] for f in glob.glob(f"{R}/Meshes/Section0*/S*B*.glb"))
if __name__ == "__main__":
    import collections
    for n in names():
        c = collections.Counter(); lo = np.full(3, 1e9); hi = -lo
        for m, P, N, U, I in building(n): c[m] += len(I) // 3; lo = np.minimum(lo, P.min(0)); hi = np.maximum(hi, P.max(0))
        print(n, sum(c.values()), "tris, size", (hi - lo).round(1).tolist(), "at", lo.round(1).tolist(), " ".join(f"{k}:{v}" for k, v in c.most_common(20)))
