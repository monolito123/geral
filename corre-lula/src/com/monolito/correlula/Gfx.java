package com.monolito.correlula;

/**
 * Camada grafica. No Android e implementada com OpenGL ES 2.0 (GLBackend);
 * nos testes de desktop por um rasterizador em software (SoftGfx) que segue as mesmas formulas.
 */
interface Gfx {
    /** Malha estatica: vertices de MeshBuilder.STRIDE floats + indices short. */
    final class Mesh {
        int vbo, ibo, count;      // uso do backend GL
        float[] v; short[] idx;   // uso do backend de software
    }

    /** Iluminacao e neblina do quadro atual. */
    final class Env {
        final float[] sunDir = {0.4f, 0.8f, 0.4f};  // aponta PARA o sol (normalizado)
        final float[] sunCol = {1f, 1f, 1f};
        final float[] skyAmb = {0.5f, 0.55f, 0.65f};
        final float[] gndAmb = {0.3f, 0.28f, 0.25f};
        final float[] fogCol = {0.8f, 0.9f, 1f};
        final float[] glowCol = {1f, 0.85f, 0.5f};
        final float[] eye = new float[3];
        float night;            // 0 = dia, 1 = noite (luzes acesas)
        float fogStart = 45f, fogEnd = 140f;
        float shadowA = 0.35f;  // opacidade das sombras
    }

    static final int BLEND_NONE = 0, BLEND_ALPHA = 1, BLEND_ADD = 2;

    Mesh createMesh(float[] v, int nFloats, short[] idx, int nIdx);
    void deleteMesh(Mesh m);

    /** Pixels ARGB nao pre-multiplicados. */
    int createTexture(int[] argb, int w, int h);

    void viewport(int w, int h);
    void clear(float r, float g, float b);
    void state(boolean depthTest, boolean depthWrite, int blend, boolean cull);

    /** Passe de malhas iluminadas. fogScale multiplica as distancias da neblina (fundo distante). */
    void litPass(float[] vp, Env env, float fogScale);
    /** Brilho especular do material dos proximos desenhos (0 = fosco). */
    void material(float spec, float power);
    void drawMesh(Mesh m, float[] model, float r, float g, float b, float a);

    /** Sombras projetadas no plano y = planeY, na direcao oposta ao sol. */
    void shadowPass(float[] vp, Env env);
    void drawShadow(Mesh m, float[] model, float planeY);
    void endShadows();

    /** Passe de quads texturizados. fogStart >= fogEnd desliga a neblina. */
    void texPass(float[] vp, int tex, float fogStart, float fogEnd, float fr, float fg, float fb);
    /** 4 vertices por quad, 9 floats cada: x,y,z,u,v,r,g,b,a. */
    void drawQuads(float[] data, int nQuads);
}
