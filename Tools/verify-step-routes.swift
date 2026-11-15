// Standalone, constructive acceptance proof for Afterglow Dispatch Step controls.
// Compile this file with the project's ACTUAL Geometry.swift, LevelCatalog.swift,
// and GameEngine.swift. This file deliberately contains no alternate physics.
//
// Every time-advancing input is precisely 12 GameEngine.step calls. Hop is true
// only on the first call. The only other mutation is the public bankEcho action.
// There are no save fixtures, direct state assignments, teleports, or unlocks.
//
// Default: include Hop left / Hop right, matching the proposed accessible actions.
// Pass --basic-controls to omit directional hops and probe the original controls.
// Pass --require-stamps to require every actual optional stamp before delivery.
// Optional --room N limits the proof to a single, one-based room number.
// Prints JSON only, and exits nonzero unless every requested room replays cleanly.
// A search miss is NOT a proof that a room is impossible.

import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
#if canImport(EchoCore)
import EchoCore
#endif

private enum StepInput: String, Codable {
    case wait = "WAIT"
    case left = "LEFT"
    case right = "RIGHT"
    case hop = "HOP"
    case hopLeft = "HOP_LEFT"
    case hopRight = "HOP_RIGHT"
    case bank = "SEND_ECHO"

    var direction: Double {
        switch self {
        case .left, .hopLeft: return -1
        case .right, .hopRight: return 1
        default: return 0
        }
    }

    var jumps: Bool { self == .hop || self == .hopLeft || self == .hopRight }

    func apply(to engine: inout GameEngine) {
        if self == .bank {
            engine.bankEcho()
        } else {
            for frame in 0..<12 {
                engine.step(move: direction, jump: jumps && frame == 0)
            }
        }
    }
}

private enum Stage {
    case ground(x: Double, y: Double, radius: Double)
    case bankAndWait
    case echoHead
    case stamp
    case finish

    static func at(_ x: Double, _ y: Double, radius: Double = 10) -> Stage {
        .ground(x: x, y: y, radius: radius)
    }

    func description(in engine: GameEngine) -> String {
        switch self {
        case let .ground(x, y, radius): return "Grounded at x \(x) ± \(radius), y \(y)"
        case .bankAndWait: return "Send echo and wait until its actual replay finishes"
        case .echoHead: return "Stand on the recorded echo's head"
        case .stamp: return "Physically collect the room's optional night stamp before delivery"
        case .finish: return "Complete the actual gated delivery"
        }
    }

    func accepts(_ engine: GameEngine) -> Bool {
        // Completion alone must never satisfy a missing optional reward.
        if case .stamp = self { return engine.stampsCollected }
        if engine.completed { return true }
        switch self {
        case let .ground(x, y, radius):
            return engine.player.grounded
                && abs(engine.player.x - x) <= radius
                && abs(engine.player.y - y) < 0.25
        case .echoHead:
            guard let echo = engine.echoFrame, engine.echoProgress == 1 else { return false }
            return engine.player.grounded
                && abs(engine.player.y - echo.y - GameEngine.playerHeight) < 0.25
                && engine.player.x + GameEngine.playerWidth > echo.x + 1
                && engine.player.x < echo.x + GameEngine.playerWidth - 1
        case .finish: return engine.completed
        case .stamp: return engine.stampsCollected
        case .bankAndWait: return false
        }
    }

    func score(_ engine: GameEngine) -> Double {
        let targetX: Double
        let targetY: Double
        let radius: Double
        switch self {
        case let .ground(x, y, r): targetX = x; targetY = y; radius = r
        case .echoHead:
            targetX = engine.echoFrame?.x ?? engine.player.x
            targetY = (engine.echoFrame?.y ?? 32) + GameEngine.playerHeight
            radius = 10
        case .stamp:
            guard let stamp = engine.room.stamp else { return .infinity }
            // Rank the courier's CENTER against the real pickup center.
            // Acceptance still comes only from GameEngine.stampsCollected.
            return abs(engine.player.x + GameEngine.playerWidth / 2 - stamp.x) / 25
                + abs(engine.player.y + GameEngine.playerHeight / 2 - stamp.y) / 36
        case .finish:
            targetX = engine.room.goal.x + 1
            targetY = engine.room.goal.y
            radius = 12
        case .bankAndWait: return 0
        }
        let horizontal = max(0, abs(engine.player.x - targetX) - radius) / 25
        let vertical = abs(engine.player.y - targetY) / 36
        // A little preference for a landing, without excluding the ascent needed
        // to reach it. Ranking is merely a search heuristic, never an assertion.
        let landing = engine.player.grounded && abs(engine.player.y - targetY) < 0.25 ? -0.3 : 0
        return horizontal + vertical + landing
    }
}

private struct SearchNode {
    var engine: GameEngine
    var inputs: [StepInput]
    var score: Double
}

private struct MotionKey: Hashable {
    var x: Int
    var y: Int
    var vx: Int
    var vy: Int
    var grounded: Bool
    var stamp: Bool

    init(_ engine: GameEngine) {
        x = Int((engine.player.x * 4).rounded())
        y = Int((engine.player.y * 4).rounded())
        vx = Int((engine.player.vx * 4).rounded())
        vy = Int((engine.player.vy * 4).rounded())
        grounded = engine.player.grounded
        stamp = engine.stampsCollected
    }
}

private struct SearchResult {
    var node: SearchNode?
    var expanded: Int
}

private let beamWidth = 96
private let depthLimit = 16

// These checkpoints preserve the existing authored route ideas. They describe
// reachable landing areas; they never assign player or echo coordinates.
private let roomPlans: [[Stage]] = [
    [.at(64, 32), .at(125, 86), .at(210, 140), .at(290, 194), .finish],
    [.at(125, 32), .at(215, 32), .at(275, 86), .finish],
    [.at(106, 32), .bankAndWait, .finish],
    [.at(80, 32), .bankAndWait, .finish],
    [.at(118, 32, radius: 7), .bankAndWait, .at(77, 32), .echoHead,
     .at(174, 112), .at(262, 166), .finish],
    [.at(64, 32), .at(128, 86), .bankAndWait, .at(64, 32),
     .at(128, 86), .at(210, 140), .at(290, 194), .finish],
    [.at(92, 32, radius: 7), .at(174, 86), .bankAndWait,
     .at(92, 32, radius: 7), .at(174, 86), .finish],
    [.at(245, 32), .at(245, 86), .at(164, 140), .bankAndWait, .finish],
    [.at(74, 32), .bankAndWait, .at(135, 32), .at(205, 86), .at(288, 140), .finish],
    [.at(122, 32, radius: 7), .bankAndWait, .at(81, 32), .echoHead,
     .at(174, 112), .at(274, 166), .finish],
    [.at(64, 32), .at(128, 86), .bankAndWait, .at(64, 32),
     .at(128, 86), .at(212, 140), .at(300, 194), .finish],
    [.at(58, 32), .at(116, 86), .at(180, 140), .bankAndWait,
     .at(58, 32), .at(116, 86), .at(180, 140), .at(246, 194), .at(310, 248), .finish]
]


// Reward routes add a local detour BEFORE entering the actual delivery goal.
// Rooms 5/6/7/11 need an extra hop near a high stamp. Room 8 revisits the
// left rooftop after banking its relay echo. Original plans above are unchanged.
private let stampRoomPlans: [[Stage]] = [
    [.at(64, 32), .at(125, 86), .at(210, 140), .stamp, .at(290, 194), .finish],
    [.at(125, 32), .stamp, .at(215, 32), .at(275, 86), .finish],
    [.at(106, 32), .bankAndWait, .stamp, .finish],
    [.at(80, 32), .bankAndWait, .stamp, .finish],
    [.at(118, 32, radius: 7), .bankAndWait, .at(77, 32), .echoHead,
     .at(174, 112), .at(262, 166), .stamp, .finish],
    [.at(64, 32), .at(128, 86), .bankAndWait, .at(64, 32),
     .at(128, 86), .at(210, 140), .stamp, .at(210, 140), .at(290, 194), .finish],
    [.at(92, 32, radius: 7), .at(174, 86), .bankAndWait,
     .at(92, 32, radius: 7), .at(174, 86), .stamp, .at(196, 86), .finish],
    [.at(245, 32), .at(245, 86), .at(164, 140), .bankAndWait,
     .at(245, 32), .at(245, 86), .at(164, 140), .at(78, 194), .stamp, .finish],
    [.at(74, 32), .bankAndWait, .at(135, 32), .at(205, 86), .stamp, .at(288, 140), .finish],
    [.at(122, 32, radius: 7), .bankAndWait, .at(81, 32), .echoHead,
     .at(174, 112), .stamp, .at(274, 166), .finish],
    [.at(64, 32), .at(128, 86), .bankAndWait, .at(64, 32),
     .at(128, 86), .at(212, 140), .stamp, .at(212, 140), .at(300, 194), .finish],
    [.at(58, 32), .at(116, 86), .at(180, 140), .bankAndWait,
     .at(58, 32), .at(116, 86), .at(180, 140), .at(246, 194), .stamp, .at(310, 248), .finish]
]

private func findPath(from engine: GameEngine, to stage: Stage, inputs: [StepInput], requireStamps: Bool = false) -> SearchResult {
    if stage.accepts(engine) {
        return SearchResult(node: SearchNode(engine: engine, inputs: [], score: 0), expanded: 0)
    }
    // Search is run before banking, or after the entire banked replay has ended.
    // No animated-echo phase is discarded by the motion-state deduplication.
    guard engine.echoFrames.isEmpty || engine.echoProgress == 1 else {
        return SearchResult(node: nil, expanded: 0)
    }
    var beam = [SearchNode(engine: engine, inputs: [], score: stage.score(engine))]
    var seen: Set<MotionKey> = [MotionKey(engine)]
    var expanded = 0
    for _ in 0..<depthLimit {
        var next: [SearchNode] = []
        for node in beam {
            for input in inputs {
                var candidate = node.engine
                input.apply(to: &candidate)
                expanded += 1
                // These are constructive, no-fall solutions. A retry remains a
                // legal player action but is not needed to establish this proof.
                guard candidate.attempts == engine.attempts,
                      candidate.player.x.isFinite, candidate.player.y.isFinite,
                      candidate.player.y >= -45 else { continue }
                // Never let an uncollected stamp be hidden by early completion.
                guard !requireStamps || !candidate.completed || candidate.stampsCollected else { continue }
                let route = node.inputs + [input]
                if stage.accepts(candidate) {
                    return SearchResult(node: SearchNode(engine: candidate, inputs: route, score: 0), expanded: expanded)
                }
                guard seen.insert(MotionKey(candidate)).inserted else { continue }
                next.append(SearchNode(engine: candidate, inputs: route, score: stage.score(candidate)))
            }
        }
        if next.isEmpty { break }
        // Tie order is explicit so repeated runs choose the same input witness.
        next.sort {
            if abs($0.score - $1.score) > 0.000_001 { return $0.score < $1.score }
            return $0.inputs.map(\.rawValue).joined(separator: ",") < $1.inputs.map(\.rawValue).joined(separator: ",")
        }
        beam = Array(next.prefix(beamWidth))
    }
    return SearchResult(node: nil, expanded: expanded)
}

private struct RoomProof: Codable {
    var room: Int
    var title: String
    var status: String
    var failureStage: String?
    var actions: [StepInput]
    var actionCount: Int
    var physicsTicks: Int
    var attempts: Int
    var echoesCreated: Int
    var stampCollected: Bool
    var completed: Bool
    var deterministicReplay: Bool
    var searchExpandedNodes: Int
}

private struct ProofReport: Codable {
    var schemaVersion = 1
    var mode: String
    var requiresAllOptionalStamps: Bool
    var framesPerAction = 12
    var secondsPerPhysicsTick = GameEngine.fixedDelta
    var beamWidth: Int
    var maximumActionsPerSearchStage: Int
    var allPassed: Bool
    var notes: [String]
    var rooms: [RoomProof]
}

private func prove(roomIndex: Int, inputs: [StepInput], requireStamps: Bool = false) -> RoomProof {
    var engine = GameEngine(roomIndex: roomIndex)
    var route: [StepInput] = []
    var failure: String?
    var expanded = 0
    let plan = requireStamps ? stampRoomPlans[roomIndex] : roomPlans[roomIndex]
    for stage in plan {
        if engine.completed {
            if requireStamps && !engine.stampsCollected { failure = "Delivery completed before collecting its required stamp" }
            break
        }
        if case .bankAndWait = stage {
            guard engine.canBankEcho else {
                failure = "Echo recording was unavailable at the planned relay"
                break
            }
            route.append(.bank)
            StepInput.bank.apply(to: &engine)
            let replayTicks = engine.echoFrames.reduce(0) { $0 + $1.duration }
            let waitBudget = (replayTicks + 11) / 12 + 2
            var waits = 0
            while engine.echoProgress < 1 && waits < waitBudget {
                StepInput.wait.apply(to: &engine)
                route.append(.wait)
                waits += 1
            }
            guard engine.echoProgress == 1, engine.attempts == 1 else {
                failure = "Recorded echo did not reach its waiting pose safely"
                break
            }
        } else {
            let found = findPath(from: engine, to: stage, inputs: inputs, requireStamps: requireStamps)
            expanded += found.expanded
            guard let solution = found.node else {
                failure = stage.description(in: engine)
                break
            }
            engine = solution.engine
            route.append(contentsOf: solution.inputs)
        }
    }

    // Verification replays the discovered witness from a fresh real room, using
    // only public input actions. It does not reuse a searched endpoint snapshot.
    var replay = GameEngine(roomIndex: roomIndex)
    for input in route { input.apply(to: &replay) }
    let deterministic = replay == engine
    let passed = failure == nil && replay.completed && replay.attempts == 1
        && deterministic && (roomIndex < 2 || replay.echoesCreated > 0)
        && (!requireStamps || replay.stampsCollected)
    return RoomProof(room: roomIndex + 1, title: engine.room.title,
                     status: passed ? "passed" : (failure != nil ? "no-route-within-search-budget" : "replay-failed"),
                     failureStage: failure, actions: route, actionCount: route.count,
                     physicsTicks: replay.tick, attempts: replay.attempts,
                     echoesCreated: replay.echoesCreated, stampCollected: replay.stampsCollected,
                     completed: replay.completed, deterministicReplay: deterministic,
                     searchExpandedNodes: expanded)
}

@main
private enum StepRoomProof {
    static func main() {
        let args = ProcessInfo.processInfo.arguments
        let basic = args.contains("--basic-controls")
        let requireStamps = args.contains("--require-stamps")
        let inputs: [StepInput] = basic
            ? [.right, .hop, .wait, .left]
            : [.right, .hopRight, .hop, .wait, .left, .hopLeft]
        var indices = Array(LevelCatalog.levels.indices)
        if let option = args.firstIndex(of: "--room"), option + 1 < args.count,
           let number = Int(args[option + 1]), LevelCatalog.levels.indices.contains(number - 1) {
            indices = [number - 1]
        }
        guard LevelCatalog.levels.count == roomPlans.count,
              LevelCatalog.levels.count == stampRoomPlans.count else {
            print("{\"error\":\"Catalog changed: update the waypoint plans before claiming coverage\"}")
            exit(2)
        }
        let rooms = indices.map { prove(roomIndex: $0, inputs: inputs, requireStamps: requireStamps) }
        let success = rooms.allSatisfy { $0.status == "passed" }
        let report = ProofReport(mode: basic ? "original-step-controls" : "step-controls-with-directional-hop",
                                 requiresAllOptionalStamps: requireStamps,
                                 beamWidth: beamWidth, maximumActionsPerSearchStage: depthLimit,
                                 allPassed: success,
                                 notes: [
                                    "Executed against the actual compiled project core, not a physics substitute.",
                                    "Each movement, wait, or hop action requests exactly twelve fixed physics ticks; completed rooms ignore remaining ticks.",
                                    "Send echo uses the public bankEcho action and does not itself advance time.",
                                    "All returned action sequences are replayed from a fresh GameEngine; passing requires an actual delivery, no falls, and identical final state.",
                                    "A bounded-search miss is not proof of impossibility. Successful engine replay does not establish UIKit/SwiftUI accessibility or physical-device usability.",
                                    requireStamps
                                        ? "This mode requires the actual optional stamp in every requested room before delivery; passing still does not certify real UI accessibility interaction."
                                        : "Night stamps are recorded when collected, but this mode does not claim every optional stamp is accessible."
                                 ], rooms: rooms)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(report)
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data([10]))
        } catch {
            print("{\"error\":\"Could not encode proof report\"}")
            exit(2)
        }
        exit(success ? 0 : 1)
    }
}
