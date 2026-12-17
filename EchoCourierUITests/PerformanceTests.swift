import Foundation
import XCTest

/// Sustained normal touch play, separate from the deterministic Step-control campaign.
/// Three measured windows plus XCTest's discarded warmup target 4 × 45 seconds of
/// active play. Each window stops after the current UI command finishes, so gesture
/// synchronization can extend it slightly. Launch, reset, screenshots and receipt
/// attachments are outside the measurement boundaries.
///
/// CPU, memory and hitches target the app process. Clock time also includes UI-test
/// command/synchronization overhead. Simulator results characterize this simulator
/// run; they do not certify device frame pacing, thermal behavior, battery use or
/// performance on the oldest supported physical iPhone. No baseline is invented.
///
/// API references checked against the installed Xcode headers and Apple's docs:
/// https://developer.apple.com/documentation/xctest/xcthitchmetric
/// https://developer.apple.com/documentation/xctest/xctmeasureoptions/iterationcount
@MainActor
final class PerformanceTests: XCTestCase {
    private var app: XCUIApplication!
    private let windowSeconds: TimeInterval = 45

    @MainActor
    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    @MainActor
    override func tearDown() async throws {
        app?.terminate()
        app = nil
    }

    func testSustainedContinuousPlayMetrics() throws {
        guard #available(iOS 26.0, *) else {
            throw XCTSkip("XCTHitchMetric requires iOS 26 or later. This complete CPU/memory/time/hitch scenario was not run; no substitute hitch estimate is recorded.")
        }

        app.launchArguments = ["--uitesting", "--fresh", "--skip-onboarding"]
        app.launch()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        try reveal(play)
        play.tap()
        XCTAssertTrue(room.waitForExistence(timeout: 5))
        guard !app.buttons["Wait one step"].exists else {
            throw XCTSkip("Step controls are active, possibly through VoiceOver. This scenario requires normal continuous touch play and does not change assistive-technology settings.")
        }
        try requireNormalRoom()
        capture("Performance-context-before-measurement")
        attachScenarioDescription()

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        var invocation = 0

        measure(metrics: [
            XCTClockMetric(),
            XCTCPUMetric(application: app),
            XCTMemoryMetric(application: app),
            XCTHitchMetric(application: app)
        ], options: options) {
            invocation += 1
            do {
                // Keep the same process alive through all windows. A public reset
                // restores the starting pose without restarting the app's caches.
                try self.resetUsingPublicControls()
                self.startMeasuring()
                let result = Result { try self.exerciseContinuousPlay() }
                self.stopMeasuring()

                switch result {
                case .success(let receipt):
                    XCTAssertGreaterThanOrEqual(receipt.completedCycles, 1,
                        "Each window must actually execute movement, hop, bank, retry and clear.")
                    try self.requireNormalRoom()
                    self.attach(receipt, invocation: invocation)
                case .failure(let error):
                    XCTFail("The measured gameplay scenario did not finish correctly: \(error)")
                }
            } catch {
                XCTFail("Performance scenario setup/state check failed: \(error)")
            }
        }

        capture("Performance-context-after-measurement")
        // Confirm that the confined workload never completes or unlocks a room.
        app.buttons["Pause"].tap()
        let depot = app.buttons["Back to depot"]
        XCTAssertTrue(depot.waitForExistence(timeout: 3))
        try reveal(depot)
        depot.tap()
        let routes = app.buttons["Routes"]
        try reveal(routes)
        routes.tap()
        XCTAssertTrue(app.staticTexts["0 of 12 delivered"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Route 2"].exists)
        XCTAssertFalse(app.buttons["Route 2"].isEnabled)
    }

    private var room: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "Room").firstMatch
    }

    private func resetUsingPublicControls() throws {
        try requireNormalRoom()
        let clear = app.buttons["Clear echo"]
        if clear.isEnabled { clear.tap() }
        else { app.buttons["Retry"].tap() }
        try waitForRoomValue("No echo recorded.")
        try require(try courierX() < 35, "Reset must return the courier to the starting area.")
    }

    private func exerciseContinuousPlay() throws -> WorkloadReceipt {
        let started = ProcessInfo.processInfo.systemUptime
        let deadline = started + windowSeconds
        var receipt = WorkloadReceipt()
        var phase = 0

        // Rightward holds are short and each cycle returns to the left wall.
        // The route never approaches the room-1 postbox on the high right ledge.
        // Long holds keep the real frame loop running; they are not sleeps or steps.
        while ProcessInfo.processInfo.systemUptime < deadline {
            switch phase {
            case 0:
                app.buttons["Move left"].press(forDuration: 1.5)
                receipt.record("Left-wall hold (1.5 s)")
            case 1:
                let before = try courierX()
                app.buttons["Move right"].press(forDuration: 0.45)
                let after = try courierX()
                try require(after > before + 8, "A held right control must visibly move the courier.")
                receipt.record("Short right hold (0.45 s)")
            case 2:
                app.buttons["Hop"].tap()
                try waitForRoomValue("In the air.", timeout: 1)
                receipt.record("Hop, observed airborne")
            case 3:
                app.buttons["Move left"].press(forDuration: 0.8)
                receipt.record("Return left (0.8 s)")
            case 4:
                let bank = app.buttons["Bank echo"]
                try require(bank.isEnabled, "A real recorded route must be available to bank.")
                bank.tap()
                try waitForRoomValue("Echo active.")
                receipt.record("Bank recorded echo")
            case 5:
                app.buttons["Move right"].press(forDuration: 0.35)
                receipt.record("Move beside replaying echo (0.35 s)")
            case 6:
                app.buttons["Move left"].press(forDuration: 2)
                receipt.record("Left hold with echo (2 s)")
            case 7:
                app.buttons["Retry"].tap()
                try waitForRoomValue("Echo active.")
                try require(try courierX() < 35, "Retry must reset the courier while retaining the echo.")
                receipt.record("Retry with retained echo")
            case 8:
                app.buttons["Move left"].press(forDuration: 2)
                receipt.record("Left hold during restarted replay (2 s)")
            default:
                let clear = app.buttons["Clear echo"]
                try require(clear.isEnabled, "The replayed echo must remain available to clear.")
                clear.tap()
                try waitForRoomValue("No echo recorded.")
                try require(!clear.isEnabled, "Clear must remove the echo.")
                receipt.record("Clear echo")
                receipt.completedCycles += 1
            }
            phase = (phase + 1) % 10
        }
        receipt.elapsedSeconds = ProcessInfo.processInfo.systemUptime - started
        return receipt
    }

    private func requireNormalRoom() throws {
        try require(app.state == .runningForeground, "The game must stay in the foreground.")
        try require(app.staticTexts["First light"].exists, "The scenario must remain in room 1.")
        try require(room.exists, "The real gameplay room must remain visible.")
        try require(!app.buttons["Wait one step"].exists, "Step mode must not replace continuous play.")
        try require(!app.buttons["Resume"].exists, "The measured route must not be paused.")
        try require(!app.buttons["Next delivery"].exists, "The confined route must not complete a delivery.")
        for id in ["Move left", "Move right", "Hop", "Retry"] {
            try require(app.buttons[id].isEnabled && app.buttons[id].isHittable,
                        "Public gameplay control must be active and reachable: \(id)")
        }
    }

    private func reveal(_ element: XCUIElement) throws {
        _ = element.waitForExistence(timeout: 2)
        for _ in 0..<5 where !element.isHittable { app.swipeUp() }
        for _ in 0..<8 where !element.isHittable { app.swipeDown() }
        try require(element.exists && element.isHittable,
                    "The depot or pause control must be reachable: \(element.identifier)")
    }

    private func waitForRoomValue(_ text: String, timeout: TimeInterval = 1.5) throws {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        repeat {
            if (room.value as? String)?.contains(text) == true { return }
            Thread.sleep(forTimeInterval: 0.04)
        } while ProcessInfo.processInfo.systemUptime < deadline
        throw ScenarioFailure(description: "Expected '\(text)' in the public room state; received \(String(describing: room.value)).")
    }

    private func courierX() throws -> Double {
        guard let value = room.value as? String else {
            throw ScenarioFailure(description: "The room has no accessible position description.")
        }
        let parts = value.split(separator: " ")
        guard parts.count >= 4, parts[0] == "Courier", parts[1] == "at",
              let x = Double(parts[2]) else {
            throw ScenarioFailure(description: "Cannot read courier position from: \(value)")
        }
        return x
    }

    private func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw ScenarioFailure(description: message) }
    }

    private struct ScenarioFailure: Error, CustomStringConvertible {
        let description: String
    }

    private struct WorkloadReceipt {
        var elapsedSeconds: TimeInterval = 0
        var completedCycles = 0
        var actionCounts: [String: Int] = [:]

        mutating func record(_ action: String) { actionCounts[action, default: 0] += 1 }
    }

    private func attach(_ receipt: WorkloadReceipt, invocation: Int) {
        let kind = invocation == 1 ? "warmup (XCTest discards its metrics)" : "measured sample \(invocation - 1)"
        let counts = receipt.actionCounts.keys.sorted().map {
            "\($0): \(receipt.actionCounts[$0, default: 0])"
        }.joined(separator: "\n")
        let text = """
        Invocation \(invocation): \(kind)
        Active-window target: \(windowSeconds) seconds
        Observed scenario elapsed: \(String(format: "%.3f", receipt.elapsedSeconds)) seconds
        Complete public-control cycles: \(receipt.completedCycles)
        The deadline is checked between commands; a command already in flight may finish after it.
        The test requests raw app CPU, memory, hitch and clock metrics from XCTest.
        Verify their presence and values in the result bundle before interpreting this receipt.
        These action receipts and screenshots provide context, not a substitute for those metrics.

        \(counts)
        """
        let attachment = XCTAttachment(string: text)
        attachment.name = "Continuous-play-invocation-\(invocation)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func attachScenarioDescription() {
        #if targetEnvironment(simulator)
        let environment = "Simulator: results are specific to this host/runtime; physical-device thermal, battery and frame-pacing QA remain separate."
        #else
        let environment = "Physical device: this scenario alone does not establish thermal, battery or representative-device coverage."
        #endif
        let attachment = XCTAttachment(string: """
        Afterglow continuous-play performance scenario
        OS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        \(environment)
        One normal --uitesting --fresh --skip-onboarding launch; no engine or completion shortcuts.
        Normal held touch controls, hops, recorded echo playback, retry and clear remain active in room 1.
        Bank/retry/clear invoke normal persistence, and continuous play retains ordinary autosaving.
        XCTest executes one discarded warmup plus three measured windows of approximately 45 seconds.
        Measurement excludes launch, inter-window resets, screenshots, these receipts and final route checks.
        App-target metrics: XCTCPUMetric, XCTMemoryMetric, XCTHitchMetric; elapsed: XCTClockMetric.
        No performance baseline or custom acceptance threshold is supplied. Inspect all raw measurements
        and their variation before making any performance or release-readiness claim.
        """)
        attachment.name = "Continuous-play-scenario-and-limitations"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
