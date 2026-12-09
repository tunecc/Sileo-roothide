import XCTest
@testable import Sileo

final class PackageContentsTreeTests: XCTestCase {
    func testExpandedOrderGuidesAndCollapse() {
        let root = FileNode.tree(paths: ["/z", "/.", "/a/b/c", "/a/d", "/a/d", "/a"],
                                 diskPath: { "/nonexistent-fixture" + $0 })
        let rows = root.rows(collapsed: [])
        XCTAssertEqual(rows.map { $0.node.path }, ["/", "/a", "/a/b", "/a/b/c", "/a/d", "/z"])
        XCTAssertEqual(rows[3].hasFollowingSibling, [true, true, false])
        XCTAssertEqual(root.rows(collapsed: ["/a"]).map { $0.node.path }, ["/", "/a", "/z"])
        XCTAssertEqual(root.rows(collapsed: ["/"]).count, 1)
    }

    func testActualInstalledSizesAndEmptyDirectory() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base.appendingPathComponent("empty-dir"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try Data(repeating: 1, count: 4096).write(to: base.appendingPathComponent("Demo.dylib"))
        try Data().write(to: base.appendingPathComponent("zero.plist"))
        let root = FileNode.tree(paths: ["/empty-dir", "/Demo.dylib", "/zero.plist", "/missing"],
                                 diskPath: { base.path + $0 })
        let nodes = Dictionary(uniqueKeysWithValues: root.rows(collapsed: []).map { ($0.node.path, $0.node) })
        XCTAssertEqual(nodes["/Demo.dylib"]?.sizeText, ByteCountFormatter.string(fromByteCount: 4096, countStyle: .file))
        XCTAssertEqual(nodes["/zero.plist"]?.sizeText, "0 B")
        XCTAssertEqual(nodes["/missing"]?.sizeText, "—")
        XCTAssertTrue(try XCTUnwrap(nodes["/empty-dir"]).isDirectory)
        XCTAssertNil(nodes["/empty-dir"]?.sizeText)
        XCTAssertNil(root.sizeText)
    }
}

private final class FixtureContentsController: InstalledContentsViewController {
    var fixture: FileNode!
    override func readContents() throws -> FileNode { fixture }
}

extension PackageContentsTreeTests {
    @MainActor
    func testVisibleTreeSizesAndDirectoryToggle() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let directory = "/Library/MobileSubstrate/DynamicLibraries"
        try FileManager.default.createDirectory(atPath: base.path + directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let library = directory + "/Example.dylib"
        let plist = directory + "/Example.plist"
        try Data(repeating: 0, count: 2_400_000).write(to: base.appendingPathComponent(library))
        try Data(repeating: 0, count: 386).write(to: base.appendingPathComponent(plist))
        let controller = FixtureContentsController(nibName: "InstalledContentsViewController", bundle: Bundle(for: InstalledContentsViewController.self))
        controller.fixture = FileNode.tree(paths: [library, plist], diskPath: { base.path + $0 })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let previous = scene.windows.first { $0.isKeyWindow }
        defer { window.isHidden = true; previous?.makeKey() }
        window.rootViewController = UINavigationController(rootViewController: controller)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        let table = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? UITableView }.first)
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in table.numberOfRows(inSection: 0) == 6 }, object: nil)
        wait(for: [loaded], timeout: 5)
        table.layoutIfNeeded()
        let folder = IndexPath(row: 3, section: 0)
        let file = IndexPath(row: 4, section: 0)
        let folderCell = try XCTUnwrap(table.cellForRow(at: folder))
        XCTAssertTrue(folderCell.accessibilityValue?.isEmpty ?? true)
        let cell = try XCTUnwrap(table.cellForRow(at: file) as? InstalledContentsTableViewCell)
        XCTAssertEqual(cell.accessibilityLabel, library)
        XCTAssertEqual(cell.accessibilityValue, ByteCountFormatter.string(fromByteCount: 2_400_000, countStyle: .file))
        XCTAssertEqual(table.cellForRow(at: IndexPath(row: 5, section: 0))?.accessibilityValue, "386 B")
        let themeManager = SileoThemeManager.shared
        let originalTheme = themeManager.currentTheme
        defer {
            themeManager.currentTheme = originalTheme
            NotificationCenter.default.post(name: SileoThemeManager.sileoChangedThemeNotification, object: nil)
        }
        for style in [UIUserInterfaceStyle.light, .dark] {
            let themeName = style == .dark ? "Sileo_Dark" : "Sileo_Light"
            themeManager.currentTheme = try XCTUnwrap(themeManager.themeList.first { $0.name == themeName })
            NotificationCenter.default.post(name: SileoThemeManager.sileoChangedThemeNotification, object: nil)
            window.overrideUserInterfaceStyle = style
            window.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = style == .light ? "Package contents light" : "Package contents dark"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        controller.tableView(table, didSelectRowAt: folder)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 4)
        controller.tableView(table, didSelectRowAt: folder)
        XCTAssertEqual(table.numberOfRows(inSection: 0), 6)
    }
}
