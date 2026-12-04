import XCTest

/// End-to-end flows, run against sample data in an in-memory store (see `UITestSupport` in the app).
final class ResidencyTrackerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(needsPermission: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-hasCompletedOnboarding", needsPermission ? "NO" : "YES"]
        if needsPermission {
            app.launchArguments.append("-uiTestingNeedsPermission")
        }
        app.launch()
        return app
    }

    @MainActor
    func testOnboardingExplainsAndRequestsLocationAccess() throws {
        let app = launch(needsPermission: true)

        XCTAssertTrue(app.staticTexts["Track Your Residency Days"].waitForExistence(timeout: 5))
        app.buttons["Continue"].tap()

        XCTAssertTrue(app.staticTexts["Track Your Residency Days"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Location access not set up"].exists, "Granting access should clear the warning banner")
    }

    @MainActor
    func testFillingMissingDaysClearsTheGap() throws {
        let app = launch()
        let coverageCard = app.descendants(matching: .any)["coverageCard"].firstMatch
        guard coverageCard.waitForExistence(timeout: 5) else {
            throw XCTSkip("Sample data isn't seeded in the first two weeks of January.")
        }
        XCTAssertTrue(app.staticTexts["2 days with no entry"].exists)

        coverageCard.tap()
        app.buttons["gapRow"].firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Location'")).firstMatch.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Utah")
        app.buttons["Utah"].firstMatch.tap()
        app.buttons["Add"].tap()

        // Back on Missing Days with nothing left to fill, then on the dashboard.
        XCTAssertTrue(app.buttons["gapRow"].waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Every tracked day has an entry"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testExportingThePDFOpensAPreview() throws {
        let app = launch()
        guard app.descendants(matching: .any)["coverageCard"].firstMatch.waitForExistence(timeout: 5) else {
            throw XCTSkip("Sample data isn't seeded in the first two weeks of January.")
        }

        app.buttons["Export"].tap()
        app.buttons["Export PDF"].tap()

        let preview = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'ResidencyReport'")).firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 10), "Quick Look should show the report:\n\(app.debugDescription)")
    }

    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting"]
            app.launch()
        }
    }
}
