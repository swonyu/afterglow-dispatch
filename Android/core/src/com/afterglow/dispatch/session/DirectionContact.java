package com.afterglow.dispatch.session;

/** One direction owns one touch stream; session interruptions invalidate later events. */
public final class DirectionContact {
    public enum Move { NONE, HOP, RELEASE }
    public enum End { IGNORE, CANCELLED, RELEASE, STEP }
    private int pointer = -1;
    private long downTime, generation;
    private float originY;
    private boolean hopped;

    public boolean begin(int pointerId, long streamDownTime, float y, long inputGeneration) {
        cancel();
        if (pointerId < 0 || streamDownTime < 0 || !Float.isFinite(y)) return false;
        pointer = pointerId; downTime = streamDownTime; originY = y;
        generation = inputGeneration;
        return true;
    }
    public int pointerId() { return pointer; }
    public boolean active() { return pointer >= 0; }
    public boolean ownsStream(long streamDownTime) { return active() && downTime == streamDownTime; }

    public Move move(int observedPointer, long streamDownTime, float y, float threshold,
                     long inputGeneration, boolean acceptsInput) {
        if (!ownsStream(streamDownTime)) return Move.NONE;
        if (observedPointer != pointer || generation != inputGeneration || !acceptsInput
                || !Float.isFinite(y) || !Float.isFinite(threshold) || threshold <= 0) {
            cancel(); return Move.RELEASE;
        }
        // Retain the touch outside the view so an upward swipe near its top edge can hop.
        if (!hopped && originY - y > threshold) { hopped = true; return Move.HOP; }
        return Move.NONE;
    }

    public End end(int observedPointer, long streamDownTime, long inputGeneration,
                   boolean acceptsInput, boolean stepControls) {
        if (!ownsStream(streamDownTime) || observedPointer != pointer) return End.IGNORE;
        boolean current = acceptsInput && generation == inputGeneration;
        boolean step = current && stepControls && !hopped;
        cancel();
        if (!current) return End.CANCELLED;
        return step ? End.STEP : End.RELEASE;
    }

    public void cancel() { pointer = -1; hopped = false; }
}
