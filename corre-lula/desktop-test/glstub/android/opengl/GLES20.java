package android.opengl;

import java.io.BufferedWriter;
import java.nio.Buffer;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.nio.ShortBuffer;
import java.util.Base64;
import java.util.HashMap;

/**
 * Stub de testes do GLES20: grava cada chamada em JSON (uma por linha) para ser
 * reproduzida no WebGL do Chromium (desktop-test/glreplay.js).
 */
public final class GLES20 {
    public static final int GL_DEPTH_BUFFER_BIT = 0x100, GL_STENCIL_BUFFER_BIT = 0x400, GL_COLOR_BUFFER_BIT = 0x4000,
            GL_TRIANGLES = 4, GL_ONE = 1, GL_SRC_ALPHA = 0x302, GL_ONE_MINUS_SRC_ALPHA = 0x303, GL_BACK = 0x405,
            GL_CCW = 0x901, GL_CULL_FACE = 0xB44, GL_DEPTH_TEST = 0xB71, GL_STENCIL_TEST = 0xB90, GL_BLEND = 0xBE2,
            GL_UNPACK_ALIGNMENT = 0xCF5, GL_STENCIL_BITS = 0xD57, GL_TEXTURE_2D = 0xDE1, GL_UNSIGNED_BYTE = 0x1401,
            GL_UNSIGNED_SHORT = 0x1403, GL_FLOAT = 0x1406, GL_RGBA = 0x1908, GL_KEEP = 0x1E00, GL_INCR = 0x1E02,
            GL_LESS = 0x201, GL_EQUAL = 0x202, GL_LEQUAL = 0x203, GL_LINEAR = 0x2601, GL_LINEAR_MIPMAP_LINEAR = 0x2703,
            GL_TEXTURE_MAG_FILTER = 0x2800, GL_TEXTURE_MIN_FILTER = 0x2801, GL_TEXTURE_WRAP_S = 0x2802,
            GL_TEXTURE_WRAP_T = 0x2803, GL_CLAMP_TO_EDGE = 0x812F, GL_TEXTURE0 = 0x84C0, GL_ARRAY_BUFFER = 0x8892,
            GL_ELEMENT_ARRAY_BUFFER = 0x8893, GL_STATIC_DRAW = 0x88E4, GL_FRAGMENT_SHADER = 0x8B30,
            GL_VERTEX_SHADER = 0x8B31, GL_COMPILE_STATUS = 0x8B81, GL_LINK_STATUS = 0x8B82;

    public static BufferedWriter out;
    public static boolean logDraws = true;
    public static int stencilBits = 8;
    private static int next = 1;
    private static final HashMap<Integer, short[]> ibo = new HashMap<>();
    private static int boundArray, boundElem;
    private static final Buffer[] cPtr = new Buffer[8];
    private static final int[] cPos = new int[8], cSize = new int[8], cStride = new int[8];

    private static void w(String s) {
        try { out.write(s); out.write('\n'); } catch (java.io.IOException e) { throw new RuntimeException(e); }
    }

    private static String q(String s) {
        return "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n") + "\"";
    }

    private static String b64(Buffer b, int bytes) {
        ByteBuffer bb = ByteBuffer.allocate(bytes).order(ByteOrder.LITTLE_ENDIAN);
        if (b instanceof FloatBuffer) {
            FloatBuffer f = ((FloatBuffer) b).duplicate();
            for (int i = 0; i < bytes / 4; i++) bb.putFloat(f.get());
        } else if (b instanceof ShortBuffer) {
            ShortBuffer s = ((ShortBuffer) b).duplicate();
            for (int i = 0; i < bytes / 2; i++) bb.putShort(s.get());
        } else {
            ByteBuffer s = ((ByteBuffer) b).duplicate();
            for (int i = 0; i < bytes; i++) bb.put(s.get());
        }
        return Base64.getEncoder().encodeToString(bb.array());
    }

    public static int glCreateShader(int t) { int id = next++; w("[\"createShader\"," + t + "," + id + "]"); return id; }
    public static void glShaderSource(int s, String src) { w("[\"shaderSource\"," + s + "," + q(src) + "]"); }
    public static void glCompileShader(int s) { w("[\"compileShader\"," + s + "]"); }
    public static void glGetShaderiv(int s, int p, int[] v, int o) { v[o] = 1; }
    public static String glGetShaderInfoLog(int s) { return ""; }
    public static int glCreateProgram() { int id = next++; w("[\"createProgram\"," + id + "]"); return id; }
    public static void glAttachShader(int p, int s) { w("[\"attachShader\"," + p + "," + s + "]"); }
    public static void glBindAttribLocation(int p, int i, String n) { w("[\"bindAttribLocation\"," + p + "," + i + "," + q(n) + "]"); }
    public static void glLinkProgram(int p) { w("[\"linkProgram\"," + p + "]"); }
    public static void glGetProgramiv(int p, int n, int[] v, int o) { v[o] = 1; }
    public static String glGetProgramInfoLog(int p) { return ""; }
    public static int glGetUniformLocation(int p, String n) { int id = next++; w("[\"uniformLocation\"," + p + "," + q(n) + "," + id + "]"); return id; }
    public static void glGenBuffers(int n, int[] ids, int o) { for (int i = 0; i < n; i++) { ids[o + i] = next++; w("[\"createBuffer\"," + ids[o + i] + "]"); } }
    public static void glDeleteBuffers(int n, int[] ids, int o) { for (int i = 0; i < n; i++) w("[\"deleteBuffer\"," + ids[o + i] + "]"); }
    public static void glBindBuffer(int t, int b) {
        if (t == GL_ARRAY_BUFFER) boundArray = b; else boundElem = b;
        w("[\"bindBuffer\"," + t + "," + b + "]");
    }
    public static void glBufferData(int t, int size, Buffer data, int usage) {
        if (t == GL_ELEMENT_ARRAY_BUFFER) {
            short[] s = new short[size / 2];
            ((ShortBuffer) data).duplicate().get(s);
            ibo.put(boundElem, s);
        }
        w("[\"bufferData\"," + t + "," + q(b64(data, size)) + "," + usage + "]");
    }
    public static void glGetIntegerv(int p, int[] v, int o) { v[o] = p == GL_STENCIL_BITS ? stencilBits : 0; }
    public static void glDepthFunc(int f) { w("[\"depthFunc\"," + f + "]"); }
    public static void glCullFace(int f) { w("[\"cullFace\"," + f + "]"); }
    public static void glFrontFace(int f) { w("[\"frontFace\"," + f + "]"); }
    public static void glBlendFunc(int a, int b) { w("[\"blendFunc\"," + a + "," + b + "]"); }
    public static void glUseProgram(int p) { w("[\"useProgram\"," + p + "]"); }
    public static void glEnableVertexAttribArray(int i) { w("[\"enableVertexAttribArray\"," + i + "]"); }
    public static void glDisableVertexAttribArray(int i) { w("[\"disableVertexAttribArray\"," + i + "]"); cPtr[i] = null; }
    public static void glGenTextures(int n, int[] ids, int o) { for (int i = 0; i < n; i++) { ids[o + i] = next++; w("[\"createTexture\"," + ids[o + i] + "]"); } }
    public static void glBindTexture(int t, int x) { w("[\"bindTexture\"," + t + "," + x + "]"); }
    public static void glPixelStorei(int p, int v) { w("[\"pixelStorei\"," + p + "," + v + "]"); }
    public static void glTexImage2D(int t, int l, int f, int ww, int h, int b, int fmt, int type, Buffer px) {
        w("[\"texImage2D\"," + t + "," + l + "," + f + "," + ww + "," + h + "," + b + "," + fmt + "," + type + "," + q(b64(px, ww * h * 4)) + "]");
    }
    public static void glGenerateMipmap(int t) { w("[\"generateMipmap\"," + t + "]"); }
    public static void glTexParameteri(int t, int p, int v) { w("[\"texParameteri\"," + t + "," + p + "," + v + "]"); }
    public static void glViewport(int x, int y, int ww, int h) { w("[\"viewport\"," + x + "," + y + "," + ww + "," + h + "]"); }
    public static void glDepthMask(boolean f) { w("[\"depthMask\"," + f + "]"); }
    public static void glClearColor(float r, float g, float b, float a) { w("[\"clearColor\"," + r + "," + g + "," + b + "," + a + "]"); }
    public static void glStencilMask(int m) { w("[\"stencilMask\"," + m + "]"); }
    public static void glClearStencil(int s) { w("[\"clearStencil\"," + s + "]"); }
    public static void glClear(int m) { if (logDraws) w("[\"clear\"," + m + "]"); }
    public static void glEnable(int c) { w("[\"enable\"," + c + "]"); }
    public static void glDisable(int c) { w("[\"disable\"," + c + "]"); }
    private static String fa(float[] v, int o, int n) {
        StringBuilder s = new StringBuilder("[");
        for (int i = 0; i < n; i++) { if (i > 0) s.append(','); s.append(v[o + i]); }
        return s.append(']').toString();
    }
    public static void glUniformMatrix4fv(int l, int c, boolean t, float[] v, int o) { w("[\"uniformMatrix4fv\"," + l + "," + t + "," + fa(v, o, 16) + "]"); }
    public static void glUniform1f(int l, float a) { w("[\"uniform1f\"," + l + "," + a + "]"); }
    public static void glUniform2f(int l, float a, float b) { w("[\"uniform2f\"," + l + "," + a + "," + b + "]"); }
    public static void glUniform3f(int l, float a, float b, float c) { w("[\"uniform3f\"," + l + "," + a + "," + b + "," + c + "]"); }
    public static void glUniform4f(int l, float a, float b, float c, float d) { w("[\"uniform4f\"," + l + "," + a + "," + b + "," + c + "," + d + "]"); }
    public static void glUniform1i(int l, int a) { w("[\"uniform1i\"," + l + "," + a + "]"); }
    public static void glVertexAttribPointer(int i, int size, int type, boolean n, int stride, int off) {
        cPtr[i] = null;
        w("[\"vertexAttribPointer\"," + i + "," + size + "," + type + "," + n + "," + stride + "," + off + "]");
    }
    public static void glVertexAttribPointer(int i, int size, int type, boolean n, int stride, Buffer ptr) {
        if (boundArray != 0) throw new IllegalStateException("ponteiro de cliente com VBO ligado");
        cPtr[i] = ptr;
        cPos[i] = ptr.position();
        cSize[i] = size;
        cStride[i] = stride;
    }
    public static void glDrawElements(int mode, int count, int type, int off) {
        if (!logDraws) return;
        boolean client = false;
        for (Buffer b : cPtr) if (b != null) client = true;
        if (client) {
            short[] idx = ibo.get(boundElem);
            int max = 0;
            for (int k = off / 2; k < off / 2 + count; k++) max = Math.max(max, idx[k] & 0xFFFF);
            for (int i = 0; i < cPtr.length; i++) {
                if (cPtr[i] == null) continue;
                FloatBuffer f = ((FloatBuffer) cPtr[i]).duplicate();
                f.position(cPos[i]);
                int floats = Math.min(f.remaining(), (max + 1) * cStride[i] / 4);
                w("[\"clientAttrib\"," + i + "," + cSize[i] + "," + cStride[i] + "," + q(b64(f, floats * 4)) + "]");
            }
        }
        w("[\"drawElements\"," + mode + "," + count + "," + type + "," + off + "]");
    }
    public static void glStencilFunc(int f, int r, int m) { w("[\"stencilFunc\"," + f + "," + r + "," + m + "]"); }
    public static void glStencilOp(int a, int b, int c) { w("[\"stencilOp\"," + a + "," + b + "," + c + "]"); }
    public static void glActiveTexture(int t) { w("[\"activeTexture\"," + t + "]"); }
}
