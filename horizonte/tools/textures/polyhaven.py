#!/usr/bin/env python3
"""Fetches CC0 materials and models from polyhaven.com.
   polyhaven.py folder tex 1k Diffuse,Displacement,nor_gl,Rough id id ...      polyhaven.py folder model 1k id id ...  (glTF with its textures)"""
import sys, os, json, urllib.request, concurrent.futures as cf
UA = {"User-Agent": "asset-fetch/1.0"}
def get(u): return urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=120).read()
def save(u, f):
    if os.path.exists(f) and os.path.getsize(f) > 0: return 0
    os.makedirs(os.path.dirname(f), exist_ok=True); b = get(u); open(f + ".part", "wb").write(b); os.replace(f + ".part", f); return len(b)
def tex(out, res, maps, i):
    F = json.loads(get(f"https://api.polyhaven.com/files/{i}")); n = 0; miss = []
    for m in maps:
        k = next((x for x in F if x.lower() == m.lower()), None)
        if k is None or res not in F[k]: miss.append(m); continue
        e = F[k][res]; fmt = "jpg" if "jpg" in e else "png"; n += save(e[fmt]["url"], f"{out}/{i}/{m.lower()}_{res}.{fmt}")
    return f"{i} {n // 1024} KB" + (f" missing {miss}" if miss else "")
def model(out, res, i):
    F = json.loads(get(f"https://api.polyhaven.com/files/{i}")); e = F["gltf"][res]["gltf"]; n = save(e["url"], f"{out}/{i}/{i}.gltf")
    for p, q in e["include"].items():
        if ".." in p or p.startswith("/"): continue
        n += save(q["url"], f"{out}/{i}/{p}")
    return f"{i} {n // 1024} KB"
if __name__ == "__main__":
    out, kind, res = sys.argv[1:4]; a = sys.argv[4:]; f = (lambda i: tex(out, res, a[0].split(","), i)) if kind == "tex" else (lambda i: model(out, res, i)); ids = a[1:] if kind == "tex" else a
    with cf.ThreadPoolExecutor(6) as p:
        for i, r in zip(ids, [p.submit(f, i) for i in ids]):
            try: print(r.result(), flush=True)
            except Exception as x: print(i, "FAILED", x, flush=True)
