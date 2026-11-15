package com.afterglow.dispatch.core;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Objects;
import com.afterglow.dispatch.core.Geometry.*;

/** Authored immutable room; coordinates use the same bottom-left world origin as iOS. */
public final class Room {
    public final int id;
    public final String title, district, hint;
    public final Point spawn;
    public final List<Platform> platforms;
    public final List<Plate> plates;
    public final Rect goal;
    public final Point stamp;

    public Room(int id, String title, String district, String hint, Point spawn,
                List<Platform> platforms, List<Plate> plates, Rect goal, Point stamp) {
        this.id = id;
        this.title = Objects.requireNonNull(title);
        this.district = Objects.requireNonNull(district);
        this.hint = Objects.requireNonNull(hint);
        this.spawn = Objects.requireNonNull(spawn);
        this.platforms = Collections.unmodifiableList(new ArrayList<>(platforms));
        this.plates = Collections.unmodifiableList(new ArrayList<>(plates));
        this.goal = Objects.requireNonNull(goal);
        this.stamp = stamp;
    }
}
