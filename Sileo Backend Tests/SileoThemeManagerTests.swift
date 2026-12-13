import XCTest
@testable import Sileo

final class SileoThemeManagerTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "SileoThemeManagerTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        XCTAssertNotNil(defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testFirstRunUsesSystemTheme() {
        let manager = SileoThemeManager(defaults: defaults)
        XCTAssertEqual(manager.currentTheme.name, SileoThemeManager.defaultThemeName)
        XCTAssertEqual(manager.currentTheme.name, "System")
        XCTAssertEqual(manager.currentTheme.preferredUserInterfaceStyle, .system)
    }

    func testStoredThemeIsPreserved() {
        defaults.set("Sileo_Dark", forKey: "currentTheme")
        let manager = SileoThemeManager(defaults: defaults)
        XCTAssertEqual(manager.currentTheme.name, "Sileo_Dark")
    }

    func testActivatingThemeUsesInjectedDefaults() throws {
        let manager = SileoThemeManager(defaults: defaults)
        let darkTheme = try XCTUnwrap(manager.themeList.first { $0.name == "Sileo_Dark" })
        manager.activate(theme: darkTheme)
        XCTAssertEqual(defaults.string(forKey: "currentTheme"), "Sileo_Dark")
    }
}
