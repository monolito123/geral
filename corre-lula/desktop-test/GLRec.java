package com.monolito.correlula;

import android.opengl.GLES20;

/**
 * Roda o jogo com o GLBackend real (sobre o stub gravador de GLES20) e grava as chamadas
 * OpenGL do ultimo quadro, para reproduzir no WebGL (desktop-test/glreplay.js).
 * Uso: GLRec <arquivo.log> <cena: menu|corrida|noite|sombra0> [largura altura]
 */
public final class GLRec {
    public static void main(String[] a) throws Exception {
        String file = a[0], scene = a[1];
        int w = a.length > 2 ? Integer.parseInt(a[2]) : 540, h = a.length > 3 ? Integer.parseInt(a[3]) : 1170;
        GLES20.out = new java.io.BufferedWriter(new java.io.FileWriter(file), 1 << 20);
        GLES20.logDraws = false;
        if (scene.equals("sombra0")) GLES20.stencilBits = 0;
        Harness.MemStore st = new Harness.MemStore();
        st.put("tut", 1);
        st.put("bank", 500);
        Game game = new Game(st, new Harness.NoSound());
        GLBackend b = new GLBackend();
        b.init();
        game.surfaceCreated(b, new AwtPainter());
        game.surfaceChanged(w, h);
        Harness.game = game;
        for (int i = 0; i < 10; i++) game.frame(1f / 30f);
        if (!scene.equals("menu")) {
            game.input(Game.T_DOWN, 0.5f, (game.VH - 330 + 65) / game.VH);
            game.input(Game.T_UP, 0.5f, (game.VH - 330 + 65) / game.VH);
            for (int i = 0; i < 150; i++) {
                if (game.state == Game.PLAY) Harness.botSmart(game.world);
                game.frame(1f / 30f);
            }
            if (scene.equals("noite")) game.tod = 0.74f;
            if (scene.equals("sombra0") || scene.equals("corrida")) game.world.activate(World.PW_SHIELD);
            for (int i = 0; i < 20; i++) {
                if (game.state == Game.PLAY) Harness.botSmart(game.world);
                game.frame(1f / 30f);
            }
        }
        GLES20.logDraws = true;
        game.frame(1f / 60f);
        GLES20.out.close();
        System.out.println("gravado: " + file + " estado=" + game.state);
    }
}
