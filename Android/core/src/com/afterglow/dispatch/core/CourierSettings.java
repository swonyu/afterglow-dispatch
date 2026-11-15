package com.afterglow.dispatch.core;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;

/** Persisted preferences; an effective screen-reader Step mode must not overwrite these. */
public final class CourierSettings {
    public boolean sound = true;
    public boolean haptics = true;
    public boolean gentleSpeed;
    public boolean reducedMotion;
    public boolean stepControls;

    public CourierSettings() {}
    public CourierSettings(boolean sound, boolean haptics, boolean gentleSpeed,
                           boolean reducedMotion, boolean stepControls) {
        this.sound = sound; this.haptics = haptics; this.gentleSpeed = gentleSpeed;
        this.reducedMotion = reducedMotion; this.stepControls = stepControls;
    }
    public CourierSettings copy() {
        return new CourierSettings(sound,haptics,gentleSpeed,reducedMotion,stepControls);
    }
    public Map<String, Object> toMap() {
        Map<String,Object> out = new LinkedHashMap<>();
        out.put("sound",sound); out.put("haptics",haptics);
        out.put("gentleSpeed",gentleSpeed); out.put("reducedMotion",reducedMotion);
        out.put("stepControls",stepControls);
        return out;
    }
    public static CourierSettings fromMap(Map<String,?> values) {
        Objects.requireNonNull(values, "settings");
        return new CourierSettings(
                readBoolean(values,"sound",true), readBoolean(values,"haptics",true),
                readBoolean(values,"gentleSpeed",false), readBoolean(values,"reducedMotion",false),
                readBoolean(values,"stepControls",false));
    }
    private static boolean readBoolean(Map<String,?> values, String key, boolean fallback) {
        Object value = values.get(key);
        if (value == null) return fallback;
        if (!(value instanceof Boolean)) throw new IllegalArgumentException("Invalid preference: " + key);
        return (Boolean) value;
    }
    @Override public boolean equals(Object value) {
        if (!(value instanceof CourierSettings)) return false;
        CourierSettings s = (CourierSettings) value;
        return sound == s.sound && haptics == s.haptics && gentleSpeed == s.gentleSpeed
                && reducedMotion == s.reducedMotion && stepControls == s.stepControls;
    }
    @Override public int hashCode() {
        return Objects.hash(sound,haptics,gentleSpeed,reducedMotion,stepControls);
    }
}
