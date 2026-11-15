package com.afterglow.dispatch.session;

import java.util.UUID;

/** Local test interaction only; no SDK, network request, gameplay award or saved pending token. */
public final class RewardPreview {
    private final boolean enabled;
    private UUID active;
    private boolean earned, selected;
    public RewardPreview(boolean enabled, boolean earned, boolean selected) {
        this.enabled = enabled; this.earned = enabled && earned; this.selected = this.earned && selected;
    }
    public boolean earned() { return earned; }
    public boolean selected() { return selected; }
    public UUID begin() {
        if (!enabled || earned || active != null) return null;
        active = UUID.randomUUID(); return active;
    }
    public boolean complete(UUID token) {
        if (token == null || !token.equals(active)) return false;
        active = null; earned = true; return true;
    }
    public void interrupt() { active = null; }
    public boolean select(boolean amber) {
        if (!enabled || (amber && !earned)) return false;
        selected = amber; return true;
    }
}
