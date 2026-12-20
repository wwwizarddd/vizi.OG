import XCTest

final class RemoteTests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ui-test"]
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.exists || element.waitForExistence(timeout: 5), "Missing \(element)", file: file, line: line)
        element.tap()
    }
    func testOfflineRemote() {
        app.launch()
        tap(app.buttons["start.preview"])
        tap(app.buttons["mix.cinema"])
        XCTAssertTrue(app.buttons["mix.cinema"].isSelected)
        tap(app.buttons["remote.mute"])
        XCTAssertEqual(app.buttons["remote.mute"].label, "Unmute")
        tap(app.buttons["room.Center"])
        let slider = app.sliders["slider.center"]
        XCTAssertTrue(slider.waitForExistence(timeout: 4))
        XCTAssertEqual(slider.value as? String, "+2")
        slider.adjust(toNormalizedSliderPosition: 0.85)
        let value = slider.value as? String
        XCTAssertNotEqual(value, "+2")
        XCTAssertEqual(app.buttons["room.Center"].label, "Center, " + (value ?? "?"))
        tap(app.buttons["remote.undo"])
        XCTAssertEqual(slider.value as? String, "+2")
        tap(app.buttons["info.center"])
        XCTAssertTrue(app.staticTexts["Raise the center channel if voices get lost in the mix."].waitForExistence(timeout: 5))
        tap(app.buttons["Done"])
        tap(app.buttons["tab.Presets"])
        tap(app.buttons["mix.music"])
        XCTAssertEqual(app.buttons["room.Rear R"].label, "Rear R, Off")
    }

    func testVolumeStepsInRemoteAndExpandedTune() {
        app.launchArguments += ["--preview"]
        app.launch()
        let volume = app.sliders["slider.volume"]
        XCTAssertEqual(volume.value as? String, "16")
        tap(app.buttons["volume.plus"])
        XCTAssertEqual(volume.value as? String, "17")
        tap(app.buttons["tab.Tune"])
        tap(app.buttons["tune.expand"])
        XCTAssertEqual(volume.value as? String, "17")
        tap(app.buttons["volume.minus"])
        XCTAssertEqual(volume.value as? String, "16")
        tap(app.buttons["tune.collapse"])
        XCTAssertEqual(volume.value as? String, "16")
    }

    func testSwipeToExpandAndCollapsePreservesTuning() throws {
        app.launchArguments += ["--preview"]
        app.launch()
        tap(app.buttons["tab.Tune"])
        let center = app.sliders["slider.center"]
        let room = app.buttons["room.Center"]
        center.adjust(toNormalizedSliderPosition: 0.8)
        let level = try XCTUnwrap(center.value as? String)
        XCTAssertNotEqual(level, "0")
        XCTAssertTrue(room.isHittable)
        app.buttons["info.center"].swipeUp()
        let collapse = app.buttons["tune.collapse"]
        XCTAssertTrue(collapse.exists || collapse.waitForExistence(timeout: 2))
        XCTAssertFalse(room.exists && room.isHittable)
        XCTAssertEqual(center.value as? String, level)
        XCTAssertTrue(app.sliders["slider.volume"].isHittable)
        collapse.swipeDown()
        XCTAssertTrue(app.buttons["tune.expand"].waitForExistence(timeout: 2))
        XCTAssertTrue(room.isHittable)
        XCTAssertEqual(center.value as? String, level)
        XCTAssertEqual(room.label, "Center, " + level)
    }

    func testFullScreenTuneCanScrollAndReturnFromTop() {
        app.launchArguments += ["--preview", "--tune"]
        app.launch()
        tap(app.buttons["tune.expand"])
        let content = app.buttons["info.center"]
        content.swipeDown()
        XCTAssertTrue(app.buttons["tune.expand"].waitForExistence(timeout: 2))
        tap(app.buttons["tune.expand"])
        if !app.buttons["info.av_delay"].isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.84))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.30))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        tap(app.buttons["info.av_delay"])
        tap(app.buttons["Done"])
        tap(app.buttons["tab.Presets"])
        XCTAssertTrue(app.buttons["room.Center"].waitForExistence(timeout: 3))
    }

    func testSaveEditAndLibrary() {
        app.launchArguments += ["--preview"]
        app.launch()
        tap(app.buttons["remote.save"])
        let name = app.textFields["preset.name"]
        tap(name)
        name.typeText("After hours")
        tap(app.buttons["preset.save"])
        tap(app.buttons["mix.cinema"])
        tap(app.buttons["remote.save"])
        tap(app.segmentedControls.buttons["Update"])
        tap(app.buttons["preset.save"])
        tap(app.buttons["Update preset"])
        tap(app.buttons["remote.library"])
        tap(app.buttons["library.dialogue"])
        tap(app.buttons["preset.apply"])
        XCTAssertTrue(app.buttons["mix.dialogue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mix.dialogue"].isSelected)
    }

    func testNoDevicesAndSetup() {
        app.launch()
        tap(app.buttons["start.connect"])
        tap(app.buttons["connection.find"])
        XCTAssertTrue(app.staticTexts["No soundbar found"].waitForExistence(timeout: 5))
        tap(app.buttons["connection.setup"])
        XCTAssertTrue(app.staticTexts["Step 1 of 4"].waitForExistence(timeout: 4))
        tap(app.buttons["Close"])
        tap(app.buttons["start.preview"])
        tap(app.buttons["remote.connection"])
        tap(app.buttons["connection.preview"])
        XCTAssertTrue(app.buttons["start.connect"].waitForExistence(timeout: 4))
    }
    func testUnavailableDiscovery() {
        app.launchArguments += ["--discovery-unavailable"]
        app.launch()
        tap(app.buttons["start.connect"])
        tap(app.buttons["connection.find"])
        XCTAssertTrue(app.staticTexts["Search unavailable"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Open app settings"].exists)
    }

    func testInterruptedSetupOffersResumeOrDiscard() {
        app.launchArguments += ["--pending"]
        app.launch()
        tap(app.buttons["connection.resume"])
        XCTAssertTrue(app.staticTexts["Step 4 of 4"].waitForExistence(timeout: 5))
        tap(app.buttons["connection.pause"])
        tap(app.buttons["connection.discard"])
        tap(app.alerts.buttons["Discard setup"])
        XCTAssertTrue(app.buttons["connection.find"].waitForExistence(timeout: 5))
    }
}
