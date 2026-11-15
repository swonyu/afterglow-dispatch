import Foundation
import XCTest
@testable import EchoCore

final class DeliverySaveTests: XCTestCase {
    func testValidEnvelopeRoundTripPreservesEngineAndCampaign() throws {
        let original = sampleSave()
        let restored = try JSONDecoder().decode(DeliverySave.self,
                                                from: JSONEncoder().encode(original))
        XCTAssertEqual(restored.version, 1)
        assertCampaign(restored, matches: original)
        let restoredEngine = try XCTUnwrap(restored.engine)
        let originalEngine = try XCTUnwrap(original.engine)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        XCTAssertEqual(try encoder.encode(restoredEngine), try encoder.encode(originalEngine))
    }

    func testLegacySettingsWithoutStepControlsPreserveCampaignAndPreferences() throws {
        let original = sampleSave()
        var payload = try object(for: original)
        var settings = try XCTUnwrap(payload["settings"] as? [String: Any])
        settings.removeValue(forKey: "stepControls")
        payload["settings"] = settings

        let restored = try decode(payload)
        XCTAssertNotNil(restored.engine)
        XCTAssertEqual(restored.completed, original.completed)
        XCTAssertEqual(restored.stamped, original.stamped)
        XCTAssertEqual(restored.onboarded, original.onboarded)
        XCTAssertFalse(restored.settings.sound)
        XCTAssertFalse(restored.settings.haptics)
        XCTAssertTrue(restored.settings.gentleSpeed)
        XCTAssertTrue(restored.settings.reducedMotion)
        XCTAssertFalse(restored.settings.stepControls, "The newly added preference defaults without losing the save")
    }

    func testDamagedEngineRetainsValidCampaignAndPreferences() throws {
        let original = sampleSave()
        let brokenSnapshots: [Any] = ["not a room snapshot", ["unexpected": 17], NSNull()]
        for snapshot in brokenSnapshots {
            var payload = try object(for: original)
            payload["engine"] = snapshot
            let restored = try decode(payload)
            XCTAssertNil(restored.engine)
            XCTAssertEqual(restored.version, 1)
            assertCampaign(restored, matches: original)
        }
    }

    func testMissingEngineRetainsValidCampaignAndPreferences() throws {
        let original = sampleSave()
        var payload = try object(for: original)
        payload.removeValue(forKey: "engine")
        let restored = try decode(payload)
        XCTAssertNil(restored.engine)
        assertCampaign(restored, matches: original)
    }

    func testUnknownEnvelopeVersionsAreRejected() throws {
        for version in [0, 2, -1] {
            var payload = try object(for: sampleSave())
            payload["version"] = version
            XCTAssertThrowsError(try decode(payload), "Unsupported version \(version) must not load as v1")
        }
    }

    func testMissingEnvelopeVersionIsRejected() throws {
        var payload = try object(for: sampleSave())
        payload.removeValue(forKey: "version")
        XCTAssertThrowsError(try decode(payload)) { error in
            guard case DecodingError.keyNotFound(let key, _) = error else {
                return XCTFail("Expected an explicit missing version error, got \(error)")
            }
            XCTAssertEqual(key.stringValue, "version")
        }
    }

    func testRecoveredCampaignCanRoundTripWithoutARoomSnapshot() throws {
        let original = DeliverySave(engine: nil, completed: [0, 1], stamped: [0],
                                    settings: CourierSettings(stepControls: true), onboarded: true)
        let restored = try JSONDecoder().decode(DeliverySave.self,
                                                from: JSONEncoder().encode(original))
        XCTAssertNil(restored.engine)
        assertCampaign(restored, matches: original)
    }

    private func sampleSave() -> DeliverySave {
        var engine = GameEngine(roomIndex: 2)
        for _ in 0..<17 { engine.step(move: 1, jump: false) }
        let settings = CourierSettings(sound: false, haptics: false, gentleSpeed: true,
                                       reducedMotion: true, stepControls: true)
        return DeliverySave(engine: engine, completed: [0, 1], stamped: [0],
                            settings: settings, onboarded: true)
    }

    private func object(for save: DeliverySave) throws -> [String: Any] {
        let data = try JSONEncoder().encode(save)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func decode(_ object: [String: Any]) throws -> DeliverySave {
        try JSONDecoder().decode(DeliverySave.self,
                                 from: JSONSerialization.data(withJSONObject: object))
    }

    private func assertCampaign(_ restored: DeliverySave, matches original: DeliverySave,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(restored.completed, original.completed, file: file, line: line)
        XCTAssertEqual(restored.stamped, original.stamped, file: file, line: line)
        XCTAssertEqual(restored.settings, original.settings, file: file, line: line)
        XCTAssertEqual(restored.onboarded, original.onboarded, file: file, line: line)
    }
}
