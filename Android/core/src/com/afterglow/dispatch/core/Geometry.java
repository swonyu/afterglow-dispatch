package com.afterglow.dispatch.core;

import java.util.Objects;

/** Immutable geometry and pose values, mirroring the preserved Swift core. */
public final class Geometry {
    private Geometry() {}

    private static double zero(double value) { return value == 0 ? 0 : value; }

    public static final class Point {
        public final double x, y;
        public Point(double x, double y) { this.x = x; this.y = y; }
        @Override public boolean equals(Object value) {
            if (!(value instanceof Point)) return false;
            Point p = (Point) value;
            return x == p.x && y == p.y;
        }
        @Override public int hashCode() { return Objects.hash(zero(x), zero(y)); }
    }

    public static final class Rect {
        public final double x, y, width, height;
        public Rect(double x, double y, double width, double height) {
            this.x = x; this.y = y; this.width = width; this.height = height;
        }
        public double getMaxX() { return x + width; }
        public double getMaxY() { return y + height; }
        public double getCenterX() { return x + width / 2; }
        public double getCenterY() { return y + height / 2; }
        public boolean intersects(Rect other) {
            return x < other.getMaxX() && getMaxX() > other.x
                    && y < other.getMaxY() && getMaxY() > other.y;
        }
        public boolean contains(Point point) {
            return point.x >= x && point.x <= getMaxX()
                    && point.y >= y && point.y <= getMaxY();
        }
        @Override public boolean equals(Object value) {
            if (!(value instanceof Rect)) return false;
            Rect r = (Rect) value;
            return x == r.x && y == r.y && width == r.width && height == r.height;
        }
        @Override public int hashCode() {
            return Objects.hash(zero(x), zero(y), zero(width), zero(height));
        }
    }

    public static final class Platform {
        public final int id;
        public final Rect rect;
        public Platform(int id, double x, double y, double width) {
            this(id, x, y, width, 14);
        }
        public Platform(int id, double x, double y, double width, double height) {
            this.id = id; this.rect = new Rect(x, y, width, height);
        }
    }

    public static final class Plate {
        public final int id;
        public final Rect rect;
        public Plate(int id, double x, double y) { this(id, x, y, 36); }
        public Plate(int id, double x, double y, double width) {
            this.id = id; this.rect = new Rect(x, y, width, 5);
        }
    }

    public static final class Player {
        public final double x, y, vx, vy;
        public final boolean grounded;
        public final int facing;
        public Player(double x, double y) { this(x, y, 0, 0, false, 1); }
        public Player(double x, double y, double vx, double vy,
                      boolean grounded, int facing) {
            this.x = x; this.y = y; this.vx = vx; this.vy = vy;
            this.grounded = grounded; this.facing = facing;
        }
        public Rect getRect() {
            return new Rect(x, y, GameEngine.PLAYER_WIDTH, GameEngine.PLAYER_HEIGHT);
        }
        @Override public boolean equals(Object value) {
            if (!(value instanceof Player)) return false;
            Player p = (Player) value;
            return x == p.x && y == p.y && vx == p.vx && vy == p.vy
                    && grounded == p.grounded && facing == p.facing;
        }
        @Override public int hashCode() {
            return Objects.hash(zero(x), zero(y), zero(vx), zero(vy), grounded, facing);
        }
        @Override public String toString() {
            return "Player{x=" + x + ",y=" + y + ",vx=" + vx + ",vy=" + vy
                    + ",grounded=" + grounded + ",facing=" + facing + "}";
        }
    }

    public static final class EchoFrame {
        public final double x, y;
        public final int facing;
        public final boolean grounded;
        /** Lossless run length of identical consecutive simulation poses. */
        public final long duration;
        public EchoFrame(double x, double y) { this(x, y, 1, false, 1); }
        public EchoFrame(double x, double y, int facing, boolean grounded, long duration) {
            this.x = x; this.y = y; this.facing = facing;
            this.grounded = grounded; this.duration = duration;
        }
        public Rect getRect() {
            return new Rect(x, y, GameEngine.PLAYER_WIDTH, GameEngine.PLAYER_HEIGHT);
        }
        @Override public boolean equals(Object value) {
            if (!(value instanceof EchoFrame)) return false;
            EchoFrame f = (EchoFrame) value;
            return x == f.x && y == f.y && facing == f.facing
                    && grounded == f.grounded && duration == f.duration;
        }
        @Override public int hashCode() {
            return Objects.hash(zero(x), zero(y), facing, grounded, duration);
        }
    }
}
