import XCTest

/// Screenshots for the stage 8 acceptance (spec §1.3 item 5, section 11): app screens and widgets
/// in light and dark theme on iOS 26 and iOS 18 simulators. Compared with designs/native-ui.html.
///
/// The app launches in demo mode (App/Demo/DemoMode.swift): example schedules and the clock
/// at "Mon Dec 14, 11:13" — lesson 3 is in progress, replaced with Chemistry; there is a cancelled and an added lesson.
/// PNGs are written to `SCREENSHOT_DIR` (CI passes it as `TEST_RUNNER_SCREENSHOT_DIR`)
/// and attached to the test results.
class ScreenshotTestCase: XCTestCase {
    static let demoMoment = "2026-12-14T11:13"

    private var outputDirectory: URL? {
        ProcessInfo.processInfo.environment["SCREENSHOT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private var prefix: String {
        ProcessInfo.processInfo.environment["SCREENSHOT_PREFIX"] ?? "ios"
    }

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    @discardableResult
    func launchDemo(screen: String, theme: String, language: String = "ru", widgetDay: Int = 0) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ZvonokDemo", Self.demoMoment,
            "-ZvonokDemoTheme", theme,
            "-ZvonokDemoScreen", screen,
            "-ZvonokDemoWidgetDay", "\(widgetDay)",
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", language == "ru" ? "ru_RU" : "en_US",
        ]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        // Let the list and the glass finish drawing.
        Thread.sleep(forTimeInterval: 2.5)
        return app
    }

    func snap(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let directory = outputDirectory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: directory.appendingPathComponent("\(prefix)-\(name).png"))
        }
    }

    /// The accessibility tree — to see from the artifacts where the automation failed.
    func dump(_ app: XCUIApplication, _ name: String) {
        let text = app.debugDescription
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let directory = outputDirectory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? text.write(to: directory.appendingPathComponent("\(prefix)-\(name).txt"), atomically: true, encoding: .utf8)
        }
    }
}

final class AppScreenshotTests: ScreenshotTestCase {
    /// Today, Week, Editor, Settings in light and dark theme.
    func testAppScreens() {
        for theme in ["light", "dark"] {
            for screen in ["today", "week", "editor", "settings"] {
                let app = launchDemo(screen: screen, theme: theme)
                snap("app-\(theme)-\(screen)")
                if screen == "today" {
                    // Below: the action buttons (glass on iOS 26) and the minimized tab bar.
                    app.swipeUp()
                    Thread.sleep(forTimeInterval: 1.5)
                    snap("app-\(theme)-today-scrolled")
                }
                app.terminate()
            }
        }
    }

    /// Widgets by the same code as on the home screen: S/M/L, lock screen, the Live Activity banner.
    func testWidgetPreviews() {
        for theme in ["light", "dark"] {
            let app = launchDemo(screen: "widgets", theme: theme)
            snap("widgets-\(theme)-1")
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            snap("widgets-\(theme)-2")
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            snap("widgets-\(theme)-3")
            app.terminate()
        }
    }

    /// The large widget on another day (‹ › buttons, iOS 17+): "Tuesday, Dec 15" and the full list.
    func testWidgetDayView() {
        for (theme, language) in [("dark", "ru"), ("light", "en")] {
            let app = launchDemo(screen: "widgets", theme: theme, language: language, widgetDay: 1)
            snap("widgets-day-\(theme)-\(language)")
            app.terminate()
        }
    }
}

/// Real widgets on the home screen via SpringBoard (best effort): add S/M/L,
/// shoot them as usual and, where the system allows, in the Tinted / Clear modes.
/// SpringBoard automation is fragile and differs between iOS versions, so on failure
/// the test is skipped (doesn't fail CI) and attaches the accessibility tree for analysis.
final class HomeScreenScreenshotTests: ScreenshotTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    func testHomeScreenWidgets() throws {
        let environment = ProcessInfo.processInfo.environment
        let theme = environment["HOME_THEME"] ?? "light"
        // Demo mode data and clock are in the App Group; the widgets will read them.
        launchDemo(screen: "today", theme: "auto").terminate()

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.5)

        if environment["HOME_SKIP_ADD"] == "1" {
            // Widgets were already added by the previous run: restore the normal home screen look.
            let restored = try setHomeScreenStyle("Default")
            if !restored {
                _ = try setHomeScreenStyle("Automatic")
            }
        } else {
            for size in 0..<3 {
                try addWidget(sizeIndex: size)
            }
            tapDone()
        }
        // A widget is not drawn at once: without a pause the shot shows a placeholder.
        Thread.sleep(forTimeInterval: 8)
        snap("home-\(theme)-default")

        for style in ["Tinted", "Clear"] {
            if try setHomeScreenStyle(style) {
                snap("home-\(theme)-\(style.lowercased())")
            }
        }
    }

    // MARK: - Steps

    private func enterEditMode() throws {
        if springboard.buttons["Done"].exists { return }
        // A long press on an empty spot of the page.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 1.5)
        Thread.sleep(forTimeInterval: 1)
        guard springboard.buttons["Done"].waitForExistence(timeout: 5) else {
            dump(springboard, "springboard-no-edit-mode")
            throw XCTSkip("SpringBoard: не вошли в режим правки")
        }
    }

    private func addWidget(sizeIndex: Int) throws {
        try enterEditMode()
        if springboard.buttons["Edit"].exists {
            springboard.buttons["Edit"].tap()
            Thread.sleep(forTimeInterval: 1)
        }
        let add = springboard.buttons["Add Widget"].exists ? springboard.buttons["Add Widget"] : springboard.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Add Widget'")).firstMatch
        guard add.waitForExistence(timeout: 5) else {
            dump(springboard, "springboard-no-add-widget")
            throw XCTSkip("SpringBoard: нет «Add Widget»")
        }
        add.tap()
        Thread.sleep(forTimeInterval: 2)

        // The gallery search field ("Search Widgets"), not the "App Library" search on the home screen.
        let search = springboard.searchFields.matching(NSPredicate(format: "label CONTAINS 'Widgets' OR placeholderValue CONTAINS 'Widgets'")).firstMatch
        if search.waitForExistence(timeout: 5) {
            search.tap()
            search.typeText("Bell")
            Thread.sleep(forTimeInterval: 2)
        }
        // In the gallery the app is a list row (Cell 'Bell'); the icon with the same name on the home screen won't do.
        let appEntry = springboard.cells["Bell"].exists ? springboard.cells["Bell"] : springboard.cells.matching(NSPredicate(format: "label BEGINSWITH 'Bell'")).firstMatch
        guard appEntry.waitForExistence(timeout: 5) else {
            dump(springboard, "springboard-no-app-in-gallery")
            throw XCTSkip("SpringBoard: приложения нет в галерее виджетов")
        }
        appEntry.tap()
        Thread.sleep(forTimeInterval: 2)
        // Sizes are pages with previews ("Bell, Schedule", value Small / Medium / Large).
        for _ in 0..<sizeIndex {
            let preview = springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bell, '")).firstMatch
            if preview.exists {
                preview.swipeLeft()
            } else {
                springboard.swipeLeft()
            }
            Thread.sleep(forTimeInterval: 1)
        }
        // On iOS 26 the button's label is " Add Widget" (with an icon in front).
        let confirm = springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).allElementsBoundByIndex.last
        guard let confirm, confirm.exists else {
            dump(springboard, "springboard-no-add-button-\(sizeIndex)")
            throw XCTSkip("SpringBoard: нет кнопки добавления виджета")
        }
        confirm.tap()
        Thread.sleep(forTimeInterval: 2)
    }

    private func tapDone() {
        let done = springboard.buttons["Done"]
        if done.exists {
            done.tap()
        } else {
            XCUIDevice.shared.press(.home)
        }
        Thread.sleep(forTimeInterval: 1)
    }

    /// "Edit → Customize → Tinted / Clear" (iOS 18 / 26).
    private func setHomeScreenStyle(_ style: String) throws -> Bool {
        try enterEditMode()
        if springboard.buttons["Edit"].exists {
            springboard.buttons["Edit"].tap()
            Thread.sleep(forTimeInterval: 1)
        }
        let customize = springboard.buttons["Customize"]
        guard customize.waitForExistence(timeout: 5) else {
            dump(springboard, "springboard-no-customize")
            tapDone()
            return false
        }
        customize.tap()
        Thread.sleep(forTimeInterval: 2)
        let option = springboard.buttons.matching(NSPredicate(format: "label ==[c] %@", style)).firstMatch
        guard option.waitForExistence(timeout: 5) else {
            dump(springboard, "springboard-no-style-\(style.lowercased())")
            tapDone()
            return false
        }
        option.tap()
        Thread.sleep(forTimeInterval: 2)
        // Close the customization panel: tap a free spot above it.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        Thread.sleep(forTimeInterval: 1)
        tapDone()
        Thread.sleep(forTimeInterval: 2)
        return true
    }
}
