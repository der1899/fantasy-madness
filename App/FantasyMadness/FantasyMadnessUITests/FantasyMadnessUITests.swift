import XCTest

/// End-to-end flows against a real local server (docs/System_Architecture.md
/// §3, UI testing). Start the test server first:
///
///     Server/scripts/ui-test-server.sh
///
/// It runs on port 8081 with its own database, so these tests never touch the
/// everyday server or its data. Each test signs up its own user. Without the
/// server running, the tests are skipped.
final class FantasyMadnessUITests: XCTestCase {
    static let serverURL = "http://localhost:8081"

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(Self.serverIsRunning(), "Start the UI test server first: Server/scripts/ui-test-server.sh")
    }

    /// The app with an in-memory login, pointed at the test server.
    @MainActor
    private func launch() {
        if app == nil {
            app = XCUIApplication()
            app.launchArguments = ["-uiTestingInMemoryLogin", "-serverURL", Self.serverURL]
        }
        app.terminate()
        app.launch()
    }

    // MARK: - Flows

    @MainActor
    func testAccounts() throws {
        launch()
        let username = "ui_\(Int.random(in: 100_000...999_999))"

        // Sign-up rules are checked before anything is sent.
        app.buttons["Create Account"].firstMatch.tap()
        type("ab", into: app.textFields["username"])
        type("short", into: app.textFields["password"])
        app.buttons["submit"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Usernames are'")).firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Passwords need'")).firstMatch.exists)

        // A real account, then the welcome screen.
        launch()
        signUp(username)
        XCTAssertTrue(app.staticTexts["No Leagues Yet"].waitForExistence(timeout: 10))

        // Sign out from the welcome screen's account menu.
        app.buttons["accountMenu"].tap()
        app.buttons["Sign Out"].tap()
        XCTAssertTrue(app.textFields["username"].waitForExistence(timeout: 5))

        // The server's own message for a wrong password.
        type(username, into: app.textFields["username"])
        type("wrongpass1", into: app.textFields["password"])
        app.buttons["submit"].tap()
        XCTAssertTrue(app.staticTexts["Invalid username or password."].waitForExistence(timeout: 5))

        launch()
        type(username, into: app.textFields["username"])
        type("password123", into: app.textFields["password"])
        app.buttons["submit"].tap()
        dismissSavePasswordPrompt()
        XCTAssertTrue(app.staticTexts["No Leagues Yet"].waitForExistence(timeout: 10))
    }

    /// A whole season: create a league, draft, manage the roster, and play
    /// the tournament to a champion.
    @MainActor
    func testFullSeason() throws {
        launch()
        signUp("ui_\(Int.random(in: 100_000...999_999))")

        // Create a league with the default settings.
        XCTAssertTrue(app.buttons["createLeagueStart"].waitForExistence(timeout: 10))
        app.buttons["createLeagueStart"].tap()
        type("UI Test League", into: app.textFields["leagueName"])
        type("Test Team", into: app.textFields["teamName"])
        app.buttons["createLeague"].tap()

        // Load a fresh tournament: drafts must start before it tips off.
        openSimulation()
        scroll(to: app.buttons["loadTournament"])
        app.buttons["loadTournament"].tap()
        let restart = app.buttons["Restart and Reset Leagues"]
        if restart.waitForExistence(timeout: 3) { restart.tap() }
        app.swipeDown(); app.swipeDown()
        XCTAssertTrue(app.staticTexts["Events played"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["advanceNextEvent"].waitForExistence(timeout: 5))

        // Fill the league and start the draft.
        app.tabBars.buttons["Draft"].tap()
        let fill = app.buttons["Fill Open Spots with CPU Teams"]
        XCTAssertTrue(fill.waitForExistence(timeout: 10))
        fill.tap()
        // Nine CPU teams push Start Draft below the fold.
        XCTAssertTrue(app.staticTexts["CPU 9"].waitForExistence(timeout: 10))
        scroll(to: app.buttons["startDraft"])
        wait(until: app.buttons["startDraft"].isEnabled)
        app.buttons["startDraft"].tap()
        tapDialogButton("label == 'Start Draft' AND identifier != 'startDraft'")

        // One pick by hand, then auto-picks until the draft is done.
        let firstDraftButton = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'draft-'")).firstMatch
        XCTAssertTrue(firstDraftButton.waitForExistence(timeout: 15))
        firstDraftButton.tap()
        tapDialogButton("label BEGINSWITH 'Draft ' AND NOT (identifier BEGINSWITH 'draft-')")
        XCTAssertTrue(app.buttons["By Team"].waitForExistence(timeout: 5))
        for _ in 0..<15 where !app.tabBars.buttons["Standings"].exists {
            let commissioner = app.buttons["Commissioner"]
            guard commissioner.waitForExistence(timeout: 10) else { break }
            commissioner.tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Auto-Pick for'")).firstMatch.tap()
            tapDialogButton("label == 'Auto-Pick'")
            _ = app.tabBars.buttons["Standings"].waitForExistence(timeout: 3)
        }
        XCTAssertTrue(app.tabBars.buttons["Standings"].waitForExistence(timeout: 15), "The draft should finish")

        // My Team: start a bench player from his position badge. The move
        // saves right away, so his badge then offers starter moves.
        app.tabBars.buttons["My Team"].tap()
        let badges = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lineup-'"))
        XCTAssertTrue(badges.firstMatch.waitForExistence(timeout: 10))
        app.swipeUp()
        let benchBadge = badges.element(boundBy: badges.count - 1)
        let moved = benchBadge.identifier
        benchBadge.tap()
        tapDialogButton("label BEGINSWITH 'Start at'")
        app.swipeDown()
        let movedBadge = app.buttons[moved]
        XCTAssertTrue(movedBadge.waitForExistence(timeout: 10))
        movedBadge.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Swap with'")).firstMatch.waitForExistence(timeout: 5))
        // Close the menu without choosing.
        app.navigationBars.firstMatch.tap()

        // Pick up a free agent, dropping a bench player.
        app.tabBars.buttons["Players"].tap()
        // Add buttons say who they add, for VoiceOver ("Add <name>").
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add '")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let benchPlayer = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Bench'")).firstMatch
        XCTAssertTrue(benchPlayer.waitForExistence(timeout: 5))
        benchPlayer.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Added'")).firstMatch.waitForExistence(timeout: 10))

        // Play the First Four; the bracket shows finals.
        openSimulation()
        app.buttons["advanceEndOfRound"].tap()
        // A label-and-value row reads as one element, so match within its label.
        XCTAssertTrue(element(containing: "Round of 64").waitForExistence(timeout: 20))
        // The bracket opens on the current round; step back to the First Four,
        // then open a game's box scores.
        app.tabBars.buttons["Bracket"].tap()
        let previous = app.buttons["previousRound"]
        XCTAssertTrue(previous.waitForExistence(timeout: 10))
        for _ in 0..<6 where !app.staticTexts["First Four"].exists {
            previous.tap()
        }
        XCTAssertTrue(app.staticTexts["First Four"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Final"].firstMatch.waitForExistence(timeout: 10))
        app.staticTexts["Final"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'PTS'")).firstMatch.waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()

        // Play the rest; the standings crown a champion.
        app.tabBars.buttons["More"].tap()
        scroll(to: app.buttons["Through the Championship"])
        app.buttons["Through the Championship"].tap()
        tapDialogButton("label == 'Play Through the Championship'")
        XCTAssertTrue(element(containing: "Complete").waitForExistence(timeout: 120))
        app.tabBars.buttons["Standings"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'champion'")).firstMatch.waitForExistence(timeout: 15))
    }

    // MARK: - Helpers

    /// Any element whose label contains `text`.
    @MainActor
    private func element(containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Lists only create rows on screen; swipe until `element` appears.
    @MainActor
    private func scroll(to element: XCUIElement, attempts: Int = 5) {
        for _ in 0..<attempts where !element.exists {
            app.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: 3))
    }

    @MainActor
    private func signUp(_ username: String) {
        app.buttons["Create Account"].firstMatch.tap()
        type(username, into: app.textFields["username"])
        type("password123", into: app.textFields["password"])
        app.buttons["submit"].tap()
        dismissSavePasswordPrompt()
    }

    /// Under UI tests the password box is a plain field, so iOS shouldn't
    /// offer to save it; if it ever does, its sheet would take the next tap.
    @MainActor
    private func dismissSavePasswordPrompt() {
        let notNow = app.buttons["Not Now"]
        if notNow.waitForExistence(timeout: 2) {
            notNow.tap()
        }
    }

    @MainActor
    private func type(_ text: String, into field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(text)
    }

    /// More › Simulation, from any tab.
    @MainActor
    private func openSimulation() {
        app.tabBars.buttons["More"].tap()
        let row = app.staticTexts["Simulation"]
        if !row.waitForExistence(timeout: 3) {
            // Already on the Simulation screen.
            return
        }
        row.tap()
    }

    /// A confirmation dialog's button. Dialogs often repeat the title of the
    /// row that opened them, so the predicate excludes that row's identifier.
    @MainActor
    private func tapDialogButton(_ predicate: String) {
        let button = app.buttons.matching(NSPredicate(format: predicate)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "No dialog button matching \(predicate)")
        button.tap()
    }

    @MainActor
    private func wait(until condition: @autoclosure () -> Bool, timeout: TimeInterval = 10) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
    }

    /// Any HTTP answer from the test server counts.
    private static func serverIsRunning() -> Bool {
        guard let url = URL(string: serverURL + "/tournament") else { return false }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var answered = false
        URLSession.shared.dataTask(with: url) { _, response, _ in
            answered = response is HTTPURLResponse
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 3)
        return answered
    }
}
