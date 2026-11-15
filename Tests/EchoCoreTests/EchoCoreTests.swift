import XCTest
@testable import EchoCore

final class EchoCoreTests: XCTestCase {
    enum Action { case walk(Double); case hop(Double, Double); case wait(Int); case bank }
    let routes: [[Action]] = [
        [.walk(64), .hop(125, 86), .hop(210, 140), .hop(290, 194), .walk(315)],
        [.walk(125), .hop(215, 32), .hop(275, 86), .walk(315)],
        [.walk(106), .bank, .wait(100), .walk(315)],
        [.walk(80), .bank, .wait(100), .walk(315)],
        [.walk(118), .bank, .wait(100), .walk(77), .hop(118, 58), .hop(174, 112), .hop(262, 166), .walk(315)],
        [.walk(64), .hop(128, 86), .bank, .wait(160), .walk(64), .hop(128, 86), .hop(210, 140), .hop(290, 194), .walk(315)],
        [.walk(92), .hop(174, 86), .bank, .wait(150), .walk(92), .hop(174, 86), .walk(315)],
        [.walk(245), .hop(245, 86), .hop(164, 140), .bank, .wait(300), .walk(315)],
        [.walk(74), .bank, .wait(100), .walk(135), .hop(205, 86), .hop(288, 140), .walk(315)],
        [.walk(122), .bank, .wait(100), .walk(81), .hop(122, 58), .hop(174, 112), .hop(274, 166), .walk(315)],
        [.walk(64), .hop(128, 86), .bank, .wait(160), .walk(64), .hop(128, 86), .hop(212, 140), .hop(300, 194), .walk(315)],
        [.walk(58), .hop(116, 86), .hop(180, 140), .bank, .wait(240), .walk(58), .hop(116, 86), .hop(180, 140), .hop(246, 194), .hop(310, 248), .walk(315)]
    ]

    @discardableResult func execute(_ actions: [Action], on engine: inout GameEngine, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        for action in actions {
            if engine.completed { return true }
            switch action {
            case .bank: engine.bankEcho()
            case .wait(let count): for _ in 0..<count { engine.step(move: 0) }
            case .walk(let target):
                var reached = false
                for _ in 0..<500 {
                    let delta = target - engine.player.x
                    if abs(delta) < 2.5 && abs(engine.player.vx) < 8 { reached = true; break }
                    engine.step(move: abs(delta) < 2.3 ? 0 : (delta > 0 ? 1 : -1))
                    if engine.completed { reached = true; break }
                }
                if !reached { XCTFail("Walk failed room \(engine.room.id) to \(target), at \(engine.player)", file: file, line: line); return false }
            case .hop(let target, let y):
                for _ in 0..<8 { engine.step(move: 0) }
                let direction = target - engine.player.x
                engine.step(move: abs(direction) < 2 ? 0 : (direction > 0 ? 1 : -1), jump: true)
                var reached = false
                for _ in 0..<240 {
                    let delta = target - engine.player.x
                    engine.step(move: abs(delta) < 2.3 ? 0 : (delta > 0 ? 1 : -1))
                    if engine.completed || (engine.player.grounded && abs(engine.player.y - y) < 1 && abs(delta) < 2.5) { reached = true; break }
                }
                if !reached { XCTFail("Hop failed room \(engine.room.id) to (\(target),\(y)), at \(engine.player)", file: file, line: line); return false }
            }
        }
        return true
    }

    func testEveryRoomHasExecutedPhysicalSolution() {
        XCTAssertEqual(routes.count, LevelCatalog.levels.count)
        for index in LevelCatalog.levels.indices {
            var engine = GameEngine(roomIndex: index)
            XCTAssertTrue(execute(routes[index], on: &engine))
            XCTAssertTrue(engine.completed, "Room \(index + 1) did not reach its actual gated goal")
            XCTAssertEqual(engine.attempts, 1, "Solution for room \(index + 1) fell")
            if index >= 2 { XCTAssertGreaterThan(engine.echoesCreated, 0) }
        }
    }
    func testEveryOptionalStampHasExecutedPhysicalCollection() {
        var stampRoutes = routes
        stampRoutes[2] = [.walk(106), .bank, .wait(100), .walk(180), .hop(216, 32), .walk(315)]
        stampRoutes[3] = [.walk(80), .bank, .wait(100), .walk(130), .hop(190, 86), .walk(315)]
        stampRoutes[4].insert(.hop(262, 166), at: stampRoutes[4].count - 1)
        stampRoutes[5].insert(.hop(210, 140), at: stampRoutes[5].count - 2)
        stampRoutes[6] = [.walk(92), .hop(174, 86), .bank, .wait(150), .walk(92), .hop(174, 86), .hop(204, 86), .walk(315)]
        stampRoutes[7] = [.walk(245), .hop(245, 86), .hop(164, 140), .bank, .wait(300), .walk(245), .hop(245, 86), .hop(164, 140), .hop(78, 194), .walk(315)]
        for index in LevelCatalog.levels.indices {
            var engine = GameEngine(roomIndex: index)
            XCTAssertTrue(execute(stampRoutes[index], on: &engine))
            XCTAssertTrue(engine.stampsCollected, "Stamp in room \(index + 1) was not collected")
            XCTAssertTrue(engine.completed, "Stamp route in room \(index + 1) did not finish")
        }
    }

    func testDeterministicInputsProduceIdenticalSnapshots() throws {
        var first = GameEngine(roomIndex: 5)
        var second = first
        for tick in 0..<600 {
            let movement = tick % 140 < 70 ? 1.0 : -1.0
            let jump = tick % 43 == 0
            first.step(move: movement, jump: jump); second.step(move: movement, jump: jump)
            if tick == 160 { first.bankEcho(); second.bankEcho() }
        }
        XCTAssertEqual(first, second)
    }
    func testEchoHoldsRelayAfterReplayAndRetryPreservesRoute() {
        var engine = GameEngine(roomIndex: 2)
        execute([.walk(106), .bank, .wait(200)], on: &engine)
        XCTAssertTrue(engine.gateOpen)
        XCTAssertEqual(engine.echoProgress, 1)
        let route = engine.echoFrames
        engine.retry()
        XCTAssertEqual(engine.echoFrames, route)
        XCTAssertEqual(engine.player.x, engine.room.spawn.x)
        engine.clearEcho()
        XCTAssertTrue(engine.echoFrames.isEmpty)
        XCTAssertFalse(engine.gateOpen)
    }
    func testEchoHeadIsRequiredForHighRoofRoute() {
        var engine = GameEngine(roomIndex: 4)
        execute([.walk(118), .bank, .wait(100), .walk(77), .hop(118, 58)], on: &engine)
        XCTAssertEqual(engine.player.y, 58, accuracy: 0.1)
        XCTAssertTrue(engine.player.grounded)
        XCTAssertFalse(engine.completed)
    }
    func testClosedGoalCannotCompleteWithoutBothRelays() {
        var engine = GameEngine(roomIndex: 3)
        execute([.walk(315)], on: &engine)
        XCTAssertFalse(engine.completed)
        XCTAssertFalse(engine.gateOpen)
        XCTAssertTrue(engine.activePlateIDs.contains(1))
        XCTAssertFalse(engine.activePlateIDs.contains(0))
    }
    func testFullSnapshotRestoresMidairAndEchoPlaybackExactly() throws {
        var engine = GameEngine(roomIndex: 5)
        execute([.walk(64), .hop(128, 86), .bank], on: &engine)
        for _ in 0..<30 { engine.step(move: 1) }
        engine.step(move: 1, jump: true)
        for _ in 0..<8 { engine.step(move: 1) }
        let data = try JSONEncoder().encode(engine)
        var restored = try XCTUnwrap(GameEngine.restore(from: data))
        XCTAssertEqual(engine, restored)
        for frame in 0..<180 {
            engine.step(move: -0.5, jump: frame == 80)
            restored.step(move: -0.5, jump: frame == 80)
        }
        XCTAssertEqual(engine, restored)
    }
    func testMalformedSaveRejectedAndRoomIndexClamped() {
        XCTAssertNil(GameEngine.restore(from: Data("not json".utf8)))
        XCTAssertEqual(GameEngine(roomIndex: -5).roomIndex, 0)
        XCTAssertEqual(GameEngine(roomIndex: 999).roomIndex, 11)
    }
    func testFallRestartsImmediatelyAndRetainsEcho() {
        var engine = GameEngine(roomIndex: 1)
        execute([.walk(125), .bank], on: &engine)
        let echo = engine.echoFrames
        for _ in 0..<90 { engine.step(move: 1) }
        XCTAssertGreaterThan(engine.attempts, 1)
        XCTAssertEqual(engine.echoFrames, echo)
    }
    func testGroundedJumpAndAirJumpPrevention() {
        var engine = GameEngine()
        engine.step(move: 0)
        engine.step(move: 0, jump: true)
        XCTAssertGreaterThan(engine.player.vy, 0)
        for _ in 0..<10 { engine.step(move: 0) }
        let before = engine.player.vy
        engine.step(move: 0, jump: true)
        XCTAssertLessThan(engine.player.vy, before)
    }
    func testCoyoteJumpWorksJustAfterLeavingAnEdge() {
        var engine = GameEngine(roomIndex: 1)
        while engine.player.x < 151 { engine.step(move: 1) }
        XCTAssertFalse(engine.player.grounded)
        engine.step(move: 1, jump: true)
        XCTAssertGreaterThan(engine.player.vy, 0, "A one-frame late jump should receive coyote time")
    }
    func testBufferedJumpFiresOnLanding() {
        var engine = GameEngine()
        engine.step(move: 0)
        engine.step(move: 0, jump: true)
        while engine.player.vy > -240 { engine.step(move: 0) }
        XCTAssertFalse(engine.player.grounded)
        engine.step(move: 0, jump: true)
        var relaunched = false
        for _ in 0..<12 {
            engine.step(move: 0)
            if engine.player.vy > 250 { relaunched = true }
        }
        XCTAssertTrue(relaunched, "A hop queued shortly before landing should fire after landing")
    }
    func testStampStaysCollectedThroughRetryAndClear() {
        var engine = GameEngine()
        execute([.walk(64), .hop(125, 86), .hop(210, 140)], on: &engine)
        XCTAssertTrue(engine.stampsCollected)
        engine.bankEcho()
        engine.retry()
        engine.clearEcho()
        XCTAssertTrue(engine.stampsCollected)
    }
    func testNonFiniteMovementIsIgnored() {
        var engine = GameEngine()
        for _ in 0..<30 { engine.step(move: .nan) }
        XCTAssertEqual(engine.player.x, engine.room.spawn.x)
        XCTAssertTrue(engine.player.y.isFinite)
    }

    func testStationaryRecordingIsLosslessAndCompact() throws {
        var engine = GameEngine(roomIndex: 2)
        for _ in 0..<4000 { engine.step(move: 0) }
        XCTAssertLessThan(engine.recording.count, 5)
        XCTAssertEqual(engine.recordingSeconds, 4001.0 / 60, accuracy: 0.001)
        engine.bankEcho()
        for _ in 0..<3999 { engine.step(move: 0) }
        XCTAssertLessThan(engine.echoProgress, 1)
        engine.step(move: 0)
        XCTAssertEqual(engine.echoProgress, 1)
        XCTAssertNotNil(GameEngine.restore(from: try JSONEncoder().encode(engine)))
    }
    func testRecordingCapStillAllowsMovementBankAndRestore() throws {
        var engine = GameEngine(roomIndex: 2)
        for tick in 0..<10000 { engine.step(move: tick % 100 < 50 ? 1 : -1) }
        XCTAssertTrue(engine.recordingFull)
        XCTAssertEqual(engine.recording.count, GameEngine.maxRecordingFrames)
        let captured = engine.recording
        let position = engine.player.x
        for _ in 0..<10 { engine.step(move: 1) }
        XCTAssertNotEqual(engine.player.x, position)
        XCTAssertEqual(engine.recording, captured)
        XCTAssertNotNil(GameEngine.restore(from: try JSONEncoder().encode(engine)))
        engine.bankEcho()
        XCTAssertEqual(engine.echoFrames, captured)
        XCTAssertFalse(engine.recordingFull)
    }
    func testMalformedPrivatePlaybackCounterIsRejected() throws {
        var engine = GameEngine(roomIndex: 2)
        execute([.walk(106), .bank], on: &engine)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(engine)) as? [String: Any])
        object["echoTick"] = -1
        XCTAssertNil(GameEngine.restore(from: try JSONSerialization.data(withJSONObject: object)))
    }
    func testAscendingEchoCatchesCourierWithRelativeSweep() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(GameEngine(roomIndex: 2))) as? [String: Any])
        object["player"] = ["x": 100.0, "y": 70.0, "vx": 0.0, "vy": -10.0, "grounded": false, "facing": 1] as [String: Any]
        object["echoFrames"] = [["x": 100.0, "y": 40.0, "facing": 1, "grounded": false, "duration": 1], ["x": 100.0, "y": 50.0, "facing": 1, "grounded": false, "duration": 1]]
        var engine = try XCTUnwrap(GameEngine.restore(from: JSONSerialization.data(withJSONObject: object)))
        engine.step(move: 0)
        XCTAssertTrue(engine.player.grounded)
        XCTAssertEqual(engine.player.y, 76, accuracy: 0.001)
    }
    func testDescendingEchoCarriesItsRiderWithoutDroppingSupport() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(GameEngine(roomIndex: 2))) as? [String: Any])
        object["player"] = ["x": 100.0, "y": 76.0, "vx": 0.0, "vy": 0.0, "grounded": true, "facing": 1] as [String: Any]
        object["ridingEcho"] = true
        object["echoFrames"] = [["x": 100.0, "y": 50.0, "facing": 1, "grounded": false, "duration": 1], ["x": 103.0, "y": 40.0, "facing": 1, "grounded": false, "duration": 1]]
        var engine = try XCTUnwrap(GameEngine.restore(from: JSONSerialization.data(withJSONObject: object)))
        engine.step(move: 0)
        XCTAssertTrue(engine.player.grounded)
        XCTAssertEqual(engine.player.x, 103, accuracy: 0.001)
        XCTAssertEqual(engine.player.y, 66, accuracy: 0.001)
    }

    private func snapshotObject(_ engine: GameEngine = GameEngine(roomIndex: 2)) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(engine)) as? [String: Any])
    }

    func testUnsafeFinitePlayerSaveValuesAreRejected() throws {
        for field in ["x", "y", "vx", "vy"] {
            for value in [Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
                var object = try snapshotObject()
                var player = try XCTUnwrap(object["player"] as? [String: Any])
                player[field] = value
                object["player"] = player
                XCTAssertNil(GameEngine.restore(from: try JSONSerialization.data(withJSONObject: object)),
                             "Extreme finite player \(field) must not enter the simulation")
            }
        }
        var overflow = try snapshotObject()
        var player = try XCTUnwrap(overflow["player"] as? [String: Any])
        player["y"] = Double.greatestFiniteMagnitude
        player["vy"] = Double.greatestFiniteMagnitude
        overflow["player"] = player
        XCTAssertNil(GameEngine.restore(from: try JSONSerialization.data(withJSONObject: overflow)),
                     "This finite pair previously overflowed y on the next physics tick")
    }

    func testUnsafeFiniteEchoAndRecordingPosesAreRejected() throws {
        for key in ["echoFrames", "recording"] {
            for coordinate in ["x", "y"] {
                for value in [Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
                    var object = try snapshotObject()
                    var frame: [String: Any] = ["x": 24.0, "y": 32.0, "facing": 1, "grounded": false, "duration": 1]
                    frame[coordinate] = value
                    object[key] = [frame]
                    XCTAssertNil(GameEngine.restore(from: try JSONSerialization.data(withJSONObject: object)),
                                 "Extreme finite \(key) \(coordinate) must be rejected before echo carry")
                }
            }
        }
    }

    func testHugeTickCannotAdmitCoordinatesUnsafeForRendering() throws {
        for key in ["player", "echoFrames", "recording"] {
            var object = try snapshotObject()
            object["tick"] = Int.max / 4
            let unsafeY = Double(Int.max) * 2
            if key == "player" {
                var player = try XCTUnwrap(object["player"] as? [String: Any])
                player["y"] = unsafeY
                object["player"] = player
            } else {
                object[key] = [["x": 24.0, "y": unsafeY, "facing": 1, "grounded": false, "duration": 1] as [String: Any]]
            }
            XCTAssertNil(GameEngine.restore(from: try JSONSerialization.data(withJSONObject: object)),
                         "A huge tick must not allow \(key) coordinates that trap when rendered as Int")
        }
    }

    func testMalformedSaveStateInvariantsAreRejected() throws {
        let baseline = try snapshotObject()
        var cases: [(String, [String: Any])] = []
        var object = baseline
        var player = try XCTUnwrap(object["player"] as? [String: Any])
        player["grounded"] = true
        player["vy"] = 15.0
        object["player"] = player
        cases.append(("grounded courier with vertical velocity", object))

        object = baseline
        player = try XCTUnwrap(object["player"] as? [String: Any])
        player["grounded"] = true
        object["player"] = player
        object["ridingEcho"] = true
        cases.append(("riding a missing echo", object))
        object["echoFrames"] = [["x": 24.0, "y": 32.0, "facing": 1, "grounded": true, "duration": 1] as [String: Any]]
        cases.append(("rider below the echo head", object))

        object = baseline
        object["activePlateIDs"] = [999]
        cases.append(("relay outside this room", object))
        object = baseline
        player = try XCTUnwrap(object["player"] as? [String: Any])
        player["facing"] = 0
        object["player"] = player
        cases.append(("invalid facing", object))
        object = baseline
        object["echoFrameAge"] = 1
        cases.append(("playback age without an echo", object))
        object = baseline
        object["recordingTickCount"] = 2
        object["recording"] = [["x": 24.0, "y": 32.0, "facing": 1, "grounded": false, "duration": 2] as [String: Any]]
        cases.append(("more recorded time than elapsed simulation time", object))

        for (name, invalid) in cases {
            XCTAssertNil(GameEngine.restore(from: try JSONSerialization.data(withJSONObject: invalid)), name)
        }
    }

    func testSaveEnvelopePreservesBoundaryAndTallEchoPoses() throws {
        for x in [0.0, GameEngine.worldWidth - GameEngine.playerWidth] {
            var object = try snapshotObject()
            object["tick"] = 100
            let direction = x == 0 ? -1 : 1
            object["player"] = ["x": x, "y": 1200.0, "vx": Double(direction) * GameEngine.runSpeed,
                                "vy": GameEngine.jumpSpeed, "grounded": false, "facing": direction] as [String: Any]
            let frame: [String: Any] = ["x": x, "y": 1200.0, "facing": direction, "grounded": false, "duration": 1]
            object["echoFrames"] = [frame]
            object["recording"] = [frame]
            var restored = try XCTUnwrap(GameEngine.restore(from: JSONSerialization.data(withJSONObject: object)))
            XCTAssertEqual(restored.player.x, x)
            XCTAssertGreaterThan(restored.player.y, GameEngine.worldHeight,
                                 "A visible-world ceiling would incorrectly reject tall echo routes")
            restored.step(move: Double(direction))
            XCTAssertEqual(restored.player.x, x)
            XCTAssertTrue(restored.player.y.isFinite)
            XCTAssertNotNil(GameEngine.restore(from: try JSONEncoder().encode(restored)))
        }
        var edge = try snapshotObject()
        edge["tick"] = 100
        edge["player"] = ["x": 0.0, "y": -60.0, "vx": -GameEngine.runSpeed,
                          "vy": -330.0, "grounded": false, "facing": -1] as [String: Any]
        var restored = try XCTUnwrap(GameEngine.restore(from: JSONSerialization.data(withJSONObject: edge)))
        restored.step(move: -1)
        XCTAssertEqual(restored.attempts, 2, "The fall boundary is accepted and retries safely on the next tick")
        XCTAssertEqual(restored.player.y, restored.room.spawn.y)
        XCTAssertNotNil(GameEngine.restore(from: try JSONEncoder().encode(restored)))
    }

    func testRisingEchoCatchesASlowerRisingCourier() throws {
        var object = try snapshotObject()
        object["player"] = ["x": 100.0, "y": 75.0, "vx": 0.0, "vy": 90.0, "grounded": false, "facing": 1] as [String: Any]
        object["echoFrames"] = [["x": 100.0, "y": 48.0, "facing": 1, "grounded": false, "duration": 1],
                                ["x": 100.0, "y": 53.0, "facing": 1, "grounded": false, "duration": 1]]
        var engine = try XCTUnwrap(GameEngine.restore(from: JSONSerialization.data(withJSONObject: object)))
        engine.step(move: 0)
        XCTAssertTrue(engine.player.grounded)
        XCTAssertEqual(engine.player.y, 79, accuracy: 0.001)
        XCTAssertEqual(engine.player.vy, 0)
        XCTAssertNotNil(GameEngine.restore(from: try JSONEncoder().encode(engine)))
    }

    func testCourierCanPassThroughEchoFromBelow() throws {
        var object = try snapshotObject()
        object["player"] = ["x": 100.0, "y": 60.0, "vx": 0.0, "vy": 330.0, "grounded": false, "facing": 1] as [String: Any]
        object["echoFrames"] = [["x": 100.0, "y": 50.0, "facing": 1, "grounded": false, "duration": 1]]
        var engine = try XCTUnwrap(GameEngine.restore(from: JSONSerialization.data(withJSONObject: object)))
        for _ in 0..<4 { engine.step(move: 0) }
        XCTAssertFalse(engine.player.grounded)
        XCTAssertGreaterThan(engine.player.y, 76)
        XCTAssertGreaterThan(engine.player.vy, 0)
    }

    func testJumpDetachesFromMovingEcho() throws {
        for destinationY in [40.0, 55.25] {
            var object = try snapshotObject()
            object["player"] = ["x": 100.0, "y": 76.0, "vx": 0.0, "vy": 0.0, "grounded": true, "facing": 1] as [String: Any]
            object["ridingEcho"] = true
            object["echoFrames"] = [["x": 100.0, "y": 50.0, "facing": 1, "grounded": false, "duration": 1],
                                    ["x": 100.0, "y": destinationY, "facing": 1, "grounded": false, "duration": 1]]
            var engine = try XCTUnwrap(GameEngine.restore(from: JSONSerialization.data(withJSONObject: object)))
            engine.step(move: 0, jump: true)
            XCTAssertFalse(engine.player.grounded, "The echo must not consume a jump as it moves to \(destinationY)")
            XCTAssertEqual(engine.player.y, 81.25, accuracy: 0.001)
            XCTAssertEqual(engine.player.vy, 315, accuracy: 0.001)
        }
    }

    func testAuthoredSolutionActionBoundariesRemainRestorable() throws {
        for index in LevelCatalog.levels.indices {
            var engine = GameEngine(roomIndex: index)
            for action in routes[index] {
                XCTAssertTrue(execute([action], on: &engine))
                let restored = try XCTUnwrap(GameEngine.restore(from: JSONEncoder().encode(engine)),
                                            "Room \(index + 1) must remain restorable throughout its solution")
                XCTAssertEqual(restored, engine)
            }
            XCTAssertTrue(engine.completed)
        }
    }

    func testRoomOneAccessibleStepControlSequence() {
        var engine = GameEngine()
        let sequence: [(Double, Bool, Int)] = [(1, false, 3), (0, true, 1), (1, false, 2), (0, true, 1), (1, false, 3), (0, true, 1), (1, false, 4)]
        for (move, jump, count) in sequence {
            for block in 0..<count {
                for frame in 0..<12 { engine.step(move: move, jump: jump && block == 0 && frame == 0) }
            }
        }
        XCTAssertTrue(engine.completed)
    }

    func testRoomsAreBoundedAndDistinct() {
        XCTAssertEqual(Set(LevelCatalog.levels.map(\.title)).count, 12)
        for room in LevelCatalog.levels {
            XCTAssertGreaterThan(room.platforms.count, 0)
            XCTAssertLessThanOrEqual(room.goal.maxX, GameEngine.worldWidth)
            XCTAssertLessThanOrEqual(room.goal.maxY, GameEngine.worldHeight)
            XCTAssertEqual(Set(room.platforms.map(\.id)).count, room.platforms.count)
            XCTAssertEqual(Set(room.plates.map(\.id)).count, room.plates.count)
        }
    }
}
