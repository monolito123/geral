"""scans.py <folder with Poly Haven textures> <out>: the photo-scanned materials of the city as PNG layers: colour 1024 px, normals 512 px.
Colours are graded to a given mean, and large blotches are weakened so that a repeated picture does not show."""
import sys, os, numpy as np, cv2
# layer: scan, mean colour (linear), saturation, how much of the large blotches goes, strength of the relief, how much AO
T = {16: ("asphalt_04", (.112, .112, .114), .55, .75, 1.6, 1.), 23: ("large_floor_tiles_02", (.215, .215, .205), .8, .15, 1.2, 1.), 24: ("concrete_pavement", (.27, .255, .225), .6, .5, 1.3, 1.), 25: ("sandstone_blocks_08", (.42, .355, .26), .8, .3, 1.3, 1.), 26: ("yellow_brick", (.36, .27, .18), .9, .5, 1., .8),
     27: ("brick_wall_10", (.095, .062, .050), 1., .5, 1., .8), 28: ("clay_roof_tiles_02", (.30, .125, .065), .72, .3, 1.2, 1.), 29: ("concrete_panels", (.34, .305, .25), .65, .3, 1., 1.), 30: ("white_stucco_02", (.50, .495, .48), 1., .6, 1.2, .8), 31: ("pavement_05", (.36, .345, .31), .6, .6, 1.2, 1.)}
def lin(a): return (a.astype(np.float32) / 255) ** 2.2
def main(src, out):
    os.makedirs(out, exist_ok=True)
    for i, (n, mean, sat, flat, rel, ao) in T.items():
        d = f"{src}/{n}/"; c = lin(cv2.imread(d + "diffuse_1k.jpg")[..., ::-1]); c = cv2.resize(c, (1024, 1024), interpolation=cv2.INTER_AREA)
        g = c @ np.array([.25, .6, .15], np.float32); p = 256; w = np.pad(g, p, mode="wrap"); low = cv2.GaussianBlur(w, (0, 0), 70)[p:-p, p:-p]; c *= ((low.mean() / low) ** flat)[..., None]
        if os.path.exists(d + "ao_1k.jpg"): a = cv2.resize(cv2.imread(d + "ao_1k.jpg", 0), (1024, 1024)).astype(np.float32) / 255; c *= (1 - ao + ao * a)[..., None]
        g = (c @ np.array([.25, .6, .15], np.float32))[..., None]; c = np.maximum(g + (c - g) * sat, 0.); c *= np.array(mean, np.float32) / c.reshape(-1, 3).mean(0); cv2.imwrite(f"{out}/a_{i:02d}.png", (np.clip(c, 0, 1) ** (1 / 2.2) * 255 + .5).astype(np.uint8)[..., ::-1])
        m = cv2.imread(d + "nor_gl_1k.jpg")[..., ::-1].astype(np.float32) / 127.5 - 1; m = cv2.resize(m, (512, 512), interpolation=cv2.INTER_AREA); m[..., :2] *= rel; m[..., 2] = np.maximum(m[..., 2], .2); m /= np.linalg.norm(m, axis=2, keepdims=True); cv2.imwrite(f"{out}/n_{i:02d}.png", ((m * .5 + .5) * 255 + .5).astype(np.uint8)[..., ::-1]); print(i, n, "slope", np.abs(m[..., :2]).mean().round(3))
main(*sys.argv[1:3])
