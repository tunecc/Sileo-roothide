import XCTest
import Network
import UIKit
@testable import Sileo

final class PackageArchiveExportTests: XCTestCase {
    func testVerifiedDownloadKeepsOriginalBytesAndIsRemovedWhenReleased() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bytes = Data("original archive".utf8)
        try bytes.write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let package = Package(package: "com.example.Widget", version: "1.2")
        package.architecture = "iphoneos-arm64"
        package.rawControl["sha256"] = try XCTUnwrap(source.hash(ofType: .sha256))
        let manager = DownloadManager()
        var file: ExportedPackageArchive? = try manager.prepareArchiveForSharing(package, downloadedFile: source)
        let url = try XCTUnwrap(file?.url)
        XCTAssertEqual(url.lastPathComponent, "com.example.Widget_1.2_iphoneos-arm64.deb")
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        file = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(manager.operationCount(), 0)
        package.rawControl["sha256"] = "wrong"
        try bytes.write(to: source)
        XCTAssertThrowsError(try manager.prepareArchiveForSharing(package, downloadedFile: source))
        package.rawControl.removeValue(forKey: "sha256")
        try bytes.write(to: source)
        XCTAssertThrowsError(try manager.prepareArchiveForSharing(package, downloadedFile: source))
    }
}

private final class DeferredProvider: NSObject, DownloadOverrideProviding {
    var respond: ((String?, URL?) -> Void)?
    var hashableObject: AnyHashable { self }

    func downloadURL(for package: Package, from repo: Repo, requiresAuthorization: Bool, completionHandler: @escaping (String?, URL?) -> Void) -> Bool {
        respond = completionHandler
        return true
    }
}

extension PackageArchiveExportTests {
    func testAuthorizationAndRepositoryResolution() throws {
        let repo = Repo()
        repo.rawURL = "http://127.0.0.1:1/repo/"
        let package = Package(package: "fixture", version: "1")
        package.filename = "pool/fixture.deb"
        let manager = DownloadManager()
        manager.resolveArchiveExportURL(package: package, repo: repo) {
            XCTAssertEqual(try? $0.get().absoluteString, "http://127.0.0.1:1/repo/pool/fixture.deb")
        }
        package.filename = "pool/fixture#2.deb"
        manager.resolveArchiveExportURL(package: package, repo: repo) {
            XCTAssertEqual(try? $0.get().absoluteString, "http://127.0.0.1:1/repo/pool/fixture%232.deb")
        }
        let unavailable = expectation(description: "A cold paid source cannot fall back to its public filename")
        package.commercial = true
        manager.resolveArchiveExportURL(package: package, repo: repo) {
            XCTAssertNil(try? $0.get(), "A paid package requires the repository's authorization URL")
            unavailable.fulfill()
        }
        wait(for: [unavailable], timeout: 15)
        let provider = DeferredProvider()
        manager.register(downloadOverrideProvider: provider, repo: repo)
        let authorized = expectation(description: "Use the provider URL")
        let signed = URL(string: "https://example.invalid/authorized.deb")!
        manager.resolveArchiveExportURL(package: package, repo: repo) {
            XCTAssertEqual(try? $0.get(), signed)
            authorized.fulfill()
        }
        try XCTUnwrap(provider.respond)(nil, signed)
        let denied = expectation(description: "Propagate authorization refusal")
        manager.resolveArchiveExportURL(package: package, repo: repo) { result in
            guard case .failure(let error) = result else { XCTFail("Unexpected fallback"); return }
            XCTAssertEqual(error.localizedDescription, "Access denied")
            denied.fulfill()
        }
        try XCTUnwrap(provider.respond)("Access denied", nil)
        wait(for: [authorized, denied], timeout: 2)
    }

    func testCancelWhileAuthorizationIsPendingSuppressesCompletion() throws {
        let manager = DownloadManager()
        let provider = DeferredProvider()
        let repo = Repo()
        repo.rawURL = "https://example.invalid/"
        manager.register(downloadOverrideProvider: provider, repo: repo)
        let package = Package(package: "fixture", version: "1")
        package.filename = "fixture.deb"
        let request = PackageArchiveExport()
        let delivered = expectation(description: "Cancelled request stays silent")
        delivered.isInverted = true
        request.download(package: package, repo: repo, manager: manager, progress: { _ in XCTFail("Unexpected transfer") }) { _ in delivered.fulfill() }
        request.cancel()
        try XCTUnwrap(provider.respond)("Late authorization response", nil)
        wait(for: [delivered], timeout: 0.2)
        XCTAssertEqual(manager.operationCount(), 0)
    }

    @MainActor
    func testDetailMenuKeepsVersionOptionsAndRestrictsExport() throws {
        let repo = try XCTUnwrap(RepoManager.shared.activeRepoList().first)
        let package = Package(package: "fixture.uninstalled.export", version: "2.0")
        package.sourceFile = repo.rawEntry
        package.filename = "pool/fixture.deb"
        let button = PackageQueueButton()
        button.package = package
        XCTAssertFalse(button.canDownloadArchive(package))
        button.downloadArchive = { _, _ in XCTFail("Preparing a menu cannot start a download") }
        XCTAssertTrue(button.canDownloadArchive(package))
        let old = Package(package: package.package, version: "1.0")
        let download = String(localizationKey: "Download Package")
        for versions in [[], [package], [package, old]] {
            let sheet = try XCTUnwrap(button.versionMenu(package: package, versions: versions, canExport: true))
            XCTAssertEqual(sheet.actions.dropLast().compactMap { $0.title }, [download] + versions.map { $0.version })
        }
        let normal = try XCTUnwrap(button.versionMenu(package: package, versions: [package], canExport: false))
        XCTAssertFalse(normal.actions.contains { $0.title == download })
        package.commercial = true
        XCTAssertFalse(button.canDownloadArchive(package))
        button.paymentInfo = PaymentPackageInfo(price: "1", purchased: true, available: true)
        XCTAssertTrue(button.canDownloadArchive(package))
        if let installed = PackageListManager.shared.installedPackages.keys.first {
            package.package = installed
            XCTAssertTrue(button.canDownloadArchive(package))
        }
        package.local_deb = "/tmp/imported.deb"
        XCTAssertFalse(button.canDownloadArchive(package))
    }

    @MainActor
    func testInstalledDetailResolvesDistinctDownloadVersions() throws {
        let repo = try XCTUnwrap(RepoManager.shared.activeRepoList().first)
        let installed = Package(package: "fixture.installed.export", version: "0.8")
        installed.fromStatusFile = true
        let button = PackageQueueButton()
        button.package = installed
        var downloaded: Package?
        button.downloadArchive = { package, _ in downloaded = package }
        func archive(_ version: String) -> Package {
            let package = Package(package: installed.package, version: version)
            package.sourceFile = repo.rawEntry
            package.filename = "pool/fixture-" + version + ".deb"
            return package
        }
        let old = archive("1.9"), latest = archive("1.10")
        let versions = button.archiveVersions(for: installed, candidates: [old, latest, archive("1.9"), installed])
        XCTAssertEqual(versions.map { $0.version }, ["1.10", "1.9"])
        let menu = try XCTUnwrap(button.chooseArchiveVersion(versions))
        XCTAssertEqual(menu.actions.dropLast().map { $0.title }, ["1.10", "1.9"])
        XCTAssertNil(downloaded)
        XCTAssertNil(button.chooseArchiveVersion([]))
        XCTAssertNil(downloaded)
        let single = button.archiveVersions(for: installed, candidates: [latest, archive("1.10")])
        XCTAssertNil(button.chooseArchiveVersion(single))
        XCTAssertTrue(downloaded === latest)
    }

    @MainActor
    func testDetailDownloadPresentsSystemFileSharingAndReportsHTTPFailure() throws {
        let repo = try XCTUnwrap(RepoManager.shared.activeRepoList().first)
        let serverQueue = DispatchQueue(label: "archive-export.fixture")
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: params)
        defer { server.cancel() }
        let listening = expectation(description: "HTTP fixture listening")
        server.stateUpdateHandler = { if case .ready = $0 { listening.fulfill() } }
        let bytes = Data("original repository archive".utf8)
        server.newConnectionHandler = { connection in
            connection.start(queue: serverQueue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                let missing = data.flatMap { String(data: $0, encoding: .utf8) }?.hasPrefix("GET /missing") == true
                let status = missing ? "404 Not Found" : "200 OK"
                let header = Data("HTTP/1.1 \(status)\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n".utf8)
                connection.send(content: header + bytes, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        server.start(queue: serverQueue)
        wait(for: [listening], timeout: 5)
        let port = try XCTUnwrap(server.port)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try bytes.write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let package = Package(package: "fixture.original", version: "1.2")
        package.sourceFile = repo.rawEntry
        package.architecture = "iphoneos-arm64"
        package.rawControl["sha256"] = try XCTUnwrap(source.hash(ofType: .sha256))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let previous = scene.windows.first { $0.isKeyWindow }
        defer { window.isHidden = true; previous?.makeKey() }
        let controller = PackageViewController(nibName: "PackageViewController", bundle: Bundle(for: PackageViewController.self))
        let installed = Package(package: package.package, version: "0.8")
        installed.fromStatusFile = true
        controller.package = installed
        let nav = UINavigationController(rootViewController: controller)
        window.rootViewController = nav
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        func findButton(_ view: UIView) -> PackageQueueButton? {
            if let button = view as? PackageQueueButton { return button }
            return view.subviews.compactMap(findButton).first
        }
        let button = try XCTUnwrap(findButton(controller.view))
        let initialCount = DownloadManager.shared.operationCount()
        for path in ["missing.deb", "fixture.deb"] {
            package.filename = "http://127.0.0.1:\(port.rawValue)/\(path)"
            let export = try XCTUnwrap(button.downloadArchive)
            export(package, button)
            let predicate = NSPredicate { _, _ in
                if path == "missing.deb" { return (controller.presentedViewController as? UIAlertController)?.message?.contains("404") == true }
                return controller.presentedViewController is UIActivityViewController
            }
            let presented = XCTNSPredicateExpectation(predicate: predicate, object: nil)
            wait(for: [presented], timeout: 12)
            XCTAssertEqual(DownloadManager.shared.operationCount(), initialCount)
            if UIDevice.current.userInterfaceIdiom == .pad, path == "fixture.deb" {
                let popover = try XCTUnwrap(controller.presentedViewController?.popoverPresentationController)
                XCTAssertTrue(popover.barButtonItem != nil || popover.sourceView != nil)
            }
            let dismissed = expectation(description: "Dismiss result")
            controller.dismiss(animated: false) { dismissed.fulfill() }
            wait(for: [dismissed], timeout: 3)
        }
    }
}
