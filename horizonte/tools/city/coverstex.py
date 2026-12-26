"""coverstex.py <covers.npz> <out folder> [see.jpg]: the sheet of street covers, 4 tiles of 256 px side by side: colour with coverage in alpha, and normals."""
import sys, numpy as np, cv2
D = np.load(sys.argv[1]); O = sys.argv[2]; C, N, V = [], [], []
for i in range(4):
    c = D["c"][i][..., :3].copy(); n = D["n"][i][..., :3].copy(); a = np.clip(D["a"][i][..., 0] if D["a"][i].ndim == 3 else D["a"][i], 0, 1)
    if i:                                                                       # plain solids: relief from the depth, with softened edges
        z = np.maximum(3 - (D["z"][i][..., 0] if D["z"][i].ndim == 3 else D["z"][i]), -.022); z = cv2.GaussianBlur(z, (0, 0), 1.6); px = (.72, .50, 1.50, .90)[i] / 512; gy, gx = np.gradient(z / px); n = np.dstack([-gx * .55, gy * .55, np.ones_like(gx)])
    c = c / np.maximum(a, .05)[..., None]; k = a < .5; c[k] = c[~k].mean(0); n[k] = (0, 0, 1); f = lambda x: cv2.resize(x, (256, 256), interpolation=cv2.INTER_AREA); c, n, a = f(c), f(n), f(a); n[..., 2] = np.maximum(n[..., 2], .3); n /= np.linalg.norm(n, axis=2, keepdims=True); C.append(np.dstack([np.clip(c, 0, 1) ** (1 / 2.2), a])); N.append(n * .5 + .5); print(i, "mean", c.reshape(-1, 3).mean(0).round(3), "cover", a.mean().round(2))
C = np.concatenate(C, 1); N = np.concatenate(N, 1); cv2.imwrite(O + "/covers_a.png", (C[..., [2, 1, 0, 3]] * 255 + .5).astype(np.uint8)); cv2.imwrite(O + "/covers_n.png", (N[..., ::-1] * 255 + .5).astype(np.uint8))
if len(sys.argv) > 3: cv2.imwrite(sys.argv[3], np.concatenate([np.clip(C[..., 2::-1] * 1.6, 0, 1) * 255, N[..., ::-1] * 255]).astype(np.uint8))
