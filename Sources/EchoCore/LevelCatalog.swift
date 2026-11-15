import Foundation

public struct Room: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var district: String
    public var hint: String
    public var spawn: EPoint
    public var platforms: [Platform]
    public var plates: [Plate]
    public var goal: ERect
    public var stamp: EPoint?
    public init(id: Int, title: String, district: String, hint: String, spawn: EPoint = EPoint(x: 24, y: 32), platforms: [Platform], plates: [Plate] = [], goal: ERect, stamp: EPoint?) {
        self.id = id; self.title = title; self.district = district; self.hint = hint
        self.spawn = spawn; self.platforms = platforms; self.plates = plates
        self.goal = goal; self.stamp = stamp
    }
}

public enum LevelCatalog {
    public static let levels: [Room] = [
        Room(id: 1, title: "First light", district: "THE POSTAL QUARTER", hint: "Hold an arrow to run. Swipe up to hop. Carry your parcel to the glowing postbox.",
             platforms: [Platform(id: 0, 0, 18, 360), Platform(id: 1, 84, 72, 90), Platform(id: 2, 166, 126, 90), Platform(id: 3, 248, 180, 112)],
             goal: goal(314, 194), stamp: EPoint(x: 210, y: 170)),
        Room(id: 2, title: "Mind the gap", district: "THE POSTAL QUARTER", hint: "A running hop crosses the canal. A missed jump restarts instantly; your stamp stays safe.",
             platforms: [Platform(id: 0, 0, 18, 150), Platform(id: 1, 200, 18, 160), Platform(id: 2, 236, 72, 124)],
             goal: goal(314, 86), stamp: EPoint(x: 176, y: 100)),
        Room(id: 3, title: "A friendly shadow", district: "THE POSTAL QUARTER", hint: "Stop on the diamond relay, then send your echo. It repeats your route and holds its last pose.",
             platforms: [Platform(id: 0, 0, 18, 360)], plates: [Plate(id: 0, x: 92, y: 32, width: 42)],
             goal: goal(314, 32), stamp: EPoint(x: 216, y: 82)),
        Room(id: 4, title: "Two addresses", district: "THE POSTAL QUARTER", hint: "Your echo can keep one relay warm while you stand on the other. Both diamonds must glow.",
             platforms: [Platform(id: 0, 0, 18, 360), Platform(id: 1, 160, 72, 65)],
             plates: [Plate(id: 0, x: 70, y: 32), Plate(id: 1, x: 294, y: 32, width: 58)],
             goal: goal(314, 32), stamp: EPoint(x: 190, y: 116)),
        Room(id: 5, title: "A little lift", district: "THE SUNLINE ROOFS", hint: "An echo is a platform too. Hop onto its head, then hop again to reach the high roof.",
             platforms: [Platform(id: 0, 0, 18, 360), Platform(id: 1, 142, 98, 74), Platform(id: 2, 222, 152, 138)],
             plates: [Plate(id: 0, x: 104, y: 32, width: 40)],
             goal: goal(314, 166), stamp: EPoint(x: 260, y: 205)),
        Room(id: 6, title: "Rooftop relay", district: "THE SUNLINE ROOFS", hint: "Record a hop to the first rooftop relay. Your echo remembers jumps as well as footsteps.",
             platforms: [Platform(id: 0, 0, 18, 360), Platform(id: 1, 84, 72, 90), Platform(id: 2, 166, 126, 90), Platform(id: 3, 248, 180, 112)],
             plates: [Plate(id: 0, x: 112, y: 86, width: 40)],
             goal: goal(314, 194), stamp: EPoint(x: 205, y: 178)),
        Room(id: 7, title: "Island post", district: "THE SUNLINE ROOFS", hint: "The little island is a good place to leave a friend. Run off its far edge toward the landing.",
             platforms: [Platform(id: 0, 0, 18, 120), Platform(id: 1, 144, 72, 68), Platform(id: 2, 250, 18, 110)],
             plates: [Plate(id: 0, x: 160, y: 86, width: 40)],
             goal: goal(314, 32), stamp: EPoint(x: 204, y: 143)),
        Room(id: 8, title: "Return to sender", district: "THE SUNLINE ROOFS", hint: "Climb right, then turn left to find the relay. After sending your echo, the street-level postbox is yours.",
             platforms: [Platform(id: 0, 0, 18, 360), Platform(id: 1, 208, 72, 96), Platform(id: 2, 120, 126, 94), Platform(id: 3, 40, 180, 96)],
             plates: [Plate(id: 0, x: 144, y: 140, width: 42)],
             goal: goal(314, 32), stamp: EPoint(x: 78, y: 228)),
        Room(id: 9, title: "Crossed signals", district: "THE AFTERGLOW LINE", hint: "One relay waits in the street, the other by the high postbox. Plan the echo before you climb.",
             platforms: [Platform(id: 0, 0, 18, 360), Platform(id: 1, 166, 72, 88), Platform(id: 2, 250, 126, 110)],
             plates: [Plate(id: 0, x: 62, y: 32, width: 42), Plate(id: 1, x: 298, y: 140, width: 54)],
             goal: goal(314, 140), stamp: EPoint(x: 204, y: 126)),
        Room(id: 10, title: "Express elevator", district: "THE AFTERGLOW LINE", hint: "Leave an echo on the low relay. Its head is the missing first step to this tiny roof.",
             platforms: [Platform(id: 0, 0, 18, 204), Platform(id: 1, 146, 98, 62), Platform(id: 2, 236, 152, 124)],
             plates: [Plate(id: 0, x: 108, y: 32, width: 40), Plate(id: 1, x: 300, y: 166, width: 52)],
             goal: goal(314, 166), stamp: EPoint(x: 186, y: 150)),
        Room(id: 11, title: "Night connection", district: "THE AFTERGLOW LINE", hint: "A rooftop echo, a careful climb, and two glowing relays. You already know every part of this route.",
             platforms: [Platform(id: 0, 0, 18, 134), Platform(id: 1, 84, 72, 78), Platform(id: 2, 174, 126, 80), Platform(id: 3, 262, 180, 98)],
             plates: [Plate(id: 0, x: 110, y: 86, width: 38), Plate(id: 1, x: 300, y: 194, width: 52)],
             goal: goal(314, 194), stamp: EPoint(x: 212, y: 182)),
        Room(id: 12, title: "The last warm light", district: "THE AFTERGLOW LINE", hint: "Send a friend to the middle relay. Then take the parcel all the way to the last light. The city is waiting.",
             platforms: [Platform(id: 0, 0, 18, 360), Platform(id: 1, 76, 72, 82), Platform(id: 2, 140, 126, 82), Platform(id: 3, 204, 180, 82), Platform(id: 4, 268, 234, 92)],
             plates: [Plate(id: 0, x: 164, y: 140, width: 40), Plate(id: 1, x: 302, y: 248, width: 50)],
             goal: goal(314, 248), stamp: EPoint(x: 244, y: 229))
    ]
    private static func goal(_ x: Double, _ y: Double) -> ERect { ERect(x: x, y: y, width: 30, height: 44) }
}
