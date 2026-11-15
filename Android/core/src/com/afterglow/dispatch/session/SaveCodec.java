package com.afterglow.dispatch.session;

import java.io.*;
import java.util.zip.CRC32;
import com.afterglow.dispatch.core.*;
import com.afterglow.dispatch.core.Geometry.*;

/** Bounded binary format with explicit version and checksum; no Java object deserialization. */
public final class SaveCodec {
    private SaveCodec() {}
    public static final int MAX_BYTES = 2 * 1024 * 1024;
    private static final int MAGIC = 0x41464453; // AFDS
    public enum Kind { VALID, RECOVERABLE, UNSUPPORTED, CORRUPT }
    public static final class Decoded {
        public final Kind kind;
        public final CampaignState state;
        private Decoded(Kind kind, CampaignState state) { this.kind = kind; this.state = state; }
        public boolean usable() { return kind == Kind.VALID || kind == Kind.RECOVERABLE; }
    }

    public static byte[] encode(CampaignState state) throws IOException {
        // Revalidate even a caller-mutated detached checkpoint before overwriting anything.
        CampaignState value = new CampaignState(state.engine, state.completedCount, state.stampMask,
                state.settings, state.onboarded);
        ByteArrayOutputStream bodyBytes = new ByteArrayOutputStream();
        try (DataOutputStream body = new DataOutputStream(bodyBytes)) {
            body.writeInt(value.completedCount); body.writeLong(value.stampMask);
            body.writeBoolean(value.onboarded);
            CourierSettings s = value.settings;
            body.writeBoolean(s.sound); body.writeBoolean(s.haptics);
            body.writeBoolean(s.gentleSpeed); body.writeBoolean(s.reducedMotion);
            body.writeBoolean(s.stepControls);
            byte[] snapshot = encodeEngine(value.engine.snapshot());
            body.writeInt(snapshot.length); body.write(snapshot);
        }
        byte[] payload = bodyBytes.toByteArray();
        if (payload.length > MAX_BYTES - 20) throw new IOException("Checkpoint exceeds bounded size");
        CRC32 crc = new CRC32(); crc.update(payload);
        ByteArrayOutputStream bytes = new ByteArrayOutputStream(payload.length + 20);
        try (DataOutputStream out = new DataOutputStream(bytes)) {
            out.writeInt(MAGIC); out.writeInt(1); out.writeInt(payload.length);
            out.writeLong(crc.getValue()); out.write(payload);
        }
        return bytes.toByteArray();
    }

    public static Decoded decode(byte[] bytes) {
        if (bytes == null || bytes.length < 8 || bytes.length > MAX_BYTES) return bad(Kind.CORRUPT);
        try (DataInputStream envelope = new DataInputStream(new ByteArrayInputStream(bytes))) {
            if (envelope.readInt() != MAGIC) return bad(Kind.CORRUPT);
            if (envelope.readInt() != 1) return bad(Kind.UNSUPPORTED);
            int length = envelope.readInt(); long expected = envelope.readLong();
            if (length < 0 || length != envelope.available()) return bad(Kind.CORRUPT);
            byte[] payload = new byte[length]; envelope.readFully(payload);
            CRC32 crc = new CRC32(); crc.update(payload);
            if (crc.getValue() != expected) return bad(Kind.CORRUPT);
            DataInputStream in = new DataInputStream(new ByteArrayInputStream(payload));
            int completed = in.readInt(); long stamps = in.readLong();
            boolean onboarded = bool(in);
            CourierSettings settings = new CourierSettings(bool(in), bool(in), bool(in), bool(in), bool(in));
            int engineLength = in.readInt();
            if (engineLength < 0 || engineLength != in.available()) return bad(Kind.CORRUPT);
            byte[] engineData = new byte[engineLength]; in.readFully(engineData);
            GameEngine engine = null;
            try { engine = GameEngine.restore(decodeEngine(engineData)); }
            catch (IOException | RuntimeException invalidSnapshot) { /* Campaign remains independently checked below. */ }
            boolean recovered = engine == null || engine.getRoomIndex() > Math.min(completed, 11)
                    || (engine.isCompleted() && engine.getRoomIndex() >= completed);
            if (recovered) engine = new GameEngine(Math.min(completed, 11));
            CampaignState state = new CampaignState(engine, completed, stamps, settings, onboarded);
            return new Decoded(recovered ? Kind.RECOVERABLE : Kind.VALID, state);
        } catch (IOException | RuntimeException invalid) { return bad(Kind.CORRUPT); }
    }
    private static Decoded bad(Kind kind) { return new Decoded(kind, null); }
    private static boolean bool(DataInputStream in) throws IOException {
        int value = in.readUnsignedByte();
        if (value > 1) throw new IOException("Invalid Boolean");
        return value == 1;
    }
    private static byte[] encodeEngine(GameEngine.Snapshot s) throws IOException {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        try (DataOutputStream out = new DataOutputStream(bytes)) {
            out.writeInt(s.roomIndex);
            Player p = s.player;
            out.writeDouble(p.x); out.writeDouble(p.y); out.writeDouble(p.vx); out.writeDouble(p.vy);
            out.writeBoolean(p.grounded); out.writeInt(p.facing);
            frames(out, s.echoFrames); frames(out, s.recording);
            out.writeLong(s.tick); out.writeLong(s.attempts); out.writeLong(s.echoesCreated);
            out.writeBoolean(s.stampsCollected); out.writeBoolean(s.completed);
            out.writeInt(s.activePlateIDs.size());
            for (int id : s.activePlateIDs) out.writeInt(id);
            out.writeInt(s.coyoteFrames); out.writeInt(s.bufferedJumpFrames);
            out.writeLong(s.echoTick); out.writeInt(s.echoCursor); out.writeLong(s.echoFrameAge);
            out.writeLong(s.recordingTickCount); out.writeBoolean(s.ridingEcho);
        }
        return bytes.toByteArray();
    }
    private static void frames(DataOutputStream out, java.util.List<EchoFrame> frames) throws IOException {
        out.writeInt(frames.size());
        for (EchoFrame f : frames) {
            out.writeDouble(f.x); out.writeDouble(f.y); out.writeInt(f.facing);
            out.writeBoolean(f.grounded); out.writeLong(f.duration);
        }
    }
    private static void frames(DataInputStream in, java.util.List<EchoFrame> frames) throws IOException {
        int count = in.readInt();
        if (count < 0 || count > GameEngine.MAX_RECORDING_FRAMES || count > in.available() / 29)
            throw new IOException("Invalid route size");
        for (int i = 0; i < count; i++) frames.add(new EchoFrame(in.readDouble(), in.readDouble(),
                in.readInt(), bool(in), in.readLong()));
    }
    private static GameEngine.Snapshot decodeEngine(byte[] bytes) throws IOException {
        DataInputStream in = new DataInputStream(new ByteArrayInputStream(bytes));
        GameEngine.Snapshot s = new GameEngine.Snapshot();
        s.roomIndex = in.readInt();
        s.player = new Player(in.readDouble(), in.readDouble(), in.readDouble(), in.readDouble(), bool(in), in.readInt());
        frames(in, s.echoFrames); frames(in, s.recording);
        s.tick = in.readLong(); s.attempts = in.readLong(); s.echoesCreated = in.readLong();
        s.stampsCollected = bool(in); s.completed = bool(in);
        int plates = in.readInt();
        if (plates < 0 || plates > 12) throw new IOException("Invalid relays");
        for (int i = 0; i < plates; i++) if (!s.activePlateIDs.add(in.readInt())) throw new IOException("Repeated relay");
        s.coyoteFrames = in.readInt(); s.bufferedJumpFrames = in.readInt();
        s.echoTick = in.readLong(); s.echoCursor = in.readInt(); s.echoFrameAge = in.readLong();
        s.recordingTickCount = in.readLong(); s.ridingEcho = bool(in);
        if (in.available() != 0) throw new IOException("Trailing snapshot bytes");
        return s;
    }
}
