import sys, numpy as np, cv2
from common import *
hf, mf, out = sys.argv[1:4]; box = list(map(int, sys.argv[4].split(","))) if len(sys.argv) > 4 else [0, 0, N, N]; W = int(sys.argv[5]) if len(sys.argv) > 5 else 1300
x0, y0, x1, y1 = box
h = np.load(f"{OUT}/{hf}", mmap_mode="r")[y0:y1, x0:x1].astype(np.float32); m = np.load(f"{OUT}/{mf}", mmap_mode="r")[y0:y1, x0:x1].astype(np.float32)
s = hillshade(h); c = m * (0.3 + 1.1 * s[..., None])
w = np.clip(-h / 60, 0, 1)[..., None]; sea = np.array([0.02, 0.16, 0.20]) * (1 - w) + np.array([0.008, 0.035, 0.07]) * w
c = np.where(h[..., None] <= 0, sea, c)
o = (np.clip(c * 2.6, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)[..., ::-1]
k = W / o.shape[1]; o = cv2.resize(o, None, fx=k, fy=k, interpolation=cv2.INTER_AREA if k < 1 else cv2.INTER_CUBIC)
for i in range(1, 10):
    cv2.putText(o, str(int(x0 + i * (x1 - x0) / 10)), (int(i * o.shape[1] / 10) - 14, 12), 0, .42, (0, 255, 255), 1); cv2.putText(o, str(int(y0 + i * (y1 - y0) / 10)), (0, int(i * o.shape[0] / 10)), 0, .42, (0, 255, 255), 1)
cv2.imwrite(out, o, [1, 87])
