import XCTest

/// Goes through the main flows with the demo shell and keeps a picture of each screen for design review.
final class ScreenshotTests: XCTestCase {
    /// XCTest makes a new instance for each test, so each test gets its own app.
    @MainActor private lazy var app: XCUIApplication = {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset", "-uitest-demo"]
        return app
    }()

    @MainActor func testMainFlowLight() { mainFlow(prefix: "light") }

    @MainActor func testMainFlowDark() {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        mainFlow(prefix: "dark")
    }

    @MainActor func testLargeText() {
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        start()
        capture("large-01-servers-empty")
        addServer(address: "deploy@web-01.example.com", name: "Web 01")
        capture("large-02-servers")
        openTab("tab.settings", "Settings")
        capture("large-03-settings")
    }

    @MainActor private func mainFlow(prefix: String) {
        app.launch()
        XCTAssert(app.buttons["welcome.start"].waitForExistence(timeout: 20))
        capture("\(prefix)-01-welcome")
        app.buttons["welcome.start"].tap()

        XCTAssert(app.buttons["hosts.add"].firstMatch.waitForExistence(timeout: 10))
        capture("\(prefix)-02-servers-empty")

        addServer(address: "ssh deploy@web-01.example.com -p 2222", name: "Web 01", picture: "\(prefix)-03-editor")
        addServer(address: "pi@raspberrypi.local", name: "Raspberry Pi")
        addServer(address: "tyler@flight-sim.example.edu", name: "Flight Sim")
        capture("\(prefix)-04-servers")

        row("Web 01").tap()
        let terminal = app.descendants(matching: .any)["terminal.screen"].firstMatch
        XCTAssert(terminal.waitForExistence(timeout: 10))
        settle(2)
        capture("\(prefix)-05-terminal")

        app.descendants(matching: .any)["terminal.menu"].firstMatch.tap()
        settle(1)
        capture("\(prefix)-06-terminal-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        settle(1)

        app.descendants(matching: .any)["terminal.title"].firstMatch.tap()
        settle(1.5)
        capture("\(prefix)-07-switcher")
        app.swipeDown(velocity: .fast)
        settle(1)

        let dismiss = app.descendants(matching: .any)["terminal.dismiss"].firstMatch
        if dismiss.waitForExistence(timeout: 3), dismiss.isHittable { dismiss.tap() }
        settle(1.5)
        capture("\(prefix)-08-servers-connected")

        openTab("tab.snippets", "Snippets")
        capture("\(prefix)-09-snippets")
        openTab("tab.settings", "Settings")
        capture("\(prefix)-10-settings")
        app.descendants(matching: .any)["settings.keys"].firstMatch.tap()
        settle(1)
        capture("\(prefix)-11-keys")
    }

    @MainActor private func start() {
        app.launch()
        XCTAssert(app.buttons["welcome.start"].waitForExistence(timeout: 20))
        app.buttons["welcome.start"].tap()
        XCTAssert(app.buttons["hosts.add"].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor private func addServer(address: String, name: String, picture: String? = nil) {
        app.buttons["hosts.add"].firstMatch.tap()
        let field = app.textFields["editor.address"]
        XCTAssert(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(address + "\n")
        let nameField = app.textFields["editor.name"]
        if !nameField.isHittable { app.swipeUp() }
        nameField.tap()
        nameField.typeText(name)
        if let picture { capture(picture) }
        app.buttons["editor.save"].tap()
        XCTAssert(row(name).waitForExistence(timeout: 10))
        settle(0.7)
    }

    @MainActor private func row(_ name: String) -> XCUIElement {
        app.descendants(matching: .any)["hosts.row.\(name)"].firstMatch
    }

    @MainActor private func openTab(_ identifier: String, _ title: String) {
        let byIdentifier = app.tabBars.buttons[identifier]
        (byIdentifier.exists ? byIdentifier : app.tabBars.buttons[title]).tap()
        settle(1)
    }

    @MainActor private func settle(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }

    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
