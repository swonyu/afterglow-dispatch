import Foundation

public struct EPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct ERect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var centerX: Double { x + width / 2 }
    public var centerY: Double { y + height / 2 }
    public func intersects(_ other: ERect) -> Bool {
        x < other.maxX && maxX > other.x && y < other.maxY && maxY > other.y
    }
    public func contains(_ point: EPoint) -> Bool {
        point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY
    }
}

public struct Platform: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var rect: ERect
    public init(id: Int, _ x: Double, _ y: Double, _ width: Double, _ height: Double = 14) {
        self.id = id; self.rect = ERect(x: x, y: y, width: width, height: height)
    }
}

public struct Plate: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var rect: ERect
    public init(id: Int, x: Double, y: Double, width: Double = 36) {
        self.id = id; self.rect = ERect(x: x, y: y, width: width, height: 5)
    }
}

public struct Player: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var vx: Double = 0
    public var vy: Double = 0
    public var grounded: Bool = false
    public var facing: Int = 1
    public var rect: ERect { ERect(x: x, y: y, width: GameEngine.playerWidth, height: GameEngine.playerHeight) }
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct EchoFrame: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var facing: Int
    public var grounded: Bool
    /// Lossless run length for identical consecutive simulation poses.
    public var duration: Int
    public init(x: Double, y: Double, facing: Int = 1, grounded: Bool = false, duration: Int = 1) {
        self.x = x; self.y = y; self.facing = facing; self.grounded = grounded; self.duration = duration
    }
    public var rect: ERect { ERect(x: x, y: y, width: GameEngine.playerWidth, height: GameEngine.playerHeight) }
}
