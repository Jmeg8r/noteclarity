import XCTest
@testable import NoteClarity

/// In its own file, because check-red.sh of 2026-12-30-reopen-own-file compiles
/// SessionReopenTests.swift against code that does not have these names.
final class StartupMessageTests: XCTestCase {
    private let app = AppState.shared
    private var isShown: Bool { app.toasts.contains { $0.text == "from startup" } }

    /// The session is restored before there is a window to show a message in.
    func testAMessageFromBeforeTheWindowWaitsForIt() throws {
        let seconds = app.toastSeconds, hadAppeared = app.mainWindowHasAppeared
        defer {
            app.toastSeconds = seconds
            app.mainWindowHasAppeared = hadAppeared
        }
        app.toastSeconds = 0.05
        app.mainWindowHasAppeared = false
        app.showToast("from startup")
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))   // ten times as long as it is shown
        XCTAssertTrue(isShown, "it is still there when the window appears")
        app.mainWindowAppeared()
        XCTAssertTrue(isShown, "it does not go away at once")
        let deadline = Date().addingTimeInterval(10)
        while isShown, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertFalse(isShown, "it goes away after that")
    }
}
