package com.monolito.correlula;

import android.opengl.GLES20;
import android.util.Log;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.nio.ShortBuffer;

/** Implementacao OpenGL ES 2.0: luz por pixel, sombras projetadas com stencil, brilho noturno e neblina. */
final class GLBackend implements Gfx {
    static final String VS_LIT =
            "uniform mat4 uVP;\n" +
            "uniform mat4 uM;\n" +
            "uniform vec2 uFog;\n" +
            "uniform vec3 uEye;\n" +
            "attribute vec3 aPos;\n" +
            "attribute vec3 aNrm;\n" +
            "attribute vec4 aCol;\n" +
            "varying vec3 vN;\n" +
            "varying vec3 vV;\n" +
            "varying vec4 vCol;\n" +
            "varying float vFog;\n" +
            "void main() {\n" +
            "  vec4 w = uM * vec4(aPos, 1.0);\n" +
            "  vN = (uM * vec4(aNrm, 0.0)).xyz;\n" +
            "  vV = normalize(uEye - w.xyz);\n" +
            "  vCol = aCol;\n" +
            "  vec4 p = uVP * w;\n" +
            "  gl_Position = p;\n" +
            "  vFog = clamp((p.w - uFog.x) * uFog.y, 0.0, 1.0);\n" +
            "}\n";
    static final String FS_LIT =
            "precision mediump float;\n" +
            "uniform vec4 uTint;\n" +
            "uniform vec3 uSunDir;\n" +
            "uniform vec3 uSunCol;\n" +
            "uniform vec3 uSkyAmb;\n" +
            "uniform vec3 uGndAmb;\n" +
            "uniform vec3 uFogCol;\n" +
            "uniform vec3 uGlowCol;\n" +
            "uniform vec2 uSpec;\n" +
            "uniform float uNight;\n" +
            "varying vec3 vN;\n" +
            "varying vec3 vV;\n" +
            "varying vec4 vCol;\n" +
            "varying float vFog;\n" +
            "void main() {\n" +
            "  vec3 n = normalize(vN);\n" +
            "  vec3 v = normalize(vV);\n" +
            "  vec3 alb = vCol.rgb * uTint.rgb;\n" +
            "  float dif = max(dot(n, uSunDir), 0.0);\n" +
            "  vec3 amb = mix(uGndAmb, uSkyAmb, n.y * 0.5 + 0.5);\n" +
            "  vec3 c = alb * (amb + uSunCol * dif);\n" +
            "  float rim = 1.0 - max(dot(n, v), 0.0);\n" +
            "  c += uSkyAmb * (rim * rim * rim * 0.22);\n" +
            "  if (uSpec.x > 0.0) {\n" +
            "    vec3 h = normalize(uSunDir + v);\n" +
            "    c += uSunCol * (uSpec.x * pow(max(dot(n, h), 0.0), uSpec.y));\n" +
            "  }\n" +
            "  float e = vCol.a;\n" +
            "  if (e > 1.5) c = alb;\n" +
            "  else if (e > 0.0) c = mix(c, uGlowCol * (0.75 + 0.5 * e), e * uNight);\n" +
            "  gl_FragColor = vec4(mix(c, uFogCol, vFog), uTint.a);\n" +
            "}\n";
    static final String VS_SH =
            "uniform mat4 uVP;\n" +
            "uniform mat4 uM;\n" +
            "uniform vec3 uL;\n" +
            "uniform float uPlane;\n" +
            "uniform vec2 uFog;\n" +
            "attribute vec3 aPos;\n" +
            "varying float vFog;\n" +
            "void main() {\n" +
            "  vec4 w = uM * vec4(aPos, 1.0);\n" +
            "  float h = max(w.y - uPlane, 0.0);\n" +
            "  w.xz -= uL.xz * (h / uL.y);\n" +
            "  w.y = uPlane;\n" +
            "  vec4 p = uVP * w;\n" +
            "  gl_Position = p;\n" +
            "  vFog = clamp((p.w - uFog.x) * uFog.y, 0.0, 1.0);\n" +
            "}\n";
    static final String FS_SH =
            "precision mediump float;\n" +
            "uniform vec4 uShadow;\n" +
            "varying float vFog;\n" +
            "void main() {\n" +
            "  gl_FragColor = vec4(uShadow.rgb, uShadow.a * (1.0 - vFog));\n" +
            "}\n";
    static final String VS_T =
            "uniform mat4 uVP;\n" +
            "uniform vec2 uFog;\n" +
            "attribute vec3 aPos;\n" +
            "attribute vec2 aUV;\n" +
            "attribute vec4 aCol;\n" +
            "varying vec2 vUV;\n" +
            "varying vec4 vCol;\n" +
            "varying float vFog;\n" +
            "void main() {\n" +
            "  vec4 p = uVP * vec4(aPos, 1.0);\n" +
            "  gl_Position = p;\n" +
            "  vUV = aUV;\n" +
            "  vCol = aCol;\n" +
            "  vFog = clamp((p.w - uFog.x) * uFog.y, 0.0, 1.0);\n" +
            "}\n";
    static final String FS_T =
            "precision mediump float;\n" +
            "uniform sampler2D uTex;\n" +
            "uniform vec3 uFogCol;\n" +
            "varying vec2 vUV;\n" +
            "varying vec4 vCol;\n" +
            "varying float vFog;\n" +
            "void main() {\n" +
            "  vec4 t = texture2D(uTex, vUV) * vCol;\n" +
            "  gl_FragColor = vec4(mix(t.rgb, uFogCol, vFog), t.a);\n" +
            "}\n";

    private static final int A_POS = 0, A_COL = 1, A_AUX = 2; // AUX = normal (lit) ou uv (tex)
    private static final int STRIDE_B = MeshBuilder.STRIDE * 4;

    private int progL, progS, progT;
    // lit
    private int lVP, lM, lFog, lEye, lTint, lSun, lSunCol, lSky, lGnd, lFogCol, lGlow, lSpec, lNight;
    // sombra
    private int sVP, sM, sL, sPlane, sFog, sShadow;
    // tex
    private int tVP, tTex, tFog, tFogCol;
    private int quadIbo;
    private FloatBuffer qfb, tmpF;
    private ShortBuffer tmpS;
    private Mesh bound;
    private int curProg = -1;
    private int sDepth = -1, sWrite = -1, sBlend = -1, sCull = -1;
    private boolean hasStencil;

    void init() {
        progL = link(VS_LIT, FS_LIT, 1);
        progS = link(VS_SH, FS_SH, 0);
        progT = link(VS_T, FS_T, 2);
        lVP = u(progL, "uVP"); lM = u(progL, "uM"); lFog = u(progL, "uFog"); lEye = u(progL, "uEye");
        lTint = u(progL, "uTint"); lSun = u(progL, "uSunDir"); lSunCol = u(progL, "uSunCol");
        lSky = u(progL, "uSkyAmb"); lGnd = u(progL, "uGndAmb"); lFogCol = u(progL, "uFogCol");
        lGlow = u(progL, "uGlowCol"); lSpec = u(progL, "uSpec"); lNight = u(progL, "uNight");
        sVP = u(progS, "uVP"); sM = u(progS, "uM"); sL = u(progS, "uL"); sPlane = u(progS, "uPlane");
        sFog = u(progS, "uFog"); sShadow = u(progS, "uShadow");
        tVP = u(progT, "uVP"); tTex = u(progT, "uTex"); tFog = u(progT, "uFog"); tFogCol = u(progT, "uFogCol");

        short[] idx = new short[Batch.MAXQ * 6];
        for (int q = 0; q < Batch.MAXQ; q++) {
            int b = q * 4, o = q * 6;
            idx[o] = (short) b; idx[o + 1] = (short) (b + 1); idx[o + 2] = (short) (b + 2);
            idx[o + 3] = (short) b; idx[o + 4] = (short) (b + 2); idx[o + 5] = (short) (b + 3);
        }
        int[] id = new int[1];
        GLES20.glGenBuffers(1, id, 0);
        quadIbo = id[0];
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, quadIbo);
        GLES20.glBufferData(GLES20.GL_ELEMENT_ARRAY_BUFFER, idx.length * 2, shorts(idx, idx.length), GLES20.GL_STATIC_DRAW);
        qfb = ByteBuffer.allocateDirect(Batch.MAXQ * 36 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();

        int[] bits = new int[1];
        GLES20.glGetIntegerv(GLES20.GL_STENCIL_BITS, bits, 0);
        hasStencil = bits[0] > 0;

        GLES20.glDepthFunc(GLES20.GL_LEQUAL);
        GLES20.glCullFace(GLES20.GL_BACK);
        GLES20.glFrontFace(GLES20.GL_CCW);
        GLES20.glBlendFunc(GLES20.GL_SRC_ALPHA, GLES20.GL_ONE_MINUS_SRC_ALPHA);
    }

    private static int u(int p, String n) {
        return GLES20.glGetUniformLocation(p, n);
    }

    private static int shader(int type, String src) {
        int s = GLES20.glCreateShader(type);
        GLES20.glShaderSource(s, src);
        GLES20.glCompileShader(s);
        int[] ok = new int[1];
        GLES20.glGetShaderiv(s, GLES20.GL_COMPILE_STATUS, ok, 0);
        if (ok[0] == 0) {
            String log = GLES20.glGetShaderInfoLog(s);
            Log.e("CorreLula", "shader: " + log);
            throw new RuntimeException("Erro no shader: " + log);
        }
        return s;
    }

    /** kind: 0 = sombra, 1 = iluminado, 2 = textura. */
    private static int link(String vs, String fs, int kind) {
        int p = GLES20.glCreateProgram();
        GLES20.glAttachShader(p, shader(GLES20.GL_VERTEX_SHADER, vs));
        GLES20.glAttachShader(p, shader(GLES20.GL_FRAGMENT_SHADER, fs));
        GLES20.glBindAttribLocation(p, A_POS, "aPos");
        if (kind != 0) GLES20.glBindAttribLocation(p, A_COL, "aCol");
        if (kind == 1) GLES20.glBindAttribLocation(p, A_AUX, "aNrm");
        if (kind == 2) GLES20.glBindAttribLocation(p, A_AUX, "aUV");
        GLES20.glLinkProgram(p);
        int[] ok = new int[1];
        GLES20.glGetProgramiv(p, GLES20.GL_LINK_STATUS, ok, 0);
        if (ok[0] == 0) {
            String log = GLES20.glGetProgramInfoLog(p);
            Log.e("CorreLula", "link: " + log);
            throw new RuntimeException("Erro no programa: " + log);
        }
        return p;
    }

    private FloatBuffer floats(float[] v, int n) {
        if (tmpF == null || tmpF.capacity() < n) {
            tmpF = ByteBuffer.allocateDirect(Math.max(n, 32768) * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
        }
        tmpF.clear();
        tmpF.put(v, 0, n);
        tmpF.position(0);
        return tmpF;
    }

    private ShortBuffer shorts(short[] v, int n) {
        if (tmpS == null || tmpS.capacity() < n) {
            tmpS = ByteBuffer.allocateDirect(Math.max(n, 16384) * 2).order(ByteOrder.nativeOrder()).asShortBuffer();
        }
        tmpS.clear();
        tmpS.put(v, 0, n);
        tmpS.position(0);
        return tmpS;
    }

    private void use(int prog, boolean col, boolean aux) {
        if (curProg == prog) return;
        GLES20.glUseProgram(prog);
        GLES20.glEnableVertexAttribArray(A_POS);
        if (col) GLES20.glEnableVertexAttribArray(A_COL); else GLES20.glDisableVertexAttribArray(A_COL);
        if (aux) GLES20.glEnableVertexAttribArray(A_AUX); else GLES20.glDisableVertexAttribArray(A_AUX);
        curProg = prog;
        bound = null;
    }

    @Override
    public Mesh createMesh(float[] v, int nFloats, short[] idx, int nIdx) {
        Mesh m = new Mesh();
        int[] ids = new int[2];
        GLES20.glGenBuffers(2, ids, 0);
        m.vbo = ids[0];
        m.ibo = ids[1];
        m.count = nIdx;
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, m.vbo);
        GLES20.glBufferData(GLES20.GL_ARRAY_BUFFER, nFloats * 4, floats(v, nFloats), GLES20.GL_STATIC_DRAW);
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, m.ibo);
        GLES20.glBufferData(GLES20.GL_ELEMENT_ARRAY_BUFFER, nIdx * 2, shorts(idx, nIdx), GLES20.GL_STATIC_DRAW);
        bound = null;
        return m;
    }

    @Override
    public void deleteMesh(Mesh m) {
        if (m == null || m.vbo == 0) return;
        int[] ids = {m.vbo, m.ibo};
        GLES20.glDeleteBuffers(2, ids, 0);
        m.vbo = 0;
        m.ibo = 0;
        if (bound == m) bound = null;
    }

    @Override
    public int createTexture(int[] argb, int w, int h) {
        int n = w * h;
        int[] rgba = new int[n];
        boolean le = ByteOrder.nativeOrder() == ByteOrder.LITTLE_ENDIAN;
        for (int i = 0; i < n; i++) {
            int c = argb[i];
            rgba[i] = le ? ((c & 0xFF00FF00) | ((c >> 16) & 0xFF) | ((c & 0xFF) << 16)) : ((c << 8) | (c >>> 24));
        }
        ByteBuffer bb = ByteBuffer.allocateDirect(n * 4).order(ByteOrder.nativeOrder());
        bb.asIntBuffer().put(rgba);
        bb.position(0);
        int[] id = new int[1];
        GLES20.glGenTextures(1, id, 0);
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, id[0]);
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 4);
        GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, w, h, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, bb);
        GLES20.glGenerateMipmap(GLES20.GL_TEXTURE_2D);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR_MIPMAP_LINEAR);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE);
        return id[0];
    }

    @Override
    public void viewport(int w, int h) {
        GLES20.glViewport(0, 0, w, h);
    }

    @Override
    public void clear(float r, float g, float b) {
        GLES20.glDepthMask(true);
        sWrite = 1;
        GLES20.glClearColor(r, g, b, 1f);
        int bitsToClear = GLES20.GL_COLOR_BUFFER_BIT | GLES20.GL_DEPTH_BUFFER_BIT;
        if (hasStencil) {
            GLES20.glStencilMask(0xFF);
            GLES20.glClearStencil(0);
            bitsToClear |= GLES20.GL_STENCIL_BUFFER_BIT;
        }
        GLES20.glClear(bitsToClear);
    }

    @Override
    public void state(boolean depthTest, boolean depthWrite, int blend, boolean cull) {
        int d = depthTest ? 1 : 0, w = depthWrite ? 1 : 0, c = cull ? 1 : 0;
        if (d != sDepth) { if (depthTest) GLES20.glEnable(GLES20.GL_DEPTH_TEST); else GLES20.glDisable(GLES20.GL_DEPTH_TEST); sDepth = d; }
        if (w != sWrite) { GLES20.glDepthMask(depthWrite); sWrite = w; }
        if (blend != sBlend) {
            if (blend == BLEND_NONE) {
                GLES20.glDisable(GLES20.GL_BLEND);
            } else {
                GLES20.glEnable(GLES20.GL_BLEND);
                if (blend == BLEND_ADD) GLES20.glBlendFunc(GLES20.GL_SRC_ALPHA, GLES20.GL_ONE);
                else GLES20.glBlendFunc(GLES20.GL_SRC_ALPHA, GLES20.GL_ONE_MINUS_SRC_ALPHA);
            }
            sBlend = blend;
        }
        if (c != sCull) { if (cull) GLES20.glEnable(GLES20.GL_CULL_FACE); else GLES20.glDisable(GLES20.GL_CULL_FACE); sCull = c; }
    }

    private static void fog(int loc, float s, float e) {
        if (s >= e) GLES20.glUniform2f(loc, 1e6f, 0f);
        else GLES20.glUniform2f(loc, s, 1f / (e - s));
    }

    @Override
    public void litPass(float[] vp, Env env, float fogScale) {
        use(progL, true, true);
        GLES20.glUniformMatrix4fv(lVP, 1, false, vp, 0);
        fog(lFog, env.fogStart * fogScale, env.fogEnd * fogScale);
        GLES20.glUniform3f(lEye, env.eye[0], env.eye[1], env.eye[2]);
        GLES20.glUniform3f(lSun, env.sunDir[0], env.sunDir[1], env.sunDir[2]);
        GLES20.glUniform3f(lSunCol, env.sunCol[0], env.sunCol[1], env.sunCol[2]);
        GLES20.glUniform3f(lSky, env.skyAmb[0], env.skyAmb[1], env.skyAmb[2]);
        GLES20.glUniform3f(lGnd, env.gndAmb[0], env.gndAmb[1], env.gndAmb[2]);
        GLES20.glUniform3f(lFogCol, env.fogCol[0], env.fogCol[1], env.fogCol[2]);
        GLES20.glUniform3f(lGlow, env.glowCol[0], env.glowCol[1], env.glowCol[2]);
        GLES20.glUniform1f(lNight, env.night);
        GLES20.glUniform2f(lSpec, 0f, 1f);
    }

    @Override
    public void material(float spec, float power) {
        if (curProg == progL) GLES20.glUniform2f(lSpec, spec, power);
    }

    @Override
    public void drawMesh(Mesh m, float[] model, float r, float g, float b, float a) {
        if (m == null || m.vbo == 0) return;
        if (bound != m) {
            GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, m.vbo);
            GLES20.glVertexAttribPointer(A_POS, 3, GLES20.GL_FLOAT, false, STRIDE_B, 0);
            GLES20.glVertexAttribPointer(A_AUX, 3, GLES20.GL_FLOAT, false, STRIDE_B, 12);
            GLES20.glVertexAttribPointer(A_COL, 4, GLES20.GL_FLOAT, false, STRIDE_B, 24);
            GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, m.ibo);
            bound = m;
        }
        GLES20.glUniformMatrix4fv(lM, 1, false, model, 0);
        GLES20.glUniform4f(lTint, r, g, b, a);
        GLES20.glDrawElements(GLES20.GL_TRIANGLES, m.count, GLES20.GL_UNSIGNED_SHORT, 0);
    }

    @Override
    public void shadowPass(float[] vp, Env env) {
        use(progS, false, false);
        GLES20.glUniformMatrix4fv(sVP, 1, false, vp, 0);
        fog(sFog, env.fogStart, env.fogEnd);
        float lx = env.sunDir[0], ly = Math.max(0.32f, env.sunDir[1]), lz = env.sunDir[2];
        GLES20.glUniform3f(sL, lx, ly, lz);
        GLES20.glUniform4f(sShadow, 0.05f, 0.06f, 0.14f, env.shadowA);
        state(true, !hasStencil, BLEND_ALPHA, false);
        if (hasStencil) {
            GLES20.glEnable(GLES20.GL_STENCIL_TEST);
            GLES20.glStencilMask(0xFF);
            GLES20.glStencilFunc(GLES20.GL_EQUAL, 0, 0xFF);
            GLES20.glStencilOp(GLES20.GL_KEEP, GLES20.GL_KEEP, GLES20.GL_INCR);
        } else {
            GLES20.glDepthFunc(GLES20.GL_LESS);
        }
    }

    @Override
    public void drawShadow(Mesh m, float[] model, float planeY) {
        if (m == null || m.vbo == 0) return;
        if (bound != m) {
            GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, m.vbo);
            GLES20.glVertexAttribPointer(A_POS, 3, GLES20.GL_FLOAT, false, STRIDE_B, 0);
            GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, m.ibo);
            bound = m;
        }
        GLES20.glUniformMatrix4fv(sM, 1, false, model, 0);
        GLES20.glUniform1f(sPlane, planeY);
        GLES20.glDrawElements(GLES20.GL_TRIANGLES, m.count, GLES20.GL_UNSIGNED_SHORT, 0);
    }

    @Override
    public void endShadows() {
        if (hasStencil) GLES20.glDisable(GLES20.GL_STENCIL_TEST);
        else GLES20.glDepthFunc(GLES20.GL_LEQUAL);
    }

    @Override
    public void texPass(float[] vp, int tex, float fogStart, float fogEnd, float fr, float fg, float fb) {
        if (curProg != progT) {
            use(progT, true, true);
            GLES20.glUniform1i(tTex, 0);
        }
        bound = null;
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0);
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, tex);
        GLES20.glUniformMatrix4fv(tVP, 1, false, vp, 0);
        fog(tFog, fogStart, fogEnd);
        GLES20.glUniform3f(tFogCol, fr, fg, fb);
    }

    @Override
    public void drawQuads(float[] data, int nQuads) {
        if (nQuads <= 0) return;
        qfb.clear();
        qfb.put(data, 0, nQuads * 36);
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, 0);
        qfb.position(0);
        GLES20.glVertexAttribPointer(A_POS, 3, GLES20.GL_FLOAT, false, 36, qfb);
        qfb.position(3);
        GLES20.glVertexAttribPointer(A_AUX, 2, GLES20.GL_FLOAT, false, 36, qfb);
        qfb.position(5);
        GLES20.glVertexAttribPointer(A_COL, 4, GLES20.GL_FLOAT, false, 36, qfb);
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, quadIbo);
        GLES20.glDrawElements(GLES20.GL_TRIANGLES, nQuads * 6, GLES20.GL_UNSIGNED_SHORT, 0);
        bound = null;
    }
}
