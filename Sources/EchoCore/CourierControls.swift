import Foundation

/// Independent held directions prevent one finger from releasing another.
/// Opposing directions are neutral; releasing one restores the remaining hold.
public struct DirectionalInput: Equatable, Sendable {
    private var leftHeld = false
    private var rightHeld = false
    private var nudgeDirection = 0.0
    private var nudgeTicks = 0

    public init() {}

    public var direction: Double {
        if leftHeld || rightHeld {
            return leftHeld == rightHeld ? 0 : (leftHeld ? -1 : 1)
        }
        return nudgeTicks > 0 ? nudgeDirection : 0
    }

    public mutating func press(_ direction: Double) {
        guard direction == -1 || direction == 1 else { return }
        if direction < 0 { leftHeld = true } else { rightHeld = true }
        nudgeDirection = 0
        nudgeTicks = 0
    }

    public mutating func release(_ direction: Double) {
        guard direction == -1 || direction == 1 else { return }
        if direction < 0 { leftHeld = false } else { rightHeld = false }
    }

    /// A short accessibility action never overrides an existing manual hold.
    public mutating func nudge(_ direction: Double, ticks: Int = 14) {
        guard !leftHeld, !rightHeld, direction == -1 || direction == 1, ticks > 0 else { return }
        nudgeDirection = direction
        nudgeTicks = ticks
    }

    public mutating func tick() {
        guard nudgeTicks > 0 else { return }
        nudgeTicks -= 1
        if nudgeTicks == 0 { nudgeDirection = 0 }
    }

    public mutating func reset() { self = DirectionalInput() }
}

/// Additive preferences retain their defaults when reading an older v1 save.
public struct CourierSettings: Codable, Equatable, Sendable {
    public var sound: Bool
    public var haptics: Bool
    public var gentleSpeed: Bool
    public var reducedMotion: Bool
    public var stepControls: Bool

    public init(sound: Bool = true, haptics: Bool = true, gentleSpeed: Bool = false,
                reducedMotion: Bool = false, stepControls: Bool = false) {
        self.sound = sound
        self.haptics = haptics
        self.gentleSpeed = gentleSpeed
        self.reducedMotion = reducedMotion
        self.stepControls = stepControls
    }

    private enum CodingKeys: String, CodingKey {
        case sound, haptics, gentleSpeed, reducedMotion, stepControls
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sound = try values.decodeIfPresent(Bool.self, forKey: .sound) ?? true
        haptics = try values.decodeIfPresent(Bool.self, forKey: .haptics) ?? true
        gentleSpeed = try values.decodeIfPresent(Bool.self, forKey: .gentleSpeed) ?? false
        reducedMotion = try values.decodeIfPresent(Bool.self, forKey: .reducedMotion) ?? false
        stepControls = try values.decodeIfPresent(Bool.self, forKey: .stepControls) ?? false
    }
}
