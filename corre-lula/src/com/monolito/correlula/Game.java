package com.monolito.correlula;

import java.util.Random;

/** Estados, camera, desenho, animacoes, particulas, missoes e interface. Independente de Android. */
final class Game implements World.Listener {
    interface Store {
        int get(String k, int def);
        void put(String k, int v);
    }

    interface Sound {
        void play(int id, float vol, float rate);
        void setMuted(boolean muted);
        void setMusic(boolean on);
    }

    static final int MENU = 0, PLAY = 1, PAUSE = 2, OVER = 3, SHOP = 4, COUNT = 5, MISSIONS = 6;
    static final int T_DOWN = 0, T_MOVE = 1, T_UP = 2, T_BACK = 3, T_KEY = 4;

    final Store store;
    final Sound sound;
    Gfx g;
    final Font font = new Font();
    private boolean fontBuilt;
    Batch batch;
    final Models models = new Models();
    final MeshBuilder mb = new MeshBuilder();
    final Scenery scenery = new Scenery();
    final World world = new World();
    final Gfx.Env env = new Gfx.Env();
    int tex;
    int sw = 1, sh = 1;
    float VW = 720f, VH = 1280f;

    int state = MENU;
    float stateT, time, fadeA;
    private final Random rnd = new Random();

    // persistencia
    int best, bank, skin, skinsOwned, banked, mlvl = 1;
    final int[] lv = new int[World.NPOW];
    boolean muted, tutorialPending, newRecord;
    private int menuSub, shopTab;

    // missoes
    static final int M_COINS = 0, M_DIST = 1, M_JUMP = 2, M_SLIDE = 3, M_POW = 4, M_BUS = 5, M_NEAR = 6,
            M_TRAMP = 7, M_SCORE = 8, M_CAR = 9, M_WORD = 10, M_BOX = 11, NMIS = 12;
    final int[] mType = new int[3], mTarget = new int[3], mProg = new int[3];
    final boolean[] mDone = new boolean[3];

    // camera
    private final float[] proj = new float[16], view = new float[16], vp = new float[16], ui = new float[16];
    private final float[] m0 = new float[16], m1 = new float[16], m2 = new float[16], m3 = new float[16], rz = new float[16];
    private float ex = 1f, ey = 1.7f, ez = 4.3f, cx, cy = 1.2f, cz;
    private float camLX, camGround, camDuck, introT, shakeT, fov = 60f, camRoll;
    private float lulaYaw = (float) Math.PI;
    static float CAM_Y = 3.6f, CAM_Z = 4.6f, CAM_TY = -3.0f, CAM_TZ = -12f, HFOV = 60f;

    // ciclo dia/noite
    float tod = 0.08f;
    private float starA, sunVis;
    private final float[] skyTop = new float[3], skyHor = new float[3];
    static final float CYCLE = 210f;

    // interface imediata
    private boolean tapPending;
    private float tapX, tapY;
    private float gx, gy, ptrX, ptrY;
    private boolean down, swiped;

    // fila de entrada (thread da UI -> thread GL)
    private final int[] qt = new int[128];
    private final float[] qx = new float[128], qy = new float[128];
    private int qn;

    // avisos (substituem os baloes de fala: ficam no alto, sem cobrir a pista)
    private final String[] toastText = new String[3];
    private final float[] toastT = new float[3];
    private final int[] toastCol = new int[3];
    private final char[] toastIcon = new char[3];
    private float overDelay;
    private boolean overSoundPlayed;
    private String overTitle = "";
    private float reviveT, gestureT, trampT, trampG = -1e9f, hintCool;
    private float lastNearToast = -9f, lastRebase;
    private boolean letterFlash;
    private final boolean[] letterGot = new boolean[4];

    // particulas do mundo (ancoradas na distancia g)
    private static final int NP = 420;
    private final float[] pX = new float[NP], pY = new float[NP], pG = new float[NP], pVX = new float[NP], pVY = new float[NP],
            pVG = new float[NP], pT = new float[NP], pL = new float[NP], pS0 = new float[NP], pS1 = new float[NP], pGr = new float[NP], pRot = new float[NP];
    private final int[] pC = new int[NP];
    private final char[] pI = new char[NP];
    private final boolean[] pAdd = new boolean[NP];
    private int pNext;
    // confete na tela
    private static final int NC = 120;
    private final float[] cfX = new float[NC], cfY = new float[NC], cfVX = new float[NC], cfVY = new float[NC], cfR = new float[NC], cfT = new float[NC];
    private final int[] cfC = new int[NC];
    private float dustT, smokeT;
    // estrelas do ceu
    private final float[] starDir = new float[60 * 3];

    private final StringBuilder sb = new StringBuilder(48);

    static final int[] POW_COL = {0xE53935, 0x3B82F6, 0x16A34A, 0xF2B705, 0x38BDF8};
    static final char[] POW_ICON = {Font.MAGNET, Font.PLANE, Font.SHOE, Font.MULT, Font.SHIELD};
    static final float[] POW_BASE = {10f, 8f, 10f, 12f, 20f};
    static final String LULA = "LULA";

    Game(Store store, Sound sound) {
        this.store = store;
        this.sound = sound;
        world.listener = this;
        best = store.get("best", 0);
        bank = store.get("bank", 0);
        skin = store.get("skin", 0);
        skinsOwned = store.get("skins", 1) | 1;
        if (skin < 0 || skin >= Models.NSKIN || (skinsOwned & (1 << skin)) == 0) skin = 0;
        for (int i = 0; i < World.NPOW; i++) lv[i] = store.get("lv" + i, 0);
        muted = store.get("mute", 0) == 1;
        tutorialPending = store.get("tut", 0) == 0;
        mlvl = Math.max(1, Math.min(30, store.get("mlvl", 1)));
        loadMissions();
        sound.setMuted(muted);
        Random sr = new Random(42);
        for (int i = 0; i < 60; i++) {
            double az = sr.nextDouble() * Math.PI * 2, el = 0.12 + sr.nextDouble() * 1.2;
            starDir[i * 3] = (float) (Math.cos(el) * Math.sin(az));
            starDir[i * 3 + 1] = (float) Math.sin(el);
            starDir[i * 3 + 2] = (float) (-Math.cos(el) * Math.cos(az));
        }
        enterMenu();
    }

    // ================================================================ ciclo de vida GL
    void surfaceCreated(Gfx gfx, Font.Painter painter) {
        g = gfx;
        if (!fontBuilt) {
            font.build(painter);
            fontBuilt = true;
        }
        tex = g.createTexture(font.pixels, font.aw, font.ah);
        batch = new Batch(g, font);
        models.build(g, mb);
        scenery.invalidate(g, true);
    }

    void surfaceChanged(int w, int h) {
        sw = Math.max(1, w);
        sh = Math.max(1, h);
        VW = 720f;
        VH = VW * sh / sw;
        g.viewport(sw, sh);
    }

    // ================================================================ entrada
    synchronized void input(int type, float nx, float ny) {
        if (qn < qt.length) {
            qt[qn] = type;
            qx[qn] = nx;
            qy[qn] = ny;
            qn++;
        }
    }

    void pauseFromSystem() {
        input(T_KEY, 99, 0);
    }

    private final int[] lt = new int[128];
    private final float[] lx = new float[128], ly = new float[128];

    private void processInput() {
        int n;
        synchronized (this) {
            n = qn;
            System.arraycopy(qt, 0, lt, 0, n);
            System.arraycopy(qx, 0, lx, 0, n);
            System.arraycopy(qy, 0, ly, 0, n);
            qn = 0;
        }
        for (int i = 0; i < n; i++) {
            float x = lx[i] * VW, y = ly[i] * VH;
            switch (lt[i]) {
                case T_DOWN:
                    down = true;
                    swiped = false;
                    gx = x;
                    gy = y;
                    ptrX = x;
                    ptrY = y;
                    break;
                case T_MOVE:
                    ptrX = x;
                    ptrY = y;
                    if (down && !swiped) checkSwipe(x, y);
                    break;
                case T_UP:
                    if (down && !swiped) checkSwipe(x, y);
                    if (down && !swiped) {
                        tapPending = true;
                        tapX = x;
                        tapY = y;
                    }
                    down = false;
                    break;
                case T_BACK:
                    back();
                    break;
                case T_KEY: {
                    int k = (int) lx[i];
                    if (k == 99) {
                        if (state == PLAY || state == COUNT) setState(PAUSE);
                    } else if (k == 50) {
                        if (state == MENU) startRun();
                        else if (state == PAUSE) resume();
                        else if (state == OVER && overDelay <= 0) restart();
                        else if (state == PLAY) world.swipe(World.SW_UP);
                    } else if (state == PLAY) {
                        world.swipe(k);
                    }
                    break;
                }
                default:
                    break;
            }
        }
    }

    private void checkSwipe(float x, float y) {
        float dx = x - gx, dy = y - gy;
        float th = 30f;
        if (dx * dx + dy * dy < th * th) return;
        swiped = true;
        int dir = Math.abs(dx) > Math.abs(dy) ? (dx < 0 ? World.SW_LEFT : World.SW_RIGHT) : (dy < 0 ? World.SW_UP : World.SW_DOWN);
        if (state == PLAY) world.swipe(dir);
    }

    private void back() {
        switch (state) {
            case PLAY:
            case COUNT:
                setState(PAUSE);
                break;
            case PAUSE:
                resume();
                break;
            case SHOP:
            case MISSIONS:
                setState(MENU);
                break;
            case OVER:
                if (overDelay <= 0) finishOver(true);
                break;
            default:
                if (exitHook != null) exitHook.run();
                break;
        }
    }

    Runnable exitHook;

    // ================================================================ estados
    private void setState(int s) {
        state = s;
        stateT = 0;
    }

    private void applyUpgrades() {
        for (int i = 0; i < World.NPOW; i++) world.powDur[i] = POW_BASE[i] + lv[i] * (i == World.PW_SHIELD ? 3f : 1.5f);
        world.baseMult = mlvl;
    }

    private void enterMenu() {
        long seed = rnd.nextLong();
        world.reset(seed, tutorialPending);
        applyUpgrades();
        world.pregen();
        if (g != null) scenery.invalidate(g, false);
        scenery.seed = seed;
        menuSub = rnd.nextInt(Memes.MENU_SUB.length);
        lulaYaw = (float) Math.PI;
        for (int i = 0; i < 3; i++) toastT[i] = 0;
        for (int i = 0; i < NP; i++) pT[i] = 0;
        for (int i = 0; i < 4; i++) letterGot[i] = false;
        tod = 0.08f;
        setState(MENU);
        sound.setMusic(true);
    }

    private void startRun() {
        introT = 0.8f;
        banked = 0;
        newRecord = false;
        world.started = true;
        tod = 0.04f;
        setState(PLAY);
        sound.play(Synth.CLICK, 0.6f, 1f);
        toast(pick(Memes.START).replace('\n', ' '), 0xFFFFD60A, Font.STAR);
        gestureT = 1.2f;
    }

    private void restart() {
        finishOver(false);
        fadeA = 1f;
        startRun();
    }

    private void resume() {
        setState(COUNT);
    }

    private void finishOver(boolean toMenu) {
        commitRun();
        if (tutorialPending) {
            tutorialPending = false;
            store.put("tut", 1);
        }
        enterMenu();
        fadeA = 1f;
        if (!toMenu) {
            ex = 0; ey = CAM_Y; ez = CAM_Z; cx = 0; cy = CAM_Y + CAM_TY; cz = CAM_TZ;
            lulaYaw = 0;
        }
    }

    private void commitRun() {
        int add = world.coinsRun - banked;
        if (add > 0) {
            bank += add;
            banked = world.coinsRun;
            store.put("bank", bank);
        }
        int sc = (int) world.score;
        if (sc > best) {
            best = sc;
            store.put("best", best);
        }
        saveMissions();
    }

    private static String pick(String[] a) {
        return a[(int) (Math.random() * a.length)];
    }

    void toast(String s, int col, char icon) {
        if (s == null) return;
        // empurra os antigos para baixo
        for (int i = 2; i > 0; i--) {
            toastText[i] = toastText[i - 1];
            toastT[i] = toastT[i - 1];
            toastCol[i] = toastCol[i - 1];
            toastIcon[i] = toastIcon[i - 1];
        }
        toastText[0] = s;
        toastT[0] = 2.3f;
        toastCol[0] = col;
        toastIcon[0] = icon;
    }

    // ================================================================ missoes
    private void loadMissions() {
        boolean ok = true;
        for (int i = 0; i < 3; i++) {
            mType[i] = store.get("mt" + i, -1);
            mTarget[i] = store.get("mg" + i, 0);
            mProg[i] = store.get("mp" + i, 0);
            mDone[i] = store.get("md" + i, 0) == 1;
            if (mType[i] < 0 || mType[i] >= NMIS || mTarget[i] <= 0) ok = false;
        }
        if (!ok) newMissions();
    }

    private void saveMissions() {
        store.put("mlvl", mlvl);
        for (int i = 0; i < 3; i++) {
            store.put("mt" + i, mType[i]);
            store.put("mg" + i, mTarget[i]);
            store.put("mp" + i, mProg[i]);
            store.put("md" + i, mDone[i] ? 1 : 0);
        }
    }

    private int missionTarget(int t, int L) {
        switch (t) {
            case M_COINS: return Math.min(600, 50 + 25 * L);
            case M_DIST: return Math.min(8000, 500 + 300 * L);
            case M_JUMP: return 15 + 6 * L;
            case M_SLIDE: return 12 + 5 * L;
            case M_POW: return 3 + L;
            case M_BUS: return 3 + L;
            case M_NEAR: return 3 + L;
            case M_TRAMP: return 2 + L / 2;
            case M_SCORE: return Math.min(60000, 2000 + 1800 * L);
            case M_CAR: return 3 + L;
            case M_WORD: return 1 + L / 4;
            default: return 1 + L / 3;
        }
    }

    private void newMissions() {
        int L = mlvl - 1;
        for (int i = 0; i < 3; i++) {
            int t;
            boolean dup;
            do {
                t = rnd.nextInt(NMIS);
                dup = false;
                for (int k = 0; k < i; k++) if (mType[k] == t) dup = true;
            } while (dup);
            mType[i] = t;
            mTarget[i] = missionTarget(t, L);
            mProg[i] = 0;
            mDone[i] = false;
        }
        saveMissions();
    }

    private static boolean perRun(int t) {
        return t == M_COINS || t == M_DIST || t == M_SCORE;
    }

    private void missionAdd(int type, int amount) {
        for (int i = 0; i < 3; i++) {
            if (mDone[i] || mType[i] != type) continue;
            mProg[i] += amount;
            if (mProg[i] >= mTarget[i]) completeMission(i);
        }
    }

    private void missionRunCheck() {
        World w = world;
        for (int i = 0; i < 3; i++) {
            if (mDone[i] || !perRun(mType[i])) continue;
            int v = mType[i] == M_COINS ? w.coinsRun : (mType[i] == M_DIST ? (int) w.dist : (int) w.score);
            mProg[i] = Math.max(0, v);
            if (v >= mTarget[i]) completeMission(i);
        }
    }

    private void completeMission(int i) {
        mDone[i] = true;
        mProg[i] = mTarget[i];
        sound.play(Synth.FANFARE, 0.7f, 1f);
        toast("MISSÃO CUMPRIDA!", 0xFF7CFC8A, Font.TARGET);
        confetti(40);
        if (mDone[0] && mDone[1] && mDone[2]) {
            if (mlvl < 30) mlvl++;
            world.baseMult = mlvl;
            toast("MULTIPLICADOR x" + mlvl + "!", 0xFFFFD60A, Font.STAR);
            confetti(70);
            newMissions();
        }
        saveMissions();
    }

    String missionText(int i) {
        String f = Memes.MISSION_FMT[mType[i]];
        int p = f.indexOf("%d");
        return p < 0 ? f : f.substring(0, p) + mTarget[i] + f.substring(p + 2);
    }

    // ================================================================ eventos do mundo
    @Override
    public void onEvent(int ev, int arg) {
        World w = world;
        float P = w.P;
        switch (ev) {
            case World.EV_COIN:
                sound.play(Synth.COIN, 0.5f, 1f + Math.min(arg % 20, 10) * 0.012f);
                burst(w.px, w.py + 1f, P - 0.5f, 3, Font.SPARK, 0xFFFFE08A, true, 2.5f, 0.35f, 0.5f, 0.1f);
                break;
            case World.EV_GOLD:
                sound.play(Synth.LETTER, 0.5f, 1.2f);
                burst(w.px, w.py + 1f, P - 0.5f, 10, Font.SPARK, 0xFFFFD34D, true, 4f, 0.5f, 0.7f, 0.1f);
                toast("PICANHA DE OURO! +5", 0xFFFFD34D, Font.GOLD);
                break;
            case World.EV_JUMP:
                sound.play(Synth.JUMP, 0.55f, 1f);
                dust(w.px, w.surf, P, 4);
                missionAdd(M_JUMP, 1);
                break;
            case World.EV_SUPERJUMP:
                sound.play(Synth.SUPERJUMP, 0.6f, 1f);
                dust(w.px, w.surf, P, 6);
                missionAdd(M_JUMP, 1);
                break;
            case World.EV_SLIDE:
                sound.play(Synth.SLIDE, 0.6f, 1f);
                dust(w.px, w.surf, P, 5);
                missionAdd(M_SLIDE, 1);
                break;
            case World.EV_LANE: sound.play(Synth.LANE, 0.35f, 1f); break;
            case World.EV_LAND:
                sound.play(Synth.LAND, 0.5f, 1f);
                dust(w.px, w.surf, P, 8);
                break;
            case World.EV_BUMP: sound.play(Synth.LAND, 0.4f, 1.4f); shakeT = 0.12f; break;
            case World.EV_ONBUS:
                missionAdd(M_BUS, 1);
                break;
            case World.EV_ONCAR:
                missionAdd(M_CAR, 1);
                if (Math.random() < 0.35) toast(pick(Memes.CAR), 0xFF93C5FD, Font.STAR);
                break;
            case World.EV_STUMBLE:
                sound.play(Synth.STUMBLE, 0.8f, 1f);
                sound.play(Synth.QUACK, 0.7f, 1f);
                shakeT = 0.3f;
                dust(w.px, w.py, P, 8);
                toast(pick(Memes.STUMBLE).replace('\n', ' ').toUpperCase(), 0xFFFFB4A2, Font.DUCK);
                break;
            case World.EV_CRASH:
                sound.play(Synth.CRASH, 0.9f, 1f);
                shakeT = 0.55f;
                dust(w.px, w.py + 0.5f, P - 0.5f, 18);
                burst(w.px, w.py + 1.2f, P - 0.6f, 12, Font.STAR, 0xFFFFE08A, true, 5f, 0.6f, 0.5f, 0.2f);
                onDeath();
                break;
            case World.EV_CAUGHT:
                sound.play(Synth.STUMBLE, 0.8f, 1f);
                sound.play(Synth.QUACK, 0.9f, 0.9f);
                shakeT = 0.4f;
                onDeath();
                break;
            case World.EV_POWER:
                sound.play(arg == World.PW_SHIELD ? Synth.SHIELD : Synth.POWER, 0.7f, 1f);
                toast(Memes.POW_NAME[arg] + ": " + Memes.POW_SAY[arg], 0xFF000000 | POW_COL[arg], POW_ICON[arg]);
                burst(w.px, w.py + 1f, P - 0.5f, 18, Font.STAR, 0xFF000000 | POW_COL[arg], true, 5f, 0.7f, 0.6f, 0.15f);
                missionAdd(M_POW, 1);
                gestureT = 1.3f;
                break;
            case World.EV_POWER_END:
                sound.play(Synth.LAND, 0.4f, 0.7f);
                break;
            case World.EV_SHIELD_BREAK:
                sound.play(Synth.BREAK, 0.9f, 1f);
                shakeT = 0.3f;
                burst(w.px, w.py + 1f, P + 0.6f, 22, Font.SPARK, 0xFF7FD4FF, true, 4.5f, 0.6f, 0.45f, 0.15f);
                burst(w.px, w.py + 1f, P + 0.6f, 1, Font.RING, 0xFF7FD4FF, true, 0f, 0.4f, 1f, 4.5f);
                toast(pick(Memes.SHIELD_BREAK), 0xFF7FD4FF, Font.SHIELD);
                break;
            case World.EV_TRAMP:
                sound.play(Synth.BOING, 0.8f, 1f);
                trampT = time;
                trampG = P;
                burst(w.px, 0.5f, P - 0.4f, 1, Font.RING, 0xFFFFFFFF, true, 0f, 0.4f, 0.8f, 4f);
                dust(w.px, 0.3f, P, 6);
                if (Math.random() < 0.5) toast(pick(Memes.TRAMP), 0xFF93C5FD, Font.UP);
                missionAdd(M_TRAMP, 1);
                break;
            case World.EV_LETTER:
                sound.play(Synth.LETTER, 0.7f, 1f + arg * 0.12f);
                if (arg == w.nextLetter - 1 || (w.nextLetter == 0 && arg == 3)) letterGot[arg] = true;
                burst(w.px, w.py + 1.2f, P - 0.5f, 12, Font.SPARK, 0xFFFFD60A, true, 4f, 0.6f, 0.6f, 0.15f);
                break;
            case World.EV_WORD:
                sound.play(Synth.FANFARE, 0.8f, 1f);
                bank += 200;
                store.put("bank", bank);
                w.powT[World.PW_MULT] = Math.max(w.powT[World.PW_MULT], 10f);
                toast("L-U-L-A COMPLETO! +200", 0xFFFFD60A, Font.PICANHA);
                confetti(60);
                gestureT = 1.6f;
                for (int i = 0; i < 4; i++) letterGot[i] = false;
                missionAdd(M_WORD, 1);
                break;
            case World.EV_BOX:
                sound.play(Synth.BOX, 0.8f, 1f);
                bank += arg;
                store.put("bank", bank);
                toast("CESTA BÁSICA: +" + arg + " PICANHAS", 0xFFFFB020, Font.BASKET);
                burst(w.px, w.py + 1.2f, P - 0.5f, 22, Font.PICANHA, 0xFFFFFFFF, false, 5f, 0.9f, 0.45f, 0.1f);
                missionAdd(M_BOX, 1);
                break;
            case World.EV_NEAR:
                sound.play(Synth.NEAR, 0.6f, 1f);
                w.score += 100 * w.mult();
                if (time - lastNearToast > 1.2f) {
                    toast(pick(Memes.NEAR) + " +" + (int) (100 * w.mult()), 0xFFFFFFFF, Font.BOLT);
                    lastNearToast = time;
                }
                missionAdd(M_NEAR, 1);
                break;
            case World.EV_HORN:
                sound.play(Synth.HORN, 0.55f, 1f);
                break;
            case World.EV_MILESTONE: {
                sound.play(Synth.MILESTONE, 0.7f, 1f);
                String m = Memes.meta(arg);
                toast(m != null ? m : arg + " METROS!", 0xFF7CFC8A, Font.STAR);
                if (m != null) confetti(40);
                break;
            }
            case World.EV_COINS100:
                toast(arg + " PICANHAS!", 0xFFFFB4A2, Font.PICANHA);
                break;
            default:
                break;
        }
    }

    private void onDeath() {
        int sc = (int) world.score;
        if (sc > best && sc > 300) newRecord = true;
        missionRunCheck();
        commitRun();
        overDelay = 1.3f;
        overSoundPlayed = false;
        overTitle = world.cause == World.CAUSE_CAUGHT ? pick(Memes.CAUGHT_TITLE) : pick(Memes.CRASH_TITLE);
        reviveT = 6f;
        setState(OVER);
    }

    // ================================================================ particulas
    private int newParticle() {
        for (int k = 0; k < NP; k++) {
            int i = (pNext + k) % NP;
            if (pT[i] <= 0) { pNext = i + 1; return i; }
        }
        pNext = (pNext + 1) % NP;
        return pNext;
    }

    private void particle(float x, float y, float g, float vx, float vy, float vg, float life, float s0, float s1,
                          int col, char icon, boolean add, float grav) {
        int i = newParticle();
        pX[i] = x; pY[i] = y; pG[i] = g;
        pVX[i] = vx; pVY[i] = vy; pVG[i] = vg;
        pT[i] = life; pL[i] = life;
        pS0[i] = s0; pS1[i] = s1;
        pC[i] = col; pI[i] = icon; pAdd[i] = add; pGr[i] = grav;
        pRot[i] = rnd.nextFloat() * 6.28f;
    }

    private void burst(float x, float y, float g, int n, char icon, int col, boolean add, float spd, float life, float s0, float s1) {
        for (int k = 0; k < n; k++) {
            float a = rnd.nextFloat() * 6.283f, b = rnd.nextFloat() * 2f - 1f;
            float r = (float) Math.sqrt(1 - b * b);
            float v = spd * (0.5f + rnd.nextFloat() * 0.5f);
            particle(x, y, g, (float) Math.cos(a) * r * v, b * v + spd * 0.3f, (float) Math.sin(a) * r * v,
                    life * (0.7f + rnd.nextFloat() * 0.5f), s0, s1, col, icon, add, spd > 3 ? 6f : 0f);
        }
    }

    private void dust(float x, float y, float g, int n) {
        int col = env.night > 0.5f ? 0x55707080 : 0x66C9BFA8;
        for (int k = 0; k < n; k++) {
            float a = rnd.nextFloat() * 6.283f;
            particle(x + (float) Math.cos(a) * 0.3f, y + 0.1f, g + (float) Math.sin(a) * 0.3f,
                    (float) Math.cos(a) * 1.6f, 0.5f + rnd.nextFloat() * 0.8f, (float) Math.sin(a) * 1.6f - world.speed * 0.1f,
                    0.45f + rnd.nextFloat() * 0.25f, 0.35f, 1.1f, col, Font.SOFT, false, -0.5f);
        }
    }

    private void confetti(int n) {
        int[] cols = {0xFFFFD60A, 0xFF16A34A, 0xFFD62828, 0xFF2563EB, 0xFFFFFFFF, 0xFFF97316};
        for (int k = 0; k < n; k++) {
            int i = -1;
            for (int j = 0; j < NC; j++) if (cfT[j] <= 0) { i = j; break; }
            if (i < 0) return;
            cfX[i] = rnd.nextFloat() * VW;
            cfY[i] = -20f - rnd.nextFloat() * 200f;
            cfVX[i] = (rnd.nextFloat() - 0.5f) * 160f;
            cfVY[i] = 240f + rnd.nextFloat() * 260f;
            cfR[i] = rnd.nextFloat() * 6.28f;
            cfT[i] = 2.2f + rnd.nextFloat();
            cfC[i] = cols[rnd.nextInt(cols.length)];
        }
    }

    private void updateParticles(float dt) {
        if (world.rebase != lastRebase) {
            float d = world.rebase - lastRebase;
            for (int i = 0; i < NP; i++) pG[i] -= d;
            lastRebase = world.rebase;
        }
        for (int i = 0; i < NP; i++) {
            if (pT[i] <= 0) continue;
            pT[i] -= dt;
            pX[i] += pVX[i] * dt;
            pY[i] += pVY[i] * dt;
            pG[i] += pVG[i] * dt;
            pVY[i] -= pGr[i] * dt;
            pVX[i] *= (1f - Math.min(1f, dt * 1.5f));
            pVG[i] *= (1f - Math.min(1f, dt * 1.5f));
            pRot[i] += dt * 3f;
        }
        for (int i = 0; i < NC; i++) {
            if (cfT[i] <= 0) continue;
            cfT[i] -= dt;
            cfX[i] += cfVX[i] * dt + (float) Math.sin(time * 3 + i) * 30f * dt;
            cfY[i] += cfVY[i] * dt;
            cfR[i] += dt * 5f;
        }
        World w = world;
        // poeira dos pes
        if (state == PLAY && w.alive && w.grounded && !w.jet()) {
            dustT -= dt;
            if (dustT <= 0) {
                dustT = 0.07f;
                particle(w.px + (rnd.nextFloat() - 0.5f) * 0.4f, w.surf + 0.05f, w.P - 0.2f, (rnd.nextFloat() - 0.5f) * 0.6f,
                        0.4f, -w.speed * 0.15f, 0.4f, 0.25f, 0.75f, env.night > 0.5f ? 0x30707080 : 0x40C9BFA8, Font.SOFT, false, 0f);
            }
        }
        // rastro do AeroLula
        if (state == PLAY && w.jet() && w.alive) {
            for (int s = -1; s <= 1; s += 2) {
                particle(w.px + s * 1.22f, w.py - 0.85f, w.P - 0.5f, 0f, 0f, -w.speed * 0.6f, 0.6f, 0.3f, 1.0f,
                        0x80FFFFFF, Font.SOFT, false, 0f);
            }
        }
        // fumaca das barracas de churrasco
        smokeT -= dt;
        if (smokeT <= 0) {
            smokeT = 0.18f;
            double absP = w.P + (double) w.rebase;
            int a = Scenery.first(absP), b = Scenery.last(absP);
            for (int i = a; i <= b; i++) {
                Scenery.Chunk c = scenery.get(i);
                if (c.idx != i) continue;
                for (int k = 0; k < c.ns; k++) {
                    float gw = (float) (i * (double) Scenery.CH - w.rebase) + c.ss[k];
                    particle(c.sx[k] + (rnd.nextFloat() - 0.5f) * 0.4f, c.sy[k], gw, 0.2f, 0.9f, 0f, 2.2f, 0.5f, 1.8f,
                            0x50B0B0B0, Font.SOFT, false, -0.2f);
                }
            }
        }
    }

    // ================================================================ quadro
    void frame(float dt) {
        if (dt > 0.1f) dt = 0.1f;
        time += dt;
        stateT += dt;
        processInput();
        update(dt);
        render(dt);
        tapPending = false;
    }

    private void update(float dt) {
        switch (state) {
            case PLAY:
                world.update(dt);
                if (introT > 0) introT -= dt;
                tod += dt / CYCLE;
                if (tod >= 1f) tod -= 1f;
                missionRunCheck();
                break;
            case COUNT:
                if (stateT >= 3f) setState(PLAY);
                break;
            case OVER:
                world.update(dt);
                if (overDelay > 0) {
                    overDelay -= dt;
                    if (overDelay <= 0.4f && !overSoundPlayed) {
                        overSoundPlayed = true;
                        sound.play(Synth.GAMEOVER, 0.7f, 1f);
                        if (newRecord) confetti(90);
                    }
                } else if (reviveT > 0) {
                    reviveT -= dt;
                }
                break;
            default:
                break;
        }
        for (int i = 0; i < 3; i++) if (toastT[i] > 0) toastT[i] -= dt;
        if (shakeT > 0) shakeT -= dt;
        if (gestureT > 0) gestureT -= dt;
        if (fadeA > 0) fadeA = Math.max(0f, fadeA - dt * 3f);
        updateParticles(dt);
        float target = (state == MENU || state == SHOP || state == MISSIONS) ? (float) Math.PI : 0f;
        lulaYaw += (target - lulaYaw) * Math.min(1f, dt * 9f);
    }

    // ================================================================ dia e noite
    // chaves: t, topo rgb, horizonte rgb, sol rgb, ceu amb rgb, chao amb rgb, elevacao, azimute, noite, sombra, estrelas
    private static final float[][] KEYS = {
            {0.00f, .23f, .51f, .84f, .81f, .89f, .97f, .95f, .91f, .82f, .50f, .56f, .66f, .34f, .31f, .27f, 58f, -140f, 0f, .38f, 0f},
            {0.40f, .23f, .51f, .84f, .81f, .89f, .97f, .95f, .91f, .82f, .50f, .56f, .66f, .34f, .31f, .27f, 50f, -100f, 0f, .38f, 0f},
            {0.50f, .22f, .31f, .56f, .97f, .64f, .36f, 1.0f, .62f, .32f, .46f, .40f, .50f, .32f, .24f, .20f, 9f, -28f, 0.08f, .32f, 0f},
            {0.58f, .12f, .16f, .35f, .54f, .35f, .48f, .70f, .36f, .30f, .30f, .26f, .40f, .18f, .14f, .16f, 2f, -15f, 0.6f, .14f, .35f},
            {0.66f, .02f, .04f, .11f, .08f, .13f, .27f, .21f, .25f, .36f, .16f, .20f, .34f, .08f, .08f, .12f, 45f, 140f, 1f, .16f, 1f},
            {0.88f, .02f, .04f, .11f, .08f, .13f, .27f, .21f, .25f, .36f, .16f, .20f, .34f, .08f, .08f, .12f, 45f, 160f, 1f, .16f, 1f},
            {0.95f, .24f, .31f, .57f, .96f, .71f, .64f, .85f, .62f, .52f, .40f, .38f, .50f, .26f, .22f, .22f, 7f, -160f, 0.25f, .22f, .2f},
            {1.00f, .23f, .51f, .84f, .81f, .89f, .97f, .95f, .91f, .82f, .50f, .56f, .66f, .34f, .31f, .27f, 58f, -140f, 0f, .38f, 0f},
    };
    private final float[] kv = new float[21];

    private void computeEnv() {
        float t = tod;
        int k = 0;
        while (k < KEYS.length - 2 && t > KEYS[k + 1][0]) k++;
        float[] a = KEYS[k], b = KEYS[k + 1];
        float f = (t - a[0]) / Math.max(1e-4f, b[0] - a[0]);
        f = f * f * (3 - 2 * f);
        for (int i = 1; i < 21; i++) kv[i] = a[i] + (b[i] - a[i]) * f;
        skyTop[0] = kv[1]; skyTop[1] = kv[2]; skyTop[2] = kv[3];
        skyHor[0] = kv[4]; skyHor[1] = kv[5]; skyHor[2] = kv[6];
        Gfx.Env e = env;
        e.sunCol[0] = kv[7]; e.sunCol[1] = kv[8]; e.sunCol[2] = kv[9];
        e.skyAmb[0] = kv[10]; e.skyAmb[1] = kv[11]; e.skyAmb[2] = kv[12];
        e.gndAmb[0] = kv[13]; e.gndAmb[1] = kv[14]; e.gndAmb[2] = kv[15];
        // direcao da luz: interpola vetores (evita volta errada no azimute)
        float[] la = dirOf(a[16], a[17]), lb = dirOf(b[16], b[17]);
        float dx = la[0] + (lb[0] - la[0]) * f, dy = la[1] + (lb[1] - la[1]) * f, dz = la[2] + (lb[2] - la[2]) * f;
        float l = (float) Math.sqrt(dx * dx + dy * dy + dz * dz);
        e.sunDir[0] = dx / l; e.sunDir[1] = dy / l; e.sunDir[2] = dz / l;
        e.night = kv[18];
        e.shadowA = kv[19];
        starA = kv[20];
        e.fogCol[0] = skyHor[0]; e.fogCol[1] = skyHor[1]; e.fogCol[2] = skyHor[2];
        e.fogStart = 45f - 15f * e.night;
        e.fogEnd = 140f - 20f * e.night;
        e.glowCol[0] = 1f; e.glowCol[1] = 0.82f; e.glowCol[2] = 0.48f;
        sunVis = e.night < 0.5f ? 1f - e.night * 2f : (e.night - 0.5f) * 2f;
    }

    private final float[] dtmp = new float[3];

    private float[] dirOf(float elev, float az) {
        double el = Math.toRadians(elev), a = Math.toRadians(az);
        dtmp[0] = (float) (Math.cos(el) * Math.sin(a));
        dtmp[1] = (float) Math.sin(el);
        dtmp[2] = (float) (-Math.cos(el) * Math.cos(a));
        return new float[]{dtmp[0], dtmp[1], dtmp[2]};
    }

    private static int rgb(float r, float g, float b, float a) {
        return ((int) (Math.max(0, Math.min(1, a)) * 255) << 24) | ((int) (Math.max(0, Math.min(1, r)) * 255) << 16)
                | ((int) (Math.max(0, Math.min(1, g)) * 255) << 8) | (int) (Math.max(0, Math.min(1, b)) * 255);
    }

    // ================================================================ camera
    private void camera(float dt) {
        World w = world;
        float dex, dey, dez, dcx, dcy, dcz;
        camLX += (w.px * 0.82f - camLX) * Math.min(1f, dt * 9f);
        float gl = w.jet() ? w.py - 0.4f : Math.min(w.surf, w.py);
        camGround += (gl - camGround) * Math.min(1f, dt * 4f);
        float air = Math.max(0f, w.py - gl);
        boolean menuLike = state == MENU || state == SHOP || state == MISSIONS;
        if (menuLike) {
            if (state == MENU) { dex = 0.9f; dey = 1.75f; dez = 4.3f; dcx = 0.1f; dcy = 1.25f; dcz = 0f; }
            else { dex = 0.4f; dey = 1.3f; dez = 6.5f; dcx = 0f; dcy = -3.6f; dcz = 0f; }
        } else if (state == OVER && overDelay < 1.0f) {
            dex = w.px + 2.0f; dey = w.py + 2.4f; dez = -5.2f; dcx = w.px; dcy = w.py + 0.7f; dcz = 0.8f;
        } else {
            float duckF = World.clamp((9f - w.duckD) / 6f, 0f, 1f);
            if (!w.alive) duckF = 0f;
            camDuck += (duckF - camDuck) * Math.min(1f, dt * 3f);
            dex = camLX; dey = CAM_Y + camGround * 0.9f + air * 0.2f + camDuck * 1.1f; dez = CAM_Z + camDuck * 2.2f;
            dcx = camLX; dcy = dey + CAM_TY - camDuck * 0.5f; dcz = CAM_TZ;
        }
        float k;
        if ((state == PLAY || state == PAUSE || state == COUNT) && introT <= 0) k = 1f;
        else if (state == OVER) k = Math.min(1f, dt * (overDelay < 1.0f ? 2.2f : 8f));
        else k = Math.min(1f, dt * 4.5f);
        ex += (dex - ex) * k; ey += (dey - ey) * k; ez += (dez - ez) * k;
        cx += (dcx - cx) * k; cy += (dcy - cy) * k; cz += (dcz - cz) * k;
        float sx = 0, sy = 0;
        if (shakeT > 0) {
            float a = shakeT * 0.35f;
            sx = (rnd.nextFloat() - 0.5f) * a;
            sy = (rnd.nextFloat() - 0.5f) * a;
        }
        // FOV aumenta com a velocidade e nos poderes (sensacao de rapidez)
        float fTarget = HFOV;
        if (state == PLAY || state == COUNT || state == PAUSE) {
            fTarget += (w.speed - 13f) * 0.35f;
            if (w.jet()) fTarget += 6f;
            if (w.trampJump || w.superJump) fTarget += 3f;
        }
        fov += (fTarget - fov) * Math.min(1f, dt * 3f);
        float rollT = (state == PLAY && w.alive) ? -w.lean * 0.08f : 0f;
        camRoll += (rollT - camRoll) * Math.min(1f, dt * 6f);

        float aspect = sw / (float) sh;
        float hfov = fov * (float) Math.PI / 180f;
        float vfov = 2f * (float) Math.atan(Math.tan(hfov * 0.5f) / aspect);
        if (vfov > 1.9f) vfov = 1.9f;
        if (vfov < 0.9f) vfov = 0.9f;
        Mat.perspective(proj, vfov, aspect, 0.3f, 460f);
        Mat.lookAt(m1, ex + sx, ey + sy, ez, cx + sx, cy + sy, cz);
        Mat.identity(rz);
        Mat.rotZ(rz, camRoll);
        Mat.mul(view, rz, m1);
        Mat.mul(vp, proj, view);
        env.eye[0] = ex; env.eye[1] = ey; env.eye[2] = ez;
    }

    private final float[] pj = new float[2];

    private boolean project(float x, float y, float z) {
        float[] m = vp;
        float cxp = m[0] * x + m[4] * y + m[8] * z + m[12];
        float cyp = m[1] * x + m[5] * y + m[9] * z + m[13];
        float cw = m[3] * x + m[7] * y + m[11] * z + m[15];
        if (cw < 0.1f) return false;
        pj[0] = (cxp / cw * 0.5f + 0.5f) * VW;
        pj[1] = (1f - (cyp / cw * 0.5f + 0.5f)) * VH;
        return true;
    }

    // ================================================================ desenho
    private void render(float dt) {
        World w = world;
        double absP = w.P + (double) w.rebase;
        scenery.update(g, mb, absP);
        computeEnv();
        camera(dt);
        Gfx.Env e = env;

        g.clear(e.fogCol[0], e.fogCol[1], e.fogCol[2]);
        drawSky();

        // fundo (Congresso e nuvens), sem escrever profundidade
        g.state(false, false, Gfx.BLEND_NONE, true);
        g.litPass(vp, e, 3.2f);
        Mat.identity(m0);
        Mat.translate(m0, 0f, -1.5f, -350f);
        g.drawMesh(models.backdrop, m0, 1, 1, 1, 1);

        g.litPass(vp, e, 1f);
        int ca = Scenery.first(absP), cb = Scenery.last(absP);
        for (int i = ca; i <= cb; i++) {
            Scenery.Chunk c = scenery.get(i);
            if (c.idx != i || c.ground == null) continue;
            chunkM(m0, absP, i);
            g.drawMesh(c.ground, m0, 1, 1, 1, 1);
        }
        g.state(true, true, Gfx.BLEND_NONE, true);
        for (int i = ca; i <= cb; i++) {
            Scenery.Chunk c = scenery.get(i);
            if (c.idx != i || c.props == null) continue;
            chunkM(m0, absP, i);
            g.drawMesh(c.props, m0, 1, 1, 1, 1);
        }
        drawPeople(absP, ca, cb, false);
        drawObstacles(false);
        drawCoins();
        drawItems3D(false);
        drawPlayer(false);
        drawDuck(false);

        // sombras projetadas (stencil evita sombra dupla)
        if (e.shadowA > 0.02f) {
            g.shadowPass(vp, e);
            for (int i = ca; i <= cb; i++) {
                Scenery.Chunk c = scenery.get(i);
                if (c.idx != i || c.caster == null) continue;
                chunkM(m0, absP, i);
                g.drawShadow(c.caster, m0, 0.19f);
            }
            drawPeople(absP, ca, cb, true);
            drawObstacles(true);
            drawItems3D(true);
            drawPlayer(true);
            drawDuck(true);
            g.endShadows();
        }

        // escudo (bolha translucida)
        if (w.shield() && w.alive) {
            g.state(true, false, Gfx.BLEND_ALPHA, true);
            g.litPass(vp, e, 1f);
            Mat.identity(m0);
            float pulse = 1f + (float) Math.sin(time * 6f) * 0.03f;
            Mat.translate(m0, w.px, w.py + 0.95f, 0f);
            Mat.scale(m0, 0.95f * pulse, 1.15f * pulse, 0.95f * pulse);
            float a = w.powT[World.PW_SHIELD] < 2f && ((int) (time * 8) & 1) == 0 ? 0.12f : 0.26f;
            g.drawMesh(models.shield, m0, 1, 1, 1, a);
        }

        // transparentes 3D
        g.state(true, false, Gfx.BLEND_ALPHA, false);
        g.texPass(vp, tex, e.fogStart, e.fogEnd, e.fogCol[0], e.fogCol[1], e.fogCol[2]);
        drawWorldSprites(absP, ca, cb);
        batch.flush();
        // brilhos aditivos
        g.state(true, false, Gfx.BLEND_ADD, false);
        drawGlows(absP, ca, cb);
        batch.flush();

        // interface
        g.state(false, false, Gfx.BLEND_ALPHA, false);
        g.texPass(ui, tex, 1, 0, 0, 0, 0);
        drawScreenFx();
        drawUI(dt);
        drawConfetti();
        if (fadeA > 0) batch.fillRect(0, 0, VW, VH, ((int) (fadeA * 255) << 24));
        batch.flush();
    }

    private void chunkM(float[] m, double absP, int i) {
        Mat.identity(m);
        Mat.translate(m, 0f, 0f, (float) (absP - i * (double) Scenery.CH));
    }

    private void drawSky() {
        Mat.ortho(ui, 0, VW, VH, 0, -1, 1);
        g.state(false, false, Gfx.BLEND_ALPHA, false);
        g.texPass(ui, tex, 1, 0, 0, 0, 0);
        float hz = project(ex, 0f, ez - 400f) ? pj[1] : VH * 0.3f;
        int top = rgb(skyTop[0], skyTop[1], skyTop[2], 1), hor = rgb(skyHor[0], skyHor[1], skyHor[2], 1);
        batch.gradient(0, 0, VW, Math.max(1, hz), top, hor);
        batch.fillRect(0, hz, VW, VH - hz + 2, hor);
        batch.flush();
        g.state(false, false, Gfx.BLEND_ADD, false);
        // estrelas
        if (starA > 0.01f) {
            for (int i = 0; i < 60; i++) {
                if (!project(ex + starDir[i * 3] * 400f, ey + starDir[i * 3 + 1] * 400f, ez + starDir[i * 3 + 2] * 400f)) continue;
                if (pj[1] > hz - 10) continue;
                float tw = 0.6f + 0.4f * (float) Math.sin(time * 2.5f + i * 1.7f);
                batch.icon(i % 5 == 0 ? Font.SPARK : Font.CIRCLE, pj[0], pj[1], i % 5 == 0 ? 14 : 5 + (i % 3) * 1.5f, rgb(1, 1, 1, starA * tw));
            }
        }
        // sol ou lua
        float[] L = env.sunDir;
        if (sunVis > 0.05f && project(ex + L[0] * 380f, ey + L[1] * 380f, ez + L[2] * 380f)) {
            boolean moon = env.night > 0.5f;
            float x = pj[0], y = pj[1];
            int glow = moon ? rgb(0.6f, 0.7f, 1f, 0.35f * sunVis) : rgb(1f, 0.8f, 0.5f, 0.55f * sunVis);
            batch.icon(Font.SOFT, x, y, moon ? 220 : 420, glow);
            batch.icon(moon ? Font.MOON : Font.CIRCLE, x, y, moon ? 74 : 96, moon ? rgb(0.95f, 0.95f, 1f, sunVis) : rgb(1f, 0.96f, 0.85f, sunVis));
        }
        batch.flush();
    }

    private void drawObstacles(boolean shadow) {
        World w = world;
        float P = w.P;
        float plane = 0.19f;
        if (!shadow) g.material(0f, 1f);
        for (World.Obs o : w.obs) {
            if (!o.alive) continue;
            if (o.g1 < P - 12f || o.g0 > P + 165f) continue;
            if (shadow && o.g0 > P + 110f) continue;
            float z = P - o.g0;
            Gfx.Mesh m;
            switch (o.type) {
                case World.O_LOW: m = models.low; break;
                case World.O_HIGH: m = models.high; break;
                case World.O_RAMP: m = models.ramp; break;
                case World.O_CAR: m = models.car[o.variant & 3]; break;
                case World.O_TRAMP: {
                    Mat.identity(m0);
                    Mat.translate(m0, o.x, 0, z);
                    draw(models.tramp, m0, shadow, plane, 0.2f, 16f);
                    float sq = 1f;
                    float dtT = time - trampT;
                    if (Math.abs(trampG - o.g0) < 3f && dtT < 0.6f) sq = 1f - 0.6f * (float) Math.exp(-dtT * 8f) * (float) Math.cos(dtT * 30f);
                    Mat.identity(m1);
                    Mat.translate(m1, o.x, 0.43f * sq, z - World.TRAMP_LEN * 0.5f);
                    if (!shadow) g.drawMesh(models.trampMat, m1, 1, 1, 1, 1);
                    continue;
                }
                default: {
                    if (!shadow) g.material(o.moving ? 0.55f : 0.3f, o.moving ? 40f : 24f);
                    for (int c = 0; c < o.cars; c++) {
                        float zc = z - c * World.CAR_LEN;
                        if (zc - World.CAR_LEN > 12f || zc < -170f) continue;
                        Mat.identity(m0);
                        Mat.translate(m0, o.x, 0, zc);
                        Gfx.Mesh bm = o.moving ? (c == 0 ? models.train : models.trainCar) : models.bus[o.variant & 3];
                        draw(bm, m0, shadow, plane, 0f, 1f);
                    }
                    if (!shadow) g.material(0f, 1f);
                    continue;
                }
            }
            Mat.identity(m0);
            Mat.translate(m0, o.x, 0, z);
            if (o.type == World.O_CAR && !shadow) g.material(0.45f, 30f);
            draw(m, m0, shadow, plane, 0f, 1f);
            if (o.type == World.O_CAR && !shadow) g.material(0f, 1f);
        }
    }

    private void draw(Gfx.Mesh m, float[] model, boolean shadow, float plane, float spec, float pow) {
        if (shadow) g.drawShadow(m, model, plane);
        else g.drawMesh(m, model, 1, 1, 1, 1);
    }

    private void drawCoins() {
        World w = world;
        float P = w.P;
        float spin = time * 3.2f;
        for (int pass = 0; pass < 2; pass++) {
            g.material(pass == 0 ? 0.25f : 0.9f, pass == 0 ? 18f : 30f);
            for (World.Coin c : w.coins) {
                if (!c.alive || c.kind != pass) continue;
                float dg = c.g - P;
                if (dg < -8f || dg > 120f) continue;
                Mat.identity(m0);
                Mat.translate(m0, c.x, c.y + (float) Math.sin(time * 4f + c.g) * 0.06f, -dg);
                Mat.rotY(m0, spin * (pass == 0 ? 1f : 1.6f) + c.g * 0.15f);
                float s = pass == 0 ? 1.3f : 1.55f;
                Mat.scale(m0, s, s, s);
                g.drawMesh(pass == 0 ? models.coin : models.coinGold, m0, 1, 1, 1, 1);
            }
        }
        g.material(0f, 1f);
    }

    private void drawItems3D(boolean shadow) {
        World w = world;
        for (World.Item it : w.items) {
            if (!it.alive || it.kind != World.IT_BOX) continue;
            float z = w.P - it.g;
            if (z < -120f || z > 8f) continue;
            Mat.identity(m0);
            Mat.translate(m0, it.x, it.y + 0.2f + (float) Math.sin(time * 3f) * 0.15f, z);
            Mat.rotY(m0, time * 1.5f);
            Mat.scale(m0, 1.2f, 1.2f, 1.2f);
            draw(models.basket, m0, shadow, 0.19f, 0f, 1f);
        }
    }

    private void drawPeople(double absP, int ca, int cb, boolean shadow) {
        for (int i = ca; i <= cb; i++) {
            Scenery.Chunk c = scenery.get(i);
            if (c.idx != i) continue;
            float zb = (float) (absP - i * (double) Scenery.CH);
            for (int k = 0; k < c.np; k++) {
                float z = zb - c.ps[k];
                if (z > 6f || z < -110f) continue;
                int v = c.pv[k] & 3;
                float ph = (c.pv[k] >> 2) * 0.37f;
                float hop = Math.max(0f, (float) Math.sin(time * 7f + ph)) * 0.25f;
                Mat.identity(m0);
                Mat.translate(m0, c.px[k], 0.17f + hop, z);
                Mat.rotY(m0, c.pyaw[k]);
                draw(models.person[v], m0, shadow, 0.19f, 0f, 1f);
                Mat.copy(m1, m0);
                Mat.translate(m1, 0.24f, 1.25f, 0f);
                Mat.rotZ(m1, -0.35f + (float) Math.sin(time * 5f + ph) * 0.45f);
                draw(models.personArm[v], m1, shadow, 0.19f, 0f, 1f);
            }
        }
    }

    // ---------------------------------------------------------------- Lula
    private float pHip, pLean, pTwist, pHeadT, pHeadY, pThL, pThR, pKnL, pKnR, pUpL, pUpR, pSideL, pSideR, pElL, pElR,
            pPitch, pRoll, pSqY;
    private boolean pGesture;

    private void pose() {
        World w = world;
        float ph = w.runPhase;
        pHip = 0.86f; pLean = -0.15f; pTwist = 0f; pHeadT = 0f; pHeadY = 0f;
        pThL = pThR = pKnL = pKnR = 0f;
        pUpL = pUpR = 0f; pSideL = pSideR = 0.08f; pElL = pElR = 0.3f;
        pPitch = 0f; pRoll = w.lean; pSqY = 1f;
        pGesture = false;
        boolean menuLike = state == MENU || state == SHOP || state == MISSIONS;
        if (menuLike) {
            float t = time;
            float br = (float) Math.sin(t * 2.2f);
            pHip = 0.86f + br * 0.008f;
            pLean = 0.02f;
            pThL = 0.06f; pThR = -0.04f; pKnL = -0.08f; pKnR = -0.05f;
            // mao esquerda na cintura
            pUpL = 0.1f; pSideL = 0.55f; pElL = 1.9f;
            // mao direita fazendo o "L"
            pUpR = 0.25f; pSideR = 2.5f + (float) Math.sin(t * 3f) * 0.08f; pElR = 0.35f;
            pGesture = true;
            pHeadT = 0.05f + br * 0.03f;
            pHeadY = (float) Math.sin(t * 0.9f) * 0.2f;
            pRoll = 0f;
            if (((int) (t / 4f)) % 3 == 2) {
                // pulinho de alegria
                float j = (t % 4f) / 4f;
                pHip += Math.max(0f, (float) Math.sin(j * Math.PI * 4f)) * 0.08f;
            }
            return;
        }
        if (!w.alive) {
            float k = Math.min(1f, w.deathT * 3.5f);
            float bounce = w.deathT > 0.28f && w.deathT < 0.6f ? (float) Math.sin((w.deathT - 0.28f) / 0.32f * Math.PI) * 0.12f : 0f;
            if (w.cause == World.CAUSE_CAUGHT) {
                pLean = -1.35f * k; pHip = 0.86f - 0.5f * k;
                pThL = -0.3f * k; pThR = -0.2f * k;
                pUpL = 2.8f * k; pUpR = 2.6f * k; pElL = pElR = 0.2f;
                pHeadT = 0.4f * k;
            } else {
                pLean = 1.45f * k;
                pHip = 0.86f - 0.55f * k + bounce;
                pThL = 1.3f * k; pThR = 1.0f * k; pKnL = -0.4f * k; pKnR = -0.2f * k;
                pUpL = 2.7f * k; pUpR = 2.4f * k; pSideL = 0.8f * k; pSideR = 0.6f * k; pElL = pElR = 0.2f;
                pHeadT = -0.3f * k;
            }
            pRoll = 0f;
            return;
        }
        if (w.jet()) {
            // surfando no aviao
            pThL = 0.35f; pThR = -0.25f; pKnL = -0.55f; pKnR = -0.45f;
            pHip = 0.8f;
            pSideL = 1.25f + (float) Math.sin(time * 3f) * 0.12f;
            pSideR = 1.25f - (float) Math.sin(time * 3f) * 0.12f;
            pElL = pElR = 0.3f;
            pTwist = 0.35f;
            pHeadY = -0.3f;
            pLean = 0.05f;
            return;
        }
        if (w.sliding()) {
            // rolamento
            float t = 1f - w.slideT / w.slideDur();
            pPitch = -t * 6.283f;
            pHip = 0.5f;
            pThL = pThR = 2.1f; pKnL = pKnR = -2.4f;
            pUpL = pUpR = 1.2f; pElL = pElR = 1.8f;
            pLean = 0.6f;
            pHeadT = 0.5f;
            return;
        }
        if (!w.grounded) {
            if (w.superJump || w.trampJump) {
                float t = Math.min(1f, w.airT / 0.75f);
                pPitch = -t * 6.283f;
                float tuck = (float) Math.sin(t * Math.PI);
                pThL = pThR = 1.9f * tuck + 0.3f; pKnL = pKnR = -2.2f * tuck;
                pUpL = pUpR = 2.6f * (1 - tuck) + 1.0f * tuck; pElL = pElR = 0.4f + 1.2f * tuck;
            } else {
                float up = w.vy > 0 ? 1f : 0.5f;
                pThL = 0.95f * up; pThR = -0.3f; pKnL = -1.3f * up; pKnR = -0.9f;
                pUpL = pUpR = 2.6f; pSideL = pSideR = 0.3f; pElL = pElR = 0.35f;
                pLean = -0.05f;
            }
        } else {
            float s = (float) Math.sin(ph);
            pThL = 0.9f * s; pThR = -0.9f * s;
            pKnL = -(0.25f + 1.15f * Math.max(0f, -(float) Math.sin(ph - 0.7f)));
            pKnR = -(0.25f + 1.15f * Math.max(0f, (float) Math.sin(ph - 0.7f)));
            pUpL = -0.85f * s; pUpR = 0.85f * s;
            pElL = 1.25f + 0.2f * s; pElR = 1.25f - 0.2f * s;
            pHip = 0.84f + Math.abs((float) Math.cos(ph)) * 0.07f;
            pTwist = 0.14f * s;
            pHeadY = -0.1f * s;
        }
        if (w.stumbleT > 2.4f) {
            float t = time * 25f;
            pUpL = 2.2f + (float) Math.sin(t) * 0.8f; pUpR = 2.2f + (float) Math.cos(t) * 0.8f;
            pSideL = pSideR = 0.9f;
            pHeadY = 1.2f; // olha para tras, para o pato
            pRoll += (float) Math.sin(time * 30f) * 0.06f;
        }
        if (gestureT > 0 && w.grounded) {
            pUpR = 0.3f; pSideR = 2.5f; pElR = 0.35f;
            pGesture = true;
        }
        if (w.landT > 0) pSqY = 1f - 0.2f * (w.landT / 0.16f);
    }

    private void drawPlayer(boolean shadow) {
        World w = world;
        if (!shadow && w.invulnT > 0 && w.alive && state == PLAY && ((int) (time * 12) & 1) == 0) return;
        pose();
        int si = skin;
        float x = w.px, y = w.py;
        float plane = (w.surf > 0.5f && !w.jet()) ? w.surf + 0.02f : 0.19f;
        boolean jet = w.jet() && w.alive;

        if (jet) {
            Mat.identity(m0);
            Mat.translate(m0, x, y - 0.5f, 0f);
            Mat.rotZ(m0, pRoll * 0.6f + (float) Math.sin(time * 2f) * 0.05f);
            Mat.rotX(m0, (float) Math.sin(time * 1.3f) * 0.04f);
            if (!shadow) g.material(0.6f, 40f);
            draw(models.plane, m0, shadow, 0.19f, 0f, 1f);
            if (!shadow) g.material(0f, 1f);
        }

        Mat.identity(m0);
        Mat.translate(m0, x, y, 0f);
        Mat.rotY(m0, lulaYaw);
        Mat.rotZ(m0, pRoll);
        if (pSqY != 1f) Mat.scale(m0, 1f + (1f - pSqY) * 0.5f, pSqY, 1f + (1f - pSqY) * 0.5f);
        Mat.translate(m0, 0f, pHip, 0f);
        if (pPitch != 0f) Mat.rotX(m0, pPitch);
        Mat.rotY(m0, pTwist * 0.5f);
        // pernas
        leg(si, m0, -0.12f, pThL, pKnL, shadow, plane);
        leg(si, m0, 0.12f, pThR, pKnR, shadow, plane);
        // tronco
        Mat.copy(m1, m0);
        Mat.rotY(m1, pTwist * 0.5f);
        Mat.rotX(m1, pLean);
        draw(models.torso[si], m1, shadow, plane, 0f, 1f);
        if (si == 4 || w.powT[World.PW_MULT] > 0) draw(models.sash, m1, shadow, plane, 0f, 1f);
        arm(si, m1, -0.37f, pUpL, -pSideL, pElL, false, shadow, plane);
        arm(si, m1, 0.37f, pUpR, pSideR, pElR, pGesture, shadow, plane);
        Mat.copy(m2, m1);
        Mat.translate(m2, 0f, 0.72f, 0f);
        Mat.rotY(m2, pHeadY);
        Mat.rotX(m2, pHeadT);
        draw(models.head[si], m2, shadow, plane, 0f, 1f);
    }

    private void leg(int si, float[] parent, float x, float th, float kn, boolean shadow, float plane) {
        Mat.copy(m2, parent);
        Mat.translate(m2, x, 0f, 0f);
        Mat.rotX(m2, th);
        draw(models.thigh[si], m2, shadow, plane, 0f, 1f);
        Mat.translate(m2, 0f, -0.42f, 0f);
        Mat.rotX(m2, kn);
        draw(models.shin[si], m2, shadow, plane, 0f, 1f);
    }

    private void arm(int si, float[] parent, float x, float up, float side, float el, boolean gesture, boolean shadow, float plane) {
        Mat.copy(m3, parent);
        Mat.translate(m3, x, 0.58f, 0f);
        Mat.rotZ(m3, side);
        Mat.rotX(m3, up);
        draw(models.upper[si], m3, shadow, plane, 0f, 1f);
        Mat.translate(m3, 0f, -0.3f, 0f);
        Mat.rotX(m3, el);
        draw(gesture ? models.foreL[si] : models.fore[si], m3, shadow, plane, 0f, 1f);
    }

    // ---------------------------------------------------------------- Pato
    private void drawDuck(boolean shadow) {
        World w = world;
        float dz, dx, yaw, sc = 0.64f, dy = 0f;
        float phase = time * 9f;
        boolean menuLike = state == MENU || state == SHOP || state == MISSIONS;
        float jaw = 0f;
        if (menuLike) {
            dz = -5.5f; dx = 2.6f; yaw = (float) Math.PI - 0.5f;
            sc = 0.9f;
            phase = time * 2f;
            float q = time % 3f;
            jaw = q < 0.5f ? Math.abs((float) Math.sin(q * 12f)) * 0.5f : 0f;
        } else {
            if (w.duckD > 25f) return;
            dz = w.duckD;
            dx = w.duckX + 0.95f;
            yaw = 0f;
            jaw = Math.abs((float) Math.sin(time * 5f)) > 0.8f ? 0.45f : 0f;
            if (!w.alive && w.cause == World.CAUSE_CAUGHT) {
                // pula em cima do Lula
                float t = Math.min(1f, w.deathT / 0.5f);
                dz = 2.2f * (1 - t) + 0.25f * t;
                dx = w.duckX + 0.75f * (1 - t);
                dy = (float) Math.sin(t * Math.PI) * 1.6f + t * 0.35f;
                jaw = ((int) (time * 6) & 1) * 0.5f;
            }
        }
        boolean moving = state == PLAY || (state == OVER && w.deathT < 1.2f);
        float s = moving ? (float) Math.sin(phase) : 0f;
        Mat.identity(m0);
        Mat.translate(m0, dx, Math.abs(s) * 0.12f + dy, dz);
        Mat.rotY(m0, yaw);
        Mat.rotZ(m0, s * 0.07f);
        Mat.scale(m0, sc, sc, sc);
        draw(models.duckBody, m0, shadow, 0.19f, 0f, 1f);
        Mat.copy(m1, m0);
        Mat.translate(m1, 0f, Models.JAW_Y, Models.JAW_Z);
        Mat.rotX(m1, -jaw);
        draw(models.duckJaw, m1, shadow, 0.19f, 0f, 1f);
        float flap = moving ? Math.abs((float) Math.sin(phase * 1.3f)) * 0.7f : 0.1f + Math.abs((float) Math.sin(time * 2f)) * 0.2f;
        for (int k = -1; k <= 1; k += 2) {
            Mat.copy(m1, m0);
            Mat.translate(m1, k * 0.32f, 0.55f, -0.1f);
            Mat.rotX(m1, k * s * 0.7f);
            draw(models.duckLeg, m1, shadow, 0.19f, 0f, 1f);
            Mat.copy(m1, m0);
            Mat.translate(m1, k * 0.82f, 1.35f, 0.1f);
            if (k < 0) Mat.rotY(m1, (float) Math.PI);
            Mat.rotZ(m1, 0.2f + flap);
            draw(models.duckWing, m1, shadow, 0.19f, 0f, 1f);
        }
    }

    // ---------------------------------------------------------------- sprites 3D
    private void drawWorldSprites(double absP, int ca, int cb) {
        World w = world;
        float P = w.P;
        Batch b = batch;
        // contato no chao (sombra suave por baixo)
        if (!(w.jet() && w.alive)) {
            float sz = Math.max(0.3f, 0.5f - (w.py - w.surf) * 0.08f);
            b.ground3D(Font.SOFT, w.px, w.surf + 0.03f, 0f, sz, sz, 0x50000000);
        }
        // textos do cenario
        for (int i = ca; i <= cb; i++) {
            Scenery.Chunk c = scenery.get(i);
            if (c.idx != i) continue;
            float zb = (float) (absP - i * (double) Scenery.CH);
            for (int t = 0; t < c.nt; t++) {
                float z = zb - c.ts[t];
                if (z < -150f || z > 8f) continue;
                b.sign3D(c.tstr[t], c.tx[t], c.ty[t], z, c.tw[t], c.th[t], c.tcol[t]);
            }
        }
        // placas dos obstaculos
        for (World.Obs o : w.obs) {
            if (!o.alive) continue;
            float z = P - o.g0;
            if (z < -110f || z > 6f) continue;
            switch (o.type) {
                case World.O_LOW:
                    b.sign3D(Memes.LOW_SIGNS[o.variant % Memes.LOW_SIGNS.length], o.x, 0.725f, z + 0.03f, 1.0f, 0.28f, 0xFF111111);
                    break;
                case World.O_HIGH: {
                    int col = (o.variant & 1) == 0 ? 0xFFB91C1C : 0xFF1F2937;
                    float y0 = World.HIGH_BOT + 0.11f, y1 = 2.85f;
                    char wc = Font.WHITE;
                    b.quad(o.x - 1.02f, y1, z + 0.005f, o.x + 1.02f, y1, z + 0.005f, o.x + 1.02f, y0, z + 0.005f, o.x - 1.02f, y0, z + 0.005f,
                            font.u0[wc], font.v0[wc], font.u1[wc], font.v1[wc], shade(col));
                    b.sign3D(Memes.BANNERS[(o.variant >> 1) % Memes.BANNERS.length], o.x, (y0 + y1) * 0.5f, z + 0.02f, 1.85f, 1.2f, 0xFFFFFFFF);
                    break;
                }
                case World.O_BUS:
                    if (o.moving) b.sign3D("TREM-BALA", o.x, 0.97f, z + 0.04f, 1.1f, 0.24f, 0xFFFFD60A);
                    else b.sign3D(Memes.BUS_DEST[(o.variant >> 2) % Memes.BUS_DEST.length], o.x, 2.325f, z + 0.04f, 1.5f, 0.22f, 0xFFFFB020);
                    break;
                default:
                    break;
            }
        }
        // itens: poderes, letras, cesta
        for (World.Item it : w.items) {
            if (!it.alive) continue;
            float z = P - it.g;
            if (z < -120f || z > 6f) continue;
            float yy = it.y + (float) Math.sin(time * 4f) * 0.15f;
            if (it.kind < World.NPOW) {
                int col = POW_COL[it.kind];
                b.sprite3DRot(Font.RING, it.x, yy, z - 0.01f, 1.5f, time * 2f, (col & 0xFFFFFF) | 0xC0000000);
                b.sprite3D(Font.CIRCLE, it.x, yy, z, 1.12f, 0xFFFFFFFF);
                b.sprite3D(POW_ICON[it.kind], it.x, yy, z + 0.02f, 0.95f, 0xFFFFFFFF);
            } else if (it.kind >= World.IT_LETTER && it.kind < World.IT_LETTER + 4) {
                float pul = 1f + (float) Math.sin(time * 6f) * 0.06f;
                b.sprite3DRot(Font.STAR, it.x, yy, z - 0.01f, 1.7f * pul, time, 0xFFFFD60A);
                b.sprite3D(Font.CIRCLE, it.x, yy, z, 1.0f, 0xFFB91C1C);
                b.text3D(LULA, it.kind - World.IT_LETTER, it.kind - World.IT_LETTER + 1, it.x, yy, z + 0.02f, 0.85f, 0xFFFFFFFF);
            } else {
                b.sign3D("?", it.x, yy + 1.1f, z, 0.6f, 0.6f, 0xFFFFD60A);
            }
        }
        // particulas normais
        for (int i = 0; i < NP; i++) {
            if (pT[i] <= 0 || pAdd[i]) continue;
            particleSprite(i, P);
        }
        // estrelinhas de tontura
        if (!w.alive && w.cause == World.CAUSE_CRASH && w.deathT > 0.4f) {
            for (int k = 0; k < 3; k++) {
                float a = time * 4f + k * 2.094f;
                b.sprite3D(Font.STAR, w.px + (float) Math.cos(a) * 0.45f, w.py + 0.55f + (float) Math.sin(a * 2f) * 0.05f,
                        0.9f + (float) Math.sin(a) * 0.3f, 0.32f, 0xFFFFD60A);
            }
        }
    }

    /** Escurece cores de placas a noite (elas nao tem iluminacao propria). */
    private int shade(int argb) {
        float k = 1f - env.night * 0.55f;
        int r = (int) (((argb >> 16) & 255) * k), gg = (int) (((argb >> 8) & 255) * k), bb = (int) ((argb & 255) * k);
        return (argb & 0xFF000000) | (r << 16) | (gg << 8) | bb;
    }

    private void particleSprite(int i, float P) {
        float f = 1f - pT[i] / pL[i];
        float size = pS0[i] + (pS1[i] - pS0[i]) * f;
        int a = (int) (((pC[i] >>> 24) / 255f) * Math.min(1f, (1 - f) * 2.5f) * 255f);
        int col = (a << 24) | (pC[i] & 0xFFFFFF);
        if (pI[i] == Font.SOFT || pI[i] == Font.CIRCLE) batch.sprite3D(pI[i], pX[i], pY[i], P - pG[i], size, col);
        else batch.sprite3DRot(pI[i], pX[i], pY[i], P - pG[i], size, pRot[i], col);
    }

    private void drawGlows(double absP, int ca, int cb) {
        World w = world;
        float P = w.P;
        Batch b = batch;
        float n = env.night;
        if (n > 0.03f) {
            for (int i = ca; i <= cb; i++) {
                Scenery.Chunk c = scenery.get(i);
                if (c.idx != i) continue;
                float zb = (float) (absP - i * (double) Scenery.CH);
                for (int k = 0; k < c.nl; k++) {
                    float z = zb - c.ls[k];
                    if (z < -140f || z > 8f) continue;
                    b.sprite3D(Font.SOFT, c.lx[k], c.ly[k], z, 2.6f, rgb(1f, 0.85f, 0.5f, 0.55f * n));
                    b.ground3D(Font.SOFT, c.lx[k], 0.2f, z, 3.2f, 3.2f, rgb(1f, 0.8f, 0.45f, 0.28f * n));
                }
            }
        }
        for (World.Obs o : w.obs) {
            if (!o.alive) continue;
            float z = P - o.g0;
            if (z < -150f || z > 6f) continue;
            if (o.type == World.O_BUS && o.moving) {
                float a = 0.55f + 0.45f * n;
                b.sprite3D(Font.SOFT, o.x - 0.75f, 0.6f, z + 0.2f, 1.4f, rgb(1f, 0.95f, 0.7f, a));
                b.sprite3D(Font.SOFT, o.x + 0.75f, 0.6f, z + 0.2f, 1.4f, rgb(1f, 0.95f, 0.7f, a));
                b.ground3D(Font.SOFT, o.x, 0.21f, z + 5f, 1.4f, 6f, rgb(1f, 0.95f, 0.7f, 0.12f + 0.3f * n));
            } else if ((o.type == World.O_BUS || o.type == World.O_CAR) && n > 0.05f) {
                float hx = o.type == World.O_CAR ? 0.5f : 0.76f, hy = o.type == World.O_CAR ? 0.6f : 0.61f;
                b.sprite3D(Font.SOFT, o.x - hx, hy, z + 0.15f, 0.9f, rgb(1f, 0.9f, 0.6f, 0.6f * n));
                b.sprite3D(Font.SOFT, o.x + hx, hy, z + 0.15f, 0.9f, rgb(1f, 0.9f, 0.6f, 0.6f * n));
            } else if (o.type == World.O_LOW && n > 0.05f) {
                float bl = ((int) (time * 2f + o.variant) & 1) == 0 ? 1f : 0.2f;
                b.sprite3D(Font.SOFT, o.x - 0.98f, 1.05f, z - 0.17f, 0.8f, rgb(1f, 0.65f, 0.1f, 0.8f * n * bl));
                b.sprite3D(Font.SOFT, o.x + 0.98f, 1.05f, z - 0.17f, 0.8f, rgb(1f, 0.65f, 0.1f, 0.8f * n * bl));
            }
        }
        // brilho das picanhas
        for (World.Coin c : w.coins) {
            if (!c.alive) continue;
            float dg = c.g - P;
            if (dg < -6f || dg > 110f) continue;
            float a = 0.22f + 0.2f * n;
            b.sprite3D(Font.SOFT, c.x, c.y, -dg - 0.3f, c.kind == 1 ? 2.2f : 1.5f, rgb(1f, 0.8f, 0.3f, c.kind == 1 ? a * 1.8f : a));
            if (((int) (time * 3f + c.g)) % 7 == 0) b.sprite3DRot(Font.SPARK, c.x + 0.25f, c.y + 0.3f, -dg + 0.2f, 0.55f, time * 3f, rgb(1, 1, 1, 0.8f));
        }
        // itens brilham
        for (World.Item it : w.items) {
            if (!it.alive) continue;
            float z = P - it.g;
            if (z < -120f || z > 6f) continue;
            int col = it.kind < World.NPOW ? POW_COL[it.kind] : 0xFFD60A;
            b.sprite3D(Font.SOFT, it.x, it.y, z - 0.05f, 2.6f, (col & 0xFFFFFF) | 0x90000000);
        }
        // escudo: aro brilhante
        if (w.shield() && w.alive) {
            b.sprite3D(Font.SOFT, w.px, w.py + 0.95f, 0.9f, 2.8f, rgb(0.5f, 0.85f, 1f, 0.35f));
        }
        // particulas aditivas
        for (int i = 0; i < NP; i++) {
            if (pT[i] <= 0 || !pAdd[i]) continue;
            particleSprite(i, P);
        }
    }

    // ================================================================ interface
    private boolean button(String label, float x, float y, float w, float h, int col, float size) {
        boolean over = down && ptrX >= x && ptrX <= x + w && ptrY >= y && ptrY <= y + h;
        boolean hit = tapPending && tapX >= x && tapX <= x + w && tapY >= y && tapY <= y + h;
        float s = over ? 0.95f : 1f;
        float cxp = x + w * 0.5f, cyp = y + h * 0.5f;
        float bw = w * s, bh = h * s, bx = cxp - bw * 0.5f, by = cyp - bh * 0.5f;
        batch.round(bx, by + (over ? 3 : 8), bw, bh, bh * 0.3f, 0x55000000);
        batch.round(bx, by, bw, bh, bh * 0.3f, 0xFF000000 | (over ? darken(col) : col));
        batch.round(bx + 6, by + 6, bw - 12, bh * 0.45f, bh * 0.25f, 0x26FFFFFF);
        batch.textFit(label, cxp, by + bh * 0.52f, size * s, bw - 30, 0xFFFFFFFF, Batch.CENTER);
        if (hit) {
            tapPending = false;
            sound.play(Synth.CLICK, 0.6f, 1f);
        }
        return hit;
    }

    private static int darken(int c) {
        return ((((c >> 16) & 255) * 4 / 5) << 16) | ((((c >> 8) & 255) * 4 / 5) << 8) | ((c & 255) * 4 / 5);
    }

    private boolean iconButton(char icon, float cxp, float cyp, float r) {
        boolean hit = tapPending && Math.abs(tapX - cxp) <= r * 1.2f && Math.abs(tapY - cyp) <= r * 1.2f;
        boolean over = down && Math.abs(ptrX - cxp) <= r * 1.2f && Math.abs(ptrY - cyp) <= r * 1.2f;
        float s = over ? 0.9f : 1f;
        batch.icon(Font.CIRCLE, cxp, cyp + 4, r * 2 * s, 0x55000000);
        batch.icon(Font.CIRCLE, cxp, cyp, r * 2 * s, 0xCC1F2937);
        batch.icon(icon, cxp, cyp, r * 1.25f * s, 0xFFFFFFFF);
        if (hit) {
            tapPending = false;
            sound.play(Synth.CLICK, 0.6f, 1f);
        }
        return hit;
    }

    private CharSequence num(int v) {
        sb.setLength(0);
        appendInt(sb, v);
        return sb;
    }

    private static void appendInt(StringBuilder s, int v) {
        if (v < 0) { s.append('-'); v = -v; }
        int start = s.length();
        do {
            s.append((char) ('0' + v % 10));
            v /= 10;
        } while (v > 0);
        for (int i = start, j = s.length() - 1; i < j; i++, j--) {
            char t = s.charAt(i);
            s.setCharAt(i, s.charAt(j));
            s.setCharAt(j, t);
        }
    }

    private void picanhaBox(float x, float y, int value) {
        sb.setLength(0);
        appendInt(sb, value);
        float tw = batch.textWidth(sb, 46);
        batch.round(x, y, tw + 96, 64, 22, 0x99000000);
        batch.icon(Font.PICANHA, x + 38, y + 32, 58, 0xFFFFFFFF);
        batch.text(sb, x + 72, y + 33, 46, 0xFFFFE08A, Batch.LEFT);
    }

    private void drawUI(float dt) {
        switch (state) {
            case MENU: drawMenu(); break;
            case SHOP: drawShop(); break;
            case MISSIONS: drawMissionsPanel(); break;
            case PLAY: drawHud(); break;
            case COUNT: drawHud(); drawCount(); break;
            case PAUSE: drawHud(); drawPause(); break;
            case OVER: drawHud(); drawOver(); break;
            default: break;
        }
        if (state == PLAY || state == COUNT || state == OVER) drawToasts();
    }

    /** Vinheta e riscos de velocidade. */
    private void drawScreenFx() {
        Batch b = batch;
        float v = 0.28f + env.night * 0.25f;
        int edge = rgb(0, 0, 0.05f, v), clear = 0;
        b.gradient(0, 0, VW, VH * 0.18f, edge, clear);
        b.gradient(0, VH * 0.82f, VW, VH * 0.18f, clear, edge);
        b.hgradient(0, 0, VW * 0.16f, VH, edge, clear);
        b.hgradient(VW * 0.84f, 0, VW * 0.16f, VH, clear, edge);
        World w = world;
        if (state == PLAY && w.alive) {
            float k = World.clamp((w.speed - 21f) / 9f, 0f, 1f);
            if (w.jet()) k = Math.max(k, 0.8f);
            if (w.trampJump || w.superJump) k = Math.max(k, 0.5f);
            if (k > 0.02f) {
                float cxp = VW * 0.5f, cyp = VH * 0.42f;
                int n = (int) (6 + 14 * k);
                for (int i = 0; i < n; i++) {
                    float a = rnd.nextFloat() * 6.283f;
                    float r0 = VW * (0.45f + rnd.nextFloat() * 0.35f);
                    float r1 = r0 + VW * (0.15f + rnd.nextFloat() * 0.3f);
                    float c = (float) Math.cos(a), s = (float) Math.sin(a);
                    b.line(cxp + c * r0, cyp + s * r0, cxp + c * r1, cyp + s * r1, 2f + rnd.nextFloat() * 2f, rgb(1, 1, 1, 0.12f + 0.25f * k));
                }
            }
        }
    }

    private void drawConfetti() {
        for (int i = 0; i < NC; i++) {
            if (cfT[i] <= 0) continue;
            float a = Math.min(1f, cfT[i]);
            int col = ((int) (a * 255) << 24) | (cfC[i] & 0xFFFFFF);
            float w = 14f * Math.abs((float) Math.cos(cfR[i]));
            batch.iconRot(Font.WHITE, cfX[i], cfY[i], Math.max(3f, w), 22f, cfR[i] * 0.5f, col);
        }
    }

    private void drawToasts() {
        Batch b = batch;
        float y = 186f;
        for (int i = 0; i < 3; i++) {
            if (toastT[i] <= 0 || toastText[i] == null) continue;
            float t = 2.3f - toastT[i];
            float a = Math.min(1f, Math.min(t * 6f, toastT[i] * 2.5f));
            float slide = t < 0.18f ? (1f - t / 0.18f) * -40f : 0f;
            float size = i == 0 ? 40f : 32f;
            float tw = Math.min(VW - 120f, b.textWidth(toastText[i], size));
            float bw = tw + 90f, bh = size + 22f;
            float bx = VW * 0.5f - bw * 0.5f, by = y + slide;
            int al = (int) (a * 255);
            b.round(bx, by, bw, bh, bh * 0.5f, (int) (a * 0.6f * 255) << 24);
            b.icon(toastIcon[i], bx + 36, by + bh * 0.5f, size * 1.1f, (al << 24) | 0xFFFFFF);
            b.textFit(toastText[i], bx + 62 + tw * 0.5f, by + bh * 0.52f, size, VW - 120f, (al << 24) | (toastCol[i] & 0xFFFFFF), Batch.CENTER);
            y += bh + 8;
        }
    }

    private void drawMenu() {
        Batch b = batch;
        float t = time;
        b.gradient(0, 0, VW, VH * 0.36f, 0x99000000, 0x00000000);
        b.text("CORRE,", VW * 0.5f, VH * 0.075f + 6, 84, 0xFFFFFFFF, Batch.CENTER);
        float s = 1f + (float) Math.sin(t * 3f) * 0.03f;
        b.text("LULA!", VW * 0.5f + 5, VH * 0.16f + 7, 170 * s, 0xFF0B6B2E, Batch.CENTER);
        b.text("LULA!", VW * 0.5f, VH * 0.16f, 170 * s, 0xFFFFD60A, Batch.CENTER);
        // brilho passando no titulo
        float sweep = (t * 0.6f) % 2f;
        if (sweep < 1f) b.icon(Font.SOFT, VW * (0.2f + sweep * 0.6f), VH * 0.16f, 140, 0x50FFFFFF);
        menuSub = ((int) (t / 3.5f)) % Memes.MENU_SUB.length;
        b.textFit(Memes.MENU_SUB[menuSub], VW * 0.5f, VH * 0.245f, 44, VW - 60, 0xFFFFFFFF, Batch.CENTER);

        float rowY = 24 + VH * 0.27f;
        picanhaBox(24, rowY, bank);
        sb.setLength(0);
        appendInt(sb, best);
        float tw = b.textWidth(sb, 38);
        b.round(VW - tw - 70, rowY, tw + 46, 64, 22, 0x99000000);
        b.icon(Font.STAR, VW - tw - 46, rowY + 32, 44, 0xFFFFFFFF);
        b.text(sb, VW - 36, rowY + 33, 38, 0xFFFFFFFF, Batch.RIGHT);
        // multiplicador das missoes
        sb.setLength(0);
        sb.append('x');
        appendInt(sb, mlvl);
        b.round(VW * 0.5f - 60, rowY + 76, 120, 56, 22, 0xAA0B6B2E);
        b.text(sb, VW * 0.5f, rowY + 105, 40, 0xFFFFD60A, Batch.CENTER);

        float by = VH - 330;
        if (button("JOGAR", VW * 0.5f - 230, by, 460, 130, 0x16A34A, 84)) { startRun(); return; }
        if (button("LOJA", VW * 0.5f - 230, by + 160, 220, 96, 0xD97706, 50)) { setState(SHOP); return; }
        if (button("MISSÕES", VW * 0.5f + 10, by + 160, 220, 96, 0x2563EB, 44)) { setState(MISSIONS); return; }
        int done = (mDone[0] ? 1 : 0) + (mDone[1] ? 1 : 0) + (mDone[2] ? 1 : 0);
        sb.setLength(0);
        appendInt(sb, done);
        sb.append("/3");
        b.round(VW * 0.5f + 180, by + 150, 70, 40, 18, 0xFFD62828);
        b.text(sb, VW * 0.5f + 215, by + 170, 28, 0xFFFFFFFF, Batch.CENTER);
        if (iconButton(muted ? Font.MUTE : Font.SOUND, VW - 60, VH - 100, 40)) toggleMute();
        b.textFit("Paródia não oficial, sem fins lucrativos. Desenhos e sons gerados por código.",
                VW * 0.5f, VH - 34, 22, VW - 40, 0xCCFFFFFF, Batch.CENTER);
        if (tutorialPending) {
            b.textFit("Deslize o dedo para jogar!", VW * 0.5f, by - 44, 34, VW - 60, 0xFFFFFFFF, Batch.CENTER);
        }
    }

    private void toggleMute() {
        muted = !muted;
        store.put("mute", muted ? 1 : 0);
        sound.setMuted(muted);
    }

    private void missionRows(float x, float y, float w, float rowH) {
        Batch b = batch;
        for (int i = 0; i < 3; i++) {
            float ry = y + i * (rowH + 12);
            b.round(x, ry, w, rowH, 24, mDone[i] ? 0x3316A34A : 0x18000000);
            b.icon(mDone[i] ? Font.CHECK : Font.TARGET, x + 44, ry + rowH * 0.5f, 56, 0xFFFFFFFF);
            b.textFit(missionText(i), x + 84, ry + rowH * 0.34f, 32, w - 110, 0xFF111827, Batch.LEFT);
            float frac = Math.min(1f, mProg[i] / (float) mTarget[i]);
            b.round(x + 84, ry + rowH * 0.62f, w - 220, 18, 9, 0x22000000);
            b.round(x + 84, ry + rowH * 0.62f, Math.max(18, (w - 220) * frac), 18, 9, mDone[i] ? 0xFF16A34A : 0xFF2563EB);
            sb.setLength(0);
            appendInt(sb, Math.min(mProg[i], mTarget[i]));
            sb.append('/');
            appendInt(sb, mTarget[i]);
            b.textFit(sb, x + w - 70, ry + rowH * 0.71f, 26, 120, 0xFF374151, Batch.CENTER);
        }
    }

    private void drawMissionsPanel() {
        Batch b = batch;
        b.fillRect(0, 0, VW, VH, 0x55000000);
        float top = VH * 0.24f;
        b.round(24, top, VW - 48, 640, 40, 0xF2FFFFFF);
        b.text("MISSÕES DA COMPANHEIRADA", VW * 0.5f, top + 56, 42, 0xFF0B6B2E, Batch.CENTER);
        b.textFit("Cumpra as 3 para subir o multiplicador de pontos", VW * 0.5f, top + 106, 28, VW - 100, 0xFF4B5563, Batch.CENTER);
        sb.setLength(0);
        sb.append("MULTIPLICADOR x");
        appendInt(sb, mlvl);
        b.round(VW * 0.5f - 200, top + 136, 400, 64, 26, 0xFF0B6B2E);
        b.text(sb, VW * 0.5f, top + 169, 40, 0xFFFFD60A, Batch.CENTER);
        missionRows(48, top + 230, VW - 96, 110);
        if (button("VOLTAR", VW * 0.5f - 150, top + 680, 300, 92, 0x4B5563, 50)) setState(MENU);
    }

    private void drawShop() {
        Batch b = batch;
        float need = 1030f;
        float k = Math.min(1f, (VH - 60f) / need);
        float top = Math.max(150f * k, VH - need * k - 20f) + 100f * k;
        b.fillRect(0, 0, VW, VH, 0x40000000);
        b.round(20, top - 120 * k, VW - 40, VH - top + 100 * k, 40, 0xF0FFFFFF);
        b.text("LOJA DA COMPANHEIRADA", VW * 0.5f, top - 80 * k, 46 * Math.max(k, 0.85f), 0xFF0B6B2E, Batch.CENTER);
        picanhaBox(VW * 0.5f - 110, top - 44 * k, bank);
        // abas
        float ty = top + 44 * k;
        if (button("PODERES", 44, ty, VW * 0.5f - 54, 70 * k, shopTab == 0 ? 0x16A34A : 0x9CA3AF, 36)) shopTab = 0;
        if (button("VISUAL", VW * 0.5f + 10, ty, VW * 0.5f - 54, 70 * k, shopTab == 1 ? 0x16A34A : 0x9CA3AF, 36)) shopTab = 1;
        float y = ty + 96 * k;
        float avail = VH - 30 - 110 * k - y;
        if (shopTab == 0) {
            float rowP = Math.min(118f, avail / World.NPOW);
            for (int i = 0; i < World.NPOW; i++) {
                float ry = y + i * rowP;
                float rh = rowP - 10;
                b.round(40, ry, VW - 80, rh, 22, 0x14000000);
                b.icon(POW_ICON[i], 90, ry + rh * 0.5f, Math.min(70, rh * 0.75f), 0xFFFFFFFF);
                b.textFit(Memes.POW_NAME[i], 136, ry + rh * 0.3f, 32, 300, 0xFF111827, Batch.LEFT);
                sb.setLength(0);
                float dur = world.powDur[i];
                appendInt(sb, (int) dur);
                sb.append(i == World.PW_SHIELD ? " s (1 batida)" : " s");
                b.textFit(sb, 136, ry + rh * 0.55f, 24, 260, 0xFF6B7280, Batch.LEFT);
                for (int q = 0; q < 5; q++) b.round(136 + q * 40, ry + rh * 0.74f, 32, 14, 7, q < lv[i] ? 0xFF16A34A : 0x33000000);
                if (lv[i] >= 5) {
                    b.text("MÁX", VW - 130, ry + rh * 0.5f, 36, 0xFF16A34A, Batch.CENTER);
                } else {
                    int price = 150 * (lv[i] + 1);
                    sb.setLength(0);
                    sb.append(Font.PICANHA);
                    appendInt(sb, price);
                    if (button(sb.toString(), VW - 230, ry + rh * 0.18f, 170, rh * 0.64f, bank >= price ? 0xD97706 : 0x9CA3AF, 36)) {
                        if (bank >= price) {
                            bank -= price;
                            lv[i]++;
                            store.put("bank", bank);
                            store.put("lv" + i, lv[i]);
                            sound.play(Synth.BUY, 0.7f, 1f);
                            applyUpgrades();
                        }
                    }
                }
            }
        } else {
            int ns = Memes.SKIN_NAME.length;
            float rowH = Math.min(100f, avail / ns);
            for (int i = 0; i < ns; i++) {
                float ry = y + i * rowH;
                boolean owned = (skinsOwned & (1 << i)) != 0;
                b.round(40, ry, VW - 80, rowH - 10, 20, i == skin ? 0x3316A34A : 0x14000000);
                int[] pc = Models.SKINS[i];
                b.round(58, ry + (rowH - 10) * 0.2f, 40, (rowH - 10) * 0.6f, 10, 0xFF000000 | pc[0]);
                b.round(70, ry + (rowH - 10) * 0.3f, 16, (rowH - 10) * 0.45f, 6, 0xFF000000 | pc[3]);
                b.textFit(Memes.SKIN_NAME[i], 116, ry + (rowH - 10) * 0.5f, 32, 330, 0xFF111827, Batch.LEFT);
                String lab;
                int col;
                if (i == skin) { lab = "USANDO"; col = 0x16A34A; }
                else if (owned) { lab = "USAR"; col = 0x2563EB; }
                else { lab = Font.PICANHA + "" + Memes.SKIN_PRICE[i]; col = bank >= Memes.SKIN_PRICE[i] ? 0xD97706 : 0x9CA3AF; }
                if (button(lab, VW - 230, ry + 8, 170, rowH - 26, col, 32) && i != skin) {
                    if (owned) {
                        skin = i;
                        store.put("skin", skin);
                    } else if (bank >= Memes.SKIN_PRICE[i]) {
                        bank -= Memes.SKIN_PRICE[i];
                        skinsOwned |= 1 << i;
                        skin = i;
                        store.put("bank", bank);
                        store.put("skins", skinsOwned);
                        store.put("skin", skin);
                        sound.play(Synth.BUY, 0.7f, 1f);
                        confetti(30);
                    }
                }
            }
        }
        if (button("VOLTAR", VW * 0.5f - 150, VH - 30 - 96 * k, 300, 88 * k, 0x4B5563, 50)) setState(MENU);
    }

    private void drawHud() {
        Batch b = batch;
        World w = world;
        if (state == PLAY && iconButton(Font.PAUSE, 64, 70, 40)) {
            setState(PAUSE);
        }
        picanhaBox(120, 38, w.coinsRun);
        // letras L-U-L-A
        for (int i = 0; i < 4; i++) {
            boolean got = i < w.nextLetter;
            float lxp = 140 + i * 50, lyp = 136;
            b.round(lxp - 21, lyp - 21, 42, 42, 12, got ? 0xFFB91C1C : 0x66000000);
            b.text(LULA, i, i + 1, lxp, lyp + 1, 34, got ? 0xFFFFD60A : 0x88FFFFFF, Batch.CENTER);
        }
        // pontos e multiplicador
        CharSequence sc = num((int) w.score);
        b.text(sc, VW - 26, 72, 72, 0xFFFFFFFF, Batch.RIGHT);
        float m = w.mult();
        if (m > 1f) {
            sb.setLength(0);
            sb.append('x');
            appendInt(sb, (int) m);
            boolean pw = w.powT[World.PW_MULT] > 0;
            float bwm = b.textWidth(sb, 40) + 30;
            b.round(VW - 26 - bwm, 112, bwm, 50, 20, pw ? 0xFFF2B705 : 0xAA0B6B2E);
            b.text(sb, VW - 26 - bwm * 0.5f, 138, 40, pw ? 0xFF111111 : 0xFFFFD60A, Batch.CENTER);
        }
        // timers de poder (canto de baixo, longe da pista a frente)
        float y = VH - 86;
        for (int i = 0; i < World.NPOW; i++) {
            float t = w.powT[i];
            if (t <= 0 || state == OVER) continue;
            float frac = t / w.powDur[i];
            b.round(24, y, 200, 50, 18, 0x99000000);
            b.icon(POW_ICON[i], 50, y + 25, 42, 0xFFFFFFFF);
            b.round(80, y + 18, 130, 14, 7, 0x55FFFFFF);
            boolean warn = t < 2f && ((int) (time * 8) & 1) == 0;
            b.round(80, y + 18, Math.max(14, 130 * frac), 14, 7, warn ? 0xFFFFFFFF : (0xFF000000 | POW_COL[i]));
            y -= 58;
        }
        // tutorial (discreto, embaixo)
        if (w.tutorial && w.dist < 330f && state == PLAY && !w.jet()) {
            String hint = hint();
            if (hint != null) {
                float pulse = 1f + (float) Math.sin(time * 8f) * 0.03f;
                float hw = Math.min(VW - 60, b.textWidth(hint, 40) + 60);
                b.round(VW * 0.5f - hw * 0.5f, VH * 0.8f - 34, hw, 68, 30, 0x88000000);
                b.textFit(hint, VW * 0.5f, VH * 0.8f, 40 * pulse, VW - 100, 0xFFFFE08A, Batch.CENTER);
            }
        }
    }

    private String hint() {
        World w = world;
        World.Obs bst = null;
        float bd = 1e9f;
        for (World.Obs o : w.obs) {
            if (!o.alive) continue;
            float d = o.g0 - w.P;
            if (d < 3f || d > 30f) continue;
            if (Math.abs(o.x - w.lane * World.LANE_W) > 0.5f) continue;
            if (d < bd) { bd = d; bst = o; }
        }
        if (bst == null) return null;
        switch (bst.type) {
            case World.O_LOW: return "DESLIZE " + Font.UP + " PARA PULAR";
            case World.O_HIGH: return "DESLIZE " + Font.DOWN + " PARA ABAIXAR";
            case World.O_RAMP: return "SUBA NA RAMPA!";
            case World.O_TRAMP: return "CAMA ELÁSTICA: SÓ PASSAR!";
            case World.O_CAR: return "PULE NO TETO DO FUSCA!";
            default: return "DESLIZE " + Font.LEFT + " " + Font.RIGHT + " PARA DESVIAR";
        }
    }

    private void drawCount() {
        int n = 3 - (int) stateT;
        if (n < 1) n = 1;
        float f = stateT - (int) stateT;
        batch.text(num(n), VW * 0.5f, VH * 0.42f, 220 * (1.3f - f * 0.3f), 0xFFFFD60A, Batch.CENTER);
    }

    private void drawPause() {
        Batch b = batch;
        b.fillRect(0, 0, VW, VH, 0x99000000);
        float top = VH * 0.16f;
        b.text("PAUSADO", VW * 0.5f, top, 110, 0xFFFFD60A, Batch.CENTER);
        b.textFit("Companheiro foi tomar um cafezinho", VW * 0.5f, top + 84, 34, VW - 60, 0xFFFFFFFF, Batch.CENTER);
        b.round(24, top + 130, VW - 48, 470, 36, 0xEEFFFFFF);
        b.text("MISSÕES", VW * 0.5f, top + 170, 36, 0xFF0B6B2E, Batch.CENTER);
        missionRows(40, top + 205, VW - 80, 110);
        float by = top + 630;
        if (button("CONTINUAR", VW * 0.5f - 220, by, 440, 116, 0x16A34A, 62)) { resume(); return; }
        if (button("MENU", VW * 0.5f - 220, by + 140, 440, 96, 0x4B5563, 54)) {
            commitRun();
            finishOver(true);
            return;
        }
        if (iconButton(muted ? Font.MUTE : Font.SOUND, VW * 0.5f, by + 310, 46)) toggleMute();
    }

    private void drawOver() {
        Batch b = batch;
        World w = world;
        if (overDelay > 0) return;
        float a = Math.min(1f, stateT * 2f);
        b.fillRect(0, 0, VW, VH, ((int) (a * 130) << 24));
        float pop = Math.min(1f, stateT * 4f);
        float sc = 0.6f + 0.4f * pop + (float) Math.sin(Math.min(1f, stateT * 4f) * Math.PI) * 0.12f;
        b.textLines(overTitle, VW * 0.5f, VH * 0.14f, 84 * sc, VW - 40, 0xFFFFD60A);
        float px0 = 50, py0 = VH * 0.25f, pw = VW - 100, ph = 500;
        b.round(px0, py0 + 10, pw, ph, 40, 0x55000000);
        b.round(px0, py0, pw, ph, 40, 0xF2FFFFFF);
        b.text("PONTOS", VW * 0.5f, py0 + 50, 38, 0xFF6B7280, Batch.CENTER);
        // contador animado
        int shown = (int) (w.score * Math.min(1f, stateT * 1.5f));
        b.text(num(shown), VW * 0.5f, py0 + 128, 110, 0xFF111827, Batch.CENTER);
        if (newRecord) {
            float pulse = 1f + (float) Math.sin(time * 6f) * 0.04f;
            b.round(px0 + 20, py0 + 196, pw - 40, 110, 26, 0xFFFFD60A);
            b.textLines(Memes.RECORD, VW * 0.5f, py0 + 251, 40 * pulse, pw - 80, 0xFF7A4B00);
        } else {
            sb.setLength(0);
            sb.append("RECORDE: ");
            appendInt(sb, best);
            b.text(sb, VW * 0.5f, py0 + 220, 40, 0xFF6B7280, Batch.CENTER);
            sb.setLength(0);
            appendInt(sb, (int) w.dist);
            sb.append(" METROS");
            b.text(sb, VW * 0.5f, py0 + 275, 36, 0xFF6B7280, Batch.CENTER);
        }
        sb.setLength(0);
        sb.append('+');
        appendInt(sb, w.coinsRun);
        sb.append(" PICANHAS");
        b.icon(Font.PICANHA, VW * 0.5f - b.textWidth(sb, 44) * 0.5f - 40, py0 + 352, 64, 0xFFFFFFFF);
        b.text(sb, VW * 0.5f + 10, py0 + 352, 44, 0xFFB45309, Batch.CENTER);
        sb.setLength(0);
        sb.append("Total: ");
        appendInt(sb, bank);
        sb.append("   Multiplicador x");
        appendInt(sb, mlvl);
        b.textFit(sb, VW * 0.5f, py0 + 408, 30, pw - 40, 0xFF6B7280, Batch.CENTER);
        int done = (mDone[0] ? 1 : 0) + (mDone[1] ? 1 : 0) + (mDone[2] ? 1 : 0);
        for (int i = 0; i < 3; i++) b.icon(mDone[i] ? Font.CHECK : Font.TARGET, VW * 0.5f - 60 + i * 60, py0 + 458, 46, 0xFFFFFFFF);

        float by = py0 + ph + 34;
        int cost = 50 << w.revives;
        if (w.revives < 3 && bank >= cost && reviveT > 0) {
            sb.setLength(0);
            sb.append("CONTINUAR ");
            sb.append(Font.PICANHA);
            appendInt(sb, cost);
            if (button(sb.toString(), VW * 0.5f - 250, by, 500, 108, 0x2563EB, 52)) {
                bank -= cost;
                store.put("bank", bank);
                w.revive();
                banked = w.coinsRun;
                setState(COUNT);
                toast("NÃO VOU PAGAR O PATO!", 0xFFFFD60A, Font.DUCK);
                return;
            }
            b.round(VW * 0.5f - 230, by + 114, 460 * (reviveT / 6f), 10, 5, 0xFF93C5FD);
            by += 136;
        }
        if (button("DE NOVO", VW * 0.5f - 250, by, 500, 108, 0x16A34A, 60)) { restart(); return; }
        if (button("MENU", VW * 0.5f - 250, by + 126, 500, 88, 0x4B5563, 50)) { finishOver(true); }
    }
}
