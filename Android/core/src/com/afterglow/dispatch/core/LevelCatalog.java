package com.afterglow.dispatch.core;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import com.afterglow.dispatch.core.Geometry.*;

/** Exact 12 authored rooms from Sources/EchoCore/LevelCatalog.swift. */
public final class LevelCatalog {
    private LevelCatalog() {}

    private static final String POSTAL = "THE POSTAL QUARTER";
    private static final String ROOFS = "THE SUNLINE ROOFS";
    private static final String LINE = "THE AFTERGLOW LINE";
    private static final List<Room> LEVELS = Collections.unmodifiableList(Arrays.asList(
        room(1, "First light", POSTAL, "Hold an arrow to run. Swipe up to hop. Carry your parcel to the glowing postbox.",
             platforms(new Platform(0,0,18,360), new Platform(1,84,72,90), new Platform(2,166,126,90), new Platform(3,248,180,112)),
             plates(), goal(314,194), new Point(210,170)),
        room(2, "Mind the gap", POSTAL, "A running hop crosses the canal. A missed jump restarts instantly; your stamp stays safe.",
             platforms(new Platform(0,0,18,150), new Platform(1,200,18,160), new Platform(2,236,72,124)),
             plates(), goal(314,86), new Point(176,100)),
        room(3, "A friendly shadow", POSTAL, "Stop on the diamond relay, then send your echo. It repeats your route and holds its last pose.",
             platforms(new Platform(0,0,18,360)), plates(new Plate(0,92,32,42)),
             goal(314,32), new Point(216,82)),
        room(4, "Two addresses", POSTAL, "Your echo can keep one relay warm while you stand on the other. Both diamonds must glow.",
             platforms(new Platform(0,0,18,360), new Platform(1,160,72,65)),
             plates(new Plate(0,70,32), new Plate(1,294,32,58)),
             goal(314,32), new Point(190,116)),
        room(5, "A little lift", ROOFS, "An echo is a platform too. Hop onto its head, then hop again to reach the high roof.",
             platforms(new Platform(0,0,18,360), new Platform(1,142,98,74), new Platform(2,222,152,138)),
             plates(new Plate(0,104,32,40)), goal(314,166), new Point(260,205)),
        room(6, "Rooftop relay", ROOFS, "Record a hop to the first rooftop relay. Your echo remembers jumps as well as footsteps.",
             platforms(new Platform(0,0,18,360), new Platform(1,84,72,90), new Platform(2,166,126,90), new Platform(3,248,180,112)),
             plates(new Plate(0,112,86,40)), goal(314,194), new Point(205,178)),
        room(7, "Island post", ROOFS, "The little island is a good place to leave a friend. Run off its far edge toward the landing.",
             platforms(new Platform(0,0,18,120), new Platform(1,144,72,68), new Platform(2,250,18,110)),
             plates(new Plate(0,160,86,40)), goal(314,32), new Point(204,143)),
        room(8, "Return to sender", ROOFS, "Climb right, then turn left to find the relay. After sending your echo, the street-level postbox is yours.",
             platforms(new Platform(0,0,18,360), new Platform(1,208,72,96), new Platform(2,120,126,94), new Platform(3,40,180,96)),
             plates(new Plate(0,144,140,42)), goal(314,32), new Point(78,228)),
        room(9, "Crossed signals", LINE, "One relay waits in the street, the other by the high postbox. Plan the echo before you climb.",
             platforms(new Platform(0,0,18,360), new Platform(1,166,72,88), new Platform(2,250,126,110)),
             plates(new Plate(0,62,32,42), new Plate(1,298,140,54)),
             goal(314,140), new Point(204,126)),
        room(10, "Express elevator", LINE, "Leave an echo on the low relay. Its head is the missing first step to this tiny roof.",
             platforms(new Platform(0,0,18,204), new Platform(1,146,98,62), new Platform(2,236,152,124)),
             plates(new Plate(0,108,32,40), new Plate(1,300,166,52)),
             goal(314,166), new Point(186,150)),
        room(11, "Night connection", LINE, "A rooftop echo, a careful climb, and two glowing relays. You already know every part of this route.",
             platforms(new Platform(0,0,18,134), new Platform(1,84,72,78), new Platform(2,174,126,80), new Platform(3,262,180,98)),
             plates(new Plate(0,110,86,38), new Plate(1,300,194,52)),
             goal(314,194), new Point(212,182)),
        room(12, "The last warm light", LINE, "Send a friend to the middle relay. Then take the parcel all the way to the last light. The city is waiting.",
             platforms(new Platform(0,0,18,360), new Platform(1,76,72,82), new Platform(2,140,126,82), new Platform(3,204,180,82), new Platform(4,268,234,92)),
             plates(new Plate(0,164,140,40), new Plate(1,302,248,50)),
             goal(314,248), new Point(244,229))
    ));

    public static List<Room> levels() { return LEVELS; }
    private static List<Platform> platforms(Platform... values) { return Arrays.asList(values); }
    private static List<Plate> plates(Plate... values) { return Arrays.asList(values); }
    private static Rect goal(double x, double y) { return new Rect(x,y,30,44); }
    private static Room room(int id, String title, String district, String hint,
                             List<Platform> platforms, List<Plate> plates,
                             Rect goal, Point stamp) {
        return new Room(id,title,district,hint,new Point(24,32),platforms,plates,goal,stamp);
    }
}
