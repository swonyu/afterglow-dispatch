import XCTest

/// Black-box user flows. Run the same suite on a small and a large iPhone.
/// No test bypasses a puzzle or marks a delivery complete through launch arguments.
@MainActor
final class FlowTests: XCTestCase {
    private var app: XCUIApplication!

    @MainActor
    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    @MainActor
    override func tearDown() async throws {
        if let app, app.state == .runningForeground { capture("End-of-flow") }
        app = nil
    }

    func testFreshOnboardingThenFirstDelivery() throws {
        launch(fresh: true, skipOnboarding: false)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 8))
        capture("First-launch-depot")
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        XCTAssertTrue(app.buttons["Onboarding next"].waitForExistence(timeout: 5)
            || app.buttons["Onboarding finish"].exists, "The first delivery must teach the controls")
        capture("First-delivery-onboarding")
        for _ in 0..<5 {
            if app.buttons["Onboarding finish"].exists {
                makeHittable(app.buttons["Onboarding finish"])
                app.buttons["Onboarding finish"].tap()
                break
            }
            let next = app.buttons["Onboarding next"]
            XCTAssertTrue(next.exists, "Onboarding must provide a way to continue")
            makeHittable(next)
            next.tap()
        }
        XCTAssertTrue(roomElement.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Move right"].isHittable)
        XCTAssertTrue(app.buttons["Hop"].isHittable)
        capture("First-delivery-ready")

        app.buttons["Pause"].tap()
        app.buttons["Back to depot"].tap()
        app.buttons["Play"].tap()
        XCTAssertFalse(app.buttons["Onboarding finish"].exists, "Onboarding should not repeat after completion")
        XCTAssertTrue(roomElement.exists)
    }

    func testAccessibilityAuditOfDepotAndHandbook() throws {
        launch(fresh: true, skipOnboarding: false)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 8))
        try auditCurrentScreen("Audit-depot-top")
        makeHittable(app.buttons["Play"])
        try auditCurrentScreen("Audit-depot-play")
        app.buttons["Play"].tap()
        let next = app.buttons["Onboarding next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        makeHittable(next)
        next.tap()
        let back = app.buttons["Back"]
        makeHittable(back)
        try auditCurrentScreen("Audit-handbook-back")
        back.tap()
        XCTAssertTrue(app.staticTexts["Hello, night courier."].waitForExistence(timeout: 3))
    }

    func testAccessibilityAuditOfPausedDeliveryAndSettings() throws {
        launchDelivery()
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 3))
        makeHittable(app.buttons["Settings"])
        try auditCurrentScreen("Audit-pause-actions")
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.switches["Sound"].waitForExistence(timeout: 3))
        try auditCurrentScreen("Audit-settings-top")
        makeHittable(app.buttons["Privacy"])
        try auditCurrentScreen("Audit-settings-bottom")
        closeSheet()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 3))
        assertPauseShieldsGameplay()
    }

    func testHoldHopBankRetryAndClearEcho() throws {
        launchDelivery()
        let room = roomElement
        let startX = try courierPosition(room).x
        app.buttons["Move right"].press(forDuration: 0.45)
        XCTAssertGreaterThan(try courierPosition(room).x, startX + 8, "Holding right must move the courier")

        app.buttons["Hop"].tap()
        waitForValue(room, containing: "In the air.")
        capture("Courier-hop")
        waitForValue(room, containing: "On a platform.")

        let bank = app.buttons["Bank echo"]
        XCTAssertTrue(bank.isEnabled)
        bank.tap()
        waitForValue(room, containing: "Echo active.")
        XCTAssertTrue(app.buttons["Clear echo"].isEnabled)
        capture("Friendly-echo-recorded")

        app.buttons["Move right"].press(forDuration: 0.3)
        app.buttons["Retry"].tap()
        waitForValue(room, containing: "Echo active.")
        XCTAssertLessThan(try courierPosition(room).x, 35, "Retry returns the courier to the room start")

        app.buttons["Clear echo"].tap()
        waitForValue(room, containing: "No echo recorded.")
        XCTAssertFalse(app.buttons["Clear echo"].isEnabled)
        XCTAssertLessThan(try courierPosition(room).x, 35)
    }

    func testPauseResumeAndBackgroundInterruption() throws {
        launchDelivery()
        let room = roomElement
        app.buttons["Move right"].press(forDuration: 0.3)
        let pausedPosition = try courierPosition(room)
        app.buttons["Pause"].tap()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 3))
        assertPauseShieldsGameplay()
        capture("Paused-delivery")
        resume.tap()
        XCTAssertFalse(resume.exists)
        XCTAssertEqual(try courierPosition(room).x, pausedPosition.x, accuracy: 3)

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(resume.waitForExistence(timeout: 8), "Returning from background must leave the route paused")
        assertPauseShieldsGameplay()
        resume.tap()
        XCTAssertEqual(try courierPosition(room).x, pausedPosition.x, accuracy: 3,
                       "A background interruption must not leave movement held")
        XCTAssertTrue(app.buttons["Move right"].isEnabled)
    }

    func testSettingsSurviveTermination() throws {
        launch(fresh: true)
        makeHittable(app.buttons["Settings"])
        app.buttons["Settings"].tap()
        let ids = ["Sound", "Haptics", "Gentle pace", "Reduce motion", "Step controls"]
        var savedValues: [String: String] = [:]
        for id in ids {
            let control = app.switches[id]
            XCTAssertTrue(control.waitForExistence(timeout: 3), "Missing setting: \(id)")
            makeHittable(control)
            let oldValue = try XCTUnwrap(control.value as? String)
            control.tap()
            let newValue = try XCTUnwrap(control.value as? String)
            XCTAssertNotEqual(oldValue, newValue, "Setting should change: \(id)")
            savedValues[id] = newValue
        }
        capture("Settings-customized")
        closeSheet()
        app.terminate()
        launch(fresh: false)
        makeHittable(app.buttons["Settings"])
        app.buttons["Settings"].tap()
        for id in ids {
            let control = app.switches[id]
            XCTAssertTrue(control.waitForExistence(timeout: 3))
            makeHittable(control)
            XCTAssertEqual(control.value as? String, savedValues[id], "Setting did not survive relaunch: \(id)")
        }
    }

    func testSavedCourierAndEchoResumeAfterRelaunch() throws {
        launchDelivery()
        let room = roomElement
        app.buttons["Move right"].press(forDuration: 0.4)
        app.buttons["Bank echo"].tap()
        waitForValue(room, containing: "Echo active.")
        app.buttons["Move right"].press(forDuration: 0.25)
        let saved = try courierPosition(room)
        app.buttons["Pause"].tap() // Saves an exact, stationary snapshot.
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 3))
        assertPauseShieldsGameplay()
        app.terminate()

        launch(fresh: false)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        XCTAssertTrue(room.waitForExistence(timeout: 5))
        waitForValue(room, containing: "Echo active.")
        XCTAssertEqual(try courierPosition(room).x, saved.x, accuracy: 3)
        XCTAssertEqual(try courierPosition(room).y, saved.y, accuracy: 3)
        capture("Saved-delivery-restored")
    }

    func testFreshRouteMapLocksLaterRooms() throws {
        launch(fresh: true)
        makeHittable(app.buttons["Routes"])
        app.buttons["Routes"].tap()
        let first = app.buttons["Route 1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.isEnabled)
        XCTAssertEqual(first.value as? String, "Ready to deliver")
        let second = app.buttons["Route 2"]
        XCTAssertTrue(second.exists)
        XCTAssertFalse(second.isEnabled, "The second room should require the first delivery")
        XCTAssertEqual(second.value as? String, "Locked. Finish earlier deliveries.")
        // Verify actual initial progress before scrolling through the complete route.
        XCTAssertTrue(app.staticTexts["0 of 12 delivered"].exists)
        let last = app.buttons["Route 12"]
        makeHittable(last)
        XCTAssertTrue(last.exists)
        XCTAssertFalse(last.isEnabled)
        capture("Delivery-route-locked")
        closeSheet()
        XCTAssertTrue(app.buttons["Play"].exists)
    }

    func testRealFirstDeliveryUnlocksNextRouteAndPersists() throws {
        launch(fresh: true)
        app.buttons["Settings"].tap()
        let steps = app.switches["Step controls"]
        makeHittable(steps)
        if (steps.value as? String) == "0" { steps.tap() }
        closeSheet()
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        XCTAssertTrue(roomElement.waitForExistence(timeout: 5))

        // This exact 12-frame action sequence is also checked by EchoCoreTests.
        // It traverses the first room through the same buttons a person uses.
        let right = "Move right"
        let hop = "Hop"
        let actions = [right, right, right, hop, right, right, hop,
                       right, right, right, hop, right, right, right, right]
        for action in actions {
            if app.buttons["Next delivery"].exists { break }
            app.buttons[action].tap()
        }
        XCTAssertTrue(app.buttons["Next delivery"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Special delivery!"].exists)
        capture("First-delivery-completed-by-play")
        try auditCurrentScreen("Audit-completed-delivery")
        app.buttons["Next delivery"].tap()
        XCTAssertTrue(app.staticTexts["Mind the gap"].waitForExistence(timeout: 4))
        app.buttons["Pause"].tap()
        app.buttons["Back to depot"].tap()
        makeHittable(app.buttons["Routes"])
        app.buttons["Routes"].tap()
        XCTAssertTrue(app.staticTexts["1 of 12 delivered"].waitForExistence(timeout: 4))
        XCTAssertTrue((app.buttons["Route 1"].value as? String)?.hasPrefix("Delivered") == true)
        XCTAssertTrue(app.buttons["Route 2"].isEnabled)
        XCTAssertEqual(app.buttons["Route 2"].value as? String, "Ready to deliver")
        XCTAssertFalse(app.buttons["Route 3"].isEnabled)
        capture("Completed-route-and-next-unlocked")
        closeSheet()
        app.terminate()

        launch(fresh: false)
        makeHittable(app.buttons["Routes"])
        app.buttons["Routes"].tap()
        XCTAssertTrue(app.staticTexts["1 of 12 delivered"].waitForExistence(timeout: 4))
        XCTAssertTrue((app.buttons["Route 1"].value as? String)?.hasPrefix("Delivered") == true)
        XCTAssertTrue(app.buttons["Route 2"].isEnabled)
        XCTAssertFalse(app.buttons["Route 3"].isEnabled)
    }

    func testLargeAccessibilityTextAndStepControls() throws {
        launch(fresh: true, skipOnboarding: false,
               extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
        makeHittable(app.buttons["Play"])
        capture("Accessibility-XXXL-depot")
        makeHittable(app.buttons["Settings"])
        app.buttons["Settings"].tap()
        let steps = app.switches["Step controls"]
        makeHittable(steps)
        if (steps.value as? String) == "0" { steps.tap() }
        XCTAssertEqual(steps.value as? String, "1", "Step controls must be enabled")
        let reduceMotion = app.switches["Reduce motion"]
        makeHittable(reduceMotion)
        if (reduceMotion.value as? String) == "0" { reduceMotion.tap() }
        XCTAssertEqual(reduceMotion.value as? String, "1", "Reduced motion must be enabled")
        capture("Accessibility-XXXL-settings")
        closeSheet()
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        let handbookTitles = ["Hello, night courier.", "Meet your echo.", "A brighter way through."]
        for (index, title) in handbookTitles.enumerated() {
            let heading = app.staticTexts[title]
            XCTAssertTrue(heading.waitForExistence(timeout: 5))
            if index == 0 { makeHittable(heading) }
            XCTAssertTrue(heading.isHittable, "A new handbook page must reveal its heading at XXXL")
            capture("Accessibility-XXXL-handbook-page-\(index + 1)")
            let button = app.buttons[index < 2 ? "Onboarding next" : "Onboarding finish"]
            makeHittable(button)
            button.tap()
        }
        let room = roomElement
        XCTAssertTrue(room.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Wait one step"].isHittable, "XXXL must reach actual Step mode")
        XCTAssertTrue(app.buttons["Move left"].isHittable)
        XCTAssertTrue(app.buttons["Hop"].isHittable)
        XCTAssertTrue(app.buttons["Move right"].isHittable)
        let first = try courierPosition(room)
        app.buttons["Move right"].tap()
        XCTAssertGreaterThan(try courierPosition(room).x, first.x)
        app.buttons["Hop"].tap()
        XCTAssertGreaterThan(try courierPosition(room).y, first.y)
        capture("Accessibility-XXXL-step-play")
        try auditCurrentScreen("Audit-AX5-step-play")
        app.buttons["Room hint"].tap()
        XCTAssertTrue(app.staticTexts["A little guidance"].waitForExistence(timeout: 3))
        capture("Accessibility-XXXL-room-help")
        closeSheet()
        app.buttons["Pause"].tap()
        makeHittable(app.buttons["Resume"])
        assertPauseShieldsGameplay()
        capture("Accessibility-XXXL-pause")
        app.buttons["Resume"].tap()
        XCTAssertTrue(room.waitForExistence(timeout: 3))
    }

    func testPortraitLayoutKeepsControlsInsideWindowDuringRotation() throws {
        let device = XCUIDevice.shared
        device.orientation = .portrait
        defer { device.orientation = .portrait }
        launch(fresh: true)
        enableStepControls()
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        XCTAssertTrue(roomElement.waitForExistence(timeout: 5))
        app.buttons["Move right"].tap() // Make Bank echo available without completing a room.
        assertPortraitControlGeometry(captureName: "Portrait-control-geometry")

        device.orientation = .landscapeLeft
        assertPortraitControlGeometry(captureName: "Portrait-after-landscape-left")
        device.orientation = .landscapeRight
        assertPortraitControlGeometry(captureName: "Portrait-after-landscape-right")
    }

    func testOptionalRewardDemoPreservesNormalPlayAndCampaignProgress() throws {
        launch(fresh: true)
        enableStepControls()
        openRewardDemo()
        let status = app.staticTexts["Reward demo status"]
        let selected = app.descendants(matching: .any)
            .matching(identifier: "Selected cosmetic").firstMatch
        let amber = app.buttons["Use amber satchel"]
        XCTAssertEqual(status.label, "Amber satchel locked")
        XCTAssertEqual(selected.value as? String, "Original satchel")
        XCTAssertTrue(amber.exists)
        XCTAssertFalse(amber.isEnabled)

        makeHittable(app.buttons["Begin reward demo"])
        app.buttons["Begin reward demo"].tap()
        makeHittable(app.buttons["Cancel reward demo"])
        app.buttons["Cancel reward demo"].tap()
        XCTAssertEqual(status.label, "Amber satchel locked",
                       "Declining the optional demo must not award a cosmetic")
        XCTAssertEqual(selected.value as? String, "Original satchel")
        XCTAssertFalse(amber.isEnabled)
        XCTAssertTrue(app.buttons["Begin reward demo"].exists)
        capture("Reward-demo-declined")
        closeSheet() // Reward demo returns to Settings.
        closeSheet() // Settings returns to the depot.

        // A decline must leave ordinary play immediately available.
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        XCTAssertTrue(roomElement.waitForExistence(timeout: 5))
        let beforeDeclineMove = try courierPosition(roomElement)
        app.buttons["Move right"].tap()
        XCTAssertGreaterThan(try courierPosition(roomElement).x, beforeDeclineMove.x)
        let savedRoom = try XCTUnwrap(roomElement.value as? String)
        app.buttons["Pause"].tap()
        makeHittable(app.buttons["Back to depot"])
        app.buttons["Back to depot"].tap()

        openRewardDemo()
        makeHittable(app.buttons["Begin reward demo"])
        app.buttons["Begin reward demo"].tap()
        makeHittable(app.buttons["Complete reward demo"])
        app.buttons["Complete reward demo"].tap()
        XCTAssertEqual(status.label, "Amber satchel unlocked")
        XCTAssertEqual(selected.value as? String, "Original satchel",
                       "Earning a cosmetic must not change the player's chosen appearance")
        XCTAssertTrue(amber.isEnabled)
        makeHittable(amber)
        amber.tap()
        XCTAssertEqual(selected.value as? String, "Amber satchel")
        capture("Reward-demo-earned-and-selected")
        closeSheet()
        closeSheet()
        app.terminate()

        launch(fresh: false)
        openRewardDemo()
        XCTAssertEqual(status.label, "Amber satchel unlocked")
        XCTAssertEqual(selected.value as? String, "Amber satchel",
                       "The optional selected cosmetic must survive relaunch")
        capture("Reward-cosmetic-restored")
        closeSheet()
        closeSheet()
        makeHittable(app.buttons["Routes"])
        app.buttons["Routes"].tap()
        XCTAssertTrue(app.staticTexts["0 of 12 delivered"].waitForExistence(timeout: 3),
                      "Reward actions must not complete deliveries")
        XCTAssertEqual(app.buttons["Route 1"].value as? String, "Ready to deliver")
        XCTAssertFalse(app.buttons["Route 2"].isEnabled,
                       "A cosmetic reward must not unlock the next room")
        capture("Reward-keeps-campaign-progress")
        closeSheet()

        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        XCTAssertTrue(roomElement.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Wait one step"].isHittable)
        XCTAssertEqual(roomElement.value as? String, savedRoom,
                       "Reward actions must preserve the saved delivery state")
        let beforeRewardMove = try courierPosition(roomElement)
        app.buttons["Move right"].tap()
        XCTAssertGreaterThan(try courierPosition(roomElement).x, beforeRewardMove.x)
        capture("Reward-cosmetic-normal-play")
    }

    func testSettingsHandbookAndPrivacyReturnWithoutStartingDelivery() throws {
        launch(fresh: true, skipOnboarding: false)
        makeHittable(app.buttons["Settings"])
        app.buttons["Settings"].tap()
        let handbook = app.buttons["Courier handbook"]
        makeHittable(handbook); handbook.tap()
        XCTAssertTrue(app.staticTexts["Hello, night courier."].waitForExistence(timeout: 4))
        let close = app.buttons["Close handbook"]
        makeHittable(close); close.tap()
        XCTAssertTrue(app.switches["Sound"].waitForExistence(timeout: 4),
                      "Reading the handbook from Settings must have a direct return")
        let privacy = app.buttons["Privacy"]
        makeHittable(privacy); privacy.tap()
        let back = app.buttons["Privacy back to Settings"]
        makeHittable(back); back.tap()
        XCTAssertTrue(app.switches["Sound"].waitForExistence(timeout: 4))
        closeSheet()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 4))
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        XCTAssertTrue(app.buttons["Onboarding next"].waitForExistence(timeout: 4),
                      "Closing the handbook before completion must not mark onboarding complete")
    }

    func testPrivacyIsAvailableWithoutAnAccount() throws {
        launch(fresh: true)
        makeHittable(app.buttons["Settings"])
        app.buttons["Settings"].tap()
        let privacy = app.buttons["Privacy"]
        makeHittable(privacy)
        privacy.tap()
        XCTAssertTrue(app.staticTexts["Your night shift stays private."].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["No accounts or tracking"].exists)
        capture("In-app-privacy")
        closeSheet()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
    }

    func testStepSwipeHopMovesOnceAndReleases() throws {
        launch(fresh: true)
        enableStepControls()
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        let room = roomElement
        XCTAssertTrue(room.waitForExistence(timeout: 5))
        app.buttons["Wait one step"].tap() // Settle onto the starting platform.
        let before = try courierPosition(room)
        let right = app.buttons["Move right"]
        let start = right.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let end = start.withOffset(CGVector(dx: 0, dy: -42))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        let after = try courierPosition(room)
        XCTAssertGreaterThan(after.x, before.x + 10)
        XCTAssertLessThan(after.x, before.x + 28, "Releasing a swipe-hop must not add a second step")
        XCTAssertGreaterThan(after.y, before.y + 20, "The arrow swipe must combine movement with a hop")
        app.buttons["Wait one step"].tap()
        let settledInput = try courierPosition(room)
        XCTAssertLessThan(settledInput.x, after.x + 7, "The released arrow must not keep steering")
        capture("Directional-step-hop")
    }

    func testEchoWaitStatusAndPausedActionsStayLocked() throws {
        launch(fresh: true)
        enableStepControls()
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        XCTAssertTrue(roomElement.waitForExistence(timeout: 5))
        app.buttons["Move right"].tap()
        app.buttons["Move right"].tap()
        app.buttons["Bank echo"].tap()
        XCTAssertTrue(app.staticTexts["Echo status"].label.contains("replaying"))
        for _ in 0..<3 { app.buttons["Wait one step"].tap() }
        XCTAssertTrue(app.staticTexts["Echo status"].label.contains("waiting"))
        app.buttons["Wait one step"].tap()
        XCTAssertTrue(app.staticTexts["Echo status"].label.contains("waiting"), "A finished echo must not loop")
        capture("Echo-waits-at-end")

        let snapshot = roomElement.value as? String
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 3))
        assertPauseShieldsGameplay()
        capture("Paused-echo-actions-locked")
        app.buttons["Resume"].tap()
        XCTAssertEqual(roomElement.value as? String, snapshot)
        XCTAssertTrue(app.buttons["Clear echo"].isEnabled)
        XCTAssertTrue(app.buttons["Move right"].isHittable)
    }

    func testFullCampaignThroughStepControlsAndPersistence() throws {
        // Use the isolated test store, then complete onboarding through the UI.
        // --fresh resets test data; no progress/room/solution bypass is supplied.
        launch(fresh: true, skipOnboarding: false)
        enableStepControls()
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        for page in 1...2 {
            let next = app.buttons["Onboarding next"]
            XCTAssertTrue(next.waitForExistence(timeout: 5), "Missing handbook page \(page)")
            makeHittable(next)
            next.tap()
        }
        let finish = app.buttons["Onboarding finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        makeHittable(finish)
        finish.tap()

        // Copied mechanically from the independently replayed real-core proof.
        // No sequence loads a room directly; Next delivery advances the campaign.
        // BEGIN VERIFIED CAMPAIGN INPUTS
        let deliveries: [(title: String, inputs: String)] = [
            ("First light", "R R > R . > R R R > R R"),
            ("Mind the gap", "R R R R > R R R > R R"),
            ("A friendly shadow", "R R R . E . . . . R R R > R R > R R R R"),
            ("Two addresses", "R R . E . . . R R R > R R R R R R R"),
            ("A little lift", "R R R R E . . . . R R > H R . > R . > R R R H R R"),
            ("Rooftop relay", "R R > R . E . . . . . R R > R . > R R R < H H . > R R R"),
            ("Island post", "R R R > R R E . . . . . . R R R > R R > H H . R R R R"),
            ("Return to sender", "R R R R R R R R R H H . < L L L R E . . . . . . . . . . . . . . . . . R R R R R R R R R H H . < L L L R < L L L R R > R R R R R R R R"),
            ("Crossed signals", "R R E . . R R R R R > R . > R R R"),
            ("Express elevator", "R R R R E . . . . R R . H R R . > R . > R R R R R"),
            ("Night connection", "R R > R . E . . . . . R R > R . > R R R < H H . > R R R"),
            ("The last warm light", "R . > R R > R . E . . . . . . . . R . > R R > R . > R R > R R"),
        ]
        // END VERIFIED CAMPAIGN INPUTS
        for (index, delivery) in deliveries.enumerated() {
            let number = index + 1
            let prefix = String(format: "Campaign-%02d", number)
            XCTContext.runActivity(named: "Delivery \(number): \(delivery.title)") { _ in
                XCTAssertTrue(app.staticTexts[delivery.title].waitForExistence(timeout: 5),
                              "Expected actual campaign room \(number): \(delivery.title)")
                XCTAssertTrue(roomElement.exists, "Delivery \(number) must expose the room")
                let inputs = delivery.inputs.split(separator: " ").map(String.init)
                let heading = number == deliveries.count ? "Night shift complete" : "Special delivery!"
                var capturedGameplay = false
                var bankedEcho = false
                var capturedWaitingEcho = false
                var waitsAfterBank = 0
                var restoredMovingEcho = false
                for (actionIndex, input) in inputs.enumerated() {
                    // The engine stops at delivery. Stop public input at the same
                    // observed boundary; completed controls are correctly disabled.
                    if app.staticTexts[heading].exists { break }
                    let context = "Delivery \(number) (\(delivery.title)), action \(actionIndex + 1)/\(inputs.count): \(input)"
                    performCampaignInput(input, context: context)
                    if input == "E" {
                        bankedEcho = true
                        waitForValue(roomElement, containing: "Echo active.")
                    } else if bankedEcho && input == "." {
                        waitsAfterBank += 1
                    }
                    // Room 6 records a jumping route to an elevated relay. At
                    // its third post-bank Wait the echo is still mid-replay.
                    // Interrupt and restore through the real lifecycle, then
                    // continue the exact remaining independently proved inputs.
                    if number == 6 && waitsAfterBank == 3 && !restoredMovingEcho {
                        assertMovingEchoRestoresAfterInterruption(
                            title: delivery.title, capturePrefix: prefix)
                        restoredMovingEcho = true
                    }
                    if !capturedGameplay && ["H", ">", "<"].contains(input) {
                        capture("\(prefix)-Gameplay")
                        capturedGameplay = true
                    }
                    if bankedEcho && !capturedWaitingEcho
                        && app.staticTexts["Echo status"].label.contains("waiting") {
                        capture("\(prefix)-Echo-waiting")
                        capturedWaitingEcho = true
                    }
                }
                XCTAssertTrue(capturedGameplay, "Delivery \(number) needs an actual gameplay capture")
                if number == 6 {
                    XCTAssertTrue(restoredMovingEcho, "The campaign must restore the complex echo mid-replay")
                }
                if number >= 3 {
                    XCTAssertTrue(bankedEcho && capturedWaitingEcho,
                                  "Delivery \(number) must visibly finish its echo replay and wait")
                }
                XCTAssertTrue(app.staticTexts[heading].waitForExistence(timeout: 5),
                              "Delivery \(number) did not complete through its real touch controls")
                XCTAssertTrue(app.staticTexts["NIGHT STAMP COLLECTED"].exists, "The actual room must award its optional stamp")
                capture("\(prefix)-Completed")
                if number < deliveries.count {
                    let next = app.buttons["Next delivery"]
                    XCTAssertTrue(next.exists && next.isHittable,
                                  "Delivery \(number) must unlock the next actual room")
                    next.tap()
                }
            }
        }
        let depot = app.buttons["Back to the depot"]
        XCTAssertTrue(depot.waitForExistence(timeout: 5), "The final delivery must return to the depot")
        depot.tap()
        assertCampaignRouteMap(capturePrefix: "Campaign-all-delivered")
        app.terminate()
        launch(fresh: false, skipOnboarding: false)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
        assertCampaignRouteMap(capturePrefix: "Campaign-restored-after-relaunch")

        // Actually replay a delivered room after relaunch; an enabled route
        // button alone does not prove replay leaves the completed campaign intact.
        makeHittable(app.buttons["Routes"])
        app.buttons["Routes"].tap()
        let replay = app.buttons["Route 1"]
        makeHittable(replay)
        XCTAssertTrue(replay.isEnabled)
        replay.tap()
        XCTAssertTrue(app.staticTexts[deliveries[0].title].waitForExistence(timeout: 5))
        for input in deliveries[0].inputs.split(separator: " ").map(String.init) {
            if app.buttons["Next delivery"].exists { break }
            performCampaignInput(input, context: "Completed-campaign replay, room 1")
        }
        XCTAssertTrue(app.buttons["Next delivery"].waitForExistence(timeout: 5),
                      "A previously delivered room must still be completable")
        XCTAssertTrue(app.staticTexts["NIGHT STAMP COLLECTED"].exists)
        capture("Campaign-completed-room-replayed")
        app.buttons["Replay this room"].tap()
        XCTAssertTrue(roomElement.waitForExistence(timeout: 5))
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Back to depot"].waitForExistence(timeout: 3))
        app.buttons["Back to depot"].tap()
        app.terminate()
        launch(fresh: false, skipOnboarding: false)
        assertCampaignRouteMap(capturePrefix: "Campaign-retained-after-replay")
    }

    private func assertMovingEchoRestoresAfterInterruption(title: String, capturePrefix: String) {
        let progress = app.descendants(matching: .any)
            .matching(identifier: "Echo replay progress").firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Echo status"].label.contains("replaying"),
                      "The checkpoint must interrupt an unfinished echo replay")
        let savedRoom = roomElement.value as? String
        let savedProgress = progress.value as? String
        XCTAssertNotNil(savedRoom)
        XCTAssertNotNil(savedProgress)
        XCTAssertNotEqual(savedProgress, "100 percent")
        capture("\(capturePrefix)-Moving-echo-before-interruption")

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 8))
        assertPauseShieldsGameplay()
        app.terminate()
        launch(fresh: false, skipOnboarding: false)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
        XCTAssertTrue(roomElement.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Wait one step"].isHittable,
                      "Step mode must survive restoration without advancing time")
        XCTAssertEqual(roomElement.value as? String, savedRoom,
                       "Courier, relay and gate state must survive the real interruption")
        XCTAssertTrue(progress.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.value as? String, savedProgress,
                       "Relaunch must retain the echo's unfinished replay position")
        XCTAssertTrue(app.staticTexts["Echo status"].label.contains("replaying"))
        capture("\(capturePrefix)-Moving-echo-restored")
    }

    private func performCampaignInput(_ input: String, context: String) {
        let identifier: String
        switch input {
        case "R", ">": identifier = "Move right"
        case "L", "<": identifier = "Move left"
        case "H": identifier = "Hop"
        case ".": identifier = "Wait one step"
        case "E": identifier = "Bank echo"
        default:
            XCTFail("Unknown campaign input: \(context)")
            return
        }
        let control = app.buttons[identifier]
        XCTAssertTrue(control.isHittable && control.isEnabled,
                      "Control \(identifier) must be reachable and enabled: \(context)")
        if input == ">" || input == "<" {
            // Same real gesture validated by testStepSwipeHopMovesOnceAndReleases.
            // Release immediately: a held arrow must not add another step.
            let start = control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            let end = start.withOffset(CGVector(dx: 0, dy: -42))
            start.press(forDuration: 0.05, thenDragTo: end,
                        withVelocity: .fast, thenHoldForDuration: 0)
        } else {
            control.tap()
        }
    }

    private func assertCampaignRouteMap(capturePrefix: String) {
        makeHittable(app.buttons["Routes"])
        app.buttons["Routes"].tap()
        XCTAssertTrue(app.staticTexts["12 of 12 delivered"].waitForExistence(timeout: 5),
                      "All twelve completed deliveries must be retained: \(capturePrefix)")
        capture("\(capturePrefix)-Progress")
        for number in 1...12 {
            let room = app.buttons["Route \(number)"]
            makeHittable(room)
            XCTAssertTrue(room.isEnabled, "Completed room \(number) must remain replayable: \(capturePrefix)")
            XCTAssertTrue((room.value as? String)?.contains("night stamp collected") == true, "Room \(number) lost its stamp: \(capturePrefix)")
            XCTAssertTrue((room.value as? String)?.hasPrefix("Delivered") == true,
                          "Room \(number) lost its delivered status: \(capturePrefix)")
        }
        capture("\(capturePrefix)-Last-district")
        closeSheet()
    }

    // MARK: Black-box helpers

    private func assertPauseShieldsGameplay(file: StaticString = #filePath, line: UInt = #line) {
        let resume = app.buttons["Resume"]
        let deadline = Date().addingTimeInterval(3)
        while !(resume.exists && resume.isEnabled && resume.isHittable) && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.04)
        }
        XCTAssertTrue(resume.isEnabled && resume.isHittable,
                      "The pause panel must provide an active Resume action", file: file, line: line)
        // XCTest's .exists reports UI-hierarchy membership, including obscured
        // rendered nodes. It does not report VoiceOver focusability. Here we
        // verify actual touch shielding and disabled inputs; live VoiceOver QA
        // remains separate from these interaction/state-preservation checks.
        XCTAssertFalse(roomElement.isHittable,
                       "The pause overlay must cover the gameplay surface", file: file, line: line)
        for id in ["Retry", "Bank echo", "Clear echo", "Move left", "Hop", "Move right",
                   "Wait one step", "Delivery route", "Room hint", "Pause"] {
            let control = app.buttons[id]
            if control.exists {
                XCTAssertFalse(control.isEnabled,
                               "Paused gameplay action must be disabled: \(id)", file: file, line: line)
                XCTAssertFalse(control.isHittable,
                               "Paused gameplay action must be shielded: \(id)", file: file, line: line)
            }
        }
    }

    private func assertPortraitControlGeometry(captureName: String) {
        let window = app.windows.firstMatch
        let identifiers = ["Move left", "Move right", "Hop", "Wait one step", "Bank echo", "Pause"]
        let controls = identifiers.map { app.buttons[$0] }
        let room = roomElement
        let ready = NSPredicate { _, _ in
            guard window.exists else { return false }
            let bounds = window.frame
            guard !bounds.isEmpty && bounds.height > bounds.width else { return false }
            return room.exists && !room.frame.isEmpty
                && controls.allSatisfy { control in
                    control.exists && control.isEnabled && control.isHittable
                        && !control.frame.isEmpty && bounds.contains(control.frame)
                }
        }
        let settled = XCTNSPredicateExpectation(predicate: ready, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed,
                       "Portrait gameplay controls must settle inside the app window: \(captureName)")
        let bounds = window.frame
        XCTAssertGreaterThan(bounds.height, bounds.width,
                             "The supported portrait interface must remain portrait: \(captureName)")
        let roomFrame = room.frame
        guard roomFrame.height > 0 else {
            XCTFail("The room must have visible geometry: \(captureName)")
            return
        }
        XCTAssertEqual(roomFrame.width / roomFrame.height, 0.9, accuracy: 0.02,
                       "The room artwork must retain its intended aspect: \(captureName)")
        XCTAssertTrue(bounds.contains(roomFrame), "The room must fit the app window: \(captureName)")
        // These are app-window bounds, not safe-area insets. Notch and home-
        // indicator clearance require visual review of the authentic captures.
        for (identifier, control) in zip(identifiers, controls) {
            XCTAssertTrue(control.isEnabled && control.isHittable,
                          "Portrait control must remain reachable: \(identifier), \(captureName)")
            XCTAssertTrue(bounds.contains(control.frame),
                          "Control must lie wholly inside the app window: \(identifier), \(captureName)")
        }
        capture(captureName)
    }

    private func openRewardDemo() {
        makeHittable(app.buttons["Settings"])
        app.buttons["Settings"].tap()
        makeHittable(app.buttons["Reward demo"])
        app.buttons["Reward demo"].tap()
        XCTAssertTrue(app.staticTexts["Reward demo status"].waitForExistence(timeout: 3))
    }

    private func enableStepControls() {
        makeHittable(app.buttons["Settings"])
        app.buttons["Settings"].tap()
        let steps = app.switches["Step controls"]
        makeHittable(steps)
        if (steps.value as? String) == "0" { steps.tap() }
        XCTAssertEqual(steps.value as? String, "1", "Step controls must actually turn on")
        closeSheet()
    }

    private var roomElement: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "Room").firstMatch
    }

    private func launch(fresh: Bool, skipOnboarding: Bool = true, extra: [String] = []) {
        app.launchArguments = ["--uitesting"] + (fresh ? ["--fresh"] : [])
            + (skipOnboarding ? ["--skip-onboarding"] : []) + extra
        app.launch()
    }

    private func launchDelivery() {
        launch(fresh: true)
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
        makeHittable(app.buttons["Play"])
        app.buttons["Play"].tap()
        XCTAssertTrue(roomElement.waitForExistence(timeout: 5))
    }

    private func closeSheet() {
        let close = app.buttons["Close sheet"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        makeHittable(close)
        close.tap()
    }

    private func makeHittable(_ element: XCUIElement) {
        _ = element.waitForExistence(timeout: 1)
        for _ in 0..<5 where !element.isHittable { app.swipeUp() }
        for _ in 0..<8 where !element.isHittable { app.swipeDown() }
        XCTAssertTrue(element.exists && element.isHittable,
                      "Control must be reachable by scrolling: \(element.identifier)")
    }

    private func waitForValue(_ element: XCUIElement, containing text: String,
                              timeout: TimeInterval = 3,
                              file: StaticString = #filePath, line: UInt = #line) {
        // XCTest's predicate waiter starts its first poll after about one second,
        // longer than a normal hop. Sample the real accessibility value immediately.
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if (element.value as? String)?.contains(text) == true { return }
            Thread.sleep(forTimeInterval: 0.04)
        } while Date() < deadline
        XCTFail("Expected room state to contain: \(text). Actual: \(String(describing: element.value))",
                file: file, line: line)
    }

    private func courierPosition(_ room: XCUIElement) throws -> (x: Double, y: Double) {
        let value = try XCTUnwrap(room.value as? String)
        let expression = try NSRegularExpression(pattern: #"Courier at (-?\d+) across, (-?\d+) high"#)
        let match = try XCTUnwrap(expression.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)))
        let xRange = try XCTUnwrap(Range(match.range(at: 1), in: value))
        let yRange = try XCTUnwrap(Range(match.range(at: 2), in: value))
        return (try XCTUnwrap(Double(value[xRange])), try XCTUnwrap(Double(value[yRange])))
    }

    private func auditCurrentScreen(_ name: String) throws {
        capture(name)
        // Audit every supported category, without suppressing reported issues.
        // This is simulator/device audit evidence, not live VoiceOver acceptance.
        try XCTContext.runActivity(named: name) { _ in
            try app.performAccessibilityAudit()
        }
    }

    private func capture(_ name: String) {
        let size = app.frame.size
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(Int(size.width))x\(Int(size.height))pt"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

