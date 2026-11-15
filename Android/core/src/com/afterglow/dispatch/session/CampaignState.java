package com.afterglow.dispatch.session;

import com.afterglow.dispatch.core.CourierSettings;
import com.afterglow.dispatch.core.GameEngine;
import com.afterglow.dispatch.core.LevelCatalog;

/** Detached, validated checkpoint. A cosmetic never appears in campaign state. */
public final class CampaignState {
    public final GameEngine engine;
    public final int completedCount;
    public final long stampMask;
    public final CourierSettings settings;
    public final boolean onboarded;

    public CampaignState(GameEngine engine, int completedCount, long stampMask,
                         CourierSettings settings, boolean onboarded) {
        int count = LevelCatalog.levels().size();
        long completedMask = (1L << completedCount) - 1;
        if (completedCount < 0 || completedCount > count || stampMask < 0
                || (stampMask & ~completedMask) != 0 || settings == null || engine == null
                || engine.getRoomIndex() > Math.min(completedCount, count - 1)
                || (engine.isCompleted() && engine.getRoomIndex() >= completedCount)
                || GameEngine.restore(engine.snapshot()) == null) {
            throw new IllegalArgumentException("Invalid campaign checkpoint");
        }
        this.engine = engine.deepCopy();
        this.completedCount = completedCount;
        this.stampMask = stampMask;
        this.settings = settings.copy();
        this.onboarded = onboarded;
    }

    public static CampaignState fresh() {
        return new CampaignState(new GameEngine(), 0, 0, new CourierSettings(), false);
    }
}
