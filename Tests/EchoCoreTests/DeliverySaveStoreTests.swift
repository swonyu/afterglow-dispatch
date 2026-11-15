import Foundation
import XCTest
@testable import EchoCore

final class DeliverySaveStoreTests: XCTestCase {
    private let key = "afterglow.save.v1"
    private var backupKey: String { key + ".recovery-original" }
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suiteName = "Afterglow.SaveStoreTests." + UUID().uuidString
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDownWithError() throws {
        defaults?.removePersistentDomain(forName: suiteName)
        defaults = nil
    }

    func testFreshSaveReloadsThroughNewDefaultsInstance() throws {
        let store = DeliverySaveStore(defaults: defaults)
        XCTAssertEqual(store.status, .notLoaded)
        XCTAssertFalse(store.canSave)
        XCTAssertNil(store.load())
        XCTAssertEqual(store.status, .fresh)
        XCTAssertTrue(store.canSave)
        XCTAssertNil(store.notice)

        let original = sampleSave()
        XCTAssertTrue(store.save(original))
        let reopenedDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let reopened = DeliverySaveStore(defaults: reopenedDefaults)
        let restored = try XCTUnwrap(reopened.load())
        assertCampaign(restored, matches: original)
        XCTAssertEqual(restored.engine, original.engine)
        XCTAssertEqual(reopened.status, .restored)
        XCTAssertNil(reopened.notice)
        XCTAssertNil(defaults.object(forKey: backupKey))
    }

    func testSaveMustReadExistingDataBeforeWriting() throws {
        let original = try JSONEncoder().encode(sampleSave())
        defaults.set(original, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        XCTAssertFalse(store.save(sampleSave()))
        XCTAssertEqual(store.status, .notLoaded)
        XCTAssertEqual(defaults.data(forKey: key), original)
    }

    func testUnsupportedVersionsMissingVersionAndUnreadableBytesStayProtected() throws {
        var missingVersion = try object(for: sampleSave())
        missingVersion.removeValue(forKey: "version")
        let unreadable = [
            Data("{truncated".utf8),
            Data("[1,2,3]".utf8),
            try data(missingVersion)
        ]
        for bytes in unreadable { try assertProtected(bytes) }
        let versions: [Any] = [0, 2, -1, "1", true]
        for version in versions {
            var payload = try object(for: sampleSave())
            payload["version"] = version
            try assertProtected(data(payload))
        }
    }

    func testNonDataStoredValueIsProtectedInsteadOfTreatedAsFresh() {
        defaults.set("an existing value", forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        XCTAssertNil(store.load())
        XCTAssertEqual(store.status, .protected)
        XCTAssertFalse(store.save(sampleSave()))
        XCTAssertEqual(defaults.string(forKey: key), "an existing value")
        XCTAssertNil(defaults.object(forKey: backupKey))
    }

    func testProtectedSessionCannotBeRearmedByCallingLoadAgain() throws {
        var future = sampleSave()
        future.version = 2
        let futureBytes = try JSONEncoder().encode(future)
        defaults.set(futureBytes, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        XCTAssertNil(store.load())
        let replacement = try JSONEncoder().encode(sampleSave())
        defaults.set(replacement, forKey: key)
        XCTAssertNil(store.load())
        XCTAssertFalse(store.canSave)
        XCTAssertFalse(store.save(sampleSave()))
        XCTAssertEqual(defaults.data(forKey: key), replacement)
    }

    func testOldV1PreferencesAndAbsentOptionalFieldsRemainCompatible() throws {
        let original = sampleSave()
        var payload = try object(for: original)
        var settings = try XCTUnwrap(payload["settings"] as? [String: Any])
        settings.removeValue(forKey: "stepControls")
        payload["settings"] = settings
        let source = try data(payload)
        defaults.set(source, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        let restored = try XCTUnwrap(store.load())
        XCTAssertEqual(restored.completed, original.completed)
        XCTAssertEqual(restored.stamped, original.stamped)
        XCTAssertEqual(restored.engine, original.engine)
        XCTAssertFalse(restored.settings.sound)
        XCTAssertFalse(restored.settings.haptics)
        XCTAssertTrue(restored.settings.gentleSpeed)
        XCTAssertTrue(restored.settings.reducedMotion)
        XCTAssertFalse(restored.settings.stepControls)
        XCTAssertEqual(store.status, .restored)
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertNil(defaults.object(forKey: backupKey))

        defaults.set(try data(["version": 1]), forKey: key)
        let minimal = DeliverySaveStore(defaults: defaults)
        let empty = try XCTUnwrap(minimal.load())
        XCTAssertNil(empty.engine)
        XCTAssertTrue(empty.completed.isEmpty)
        XCTAssertTrue(empty.stamped.isEmpty)
        XCTAssertEqual(empty.settings, CourierSettings())
        XCTAssertFalse(empty.onboarded)
        XCTAssertEqual(minimal.status, .restored)
    }

    func testMalformedOptionalPreferenceRecoversSiblingsAndRetainsExactOriginal() throws {
        let original = sampleSave()
        let source = try damagedSettingsData()
        defaults.set(source, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        let restored = try XCTUnwrap(store.load())
        XCTAssertEqual(store.status, .recovered)
        XCTAssertTrue(store.canSave)
        XCTAssertTrue(store.notice?.contains("backup") == true)
        XCTAssertEqual(restored.completed, original.completed)
        XCTAssertEqual(restored.stamped, original.stamped)
        XCTAssertEqual(restored.onboarded, original.onboarded)
        XCTAssertEqual(restored.engine, original.engine)
        XCTAssertFalse(restored.settings.sound)
        XCTAssertFalse(restored.settings.haptics)
        XCTAssertTrue(restored.settings.gentleSpeed)
        XCTAssertTrue(restored.settings.reducedMotion)
        XCTAssertFalse(restored.settings.stepControls)
        XCTAssertEqual(defaults.data(forKey: key), source, "Loading never replaces the original")
        XCTAssertEqual(defaults.data(forKey: backupKey), source)

        XCTAssertTrue(store.save(restored))
        let reopened = DeliverySaveStore(defaults: defaults)
        let written = try XCTUnwrap(reopened.load())
        assertCampaign(written, matches: restored)
        XCTAssertEqual(reopened.status, .restored)
        XCTAssertEqual(defaults.data(forKey: backupKey), source)
    }

    func testMalformedSettingsContainerAndOnboardingDoNotEraseCampaign() throws {
        let original = sampleSave()
        var payload = try object(for: original)
        payload["settings"] = "not preferences"
        payload["onboarded"] = "yes"
        let source = try data(payload)
        defaults.set(source, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        let restored = try XCTUnwrap(store.load())
        XCTAssertEqual(restored.completed, original.completed)
        XCTAssertEqual(restored.stamped, original.stamped)
        XCTAssertEqual(restored.engine, original.engine)
        XCTAssertEqual(restored.settings, CourierSettings())
        XCTAssertFalse(restored.onboarded)
        XCTAssertEqual(store.status, .recovered)
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertEqual(defaults.data(forKey: backupKey), source)
    }

    func testDamagedSnapshotRecoversCampaignWithoutCreatingAnEngine() throws {
        let original = sampleSave()
        var payload = try object(for: original)
        payload["engine"] = ["unexpected": 17]
        let source = try data(payload)
        defaults.set(source, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        let restored = try XCTUnwrap(store.load())
        XCTAssertNil(restored.engine)
        assertCampaign(restored, matches: original)
        XCTAssertEqual(store.status, .recovered)
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertEqual(defaults.data(forKey: backupKey), source)
        XCTAssertTrue(store.save(restored))
        let reopened = DeliverySaveStore(defaults: defaults)
        let written = try XCTUnwrap(reopened.load())
        XCTAssertNil(written.engine)
        assertCampaign(written, matches: original)
        XCTAssertEqual(reopened.status, .restored)
    }

    func testInvalidOrLockedRoomSnapshotCannotAdvanceCampaign() throws {
        for roomIndex in [3, 999] {
            defaults.removeObject(forKey: backupKey)
            let original = sampleSave()
            var payload = try object(for: original)
            var engine = try XCTUnwrap(payload["engine"] as? [String: Any])
            engine["roomIndex"] = roomIndex
            payload["engine"] = engine
            let source = try data(payload)
            defaults.set(source, forKey: key)
            let store = DeliverySaveStore(defaults: defaults)
            let restored = try XCTUnwrap(store.load())
            XCTAssertNil(restored.engine)
            assertCampaign(restored, matches: original)
            XCTAssertEqual(store.status, .recovered)
            XCTAssertEqual(defaults.data(forKey: key), source)
            XCTAssertEqual(defaults.data(forKey: backupKey), source)
        }
    }

    func testMalformedOrNoncontiguousProgressCannotUnlockOrReplaceTheSave() throws {
        let invalidProgress: [(String, Any)] = [
            ("completed", "all"),
            ("completed", NSNull()),
            ("stamped", NSNull()),
            ("completed", [0, "1"] as [Any]),
            ("completed", [true]),
            ("completed", [-1]),
            ("completed", [11]),
            ("completed", [0, 2]),
            ("completed", [0, 1, 999]),
            ("stamped", [0, 2]),
            ("stamped", ["first"])
        ]
        for (field, value) in invalidProgress {
            var payload = try object(for: sampleSave())
            payload[field] = value
            try assertProtected(data(payload))
        }
    }

    func testDifferentExistingBackupIsNeverOverwritten() throws {
        let source = try damagedSettingsData()
        let olderBackup = Data("previous recovery bytes".utf8)
        defaults.set(source, forKey: key)
        defaults.set(olderBackup, forKey: backupKey)
        let store = DeliverySaveStore(defaults: defaults)
        let restored = try XCTUnwrap(store.load())
        XCTAssertEqual(restored.completed, sampleSave().completed)
        XCTAssertEqual(store.status, .protected)
        XCTAssertFalse(store.canSave)
        XCTAssertFalse(store.save(restored))
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertEqual(defaults.data(forKey: backupKey), olderBackup)
    }

    func testIdenticalBackupIsReusedAndSurvivesLaterHealthyWrites() throws {
        let source = try damagedSettingsData()
        defaults.set(source, forKey: key)
        defaults.set(source, forKey: backupKey)
        let store = DeliverySaveStore(defaults: defaults)
        var restored = try XCTUnwrap(store.load())
        XCTAssertEqual(store.status, .recovered)
        XCTAssertTrue(store.save(restored))
        restored.settings.stepControls = true
        XCTAssertTrue(store.save(restored))
        XCTAssertEqual(defaults.data(forKey: backupKey), source)
        let reopened = DeliverySaveStore(defaults: defaults)
        XCTAssertTrue(try XCTUnwrap(reopened.load()).settings.stepControls)
        XCTAssertEqual(reopened.status, .restored)
        XCTAssertEqual(defaults.data(forKey: backupKey), source)
    }

    func testRecoveryBackupHasABoundedSize() throws {
        var payload = try object(for: sampleSave())
        payload["settings"] = "damaged"
        payload["padding"] = String(repeating: "x", count: 4 * 1024 * 1024)
        let source = try data(payload)
        defaults.set(source, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        let restored = try XCTUnwrap(store.load())
        XCTAssertEqual(store.status, .protected)
        XCTAssertFalse(store.save(restored))
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertNil(defaults.object(forKey: backupKey))
    }

    func testChangedRemovedAndMistypedSourcesAreNotOverwritten() throws {
        let originalBytes = try JSONEncoder().encode(sampleSave())
        let externalData = Data("a different writer's data".utf8)
        let otherDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let replacements: [Any?] = [externalData, "different stored type", nil]
        for replacement in replacements {
            defaults.set(originalBytes, forKey: key)
            let store = DeliverySaveStore(defaults: defaults)
            XCTAssertNotNil(store.load())
            if let replacement { otherDefaults.set(replacement, forKey: key) }
            else { otherDefaults.removeObject(forKey: key) }
            XCTAssertFalse(store.save(sampleSave()))
            XCTAssertEqual(store.status, .protected)
            XCTAssertFalse(store.canSave)
            if let bytes = replacement as? Data { XCTAssertEqual(defaults.data(forKey: key), bytes) }
            else if let string = replacement as? String { XCTAssertEqual(defaults.string(forKey: key), string) }
            else { XCTAssertNil(defaults.object(forKey: key)) }
        }
    }

    func testFreshSessionDoesNotOverwriteDataAddedAfterLoad() {
        let store = DeliverySaveStore(defaults: defaults)
        XCTAssertNil(store.load())
        let added = Data("another session's save".utf8)
        defaults.set(added, forKey: key)
        XCTAssertFalse(store.save(sampleSave()))
        XCTAssertEqual(store.status, .protected)
        XCTAssertEqual(defaults.data(forKey: key), added)
    }

    func testMissingRecoveryBackupStopsReplacementOfOriginal() throws {
        let source = try damagedSettingsData()
        defaults.set(source, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        let restored = try XCTUnwrap(store.load())
        defaults.removeObject(forKey: backupKey)
        XCTAssertFalse(store.save(restored))
        XCTAssertEqual(store.status, .protected)
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertNil(defaults.object(forKey: backupKey))
    }

    func testInvalidOutgoingSaveDoesNotReplaceValidStoredProgress() throws {
        let original = sampleSave()
        let source = try JSONEncoder().encode(original)
        defaults.set(source, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        XCTAssertNotNil(store.load())
        var wrongVersion = original
        wrongVersion.version = 2
        XCTAssertFalse(store.save(wrongVersion))
        var wrongCampaign = original
        wrongCampaign.completed = [7]
        XCTAssertFalse(store.save(wrongCampaign))
        var lockedSnapshot = original
        lockedSnapshot.engine = GameEngine(roomIndex: 3)
        XCTAssertFalse(store.save(lockedSnapshot))
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertEqual(store.status, .restored)
        XCTAssertTrue(store.canSave, "Rejecting an invalid candidate does not damage a healthy session")
    }

    func testUnrestorableOutgoingSnapshotDoesNotReplaceValidSave() throws {
        let original = sampleSave()
        let source = try JSONEncoder().encode(original)
        defaults.set(source, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        XCTAssertNotNil(store.load())
        let payload = try object(for: original)
        let invalidFields: [(String, Any)] = [("tick", -1), ("recording", [Any]())]

        for (field, value) in invalidFields {
            var snapshot = try XCTUnwrap(payload["engine"] as? [String: Any])
            snapshot[field] = value
            var candidate = original
            candidate.engine = try JSONDecoder().decode(GameEngine.self, from: data(snapshot))
            XCTAssertFalse(store.save(candidate), "An unrestorable \(field) must not replace a good save")
            XCTAssertEqual(defaults.data(forKey: key), source)
            XCTAssertEqual(store.status, .restored)
            XCTAssertTrue(store.canSave)
            XCTAssertNil(defaults.object(forKey: backupKey))
        }

        var next = original
        next.settings.sound = true
        XCTAssertTrue(store.save(next), "A rejected candidate must not disable healthy later saves")
        let reopened = DeliverySaveStore(defaults: defaults)
        let restored = try XCTUnwrap(reopened.load())
        XCTAssertEqual(restored.engine, original.engine)
        assertCampaign(restored, matches: next)
        XCTAssertEqual(reopened.status, .restored)
        XCTAssertNil(defaults.object(forKey: backupKey))
    }

    func testRejectedBackupWriteProtectsOriginalUntilANewSessionCanRecover() throws {
        let source = try damagedSettingsData()
        defaults.set(source, forKey: key)
        let faulting = try XCTUnwrap(FaultingDefaults(suiteName: suiteName))
        faulting.rejectedKeys.insert(backupKey)
        let store = DeliverySaveStore(defaults: faulting)
        let recovered = try XCTUnwrap(store.load())
        XCTAssertEqual(store.status, .protected)
        XCTAssertFalse(store.canSave)
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertNil(defaults.object(forKey: backupKey))

        faulting.rejectedKeys.removeAll()
        XCTAssertNotNil(store.load())
        XCTAssertFalse(store.save(recovered), "Restored write access must not rearm a protected session")
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertNil(defaults.object(forKey: backupKey))

        let reopened = DeliverySaveStore(defaults: faulting)
        let retried = try XCTUnwrap(reopened.load())
        XCTAssertEqual(reopened.status, .recovered)
        assertCampaign(retried, matches: recovered)
        XCTAssertEqual(defaults.data(forKey: backupKey), source)
        XCTAssertTrue(reopened.save(retried))
        XCTAssertEqual(defaults.data(forKey: backupKey), source)
        let restored = DeliverySaveStore(defaults: defaults)
        assertCampaign(try XCTUnwrap(restored.load()), matches: recovered)
        XCTAssertEqual(restored.status, .restored)
    }

    func testAlteredBackupWriteDoesNotAuthorizeReplacingOriginal() throws {
        let source = try damagedSettingsData()
        let alteredBackup = Data("unexpected backup bytes".utf8)
        defaults.set(source, forKey: key)
        let faulting = try XCTUnwrap(FaultingDefaults(suiteName: suiteName))
        faulting.replacementWrites[backupKey] = alteredBackup
        let store = DeliverySaveStore(defaults: faulting)
        let recovered = try XCTUnwrap(store.load())
        XCTAssertEqual(store.status, .protected)
        XCTAssertFalse(store.canSave)
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertEqual(defaults.data(forKey: backupKey), alteredBackup)

        faulting.replacementWrites.removeAll()
        XCTAssertFalse(store.save(recovered))
        let reopened = DeliverySaveStore(defaults: faulting)
        XCTAssertNotNil(reopened.load())
        XCTAssertEqual(reopened.status, .protected)
        XCTAssertFalse(reopened.save(recovered))
        XCTAssertEqual(defaults.data(forKey: key), source)
        XCTAssertEqual(defaults.data(forKey: backupKey), alteredBackup)
    }

    func testRejectedOrAlteredPrimaryWriteRemainsProtectedAfterAccessReturns() throws {
        let original = sampleSave()
        let source = try JSONEncoder().encode(original)
        let alteredBytes = Data("unexpected primary bytes".utf8)
        let outcomes: [Data?] = [nil, alteredBytes]

        for altered in outcomes {
            defaults.set(source, forKey: key)
            let faulting = try XCTUnwrap(FaultingDefaults(suiteName: suiteName))
            let store = DeliverySaveStore(defaults: faulting)
            XCTAssertNotNil(store.load())
            if let altered { faulting.replacementWrites[key] = altered }
            else { faulting.rejectedKeys.insert(key) }
            var candidate = original
            candidate.settings.sound = true

            XCTAssertFalse(store.save(candidate))
            XCTAssertEqual(store.status, .protected)
            XCTAssertFalse(store.canSave)
            XCTAssertTrue(store.notice?.contains("could not be verified") == true)
            XCTAssertEqual(defaults.data(forKey: key), altered ?? source)
            XCTAssertNil(defaults.object(forKey: backupKey))

            faulting.rejectedKeys.removeAll()
            faulting.replacementWrites.removeAll()
            XCTAssertNotNil(store.load())
            XCTAssertFalse(store.save(candidate), "An unverified write must not be retried in this session")
            XCTAssertEqual(defaults.data(forKey: key), altered ?? source)
            XCTAssertEqual(store.status, .protected)
        }
    }

    /// These faults model observed write rejection/corruption, not disk-flush durability.
    /// Each instance is used synchronously by one test with its own defaults suite.
    private final class FaultingDefaults: UserDefaults, @unchecked Sendable {
        var rejectedKeys: Set<String> = []
        var replacementWrites: [String: Data] = [:]

        override func set(_ value: Any?, forKey defaultName: String) {
            if rejectedKeys.contains(defaultName) { return }
            if let replacement = replacementWrites[defaultName] {
                super.set(replacement, forKey: defaultName)
            } else {
                super.set(value, forKey: defaultName)
            }
        }
    }

    private func sampleSave() -> DeliverySave {
        let settings = CourierSettings(sound: false, haptics: false, gentleSpeed: true,
                                       reducedMotion: true, stepControls: true)
        return DeliverySave(engine: GameEngine(roomIndex: 2), completed: [0, 1], stamped: [0],
                            settings: settings, onboarded: true)
    }

    private func damagedSettingsData() throws -> Data {
        var payload = try object(for: sampleSave())
        var settings = try XCTUnwrap(payload["settings"] as? [String: Any])
        settings["stepControls"] = "enabled"
        payload["settings"] = settings
        return try data(payload)
    }

    private func object(for save: DeliverySave) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(save)) as? [String: Any])
    }

    private func data(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private func assertProtected(_ bytes: Data, file: StaticString = #filePath, line: UInt = #line) throws {
        defaults.set(bytes, forKey: key)
        let store = DeliverySaveStore(defaults: defaults)
        XCTAssertNil(store.load(), file: file, line: line)
        XCTAssertEqual(store.status, .protected, file: file, line: line)
        XCTAssertFalse(store.canSave, file: file, line: line)
        XCTAssertTrue(store.notice?.contains("unchanged") == true, file: file, line: line)
        XCTAssertFalse(store.save(sampleSave()), file: file, line: line)
        XCTAssertFalse(store.save(sampleSave()), file: file, line: line)
        XCTAssertNil(store.load(), file: file, line: line)
        XCTAssertEqual(defaults.data(forKey: key), bytes, file: file, line: line)
        XCTAssertNil(defaults.object(forKey: backupKey), file: file, line: line)
    }

    private func assertCampaign(_ restored: DeliverySave, matches original: DeliverySave,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(restored.completed, original.completed, file: file, line: line)
        XCTAssertEqual(restored.stamped, original.stamped, file: file, line: line)
        XCTAssertEqual(restored.settings, original.settings, file: file, line: line)
        XCTAssertEqual(restored.onboarded, original.onboarded, file: file, line: line)
    }
}
