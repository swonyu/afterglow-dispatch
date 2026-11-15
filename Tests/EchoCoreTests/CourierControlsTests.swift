import Foundation
import XCTest
@testable import EchoCore

final class CourierControlsTests: XCTestCase {
    func testOpposingHoldsAreNeutralAndReleasingOneRestoresTheOther() {
        for first in [-1.0, 1.0] {
            var input = DirectionalInput()
            input.press(first)
            XCTAssertEqual(input.direction, first)
            input.press(-first)
            XCTAssertEqual(input.direction, 0)
            input.release(-first)
            XCTAssertEqual(input.direction, first)
            input.release(first)
            XCTAssertEqual(input.direction, 0)
        }
    }

    func testUnrelatedOrDuplicateReleaseCannotClearAnotherHold() {
        var input = DirectionalInput()
        input.press(1)
        input.release(-1)
        input.release(-1)
        XCTAssertEqual(input.direction, 1)
        input.release(1)
        input.release(1)
        XCTAssertEqual(input.direction, 0)
    }

    func testNudgeLastsExactlyFourteenSimulationTicks() {
        var input = DirectionalInput()
        input.nudge(-1)
        XCTAssertEqual(input.direction, -1)
        for _ in 0..<13 {
            input.tick()
            XCTAssertEqual(input.direction, -1)
        }
        input.tick()
        XCTAssertEqual(input.direction, 0)
        input.tick()
        XCTAssertEqual(input.direction, 0)
    }

    func testManualPressCancelsNudgeWithoutLaterClearingTheHold() {
        var input = DirectionalInput()
        input.nudge(1)
        input.tick()
        input.press(-1)
        for _ in 0..<20 { input.tick() }
        XCTAssertEqual(input.direction, -1)
        input.release(-1)
        XCTAssertEqual(input.direction, 0, "An interrupted nudge must not resume after release")
    }

    func testNudgeCannotOverrideHeldOrOpposingDirections() {
        var input = DirectionalInput()
        input.press(1)
        input.nudge(-1)
        XCTAssertEqual(input.direction, 1)
        input.press(-1)
        input.nudge(1)
        XCTAssertEqual(input.direction, 0)
        input.release(1)
        XCTAssertEqual(input.direction, -1)
        input.release(-1)
        XCTAssertEqual(input.direction, 0)
    }

    func testResetClearsHeldAndTransientInput() {
        var input = DirectionalInput()
        input.press(-1)
        input.press(1)
        input.reset()
        input.release(-1)
        XCTAssertEqual(input.direction, 0)
        input.nudge(1, ticks: 2)
        XCTAssertEqual(input.direction, 1)
        input.reset()
        input.tick()
        XCTAssertEqual(input.direction, 0)
    }

    func testInvalidDirectionsAndNonpositiveNudgesAreIgnored() {
        var input = DirectionalInput()
        for value in [0, 2, -2, Double.nan, Double.infinity] {
            input.press(value)
            input.nudge(value)
            XCTAssertEqual(input.direction, 0)
        }
        input.nudge(1, ticks: 0)
        input.nudge(-1, ticks: -1)
        XCTAssertEqual(input.direction, 0)
        input.press(1)
        input.release(.nan)
        XCTAssertEqual(input.direction, 1)
    }

    func testOlderSettingsPreserveValuesAndDefaultNewFields() throws {
        let old = Data(#"{"sound":false,"haptics":false,"gentleSpeed":true}"#.utf8)
        let settings = try JSONDecoder().decode(CourierSettings.self, from: old)
        XCTAssertFalse(settings.sound)
        XCTAssertFalse(settings.haptics)
        XCTAssertTrue(settings.gentleSpeed)
        XCTAssertFalse(settings.reducedMotion)
        XCTAssertFalse(settings.stepControls)
    }

    func testEmptySettingsObjectUsesDefaults() throws {
        let settings = try JSONDecoder().decode(CourierSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(settings, CourierSettings())
    }

    func testAllSettingsRoundTripWithoutLosingExplicitChoices() throws {
        let original = CourierSettings(sound: false, haptics: false, gentleSpeed: true,
                                       reducedMotion: true, stepControls: true)
        let restored = try JSONDecoder().decode(CourierSettings.self,
                                                from: JSONEncoder().encode(original))
        XCTAssertEqual(restored, original)
    }

    func testMistypedPreferenceIsNotSilentlyAccepted() {
        let invalid = Data(#"{"stepControls":"enabled"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(CourierSettings.self, from: invalid))
    }
}
