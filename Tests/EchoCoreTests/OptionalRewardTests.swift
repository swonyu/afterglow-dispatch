import Foundation
import XCTest
@testable import EchoCore

final class OptionalRewardTests: XCTestCase {
    func testDefaultConfigurationCannotStartOrGrantAReward() {
        var controller = OptionalRewardController()
        XCTAssertEqual(controller.mode, .disabled)
        XCTAssertFalse(controller.canBegin)
        XCTAssertNil(controller.begin())
        XCTAssertEqual(controller.status, .unavailable)
        XCTAssertNil(controller.activePresentation)
        XCTAssertFalse(controller.complete(id: UUID()))
        XCTAssertEqual(controller.cosmetics, CourierCosmetics())
    }

    func testSuccessfulPreviewUnlocksOnceWithoutAutomaticallySelecting() throws {
        var controller = OptionalRewardController(mode: .mock)
        let id = try XCTUnwrap(controller.begin())

        XCTAssertTrue(controller.complete(id: id))
        XCTAssertEqual(controller.status, .earned)
        XCTAssertTrue(controller.cosmetics.amberUnlocked)
        XCTAssertEqual(controller.cosmetics.selected, .original)
        XCTAssertNil(controller.activePresentation)

        XCTAssertFalse(controller.complete(id: id), "Duplicate earned callbacks must be ignored")
        XCTAssertFalse(controller.cancel(id: id), "Dismissal after reward must not revoke it")
        XCTAssertTrue(controller.cosmetics.amberUnlocked)
        XCTAssertEqual(controller.status, .earned)
    }

    func testDoubleTapKeepsTheVisiblePresentationToken() throws {
        var controller = OptionalRewardController(mode: .mock)
        let first = try XCTUnwrap(controller.begin())

        XCTAssertNil(controller.begin())
        XCTAssertEqual(controller.activePresentation, first)
        XCTAssertEqual(controller.status, .presenting)
        XCTAssertFalse(controller.canBegin)
        XCTAssertTrue(controller.complete(id: first))
    }

    func testCancellationRejectsDelayedCompletionAndKeepsOriginalAvailable() throws {
        var controller = OptionalRewardController(mode: .mock)
        let id = try XCTUnwrap(controller.begin())

        XCTAssertTrue(controller.cancel(id: id))
        XCTAssertEqual(controller.status, .cancelled)
        XCTAssertFalse(controller.complete(id: id))
        XCTAssertFalse(controller.cosmetics.amberUnlocked)
        XCTAssertTrue(controller.select(.original))
        XCTAssertFalse(controller.select(.amber))
        XCTAssertTrue(controller.canBegin)
    }

    func testFailedPreviewCanRetryOnlyAsANewExplicitPresentation() throws {
        var controller = OptionalRewardController(mode: .mock)
        let failedID = try XCTUnwrap(controller.begin())
        XCTAssertTrue(controller.fail(id: failedID))
        XCTAssertEqual(controller.status, .failed)
        XCTAssertFalse(controller.cosmetics.amberUnlocked)

        let retryID = try XCTUnwrap(controller.begin())
        XCTAssertNotEqual(retryID, failedID)
        XCTAssertFalse(controller.complete(id: failedID))
        XCTAssertEqual(controller.activePresentation, retryID)
        XCTAssertEqual(controller.status, .presenting)
        XCTAssertTrue(controller.complete(id: retryID))
    }

    func testSceneInterruptionInvalidatesThePendingReward() throws {
        var controller = OptionalRewardController(mode: .mock)
        let id = try XCTUnwrap(controller.begin())

        XCTAssertTrue(controller.interrupt())
        XCTAssertEqual(controller.status, .interrupted)
        XCTAssertNil(controller.activePresentation)
        XCTAssertFalse(controller.complete(id: id))
        XCTAssertFalse(controller.cosmetics.amberUnlocked)
        XCTAssertFalse(controller.interrupt())
        XCTAssertEqual(controller.status, .interrupted)
    }

    func testStaleCancellationAndFailureCannotEndANewerPreview() throws {
        var controller = OptionalRewardController(mode: .mock)
        let oldID = try XCTUnwrap(controller.begin())
        XCTAssertTrue(controller.cancel(id: oldID))
        let newID = try XCTUnwrap(controller.begin())

        XCTAssertFalse(controller.cancel(id: oldID))
        XCTAssertFalse(controller.fail(id: oldID))
        XCTAssertFalse(controller.complete(id: oldID))
        XCTAssertEqual(controller.activePresentation, newID)
        XCTAssertEqual(controller.status, .presenting)
        XCTAssertTrue(controller.complete(id: newID))
    }

    func testUnavailableOfferDoesNotGrantAndCannotInterruptAnActivePreview() throws {
        var controller = OptionalRewardController(mode: .mock)
        XCTAssertTrue(controller.markUnavailable())
        XCTAssertEqual(controller.status, .unavailable)
        XCTAssertEqual(controller.cosmetics, CourierCosmetics())

        let id = try XCTUnwrap(controller.begin())
        XCTAssertFalse(controller.markUnavailable())
        XCTAssertEqual(controller.activePresentation, id)
        XCTAssertEqual(controller.status, .presenting)
        XCTAssertTrue(controller.cancel(id: id))
        XCTAssertFalse(controller.cosmetics.amberUnlocked)
    }

    func testAnEarnedPermanentCosmeticIsNotOfferedAgainOrRevokedByNoFill() {
        let earned = CourierCosmetics(amberUnlocked: true, selected: .amber)
        var controller = OptionalRewardController(mode: .mock, cosmetics: earned)

        XCTAssertFalse(controller.canBegin)
        XCTAssertNil(controller.begin())
        XCTAssertNil(controller.activePresentation)
        XCTAssertTrue(controller.markUnavailable())
        XCTAssertEqual(controller.cosmetics, earned)
        XCTAssertTrue(controller.select(.original))
        XCTAssertTrue(controller.select(.amber))
    }

    func testLockedAmberCannotBeSelectedEvenThroughInitialization() {
        var locked = CourierCosmetics(amberUnlocked: false, selected: .amber)
        XCTAssertEqual(locked.selected, .original)
        XCTAssertFalse(locked.select(.amber))
        XCTAssertEqual(locked.selected, .original)
        XCTAssertTrue(locked.select(.original))
    }

    func testEarnedCosmeticAndSelectionRoundTripSeparatelyFromPresentation() throws {
        var controller = OptionalRewardController(mode: .mock)
        let id = try XCTUnwrap(controller.begin())
        XCTAssertTrue(controller.complete(id: id))
        XCTAssertTrue(controller.select(.amber))

        let bytes = try JSONEncoder().encode(controller.cosmetics)
        let loaded = try JSONDecoder().decode(CourierCosmetics.self, from: bytes)
        let relaunched = OptionalRewardController(mode: .mock, cosmetics: loaded)

        XCTAssertEqual(loaded, controller.cosmetics)
        XCTAssertEqual(loaded.selected, .amber)
        XCTAssertTrue(loaded.amberUnlocked)
        XCTAssertNil(relaunched.activePresentation)
        XCTAssertEqual(relaunched.status, .idle)
        XCTAssertFalse(relaunched.canBegin)
    }

    func testPendingPreviewCannotBecomeAnUnlockOnRelaunch() throws {
        var controller = OptionalRewardController(mode: .mock)
        let pendingID = try XCTUnwrap(controller.begin())
        let bytes = try JSONEncoder().encode(controller.cosmetics)
        let loaded = try JSONDecoder().decode(CourierCosmetics.self, from: bytes)
        var relaunched = OptionalRewardController(mode: .mock, cosmetics: loaded)

        XCTAssertFalse(relaunched.cosmetics.amberUnlocked)
        XCTAssertEqual(relaunched.cosmetics.selected, .original)
        XCTAssertNil(relaunched.activePresentation)
        XCTAssertFalse(relaunched.complete(id: pendingID))
        XCTAssertTrue(relaunched.canBegin)
    }

    func testMissingOrMalformedCosmeticFieldsCannotInventAnUnlock() throws {
        let payloads = [
            #"{}"#,
            #"{"selected":"amber"}"#,
            #"{"amberUnlocked":false,"selected":"amber"}"#,
            #"{"amberUnlocked":"true","selected":"amber"}"#,
            #"{"amberUnlocked":1,"selected":"amber"}"#,
            #"{"amberUnlocked":null,"selected":"amber"}"#
        ]
        for payload in payloads {
            let cosmetics = try JSONDecoder().decode(CourierCosmetics.self, from: Data(payload.utf8))
            XCTAssertEqual(cosmetics, CourierCosmetics(), payload)
        }
    }

    func testUnknownSelectionFallsBackWithoutDroppingAValidEarnedUnlock() throws {
        let payload = #"{"amberUnlocked":true,"selected":"future-style"}"#
        var cosmetics = try JSONDecoder().decode(CourierCosmetics.self, from: Data(payload.utf8))
        XCTAssertTrue(cosmetics.amberUnlocked)
        XCTAssertEqual(cosmetics.selected, .original)
        XCTAssertTrue(cosmetics.select(.amber))
    }
}
