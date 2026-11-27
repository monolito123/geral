package com.monolito.correlula;

/** Modelos 3D low-poly gerados por codigo (nenhum arquivo de modelo no APK). */
final class Models {
    Gfx.Mesh cube, coin, coinGold, low, high, ramp, tramp, trampMat, plane, backdrop, sash, train, trainCar, shield, basket, sphere;
    Gfx.Mesh duckBody, duckJaw, duckWing, duckLeg;
    final Gfx.Mesh[] bus = new Gfx.Mesh[4];
    final Gfx.Mesh[] car = new Gfx.Mesh[4];
    final Gfx.Mesh[] person = new Gfx.Mesh[4], personArm = new Gfx.Mesh[4];
    static final int NSKIN = 6;
    final Gfx.Mesh[] thigh = new Gfx.Mesh[NSKIN], shin = new Gfx.Mesh[NSKIN], upper = new Gfx.Mesh[NSKIN],
            fore = new Gfx.Mesh[NSKIN], foreL = new Gfx.Mesh[NSKIN], torso = new Gfx.Mesh[NSKIN], head = new Gfx.Mesh[NSKIN];

    static final int[] BUS_COLORS = {0x1D5BD8, 0x168A3E, 0xD62828, 0x7C3AED};
    static final int[] CAR_COLORS = {0x2E86DE, 0xF5C518, 0xF2F2F2, 0xC0392B};

    // paletas das roupas: jaqueta, calca, camisa, gravata, sapato
    static final int[][] SKINS = {
            {0x1E2A44, 0x1B2438, 0xF4F4F4, 0xD01C1F, 0x151515},
            {0x2F5FA8, 0x2F5FA8, 0x9AA3AD, 0x2F5FA8, 0x6B3F1D},
            {0xC8102E, 0x3B5B8A, 0xC8102E, 0xFFFFFF, 0xEDEDED},
            {0xF2F2F2, 0x18181B, 0xF2F2F2, 0x18181B, 0x18181B},
            {0x111A2A, 0x111A2A, 0xF4F4F4, 0x111A2A, 0x101010},
            {0xC2A25F, 0x5B4636, 0xE8DCC0, 0x8B5A2B, 0x4A3222},
    };
    static final int SKIN = 0xD9A066, HAIR = 0xCFCFCF, BEARD = 0xE6E6E6;

    // pivos do pato (para animar mandibula, asas e pernas)
    static final float JAW_Y = 1.98f, JAW_Z = -0.98f;

    void build(Gfx g, MeshBuilder mb) {
        int A = MeshBuilder.ALL;
        mb.reset();
        mb.box(-0.5f, -0.5f, -0.5f, 0.5f, 0.5f, 0.5f, 0xFFFFFF, A);
        cube = mb.build(g);

        mb.reset();
        mb.sphere(0, 0, 0, 1, 1, 1, 14, 9, 0xFFFFFF);
        sphere = mb.build(g);

        coin = buildCoin(g, mb, 0xC53A2E, 0xF6E4C2, 0x7A1D17);
        coinGold = buildCoin(g, mb, 0xF2B705, 0xFFE58A, 0xB07A00);

        buildBarriers(g, mb);
        for (int i = 0; i < 4; i++) bus[i] = buildBus(g, mb, BUS_COLORS[i]);
        for (int i = 0; i < 4; i++) car[i] = buildFusca(g, mb, CAR_COLORS[i]);
        buildTrain(g, mb);
        buildRamp(g, mb);
        buildTramp(g, mb);
        buildPlane(g, mb);
        buildDuck(g, mb);
        for (int i = 0; i < NSKIN; i++) buildLula(g, mb, i);
        buildSash(g, mb);
        buildPeople(g, mb);
        buildBasket(g, mb);
        buildBackdrop(g, mb);

        mb.reset();
        mb.glow = 2f;
        mb.sphere(0, 0, 0, 1, 1, 1, 18, 12, 0x7FD4FF);
        shield = mb.build(g);
    }

    private Gfx.Mesh buildCoin(Gfx g, MeshBuilder mb, int meat, int fat, int mark) {
        int A = MeshBuilder.ALL;
        mb.reset();
        mb.cylinder(0f, 0f, -0.48f, 0.5f, 0.028f, 0.028f, 6, 0xD1D5DB, true);
        // picanha dobrada em "C" no espeto
        mb.box(-0.34f, -0.24f, -0.11f, 0.34f, 0.12f, 0.11f, meat, A);
        mb.box(-0.30f, -0.30f, -0.10f, 0.30f, -0.24f, 0.10f, meat, A);
        mb.box(-0.36f, 0.12f, -0.12f, 0.36f, 0.28f, 0.12f, fat, A);
        mb.box(-0.30f, 0.28f, -0.10f, 0.30f, 0.32f, 0.10f, fat, A);
        for (int s = -1; s <= 1; s += 2) {
            float z0 = s > 0 ? 0.11f : -0.122f, z1 = s > 0 ? 0.122f : -0.11f;
            mb.box(-0.24f, -0.18f, z0, -0.17f, 0.06f, z1, mark, A);
            mb.box(-0.02f, -0.18f, z0, 0.05f, 0.06f, z1, mark, A);
            mb.box(0.19f, -0.18f, z0, 0.26f, 0.06f, z1, mark, A);
        }
        return mb.build(g);
    }

    private void buildBarriers(Gfx g, MeshBuilder mb) {
        int A = MeshBuilder.ALL;
        mb.reset();
        mb.box(-1.06f, 0f, -0.33f, -0.94f, 0.95f, -0.02f, 0xE5E7EB, A);
        mb.box(0.94f, 0f, -0.33f, 1.06f, 0.95f, -0.02f, 0xE5E7EB, A);
        for (int i = 0; i < 6; i++) {
            float x0 = -1.1f + i * (2.2f / 6f), x1 = x0 + 2.2f / 6f;
            mb.box(x0, 0.5f, -0.14f, x1, 0.95f, 0f, (i % 2 == 0) ? 0xF97316 : 0xF8FAFC, A);
            mb.box(x0, 0.12f, -0.14f, x1, 0.3f, 0f, (i % 2 == 0) ? 0xF8FAFC : 0xF97316, A);
        }
        mb.box(-0.56f, 0.56f, 0f, 0.56f, 0.89f, 0.02f, 0xFFFFFF, A);
        // pisca-pisca de obra
        mb.glow = 1f;
        mb.cylinder(-0.98f, -0.17f, 0.95f, 1.08f, 0.07f, 0.07f, 8, 0xFFB020, true);
        mb.cylinder(0.98f, -0.17f, 0.95f, 1.08f, 0.07f, 0.07f, 8, 0xFFB020, true);
        mb.glow = 0f;
        low = mb.build(g);

        mb.reset();
        mb.cylinder(-1.16f, -0.14f, 0f, 3.05f, 0.07f, 0.06f, 8, 0x6B7280, true);
        mb.cylinder(1.16f, -0.14f, 0f, 3.05f, 0.07f, 0.06f, 8, 0x6B7280, true);
        mb.box(-1.22f, 2.95f, -0.2f, 1.22f, 3.07f, -0.08f, 0x6B7280, A);
        mb.box(-1.1f, World.HIGH_BOT + 0.03f, -0.12f, 1.1f, 2.93f, -0.01f, 0xF8FAFC, A);
        mb.box(-1.25f, 0f, -0.3f, -1.07f, 0.12f, 0.02f, 0x374151, A);
        mb.box(1.07f, 0f, -0.3f, 1.25f, 0.12f, 0.02f, 0x374151, A);
        high = mb.build(g);
    }

    private static void wheel(MeshBuilder mb, float x, float y, float z, float r, float w) {
        float[] m = new float[16];
        Mat.identity(m);
        Mat.translate(m, x, y, z);
        Mat.rotZ(m, (float) Math.PI / 2);
        mb.setTransform(m);
        mb.cylinder(0, 0, -w / 2, w / 2, r, r, 12, 0x15161A, true);
        mb.cylinder(0, 0, w / 2, w / 2 + 0.01f, r * 0.55f, r * 0.55f, 10, 0xB8BEC6, true);
        mb.clearTransform();
        Mat.identity(m);
        Mat.translate(m, x, y, z);
        Mat.rotZ(m, -(float) Math.PI / 2);
        mb.setTransform(m);
        mb.cylinder(0, 0, w / 2, w / 2 + 0.01f, r * 0.55f, r * 0.55f, 10, 0xB8BEC6, true);
        mb.clearTransform();
    }

    private Gfx.Mesh buildBus(Gfx g, MeshBuilder mb, int col) {
        int A = MeshBuilder.ALL, V = MeshBuilder.VIS;
        float L = World.CAR_LEN - 0.4f;
        mb.reset();
        mb.boxAO(-1.05f, 0.35f, -L, 1.05f, 2.42f, 0f, col, A, 0.8f);
        mb.box(-0.98f, 2.42f, -L + 0.06f, 0.98f, 2.6f, -0.06f, 0xE8EAEE, A);
        mb.box(-1.0f, 0.15f, -L + 0.1f, 1.0f, 0.35f, -0.1f, 0x2A2D33, V);
        java.util.Random r = new java.util.Random(col);
        for (int s = -1; s <= 1; s += 2) {
            float wa = s * 1.05f, wb = s * 1.075f;
            float w0 = Math.min(wa, wb), w1 = Math.max(wa, wb);
            for (int k = 0; k < 4; k++) {
                float z1 = -0.7f - k * 2.35f, z0 = z1 - 2.05f;
                mb.glow = r.nextFloat() < 0.6f ? 1f : 0f;
                mb.box(w0, 1.35f, z0, w1, 2.22f, z1, 0x24324A, V);
            }
            mb.glow = 0f;
            mb.box(w0, 0.85f, -L + 0.1f, w1, 1.05f, -0.1f, 0xF8FAFC, V);
            mb.box(w0, 0.4f, -1.9f, w1, 2.1f, -1.85f, 0x1A1A1A, V);
            // retrovisor
            float ma = s * 1.05f, mb2 = s * 1.25f;
            mb.box(Math.min(ma, mb2), 1.7f, -0.15f, Math.max(ma, mb2), 1.78f, -0.05f, 0x222222, A);
            mb.box(Math.min(ma, mb2) + (s > 0 ? 0.12f : 0f), 1.45f, -0.12f, Math.max(ma, mb2) - (s > 0 ? 0f : 0.12f), 1.78f, -0.06f, 0x222222, A);
        }
        wheel(mb, -1.02f, 0.45f, -1.8f, 0.45f, 0.24f);
        wheel(mb, 1.02f, 0.45f, -1.8f, 0.45f, 0.24f);
        wheel(mb, -1.02f, 0.45f, -L + 1.8f, 0.45f, 0.24f);
        wheel(mb, 1.02f, 0.45f, -L + 1.8f, 0.45f, 0.24f);
        mb.box(-0.92f, 1.25f, 0f, 0.92f, 2.14f, 0.02f, 0x22303F, A);
        mb.box(-0.02f, 1.25f, 0f, 0.02f, 2.14f, 0.03f, 0x111111, A);
        mb.box(-0.82f, 2.19f, 0f, 0.82f, 2.46f, 0.03f, 0x0E0E10, A);
        mb.glow = 1f;
        mb.box(-0.92f, 0.5f, 0f, -0.6f, 0.72f, 0.04f, 0xFFF4C0, A);
        mb.box(0.6f, 0.5f, 0f, 0.92f, 0.72f, 0.04f, 0xFFF4C0, A);
        mb.glow = 0f;
        mb.box(-1.06f, 0.12f, 0f, 1.06f, 0.42f, 0.08f, 0x3A3D44, A);
        mb.box(-0.3f, 0.75f, 0f, 0.3f, 0.95f, 0.03f, 0xD8DCE2, A);
        return mb.build(g);
    }

    /** Fusca estacionado (da para pular em cima). */
    private Gfx.Mesh buildFusca(Gfx g, MeshBuilder mb, int col) {
        int A = MeshBuilder.ALL;
        float L = World.FUSCA_LEN;
        mb.reset();
        mb.boxAO(-0.8f, 0.3f, -L + 0.3f, 0.8f, 0.82f, -0.3f, col, A, 0.82f);
        mb.box(-0.66f, 0.32f, -0.3f, 0.66f, 0.72f, -0.02f, col, A);
        mb.box(-0.66f, 0.32f, -L + 0.02f, 0.66f, 0.74f, -L + 0.3f, col, A);
        // paralamas arredondados
        for (int s = -1; s <= 1; s += 2) {
            mb.sphere(s * 0.74f, 0.56f, -0.75f, 0.2f, 0.34f, 0.5f, 10, 6, col);
            mb.sphere(s * 0.74f, 0.56f, -L + 0.75f, 0.2f, 0.34f, 0.5f, 10, 6, col);
        }
        // cabine
        mb.box(-0.66f, 0.82f, -2.65f, 0.66f, 1.36f, -1.15f, col, A);
        mb.box(-0.58f, 1.36f, -2.55f, 0.58f, 1.45f, -1.25f, col, A);
        mb.quad(-0.66f, 0.82f, -0.8f, 0.66f, 0.82f, -0.8f, 0.6f, 1.34f, -1.15f, -0.6f, 1.34f, -1.15f, 0x2A3B4F);
        mb.quad(0.66f, 0.82f, -3.0f, -0.66f, 0.82f, -3.0f, -0.6f, 1.34f, -2.65f, 0.6f, 1.34f, -2.65f, 0x2A3B4F);
        mb.tri(0.66f, 0.82f, -0.8f, 0.66f, 0.82f, -1.15f, 0.6f, 1.34f, -1.15f, col);
        mb.tri(-0.66f, 0.82f, -0.8f, -0.6f, 1.34f, -1.15f, -0.66f, 0.82f, -1.15f, col);
        mb.tri(0.66f, 0.82f, -2.65f, 0.66f, 0.82f, -3.0f, 0.6f, 1.34f, -2.65f, col);
        mb.tri(-0.66f, 0.82f, -2.65f, -0.6f, 1.34f, -2.65f, -0.66f, 0.82f, -3.0f, col);
        for (int s = -1; s <= 1; s += 2) {
            float a = s * 0.66f, b = s * 0.675f;
            mb.box(Math.min(a, b), 0.9f, -2.5f, Math.max(a, b), 1.3f, -1.9f, 0x2A3B4F, A);
            mb.box(Math.min(a, b), 0.9f, -1.85f, Math.max(a, b), 1.3f, -1.25f, 0x2A3B4F, A);
        }
        // farois redondos
        float[] m = new float[16];
        for (int s = -1; s <= 1; s += 2) {
            Mat.identity(m);
            Mat.translate(m, s * 0.5f, 0.6f, -0.12f);
            Mat.rotX(m, (float) Math.PI / 2);
            mb.setTransform(m);
            mb.glow = 1f;
            mb.cylinder(0, 0, 0f, 0.14f, 0.12f, 0.12f, 12, 0xFFF4C0, true);
            mb.glow = 0f;
            mb.clearTransform();
        }
        mb.box(-0.82f, 0.28f, 0f, 0.82f, 0.38f, 0.1f, 0xC9CED6, A);
        mb.box(-0.82f, 0.28f, -L - 0.1f, 0.82f, 0.38f, -L, 0xC9CED6, A);
        wheel(mb, -0.78f, 0.3f, -0.75f, 0.3f, 0.2f);
        wheel(mb, 0.78f, 0.3f, -0.75f, 0.3f, 0.2f);
        wheel(mb, -0.78f, 0.3f, -L + 0.75f, 0.3f, 0.2f);
        wheel(mb, 0.78f, 0.3f, -L + 0.75f, 0.3f, 0.2f);
        return mb.build(g);
    }

    /** Trem-bala (obstaculo que vem na sua direcao). */
    private void buildTrain(Gfx g, MeshBuilder mb) {
        int A = MeshBuilder.ALL, V = MeshBuilder.VIS;
        float L = World.CAR_LEN - 0.4f;
        for (int pass = 0; pass < 2; pass++) {
            mb.reset();
            boolean front = pass == 0;
            mb.boxAO(-1.05f, 0.3f, -L, 1.05f, front ? 2.0f : 2.6f, front ? -1.4f : 0f, 0xF1F5F9, A, 0.85f);
            if (front) {
                mb.box(-1.05f, 0.3f, -1.4f, 1.05f, 2.0f, 0f, 0xF1F5F9, A);
                mb.box(-1.05f, 2.0f, -L, 1.05f, 2.6f, -1.4f, 0xF1F5F9, A);
                mb.quad(-1.05f, 2.0f, 0f, 1.05f, 2.0f, 0f, 1.05f, 2.6f, -1.4f, -1.05f, 2.6f, -1.4f, 0xE2E8F0);
                mb.tri(1.05f, 2.0f, 0f, 1.05f, 2.0f, -1.4f, 1.05f, 2.6f, -1.4f, 0xE2E8F0);
                mb.tri(-1.05f, 2.0f, 0f, -1.05f, 2.6f, -1.4f, -1.05f, 2.0f, -1.4f, 0xE2E8F0);
                mb.box(-0.9f, 1.25f, 0f, 0.9f, 1.95f, 0.02f, 0x1F2A3A, A);
                mb.glow = 2f;
                mb.box(-0.95f, 0.45f, 0f, -0.55f, 0.75f, 0.05f, 0xFFF7AE, A);
                mb.box(0.55f, 0.45f, 0f, 0.95f, 0.75f, 0.05f, 0xFFF7AE, A);
                mb.box(-0.3f, 2.02f, -0.02f, 0.3f, 2.12f, 0.02f, 0xFFF7AE, A);
                mb.glow = 0f;
                mb.box(-0.6f, 0.82f, 0f, 0.6f, 1.12f, 0.03f, 0x0E0E10, A);
                mb.box(-1.06f, 0.1f, 0f, 1.06f, 0.4f, 0.09f, 0xC1121F, A);
            }
            mb.box(-1.0f, 0.1f, -L + 0.1f, 1.0f, 0.3f, -0.1f, 0x2A2D33, V);
            for (int s = -1; s <= 1; s += 2) {
                float wa = s * 1.05f, wb = s * 1.07f;
                float w0 = Math.min(wa, wb), w1 = Math.max(wa, wb);
                mb.box(w0, 0.62f, -L + 0.1f, w1, 0.9f, front ? -0.3f : -0.1f, 0xC1121F, V);
                mb.box(w0, 0.9f, -L + 0.1f, w1, 1.0f, front ? -0.3f : -0.1f, 0x16A34A, V);
                mb.glow = 1f;
                mb.box(w0, 1.3f, -L + 0.5f, w1, 2.0f, front ? -1.6f : -0.5f, 0x1F2A3A, V);
                mb.glow = 0f;
            }
            if (front) train = mb.build(g); else trainCar = mb.build(g);
        }
    }

    private void buildRamp(Gfx g, MeshBuilder mb) {
        float x0 = -1.05f, x1 = 1.05f, L = World.RAMP_LEN, H = World.BUS_H;
        mb.reset();
        mb.quad(x0, 0.02f, 0f, x1, 0.02f, 0f, x1, H, -L, x0, H, -L, 0x9AA1AB);
        mb.tri(x1, 0f, 0f, x1, 0f, -L, x1, H, -L, 0x6B7280);
        mb.tri(x0, 0f, 0f, x0, H, -L, x0, 0f, -L, 0x6B7280);
        float e = 0.04f;
        for (int k = 0; k < 4; k++) {
            float t0 = 0.1f + k * 0.22f, t1 = t0 + 0.1f;
            float ya = 0.02f + H * t0 + e, yb = 0.02f + H * t1 + e;
            mb.quad(x0 + 0.1f, ya, -L * t0, x1 - 0.1f, ya, -L * t0, x1 - 0.1f, yb, -L * t1, x0 + 0.1f, yb, -L * t1, 0xFACC15);
        }
        mb.quad(x0, 0.02f + e, 0f, x0 + 0.12f, 0.02f + e, 0f, x0 + 0.12f, H + e, -L, x0, H + e, -L, 0x111111);
        mb.quad(x1 - 0.12f, 0.02f + e, 0f, x1, 0.02f + e, 0f, x1, H + e, -L, x1 - 0.12f, H + e, -L, 0x111111);
        ramp = mb.build(g);
    }

    /** Cama elastica: aro, molas, pernas e lona (lona separada para animar). */
    private void buildTramp(Gfx g, MeshBuilder mb) {
        int A = MeshBuilder.ALL;
        float cz = -World.TRAMP_LEN * 0.5f;
        mb.reset();
        mb.cylinder(0f, cz, 0.30f, 0.46f, 1.0f, 1.0f, 16, 0xE11D48, false);
        mb.cylinder(0f, cz, 0.30f, 0.46f, 0.93f, 0.93f, 16, 0xFACC15, false);
        for (int i = 0; i < 4; i++) {
            double a = Math.PI / 4 + i * Math.PI / 2;
            float x = (float) Math.cos(a) * 0.82f, z = cz + (float) Math.sin(a) * 0.82f;
            mb.box(x - 0.06f, 0f, z - 0.06f, x + 0.06f, 0.32f, z + 0.06f, 0x374151, A);
        }
        tramp = mb.build(g);
        mb.reset();
        mb.cylinder(0f, 0f, -0.02f, 0f, 0.9f, 0.9f, 16, 0x1D4ED8, true);
        for (int i = 0; i < 8; i++) {
            double a = i * Math.PI / 4;
            float x = (float) Math.cos(a) * 0.55f, z = (float) Math.sin(a) * 0.55f;
            mb.box(x - 0.08f, 0f, z - 0.08f, x + 0.08f, 0.01f, z + 0.08f, 0xFFFFFF, MeshBuilder.TOP);
        }
        trampMat = mb.build(g);
    }

    private void buildPlane(Gfx g, MeshBuilder mb) {
        int A = MeshBuilder.ALL;
        float[] m = new float[16];
        mb.reset();
        Mat.identity(m);
        Mat.rotX(m, (float) Math.PI / 2);
        mb.setTransform(m);
        mb.cylinder(0f, 0f, -2.2f, 2.2f, 0.47f, 0.47f, 14, 0xF8FAFC, false);
        mb.cylinder(0f, 0f, -2.9f, -2.2f, 0.05f, 0.47f, 14, 0xF8FAFC, false);
        mb.cylinder(0f, 0f, 2.2f, 2.9f, 0.47f, 0.15f, 14, 0xF8FAFC, false);
        mb.clearTransform();
        mb.box(-0.3f, 0.1f, -2.62f, 0.3f, 0.34f, -2.25f, 0x1E3A8A, A);
        mb.box(-2.9f, -0.16f, -0.6f, 2.9f, -0.02f, 0.65f, 0xF1F5F9, A);
        mb.box(-2.9f, -0.17f, -0.6f, -2.5f, -0.01f, 0.65f, 0x009C3B, A);
        mb.box(2.5f, -0.17f, -0.6f, 2.9f, -0.01f, 0.65f, 0x009C3B, A);
        for (int s = -1; s <= 1; s += 2) {
            Mat.identity(m);
            Mat.translate(m, s * 1.22f, -0.35f, -0.2f);
            Mat.rotX(m, (float) Math.PI / 2);
            mb.setTransform(m);
            mb.cylinder(0f, 0f, -0.55f, 0.45f, 0.2f, 0.17f, 10, 0x94A3B8, true);
            mb.clearTransform();
        }
        mb.box(-0.48f, -0.12f, -2.2f, 0.48f, 0.0f, 2.2f, 0x009C3B, A);
        mb.box(-0.48f, 0.0f, -2.2f, 0.48f, 0.07f, 2.2f, 0xFFDF00, A);
        mb.box(-0.06f, 0.4f, 1.85f, 0.06f, 1.05f, 2.6f, 0x009C3B, A);
        mb.box(-1.15f, 0f, 2.0f, 1.15f, 0.09f, 2.55f, 0xF1F5F9, A);
        mb.glow = 1f;
        for (int i = 0; i < 6; i++) {
            float z = -1.7f + i * 0.6f;
            mb.box(-0.48f, 0.12f, z, 0.48f, 0.3f, z + 0.3f, 0x1E3A8A, A);
        }
        mb.glow = 0f;
        plane = mb.build(g);
    }

    private void buildDuck(Gfx g, MeshBuilder mb) {
        int Y = 0xFFD21F, O = 0xFF8C1A;
        mb.reset();
        mb.sphere(0f, 1.05f, 0.1f, 0.85f, 0.62f, 1.05f, 16, 10, Y);
        mb.sphere(0f, 1.0f, -0.55f, 0.7f, 0.55f, 0.55f, 14, 8, Y);
        mb.sphere(0f, 1.5f, 0.95f, 0.36f, 0.3f, 0.32f, 10, 6, Y);
        mb.cylinder(0f, -0.55f, 1.3f, 1.95f, 0.36f, 0.32f, 12, Y, false);
        mb.sphere(0f, 2.15f, -0.6f, 0.56f, 0.52f, 0.54f, 16, 10, Y);
        // bico de cima
        mb.box(-0.38f, JAW_Y, -1.48f, 0.38f, JAW_Y + 0.2f, -0.95f, O, MeshBuilder.ALL);
        mb.sphere(0f, JAW_Y + 0.1f, -1.46f, 0.38f, 0.1f, 0.12f, 10, 4, O);
        for (int s = -1; s <= 1; s += 2) {
            mb.sphere(s * 0.3f, 2.33f, -1.0f, 0.15f, 0.17f, 0.1f, 10, 6, 0xFFFFFF);
            mb.sphere(s * 0.32f, 2.33f, -1.08f, 0.07f, 0.08f, 0.04f, 8, 5, 0x111111);
            mb.sphere(s * 0.5f, 2.28f, -0.78f, 0.08f, 0.15f, 0.13f, 8, 5, 0xFFFFFF);
            mb.sphere(s * 0.54f, 2.28f, -0.8f, 0.04f, 0.08f, 0.07f, 8, 5, 0x111111);
        }
        duckBody = mb.build(g);

        mb.reset();
        // mandibula: pivo em (0, JAW_Y, JAW_Z)
        mb.box(-0.33f, -0.14f, -0.48f, 0.33f, 0f, 0f, 0xE06D00, MeshBuilder.ALL);
        mb.box(-0.25f, -0.02f, -0.42f, 0.25f, 0.005f, -0.05f, 0xB4232A, MeshBuilder.TOP);
        duckJaw = mb.build(g);

        mb.reset();
        mb.sphere(0.1f, -0.2f, 0f, 0.12f, 0.42f, 0.62f, 10, 6, Y);
        duckWing = mb.build(g);

        mb.reset();
        mb.cylinder(0f, 0f, -0.55f, 0f, 0.07f, 0.07f, 8, O, false);
        mb.box(-0.22f, -0.62f, -0.4f, 0.22f, -0.53f, 0.1f, O, MeshBuilder.ALL);
        duckLeg = mb.build(g);
    }

    private void buildLula(Gfx g, MeshBuilder mb, int si) {
        int A = MeshBuilder.ALL;
        int[] c = SKINS[si];
        int jacket = c[0], pants = c[1], shirt = c[2], tie = c[3], shoes = c[4];

        // coxa: pivo no quadril
        mb.reset();
        mb.box(-0.115f, -0.44f, -0.125f, 0.115f, 0.03f, 0.125f, pants, A);
        thigh[si] = mb.build(g);
        // canela + sapato: pivo no joelho
        mb.reset();
        mb.box(-0.1f, -0.33f, -0.11f, 0.1f, 0.02f, 0.11f, pants, A);
        mb.boxAO(-0.12f, -0.46f, -0.22f, 0.12f, -0.32f, 0.13f, shoes, A, 0.7f);
        shin[si] = mb.build(g);
        // braco: pivo no ombro
        mb.reset();
        mb.box(-0.088f, -0.31f, -0.098f, 0.088f, 0.06f, 0.098f, jacket, A);
        upper[si] = mb.build(g);
        // antebraco + mao: pivo no cotovelo
        mb.reset();
        mb.box(-0.08f, -0.27f, -0.09f, 0.08f, 0.03f, 0.09f, jacket, A);
        mb.box(-0.072f, -0.31f, -0.082f, 0.072f, -0.27f, 0.082f, shirt, A);
        mb.box(-0.07f, -0.45f, -0.075f, 0.07f, -0.31f, 0.075f, SKIN, A);
        fore[si] = mb.build(g);
        // antebraco com a mao fazendo o "L"
        mb.reset();
        mb.box(-0.08f, -0.27f, -0.09f, 0.08f, 0.03f, 0.09f, jacket, A);
        mb.box(-0.072f, -0.31f, -0.082f, 0.072f, -0.27f, 0.082f, shirt, A);
        mb.box(-0.085f, -0.44f, -0.09f, 0.085f, -0.31f, 0.09f, SKIN, A);
        mb.box(-0.075f, -0.68f, -0.03f, -0.015f, -0.44f, 0.03f, SKIN, A);
        mb.box(-0.02f, -0.42f, -0.03f, 0.24f, -0.36f, 0.03f, SKIN, A);
        foreL[si] = mb.build(g);

        mb.reset();
        mb.box(-0.25f, -0.08f, -0.15f, 0.25f, 0.06f, 0.15f, pants, A);
        mb.boxAO(-0.3f, 0.02f, -0.17f, 0.3f, 0.64f, 0.17f, jacket, A, 0.85f);
        mb.box(-0.24f, 0.08f, -0.215f, 0.24f, 0.40f, -0.17f, jacket, A);
        mb.box(-0.1f, 0.40f, -0.185f, 0.1f, 0.63f, -0.17f, shirt, A);
        mb.box(-0.036f, 0.40f, -0.197f, 0.036f, 0.61f, -0.18f, tie, A);
        mb.box(-0.04f, 0.22f, -0.228f, 0.04f, 0.41f, -0.21f, tie, A);
        mb.box(-0.13f, 0.62f, -0.13f, 0.13f, 0.68f, 0.13f, shirt, A);
        mb.box(-0.08f, 0.64f, -0.08f, 0.08f, 0.74f, 0.08f, SKIN, A);
        // ombros arredondados
        mb.sphere(-0.28f, 0.58f, 0f, 0.1f, 0.08f, 0.15f, 8, 5, jacket);
        mb.sphere(0.28f, 0.58f, 0f, 0.1f, 0.08f, 0.15f, 8, 5, jacket);
        if (si == 3) mb.box(-0.305f, 0.5f, -0.175f, 0.305f, 0.55f, 0.175f, 0x18181B, A);
        if (si == 0 || si == 4) {
            // broche com estrela vermelha na lapela
            mb.box(0.12f, 0.5f, -0.19f, 0.17f, 0.55f, -0.17f, 0xD01C1F, A);
        }
        torso[si] = mb.build(g);

        mb.reset();
        int nose = 0xC98D55;
        mb.box(-0.21f, 0f, -0.2f, 0.21f, 0.46f, 0.2f, SKIN, A);
        mb.box(-0.225f, 0.42f, -0.17f, 0.225f, 0.5f, 0.225f, HAIR, A);
        mb.box(-0.225f, 0.12f, 0.17f, 0.225f, 0.44f, 0.225f, HAIR, A);
        mb.box(-0.225f, 0.22f, -0.05f, -0.205f, 0.44f, 0.2f, HAIR, A);
        mb.box(0.205f, 0.22f, -0.05f, 0.225f, 0.44f, 0.2f, HAIR, A);
        mb.box(-0.215f, -0.04f, -0.24f, 0.215f, 0.17f, -0.15f, BEARD, A);
        mb.box(-0.226f, -0.02f, -0.2f, -0.18f, 0.3f, 0.07f, BEARD, A);
        mb.box(0.18f, -0.02f, -0.2f, 0.226f, 0.3f, 0.07f, BEARD, A);
        mb.box(-0.2f, -0.07f, -0.22f, 0.2f, 0.0f, 0.06f, BEARD, A);
        mb.box(-0.13f, 0.15f, -0.255f, 0.13f, 0.205f, -0.2f, 0xC4C4C4, A);
        mb.box(-0.06f, 0.1f, -0.246f, 0.06f, 0.125f, -0.24f, 0x7A2E2E, A);
        mb.box(-0.045f, 0.18f, -0.255f, 0.045f, 0.31f, -0.2f, nose, A);
        for (int s = -1; s <= 1; s += 2) {
            float xa = s * 0.055f, xb = s * 0.14f;
            mb.box(Math.min(xa, xb), 0.285f, -0.208f, Math.max(xa, xb), 0.335f, -0.2f, 0xFFFFFF, A);
            float pa = s * 0.075f, pb = s * 0.115f;
            mb.box(Math.min(pa, pb), 0.29f, -0.213f, Math.max(pa, pb), 0.33f, -0.205f, 0x2B1B10, A);
            float ea = s * 0.045f, eb = s * 0.155f;
            mb.box(Math.min(ea, eb), 0.36f, -0.218f, Math.max(ea, eb), 0.395f, -0.19f, 0xB5B5B5, A);
            float ka = s * 0.21f, kb = s * 0.237f;
            mb.box(Math.min(ka, kb), 0.2f, -0.03f, Math.max(ka, kb), 0.32f, 0.06f, nose, A);
        }
        if (si == 5) {
            // chapeu de couro do sertao
            mb.cylinder(0f, 0f, 0.44f, 0.5f, 0.42f, 0.42f, 16, 0x6B4226, true);
            mb.cylinder(0f, 0f, 0.5f, 0.72f, 0.26f, 0.2f, 12, 0x7A4B2A, true);
            mb.box(-0.27f, 0.5f, -0.02f, 0.27f, 0.56f, 0.02f, 0xC9A227, A);
        }
        head[si] = mb.build(g);
    }

    private void buildSash(Gfx g, MeshBuilder mb) {
        float[] m = new float[16];
        Mat.identity(m);
        Mat.translate(m, 0f, 0.34f, 0f);
        Mat.rotZ(m, 0.72f);
        mb.reset();
        mb.setTransform(m);
        mb.box(-0.085f, -0.42f, -0.225f, 0.085f, 0.42f, 0.195f, 0x009C3B, MeshBuilder.ALL);
        mb.box(-0.03f, -0.42f, -0.232f, 0.03f, 0.42f, 0.202f, 0xFFDF00, MeshBuilder.ALL);
        mb.clearTransform();
        sash = mb.build(g);
    }

    /** Torcedores na calcada: corpo + braco com bandeira (animados). */
    private void buildPeople(Gfx g, MeshBuilder mb) {
        int A = MeshBuilder.ALL;
        int[] shirts = {0xD62828, 0xFFD60A, 0xF2F2F2, 0x16A34A};
        int[] skins = {0xC68642, 0xF1C27D, 0x8D5524, 0xE0AC69};
        for (int i = 0; i < 4; i++) {
            mb.reset();
            mb.box(-0.16f, 0f, -0.1f, -0.02f, 0.75f, 0.1f, 0x2B3A55, A);
            mb.box(0.02f, 0f, -0.1f, 0.16f, 0.75f, 0.1f, 0x2B3A55, A);
            mb.box(-0.2f, 0.75f, -0.12f, 0.2f, 1.3f, 0.12f, shirts[i], A);
            mb.box(-0.29f, 0.78f, -0.07f, -0.2f, 1.28f, 0.07f, skins[i], A);
            mb.box(-0.13f, 1.3f, -0.13f, 0.13f, 1.6f, 0.13f, skins[i], A);
            mb.box(-0.14f, 1.52f, -0.14f, 0.14f, 1.64f, 0.14f, i == 1 ? 0x5A3A1A : 0x1A1A1A, A);
            person[i] = mb.build(g);
            // braco direito levantado segurando a bandeira (pivo no ombro)
            mb.reset();
            mb.box(-0.045f, 0f, -0.045f, 0.045f, 0.5f, 0.045f, skins[i], A);
            mb.box(-0.015f, 0.35f, -0.015f, 0.015f, 1.55f, 0.015f, 0x8B6B4A, A);
            int fc = (i & 1) == 0 ? 0xD62828 : 0x009C3B;
            mb.quad(0.02f, 1.0f, 0f, 0.9f, 1.0f, 0f, 0.9f, 1.55f, 0f, 0.02f, 1.55f, 0f, fc);
            mb.quad(0.9f, 1.0f, -0.005f, 0.02f, 1.0f, -0.005f, 0.02f, 1.55f, -0.005f, 0.9f, 1.55f, -0.005f, fc);
            if ((i & 1) == 0) {
                mb.quad(0.38f, 1.2f, 0.005f, 0.54f, 1.2f, 0.005f, 0.54f, 1.36f, 0.005f, 0.38f, 1.36f, 0.005f, 0xFFFFFF);
            } else {
                mb.quad(0.46f, 1.12f, 0.005f, 0.7f, 1.275f, 0.005f, 0.46f, 1.43f, 0.005f, 0.22f, 1.275f, 0.005f, 0xFFDF00);
            }
            personArm[i] = mb.build(g);
        }
    }

    /** Cesta basica (caixa surpresa). */
    private void buildBasket(Gfx g, MeshBuilder mb) {
        int A = MeshBuilder.ALL;
        mb.reset();
        mb.boxAO(-0.42f, -0.3f, -0.3f, 0.42f, 0.12f, 0.3f, 0xB07A3A, A, 0.7f);
        for (int i = 0; i < 4; i++) {
            float y = -0.26f + i * 0.1f;
            mb.box(-0.43f, y, -0.31f, 0.43f, y + 0.03f, 0.31f, 0x8A5A26, A);
        }
        mb.box(-0.3f, 0.12f, -0.15f, -0.05f, 0.42f, 0.1f, 0xD62828, A);
        mb.box(0.0f, 0.12f, -0.2f, 0.28f, 0.32f, 0.12f, 0xF5C518, A);
        mb.cylinder(0.25f, 0.12f, 0.12f, 0.5f, 0.07f, 0.05f, 8, 0x16A34A, true);
        float[] m = new float[16];
        for (int i = 0; i < 7; i++) {
            double a0 = Math.PI * i / 7, a1 = Math.PI * (i + 1) / 7;
            float x0 = (float) Math.cos(a0) * 0.36f, y0 = 0.12f + (float) Math.sin(a0) * 0.42f;
            float x1 = (float) Math.cos(a1) * 0.36f, y1 = 0.12f + (float) Math.sin(a1) * 0.42f;
            Mat.identity(m);
            Mat.translate(m, (x0 + x1) / 2, (y0 + y1) / 2, 0f);
            Mat.rotZ(m, (float) Math.atan2(y1 - y0, x1 - x0));
            mb.setTransform(m);
            float len = (float) Math.hypot(x1 - x0, y1 - y0) / 2 + 0.02f;
            mb.box(-len, -0.025f, -0.03f, len, 0.025f, 0.03f, 0x8A5A26, A);
            mb.clearTransform();
        }
        basket = mb.build(g);
    }

    /** Congresso Nacional ao fundo + nuvens. */
    private void buildBackdrop(Gfx g, MeshBuilder mb) {
        int V = MeshBuilder.VIS;
        int W = 0xEDEAE3;
        mb.reset();
        java.util.Random cr = new java.util.Random(7);
        for (int i = 0; i < 16; i++) {
            float x = -280f + i * 38f + cr.nextFloat() * 20f, y = 60f + cr.nextFloat() * 55f, z = -40f - cr.nextFloat() * 70f;
            float w = 14f + cr.nextFloat() * 16f;
            mb.sphere(x, y, z, w, 5f + cr.nextFloat() * 3f, 9f, 12, 6, 0xFFFFFF);
            mb.sphere(x + w * 0.5f, y + 2f, z + 2f, w * 0.6f, 6f, 7f, 10, 6, 0xFFFFFF);
            mb.sphere(x - w * 0.5f, y + 1f, z + 1f, w * 0.5f, 4.5f, 6f, 10, 6, 0xFFFFFF);
        }
        mb.boxAO(-80f, -8f, -30f, 80f, 7f, 0f, W, V, 0.8f);
        mb.box(-80f, 7f, -30f, 80f, 7.6f, 0.5f, 0xF6F4EF, V);
        mb.boxAO(-9f, 7f, -18f, -1.6f, 70f, -12f, W, V, 0.85f);
        mb.boxAO(1.6f, 7f, -18f, 9f, 70f, -12f, W, V, 0.85f);
        for (int i = 0; i < 3; i++) {
            float y = 30f + i * 12f;
            mb.box(-1.6f, y, -17f, 1.6f, y + 2.5f, -13f, 0xD9D5CC, V);
        }
        for (int k = 0; k < 12; k++) {
            float y = 10f + k * 5f;
            mb.glow = (k % 3 == 1) ? 0f : 1f;
            mb.box(-9.05f, y, -12f, -1.55f, y + 0.6f, -11.95f, 0xB9C3C9, V);
            mb.box(1.55f, y, -12f, 9.05f, y + 0.6f, -11.95f, 0xB9C3C9, V);
        }
        mb.glow = 0f;
        int N = 20;
        float cx = 38f, cz = -14f;
        for (int i = 0; i < N; i++) {
            double a0 = Math.PI * 2 * i / N, a1 = Math.PI * 2 * (i + 1) / N;
            float c0 = (float) Math.cos(a0), s0 = (float) Math.sin(a0), c1 = (float) Math.cos(a1), s1 = (float) Math.sin(a1);
            float rb = 6f, rt = 16f, yb = 7.6f, yt = 14.5f;
            mb.quad(cx + c0 * rb, yb, cz + s0 * rb, cx + c0 * rt, yt, cz + s0 * rt,
                    cx + c1 * rt, yt, cz + s1 * rt, cx + c1 * rb, yb, cz + s1 * rb, 0xF2F0EA);
        }
        mb.sphere(-38f, 7.6f, cz, 11f, 6.5f, 11f, 20, 10, 0xF2F0EA);
        backdrop = mb.build(g);
    }
}
