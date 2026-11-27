package com.monolito.correlula;

import java.util.Random;

/** Cenario da Esplanada gerado em pedacos de 30 m (deterministico pelo indice). */
final class Scenery {
    static final float CH = 30f;
    static final int SLOTS = 9;
    static final float BEHIND = 35f, AHEAD = 175f;

    static final class Chunk {
        int idx = Integer.MIN_VALUE;
        Gfx.Mesh ground, props, caster;
        int nt;
        final float[] tx = new float[5], ty = new float[5], ts = new float[5], tw = new float[5], th = new float[5];
        final int[] tcol = new int[5];
        final String[] tstr = new String[5];
        // luzes noturnas (x, y, s) e fumaca de churrasco
        int nl;
        final float[] lx = new float[10], ly = new float[10], ls = new float[10];
        int ns;
        final float[] sx = new float[2], sy = new float[2], ss = new float[2];
        // torcedores
        int np;
        final float[] px = new float[8], ps = new float[8], pyaw = new float[8];
        final int[] pv = new int[8];
    }

    final Chunk[] slots = new Chunk[SLOTS];
    final MeshBuilder cb = new MeshBuilder();
    long seed = 1;

    Scenery() {
        for (int i = 0; i < SLOTS; i++) slots[i] = new Chunk();
    }

    static int first(double absP) {
        return (int) Math.floor((absP - BEHIND) / CH);
    }

    static int last(double absP) {
        return (int) Math.floor((absP + AHEAD) / CH);
    }

    Chunk get(int idx) {
        return slots[((idx % SLOTS) + SLOTS) % SLOTS];
    }

    void update(Gfx g, MeshBuilder mb, double absP) {
        int a = first(absP), b = last(absP);
        for (int i = a; i <= b; i++) {
            Chunk c = get(i);
            if (c.idx != i) build(c, i, g, mb);
        }
    }

    /** Recria tudo (troca de partida ou perda do contexto GL). */
    void invalidate(Gfx g, boolean contextLost) {
        for (Chunk c : slots) {
            if (!contextLost && g != null) {
                g.deleteMesh(c.ground);
                g.deleteMesh(c.props);
                g.deleteMesh(c.caster);
            }
            c.ground = null;
            c.props = null;
            c.caster = null;
            c.idx = Integer.MIN_VALUE;
        }
    }

    private static final int[] IPE = {0xE85A9A, 0xF5C518, 0x9B59B6, 0xF2F2F2, 0x4E9A3F, 0xE85A9A, 0xF5C518, 0x3F8F3A};
    private static final int[] PASTEL = {0xD9C6A5, 0xB8C9D9, 0xE3D3B8, 0xCFD8C2, 0xE8C9C0};
    private static final int[] TEXT_COL = {0xFFC1121F, 0xFF0B6B2E, 0xFF1D4ED8, 0xFF111111, 0xFFB45309};
    private static final int[] FRAME_COL = {0xC1121F, 0x0B6B2E, 0x1D4ED8, 0xF2B705, 0x111827};

    private MeshBuilder mbv;
    private Chunk cur;

    private void build(Chunk c, int idx, Gfx g, MeshBuilder mb) {
        if (c.ground != null) g.deleteMesh(c.ground);
        if (c.props != null) g.deleteMesh(c.props);
        if (c.caster != null) g.deleteMesh(c.caster);
        c.idx = idx;
        c.nt = 0;
        c.nl = 0;
        c.ns = 0;
        c.np = 0;
        cur = c;
        mbv = mb;
        Random r = new Random(idx * 1000003L ^ seed * 31L);
        final int TOP = MeshBuilder.TOP, VIS = MeshBuilder.VIS;

        // ---- chao (desenhado sem teste de profundidade, em ordem)
        mb.reset();
        int grass = (idx & 1) == 0 ? 0x6FAE3E : 0x68A63A;
        mb.box(-90f, -0.1f, -CH, -6.6f, 0f, 0f, grass, TOP);
        mb.box(6.6f, -0.1f, -CH, 90f, 0f, 0f, grass, TOP);
        // manchas de grama mais escura/clara
        for (int i = 0; i < 6; i++) {
            float x = 8f + r.nextFloat() * 40f, s = r.nextFloat() * (CH - 6f), w = 3f + r.nextFloat() * 6f;
            int side = r.nextBoolean() ? 1 : -1;
            gbox(mb, side, x, x + w, 0f, 0f, s, s + 4f + r.nextFloat() * 4f, r.nextBoolean() ? 0x77B847 : 0x5F9B34, TOP);
        }
        mb.box(-4.0f, -0.1f, -CH, 4.0f, 0f, 0f, 0x3B3F46, TOP);
        // remendos no asfalto
        for (int i = 0; i < 3; i++) {
            float x = -3.6f + r.nextFloat() * 6.2f, s = r.nextFloat() * (CH - 3f);
            mb.box(x, 0f, -(s + 1.2f + r.nextFloat() * 2f), x + 0.8f + r.nextFloat() * 1.2f, 0f, -s, 0x33373D, TOP);
        }
        for (float s = 1f; s < CH; s += 6f) {
            for (int k = -1; k <= 1; k += 2) {
                float x = k * World.LANE_W * 0.5f;
                mb.box(x - 0.07f, 0f, -(s + 3f), x + 0.07f, 0f, -s, 0xE5E7EB, TOP);
            }
        }
        mb.box(-3.82f, 0f, -CH, -3.7f, 0f, 0f, 0xF2C94C, TOP);
        mb.box(3.7f, 0f, -CH, 3.82f, 0f, 0f, 0xF2C94C, TOP);
        if (r.nextInt(5) == 0) {
            for (float x = -3.5f; x < 3.4f; x += 0.9f) mb.box(x, 0f, -17.5f, x + 0.5f, 0f, -14f, 0xF1F1F1, TOP);
        }
        c.ground = mb.build(g);

        // ---- objetos (mb) e silhuetas para sombra (cb)
        mb.reset();
        cb.reset();
        for (int side = -1; side <= 1; side += 2) {
            box(mb, side, 4.0f, 4.24f, 0f, 0.24f, 0f, CH, 0xDADADA, VIS);
            box(mb, side, 4.24f, 6.6f, 0f, 0.17f, 0f, CH, 0xBDB7AC, VIS);
            for (float s = 1.5f; s < CH; s += 3f) box(mb, side, 4.24f, 6.6f, 0.17f, 0.175f, s, s + 0.06f, 0xA8A196, MeshBuilder.TOP);
            for (int k = 0; k < 2; k++) lamp(side, 7f + k * 15f);
        }
        int bbSide = (idx & 1) == 0 ? -1 : 1;
        boolean landmark = ((idx % 7) + 7) % 7 == 3 && idx > 2;
        int lmType = ((idx / 7) % 4 + 4) % 4;
        boolean hasBoard = r.nextFloat() < 0.85f && !(landmark && lmType == 2);
        float bbS = 13f;
        // arvores (ipes e buritis)
        for (int side = -1; side <= 1; side += 2) {
            int n = 2 + r.nextInt(3);
            for (int i = 0; i < n; i++) {
                float x = 8.3f + r.nextFloat() * 8.5f;
                float s = 2f + r.nextFloat() * (CH - 4f);
                if (side == bbSide && hasBoard && Math.abs(s - bbS) < 5f && x < 15.5f) continue;
                if (r.nextFloat() < 0.25f) buriti(side, x, s, 0.9f + r.nextFloat() * 0.4f);
                else ipe(side, x, s, IPE[r.nextInt(IPE.length)], 0.8f + r.nextFloat() * 0.5f);
            }
        }
        // predios ou monumento
        for (int side = -1; side <= 1; side += 2) {
            if (landmark && (lmType == 2 || side == bbSide * -1)) continue;
            float t = r.nextFloat();
            if (t < 0.5f) ministry(side, 16f + r.nextFloat() * 7f, r);
            else if (t < 0.85f) pilotis(side, r, 3 + r.nextInt(4));
            else {
                ipe(side, 22f, 10f, IPE[r.nextInt(IPE.length)], 1.6f);
                ipe(side, 27f, 21f, IPE[r.nextInt(IPE.length)], 1.4f);
            }
        }
        if (landmark) {
            int side = -bbSide;
            switch (lmType) {
                case 0: catedral(side * 27f, 15f); break;
                case 1: torreTV(side * 30f, 15f); break;
                case 2: ponteJK(15f, r); break;
                default: planalto(side, 15f); break;
            }
        }
        // outdoor com meme (iluminado a noite)
        if (hasBoard) {
            float cx = 10.9f;
            int fc = FRAME_COL[r.nextInt(FRAME_COL.length)];
            both(bbSide, cx - 2.5f, cx - 2.2f, 0f, 4.0f, bbS - 0.12f, bbS + 0.12f, 0x6B7280);
            both(bbSide, cx + 2.2f, cx + 2.5f, 0f, 4.0f, bbS - 0.12f, bbS + 0.12f, 0x6B7280);
            both(bbSide, cx - 3.35f, cx + 3.35f, 3.75f, 7.45f, bbS - 0.16f, bbS + 0.16f, fc);
            mb.glow = 0.6f;
            box(mb, bbSide, cx - 3.12f, cx + 3.12f, 3.97f, 7.23f, bbS - 0.19f, bbS + 0.1f, 0xFAFAF7, VIS);
            mb.glow = 1f;
            for (int k = -1; k <= 1; k += 2) {
                box(mb, bbSide, cx + k * 1.6f - 0.25f, cx + k * 1.6f + 0.25f, 7.5f, 7.65f, bbS - 0.9f, bbS - 0.3f, 0xFFF4C0, VIS);
            }
            mb.glow = 0f;
            int t = c.nt++;
            c.tx[t] = bbSide * cx;
            c.ty[t] = 5.6f;
            c.ts[t] = bbS - 0.2f;
            c.tw[t] = 5.9f;
            c.th[t] = 2.9f;
            c.tcol[t] = TEXT_COL[r.nextInt(TEXT_COL.length)];
            c.tstr[t] = Memes.BILLBOARDS[r.nextInt(Memes.BILLBOARDS.length)];
        }
        // barraca de churrasco (com fumaca)
        if (r.nextFloat() < 0.16f) {
            int side = -bbSide;
            float cx = 8.4f, s = 22f;
            both(side, cx - 1.4f, cx + 1.4f, 0f, 1.0f, s - 0.7f, s + 0.7f, 0x8B5A2B);
            box(mb, side, cx - 1.1f, cx + 0.2f, 1.0f, 1.18f, s - 0.45f, s + 0.45f, 0x1F1F1F, VIS);
            mb.glow = 2f;
            box(mb, side, cx - 1.0f, cx + 0.1f, 1.18f, 1.22f, s - 0.35f, s + 0.35f, 0xFF5A1F, VIS);
            mb.glow = 0f;
            for (int k = 0; k < 3; k++) {
                float x0 = cx - 0.95f + k * 0.35f;
                box(mb, side, x0, x0 + 0.22f, 1.22f, 1.3f, s - 0.2f, s + 0.2f, 0xB5452B, VIS);
            }
            both(side, cx - 1.45f, cx - 1.35f, 1.0f, 2.25f, s - 0.05f, s + 0.05f, 0x4B5563);
            both(side, cx + 1.35f, cx + 1.45f, 1.0f, 2.25f, s - 0.05f, s + 0.05f, 0x4B5563);
            for (int k = 0; k < 5; k++) {
                float x0 = cx - 1.6f + k * 0.64f;
                both(side, x0, x0 + 0.64f, 2.2f, 2.38f, s - 0.85f, s + 0.85f, (k & 1) == 0 ? 0xD62828 : 0xF8FAFC);
            }
            mb.glow = 0.7f;
            box(mb, side, cx - 1.5f, cx + 1.5f, 2.42f, 3.25f, s - 0.06f, s + 0.06f, 0xF2B705, VIS);
            mb.glow = 0f;
            int t = c.nt++;
            c.tx[t] = side * cx;
            c.ty[t] = 2.83f;
            c.ts[t] = s - 0.08f;
            c.tw[t] = 2.8f;
            c.th[t] = 0.7f;
            c.tcol[t] = 0xFF7A1D17;
            c.tstr[t] = r.nextBoolean() ? "PICANHA\nDO POVO" : "CHURRASCO\nDA COMPANHEIRADA";
            if (c.ns < 2) { c.sx[c.ns] = side * (cx - 0.45f); c.sy[c.ns] = 1.35f; c.ss[c.ns] = s; c.ns++; }
            addLight(side * (cx - 0.45f), 1.4f, s);
        } else if (r.nextFloat() < 0.3f) {
            busStop(-bbSide, 21f);
        }
        // bandeira do Brasil
        if (r.nextFloat() < 0.14f) {
            int side = -bbSide;
            float cx = 7.4f, s = 4f;
            mb.cylinder(side * cx, -s, 0f, 8.6f, 0.08f, 0.06f, 8, 0xD1D5DB, true);
            cb.box(side * cx - 0.07f, 0f, -s - 0.07f, side * cx + 0.07f, 8.6f, -s + 0.07f, 0, MeshBuilder.ALL);
            float fx0 = cx + 0.07f, fx1 = cx + 3.0f, fy0 = 6.4f, fy1 = 8.4f;
            float x0 = side > 0 ? fx0 : -fx1, x1 = side > 0 ? fx1 : -fx0;
            float z = -s;
            mb.quad(x0, fy0, z, x1, fy0, z, x1, fy1, z, x0, fy1, z, 0x009C3B);
            mb.quad(x1, fy0, z - 0.01f, x0, fy0, z - 0.01f, x0, fy1, z - 0.01f, x1, fy1, z - 0.01f, 0x009C3B);
            cb.box(x0, fy0, z - 0.02f, x1, fy1, z, 0, MeshBuilder.ALL);
            float mx = (x0 + x1) * 0.5f, my = (fy0 + fy1) * 0.5f, hw = (x1 - x0) * 0.42f, hh = (fy1 - fy0) * 0.4f;
            mb.quad(mx, my - hh, z + 0.05f, mx + hw, my, z + 0.05f, mx, my + hh, z + 0.05f, mx - hw, my, z + 0.05f, 0xFFDF00);
            int N = 12;
            float rr = hh * 0.62f;
            for (int i = 0; i < N; i++) {
                double a0 = Math.PI * 2 * i / N, a1 = Math.PI * 2 * (i + 1) / N;
                mb.tri(mx, my, z + 0.1f, mx + (float) Math.cos(a0) * rr, my + (float) Math.sin(a0) * rr, z + 0.1f,
                        mx + (float) Math.cos(a1) * rr, my + (float) Math.sin(a1) * rr, z + 0.1f, 0x002776);
            }
        }
        // torcedores
        if (r.nextFloat() < 0.45f) {
            int side = r.nextBoolean() ? 1 : -1;
            float s0 = 3f + r.nextFloat() * 20f;
            int n = 3 + r.nextInt(4);
            for (int i = 0; i < n && c.np < 8; i++) {
                int k = c.np++;
                c.px[k] = side * (5.0f + r.nextFloat() * 1.3f);
                c.ps[k] = s0 + i * (0.8f + r.nextFloat() * 0.6f);
                c.pyaw[k] = side > 0 ? 1.2f : -1.2f;
                c.pv[k] = r.nextInt(4) | (r.nextInt(1000) << 2);
            }
        }
        c.props = mb.build(g);
        c.caster = cb.nv > 0 ? cb.build(g) : null;
    }

    private void addLight(float x, float y, float s) {
        Chunk c = cur;
        if (c.nl >= c.lx.length) return;
        c.lx[c.nl] = x;
        c.ly[c.nl] = y;
        c.ls[c.nl] = s;
        c.nl++;
    }

    /** Caixa espelhada pelo lado da pista. x0..x1 sao distancias positivas a partir do centro. */
    private static void box(MeshBuilder mb, float side, float x0, float x1, float y0, float y1, float s0, float s1, int col, int faces) {
        float a = side * x0, b = side * x1;
        mb.box(Math.min(a, b), y0, -s1, Math.max(a, b), y1, -s0, col, faces);
    }

    private static void gbox(MeshBuilder mb, float side, float x0, float x1, float y0, float y1, float s0, float s1, int col, int faces) {
        box(mb, side, x0, x1, y0, y1, s0, s1, col, faces);
    }

    /** Caixa visivel que tambem projeta sombra. */
    private void both(float side, float x0, float x1, float y0, float y1, float s0, float s1, int col) {
        box(mbv, side, x0, x1, y0, y1, s0, s1, col, MeshBuilder.VIS);
        box(cb, side, x0, x1, y0, y1, s0, s1, 0, MeshBuilder.ALL);
    }

    private void lamp(int side, float s) {
        MeshBuilder mb = mbv;
        float x = side * 4.64f;
        mb.cylinder(x, -s, 0f, 6.2f, 0.11f, 0.07f, 8, 0x4B5563, true);
        mb.cylinder(x, -s, 0f, 0.5f, 0.17f, 0.15f, 8, 0x374151, true);
        box(mb, side, 3.3f, 4.7f, 6.05f, 6.16f, s - 0.06f, s + 0.06f, 0x4B5563, MeshBuilder.VIS | MeshBuilder.BOT);
        mb.glow = 1f;
        box(mb, side, 3.05f, 3.6f, 5.9f, 6.06f, s - 0.18f, s + 0.18f, 0xFDE68A, MeshBuilder.ALL);
        mb.glow = 0f;
        cb.box(x - 0.08f, 0f, -s - 0.08f, x + 0.08f, 6.2f, -s + 0.08f, 0, MeshBuilder.ALL);
        box(cb, side, 3.05f, 4.7f, 5.9f, 6.16f, s - 0.12f, s + 0.12f, 0, MeshBuilder.ALL);
        addLight(side * 3.33f, 5.8f, s);
    }

    private void ipe(int side, float x, float s, int col, float sc) {
        MeshBuilder mb = mbv;
        float X = side * x;
        mb.cylinder(X, -s, 0f, 2.6f * sc, 0.22f * sc, 0.14f * sc, 7, 0x6B4423, true);
        mb.sphere(X, 3.4f * sc, -s, 1.6f * sc, 1.0f * sc, 1.6f * sc, 10, 6, col);
        int c2 = darker(col);
        mb.sphere(X + 0.6f * sc, 3.9f * sc, -s + 0.3f * sc, 1.0f * sc, 0.8f * sc, 1.0f * sc, 9, 5, c2);
        mb.sphere(X - 0.7f * sc, 3.7f * sc, -s - 0.4f * sc, 0.9f * sc, 0.7f * sc, 0.9f * sc, 9, 5, col);
        cb.box(X - 0.15f * sc, 0f, -s - 0.15f * sc, X + 0.15f * sc, 2.6f * sc, -s + 0.15f * sc, 0, MeshBuilder.ALL);
        cb.sphere(X, 3.5f * sc, -s, 1.6f * sc, 1.0f * sc, 1.6f * sc, 8, 4, 0);
    }

    /** Buriti (palmeira do cerrado). */
    private void buriti(int side, float x, float s, float sc) {
        MeshBuilder mb = mbv;
        float X = side * x, Z = -s, H = 7.5f * sc;
        mb.cylinder(X, Z, 0f, H, 0.28f * sc, 0.2f * sc, 8, 0x7A6248, true);
        float[] m = new float[16];
        for (int i = 0; i < 9; i++) {
            double a = i * Math.PI * 2 / 9;
            Mat.identity(m);
            Mat.translate(m, X, H, Z);
            Mat.rotY(m, (float) a);
            Mat.rotZ(m, -1.1f - (i % 3) * 0.2f);
            mb.setTransform(m);
            mb.box(-0.35f * sc, 0f, -0.08f, 0.35f * sc, 2.6f * sc, 0.08f, (i & 1) == 0 ? 0x3F8F3A : 0x4FA34A, MeshBuilder.ALL);
            mb.clearTransform();
        }
        mb.sphere(X, H - 0.2f, Z, 0.45f * sc, 0.35f * sc, 0.45f * sc, 8, 5, 0x8A5A26);
        cb.box(X - 0.2f, 0f, Z - 0.2f, X + 0.2f, H, Z + 0.2f, 0, MeshBuilder.ALL);
        cb.sphere(X, H, Z, 2.2f * sc, 0.6f * sc, 2.2f * sc, 8, 4, 0);
    }

    private static int darker(int c) {
        int r = (c >> 16) & 255, g = (c >> 8) & 255, b = c & 255;
        return ((r * 9 / 10) << 16) | ((g * 9 / 10) << 8) | (b * 9 / 10);
    }

    private void busStop(int side, float s) {
        MeshBuilder mb = mbv;
        float cx = 5.9f;
        both(side, cx - 0.05f, cx + 0.05f, 0.17f, 2.5f, s - 1.4f, s - 1.3f, 0x9CA3AF);
        both(side, cx - 0.05f, cx + 0.05f, 0.17f, 2.5f, s + 1.3f, s + 1.4f, 0x9CA3AF);
        both(side, cx - 0.9f, cx + 0.5f, 2.5f, 2.62f, s - 1.6f, s + 1.6f, 0x1D4ED8);
        box(mb, side, cx + 0.05f, cx + 0.1f, 0.6f, 2.4f, s - 1.3f, s + 1.3f, 0x9EC5D9, MeshBuilder.VIS);
        box(mb, side, cx - 0.4f, cx, 0.55f, 0.65f, s - 1.1f, s + 1.1f, 0x8B5A2B, MeshBuilder.VIS);
        mb.glow = 1f;
        box(mb, side, cx - 0.8f, cx + 0.4f, 2.42f, 2.5f, s - 1.4f, s + 1.4f, 0xFFF4C0, MeshBuilder.BOT | MeshBuilder.FRONT);
        mb.glow = 0f;
        addLight(side * cx, 2.3f, s);
    }

    private void ministry(int side, float h, Random r) {
        MeshBuilder mb = mbv;
        final int V = MeshBuilder.VIS;
        float x0 = 19f, x1 = 31f, s0 = 4f, s1 = 26f;
        float a = side * x0, b = side * x1;
        mb.boxAO(Math.min(a, b), 0f, -s1, Math.max(a, b), h, -s0, 0xE9E5DA, V, 0.8f);
        cb.box(Math.min(a, b), 0f, -s1, Math.max(a, b), h, -s0, 0, MeshBuilder.ALL);
        for (float y = 2f; y < h - 1.2f; y += 2.4f) {
            for (float s = s0 + 0.4f; s < s1 - 0.5f; s += 3.65f) {
                mb.glow = r.nextFloat() < 0.55f ? 1f : 0f;
                box(mb, side, x0 - 0.15f, x0 + 0.05f, y, y + 1.3f, s, Math.min(s1 - 0.4f, s + 3.45f), 0x4F8A84, V);
            }
            mb.glow = r.nextFloat() < 0.5f ? 1f : 0f;
            box(mb, side, x0 + 0.5f, x1 - 0.5f, y, y + 1.3f, s0 - 0.12f, s0 + 0.2f, 0x4F8A84, MeshBuilder.FRONT);
        }
        mb.glow = 0f;
        box(mb, side, x0 + 3f, x0 + 7f, h, h + 1.6f, s0 + 6f, s0 + 12f, 0xCFCAC0, V);
        // luz vermelha de sinalizacao no topo
        mb.glow = 2f;
        box(mb, side, x0 + 4.8f, x0 + 5.2f, h + 1.6f, h + 1.9f, s0 + 8.8f, s0 + 9.2f, 0xFF3030, V);
        mb.glow = 0f;
    }

    private void pilotis(int side, Random r, int floors) {
        MeshBuilder mb = mbv;
        final int V = MeshBuilder.VIS;
        float x0 = 19f, x1 = 30f, s0 = 5f, s1 = 25f;
        int col = PASTEL[r.nextInt(PASTEL.length)];
        float base = 3.2f, top = base + floors * 2.8f;
        for (float s = s0 + 0.5f; s <= s1 - 0.4f; s += 4.9f) {
            mb.cylinder(side * (x0 + 0.7f), -s, 0f, base, 0.32f, 0.32f, 8, 0xE5E1D8, false);
            mb.cylinder(side * (x1 - 0.7f), -s, 0f, base, 0.32f, 0.32f, 8, 0xE5E1D8, false);
        }
        float a = side * x0, b = side * x1;
        mb.boxAO(Math.min(a, b), base, -s1, Math.max(a, b), top, -s0, col, V, 0.85f);
        cb.box(Math.min(a, b), base, -s1, Math.max(a, b), top, -s0, 0, MeshBuilder.ALL);
        for (int f = 0; f < floors; f++) {
            float y = base + f * 2.8f + 0.9f;
            for (float s = s0 + 0.5f; s < s1 - 0.6f; s += 2.6f) {
                mb.glow = r.nextFloat() < 0.5f ? 1f : 0f;
                box(mb, side, x0 - 0.12f, x0 + 0.05f, y, y + 1.2f, s, Math.min(s1 - 0.5f, s + 2.3f), 0x3E4C59, V);
            }
        }
        mb.glow = 0f;
        mb.box(Math.min(a, b) + 0.2f, top, -s1 + 0.2f, Math.max(a, b) - 0.2f, top + 0.4f, -s0 - 0.2f, 0xF0EEE8, V);
    }

    /** Caixa inclinada ligando dois pontos (para colunas curvas e arcos). */
    private final float[] tmpM = new float[16];

    private void segment(float x0, float y0, float z0, float x1, float y1, float z1, float w, int col, boolean cast) {
        float dx = x1 - x0, dy = y1 - y0, dz = z1 - z0;
        float len = (float) Math.sqrt(dx * dx + dy * dy + dz * dz);
        float yaw = (float) Math.atan2(-dz, dx);
        float hl = (float) Math.sqrt(dx * dx + dz * dz);
        float tilt = (float) Math.atan2(hl, dy);
        float[] m = tmpM;
        Mat.identity(m);
        Mat.translate(m, (x0 + x1) * 0.5f, (y0 + y1) * 0.5f, (z0 + z1) * 0.5f);
        Mat.rotY(m, yaw);
        Mat.rotZ(m, -tilt);
        mbv.setTransform(m);
        mbv.box(-w, -len * 0.5f - w * 0.3f, -w, w, len * 0.5f + w * 0.3f, w, col, MeshBuilder.ALL);
        mbv.clearTransform();
        if (cast) {
            cb.setTransform(m);
            cb.box(-w, -len * 0.5f, -w, w, len * 0.5f, w, 0, MeshBuilder.ALL);
            cb.clearTransform();
        }
    }

    /** Catedral de Brasilia: coroa de colunas curvas. */
    private void catedral(float cx, float s) {
        float cz = -s;
        int N = 16;
        mbv.cylinder(cx, cz, 0f, 0.6f, 11f, 11f, 24, 0xD8D4CA, true);
        mbv.glow = 1f;
        mbv.cylinder(cx, cz, 0.6f, 12f, 7.2f, 4.2f, 16, 0x5E8FB8, true);
        mbv.glow = 0f;
        for (int i = 0; i < N; i++) {
            double a = Math.PI * 2 * i / N;
            float c = (float) Math.cos(a), sn = (float) Math.sin(a);
            float r0 = 9.5f, r1 = 4.6f, r2 = 3.6f, r3 = 6.2f;
            segment(cx + c * r0, 0.6f, cz + sn * r0, cx + c * r1, 5f, cz + sn * r1, 0.32f, 0xF4F3EE, true);
            segment(cx + c * r1, 5f, cz + sn * r1, cx + c * r2, 9f, cz + sn * r2, 0.28f, 0xF4F3EE, true);
            segment(cx + c * r2, 9f, cz + sn * r2, cx + c * r3, 16.5f, cz + sn * r3, 0.24f, 0xF4F3EE, true);
        }
        mbv.box(cx - 0.08f, 12f, cz - 0.08f, cx + 0.08f, 19.5f, cz + 0.08f, 0xC9C9C9, MeshBuilder.ALL);
        mbv.box(cx - 0.9f, 17.6f, cz - 0.08f, cx + 0.9f, 17.8f, cz + 0.08f, 0xC9C9C9, MeshBuilder.ALL);
        mbv.cylinder(cx - 13f, cz + 6f, 0f, 9f, 0.6f, 0.4f, 8, 0xF4F3EE, true);
    }

    /** Torre de TV de Brasilia. */
    private void torreTV(float cx, float s) {
        float cz = -s;
        for (int i = 0; i < 4; i++) {
            double a = Math.PI / 4 + i * Math.PI / 2;
            float c = (float) Math.cos(a), sn = (float) Math.sin(a);
            segment(cx + c * 7f, 0f, cz + sn * 7f, cx + c * 1.6f, 38f, cz + sn * 1.6f, 0.35f, 0x9CA3AF, true);
        }
        for (int k = 1; k < 6; k++) {
            float y = k * 6.5f;
            float rr = 7f - (7f - 1.6f) * y / 38f;
            mbv.box(cx - rr, y, cz - rr, cx + rr, y + 0.25f, cz + rr, 0x9CA3AF, MeshBuilder.ALL);
        }
        mbv.box(cx - 3.5f, 24f, cz - 3.5f, cx + 3.5f, 26f, cz + 3.5f, 0xE5E7EB, MeshBuilder.ALL);
        mbv.box(cx - 2.2f, 38f, cz - 2.2f, cx + 2.2f, 41f, cz + 2.2f, 0xE5E7EB, MeshBuilder.ALL);
        mbv.cylinder(cx, cz, 41f, 62f, 0.6f, 0.25f, 8, 0xF1F1F1, true);
        for (int k = 0; k < 4; k++) mbv.cylinder(cx, cz, 44f + k * 4.5f, 46f + k * 4.5f, 0.55f - k * 0.07f, 0.5f - k * 0.07f, 8, 0xD62828, false);
        mbv.glow = 2f;
        mbv.sphere(cx, 62.5f, cz, 0.5f, 0.5f, 0.5f, 8, 5, 0xFF3030);
        mbv.glow = 1f;
        mbv.box(cx - 3.6f, 24.6f, cz - 3.6f, cx + 3.6f, 25.4f, cz + 3.6f, 0x6FA3C7, MeshBuilder.VIS);
        mbv.glow = 0f;
        cb.box(cx - 1f, 0f, cz - 1f, cx + 1f, 62f, cz + 1f, 0, MeshBuilder.ALL);
        cb.box(cx - 3.5f, 24f, cz - 3.5f, cx + 3.5f, 26f, cz + 3.5f, 0, MeshBuilder.ALL);
    }

    /** Arco inspirado na Ponte JK por cima da pista, com passarela e faixa de boas-vindas. */
    private void ponteJK(float s, Random r) {
        float cz = -s;
        int N = 14;
        float R = 15f, H = 19f;
        for (int i = 0; i < N; i++) {
            double a0 = Math.PI * i / N, a1 = Math.PI * (i + 1) / N;
            float x0 = (float) Math.cos(a0) * R, y0 = (float) Math.sin(a0) * H;
            float x1 = (float) Math.cos(a1) * R, y1 = (float) Math.sin(a1) * H;
            float z0 = cz + (float) Math.sin(a0) * 2.5f, z1 = cz + (float) Math.sin(a1) * 2.5f;
            segment(x0, y0, z0, x1, y1, z1, 0.55f, 0xF5F5F2, true);
        }
        // passarela
        mbv.box(-14f, 6.2f, cz - 1.2f, 14f, 6.7f, cz + 1.2f, 0xE5E7EB, MeshBuilder.ALL);
        cb.box(-14f, 6.2f, cz - 1.2f, 14f, 6.7f, cz + 1.2f, 0, MeshBuilder.ALL);
        mbv.box(-14f, 6.7f, cz + 1.1f, 14f, 7.6f, cz + 1.2f, 0x9EC5D9, MeshBuilder.VIS);
        for (int k = -1; k <= 1; k += 2) {
            mbv.box(k * 14f - 0.4f, 0f, cz - 0.4f, k * 14f + 0.4f, 6.2f, cz + 0.4f, 0xD1D5DB, MeshBuilder.ALL);
            cb.box(k * 14f - 0.4f, 0f, cz - 0.4f, k * 14f + 0.4f, 6.2f, cz + 0.4f, 0, MeshBuilder.ALL);
        }
        // cabos
        for (int i = 1; i < 8; i++) {
            float x = -10.5f + i * 2.6f;
            float t = (float) Math.acos(Math.max(-1, Math.min(1, x / R)));
            float y = (float) Math.sin(t) * H;
            mbv.box(x - 0.03f, 6.7f, cz - 0.03f, x + 0.03f, y, cz + 0.03f, 0x9CA3AF, MeshBuilder.ALL);
        }
        mbv.glow = 0.6f;
        mbv.box(-6f, 4.4f, cz + 1.2f, 6f, 6.2f, cz + 1.3f, 0x0B6B2E, MeshBuilder.FRONT);
        mbv.glow = 0f;
        Chunk c = cur;
        int t = c.nt++;
        c.tx[t] = 0f;
        c.ty[t] = 5.3f;
        c.ts[t] = s - 1.32f;
        c.tw[t] = 11.4f;
        c.th[t] = 1.5f;
        c.tcol[t] = 0xFFFFD60A;
        c.tstr[t] = Memes.WELCOME[r.nextInt(Memes.WELCOME.length)];
        for (int k = -1; k <= 1; k += 2) addLight(k * 6f, 4.2f, s - 1.4f);
    }

    /** Palacio do Planalto: caixa de vidro com colunas curvas. */
    private void planalto(int side, float s) {
        float x0 = 18f, x1 = 34f, s0 = 3f, s1 = 27f;
        box(mbv, side, x0 - 1f, x1 + 1f, 0f, 1.4f, s0 - 1f, s1 + 1f, 0xE7E3DA, MeshBuilder.VIS);
        mbv.glow = 1f;
        box(mbv, side, x0 + 1.5f, x1 - 1f, 1.4f, 9.5f, s0 + 1f, s1 - 1f, 0x355E6B, MeshBuilder.VIS);
        mbv.glow = 0f;
        box(mbv, side, x0 + 0.5f, x1, 9.5f, 10.3f, s0, s1, 0xF4F3EE, MeshBuilder.VIS);
        box(mbv, side, x0 + 0.5f, x1, 4.9f, 5.3f, s0, s1, 0xF4F3EE, MeshBuilder.VIS);
        box(cb, side, x0, x1, 0f, 10.3f, s0, s1, 0, MeshBuilder.ALL);
        float fx = side * (x0 + 0.2f);
        for (float ss = s0 + 1f; ss < s1; ss += 3f) {
            float z = -ss;
            segment(fx, 1.4f, z, fx - side * 0.9f, 3.2f, z, 0.16f, 0xFFFFFF, false);
            segment(fx - side * 0.9f, 3.2f, z, fx - side * 0.2f, 6.5f, z, 0.14f, 0xFFFFFF, false);
            segment(fx - side * 0.2f, 6.5f, z, fx - side * 0.9f, 9.5f, z, 0.14f, 0xFFFFFF, false);
        }
        // rampa
        mbv.quad(side * (x0 - 1f), 1.4f, -(s - 2f), side * (x0 - 1f), 1.4f, -(s + 2f), side * (x0 - 8f), 0.05f, -(s + 2f), side * (x0 - 8f), 0.05f, -(s - 2f), 0xE7E3DA);
        mbv.quad(side * (x0 - 8f), 0.05f, -(s - 2f), side * (x0 - 8f), 0.05f, -(s + 2f), side * (x0 - 1f), 1.4f, -(s + 2f), side * (x0 - 1f), 1.4f, -(s - 2f), 0xE7E3DA);
    }
}
