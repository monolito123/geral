"""roomtex.py: denoises the rooms of rooms.py (Intel Open Image Denoise, through its C interface) and packs them for the game.
usage: python3 roomtex.py <folder with room .npz> <out> <libOpenImageDenoise.so> [preview.jpg]
<out>/room_NN.png: colour (every room at the same mean brightness), alpha = depth inside the room, 0 at the pane, 1 at the back wall, spaced so that a line of sight stays a straight line (2 s / (1 + s))."""
import ctypes as C, numpy as np, cv2, sys, os
D, O, LIB = sys.argv[1:4]; NAMES = "cafe books wine plants furniture electro barber grocer antiques lobby fashion living parlour kitchen bedroom office meeting".split(); DEPTH = dict(living=4.6, parlour=4.6, kitchen=4.6, bedroom=4.6, office=7.0, meeting=7.0)
o = C.CDLL(LIB); P = C.c_void_p
for f, r, a in (("oidnNewDevice", P, [C.c_int]), ("oidnCommitDevice", None, [P]), ("oidnNewFilter", P, [P, C.c_char_p]), ("oidnSetSharedFilterImage", None, [P, C.c_char_p, P, C.c_int] + [C.c_size_t] * 5), ("oidnSetFilterBool", None, [P, C.c_char_p, C.c_bool]), ("oidnCommitFilter", None, [P]), ("oidnExecuteFilter", None, [P]), ("oidnGetDeviceError", C.c_int, [P, C.POINTER(C.c_char_p)])): g = getattr(o, f); g.restype = r; g.argtypes = a
dev = o.oidnNewDevice(0); o.oidnCommitDevice(dev)
def denoise(c, a, n):
    c, a, n = (np.ascontiguousarray(x, np.float32) for x in (c, a, n)); h, w = c.shape[:2]; out = np.zeros_like(c); f = o.oidnNewFilter(dev, b"RT")
    for k, v in ((b"color", c), (b"albedo", np.clip(a, 0, 1).copy()), (b"normal", n), (b"output", out)): globals()["_" + k.decode()] = v; o.oidnSetSharedFilterImage(f, k, v.ctypes.data, 3, w, h, 0, 0, 0)
    o.oidnSetFilterBool(f, b"hdr", True); o.oidnCommitFilter(f); o.oidnExecuteFilter(f); e = C.c_char_p(); assert o.oidnGetDeviceError(dev, C.byref(e)) == 0, e.value; return out
if __name__ == "__main__":
    os.makedirs(O, exist_ok=True); T = []
    for i, n in enumerate(NAMES):
        if not os.path.exists(f"{D}/{n}.npz"): print("missing", n); continue
        q = np.load(f"{D}/{n}.npz"); d = DEPTH.get(n, 6.5); c = denoise(q["c"], q["a"], q["n"]); z = np.clip((q["z"] - d) / d, 0, 1)
        e = np.exp(np.log(np.maximum(c.mean(2), 1e-3)).mean()); c = c * .24 / e; l = np.maximum(c.max(2, keepdims=True), 1e-4); c = c / l * np.where(l > .55, .55 + .45 * (1 - np.exp(-(l - .55) / .9)), l)      # lamps roll off softly
        s = lambda x, m: cv2.resize(x.astype(np.float32), (1024, 512), interpolation=m); rgb = np.clip(s(c, cv2.INTER_AREA if c.shape[1] >= 1024 else cv2.INTER_CUBIC), 0, 1); a = np.clip(s(z, cv2.INTER_LINEAR), 0, 1); a = 2 * a / (1 + a); K = lambda x, y: cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (x, y)); a = cv2.morphologyEx(a.astype(np.float32), cv2.MORPH_OPEN, K(17, 13)); a = cv2.morphologyEx(a, cv2.MORPH_CLOSE, K(19, 15)); a = cv2.medianBlur(a, 5);      # leaves become one body, thin things lie flat on what is behind them
        im = np.dstack([np.where(rgb <= .0031308, rgb * 12.92, 1.055 * rgb ** (1 / 2.4) - .055)[..., ::-1], a]); cv2.imwrite(f"{O}/room_{i:02d}.png", (im * 255 + .5).astype(np.uint8)); T.append((n, im, c.shape)); print(n, c.shape, "%.3f" % e, flush=True)
    if len(sys.argv) > 4:
        B = []
        for n, im, sh in T: v = cv2.resize(im[..., :3], (640, int(640 * sh[0] / sh[1])), interpolation=cv2.INTER_AREA); v = v[:392]; v = np.vstack([v, np.zeros((392 - len(v), 640, 3))]); v = (v * 255).astype(np.uint8).copy(); cv2.putText(v, n, (6, 18), 0, .55, (0, 0, 0), 3, 16); cv2.putText(v, n, (6, 18), 0, .55, (255, 255, 255), 1, 16); B.append(v)
        while len(B) % 3: B.append(np.zeros_like(B[0]))
        cv2.imwrite(sys.argv[4], np.vstack([np.hstack(B[k:k + 3]) for k in range(0, len(B), 3)]), [1, 90])
