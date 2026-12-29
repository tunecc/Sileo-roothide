//
//  UpdateBlockActions.swift
//  Sileo
//

import Foundation
import UIKit

/// Shared model for the single update-block action shown in package menus.
/// It carries the decision data instead of mutating rules while a menu is built,
/// so both the detail page and the long-press menu use the same behavior.
struct UpdateBlockAction {
    enum Scope: Equatable {
        case permanent
        case version(String)

        var version: String? {
            if case .version(let value) = self { return value }
            return nil
        }
    }

    /// Which entry the menu showed when it was built. The handler must execute
    /// this intent, not re-read the rule, or a stale "Block Updates" entry could
    /// unblock a rule that another screen created after the menu was opened.
    enum Entry {
        case block
        case unblock
    }

    /// One row of the range-choice sheet; `scope == nil` is the cancel row.
    struct Choice {
        let title: String
        let scope: Scope?
    }

    let packageID: String
    let candidateVersion: String?
    let manager: UpdateBlockManager

    init(packageID: String, installedVersion: String?, candidateVersion: String?,
         manager: UpdateBlockManager = .shared) {
        self.packageID = packageID
        self.manager = manager
        let candidate = Self.normalized(candidateVersion)
        let installed = Self.normalized(installedVersion)
        if let candidate, let installed,
           DpkgWrapper.isVersion(candidate, greaterThan: installed) {
            self.candidateVersion = candidate
        } else {
            self.candidateVersion = nil
        }
    }

    /// The candidate package the updates list would show for this identifier.
    /// Disabled repos are already dropped from their package dictionaries, and
    /// the eligibility check mirrors the updates list filter.
    static func candidate(for packageID: String,
                          newestPackage: (String) -> Package? = { PackageListManager.shared.newestUpdateCandidate(identifier: $0) },
                          isNative: (Package) -> Bool = checkRootHide,
                          isConvertible: (Package) -> Bool = { PackageConversionEligibility.isConvertibleRootlessPackage($0) }) -> Package? {
        guard let package = newestPackage(packageID), isNative(package) || isConvertible(package) else { return nil }
        return package
    }

    /// Uses the same candidate package the updates list would surface, so the
    /// menu never offers to block a version that can never appear as an update.
    init(packageID: String, installedVersion: String?, candidatePackage: Package?,
         manager: UpdateBlockManager = .shared) {
        let candidateVersion: String?
        if let candidatePackage, let installedVersion,
           PackageListManager.isSameDynamicConvertedVersion(candidate: candidatePackage, installedVersion: installedVersion) {
            candidateVersion = nil
        } else {
            candidateVersion = candidatePackage?.version
        }
        self.init(packageID: packageID, installedVersion: installedVersion,
                  candidateVersion: candidateVersion,
                  manager: manager)
    }

    private static func normalized(_ version: String?) -> String? {
        let value = version?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }

    var isBlocked: Bool { manager.rule(for: packageID) != nil }

    var entry: Entry { isBlocked ? .unblock : .block }

    /// The only entry visible while a package is not blocked.
    var entryTitle: String { String(localizationKey: "Package_Block_Update_Action") }

    var unblockTitle: String { String(localizationKey: "Package_Block_Update_Unblock") }

    func permanentTitle() -> String { String(localizationKey: "Package_Block_Update_Permanent") }

    func versionTitle() -> String? {
        guard let candidateVersion else { return nil }
        return String(format: String(localizationKey: "Package_Block_Update_This_Version"), candidateVersion)
    }

    func apply(_ scope: Scope, notify: Bool = true) {
        switch scope {
        case .permanent:
            manager.blockPermanently(packageID: packageID)
        case .version(let version):
            guard let candidateVersion, Self.normalized(version) == candidateVersion else { return }
            manager.blockMaxVersion(packageID: packageID, version: candidateVersion)
        }
        if notify {
            NotificationCenter.default.post(name: PackageListManager.prefsNotification, object: nil)
        }
    }

    func unblock(notify: Bool = true) {
        manager.unblock(packageID: packageID)
        if notify {
            NotificationCenter.default.post(name: PackageListManager.prefsNotification, object: nil)
        }
    }

    /// Rows for the range-choice sheet. Empty when there is nothing to choose,
    /// in which case the caller blocks permanently without presenting anything.
    var choices: [Choice] {
        guard let candidateVersion, let versionTitle = versionTitle() else { return [] }
        return [
            Choice(title: permanentTitle(), scope: .permanent),
            Choice(title: versionTitle, scope: .version(candidateVersion)),
            Choice(title: String(localizationKey: "Cancel"), scope: nil)
        ]
    }

    /// Applies one row from `choices`. Cancel rows and stale menus (a rule was
    /// created after the menu opened) do nothing, so they cannot overwrite a rule.
    func select(_ choice: Choice) {
        guard !isBlocked, let scope = choice.scope else { return }
        apply(scope)
    }


    @available(iOS 13.0, *)
    private func scopeImageName(for scope: Scope) -> String {
        switch scope {
        case .permanent:
            return "hand.raised"
        case .version:
            return "arrow.right.circle"
        }
    }

    /// The two scope choices for the long-press menu submenu. Empty when there
    /// is no newer version, so callers apply permanent blocking directly.
    @available(iOS 13.0, *)
    func scopeActions() -> [UIAction] {
        choices.compactMap { choice in
            guard let scope = choice.scope else { return nil }
            return UIAction(title: choice.title,
                            image: UIImage(systemName: scopeImageName(for: scope))) { [self] _ in
                select(choice)
            }
        }
    }

    /// Element for long-press menus: an expandable submenu with the permanent
    /// and current-version scopes when a newer version exists, otherwise a
    /// plain action that executes `entry` (direct unblock or permanent block).
    @available(iOS 13.0, *)
    func menuElement(title: String, imageName: String) -> UIMenuElement {
        let image = UIImage(systemName: imageName)
        if entry == .block {
            let actions = scopeActions()
            if !actions.isEmpty {
                return UIMenu(title: title, image: image, children: actions)
            }
        }
        return UIAction(title: title, image: image) { [self] _ in
            perform(entry, sourceView: nil) { _ in }
        }
    }

    /// Builds a range-choice sheet only when there are two real choices.
    /// Returns nil when the caller should apply permanent blocking directly.
    func choiceSheet(sourceView: UIView? = nil) -> UIAlertController? {
        let choices = choices
        guard choices.count > 2 else { return nil }
        let sheet = UIAlertController(title: entryTitle, message: nil, preferredStyle: .actionSheet)
        for choice in choices {
            let style: UIAlertAction.Style = choice.scope == nil ? .cancel : .default
            sheet.addAction(UIAlertAction(title: choice.title, style: style) { [self] _ in
                select(choice)
            })
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            sheet.popoverPresentationController?.sourceView = sourceView
        }
        return sheet
    }

    /// Runs the entry the menu displayed. `entry` is captured when the menu is
    /// built so the action matches its title even if the rule changed since.
    func perform(_ entry: Entry, sourceView: UIView?, present: (UIAlertController) -> Void) {
        switch entry {
        case .unblock:
            unblock()
        case .block:
            guard !isBlocked else { return }
            if let sheet = choiceSheet(sourceView: sourceView) {
                present(sheet)
            } else {
                apply(.permanent)
            }
        }
    }
}
