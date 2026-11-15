package com.afterglow.dispatch.session;

import java.io.*;
import java.nio.channels.*;
import java.nio.file.*;
import java.util.Arrays;

/**
 * App-private two-generation save journal. Each primary replacement is an atomic rename
 * after file sync. Unknown formats, conflicting sources and unverified writes fail closed.
 * Physical power-loss guarantees still require device/filesystem testing.
 */
public final class SaveRepository {
    public interface FaultInjector { void at(String phase) throws IOException; }
    private static final FaultInjector NO_FAULT = phase -> {};
    private final Path directory, primary, previous, original, lockPath;
    private final FaultInjector faults;
    private byte[] expectedPrimary, expectedPrevious, retainedOriginal;
    private boolean loaded, writable, recovered;
    private CampaignState loadedState;
    private String notice;

    public SaveRepository(Path directory) { this(directory, NO_FAULT); }
    /** Fault injection is used only by the host persistence tests. */
    public SaveRepository(Path directory, FaultInjector faults) {
        this.directory = directory; this.faults = faults;
        primary = directory.resolve("delivery.afds"); previous = directory.resolve("delivery.previous.afds");
        original = directory.resolve("delivery.recovery-original.afds"); lockPath = directory.resolve("delivery.lock");
    }
    public synchronized String notice() { return notice; }
    public synchronized boolean canSave() { return loaded && writable; }

    public synchronized CampaignState load() {
        if (loaded) return loadedState;
        loaded = true; loadedState = CampaignState.fresh();
        try {
            Files.createDirectories(directory);
            try (FileChannel channel = FileChannel.open(lockPath, StandardOpenOption.CREATE, StandardOpenOption.WRITE);
                 FileLock held = channel.tryLock()) {
                if (held == null) throw new IOException("Another save writer is active");
                expectedPrimary = read(primary);
                SaveCodec.Decoded decoded = SaveCodec.decode(expectedPrimary);
                if (decoded.kind == SaveCodec.Kind.UNSUPPORTED) {
                    protect("This save belongs to a different app version. It has been kept unchanged. This session will not save.");
                    return loadedState;
                }
                if (decoded.kind == SaveCodec.Kind.VALID) {
                    loadedState = decoded.state;
                    byte[] older = read(previous);
                    expectedPrevious = older;
                    if (SaveCodec.decode(older).kind == SaveCodec.Kind.UNSUPPORTED) {
                        protect("A checkpoint from a different app version is protected. This session will not replace it.");
                        return loadedState;
                    }
                    writable = true; return loadedState;
                }
                byte[] older = read(previous);
                expectedPrevious = older;
                if (expectedPrimary == null && older == null) { writable = true; return loadedState; }
                SaveCodec.Decoded fallback = SaveCodec.decode(older);
                if (fallback.kind == SaveCodec.Kind.UNSUPPORTED) {
                    if (decoded.usable()) loadedState = decoded.state;
                    protect("A checkpoint from a different app version is protected. Recovered progress is playable, but this session will not replace either save.");
                    return loadedState;
                }
                CampaignState candidate = decoded.usable() ? decoded.state : (fallback.usable() ? fallback.state : null);
                if (candidate == null) {
                    protect("Your existing save could not be read and has been kept unchanged. This session will not save.");
                    return loadedState;
                }
                loadedState = candidate;
                if (expectedPrimary != null) {
                    byte[] existingOriginal = read(original);
                    if (existingOriginal != null && !Arrays.equals(existingOriginal, expectedPrimary)) {
                        protect("A different recovery backup is already protected. Recovered progress is playable, but this session will not save.");
                        return loadedState;
                    }
                    if (existingOriginal == null) writeAtomic(original, expectedPrimary, "recovery");
                    if (!Arrays.equals(read(original), expectedPrimary)) throw new IOException("Recovery copy was not verified");
                    retainedOriginal = expectedPrimary.clone();
                }
                recovered = true; writable = true;
                notice = decoded.usable()
                        ? "Your deliveries and settings were recovered. The damaged room was restarted; the original save is protected."
                        : "The previous saved checkpoint was recovered. Some recent play may be missing; the original data is protected.";
                return loadedState;
            }
        } catch (IOException | RuntimeException failure) {
            protect("Local save storage is unavailable. Existing data is preserved; this session will not save.");
            return loadedState;
        }
    }

    public synchronized boolean save(CampaignState state) {
        if (!loaded || !writable) return false;
        final byte[] next;
        try { next = SaveCodec.encode(state); }
        catch (IOException | IllegalArgumentException invalid) {
            notice = "This checkpoint could not be saved. Your previous save is still available.";
            return false;
        }
        try (FileChannel channel = FileChannel.open(lockPath, StandardOpenOption.CREATE, StandardOpenOption.WRITE);
             FileLock held = channel.tryLock()) {
            if (held == null) throw new IOException("Another save writer is active");
            if (!Arrays.equals(read(primary), expectedPrimary)) {
                protect("The saved data changed outside this session. It has been left unchanged; further saving is paused.");
                return false;
            }
            if (!Arrays.equals(read(previous), expectedPrevious)) {
                protect("The previous checkpoint changed outside this session. Both saves have been left unchanged; further saving is paused.");
                return false;
            }
            if (retainedOriginal != null && !Arrays.equals(read(original), retainedOriginal)) {
                protect("The protected recovery copy is unavailable. Further saving is paused.");
                return false;
            }
            SaveCodec.Decoded prior = SaveCodec.decode(expectedPrimary);
            if (prior.kind == SaveCodec.Kind.VALID) {
                writeAtomic(previous, expectedPrimary, "previous");
                expectedPrevious = expectedPrimary.clone();
            }
            faults.at("before-primary-check");
            if (!Arrays.equals(read(primary), expectedPrimary)) {
                protect("The saved data changed during saving. It has been left unchanged; further saving is paused.");
                return false;
            }
            if (!Arrays.equals(read(previous), expectedPrevious)) {
                protect("The previous checkpoint changed during saving. It has been left unchanged; further saving is paused.");
                return false;
            }
            writeAtomic(primary, next, "primary");
            if (!Arrays.equals(read(primary), next)) throw new IOException("Primary readback mismatch");
            expectedPrimary = next; loadedState = state;
            if (!recovered) notice = null;
            return true;
        } catch (IOException | RuntimeException failure) {
            protect("The latest save could not be verified. Further saving is paused; reopen the app to check the saved checkpoint.");
            return false;
        }
    }

    private byte[] read(Path path) throws IOException {
        if (!Files.exists(path, LinkOption.NOFOLLOW_LINKS)) return null;
        if (!Files.isRegularFile(path, LinkOption.NOFOLLOW_LINKS) || Files.size(path) > SaveCodec.MAX_BYTES)
            throw new IOException("Unexpected or oversized save file");
        byte[] bytes = Files.readAllBytes(path);
        if (bytes.length > SaveCodec.MAX_BYTES) throw new IOException("Oversized save");
        return bytes;
    }

    private void writeAtomic(Path target, byte[] bytes, String phase) throws IOException {
        byte[] expectedTarget = target.equals(primary) ? expectedPrimary
                : target.equals(previous) ? expectedPrevious : read(target);
        // A unique file is ours to clean up. Never truncate a pre-existing save or recovery file.
        Path temporary = Files.createTempFile(directory, ".afterglow-" + phase + "-", ".pending");
        boolean moved = false;
        try {
            try (FileOutputStream stream = new FileOutputStream(temporary.toFile())) {
                stream.write(bytes); stream.flush(); stream.getFD().sync();
            }
            faults.at(phase + "-synced");
            if (!Arrays.equals(read(target), expectedTarget)) throw new IOException("Save destination changed before atomic replacement");
            Files.move(temporary, target, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
            moved = true;
            faults.at(phase + "-renamed");
        } finally {
            if (!moved) Files.deleteIfExists(temporary);
        }
    }
    private void protect(String message) { writable = false; notice = message; }
}
