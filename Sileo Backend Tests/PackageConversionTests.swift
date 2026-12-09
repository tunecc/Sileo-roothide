import XCTest
@testable import Sileo

final class PackageConversionTests: XCTestCase {
    func testAutomaticMode() {
        XCTAssertEqual(PackageConversionMode.choices(for: .rootless, hasMatchingPatch: false), [.compatibility, .direct])
        XCTAssertEqual(PackageConversionMode.choices(for: .rootful, hasMatchingPatch: true), [.direct])
        XCTAssertEqual(PackageConversionMode.choices(for: .roothide, hasMatchingPatch: true), [])
        XCTAssertEqual(PackageConversionMode.choices(for: nil, hasMatchingPatch: true), [])
    }

    func testDynamicPatchIsOptionalAndVersionSpecific() {
        XCTAssertEqual(PackageConversionMode.choices(for: .rootless, hasMatchingPatch: true), [.compatibility, .direct, .dynamic])
        XCTAssertEqual(PackageConversionMode.dynamic.outputVersion(for: "1:2.3-4"), "1:2.3-4~roothide")
        XCTAssertEqual(PackageConversionMode.compatibility.outputVersion(for: "1:2.3-4"), "1:2.3-4")
    }

    func testWorkspaceCopiesSourceAndSeparatesConcurrentJobs() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("original.deb")
        let original = Data([1, 2, 3])
        try original.write(to: source)
        let first = try PackageConversionWorkspace(copying: source, under: root)
        let second = try PackageConversionWorkspace(copying: source, under: root)
        XCTAssertNotEqual(first.output, second.output)
        try FileManager.default.removeItem(at: first.input)
        try first.remove()
        XCTAssertEqual(try Data(contentsOf: source), original)
        XCTAssertEqual(try Data(contentsOf: second.input), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: second.output.path))
        try second.remove()
    }

    func testFailedImportCleansUpJobDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertThrowsError(try PackageConversionWorkspace(copying: root.appendingPathComponent("missing.deb"), under: root))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }
}

#if canImport(UIKit)
import UIKit

extension PackageConversionTests {
    @MainActor
    func testConversionCardReplacesRetryActionsWithCurrentStage() {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        let package = Package(package: "test.conversion", version: "1.0")
        let card = ConversionStatusCard(package: package, host: host)
        let log = String(repeating: "preparing package\n", count: 200) + "signing failed"
        card.displayFailure(stage: "Conversion failed", detail: log)
        let details = card.arrangedSubviews.compactMap { $0 as? UITextView }.first
        XCTAssertEqual(details?.text, log)
        XCTAssertEqual(details?.isHidden, false)
        card.display("Retry available", working: false)
        XCTAssertEqual(details?.isHidden, true)
        var retries = 0
        card.action("Retry") { retries += 1 }
        let actions = card.arrangedSubviews.last as? UIStackView
        (actions?.arrangedSubviews.first as? UIButton)?.sendActions(for: .touchUpInside)
        XCTAssertEqual(retries, 1)
        card.display("Checking converted package…", working: true)
        XCTAssertTrue(actions?.arrangedSubviews.isEmpty == true)
        host.layoutIfNeeded()
        XCTAssertGreaterThan(card.bounds.height, 0)
        XCTAssertGreaterThan(card.bounds.width, 0)
    }
}
#endif
