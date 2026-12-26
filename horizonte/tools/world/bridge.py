"""bridge.py: keeps the ground at both ends of the bridge below the deck. Run after city/green.py; running it twice changes nothing."""
import json, os, cv2, numpy as np
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/world"); b = json.load(open(f"{D}/world.json"))["bridge"]
i = cv2.imread(f"{D}/height.webp", -1); q = i[..., 1].astype(np.int64) * 256 + i[..., 2]; h = q / 65535 * 2816 - 256; v = int(round(b["z"] / 8)) + 2048; u0, u1 = (int(round(b[k] / 8)) + 2048 for k in ("x0", "x1"))
s = np.s_[v - 1:v + 2, u0 + 1:u1]; n = h.copy(); n[s] = np.minimum(h[s], b["deck"] - 1.1); print("lowered", int((n < h - 1e-6).sum()), "nodes by up to %.2f m" % (h - n).max())
w = np.where(n < h - 1e-6, np.clip(np.round((n + 256) / 2816 * 65535), 0, 65535).astype(np.int64), q); i[..., 2] = w & 255; i[..., 1] = w >> 8; cv2.imwrite(f"{D}/height.webp", i, [cv2.IMWRITE_WEBP_QUALITY, 101])
