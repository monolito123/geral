package com.monolito.correlula;

/** Rasterizador em software que segue as mesmas formulas dos shaders do GLBackend (so para previas no desktop). */
final class SoftGfx implements Gfx {
    final int W, H;
    final int[] color;
    final float[] depth;
    final byte[] stencil;
    boolean dTest, dWrite, cull;
    int blend;
    final float[] vp = new float[16];
    final float[] mvp = new float[16];
    float fog0, fogK, fr, fg, fb;
    int curTex;
    int[][] texPix = new int[8][];
    int[] texW = new int[8], texH = new int[8];
    int nTex;
    long tris;

    // estado de luz
    Env env;
    float specI, specP = 1f;
    float tr, tg, tb, ta;
    int mode; // 0 lit, 1 sombra, 2 textura
    boolean shadowStencil;
    float shA, lx, ly, lz;

    SoftGfx(int w, int h) {
        W = w;
        H = h;
        color = new int[w * h];
        depth = new float[w * h];
        stencil = new byte[w * h];
    }

    public Mesh createMesh(float[] v, int nFloats, short[] idx, int nIdx) {
        Mesh m = new Mesh();
        m.v = java.util.Arrays.copyOf(v, nFloats);
        m.idx = java.util.Arrays.copyOf(idx, nIdx);
        m.count = nIdx;
        return m;
    }

    public void deleteMesh(Mesh m) {}

    public int createTexture(int[] argb, int w, int h) {
        nTex++;
        texPix[nTex] = argb.clone();
        texW[nTex] = w;
        texH[nTex] = h;
        return nTex;
    }

    public void viewport(int w, int h) {}

    public void clear(float r, float g, float b) {
        int c = 0xFF000000 | (c255(r) << 16) | (c255(g) << 8) | c255(b);
        java.util.Arrays.fill(color, c);
        java.util.Arrays.fill(depth, 1f);
        java.util.Arrays.fill(stencil, (byte) 0);
    }

    public void state(boolean depthTest, boolean depthWrite, int bl, boolean cl) {
        dTest = depthTest;
        dWrite = depthWrite;
        blend = bl;
        cull = cl;
    }

    private void fog(float start, float end) {
        if (start >= end) { fog0 = 1e9f; fogK = 0; } else { fog0 = start; fogK = 1f / (end - start); }
    }

    public void litPass(float[] v, Env e, float fogScale) {
        System.arraycopy(v, 0, vp, 0, 16);
        env = e;
        fog(e.fogStart * fogScale, e.fogEnd * fogScale);
        fr = e.fogCol[0]; fg = e.fogCol[1]; fb = e.fogCol[2];
        mode = 0;
        specI = 0;
        specP = 1;
    }

    public void material(float spec, float power) {
        specI = spec;
        specP = power;
    }

    public void shadowPass(float[] v, Env e) {
        System.arraycopy(v, 0, vp, 0, 16);
        env = e;
        fog(e.fogStart, e.fogEnd);
        mode = 1;
        lx = e.sunDir[0]; ly = Math.max(0.32f, e.sunDir[1]); lz = e.sunDir[2];
        shA = e.shadowA;
        state(true, false, BLEND_ALPHA, false);
        shadowStencil = true;
    }

    public void endShadows() {
        shadowStencil = false;
    }

    public void texPass(float[] v, int tex, float fogStart, float fogEnd, float r, float g, float b) {
        System.arraycopy(v, 0, vp, 0, 16);
        fog(fogStart, fogEnd);
        fr = r; fg = g; fb = b;
        curTex = tex;
        mode = 2;
    }

    // vertice de trabalho: clip xyzw | r g b a | u v | fog | nx ny nz | vx vy vz | glow
    private static final int VS = 18;
    private final float[] tv = new float[VS * 3];
    private final float[] poly = new float[VS * 8];
    private final float[] poly2 = new float[VS * 8];
    private final float[] wpos = new float[3];

    public void drawMesh(Mesh m, float[] model, float r, float g, float b, float a) {
        tr = r; tg = g; tb = b; ta = a;
        float[] v = m.v;
        short[] ix = m.idx;
        int S = MeshBuilder.STRIDE;
        for (int t = 0; t < m.count; t += 3) {
            for (int k = 0; k < 3; k++) {
                int vi = (ix[t + k] & 0xFFFF) * S;
                world(model, v[vi], v[vi + 1], v[vi + 2]);
                int o = k * VS;
                xform(vp, wpos[0], wpos[1], wpos[2], o);
                tv[o + 4] = v[vi + 6];
                tv[o + 5] = v[vi + 7];
                tv[o + 6] = v[vi + 8];
                tv[o + 7] = 1f;
                tv[o + 10] = clamp((tv[o + 3] - fog0) * fogK);
                float nx = v[vi + 3], ny = v[vi + 4], nz = v[vi + 5];
                tv[o + 11] = model[0] * nx + model[4] * ny + model[8] * nz;
                tv[o + 12] = model[1] * nx + model[5] * ny + model[9] * nz;
                tv[o + 13] = model[2] * nx + model[6] * ny + model[10] * nz;
                float ex = env.eye[0] - wpos[0], ey = env.eye[1] - wpos[1], ez = env.eye[2] - wpos[2];
                float el = (float) Math.sqrt(ex * ex + ey * ey + ez * ez) + 1e-6f;
                tv[o + 14] = ex / el; tv[o + 15] = ey / el; tv[o + 16] = ez / el;
                tv[o + 17] = v[vi + 9];
            }
            tri();
        }
    }

    public void drawShadow(Mesh m, float[] model, float planeY) {
        float[] v = m.v;
        short[] ix = m.idx;
        int S = MeshBuilder.STRIDE;
        for (int t = 0; t < m.count; t += 3) {
            for (int k = 0; k < 3; k++) {
                int vi = (ix[t + k] & 0xFFFF) * S;
                world(model, v[vi], v[vi + 1], v[vi + 2]);
                float h = Math.max(wpos[1] - planeY, 0f);
                float x = wpos[0] - lx * (h / ly), z = wpos[2] - lz * (h / ly);
                int o = k * VS;
                xform(vp, x, planeY, z, o);
                tv[o + 10] = clamp((tv[o + 3] - fog0) * fogK);
            }
            tri();
        }
    }

    private void world(float[] m, float x, float y, float z) {
        wpos[0] = m[0] * x + m[4] * y + m[8] * z + m[12];
        wpos[1] = m[1] * x + m[5] * y + m[9] * z + m[13];
        wpos[2] = m[2] * x + m[6] * y + m[10] * z + m[14];
    }

    public void drawQuads(float[] d, int nq) {
        for (int q = 0; q < nq; q++) {
            int base = q * 36;
            for (int half = 0; half < 2; half++) {
                int[] ord = half == 0 ? new int[]{0, 1, 2} : new int[]{0, 2, 3};
                for (int k = 0; k < 3; k++) {
                    int o = base + ord[k] * 9;
                    int w = k * VS;
                    xform(vp, d[o], d[o + 1], d[o + 2], w);
                    tv[w + 4] = d[o + 5];
                    tv[w + 5] = d[o + 6];
                    tv[w + 6] = d[o + 7];
                    tv[w + 7] = d[o + 8];
                    tv[w + 8] = d[o + 3];
                    tv[w + 9] = d[o + 4];
                    tv[w + 10] = clamp((tv[w + 3] - fog0) * fogK);
                }
                tri();
            }
        }
    }

    private static float clamp(float f) {
        return f < 0 ? 0 : (f > 1 ? 1 : f);
    }

    private void xform(float[] m, float x, float y, float z, int o) {
        tv[o] = m[0] * x + m[4] * y + m[8] * z + m[12];
        tv[o + 1] = m[1] * x + m[5] * y + m[9] * z + m[13];
        tv[o + 2] = m[2] * x + m[6] * y + m[10] * z + m[14];
        tv[o + 3] = m[3] * x + m[7] * y + m[11] * z + m[15];
    }

    private void tri() {
        tris++;
        int n = 3;
        System.arraycopy(tv, 0, poly, 0, VS * 3);
        int out = 0;
        for (int i = 0; i < n; i++) {
            int a = i * VS, b = ((i + 1) % n) * VS;
            float da = poly[a + 2] + poly[a + 3], db = poly[b + 2] + poly[b + 3];
            if (da >= 0) { System.arraycopy(poly, a, poly2, out * VS, VS); out++; }
            if ((da >= 0) != (db >= 0)) {
                float t = da / (da - db);
                for (int k = 0; k < VS; k++) poly2[out * VS + k] = poly[a + k] + (poly[b + k] - poly[a + k]) * t;
                out++;
            }
        }
        if (out < 3) return;
        for (int i = 1; i + 1 < out; i++) raster(poly2, 0, i * VS, (i + 1) * VS);
    }

    private final float[] sx = new float[3], sy = new float[3], sz = new float[3], iw = new float[3];
    private final float[] at = new float[VS];

    private void raster(float[] p, int a, int b, int c) {
        int[] id = {a, b, c};
        for (int k = 0; k < 3; k++) {
            int o = id[k];
            float w = p[o + 3];
            if (w < 1e-5f) w = 1e-5f;
            iw[k] = 1f / w;
            sx[k] = (p[o] * iw[k] * 0.5f + 0.5f) * W;
            sy[k] = (1f - (p[o + 1] * iw[k] * 0.5f + 0.5f)) * H;
            sz[k] = p[o + 2] * iw[k] * 0.5f + 0.5f;
        }
        float area = (sx[1] - sx[0]) * (sy[2] - sy[0]) - (sx[2] - sx[0]) * (sy[1] - sy[0]);
        if (area == 0) return;
        if (cull && area > 0) return;
        int minX = Math.max(0, (int) Math.floor(Math.min(sx[0], Math.min(sx[1], sx[2]))));
        int maxX = Math.min(W - 1, (int) Math.ceil(Math.max(sx[0], Math.max(sx[1], sx[2]))));
        int minY = Math.max(0, (int) Math.floor(Math.min(sy[0], Math.min(sy[1], sy[2]))));
        int maxY = Math.min(H - 1, (int) Math.ceil(Math.max(sy[0], Math.max(sy[1], sy[2]))));
        float inv = 1f / area;
        int[] tex = mode == 2 ? texPix[curTex] : null;
        int tw = mode == 2 ? texW[curTex] : 0, th = mode == 2 ? texH[curTex] : 0;
        for (int y = minY; y <= maxY; y++) {
            float py = y + 0.5f;
            for (int x = minX; x <= maxX; x++) {
                float px = x + 0.5f;
                float w0 = ((sx[1] - px) * (sy[2] - py) - (sx[2] - px) * (sy[1] - py)) * inv;
                float w1 = ((sx[2] - px) * (sy[0] - py) - (sx[0] - px) * (sy[2] - py)) * inv;
                float w2 = 1f - w0 - w1;
                if (w0 < 0 || w1 < 0 || w2 < 0) continue;
                float z = w0 * sz[0] + w1 * sz[1] + w2 * sz[2];
                int pi = y * W + x;
                if (dTest && z > depth[pi]) continue;
                if (mode == 1 && shadowStencil && stencil[pi] != 0) continue;
                float q0 = w0 * iw[0], q1 = w1 * iw[1], q2 = w2 * iw[2];
                float qs = 1f / (q0 + q1 + q2);
                q0 *= qs; q1 *= qs; q2 *= qs;
                for (int k = 4; k < VS; k++) at[k] = q0 * p[a + k] + q1 * p[b + k] + q2 * p[c + k];
                float r, g, bl, al;
                float fogF = at[10];
                if (mode == 1) {
                    r = 0.05f; g = 0.06f; bl = 0.14f;
                    al = shA * (1f - fogF);
                    stencil[pi] = 1;
                } else if (mode == 0) {
                    float[] e = env.sunDir;
                    float nx = at[11], ny = at[12], nz = at[13];
                    float nl = (float) Math.sqrt(nx * nx + ny * ny + nz * nz) + 1e-6f;
                    nx /= nl; ny /= nl; nz /= nl;
                    float vx = at[14], vy = at[15], vz = at[16];
                    float vl = (float) Math.sqrt(vx * vx + vy * vy + vz * vz) + 1e-6f;
                    vx /= vl; vy /= vl; vz /= vl;
                    float ar = at[4] * tr, ag = at[5] * tg, ab = at[6] * tb;
                    float dif = Math.max(nx * e[0] + ny * e[1] + nz * e[2], 0f);
                    float hm = ny * 0.5f + 0.5f;
                    float amR = env.gndAmb[0] + (env.skyAmb[0] - env.gndAmb[0]) * hm;
                    float amG = env.gndAmb[1] + (env.skyAmb[1] - env.gndAmb[1]) * hm;
                    float amB = env.gndAmb[2] + (env.skyAmb[2] - env.gndAmb[2]) * hm;
                    r = ar * (amR + env.sunCol[0] * dif);
                    g = ag * (amG + env.sunCol[1] * dif);
                    bl = ab * (amB + env.sunCol[2] * dif);
                    float rim = 1f - Math.max(nx * vx + ny * vy + nz * vz, 0f);
                    rim = rim * rim * rim * 0.22f;
                    r += env.skyAmb[0] * rim; g += env.skyAmb[1] * rim; bl += env.skyAmb[2] * rim;
                    if (specI > 0) {
                        float hx = e[0] + vx, hy = e[1] + vy, hz = e[2] + vz;
                        float hl = (float) Math.sqrt(hx * hx + hy * hy + hz * hz) + 1e-6f;
                        float s = specI * (float) Math.pow(Math.max((nx * hx + ny * hy + nz * hz) / hl, 0f), specP);
                        r += env.sunCol[0] * s; g += env.sunCol[1] * s; bl += env.sunCol[2] * s;
                    }
                    float gl = at[17];
                    if (gl > 1.5f) { r = ar; g = ag; bl = ab; }
                    else if (gl > 0f) {
                        float k = gl * env.night, m = 0.75f + 0.5f * gl;
                        r += (env.glowCol[0] * m - r) * k;
                        g += (env.glowCol[1] * m - g) * k;
                        bl += (env.glowCol[2] * m - bl) * k;
                    }
                    al = ta;
                } else {
                    r = at[4]; g = at[5]; bl = at[6]; al = at[7];
                    float u = at[8], v = at[9];
                    int t = sample(tex, tw, th, u, v);
                    al *= (t >>> 24) / 255f;
                    r *= ((t >> 16) & 255) / 255f;
                    g *= ((t >> 8) & 255) / 255f;
                    bl *= (t & 255) / 255f;
                }
                if (mode != 1) {
                    r = r + (fr - r) * fogF;
                    g = g + (fg - g) * fogF;
                    bl = bl + (fb - bl) * fogF;
                }
                if (blend != BLEND_NONE) {
                    if (al <= 0.003f) continue;
                    int d = color[pi];
                    float dr = ((d >> 16) & 255) / 255f, dg = ((d >> 8) & 255) / 255f, db = (d & 255) / 255f;
                    if (blend == BLEND_ADD) {
                        r = dr + r * al; g = dg + g * al; bl = db + bl * al;
                    } else {
                        r = r * al + dr * (1 - al);
                        g = g * al + dg * (1 - al);
                        bl = bl * al + db * (1 - al);
                    }
                }
                color[pi] = 0xFF000000 | (c255(r) << 16) | (c255(g) << 8) | c255(bl);
                if (dWrite) depth[pi] = z;
            }
        }
    }

    private static int c255(float f) {
        int v = (int) (f * 255f + 0.5f);
        return v < 0 ? 0 : (v > 255 ? 255 : v);
    }

    private static int sample(int[] t, int w, int h, float u, float v) {
        float fx = u * w - 0.5f, fy = v * h - 0.5f;
        int x0 = (int) Math.floor(fx), y0 = (int) Math.floor(fy);
        float ax = fx - x0, ay = fy - y0;
        int c00 = px(t, w, h, x0, y0), c10 = px(t, w, h, x0 + 1, y0), c01 = px(t, w, h, x0, y0 + 1), c11 = px(t, w, h, x0 + 1, y0 + 1);
        int res = 0;
        for (int sh = 0; sh < 32; sh += 8) {
            float a = ((c00 >>> sh) & 255) * (1 - ax) + ((c10 >>> sh) & 255) * ax;
            float b = ((c01 >>> sh) & 255) * (1 - ax) + ((c11 >>> sh) & 255) * ax;
            int val = (int) (a * (1 - ay) + b * ay + 0.5f);
            res |= (val & 255) << sh;
        }
        return res;
    }

    private static int px(int[] t, int w, int h, int x, int y) {
        x = x < 0 ? 0 : (x >= w ? w - 1 : x);
        y = y < 0 ? 0 : (y >= h ? h - 1 : y);
        return t[y * w + x];
    }

    void save(String path) throws java.io.IOException {
        java.awt.image.BufferedImage img = new java.awt.image.BufferedImage(W, H, java.awt.image.BufferedImage.TYPE_INT_RGB);
        img.setRGB(0, 0, W, H, color, 0, W);
        javax.imageio.ImageIO.write(img, "png", new java.io.File(path));
    }
}
