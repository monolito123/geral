"""textures.py: writes the tiling materials of the city as PNG layers, ready for KTX2: colour at 1024 px and normals at 512 px."""
import sys, os, numpy as np, cv2; H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H]; import old
O = f"{old.S}/bis/layers"; os.makedirs(O, exist_ok=True); KH = f"{old.S}/src/khronos/Models/TrafficCone/glTF"
def nrm(h, k):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k; gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k; n = np.dstack([-gx, gy, np.ones_like(h)]); return n / np.linalg.norm(n, axis=2, keepdims=True)
for i, n in enumerate(old.LAYERS):
    if n == "asphalt":
        a = cv2.imread(f"{KH}/asphalt_02_diff_1k.jpg"); r = cv2.imread(f"{KH}/asphalt_02_rough_1k.jpg", 0).astype(np.float32) / 255; g = cv2.cvtColor(a, cv2.COLOR_BGR2GRAY).astype(np.float32) / 255; m = ((nrm(cv2.GaussianBlur(g, (0, 0), 1.0) * .8 - r * .2, 6.) * .5 + .5) * 255 + .5).astype(np.uint8)[..., ::-1]
    else:
        a = cv2.imread(old.png(n), -1); p = old.png(n, "Normal"); m = cv2.imread(p)[..., :3] if p else np.full((512, 512, 3), (255, 128, 128), np.uint8)
        if n == "Curtains": k = a[..., 3:] / 255.; a = (a[..., :3] * k + np.array([18, 20, 24]) * (1 - k)).astype(np.uint8)
        elif n != "Forge_Metal": a = a[..., :3]
    a = cv2.resize(a, (1024, 1024), interpolation=cv2.INTER_AREA if a.shape[0] >= 1024 else cv2.INTER_CUBIC); m = cv2.resize(m, (512, 512), interpolation=cv2.INTER_AREA)
    if n == "Forge_Metal": a = cv2.resize(a, (512, 512), interpolation=cv2.INTER_AREA); a[..., :3] = 34; cv2.imwrite(f"{O}/iron.png", a); continue
    v = m.astype(np.float32) / 127.5 - 1; v /= np.maximum(np.linalg.norm(v, axis=2, keepdims=True), 1e-4); m = ((v * .5 + .5) * 255 + .5).astype(np.uint8); cv2.imwrite(f"{O}/a_{i:02d}.png", a); cv2.imwrite(f"{O}/n_{i:02d}.png", m); l = (a.astype(np.float32) / 255) ** 2.2; print(i, n, "mean", l.reshape(-1, 3).mean(0)[::-1].round(3), "normal" if (n == "asphalt" or old.png(n, "Normal")) else "flat")
