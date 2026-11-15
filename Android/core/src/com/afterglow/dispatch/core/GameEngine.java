package com.afterglow.dispatch.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Objects;
import java.util.Set;
import com.afterglow.dispatch.core.Geometry.*;

/**
 * Single-threaded fixed-tick simulation ported from the preserved Swift value type.
 * Physics uses double precision and all unbounded counters use 64-bit long.
 * Rendering, clocks, persistence, sound, lifecycle and accessibility belong to the app.
 */
public strictfp final class GameEngine {
    public static final double WORLD_WIDTH = 360.0;
    public static final double WORLD_HEIGHT = 400.0;
    public static final double PLAYER_WIDTH = 20.0;
    public static final double PLAYER_HEIGHT = 26.0;
    public static final double FIXED_DELTA = 1.0 / 60.0;
    public static final int MAX_RECORDING_FRAMES = 7200;
    public static final double RUN_SPEED = 125.0;
    public static final double JUMP_SPEED = 330.0;
    public static final double GRAVITY = 900.0;
    private static final double FALL_BOUNDARY = -60.0;

    private int roomIndex;
    private Player player;
    private List<EchoFrame> echoFrames = Collections.emptyList();
    private ArrayList<EchoFrame> recording = new ArrayList<>();
    private long tick;
    private long attempts = 1;
    private long echoesCreated;
    private boolean stampsCollected;
    private boolean completed;
    private Set<Integer> activePlateIDs = Collections.emptySet();
    private int coyoteFrames;
    private int bufferedJumpFrames;
    private long echoTick;
    private int echoCursor;
    private long echoFrameAge;
    private long recordingTickCount = 1;
    private boolean ridingEcho;

    public GameEngine() { this(0); }
    public GameEngine(int roomIndex) {
        this.roomIndex = Math.min(Math.max(0, roomIndex), LevelCatalog.levels().size() - 1);
        Point spawn = getRoom().spawn;
        player = new Player(spawn.x, spawn.y);
        recording.add(new EchoFrame(spawn.x, spawn.y));
        updatePlates();
    }

    public int getRoomIndex() { return roomIndex; }
    public Room getRoom() { return LevelCatalog.levels().get(roomIndex); }
    public Player getPlayer() { return player; }
    /** Immutable banked route; later bank/clear operations replace, rather than mutate, it. */
    public List<EchoFrame> getEchoFrames() { return echoFrames; }
    /** Detached read-only value, preserving the Swift recording's value semantics. */
    public List<EchoFrame> getRecording() {
        return Collections.unmodifiableList(new ArrayList<>(recording));
    }
    public long getTick() { return tick; }
    public long getAttempts() { return attempts; }
    public long getEchoesCreated() { return echoesCreated; }
    public boolean isStampsCollected() { return stampsCollected; }
    public boolean isCompleted() { return completed; }
    public Set<Integer> getActivePlateIDs() { return activePlateIDs; }
    public boolean isGateOpen() {
        for (Plate plate : getRoom().plates) if (!activePlateIDs.contains(plate.id)) return false;
        return true;
    }
    public EchoFrame getEchoFrame() {
        return echoFrames.isEmpty() ? null : echoFrames.get(Math.min(echoCursor, echoFrames.size() - 1));
    }
    public double getEchoProgress() {
        long duration = 0;
        for (EchoFrame frame : echoFrames) duration += frame.duration;
        return duration > 1 ? Math.min(1, (double) echoTick / (double) (duration - 1))
                : (echoFrames.isEmpty() ? 0 : 1);
    }
    public double getRecordingSeconds() { return (double) recordingTickCount / 60; }
    public boolean isRecordingFull() { return recording.size() >= MAX_RECORDING_FRAMES; }
    public boolean canBankEcho() { return recordingTickCount > 1 && !completed; }
    public double getTime() { return (double) tick / 60; }

    public void step(double move) { step(move, false); }

    /** Exactly one 1/60-second simulation tick. Completed rooms do not advance. */
    public void step(double move, boolean jump) {
        if (completed) return;
        final double dt = FIXED_DELTA;
        final double input = Double.isFinite(move) ? Math.min(1, Math.max(-1, move)) : 0;
        if (jump) bufferedJumpFrames = 8;
        else bufferedJumpFrames = Math.max(0, bufferedJumpFrames - 1);
        if (player.grounded) coyoteFrames = 6;
        else coyoteFrames = Math.max(0, coyoteFrames - 1);

        double x = player.x, y = player.y, vx = player.vx, vy = player.vy;
        int facing = player.facing;
        boolean grounded = player.grounded;
        boolean jumpedThisStep = false;
        if (bufferedJumpFrames > 0 && coyoteFrames > 0) {
            jumpedThisStep = true;
            vy = JUMP_SPEED;
            grounded = false;
            coyoteFrames = 0;
            bufferedJumpFrames = 0;
            ridingEcho = false;
        }

        EchoFrame oldEcho = getEchoFrame();
        echoTick++;
        if (!echoFrames.isEmpty()) {
            if (echoFrameAge + 1 < echoFrames.get(echoCursor).duration) echoFrameAge++;
            else if (echoCursor < echoFrames.size() - 1) {
                echoCursor++;
                echoFrameAge = 0;
            }
        }
        EchoFrame newEcho = getEchoFrame();
        final double oldY = y;
        if (ridingEcho && oldEcho != null && newEcho != null) {
            x += newEcho.x - oldEcho.x;
            y += newEcho.y - oldEcho.y;
        }

        final double targetVX = input * RUN_SPEED;
        final double acceleration = Math.abs(input) > 0.01 ? 1500.0 : 1800.0;
        final double deltaVX = Math.max(-acceleration * dt,
                Math.min(acceleration * dt, targetVX - vx));
        vx += deltaVX;
        if (input != 0) facing = input < 0 ? -1 : 1;
        x += vx * dt;
        x = Math.max(0, Math.min(WORLD_WIDTH - PLAYER_WIDTH, x));
        vy -= GRAVITY * dt;
        y += vy * dt;
        grounded = false;
        ridingEcho = false;

        boolean hasLanding = false;
        double highestLanding = 0;
        boolean landingIsEcho = false;
        // Platforms and echoes are one-way: upward travel from below remains possible.
        if (vy <= 0) {
            for (Platform platform : getRoom().platforms) {
                Rect rect = platform.rect;
                if (x + PLAYER_WIDTH > rect.x + 0.1 && x < rect.getMaxX() - 0.1
                        && oldY >= rect.getMaxY() - 0.1 && y <= rect.getMaxY()) {
                    if (!hasLanding || rect.getMaxY() > highestLanding) {
                        hasLanding = true;
                        highestLanding = rect.getMaxY();
                        landingIsEcho = false;
                    }
                }
            }
        }
        // Relative vertical sweep is essential when an echo rises faster than the courier.
        if (!jumpedThisStep && oldEcho != null && newEcho != null
                && y - oldY <= newEcho.y - oldEcho.y
                && x + PLAYER_WIDTH > newEcho.x + 1 && x < newEcho.x + PLAYER_WIDTH - 1
                && oldY >= oldEcho.y + PLAYER_HEIGHT - 1
                && y <= newEcho.y + PLAYER_HEIGHT && newEcho.y + PLAYER_HEIGHT > 0) {
            double top = newEcho.y + PLAYER_HEIGHT;
            if (!hasLanding || top > highestLanding) {
                hasLanding = true;
                highestLanding = top;
                landingIsEcho = true;
            }
        }
        if (hasLanding) {
            y = highestLanding;
            vy = 0;
            grounded = true;
            ridingEcho = landingIsEcho;
        }
        player = new Player(x, y, vx, vy, grounded, facing);
        tick++;

        if (!isRecordingFull()) {
            EchoFrame frame = new EchoFrame(x, y, facing, grounded, 1);
            EchoFrame last = recording.isEmpty() ? null : recording.get(recording.size() - 1);
            if (last != null && last.x == frame.x && last.y == frame.y
                    && last.facing == frame.facing && last.grounded == frame.grounded) {
                recording.set(recording.size() - 1,
                        new EchoFrame(last.x, last.y, last.facing, last.grounded, last.duration + 1));
            } else recording.add(frame);
            recordingTickCount++;
        }
        updatePlates();
        Point stamp = getRoom().stamp;
        if (stamp != null && player.getRect().intersects(new Rect(stamp.x - 9, stamp.y - 9, 18, 18))) {
            stampsCollected = true;
        }
        if (player.getRect().intersects(getRoom().goal) && isGateOpen()) completed = true;
        if (player.y < FALL_BOUNDARY) retry();
    }

    /** Banks the exact recorded route; the echo holds its final pose after replay. */
    public void bankEcho() {
        if (!canBankEcho()) return;
        echoFrames = Collections.unmodifiableList(new ArrayList<>(recording));
        echoesCreated++;
        resetRun();
    }
    /** Keeps the banked route and collected stamp; increments attempts once. */
    public void retry() {
        if (completed) return;
        attempts++;
        resetRun();
    }
    /** Removes only the banked route. It does not clear campaign/stamp state. */
    public void clearEcho() {
        if (completed) return;
        echoFrames = Collections.emptyList();
        resetRun();
    }
    private void resetRun() {
        Point spawn = getRoom().spawn;
        player = new Player(spawn.x, spawn.y);
        recording = new ArrayList<>();
        recording.add(new EchoFrame(player.x, player.y));
        echoTick = 0;
        echoCursor = 0;
        echoFrameAge = 0;
        recordingTickCount = 1;
        coyoteFrames = 0;
        bufferedJumpFrames = 0;
        ridingEcho = false;
        updatePlates();
    }
    private void updatePlates() {
        Set<Integer> active = new LinkedHashSet<>();
        EchoFrame echo = getEchoFrame();
        for (Plate plate : getRoom().plates) {
            Rect rect = plate.rect;
            boolean courierOn = player.x + PLAYER_WIDTH > rect.x && player.x < rect.getMaxX()
                    && Math.abs(player.y - rect.y) < 7;
            boolean echoOn = echo != null && echo.x + PLAYER_WIDTH > rect.x
                    && echo.x < rect.getMaxX() && Math.abs(echo.y - rect.y) < 7;
            if (courierOn || echoOn) active.add(plate.id);
        }
        activePlateIDs = Collections.unmodifiableSet(active);
    }

    /**
     * Detached DTO for a platform-specific codec. Every field is required in a full snapshot.
     * Immutable pose values may be shared safely; all collections are independent mutable copies.
     * Decode into this DTO, then call restore(). Never construct live state from unvalidated JSON.
     */
    public static final class Snapshot {
        public int roomIndex;
        public Player player;
        public List<EchoFrame> echoFrames = new ArrayList<>();
        public List<EchoFrame> recording = new ArrayList<>();
        public long tick, attempts, echoesCreated;
        public boolean stampsCollected, completed;
        public Set<Integer> activePlateIDs = new LinkedHashSet<>();
        public int coyoteFrames, bufferedJumpFrames;
        public long echoTick;
        public int echoCursor;
        public long echoFrameAge, recordingTickCount;
        public boolean ridingEcho;

        public Snapshot copy() {
            Snapshot s = new Snapshot();
            s.roomIndex = roomIndex; s.player = player;
            s.echoFrames = echoFrames == null ? null : new ArrayList<>(echoFrames);
            s.recording = recording == null ? null : new ArrayList<>(recording);
            s.tick = tick; s.attempts = attempts; s.echoesCreated = echoesCreated;
            s.stampsCollected = stampsCollected; s.completed = completed;
            s.activePlateIDs = activePlateIDs == null ? null : new LinkedHashSet<>(activePlateIDs);
            s.coyoteFrames = coyoteFrames; s.bufferedJumpFrames = bufferedJumpFrames;
            s.echoTick = echoTick; s.echoCursor = echoCursor; s.echoFrameAge = echoFrameAge;
            s.recordingTickCount = recordingTickCount; s.ridingEcho = ridingEcho;
            return s;
        }
        @Override public boolean equals(Object value) {
            if (!(value instanceof Snapshot)) return false;
            Snapshot s = (Snapshot) value;
            return roomIndex == s.roomIndex && Objects.equals(player, s.player)
                    && Objects.equals(echoFrames, s.echoFrames) && Objects.equals(recording, s.recording)
                    && tick == s.tick && attempts == s.attempts && echoesCreated == s.echoesCreated
                    && stampsCollected == s.stampsCollected && completed == s.completed
                    && Objects.equals(activePlateIDs, s.activePlateIDs)
                    && coyoteFrames == s.coyoteFrames && bufferedJumpFrames == s.bufferedJumpFrames
                    && echoTick == s.echoTick && echoCursor == s.echoCursor
                    && echoFrameAge == s.echoFrameAge && recordingTickCount == s.recordingTickCount
                    && ridingEcho == s.ridingEcho;
        }
        @Override public int hashCode() {
            return Objects.hash(roomIndex, player, echoFrames, recording, tick, attempts,
                    echoesCreated, stampsCollected, completed, activePlateIDs, coyoteFrames,
                    bufferedJumpFrames, echoTick, echoCursor, echoFrameAge, recordingTickCount, ridingEcho);
        }
    }

    public Snapshot snapshot() {
        Snapshot s = new Snapshot();
        s.roomIndex = roomIndex; s.player = player;
        s.echoFrames = new ArrayList<>(echoFrames); s.recording = new ArrayList<>(recording);
        s.tick = tick; s.attempts = attempts; s.echoesCreated = echoesCreated;
        s.stampsCollected = stampsCollected; s.completed = completed;
        s.activePlateIDs = new LinkedHashSet<>(activePlateIDs);
        s.coyoteFrames = coyoteFrames; s.bufferedJumpFrames = bufferedJumpFrames;
        s.echoTick = echoTick; s.echoCursor = echoCursor; s.echoFrameAge = echoFrameAge;
        s.recordingTickCount = recordingTickCount; s.ridingEcho = ridingEcho;
        return s;
    }

    public GameEngine deepCopy() { return new GameEngine(snapshot()); }

    private GameEngine(Snapshot s) {
        roomIndex = s.roomIndex; player = s.player;
        echoFrames = Collections.unmodifiableList(new ArrayList<>(s.echoFrames));
        recording = new ArrayList<>(s.recording);
        tick = s.tick; attempts = s.attempts; echoesCreated = s.echoesCreated;
        stampsCollected = s.stampsCollected; completed = s.completed;
        activePlateIDs = Collections.unmodifiableSet(new LinkedHashSet<>(s.activePlateIDs));
        coyoteFrames = s.coyoteFrames; bufferedJumpFrames = s.bufferedJumpFrames;
        echoTick = s.echoTick; echoCursor = s.echoCursor; echoFrameAge = s.echoFrameAge;
        recordingTickCount = s.recordingTickCount; ridingEcho = s.ridingEcho;
    }

    /** Fail-closed restore with the exact Swift envelope bounds. Invalid data returns null. */
    public static GameEngine restore(Snapshot raw) {
        try {
            if (raw == null || raw.roomIndex < 0 || raw.roomIndex >= LevelCatalog.levels().size()
                    || raw.player == null || raw.echoFrames == null || raw.recording == null
                    || raw.activePlateIDs == null || raw.echoFrames.size() > MAX_RECORDING_FRAMES
                    || raw.recording.isEmpty() || raw.recording.size() > MAX_RECORDING_FRAMES
                    || raw.activePlateIDs.size() > LevelCatalog.levels().get(raw.roomIndex).plates.size()) {
                return null;
            }
            Snapshot s = raw.copy();
            long half = Long.MAX_VALUE / 2;
            if (s.tick < 0 || s.tick >= half || s.attempts <= 0 || s.attempts >= half
                    || s.echoesCreated < 0 || s.echoesCreated >= half
                    || s.echoTick < 0 || s.echoTick > s.tick
                    || s.echoCursor < 0 || s.echoCursor >= Math.max(1, s.echoFrames.size())
                    || s.echoFrameAge < 0 || s.coyoteFrames < 0 || s.coyoteFrames > 6
                    || s.bufferedJumpFrames < 0 || s.bufferedJumpFrames > 8
                    || s.recordingTickCount < 1 || s.recordingTickCount >= half
                    || s.recordingTickCount > s.tick + 1) return null;
            double elapsedTicks = (double) s.tick + 1;
            double renderingLimit = (double) (Long.MAX_VALUE / 1024);
            double maximumY = Math.min(renderingLimit,
                    WORLD_HEIGHT + elapsedTicks * (PLAYER_HEIGHT + JUMP_SPEED * FIXED_DELTA));
            double maximumFallSpeed = Math.min(renderingLimit,
                    Math.max(JUMP_SPEED, elapsedTicks * GRAVITY * FIXED_DELTA));
            Player p = s.player;
            if (!validPose(p.x, p.y, p.facing, maximumY)
                    || !Double.isFinite(p.vx) || Math.abs(p.vx) > RUN_SPEED
                    || !Double.isFinite(p.vy) || p.vy < -maximumFallSpeed || p.vy > JUMP_SPEED
                    || (p.grounded && p.vy != 0)) return null;
            Set<Integer> allowed = new LinkedHashSet<>();
            for (Plate plate : LevelCatalog.levels().get(s.roomIndex).plates) allowed.add(plate.id);
            if (!allowed.containsAll(s.activePlateIDs)) return null;
            for (EchoFrame frame : s.echoFrames) if (!validFrame(frame, maximumY)) return null;
            long recordedDuration = 0;
            for (EchoFrame frame : s.recording) {
                if (!validFrame(frame, maximumY)) return null;
                // 7200 * (Long.MAX_VALUE / 100000) cannot overflow long.
                recordedDuration += frame.duration;
            }
            if ((s.echoFrames.isEmpty() ? s.echoFrameAge != 0
                    : s.echoFrameAge >= s.echoFrames.get(s.echoCursor).duration)
                    || s.recordingTickCount != recordedDuration) return null;
            if (s.ridingEcho) {
                EchoFrame echo = s.echoFrames.isEmpty() ? null : s.echoFrames.get(s.echoCursor);
                if (echo == null || !p.grounded || p.vy != 0
                        || p.y != echo.y + PLAYER_HEIGHT
                        || p.x + PLAYER_WIDTH <= echo.x + 1
                        || p.x >= echo.x + PLAYER_WIDTH - 1) return null;
            }
            return new GameEngine(s);
        } catch (RuntimeException invalid) {
            // Also reject malformed raw Java collections supplied by a platform codec.
            return null;
        }
    }

    private static boolean validPose(double x, double y, int facing, double maximumY) {
        return Double.isFinite(x) && Double.isFinite(y) && x >= 0 && x <= WORLD_WIDTH - PLAYER_WIDTH
                && y >= FALL_BOUNDARY && y <= maximumY && (facing == -1 || facing == 1);
    }
    private static boolean validFrame(EchoFrame frame, double maximumY) {
        return frame != null && validPose(frame.x, frame.y, frame.facing, maximumY)
                && frame.duration > 0 && frame.duration <= Long.MAX_VALUE / 100000;
    }
    @Override public boolean equals(Object value) {
        return value instanceof GameEngine && snapshot().equals(((GameEngine) value).snapshot());
    }
    @Override public int hashCode() { return snapshot().hashCode(); }
    @Override public String toString() {
        return "GameEngine{room=" + (roomIndex + 1) + ",tick=" + tick + ",attempts=" + attempts
                + ",stamp=" + stampsCollected + ",completed=" + completed + "," + player + "}";
    }
}
