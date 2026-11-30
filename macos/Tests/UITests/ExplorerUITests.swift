import XCTest

/// Drives the real app through the accessibility API, the way a person uses it: keyboard, menus and
/// the mouse. These need Developer mode and UI automation enabled once on the machine
/// (`sudo DevToolsSecurity -enable` and `sudo automationmodetool enable-automationmode-without-authentication`),
/// so they are opt-in (`UI=1 sh scripts/xcode-test.sh`) and are not part of the default run.
final class ExplorerUITests: XCTestCase {
    private var root: URL!
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ui-\(UUID().uuidString)")
        let folder = root.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Sub"), withIntermediateDirectories: true)
        try "hello".write(to: folder.appendingPathComponent("readme.txt"), atomically: true, encoding: .utf8)
        try "hello".write(to: folder.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        app = XCUIApplication()
        app.launchArguments = ["-MorinStateDirectory", root.appendingPathComponent("state").path, "-MorinOpen", folder.path]
        app.launch()
    }

    override func tearDownWithError() throws {
        app.terminate()
        try? FileManager.default.removeItem(at: root)
    }

    func testTheWindowShowsTheFolderAndItsItems() {
        let window = app.windows["explorer-window"].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["readme.txt"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["status-text"].exists || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'items'")).firstMatch.exists)
    }

    func testCommandTOpensANewTab() {
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        app.typeKey("t", modifierFlags: .command)
        XCTAssertTrue(app.tabGroups.firstMatch.waitForExistence(timeout: 5) || app.windows.count >= 2)
    }

    func testCommandLFocusesTheLocationFieldAndATypedPathNavigates() throws {
        XCTAssertTrue(app.staticTexts["readme.txt"].waitForExistence(timeout: 10))
        app.typeKey("l", modifierFlags: .command)
        let field = app.textFields["location-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeKey("a", modifierFlags: .command)
        field.typeText(root.path + "\r")
        XCTAssertTrue(app.staticTexts["folder"].waitForExistence(timeout: 5))
    }

    func testSearchFiltersTheListAndEscapeRestoresIt() {
        XCTAssertTrue(app.staticTexts["readme.txt"].waitForExistence(timeout: 10))
        app.typeKey("f", modifierFlags: .command)
        let search = app.searchFields["search-field"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("notes")
        XCTAssertTrue(app.staticTexts["notes.txt"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["readme.txt"].exists)
        search.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["readme.txt"].waitForExistence(timeout: 5))
    }

    func testEscapeCancelsTheSelectionInTheList() {
        XCTAssertTrue(app.staticTexts["readme.txt"].waitForExistence(timeout: 10))
        app.typeKey("1", modifierFlags: .command)
        let row = app.tables.firstMatch.tableRows.containing(.staticText, identifier: "readme.txt").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
        XCTAssertTrue(row.isSelected)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(row.isSelected)
    }

    /// Copy is only enabled while something is selected, which is how a tile's selection is observed:
    /// collection-view items do not report their selected state to the accessibility API.
    private func copyIsEnabled() -> Bool {
        app.menuBars.menuBarItems["Edit"].click()
        let copy = app.menuBars.menuItems["Copy"]
        let enabled = copy.waitForExistence(timeout: 5) && copy.isEnabled
        app.typeKey(.escape, modifierFlags: [])
        return enabled
    }

    func testEscapeCancelsTheSelectionInTheGrid() {
        XCTAssertTrue(app.staticTexts["readme.txt"].waitForExistence(timeout: 10))
        app.typeKey("3", modifierFlags: .command)
        let name = app.staticTexts["readme.txt"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertFalse(copyIsEnabled())
        name.click()
        XCTAssertTrue(copyIsEnabled())
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(copyIsEnabled())
    }

    private func statusText() -> String { app.staticTexts["status-text"].label }

    private func waitForStatus(containing text: String, timeout: TimeInterval = 10) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        return app.staticTexts.matching(identifier: "status-text").element.waitForExistence(timeout: 5)
            && XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: app.staticTexts["status-text"])], timeout: timeout) == .completed
    }

    func testDraggingFromEmptySpaceSelectsRowsInTheList() {
        XCTAssertTrue(app.staticTexts["readme.txt"].waitForExistence(timeout: 10))
        app.typeKey("1", modifierFlags: .command)
        let table = app.tables.firstMatch
        XCTAssertTrue(table.waitForExistence(timeout: 5))
        let first = table.tableRows.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let start = table.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.95))
        let end = first.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        start.press(forDuration: 0.2, thenDragTo: end)
        XCTAssertTrue(waitForStatus(containing: "3 selected"), statusText())
        app.typeKey(.escape, modifierFlags: [])
        let cleared = NSPredicate(format: "NOT (label CONTAINS 'selected')")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: cleared, object: app.staticTexts["status-text"])], timeout: 5), .completed, statusText())
    }

    func testDraggingFromEmptySpaceSelectsTilesInTheGrid() {
        XCTAssertTrue(app.staticTexts["readme.txt"].waitForExistence(timeout: 10))
        app.typeKey("3", modifierFlags: .command)
        let name = app.staticTexts["readme.txt"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let window = app.windows["explorer-window"].firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.85))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.12))
        start.press(forDuration: 0.2, thenDragTo: end)
        XCTAssertTrue(waitForStatus(containing: "selected"), statusText())
    }

    func testSelectionSizeShowsInTheStatusBarAndCollectivePropertiesOpen() {
        XCTAssertTrue(app.staticTexts["readme.txt"].waitForExistence(timeout: 10))
        app.typeKey("1", modifierFlags: .command)
        app.tables.firstMatch.tableRows.firstMatch.click()
        app.typeKey("a", modifierFlags: .command)
        XCTAssertTrue(waitForStatus(containing: "3 selected, 10 B"), statusText())
        app.typeKey("i", modifierFlags: .command)
        let window = app.windows["collective-properties-window"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        XCTAssertEqual(window.staticTexts["Selection"].value as? String, "3 items")
        let total = NSPredicate(format: "value BEGINSWITH '10 B'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: total, object: window.staticTexts["Total size"])], timeout: 10), .completed)
        XCTAssertEqual(window.staticTexts["Contains"].value as? String, "2 files, 1 folder")
    }

    func testViewMenuSwitchesTheViewMode() {
        XCTAssertTrue(app.staticTexts["readme.txt"].waitForExistence(timeout: 10))
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(app.tables.firstMatch.waitForExistence(timeout: 5))
        app.typeKey("3", modifierFlags: .command)
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 5))
    }

    func testEveryToolbarControlHasAnAccessibilityLabel() {
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        for button in app.toolbars.firstMatch.buttons.allElementsBoundByIndex where button.exists {
            XCTAssertFalse(button.label.isEmpty && button.title.isEmpty, "an unlabeled toolbar button: \(button.debugDescription)")
        }
    }
}
