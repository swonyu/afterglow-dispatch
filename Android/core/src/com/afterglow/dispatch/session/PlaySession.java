package com.afterglow.dispatch.session;

import com.afterglow.dispatch.core.*;

/** Single UI-thread controller. Real time stops behind every overlay and on interruption. */
public final class PlaySession {
    public enum Action { LEFT, RIGHT, HOP, WAIT, BANK, RETRY, CLEAR }
    public GameEngine engine;
    public final CourierSettings settings;
    public int completedCount;
    public long stampMask;
    public boolean onboarded;
    private final DirectionalInput direction = new DirectionalInput();
    private boolean playing, paused = true, exploration, wantsJump;
    private double accumulator;
    private long inputGeneration;

    public PlaySession(CampaignState state) {
        engine = state.engine.deepCopy(); settings = state.settings.copy();
        completedCount = state.completedCount; stampMask = state.stampMask;
        onboarded = state.onboarded;
    }
    public boolean usesStepControls() { return settings.stepControls || exploration; }
    public boolean isPlaying() { return playing; }
    public boolean isPaused() { return paused; }
    public boolean acceptsInput() { return playing && !paused && !engine.isCompleted(); }
    public long inputGeneration() { return inputGeneration; }
    public int unlockedRoom() { return Math.min(completedCount, LevelCatalog.levels().size() - 1); }
    public int stampCount() { return Long.bitCount(stampMask); }
    public void setTouchExploration(boolean enabled) { exploration = enabled; clearInput(); }
    public void start() { playing = true; paused = false; clearInput(); }
    public boolean openRoom(int index) {
        if (index < 0 || index > unlockedRoom()) return false;
        engine = new GameEngine(index); start(); return true;
    }
    public void pause() { paused = true; clearInput(); }
    public void home() { playing = false; pause(); }
    public void resume() { if (playing) { paused = false; clearInput(); } }
    public void clearInput() { direction.reset(); wantsJump = false; accumulator = 0; inputGeneration++; }
    public void press(int move) { if (acceptsInput() && !usesStepControls()) direction.press(move); }
    public void release(int move) { direction.release(move); }
    public void directedHop(int move) {
        if (!acceptsInput()) return;
        if (usesStepControls()) step(move, true); else wantsJump = true;
    }
    public void perform(Action action) {
        if (!acceptsInput()) return;
        switch (action) {
            case LEFT: if (usesStepControls()) step(-1, false); else direction.nudge(-1); break;
            case RIGHT: if (usesStepControls()) step(1, false); else direction.nudge(1); break;
            case HOP: if (usesStepControls()) step(0, true); else wantsJump = true; break;
            case WAIT: if (usesStepControls()) step(0, false); break;
            case BANK: engine.bankEcho(); clearInput(); break;
            case RETRY: engine.retry(); clearInput(); break;
            case CLEAR: engine.clearEcho(); clearInput(); break;
        }
    }
    private void step(int move, boolean jump) {
        for (int tick = 0; tick < 12 && acceptsInput(); tick++) simulate(move, jump && tick == 0);
    }
    public void advance(double elapsedSeconds) {
        if (!acceptsInput() || usesStepControls()) { accumulator = 0; return; }
        if (!Double.isFinite(elapsedSeconds) || elapsedSeconds < 0) return;
        accumulator += Math.min(elapsedSeconds, .08) * (settings.gentleSpeed ? .65 : 1);
        while (accumulator >= GameEngine.FIXED_DELTA && acceptsInput()) {
            accumulator -= GameEngine.FIXED_DELTA;
            simulate(direction.getDirection(), wantsJump);
            wantsJump = false; direction.tick();
        }
    }
    private void simulate(double move, boolean jump) {
        engine.step(move, jump);
        if (engine.isCompleted()) {
            completedCount = Math.max(completedCount, engine.getRoomIndex() + 1);
            if (engine.isStampsCollected()) stampMask |= 1L << engine.getRoomIndex();
            clearInput();
        }
    }
    public CampaignState checkpoint() {
        return new CampaignState(engine, completedCount, stampMask, settings, onboarded);
    }
}
