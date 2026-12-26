"""pack.py: collects the baked vegetation into data/flora (KTX2 textures, compressed meshes, flora.json)."""
import os, json, glob, shutil, subprocess, sys, cv2, re
S = os.environ.get("SCRATCH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build")); G = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../..")); D = f"{G}/data/flora"; O = f"{S}/trees/out"; os.makedirs(D, exist_ok=True); T = f"{S}/trees/bark"; os.makedirs(T, exist_ok=True)
SP = ["pine_b", "fir_a", "fir_s", "pine_s", "oak", "ash", "aspen", "palm", "joshua", "saguaro", "bush", "sage", "karoo", "elm"]; info = {}; jobs = []; mesh = []
def bark(m):
    if 'name' in m:                                 # scans with their own layout: trunk 1024, branches 512
        z = (1024, 1024) if m['name'].endswith('trunk') else (512, 1024) if m['name'].endswith('_bark') else (512, 512)
        for k, f in (('a', m['base']), ('n', m['normal'])):
            o = f"{D}/bark_{m['name']}_{k}.ktx2"; p = f"{T}/{m['name']}_{k}.png"
            if not any(o == j[1] for j in jobs): cv2.imwrite(p, cv2.resize(cv2.imread(f)[..., :3], z, interpolation=cv2.INTER_AREA)); jobs.append((p, o))
        return m['name']
    b = os.path.basename(m['base']); n = re.sub(r'^\d+_|(_diff)?(-[0-9a-f]{8})?\.png$|_color_1k\.jpg$', '', b); n = re.sub(r'_diff$', '', n)
    for k, f in (('a', m['base']), ('n', m.get('normal'))):
        o = f"{D}/bark_{n}_{k}.ktx2"
        if f and not any(o == j[1] for j in jobs):
            im = cv2.imread(f)[..., :3]; im = cv2.resize(im, (512, 512), interpolation=cv2.INTER_AREA) if im.shape[0] > 512 else im; p = f"{T}/{n}_{k}.png"; cv2.imwrite(p, im); jobs.append((p, o))
    return n
for n in SP + ["clump_" + c for c in ("spruce", "pine", "mixed", "broadleaf", "aspens")]:
    i = json.load(open(f"{O}/{n}/info.json")); e = dict(**({"twig": 1} if "twig" in i else {}), **({"mean": i["mean"]} if "mean" in i else {}), half=[round(x, 3) for x in i["half"]], cy=round(i["cy"], 3))
    for f in glob.glob(f"{O}/{n}/*.ktx2"): k = os.path.basename(f); (n in ("bush", "sage", "karoo") and k.startswith("imp")) or shutil.copy(f, f"{D}/{n}_{k}")
    if "mats" in i:
        e["mats"] = {k: bark(v) for k, v in i["mats"].items()}
        for l in (0, 1): mesh.append(f"{O}/{n}/lod{l}.hm=res://data/flora/{n}_{l}.mz")
    info[n] = e
json.dump(info, open(f"{D}/flora.json", "w"), separators=(",", ":"))
subprocess.run(["xargs", "-P4", "-L1", f"{S}/ktxenc.sh"], input="\n".join(f"{a} {b} 160" for a, b in jobs if not os.path.exists(b) or os.path.getmtime(b) < os.path.getmtime(a) - 5), text=True)
r = subprocess.run([f"{S}/engine/godot", "--headless", "--path", G, "--script", "res://tools/godot/meshes.gd", "--"] + mesh, capture_output=True, text=True); print("\n".join(l for l in (r.stdout + r.stderr).splitlines() if re.match(r"ok|FAIL|SCRIPT|ERROR", l)))
print("flora total %.1f MB" % (sum(os.path.getsize(f) for f in glob.glob(f"{D}/*")) / 1e6))
