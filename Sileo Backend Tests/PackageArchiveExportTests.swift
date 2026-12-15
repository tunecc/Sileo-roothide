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
    func testDetailLongPressGroupsEligibleActionsWithoutStartingTransactions() throws {
        let repo = try XCTUnwrap(RepoManager.shared.activeRepoList().first)
        let package = Package(package: "fixture.detail.actions", version: "1.0")
        package.filename = "pool/menu.deb"
        package.sourceFile = repo.rawEntry
        let button = PackageQueueButton()
        button.package = package
        button.downloadArchive = { _, _ in XCTFail("Opening the menu must not download") }
        button.enableDetailMenu { nil }
        XCTAssertNotNil(button.menu)
        XCTAssertFalse(button.showsMenuAsPrimaryAction)
        let translation = UIMenu(title: "Translation fixture", children: [])
        func titles() -> [String] {
            button.detailActions(for: package, translation: translation)
                .compactMap { $0 as? UIMenu }.flatMap { $0.children.map(\.title) }
        }
        XCTAssertTrue(titles().contains("Translation fixture"))
        XCTAssertTrue(titles().contains(String(localizationKey: "View Package Info")))
        XCTAssertTrue(titles().contains(String(localizationKey: "Download Package")))
        XCTAssertFalse(titles().contains(String(localizationKey: "Package_Uninstall_Action")))
        package.commercial = true
        XCTAssertFalse(titles().contains(String(localizationKey: "Download Package")))
    }

    @MainActor
    func testNewsLongPressMenuOffersArchiveDownloadOnlyWhenAvailable() throws {
        let repo = try XCTUnwrap(RepoManager.shared.activeRepoList().first)
        let downloadable = Package(package: "fixture.news.export", version: "2.0")
        downloadable.sourceFile = repo.rawEntry
        downloadable.filename = "pool/fixture.deb"
        let unavailable = Package(package: "fixture.news.no-archive", version: "1.0")

        let presenter = UIViewController()
        let download = PackageArchiveDownload()

        func menuTitles(for package: Package) throws -> [String] {
            let controller = PackageViewController(nibName: "PackageViewController",
                                                   bundle: Bundle(for: PackageViewController.self))
            controller.package = package
            return NewsViewController.packageMenuItems(for: controller, presenter: presenter,
                                                       download: download, anchor: { nil }).map(\.title)
        }

        let downloadTitle = String(localizationKey: "Download Package")
        XCTAssertTrue(try menuTitles(for: downloadable).contains(downloadTitle))
        XCTAssertFalse(try menuTitles(for: unavailable).contains(downloadTitle))
    }

    @MainActor
    func testTranslationLanguageMenuShowsSelection() {
        let controller = DetailTranslationController()
        let sourceMenu = controller.languageMenu(source: true)
        XCTAssertEqual(sourceMenu.subtitle, String(localizationKey: "Detect Language"))
        XCTAssertEqual((sourceMenu.children.first as? UIAction)?.state, .on)
        let target = SystemTranslator.preferredTarget
        XCTAssertEqual(controller.languageMenu(source: false).subtitle,
                       Locale.current.localizedString(forIdentifier: target.identifier) ?? target.identifier)
        let offered = ["zh_TW", "zh_CN", "en_US"].map(Locale.init(identifier:))
        let simplified = controller.languageOptions(offered, source: false, chosen: Locale(identifier: "zh-Hans"))
        XCTAssertEqual(simplified.filter { $0.state == .on }.map(\.title),
                       [Locale.current.localizedString(forIdentifier: "zh_CN") ?? "zh_CN"])
        let traditional = controller.languageOptions(offered, source: true, chosen: Locale(identifier: "zh-Hant"))
        XCTAssertEqual(traditional.filter { $0.state == .on }.map(\.title),
                       [Locale.current.localizedString(forIdentifier: "zh_TW") ?? "zh_TW"])
        XCTAssertTrue(controller.languageOptions(offered, source: true, chosen: nil).allSatisfy { $0.state == .off })
    }

    @MainActor
    func testTargetLanguagePersistsAcrossPackageControllers() throws {
        let suite = UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        let controller = DetailTranslationController(defaults: settings)
        let host = UIViewController()
        controller.host = host
        let french = Locale(identifier: "fr_FR")
        let action = try XCTUnwrap(controller.languageOptions([french], source: false, chosen: nil).first)
        UIButton(primaryAction: action).sendActions(for: .primaryActionTriggered)
        let reopened = DetailTranslationController(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        reopened.replaceSource(["class": "DepictionLabelView", "text": "Bonjour"], package: Package(package: "other", version: "1"))
        XCTAssertEqual(reopened.languageMenu(source: false).subtitle,
                       Locale.current.localizedString(forIdentifier: french.identifier) ?? french.identifier)
        XCTAssertEqual(reopened.languageMenu(source: true).subtitle, String(localizationKey: "Detect Language"))
    }

    @MainActor
    func testLongPressSettingsRowOpensProviderChooserAndPersistsSelection() throws {
        let settings = SettingsViewController(style: .grouped)
        let nav = UINavigationController(rootViewController: settings)
        let table = UITableView()
        settings.tableView(table, didSelectRowAt: IndexPath(row: 14, section: 2))
        let chooser = try XCTUnwrap(nav.topViewController as? DetailLongPressSettingsController,
                                    "The long-press translation row must open its provider chooser")

        let previous = UserDefaults.standard.string(forKey: "DetailLongPressProvider")
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: "DetailLongPressProvider")
            } else {
                UserDefaults.standard.removeObject(forKey: "DetailLongPressProvider")
            }
        }
        chooser.tableView(table, didSelectRowAt: IndexPath(row: 1, section: 0))
        XCTAssertEqual(DetailLongPressProvider.current(), .sileo)
        chooser.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(DetailLongPressProvider.current(), .external)

        let other = SettingsViewController(style: .grouped)
        let otherNav = UINavigationController(rootViewController: other)
        other.tableView(table, didSelectRowAt: IndexPath(row: 13, section: 2))
        XCTAssertTrue(otherNav.topViewController === other,
                      "The update notifications switch row must not open the translation chooser")
    }

    @available(iOS 15, *)
    @MainActor
    func testLongPressProviderSwitchKeepsExternalGesture() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = DetailTranslationController(defaults: defaults)
        let body = UIView()
        let external = UILongPressGestureRecognizer()
        body.addGestureRecognizer(external)
        controller.updateLongPress(on: body)
        XCTAssertEqual(body.gestureRecognizers, [external])
        DetailLongPressProvider.sileo.save(in: defaults)
        XCTAssertEqual(DetailLongPressProvider.current(in: try XCTUnwrap(UserDefaults(suiteName: suite))), .sileo)
        controller.updateLongPress(on: body)
        controller.updateLongPress(on: body)
        XCTAssertEqual(body.gestureRecognizers?.count, 2)
        DetailLongPressProvider.external.save(in: defaults)
        controller.updateLongPress(on: body)
        XCTAssertEqual(body.gestureRecognizers, [external])
        XCTAssertTrue(external.isEnabled)
    }

    func testDetailSizeDistinguishesArchiveAndInstalledBytes() throws {
        let package = Package(package: "fixture.detail-size", version: "1")
        XCTAssertEqual(package.detailSize(repositories: []), .unknown)
        package.installedSize = 5
        package.size = "invalid"
        XCTAssertEqual(package.detailSize(repositories: []), .installed(5120))
        package.size = "1023"
        XCTAssertEqual(package.detailSize(repositories: []), .archive(1023))

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(repeating: 0, count: 113).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        package.local_deb = url.path
        XCTAssertEqual(package.detailSize(repositories: []), .archive(113))
    }

    func testDetailSizeOnlyUsesMatchingInstalledBuild() {
        let installed = Package(package: "fixture.sizes", version: "1")
        installed.fromStatusFile = true
        installed.architecture = "all"
        installed.installedSize = 2
        let candidate = Package(package: installed.package, version: "2")
        candidate.architecture = "all"
        candidate.size = "130"
        let repo = Repo()
        repo.packageDict = ["all": [installed.package: ["2": candidate]]]
        XCTAssertEqual(installed.detailSize(repositories: [repo]), .installed(2048))
        candidate.version = "1"
        repo.packageDict = ["all": [installed.package: ["1": candidate]]]
        XCTAssertEqual(installed.detailSize(repositories: [repo]), .archive(130))
        installed.architecture = "other"
        XCTAssertEqual(installed.detailSize(repositories: [repo]), .installed(2048))
    }

    @MainActor
    func testDetailMarkdownKeepsOriginalTouchSurfaceAndLinkDestination() throws {
        let host = PackageViewController()
        let url = "https://example.org/details"
        let view = try XCTUnwrap(DepictionMarkdownView(dictionary: ["markdown": "[Read](\(url))"],
                                                       viewController: host, tintColor: .blue, isActionable: false))
        XCTAssertFalse(view.textView.subviews.contains { $0 is UITextView })
        XCTAssertFalse(view.textView.renderView.isHidden)
        let text = try XCTUnwrap(view.textView.renderView.attributedText)
        XCTAssertTrue(text.string.contains("Read"))
        let target = text.attribute(.link, at: 0, effectiveRange: nil)
        XCTAssertEqual((target as? URL)?.absoluteString ?? target as? String, url)
    }

    @MainActor
    func testBilingualHeadingReservesHeightForBothLanguages() throws {
        let owner = UIViewController()
        func height(_ title: String) throws -> CGFloat {
            let view = try XCTUnwrap(DepictionHeaderView(dictionary: ["title": title], viewController: owner,
                                                         tintColor: .blue, isActionable: false))
            return view.depictionHeight(width: 280)
        }
        XCTAssertGreaterThan(try height("Overview\n概览"), try height("Overview"))
    }

    @MainActor
    func testArchiveVersionsKeepTheSameVersionFromDifferentSources() throws {
        let repos = RepoManager.shared.activeRepoList()
        let first = try XCTUnwrap(repos.first)
        let second = try XCTUnwrap(repos.first { $0.rawEntry != first.rawEntry })
        func build(_ repo: Repo, _ version: String) -> Package {
            let package = Package(package: "fixture.cross-source", version: version)
            package.sourceFile = repo.rawEntry
            package.filename = "pool/fixture.deb"
            return package
        }
        let displayed = build(second, "2.0")
        let other = build(first, "2.0")
        let button = PackageQueueButton()
        button.package = displayed
        button.downloadArchive = { _, _ in XCTFail("Collecting versions cannot download") }
        let versions = button.archiveVersions(for: displayed, candidates: [other, displayed, build(first, "1.9"), other])
        XCTAssertEqual(versions.sections.count, 2)
        XCTAssertEqual(versions.sections.flatMap(\.packages).count, 3)
        XCTAssertTrue(versions.sections.first?.packages.first === displayed)
        XCTAssertTrue(versions.sections.flatMap(\.packages).contains { $0 === other })
        XCTAssertNil(versions.singleVersion)
        let sheet = try XCTUnwrap(button.chooseArchiveVersion(versions))
        let picker = try XCTUnwrap(sheet.topViewController as? PackageVersionPicker)
        if #available(iOS 16, *) {
            XCTAssertEqual(sheet.sheetPresentationController?.detents.map(\.identifier), [.medium, .large])
        }
        picker.loadViewIfNeeded()
        XCTAssertEqual(picker.tableView(picker.tableView, cellForRowAt: IndexPath(row: 0, section: 0)).accessoryType, .checkmark)
        XCTAssertEqual(picker.tableView(picker.tableView, cellForRowAt: IndexPath(row: 0, section: 1)).accessoryType, .none)
        var picked: Package?
        button.downloadArchive = { package, _ in picked = package }
        let single = button.archiveVersions(for: displayed, candidates: [other, displayed])
        XCTAssertNil(button.chooseArchiveVersion(single))
        XCTAssertTrue(picked === displayed)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let previous = scene.windows.first { $0.isKeyWindow }
        defer { window.isHidden = true; previous?.makeKey() }
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        let opened = expectation(description: "Open source picker")
        host.present(sheet, animated: false) { opened.fulfill() }
        wait(for: [opened], timeout: 3)
        let selected = expectation(description: "Receive exact build after dismissal")
        button.downloadArchive = { package, _ in
            XCTAssertTrue(package === other)
            XCTAssertNil(host.presentedViewController)
            selected.fulfill()
        }
        picker.tableView(picker.tableView, didSelectRowAt: IndexPath(row: 0, section: 1))
        wait(for: [selected], timeout: 3)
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
        XCTAssertEqual(versions.sections.flatMap(\.packages).map { $0.version }, ["1.10", "1.9"])
        let menu = try XCTUnwrap(button.chooseArchiveVersion(versions))
        let table = try XCTUnwrap(menu.topViewController as? PackageVersionPicker)
        table.loadViewIfNeeded()
        XCTAssertEqual(table.tableView(table.tableView, numberOfRowsInSection: 0), 2)
        XCTAssertEqual(table.tableView(table.tableView, cellForRowAt: IndexPath(row: 0, section: 0)).textLabel?.text, "1.10")
        XCTAssertNil(downloaded)
        XCTAssertNil(button.chooseArchiveVersion(button.archiveVersions(for: installed, candidates: [])))
        XCTAssertNil(downloaded)
        let single = button.archiveVersions(for: installed, candidates: [latest, archive("1.10")])
        XCTAssertNil(button.chooseArchiveVersion(single))
        XCTAssertTrue(downloaded === latest)
    }

    @MainActor
    func testArchiveDownloadStartsWhenPresenterAlreadyShowsSearchController() throws {
        let repo = try XCTUnwrap(RepoManager.shared.activeRepoList().first)
        let serverQueue = DispatchQueue(label: "archive-search.fixture")
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: params)
        defer { server.cancel() }
        let listening = expectation(description: "HTTP fixture listening")
        server.stateUpdateHandler = { if case .ready = $0 { listening.fulfill() } }
        let bytes = Data("search list archive".utf8)
        server.newConnectionHandler = { connection in
            connection.start(queue: serverQueue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { _, _, _, _ in
                // Keep the progress alert on screen long enough to observe it.
                serverQueue.asyncAfter(deadline: .now() + 0.8) {
                    let header = Data("HTTP/1.1 200 OK\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n".utf8)
                    connection.send(content: header + bytes, completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }
        server.start(queue: serverQueue)
        wait(for: [listening], timeout: 5)
        let port = try XCTUnwrap(server.port)
        let package = Package(package: "fixture.search.export", version: "2.0")
        package.sourceFile = repo.rawEntry
        package.filename = "http://127.0.0.1:\(port.rawValue)/fixture.deb"
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try bytes.write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        package.rawControl["sha256"] = try XCTUnwrap(source.hash(ofType: .sha256))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let previous = scene.windows.first { $0.isKeyWindow }
        defer { window.isHidden = true; previous?.makeKey() }
        let list = UIViewController()
        let search = UISearchController(searchResultsController: nil)
        window.rootViewController = list
        window.makeKeyAndVisible()
        let opened = expectation(description: "Search controller presented")
        list.present(search, animated: false) { opened.fulfill() }
        wait(for: [opened], timeout: 3)
        XCTAssertTrue(list.presentedViewController === search, "The search page keeps a presented controller")

        func topmost(_ controller: UIViewController) -> UIViewController? {
            var current: UIViewController? = controller
            while let next = current?.presentedViewController { current = next }
            return current
        }
        func dismissAll(from root: UIViewController) {
            var remaining = 4
            while let presented = root.presentedViewController, remaining > 0 {
                remaining -= 1
                let closed = expectation(description: "Dismiss \(type(of: presented))")
                presented.dismiss(animated: false) { closed.fulfill() }
                wait(for: [closed], timeout: 3)
            }
        }

        let old = Package(package: package.package, version: "1.0")
        old.sourceFile = repo.rawEntry
        old.filename = package.filename
        old.rawControl["sha256"] = package.rawControl["sha256"]
        let versions = PackageVersionList(displayed: package, candidates: [old, package])
        XCTAssertNil(versions.singleVersion, "Two versions must use the picker")
        let download = PackageArchiveDownload()
        var picked: Package?
        let selected = expectation(description: "Pick the 2.0 version")
        let picker = PackageVersionPicker(title: String(localizationKey: "Choose Download Version"),
                                          displayed: package, choices: versions) { choice in
            picked = choice
            selected.fulfill()
            download.start(package: choice, from: list) { nil }
        }
        let openedPicker = expectation(description: "Version picker presented")
        // The search page presents its modals above the active search controller.
        search.present(picker.sheet(), animated: false) { openedPicker.fulfill() }
        wait(for: [openedPicker], timeout: 3)
        XCTAssertTrue(topmost(list) is UINavigationController, "The picker must be on top of the search controller")
        picker.tableView(picker.tableView, didSelectRowAt: IndexPath(row: 0, section: 0))
        wait(for: [selected], timeout: 5)
        XCTAssertTrue(picked === package)

        let progress = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (topmost(list) as? UIAlertController)?.title == String(localizationKey: "Download Package")
        }, object: nil)
        wait(for: [progress], timeout: 5)
        let shared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            topmost(list) is UIActivityViewController
        }, object: nil)
        wait(for: [shared], timeout: 12)
        dismissAll(from: list)

        // Lists without a search controller (installed and updates) keep the
        // direct presenter path.
        XCTAssertNil(list.presentedViewController)
        let direct = PackageArchiveDownload()
        direct.start(package: package, from: list) { nil }
        let directShared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            list.presentedViewController is UIActivityViewController
        }, object: nil)
        wait(for: [directShared], timeout: 12)
        dismissAll(from: list)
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
