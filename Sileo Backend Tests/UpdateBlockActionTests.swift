//
//  UpdateBlockActionTests.swift
//  Sileo Backend Tests
//

import XCTest
import UIKit
@testable import Sileo

final class UpdateBlockActionTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var manager: UpdateBlockManager!

    override func setUpWithError() throws {
        suiteName = "UpdateBlockActionTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        manager = UpdateBlockManager(defaults: defaults, storeURL: nil)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        manager = nil
    }

    private func makeAction(candidate: String?, installed: String = "1.0") -> UpdateBlockAction {
        UpdateBlockAction(packageID: "com.example.block", installedVersion: installed,
                          candidateVersion: candidate, manager: manager)
    }

    func testNewerVersionOffersRangeChoiceAndWritesSelectedScope() throws {
        let action = makeAction(candidate: "1.1")
        XCTAssertNil(manager.rule(for: action.packageID))
        XCTAssertEqual(action.entryTitle, String(localizationKey: "Package_Block_Update_Action"))
        XCTAssertEqual(action.versionTitle(), String(format: String(localizationKey: "Package_Block_Update_This_Version"), "1.1"))

        let sheet = try XCTUnwrap(action.choiceSheet())
        XCTAssertEqual(sheet.actions.map(\.title), action.choices.map(\.title))
        XCTAssertEqual(action.choices.compactMap(\.scope), [.permanent, .version("1.1")])
        action.select(try XCTUnwrap(action.choices[1]))
        XCTAssertEqual(manager.rule(for: action.packageID)?.mode, .maxVersion)
        XCTAssertEqual(manager.rule(for: action.packageID)?.maxVersion, "1.1")
        XCTAssertTrue(manager.isUpdateBlocked(packageID: action.packageID, candidateVersion: "1.0"))
        XCTAssertFalse(manager.isUpdateBlocked(packageID: action.packageID, candidateVersion: "1.2"))

        manager.unblock(packageID: action.packageID)
        action.select(try XCTUnwrap(action.choices[0]))
        XCTAssertEqual(manager.rule(for: action.packageID)?.mode, .permanent)
        XCTAssertTrue(manager.isUpdateBlocked(packageID: action.packageID, candidateVersion: "1.2"))
    }

    func testVersionStringsAreNormalizedBeforeComparingAndWriting() {
        let action = makeAction(candidate: " 1.1 ", installed: " 1.0 ")
        XCTAssertEqual(action.candidateVersion, "1.1")
        XCTAssertEqual(action.versionTitle(),
                       String(format: String(localizationKey: "Package_Block_Update_This_Version"), "1.1"))
        action.apply(.version(" 1.1 "))
        XCTAssertEqual(manager.rule(for: action.packageID)?.mode, .maxVersion)
        XCTAssertEqual(manager.rule(for: action.packageID)?.maxVersion, "1.1")
    }

    func testCancelOrDuplicateEntryDoesNotWriteRule() throws {
        let action = makeAction(candidate: "1.1")
        let sheet = try XCTUnwrap(action.choiceSheet())
        XCTAssertEqual(sheet.actions.last?.title, String(localizationKey: "Cancel"))
        XCTAssertNil(action.choices.last?.scope, "Cancel must not map to a rule")
        XCTAssertNil(manager.rule(for: action.packageID))

        action.apply(.version("9.9"))
        XCTAssertNil(manager.rule(for: action.packageID))
        action.apply(.version("   "))
        XCTAssertNil(manager.rule(for: action.packageID))

        var presented = false
        action.perform(.block, sourceView: nil) { _ in presented = true }
        XCTAssertTrue(presented, "A visible newer version must open the range sheet")
        XCTAssertNil(manager.rule(for: action.packageID), "A range choice must not block before the user picks a scope")

        action.select(try XCTUnwrap(action.choices.last))
        XCTAssertNil(manager.rule(for: action.packageID), "Cancel must not write a rule")

        action.apply(.permanent)
        XCTAssertEqual(manager.rule(for: action.packageID)?.mode, .permanent)
        let blocked = makeAction(candidate: "1.1")
        XCTAssertEqual(blocked.entry, .unblock)
        blocked.perform(.block, sourceView: nil) { _ in XCTFail("Blocked package must not show a range sheet") }
        XCTAssertEqual(manager.rule(for: action.packageID)?.mode, .permanent)
    }

    func testStaleBlockEntryDoesNotOverwriteRuleCreatedAfterMenuOpened() {
        let action = makeAction(candidate: "1.1")
        XCTAssertEqual(action.entry, .block)
        manager.blockMaxVersion(packageID: action.packageID, version: "1.0")

        var presented = false
        action.perform(.block, sourceView: nil) { _ in presented = true }
        XCTAssertFalse(presented, "A rule created after the menu opened must not be treated as a fresh block")
        XCTAssertEqual(manager.rule(for: action.packageID)?.maxVersion, "1.0")
    }

    func testStaleUnblockEntryStillUnblocks() {
        let action = makeAction(candidate: nil)
        action.perform(.unblock, sourceView: nil) { _ in XCTFail("Unblock must not present a sheet") }
        XCTAssertNil(manager.rule(for: action.packageID))

        manager.blockPermanently(packageID: action.packageID)
        let stale = makeAction(candidate: nil)
        stale.perform(.unblock, sourceView: nil) { _ in XCTFail("Unblock must not present a sheet") }
        XCTAssertNil(manager.rule(for: action.packageID))
    }

    func testNoNewerVersionBlocksPermanentlyWithoutRangeChoice() {
        for candidate in [nil, "1.0", "0.9", "   "] {
            let action = makeAction(candidate: candidate)
            XCTAssertNil(action.versionTitle())
            XCTAssertNil(action.choiceSheet())
            XCTAssertTrue(action.choices.isEmpty)
            var presented = false
            action.perform(.block, sourceView: nil) { _ in presented = true }
            XCTAssertFalse(presented)
            XCTAssertEqual(manager.rule(for: action.packageID)?.mode, .permanent)
            manager.unblock(packageID: action.packageID)
        }
    }

    func testCandidatePackageMustPassRootHideFilter() {
        let hidden = Package(package: "com.example.block", version: "1.1")
        XCTAssertFalse(checkRootHide(hidden), "A package without a RootHide-compatible architecture is not a visible update")
        XCTAssertNil(UpdateBlockAction.candidate(for: "com.example.block") { _ in hidden })
    }

    func testCandidatePackageAcceptsConvertibleRootlessUpdate() {
        let rootless = Package(package: "com.example.block", version: "1.1")
        rootless.architecture = DPKGArchitecture.Architecture.rootless.rawValue
        rootless.filename = "rootless.deb"
        let candidate = UpdateBlockAction.candidate(for: "com.example.block",
                                                    newestPackage: { _ in rootless },
                                                    isNative: checkRootHide,
                                                    isConvertible: { _ in true })
        XCTAssertTrue(candidate === rootless)
    }

    func testDynamicConvertedInstalledVersionHidesSameRootlessCandidate() {
        let rootless = Package(package: "com.example.block", version: "1.1")
        rootless.architecture = DPKGArchitecture.Architecture.rootless.rawValue
        let action = UpdateBlockAction(packageID: "com.example.block", installedVersion: "1.1~roothide",
                                       candidatePackage: rootless, manager: manager)
        XCTAssertNil(action.candidateVersion)
        XCTAssertNil(action.versionTitle())
    }

    func testUnblockRemovesRule() {
        let action = makeAction(candidate: nil)
        action.apply(.permanent)
        XCTAssertTrue(action.isBlocked)
        action.unblock()
        XCTAssertNil(manager.rule(for: action.packageID))
        XCTAssertFalse(action.isBlocked)
    }
}

private final class PresenterSpy: UIViewController {
    private(set) var presented: UIViewController?

    override func present(_ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)? = nil) {
        presented = viewControllerToPresent
        completion?()
    }
}

final class UpdateBlockMenuTests: XCTestCase {
    private func installed(_ id: String, version: String) -> Package {
        let package = Package(package: id, version: version)
        package.fromStatusFile = true
        return package
    }

    @MainActor
    func testLongPressMenuHasSingleBlockEntryWithDistinctCandidateVersions() throws {
        let repo = try XCTUnwrap(RepoManager.shared.activeRepoList().first)
        let id = "fixture.block.menu.\(UUID().uuidString)"
        let installed = installed(id, version: "1.0")
        let candidate = Package(package: id, version: "1.1")
        candidate.sourceFile = repo.rawEntry
        let button = PackageQueueButton()
        button.package = installed
        let manager = UpdateBlockManager(defaults: UserDefaults(suiteName: "UpdateBlockMenuTests.\(UUID().uuidString)")!, storeURL: nil)
        func currentAction() -> UpdateBlockAction {
            UpdateBlockAction(packageID: id, installedVersion: installed.version,
                              candidateVersion: candidate.version, manager: manager)
        }
        XCTAssertFalse(currentAction().isBlocked)

        let titles = button.actionItems(installedPackageOverride: installed,
                                        blockActionOverride: currentAction()).map(\.title)
        XCTAssertEqual(titles.filter { $0 == currentAction().entryTitle }.count, 1)
        XCTAssertFalse(titles.contains(currentAction().permanentTitle()))
        XCTAssertFalse(titles.contains(try XCTUnwrap(currentAction().versionTitle())))
        XCTAssertEqual(titles.filter { $0 == currentAction().unblockTitle }.count, 0)

        let detailElements = button.detailActions(for: installed, translation: nil,
                                                  installedPackageOverride: installed,
                                                  blockActionOverride: currentAction())
            .compactMap { $0 as? UIMenu }.flatMap(\.children)
        let detailTitles = detailElements.map(\.title)
        XCTAssertEqual(detailTitles.filter { $0 == currentAction().entryTitle }.count, 1)
        XCTAssertFalse(detailTitles.contains(currentAction().permanentTitle()))
        XCTAssertFalse(detailTitles.contains(try XCTUnwrap(currentAction().versionTitle())))
        let blockMenu = try XCTUnwrap(detailElements.compactMap { $0 as? UIMenu }
            .first { $0.title == currentAction().entryTitle })
        XCTAssertEqual(blockMenu.children.map(\.title),
                       [currentAction().permanentTitle(), try XCTUnwrap(currentAction().versionTitle())])
    }

    @MainActor
    func testLongPressMenuBlockItemExecutesUnblockAndPermanentBlock() throws {
        let id = "fixture.block.menu.handler.\(UUID().uuidString)"
        let installed = installed(id, version: "1.0")
        let button = PackageQueueButton()
        button.package = installed
        let manager = UpdateBlockManager(
            defaults: UserDefaults(suiteName: "UpdateBlockMenuHandlerTests.\(UUID().uuidString)")!,
            storeURL: nil
        )
        func action(candidate: String?) -> UpdateBlockAction {
            UpdateBlockAction(packageID: id, installedVersion: installed.version,
                              candidateVersion: candidate, manager: manager)
        }

        manager.blockPermanently(packageID: id)
        let blockedAction = action(candidate: "1.1")
        let unblockItem = try XCTUnwrap(
            button.actionItems(installedPackageOverride: installed, blockActionOverride: blockedAction)
                .first { $0.title == blockedAction.unblockTitle }
        )
        unblockItem.handler()
        XCTAssertNil(manager.rule(for: id))

        let noCandidateAction = action(candidate: nil)
        let blockItem = try XCTUnwrap(
            button.actionItems(installedPackageOverride: installed, blockActionOverride: noCandidateAction)
                .first { $0.title == noCandidateAction.entryTitle }
        )
        blockItem.handler()
        XCTAssertEqual(manager.rule(for: id)?.mode, .permanent)
    }

    @MainActor
    func testBlockMenuItemBuildsTwoScopeSubmenuWithoutPresentingSheet() throws {
        let id = "fixture.block.menu.submenu.\(UUID().uuidString)"
        let installed = installed(id, version: "1.0")
        let button = PackageQueueButton()
        button.package = installed
        let manager = UpdateBlockManager(
            defaults: UserDefaults(suiteName: "UpdateBlockMenuSubmenuTests.\(UUID().uuidString)")!,
            storeURL: nil
        )
        let action = UpdateBlockAction(packageID: id, installedVersion: installed.version,
                                       candidateVersion: "1.1", manager: manager)
        let host = PresenterSpy()
        let anchor = UIView()
        let item = try XCTUnwrap(
            button.actionItems(installedPackageOverride: installed, blockActionOverride: action,
                               presenter: host, anchor: anchor)
                .first { $0.title == action.entryTitle }
        )
        XCTAssertNil(host.presented, "The long-press block entry must not present a bottom action sheet")
        XCTAssertFalse(item.element() is UIAction, "A newer candidate must expose an expandable submenu")
        let menu = try XCTUnwrap(item.element() as? UIMenu)
        XCTAssertEqual(menu.title, action.entryTitle)
        let children = try menu.children.map { try XCTUnwrap($0 as? UIAction) }
        XCTAssertEqual(children.map(\.title), [action.permanentTitle(), try XCTUnwrap(action.versionTitle())])
        XCTAssertFalse(children.contains { $0.title == String(localizationKey: "Cancel") },
                       "The submenu must only contain the two scope options")
        XCTAssertNil(manager.rule(for: id), "Building the submenu must not write a rule before selection")

        children[0].invoke()
        XCTAssertEqual(manager.rule(for: id)?.mode, .permanent)
    }

    @MainActor
    func testBlockMenuItemSubmenuVersionChoiceWritesMaxVersionAndPostsNotification() throws {
        let id = "fixture.block.menu.version.\(UUID().uuidString)"
        let installed = installed(id, version: "1.0")
        let button = PackageQueueButton()
        button.package = installed
        let manager = UpdateBlockManager(
            defaults: UserDefaults(suiteName: "UpdateBlockMenuVersionTests.\(UUID().uuidString)")!,
            storeURL: nil
        )
        let action = UpdateBlockAction(packageID: id, installedVersion: installed.version,
                                       candidateVersion: "1.1", manager: manager)
        let item = try XCTUnwrap(
            button.actionItems(installedPackageOverride: installed, blockActionOverride: action)
                .first { $0.title == action.entryTitle }
        )
        let menu = try XCTUnwrap(item.element() as? UIMenu)
        let versionAction = try XCTUnwrap(menu.children.compactMap { $0 as? UIAction }.last)
        var notified = false
        let token = NotificationCenter.default.addObserver(forName: PackageListManager.prefsNotification,
                                                            object: nil, queue: nil) { _ in notified = true }
        defer { NotificationCenter.default.removeObserver(token) }

        versionAction.invoke()
        XCTAssertEqual(manager.rule(for: id)?.mode, .maxVersion)
        XCTAssertEqual(manager.rule(for: id)?.maxVersion, "1.1")
        XCTAssertTrue(notified)
    }

    @MainActor
    func testStaleSubmenuSelectionDoesNotOverwriteExistingRule() throws {
        let id = "fixture.block.menu.stale.\(UUID().uuidString)"
        let installed = installed(id, version: "1.0")
        let button = PackageQueueButton()
        button.package = installed
        let manager = UpdateBlockManager(
            defaults: UserDefaults(suiteName: "UpdateBlockMenuStaleTests.\(UUID().uuidString)")!,
            storeURL: nil
        )
        let action = UpdateBlockAction(packageID: id, installedVersion: installed.version,
                                       candidateVersion: "1.1", manager: manager)
        let item = try XCTUnwrap(
            button.actionItems(installedPackageOverride: installed, blockActionOverride: action)
                .first { $0.title == action.entryTitle }
        )
        let menu = try XCTUnwrap(item.element() as? UIMenu)
        let children = menu.children.compactMap { $0 as? UIAction }
        manager.blockMaxVersion(packageID: id, version: "1.0")
        for child in children {
            child.invoke()
        }
        XCTAssertEqual(manager.rule(for: id)?.mode, .maxVersion,
                       "A rule created after the menu opened must not be overwritten")
        XCTAssertEqual(manager.rule(for: id)?.maxVersion, "1.0")
    }

    @MainActor
    func testDetailPageBlockMenuItemAlsoUsesSubmenuWithoutFallbackPresentation() throws {
        let id = "fixture.block.menu.fallback.\(UUID().uuidString)"
        let installed = installed(id, version: "1.0")
        let button = PackageQueueButton()
        button.package = installed
        let fallback = PresenterSpy()
        button.viewControllerForPresentation = fallback
        let manager = UpdateBlockManager(
            defaults: UserDefaults(suiteName: "UpdateBlockMenuFallbackTests.\(UUID().uuidString)")!,
            storeURL: nil
        )
        let action = UpdateBlockAction(packageID: id, installedVersion: installed.version,
                                       candidateVersion: "1.1", manager: manager)
        let item = try XCTUnwrap(
            button.actionItems(installedPackageOverride: installed, blockActionOverride: action)
                .first { $0.title == action.entryTitle }
        )
        let menu = try XCTUnwrap(item.element() as? UIMenu)
        XCTAssertEqual(menu.children.compactMap { ($0 as? UIAction)?.title },
                       [action.permanentTitle(), try XCTUnwrap(action.versionTitle())])
        XCTAssertNil(fallback.presented)

        let detail = button.detailActions(for: installed, translation: nil,
                                          installedPackageOverride: installed,
                                          blockActionOverride: action)
        let detailMenu = try XCTUnwrap(
            detail.compactMap { $0 as? UIMenu }.flatMap(\.children)
                .compactMap { $0 as? UIMenu }
                .first { $0.title == action.entryTitle }
        )
        XCTAssertEqual(detailMenu.children.compactMap { ($0 as? UIAction)?.title },
                       [action.permanentTitle(), try XCTUnwrap(action.versionTitle())])
        XCTAssertNil(fallback.presented)
    }

    @MainActor
    func testDetailMenuHasSingleBlockEntryAndUnblockVariant() throws {
        let repo = try XCTUnwrap(RepoManager.shared.activeRepoList().first)
        let id = "fixture.block.detail.\(UUID().uuidString)"
        let installed = installed(id, version: "1.0")
        let candidate = Package(package: id, version: "1.1")
        candidate.sourceFile = repo.rawEntry
        let controller = PackageViewController(nibName: "PackageViewController",
                                               bundle: Bundle(for: PackageViewController.self))
        controller.package = installed
        let manager = UpdateBlockManager(defaults: UserDefaults(suiteName: "UpdateBlockDetailTests.\(UUID().uuidString)")!, storeURL: nil)
        let action = UpdateBlockAction(packageID: id, installedVersion: installed.version,
                                       candidateVersion: candidate.version, manager: manager)

        let shareButton = UIButton()
        func currentAction() -> UpdateBlockAction {
            UpdateBlockAction(packageID: id, installedVersion: installed.version,
                              candidateVersion: candidate.version, manager: manager)
        }
        func titles() -> [String] {
            controller.shareMenu(for: installed, shareButton: shareButton,
                                 installedPackageOverride: installed,
                                 blockActionOverride: currentAction()).actions.compactMap(\.title)
        }
        XCTAssertEqual(titles().filter { $0 == currentAction().entryTitle }.count, 1)
        XCTAssertFalse(titles().contains(currentAction().permanentTitle()))
        manager.blockPermanently(packageID: id)
        XCTAssertEqual(titles().filter { $0 == currentAction().unblockTitle }.count, 1)
        XCTAssertFalse(titles().contains(currentAction().entryTitle))
    }
}


private extension UIAction {
    func invoke() {
        _ = (self as AnyObject).perform(NSSelectorFromString("performWithSender:target:"), with: nil, with: nil)
    }
}
