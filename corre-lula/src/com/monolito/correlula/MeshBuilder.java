package com.monolito.correlula;

/**
 * Monta geometria low-poly. Formato do vertice (10 floats):
 * posicao xyz, normal xyz, cor rgb, "luz noturna" (0 = normal, 1 = acende a noite, 2 = sempre brilha).
 */
final class MeshBuilder {
    static final int STRIDE = 10;
    static final int TOP = 1, BOT = 2, FRONT = 4, BACK = 8, RIGHT = 16, LEFT = 32;
    static final int ALL = 63;
    /** Faces visiveis pela camera do jogo (que olha para -z, de cima). */
    static final int VIS = TOP | FRONT | RIGHT | LEFT;

    private static final int[][] FACES = {
            {6, 7, 3, 2}, // top
            {0, 1, 5, 4}, // bottom
            {4, 5, 7, 6}, // front (+z)
            {1, 0, 2, 3}, // back (-z)
            {5, 1, 3, 7}, // right (+x)
            {0, 4, 6, 2}, // left (-x)
    };

    float[] v = new float[STRIDE * 4096];
    short[] ix = new short[6 * 4096];
    int nv, ni;
    /** Valor de emissao aplicado aos proximos vertices. */
    float glow;

    private final float[] xf = new float[16];
    private boolean hasXf;
    private final float[] cx = new float[8], cy = new float[8], cz = new float[8];

    void reset() {
        nv = 0;
        ni = 0;
        hasXf = false;
        glow = 0f;
    }

    void setTransform(float[] m) {
        System.arraycopy(m, 0, xf, 0, 16);
        hasXf = true;
    }

    void clearTransform() {
        hasXf = false;
    }

    private void ensure(int addV, int addI) {
        if ((nv + addV) * STRIDE > v.length) {
            float[] n = new float[Math.max(v.length * 2, (nv + addV) * STRIDE)];
            System.arraycopy(v, 0, n, 0, nv * STRIDE);
            v = n;
        }
        if (ni + addI > ix.length) {
            short[] n = new short[Math.max(ix.length * 2, ni + addI)];
            System.arraycopy(ix, 0, n, 0, ni);
            ix = n;
        }
    }

    /** Vertice com a transformacao atual aplicada (posicao e normal). */
    private int vertX(float x, float y, float z, float nx, float ny, float nz, float r, float g, float b) {
        if (!hasXf) return vert(x, y, z, nx, ny, nz, r, g, b);
        float[] m = xf;
        float X = m[0] * x + m[4] * y + m[8] * z + m[12];
        float Y = m[1] * x + m[5] * y + m[9] * z + m[13];
        float Z = m[2] * x + m[6] * y + m[10] * z + m[14];
        float NX = m[0] * nx + m[4] * ny + m[8] * nz;
        float NY = m[1] * nx + m[5] * ny + m[9] * nz;
        float NZ = m[2] * nx + m[6] * ny + m[10] * nz;
        float l = (float) Math.sqrt(NX * NX + NY * NY + NZ * NZ);
        if (l > 1e-8f) { NX /= l; NY /= l; NZ /= l; }
        return vert(X, Y, Z, NX, NY, NZ, r, g, b);
    }

    private int vert(float x, float y, float z, float nx, float ny, float nz, float r, float g, float b) {
        int o = nv * STRIDE;
        float[] d = v;
        d[o] = x; d[o + 1] = y; d[o + 2] = z;
        d[o + 3] = nx; d[o + 4] = ny; d[o + 5] = nz;
        d[o + 6] = r; d[o + 7] = g; d[o + 8] = b;
        d[o + 9] = glow;
        return nv++;
    }

    void box(float x0, float y0, float z0, float x1, float y1, float z1, int rgb, int faces) {
        boxAO(x0, y0, z0, x1, y1, z1, rgb, faces, 1f);
    }

    /** Caixa; ao < 1 escurece os vertices de baixo (oclusao ambiente falsa). */
    void boxAO(float x0, float y0, float z0, float x1, float y1, float z1, int rgb, int faces, float ao) {
        for (int i = 0; i < 8; i++) {
            float x = (i & 1) != 0 ? x1 : x0;
            float y = (i & 2) != 0 ? y1 : y0;
            float z = (i & 4) != 0 ? z1 : z0;
            if (hasXf) {
                float[] m = xf;
                cx[i] = m[0] * x + m[4] * y + m[8] * z + m[12];
                cy[i] = m[1] * x + m[5] * y + m[9] * z + m[13];
                cz[i] = m[2] * x + m[6] * y + m[10] * z + m[14];
            } else {
                cx[i] = x; cy[i] = y; cz[i] = z;
            }
        }
        float r = ((rgb >> 16) & 255) / 255f, g = ((rgb >> 8) & 255) / 255f, b = (rgb & 255) / 255f;
        int cnt = Integer.bitCount(faces & ALL);
        ensure(cnt * 4, cnt * 6);
        for (int f = 0; f < 6; f++) {
            if ((faces & (1 << f)) == 0) continue;
            int[] q = FACES[f];
            int a = q[0], bb = q[1], c = q[2];
            float ux = cx[bb] - cx[a], uy = cy[bb] - cy[a], uz = cz[bb] - cz[a];
            float wx = cx[c] - cx[a], wy = cy[c] - cy[a], wz = cz[c] - cz[a];
            float nx = uy * wz - uz * wy, ny = uz * wx - ux * wz, nz = ux * wy - uy * wx;
            float l = (float) Math.sqrt(nx * nx + ny * ny + nz * nz);
            if (l > 1e-8f) { nx /= l; ny /= l; nz /= l; }
            int base = nv;
            for (int k = 0; k < 4; k++) {
                int ci = q[k];
                float sh = (ao != 1f && (ci & 2) == 0 && f != 0) ? ao : 1f;
                vert(cx[ci], cy[ci], cz[ci], nx, ny, nz, r * sh, g * sh, b * sh);
            }
            ix[ni++] = (short) base; ix[ni++] = (short) (base + 1); ix[ni++] = (short) (base + 2);
            ix[ni++] = (short) base; ix[ni++] = (short) (base + 2); ix[ni++] = (short) (base + 3);
        }
    }

    /** Quad livre (vertices em ordem anti-horaria vista de fora). */
    void quad(float ax, float ay, float az, float bx, float by, float bz,
              float qx, float qy, float qz, float dx, float dy, float dz, int rgb) {
        float ux = bx - ax, uy = by - ay, uz = bz - az;
        float wx = qx - ax, wy = qy - ay, wz = qz - az;
        float nx = uy * wz - uz * wy, ny = uz * wx - ux * wz, nz = ux * wy - uy * wx;
        float l = (float) Math.sqrt(nx * nx + ny * ny + nz * nz);
        if (l > 1e-8f) { nx /= l; ny /= l; nz /= l; }
        float r = ((rgb >> 16) & 255) / 255f, g = ((rgb >> 8) & 255) / 255f, b = (rgb & 255) / 255f;
        ensure(4, 6);
        int base = nv;
        vert(ax, ay, az, nx, ny, nz, r, g, b);
        vert(bx, by, bz, nx, ny, nz, r, g, b);
        vert(qx, qy, qz, nx, ny, nz, r, g, b);
        vert(dx, dy, dz, nx, ny, nz, r, g, b);
        ix[ni++] = (short) base; ix[ni++] = (short) (base + 1); ix[ni++] = (short) (base + 2);
        ix[ni++] = (short) base; ix[ni++] = (short) (base + 2); ix[ni++] = (short) (base + 3);
    }

    void tri(float ax, float ay, float az, float bx, float by, float bz,
             float qx, float qy, float qz, int rgb) {
        float ux = bx - ax, uy = by - ay, uz = bz - az;
        float wx = qx - ax, wy = qy - ay, wz = qz - az;
        float nx = uy * wz - uz * wy, ny = uz * wx - ux * wz, nz = ux * wy - uy * wx;
        float l = (float) Math.sqrt(nx * nx + ny * ny + nz * nz);
        if (l > 1e-8f) { nx /= l; ny /= l; nz /= l; }
        float r = ((rgb >> 16) & 255) / 255f, g = ((rgb >> 8) & 255) / 255f, b = (rgb & 255) / 255f;
        ensure(3, 3);
        int base = nv;
        vert(ax, ay, az, nx, ny, nz, r, g, b);
        vert(bx, by, bz, nx, ny, nz, r, g, b);
        vert(qx, qy, qz, nx, ny, nz, r, g, b);
        ix[ni++] = (short) base; ix[ni++] = (short) (base + 1); ix[ni++] = (short) (base + 2);
    }

    /**
     * Cilindro/cone com normais suaves (n lados), eixo vertical, de y0 a y1.
     * r0 = raio embaixo, r1 = raio em cima. caps: tampa de cima.
     */
    void cylinder(float x, float z, float y0, float y1, float r0, float r1, int n, int rgb, boolean cap) {
        float r = ((rgb >> 16) & 255) / 255f, g = ((rgb >> 8) & 255) / 255f, b = (rgb & 255) / 255f;
        ensure(n * 2 + n + 1, n * 6 + n * 3);
        float slope = (r0 - r1) / Math.max(1e-4f, y1 - y0);
        int base = nv;
        for (int i = 0; i < n; i++) {
            double a = Math.PI * 2 * i / n;
            float c = (float) Math.cos(a), s = (float) Math.sin(a);
            float nl = (float) Math.sqrt(1 + slope * slope);
            float nx = c / nl, ny = slope / nl, nz = s / nl;
            vertX(x + c * r0, y0, z + s * r0, nx, ny, nz, r, g, b);
            vertX(x + c * r1, y1, z + s * r1, nx, ny, nz, r, g, b);
        }
        for (int i = 0; i < n; i++) {
            int a0 = base + i * 2, a1 = base + ((i + 1) % n) * 2;
            // (a0, a1, a1+1) e (a0, a1+1, a0+1) com normal para fora
            ix[ni++] = (short) a0; ix[ni++] = (short) (a0 + 1); ix[ni++] = (short) (a1 + 1);
            ix[ni++] = (short) a0; ix[ni++] = (short) (a1 + 1); ix[ni++] = (short) a1;
        }
        if (cap) {
            int c0 = vertX(x, y1, z, 0, 1, 0, r, g, b);
            int start = nv;
            for (int i = 0; i < n; i++) {
                double a = Math.PI * 2 * i / n;
                vertX(x + (float) Math.cos(a) * r1, y1, z + (float) Math.sin(a) * r1, 0, 1, 0, r, g, b);
            }
            for (int i = 0; i < n; i++) {
                ix[ni++] = (short) c0; ix[ni++] = (short) (start + (i + 1) % n); ix[ni++] = (short) (start + i);
            }
        }
    }

    /** Esfera achatada com normais suaves (para copas, nuvens, cabecas). */
    void sphere(float x, float y, float z, float rx, float ry, float rz, int seg, int rings, int rgb) {
        float r = ((rgb >> 16) & 255) / 255f, g = ((rgb >> 8) & 255) / 255f, b = (rgb & 255) / 255f;
        ensure((seg + 1) * (rings + 1), seg * rings * 6);
        int base = nv;
        for (int j = 0; j <= rings; j++) {
            double p = Math.PI * j / rings - Math.PI / 2;
            float cp = (float) Math.cos(p), sp = (float) Math.sin(p);
            for (int i = 0; i <= seg; i++) {
                double a = Math.PI * 2 * i / seg;
                float ca = (float) Math.cos(a), sa = (float) Math.sin(a);
                float nx = cp * ca, ny = sp, nz = cp * sa;
                float nl = (float) Math.sqrt(nx * nx / (rx * rx) + ny * ny / (ry * ry) + nz * nz / (rz * rz));
                vertX(x + nx * rx, y + ny * ry, z + nz * rz, nx / rx / nl, ny / ry / nl, nz / rz / nl, r, g, b);
            }
        }
        for (int j = 0; j < rings; j++) {
            for (int i = 0; i < seg; i++) {
                int a = base + j * (seg + 1) + i, c = a + seg + 1;
                ix[ni++] = (short) a; ix[ni++] = (short) (c + 1); ix[ni++] = (short) (a + 1);
                ix[ni++] = (short) a; ix[ni++] = (short) c; ix[ni++] = (short) (c + 1);
            }
        }
    }

    Gfx.Mesh build(Gfx g) {
        if (nv > 65535) throw new IllegalStateException("malha grande demais: " + nv);
        return g.createMesh(v, nv * STRIDE, ix, ni);
    }
}
