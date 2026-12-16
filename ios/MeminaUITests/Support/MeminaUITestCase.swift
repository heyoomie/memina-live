import UIKit
import XCTest

/// Base class for memina UI tests: one launch profile and the shared waiting, scrolling and evidence helpers.
/// Every launch pins English (United States), so dates, numbers and system strings do not follow the
/// Mac's settings, and by default passes the fixed fixture clock (`-memina-fixed-now`), so sample talks,
/// quiet demo days and times of day are the same on every run date. Helpers never sleep: they wait for
/// a condition with a timeout and fail with a message when it is not met.
@MainActor
class MeminaUITestCase: XCTestCase {
    /// A Wednesday noon. Fixtures are generated as of this instant and moved onto the device's today.
    static let fixedNow = "2026-10-14T12:00:00"
    static let localeArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    static let reducedMotionArgument = "-memina-navigation-reduced-motion"

    /// Screenshots of the current test, composed into one contact sheet at the end of a Screenshots run.
    /// XCTest runs one test at a time, its setUp, body and tearDown all on the main thread.
    nonisolated(unsafe) private var sheet: [(name: String, image: UIImage)] = []

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        sheet = []
    }

    override func tearDown() {
        if Self.keepScreenshots, sheet.count > 1, let image = Self.contactSheet(sheet) {
            let attachment = XCTAttachment(image: image)
            attachment.name = "contact-sheet-\(name)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        sheet = []
        super.tearDown()
    }

    /// Open the DEBUG tools from the bottom of App settings.
    func openTestSettings(_ app: XCUIApplication) {
        let test = app.buttons["settings-test"]
        XCTAssertTrue(test.waitForExistence(timeout: 4))
        reveal(test, scrolling: app.scrollViews["more-preferences-page"])
        test.tap()
        XCTAssertTrue(app.scrollViews["settings-test-scroll"].waitForExistence(timeout: 4))
    }

    // MARK: Launch

    /// Launch arguments for one profile: the test's own flags, then reduced motion, the fixed clock and the locale.
    static func arguments(_ arguments: [String], reducedMotion: Bool = false, fixedClock: Bool = true) -> [String] {
        var result = arguments
        if reducedMotion && !result.contains(reducedMotionArgument) { result.append(reducedMotionArgument) }
        if fixedClock && !result.contains("-memina-fixed-now") { result += ["-memina-fixed-now", fixedNow] }
        return result + localeArguments
    }

    /// Launches memina with the shared profile. `ready`, when given, must appear within `timeout`.
    @discardableResult
    func launchApp(_ arguments: [String] = [], environment: [String: String] = [:], reducedMotion: Bool = false,
                   fixedClock: Bool = true, ready: ((XCUIApplication) -> XCUIElement)? = nil, timeout: TimeInterval = 8,
                   file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = Self.arguments(arguments, reducedMotion: reducedMotion, fixedClock: fixedClock)
        app.launchEnvironment.merge(environment) { _, new in new }
        app.launch()
        if let ready {
            let element = ready(app)
            XCTAssertTrue(element.waitForExistence(timeout: timeout), "The app did not show \(element) after launch",
                          file: file, line: line)
        }
        return app
    }

    // MARK: Evidence

    /// Screenshots are kept for every run of the Screenshots plan (`MEMINA_KEEP_SCREENSHOTS=1`) and otherwise
    /// only when the test fails.
    nonisolated static var keepScreenshots: Bool { ProcessInfo.processInfo.environment["MEMINA_KEEP_SCREENSHOTS"] == "1" }
    static var screenshotLifetime: XCTAttachment.Lifetime { keepScreenshots ? .keepAlways : .deleteOnSuccess }

    /// Attaches a screenshot without waiting. Wait for the state you want to record before calling it.
    func capture(_ app: XCUIApplication, _ name: String) {
        attach(app.screenshot(), name)
    }

    /// Attaches a screenshot of one element.
    func capture(element: XCUIElement, _ name: String) {
        attach(element.screenshot(), name)
    }

    func attach(_ screenshot: XCUIScreenshot, _ name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = Self.screenshotLifetime
        add(attachment)
        if Self.keepScreenshots { sheet.append((name, screenshot.image)) }
    }

    /// One labelled grid of the test's frames in capture order, so a design review compares the same
    /// frames (for example normal, 320 pt, AX3 and reduced motion) from run to run.
    nonisolated static func contactSheet(_ frames: [(name: String, image: UIImage)]) -> UIImage? {
        guard let first = frames.first?.image, first.size.width > 0 else { return nil }
        let columns = min(4, frames.count), rows = (frames.count + columns - 1) / columns
        let cell = CGSize(width: 260, height: 260 * first.size.height / first.size.width)
        let label: CGFloat = 28, gap: CGFloat = 12
        let size = CGSize(width: CGFloat(columns) * (cell.width + gap) + gap,
                          height: CGFloat(rows) * (cell.height + label + gap) + gap)
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: UIColor.white]
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor(white: 0.08, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (index, frame) in frames.enumerated() {
                let x = gap + CGFloat(index % columns) * (cell.width + gap)
                let y = gap + CGFloat(index / columns) * (cell.height + label + gap)
                let height = cell.width * frame.image.size.height / max(1, frame.image.size.width)
                frame.image.draw(in: CGRect(x: x, y: y, width: cell.width, height: min(cell.height, height)))
                (frame.name as NSString).draw(in: CGRect(x: x, y: y + cell.height + 4, width: cell.width, height: label),
                                              withAttributes: attributes)
            }
        }
    }

    // MARK: Onboarding

    // MARK: Waiting

    /// Waits until `condition` holds, polling on the main run loop. Returns false on timeout.
    @discardableResult
    func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return true
    }

    /// Waits for an NSPredicate on an element, for example `waitFor(time, "label != %@", "0 seconds")`.
    @discardableResult
    func waitFor(_ element: XCUIElement, _ format: String, _ arguments: Any..., timeout: TimeInterval = 3) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, argumentArray: arguments),
                                                    object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Waits until the element's frame stops moving, for example after a scroll or a sheet spring.
    @discardableResult
    func waitForStableFrame(_ element: XCUIElement, timeout: TimeInterval = 2) -> Bool {
        var last = element.exists ? element.frame : .null
        var stableReads = 0
        return waitUntil(timeout: timeout) {
            let frame = element.exists ? element.frame : .null
            stableReads = frame == last ? stableReads + 1 : 0
            last = frame
            return stableReads >= 3
        }
    }

    // MARK: Scrolling and tapping

    /// Scrolls `scroll` until the element is hittable and lies inside `band` (default: the scroll view's frame).
    func reveal(_ element: XCUIElement, scrolling scroll: XCUIElement, within band: ClosedRange<CGFloat>? = nil,
                attempts: Int = 8, velocity: XCUIGestureVelocity = .slow,
                file: StaticString = #filePath, line: UInt = #line) {
        func range() -> ClosedRange<CGFloat> { band ?? (scroll.frame.minY...scroll.frame.maxY) }
        func visible() -> Bool {
            element.exists && element.isHittable && element.frame.minY >= range().lowerBound
                && element.frame.maxY <= range().upperBound
        }
        for _ in 0..<attempts where !visible() {
            if element.exists && element.frame.minY < range().lowerBound { scroll.swipeDown(velocity: velocity) }
            else { scroll.swipeUp(velocity: velocity) }
        }
        XCTAssertTrue(visible(), "Could not reveal \(element) inside \(range())", file: file, line: line)
    }

    /// Drags `scroll` until the element's top edge is within `tolerance` of `y`.
    func align(_ element: XCUIElement, toY y: CGFloat, scrolling scroll: XCUIElement, tolerance: CGFloat = 16,
               attempts: Int = 10) {
        var previous: CGFloat?
        for _ in 0..<attempts {
            let top = element.frame.minY, delta = top - y
            if abs(delta) < tolerance || previous.map({ abs($0 - top) < 1 }) == true { return }
            previous = top
            let frame = scroll.frame
            let limit = frame.height * 0.35
            let distance = max(-limit, min(limit, delta))
            let x = frame.minX + 8
            let start = frame.midY + distance / 2
            let origin = XCUIApplication().coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: x, dy: start)).press(forDuration: 0.05,
                thenDragTo: origin.withOffset(CGVector(dx: x, dy: start - distance)), withVelocity: .slow,
                thenHoldForDuration: 0.2)
        }
    }

    /// Taps the element's centre. Use only where XCTest reports a visible control under the shared date
    /// header as not hittable although a real touch reaches it; the element must exist.
    func forceTap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 3), "Missing \(element)", file: file, line: line)
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    // MARK: System prompts

    /// Accepts a system permission alert if one appears within `timeout`. Returns whether one was accepted.
    @discardableResult
    func allowSystemAlert(timeout: TimeInterval = 2, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        guard alert.waitForExistence(timeout: timeout) else { return false }
        let allow = alert.buttons.matching(NSPredicate(format: "label IN %@",
            ["Allow", "Allow While Using App", "OK", "Разрешить"])).firstMatch
        XCTAssertTrue(allow.exists, "Unexpected system alert: \(alert.debugDescription)", file: file, line: line)
        if allow.exists { allow.tap() }
        return allow.exists
    }

    /// Declines the password autofill offer that iOS may show after a secure field is filled. The offer can
    /// outlive the app, so a launch may check for a leftover one with `timeout: 0`.
    func dismissAutofillOffer(timeout: TimeInterval = 1) {
        let titles = NSPredicate(format: "label IN %@", ["Not Now", "Не сейчас"])
        let autofill = XCUIApplication(bundleIdentifier: "com.apple.SafariViewService").buttons.matching(titles).firstMatch
        let inApp = XCUIApplication().buttons.matching(titles).firstMatch
        if autofill.waitForExistence(timeout: timeout) { autofill.tap() }
        else if inApp.exists { inApp.tap() }
    }

    /// Software-keyboard layout checks need the simulator's hardware keyboard to be disconnected
    /// (I/O, Keyboard, Connect Hardware Keyboard). Fails with that hint instead of a geometry error.
    @discardableResult
    func requireSoftwareKeyboard(_ app: XCUIApplication, timeout: TimeInterval = 3,
                                 file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: timeout),
                      "No software keyboard: disconnect the simulator's hardware keyboard", file: file, line: line)
        return keyboard
    }
}
