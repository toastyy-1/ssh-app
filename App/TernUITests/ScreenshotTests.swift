import XCTest

/// Goes through the main flows with the demo shell and keeps a picture of each screen for design review.
final class ScreenshotTests: XCTestCase {
    /// Seconds. A test machine can be very slow, and a longer time costs nothing if all is well.
    private static let patience: TimeInterval = 60

    /// XCTest makes a new instance for each test, so each test gets its own app.
    @MainActor private lazy var app: XCUIApplication = {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset", "-uitest-demo"]
        return app
    }()

    @MainActor func testMainFlowLight() { mainFlow(prefix: "light") }

    @MainActor func testMainFlowDark() {
        app.launchArguments.append("-uitest-dark")
        mainFlow(prefix: "dark")
    }

    /// The pages that ask the user something. The demo shell asks if the address starts with one of these words.
    @MainActor func testQuestions() {
        app.launchArguments.append("-uitest-dark")
        start()
        for (word, name) in [("new", "Trust"), ("password", "Password"), ("code", "Code")] {
            addServer(address: "deploy@\(word).example.com", name: name)
            row(name).tap()
            settle(3)
            // iOS can leave the keyboard out of a picture of a password field, so ask for it.
            if word != "new" { XCTAssert(app.keyboards.firstMatch.waitForExistence(timeout: Self.patience)) }
            capture("question-\(word)")
            app.buttons["question.cancel"].firstMatch.tap()
            settle(1.5)
            capture("question-\(word)-cancelled")
            closeTerminal()
        }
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
        XCTAssert(app.buttons["welcome.start"].waitForExistence(timeout: Self.patience))
        capture("\(prefix)-01-welcome")
        app.buttons["welcome.start"].tap()

        XCTAssert(app.buttons["hosts.add"].firstMatch.waitForExistence(timeout: Self.patience))
        capture("\(prefix)-02-servers-empty")

        addServer(address: "ssh deploy@web-01.example.com -p 2222", name: "Web 01", picture: "\(prefix)-03-editor")
        addServer(address: "pi@raspberrypi.local", name: "Raspberry Pi")
        addServer(address: "tyler@flight-sim.example.edu", name: "Flight Sim")
        capture("\(prefix)-04-servers")

        row("Web 01").tap()
        let terminal = app.descendants(matching: .any)["terminal.screen"].firstMatch
        XCTAssert(terminal.waitForExistence(timeout: Self.patience))
        // The demo shell connects after a moment.
        settle(4)
        capture("\(prefix)-05-terminal")

        app.descendants(matching: .any)["terminal.menu"].firstMatch.tap()
        settle(1)
        capture("\(prefix)-06-terminal-menu")
        // Beside the menu. This tap only closes it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        settle(1.5)

        let close = app.buttons["switcher.close"]
        tap(app.descendants(matching: .any)["terminal.title"].firstMatch, until: { close.exists })
        settle(1.5)
        capture("\(prefix)-07-switcher")
        tap(close, until: { !close.exists })
        closeTerminal()
        capture("\(prefix)-08-servers-connected")

        openTab("tab.snippets", "Snippets")
        capture("\(prefix)-09-snippets")
        openTab("tab.settings", "Settings")
        capture("\(prefix)-10-settings")
        tap(app.descendants(matching: .any)["settings.keys"].firstMatch, until: { self.app.navigationBars["Keys"].exists })
        settle(1)
        capture("\(prefix)-11-keys")
    }

    @MainActor private func start() {
        app.launch()
        XCTAssert(app.buttons["welcome.start"].waitForExistence(timeout: Self.patience))
        app.buttons["welcome.start"].tap()
        XCTAssert(app.buttons["hosts.add"].firstMatch.waitForExistence(timeout: Self.patience))
    }

    @MainActor private func addServer(address: String, name: String, picture: String? = nil) {
        app.buttons["hosts.add"].firstMatch.tap()
        let field = app.textFields["editor.address"]
        XCTAssert(field.waitForExistence(timeout: Self.patience))
        field.tap()
        field.typeText(address + "\n")
        let nameField = app.textFields["editor.name"]
        if !nameField.isHittable { app.swipeUp() }
        nameField.tap()
        nameField.typeText(name)
        if let picture { capture(picture) }
        let host = address.split(separator: "@").last?.split(separator: " ").first.map(String.init)
        XCTAssertEqual(field.value as? String, host, "The form must not lose characters")
        app.buttons["editor.save"].tap()
        XCTAssert(row(name).waitForExistence(timeout: Self.patience))
        settle(0.7)
    }

    @MainActor private func row(_ name: String) -> XCUIElement {
        app.descendants(matching: .any)["hosts.row.\(name)"].firstMatch
    }

    @MainActor private func openTab(_ identifier: String, _ title: String) {
        let byIdentifier = app.tabBars.buttons[identifier]
        let button = byIdentifier.exists ? byIdentifier : app.tabBars.buttons[title]
        tap(button, until: { self.app.navigationBars[title].exists })
        settle(1)
    }

    @MainActor private func closeTerminal() {
        let screen = app.descendants(matching: .any)["terminal.screen"].firstMatch
        tap(app.buttons["terminal.dismiss"].firstMatch, until: { !screen.exists })
        settle(1)
    }

    /// The test machines can be so busy that a tap gets lost. So check its effect, and tap again if there is none.
    @MainActor private func tap(_ element: XCUIElement, until isDone: () -> Bool) {
        XCTAssert(element.waitForExistence(timeout: Self.patience), "\(element) must exist")
        for _ in 0..<5 {
            if element.exists, element.isHittable { element.tap() }
            let end = Date(timeIntervalSinceNow: 10)
            while Date() < end {
                if isDone() { return }
                settle(0.5)
            }
        }
        XCTFail("\(element) has no effect")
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
