import Foundation

/// Entire simulation is a value. Each step advances exactly one 1/60 second tick;
/// the UI may issue fewer ticks for assist mode without changing puzzle geometry.
public struct GameEngine: Codable, Equatable, Sendable {
    public static let worldWidth = 360.0
    public static let worldHeight = 400.0
    public static let playerWidth = 20.0
    public static let playerHeight = 26.0
    public static let fixedDelta = 1.0 / 60.0
    public static let maxRecordingFrames = 7200
    public static let runSpeed = 125.0
    public static let jumpSpeed = 330.0
    public static let gravity = 900.0
    private static let fallBoundary = -60.0
    public private(set) var roomIndex: Int
    public private(set) var player: Player
    public private(set) var echoFrames: [EchoFrame] = []
    public private(set) var recording: [EchoFrame] = []
    public private(set) var tick = 0
    public private(set) var attempts = 1
    public private(set) var echoesCreated = 0
    public private(set) var stampsCollected = false
    public private(set) var completed = false
    public private(set) var activePlateIDs: Set<Int> = []
    private var coyoteFrames = 0
    private var bufferedJumpFrames = 0
    private var echoTick = 0
    private var echoCursor = 0
    private var echoFrameAge = 0
    private var recordingTickCount = 1
    private var ridingEcho = false

    public var room: Room { LevelCatalog.levels[roomIndex] }
    public var gateOpen: Bool { room.plates.allSatisfy { activePlateIDs.contains($0.id) } }
    public var echoFrame: EchoFrame? {
        echoFrames.isEmpty ? nil : echoFrames[min(echoCursor, echoFrames.count - 1)]
    }
    public var echoProgress: Double {
        let duration = echoFrames.reduce(0) { $0 + $1.duration }
        return duration > 1 ? min(1, Double(echoTick) / Double(duration - 1)) : (echoFrames.isEmpty ? 0 : 1)
    }
    public var recordingSeconds: Double { Double(recordingTickCount) / 60 }
    public var recordingFull: Bool { recording.count >= Self.maxRecordingFrames }
    public var canBankEcho: Bool { recordingTickCount > 1 && !completed }
    public var time: Double { Double(tick) / 60 }

    public init(roomIndex: Int = 0) {
        self.roomIndex = min(max(0, roomIndex), LevelCatalog.levels.count - 1)
        let spawn = LevelCatalog.levels[self.roomIndex].spawn
        self.player = Player(x: spawn.x, y: spawn.y)
        self.recording = [EchoFrame(x: spawn.x, y: spawn.y)]
        updatePlates()
    }

    public mutating func step(move: Double, jump: Bool = false) {
        guard !completed else { return }
        let dt = Self.fixedDelta
        let input = move.isFinite ? min(1, max(-1, move)) : 0
        if jump { bufferedJumpFrames = 8 }
        else { bufferedJumpFrames = max(0, bufferedJumpFrames - 1) }
        if player.grounded { coyoteFrames = 6 }
        else { coyoteFrames = max(0, coyoteFrames - 1) }
        var jumpedThisStep = false
        if bufferedJumpFrames > 0 && coyoteFrames > 0 {
            jumpedThisStep = true
            player.vy = Self.jumpSpeed
            player.grounded = false
            coyoteFrames = 0
            bufferedJumpFrames = 0
            ridingEcho = false
        }
        let oldEcho = echoFrame
        echoTick += 1
        if !echoFrames.isEmpty {
            if echoFrameAge + 1 < echoFrames[echoCursor].duration { echoFrameAge += 1 }
            else if echoCursor < echoFrames.count - 1 { echoCursor += 1; echoFrameAge = 0 }
        }
        let newEcho = echoFrame
        let oldY = player.y
        if ridingEcho, let oldEcho, let newEcho {
            player.x += newEcho.x - oldEcho.x
            player.y += newEcho.y - oldEcho.y
        }
        let targetVX = input * Self.runSpeed
        let acceleration = abs(input) > 0.01 ? 1500.0 : 1800.0
        let deltaVX = max(-acceleration * dt, min(acceleration * dt, targetVX - player.vx))
        player.vx += deltaVX
        if input != 0 { player.facing = input < 0 ? -1 : 1 }
        player.x += player.vx * dt
        player.x = max(0, min(Self.worldWidth - Self.playerWidth, player.x))
        player.vy -= Self.gravity * dt
        player.y += player.vy * dt
        player.grounded = false
        ridingEcho = false
        // Platforms are intentionally one-way, like the friendly echo. This gives
        // the compact rooms forgiving jumps and avoids head bonks in stairwells.
        var highestLanding: (Double, Bool)?
        if player.vy <= 0 {
            for platform in room.platforms {
                let rect = platform.rect
                if player.x + Self.playerWidth > rect.x + 0.1 && player.x < rect.maxX - 0.1,
                   oldY >= rect.maxY - 0.1 && player.y <= rect.maxY {
                    if highestLanding == nil || rect.maxY > highestLanding!.0 { highestLanding = (rect.maxY, false) }
                }
            }
        }
        // Contact depends on motion relative to the echo, which can rise faster
        // than an airborne courier. A newly fired jump still detaches this tick.
        if !jumpedThisStep, let previousEcho = oldEcho, let echo = newEcho,
           player.y - oldY <= echo.y - previousEcho.y,
           player.x + Self.playerWidth > echo.x + 1 && player.x < echo.x + Self.playerWidth - 1,
           oldY >= previousEcho.y + Self.playerHeight - 1,
           player.y <= echo.y + Self.playerHeight,
           echo.y + Self.playerHeight > 0 {
            let top = echo.y + Self.playerHeight
            if highestLanding == nil || top > highestLanding!.0 { highestLanding = (top, true) }
        }
        if let landing = highestLanding {
            player.y = landing.0
            player.vy = 0
            player.grounded = true
            ridingEcho = landing.1
        }
        tick += 1
        if !recordingFull {
            let frame = EchoFrame(x: player.x, y: player.y, facing: player.facing, grounded: player.grounded)
            if let last = recording.last, last.x == frame.x, last.y == frame.y,
               last.facing == frame.facing, last.grounded == frame.grounded {
                recording[recording.count - 1].duration += 1
            } else { recording.append(frame) }
            recordingTickCount += 1
        }
        updatePlates()
        if let stamp = room.stamp,
           player.rect.intersects(ERect(x: stamp.x - 9, y: stamp.y - 9, width: 18, height: 18)) {
            stampsCollected = true
        }
        if player.rect.intersects(room.goal) && gateOpen { completed = true }
        if player.y < Self.fallBoundary { retry() }
    }

    /// Replay the route just performed. The echo holds its last pose at the end.
    public mutating func bankEcho() {
        guard canBankEcho else { return }
        echoFrames = recording
        echoesCreated += 1
        resetRun()
    }

    /// Restart immediately while preserving the banked route and collected stamp.
    public mutating func retry() {
        guard !completed else { return }
        attempts += 1
        resetRun()
    }

    public mutating func clearEcho() {
        guard !completed else { return }
        echoFrames = []
        resetRun()
    }

    private mutating func resetRun() {
        player = Player(x: room.spawn.x, y: room.spawn.y)
        recording = [EchoFrame(x: player.x, y: player.y)]
        echoTick = 0
        echoCursor = 0
        echoFrameAge = 0
        recordingTickCount = 1
        coyoteFrames = 0
        bufferedJumpFrames = 0
        ridingEcho = false
        updatePlates()
    }

    private mutating func updatePlates() {
        var active: Set<Int> = []
        for plate in room.plates {
            let r = plate.rect
            let courierOn = player.x + Self.playerWidth > r.x && player.x < r.maxX && abs(player.y - r.y) < 7
            let echoOn = echoFrame.map { $0.x + Self.playerWidth > r.x && $0.x < r.maxX && abs($0.y - r.y) < 7 } ?? false
            if courierOn || echoOn { active.insert(plate.id) }
        }
        activePlateIDs = active
    }

    /// Defensive restore: malformed or stale user data must not crash the game.
    public static func restore(from data: Data) -> GameEngine? {
        guard let saved = try? JSONDecoder().decode(GameEngine.self, from: data),
              LevelCatalog.levels.indices.contains(saved.roomIndex),
              saved.tick >= 0, saved.tick < Int.max / 2,
              saved.attempts > 0, saved.attempts < Int.max / 2,
              saved.echoesCreated >= 0, saved.echoesCreated < Int.max / 2,
              saved.echoTick >= 0, saved.echoTick <= saved.tick,
              saved.echoCursor >= 0, saved.echoCursor < max(1, saved.echoFrames.count),
              saved.echoFrameAge >= 0,
              saved.coyoteFrames >= 0, saved.coyoteFrames <= 6,
              saved.bufferedJumpFrames >= 0, saved.bufferedJumpFrames <= 8,
              saved.recordingTickCount >= 1, saved.recordingTickCount < Int.max / 2,
              saved.recordingTickCount <= saved.tick + 1,
              saved.echoFrames.count <= Self.maxRecordingFrames,
              !saved.recording.isEmpty, saved.recording.count <= Self.maxRecordingFrames else { return nil }

        // Echoes may legitimately lift the courier above the visible world, so
        // do not impose a screen-height ceiling. Each tick can add at most an
        // echo-head lift plus one jump step to a previously visited height.
        // These tick-scaled bounds remain far below Double overflow even at the
        // counter limit, and gravity can change vertical speed only once a tick.
        let elapsedTicks = Double(saved.tick) + 1
        // UI descriptions convert coordinates to Int. Keep a generous margin
        // for both that conversion and subsequent carry/physics arithmetic.
        let renderingLimit = Double(Int.max / 1024)
        let maximumY = min(renderingLimit, Self.worldHeight + elapsedTicks * (Self.playerHeight + Self.jumpSpeed * Self.fixedDelta))
        let maximumFallSpeed = min(renderingLimit, max(Self.jumpSpeed, elapsedTicks * Self.gravity * Self.fixedDelta))
        func validPose(x: Double, y: Double, facing: Int) -> Bool {
            x.isFinite && y.isFinite &&
            x >= 0 && x <= Self.worldWidth - Self.playerWidth &&
            y >= Self.fallBoundary && y <= maximumY &&
            (facing == -1 || facing == 1)
        }
        func validFrame(_ frame: EchoFrame) -> Bool {
            validPose(x: frame.x, y: frame.y, facing: frame.facing) &&
            frame.duration > 0 && frame.duration <= Int.max / 100_000
        }
        guard validPose(x: saved.player.x, y: saved.player.y, facing: saved.player.facing),
              saved.player.vx.isFinite, abs(saved.player.vx) <= Self.runSpeed,
              saved.player.vy.isFinite, saved.player.vy >= -maximumFallSpeed, saved.player.vy <= Self.jumpSpeed,
              !saved.player.grounded || saved.player.vy == 0,
              saved.activePlateIDs.isSubset(of: Set(saved.room.plates.map(\.id))),
              saved.echoFrames.allSatisfy(validFrame),
              saved.recording.allSatisfy(validFrame),
              saved.echoFrames.isEmpty ? saved.echoFrameAge == 0 : saved.echoFrameAge < saved.echoFrames[saved.echoCursor].duration,
              saved.recordingTickCount == saved.recording.reduce(0, { $0 + $1.duration }) else { return nil }
        if saved.ridingEcho {
            guard let echo = saved.echoFrame,
                  saved.player.grounded, saved.player.vy == 0,
                  saved.player.y == echo.y + Self.playerHeight,
                  saved.player.x + Self.playerWidth > echo.x + 1,
                  saved.player.x < echo.x + Self.playerWidth - 1 else { return nil }
        }
        return saved
    }
}
