package com.afterglow.dispatch.core;

/** Independent holds: opposite holds are neutral and releases cannot clear another finger. */
public final class DirectionalInput {
    private boolean leftHeld, rightHeld;
    private double nudgeDirection;
    private int nudgeTicks;

    public double getDirection() {
        if (leftHeld || rightHeld) return leftHeld == rightHeld ? 0 : (leftHeld ? -1 : 1);
        return nudgeTicks > 0 ? nudgeDirection : 0;
    }
    public void press(double direction) {
        if (direction != -1 && direction != 1) return;
        if (direction < 0) leftHeld = true; else rightHeld = true;
        nudgeDirection = 0;
        nudgeTicks = 0;
    }
    public void release(double direction) {
        if (direction != -1 && direction != 1) return;
        if (direction < 0) leftHeld = false; else rightHeld = false;
    }
    public void nudge(double direction) { nudge(direction, 14); }
    public void nudge(double direction, int ticks) {
        if (leftHeld || rightHeld || (direction != -1 && direction != 1) || ticks <= 0) return;
        nudgeDirection = direction;
        nudgeTicks = ticks;
    }
    public void tick() {
        if (nudgeTicks <= 0) return;
        nudgeTicks--;
        if (nudgeTicks == 0) nudgeDirection = 0;
    }
    public void reset() {
        leftHeld = false; rightHeld = false; nudgeDirection = 0; nudgeTicks = 0;
    }
}
