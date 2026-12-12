//
//  PackageQueueButton.swift
//  Sileo
//
//  Created by CoolStar on 4/20/20.
//  Copyright © 2022 Sileo Team. All rights reserved.
//

import Foundation
import UIKit

protocol PackageQueueButtonDataProvider: AnyObject {
    
}

class PackageQueueButton: PackageButton {
    
    static let actionPerformedNotification = Notification.Name("actionPerformedNotification")

    public weak var viewControllerForPresentation: UIViewController?
    public var package: Package? {
        didSet {
            DispatchQueue.main.async {
                if let package=self.package, package.commercial {
                    self.paymentInfo = PaymentPackageInfo(price: String(localizationKey: "Package_Paid"), purchased: false, available: true)
                    //paymentInfo->didSet->self.updateInfo()
                } else {
                    self.updateInfo()
                }
            }
        }
    }

    public var paymentInfo: PaymentPackageInfo? {
        didSet {
            DispatchQueue.main.async {
                self.updateInfo()
            }
        }
    }
    
    var downloadArchive: ((Package, PackageQueueButton) -> Void)?

    public var overrideTitle: String = ""
    
    private var installedPackage: Package?
    
    override func setup() {
        super.setup()
        
        self.updateButton(title: String(localizationKey: "Package_Get_Action"))
        self.addTarget(self, action: #selector(PackageQueueButton.buttonTapped(_:)), for: .touchUpInside)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(PackageQueueButton.updateInfo),
                                               name: PackageListManager.stateChange,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(PackageQueueButton.updateInfo),
                                               name: DownloadManager.lockStateChangeNotification,
                                               object: nil)
        
        let longPressGesture = UILongPressGestureRecognizer(target: self, action: #selector(PackageQueueButton.showVersionPrompt(_:)))
        self.addGestureRecognizer(longPressGesture)
        versionGesture = longPressGesture
    }

    private weak var versionGesture: UILongPressGestureRecognizer?

    @available(iOS 15, *)
    func enableDetailMenu(translation: @escaping () -> UIMenu?) {
        versionGesture?.isEnabled = false
        showsMenuAsPrimaryAction = false
        menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] complete in
            guard let self = self, let package = self.package, package.isProvisional != true else { complete([]); return }
            complete(self.detailActions(for: package, translation: translation()))
        }])
    }

    @available(iOS 15, *)
    func detailActions(for package: Package, translation: UIMenu?) -> [UIMenuElement] {
        let installed = PackageListManager.shared.installedPackage(identifier: package.package)
        let candidates = RepoManager.shared.activeRepoList().flatMap { $0.allVersions(identifier: package.package, ignoreArch: true) }
        let choices = installVersions(for: package, candidates: candidates)
        let archives = archiveVersions(for: package, candidates: [package] + candidates)
        func action(_ key: String, _ icon: String, destructive: Bool = false, _ perform: @escaping (PackageQueueButton) -> Void) -> UIAction {
            UIAction(title: String(localizationKey: key), image: UIImage(systemName: icon),
                     attributes: destructive ? .destructive : []) { [weak self] _ in
                guard let self = self, self.package === package else { return }
                perform(self)
            }
        }
        var transactions = [UIMenuElement]()
        if !DownloadManager.shared.queueRunning, DownloadManager.shared.find(package: package.package) == .none {
            if !choices.sections.isEmpty {
                transactions.append(action("Select Version", "list.bullet") { button in
                    button.presentInstallVersions(for: package, choices: choices)
                })
            }
            if let installed = installed {
                func eligible(_ candidate: Package) -> Bool {
                    guard candidate.version == installed.version, candidate.architecture == installed.architecture,
                          canDownloadArchive(candidate), let repo = candidate.sourceRepo else { return false }
                    let paid = candidate.commercial || repo.newestPackage(identifier: candidate.package)?.commercial == true
                    return !paid || (package.sourceRepo === repo && hasPurchased)
                }
                let builds = candidates.filter(eligible)
                let reinstall = builds.map { candidate in
                    let title = builds.count == 1 ? String(localizationKey: "Package_Reinstall_Action") :
                        (candidate.sourceRepo?.displayName ?? candidate.sourceFile ?? candidate.version)
                    return UIAction(title: title, image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in
                        guard let self = self, self.package === package, eligible(candidate),
                              PackageListManager.shared.installedPackage(identifier: package.package)?.version == candidate.version,
                              DownloadManager.shared.find(package: package.package) == .none else { return }
                        self.requestQueuePackage(package: candidate, queue: .installations, detailPackage: package)
                    }
                }
                if reinstall.count == 1 { transactions.append(contentsOf: reinstall) }
                else if !reinstall.isEmpty {
                    transactions.append(UIMenu(title: String(localizationKey: "Package_Reinstall_Action"),
                                               image: UIImage(systemName: "arrow.clockwise"), children: reinstall))
                }
                transactions.append(action("Package_Uninstall_Action", "trash", destructive: true) { button in
                    guard PackageListManager.shared.installedPackage(identifier: package.package) != nil,
                          DownloadManager.shared.find(package: package.package) == .none else { return }
                    button.requestQueuePackage(package: package, queue: .uninstallations, detailPackage: package)
                })
            }
        }
        var reading = [UIMenuElement]()
        if let translation = translation { reading.append(translation) }
        reading.append(action("View Package Info", "info.circle") { button in
            let reader = UIViewController()
            reader.title = String(localizationKey: "View Package Info")
            let text = UITextView()
            text.isEditable = false
            text.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
            text.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)
            text.text = package.rawControl.keys.sorted().map { key in "\(key): \(package.rawControl[key] ?? "")" }.joined(separator: "\n")
            reader.view = text
            button.viewControllerForPresentation?.show(reader, sender: button)
        })
        var tools = [UIMenuElement]()
        let blocked = UpdateBlockManager.shared.rule(for: package.package) != nil
        let rules = blockItems(for: package).map { item in
            UIAction(title: item.title, image: item.image) { [weak self] _ in
                guard let self = self, self.package === package,
                      let current = self.blockItems(for: package).first(where: { $0.title == item.title }) else { return }
                current.handler()
            }
        }
        if blocked { tools.append(contentsOf: rules) }
        else if !rules.isEmpty {
            tools.append(UIMenu(title: String(localizationKey: "Block Updates"), image: UIImage(systemName: "hand.raised"), children: rules))
        }
        if !archives.sections.isEmpty {
            tools.append(action("Download Package", "arrow.down.circle") { button in
                if let sheet = button.chooseArchiveVersion(archives) { button.viewControllerForPresentation?.present(sheet, animated: true) }
            })
        }
        return [transactions, reading, tools].filter { !$0.isEmpty }.map { UIMenu(options: .displayInline, children: $0) }
    }

    @objc func showVersionPrompt(_ sender: Any?) {
        guard let package = package, !(package.isProvisional ?? false) else {
            return
        }
        let gesture = sender as? UILongPressGestureRecognizer
        if let gesture = gesture, gesture.state != .began { return }
        if downloadArchive != nil, #available(iOS 15, *) {
            let candidates = RepoManager.shared.activeRepoList().flatMap { $0.allVersions(identifier: package.package, ignoreArch: true) }
            presentInstallVersions(for: package, choices: installVersions(for: package, candidates: candidates))
            return
        }
        let canExport = gesture != nil && downloadArchive != nil
        var allPackages: [Package] = []
        
        if package.fromStatusFile {
            for repo in RepoManager.shared.repoList {
                allPackages += repo.allVersions(identifier: package.package, ignoreArch: true)
            }
            allPackages = PackageListManager.shared.sortPackages(packages: allPackages, search: nil)
        } else {
            allPackages = package.allVersions(ignoreArch: true).sorted(by: { obj1, obj2 -> Bool in
                if DpkgWrapper.isVersion(obj1.version, greaterThan: obj2.version) {
                    return true
                }
                return false
            })
        }

        guard let versionPrompt = versionMenu(package: package, versions: allPackages, canExport: canExport) else { return }
        let tintColor = self.tintColor
        versionPrompt.view.tintColor = tintColor
        viewControllerForPresentation?.present(versionPrompt, animated: true, completion: {
            versionPrompt.view.tintColor = tintColor
        })
    }

    func versionMenu(package: Package, versions: [Package], canExport: Bool) -> UIAlertController? {
        var candidates = versions
        if canExport {
            candidates = RepoManager.shared.activeRepoList().flatMap { $0.allVersions(identifier: package.package, ignoreArch: true) }
        }
        let archives = archiveVersions(for: package, candidates: canExport ? [package] + candidates : [])
        let versionPrompt = UIAlertController(title: archives.sections.isEmpty ? String(localizationKey: "Select Version") : package.name,
                                              message: archives.sections.isEmpty ? String(localizationKey: "Select the version of the package to install") : nil,
                                              preferredStyle: .actionSheet)
        if !archives.sections.isEmpty {
            versionPrompt.addAction(UIAlertAction(title: String(localizationKey: "Download Package"), style: .default) { [weak self, weak versionPrompt] _ in
                self?.afterDismissal(of: versionPrompt) {
                    guard let self = self, self.package === package,
                          let picker = self.chooseArchiveVersion(archives) else { return }
                    self.viewControllerForPresentation?.present(picker, animated: true)
                }
            })
        }

        for versionPackage in versions {
            let title = package.fromStatusFile ? [versionPackage.version, versionPackage.sourceRepo?.displayName].compactMap { $0 }.joined(separator: " • ") : versionPackage.version
            let versionAction = UIAlertAction(title: title, style: .default, handler: { (_: UIAlertAction) in
                self.requestQueuePackage(package: versionPackage, queue: .installations)
            })
            if package.fromStatusFile { versionAction.setValue(CATextLayerAlignmentMode.left, forKey: "titleTextAlignment") }
            if !checkRootHide(versionPackage) { versionAction.setValue(UIColor.gray, forKey: "titleTextColor") }
            versionPrompt.addAction(versionAction)
        }
        
        if versionPrompt.actions.isEmpty { return nil }

        let cancelAction = UIAlertAction(title: String(localizationKey: "Package_Cancel_Action"), style: .cancel, handler: nil)
        versionPrompt.addAction(cancelAction)
        if UIDevice.current.userInterfaceIdiom == .pad {
            versionPrompt.popoverPresentationController?.sourceView = self
        }
        return versionPrompt
    }

    private func installVersions(for displayed: Package, candidates: [Package]) -> PackageVersionList {
        let packages = ([displayed] + candidates).filter { candidate in
            if candidate === displayed, displayed.local_deb != nil { return true }
            guard !candidate.fromStatusFile, let repo = candidate.sourceRepo else { return false }
            return !repo.isDisabled
        }
        return PackageVersionList(displayed: displayed, candidates: packages)
    }

    private func presentInstallVersions(for displayed: Package, choices: PackageVersionList) {
        guard transactionAvailable(for: displayed), !choices.sections.isEmpty else { return }
        let picker = PackageVersionPicker(title: String(localizationKey: "Choose Install Version"), displayed: displayed, choices: choices) { [weak self] candidate in
            guard let self = self, self.package === displayed,
                  candidate.local_deb != nil || candidate.sourceRepo?.isDisabled == false else { return }
            self.requestQueuePackage(package: candidate, queue: .installations, detailPackage: displayed)
        }
        viewControllerForPresentation?.present(picker.sheet(), animated: true)
    }

    func archiveVersions(for displayed: Package, candidates: [Package]) -> PackageVersionList {
        PackageVersionList(displayed: displayed, candidates: candidates.filter(canDownloadArchive))
    }

    func chooseArchiveVersion(_ versions: PackageVersionList) -> UINavigationController? {
        guard let displayed = package, !versions.sections.isEmpty else { return nil }
        let select: (Package) -> Void = { [weak self] candidate in
            guard let self = self, self.package === displayed, self.canDownloadArchive(candidate) else { return }
            self.downloadArchive?(candidate, self)
        }
        if let single = versions.singleVersion {
            select(single)
            return nil
        }
        return PackageVersionPicker(title: String(localizationKey: "Choose Download Version"),
                                    displayed: displayed, choices: versions, onPick: select).sheet()
    }

    private func afterDismissal(of sheet: UIAlertController?, perform action: @escaping () -> Void) {
        guard let sheet = sheet, sheet.presentingViewController != nil else { action(); return }
        if sheet.isBeingDismissed, let coordinator = sheet.transitionCoordinator,
           coordinator.animate(alongsideTransition: nil, completion: { _ in action() }) { return }
        sheet.dismiss(animated: true, completion: action)
    }

    func canDownloadArchive(_ candidate: Package) -> Bool {
        guard downloadArchive != nil, let displayed = package, displayed.package == candidate.package,
              displayed.local_deb == nil, displayed.isProvisional != true, !candidate.fromStatusFile,
              candidate.local_deb == nil, candidate.isProvisional != true, let repo = candidate.sourceRepo,
              !RepoManager.shared.isRepoDisabled(repo), candidate.filename?.isEmpty == false else { return false }
        // Purchase information belongs to the displayed source. Other sources authorize their own downloads.
        if displayed.commercial && displayed.sourceRepo === repo { return hasPurchased }
        return true
    }

    func checkQueued(package: Package) -> Bool
    {
        let queueFound = DownloadManager.shared.find(package: package)
        
        if queueFound == .none {
            return false
        }
        
        if package.fromStatusFile {
            if queueFound == .installdeps || queueFound == .uninstalldeps {
                return true
            } else {
                return false
            }
        }
        
        let queuedDownloadPackage = DownloadManager.shared.findDownloadPackage(package: package)
        if let queuedPackage = queuedDownloadPackage?.package {
            if package.fromStatusFile != queuedPackage.fromStatusFile {
                return false
            }
            else if package.local_deb != queuedPackage.local_deb {
                return false
            }
            else if package.sourceRepo != queuedPackage.sourceRepo {
                return false
            }
        }
        
        return true
    }
    
    @objc func updateInfo() {
//        NSLog("SileoLog: updateInfo package=\(package?.package)")
        guard let package = package else {
            self.updateButton(title: String(localizationKey: "Package_Get_Action"))
            self.isEnabled = false
            return
        }

        if package.isProvisional ?? false {
            self.updateButton(title: String(localizationKey: "Add_Source.Title"))
            return
        } else if !package.fromStatusFile && package.sourceRepo==nil && package.local_deb==nil {
            self.updateButton(title: String(localizationKey: "Package_Get_Action"))
            self.isEnabled = false
            return
        }
        
        installedPackage = PackageListManager.shared.installedPackage(identifier: package.package)
        let purchased = paymentInfo?.purchased ?? false
        
        //Competition with DependencyResolverAccelerator.shared.preflightInstalled()->init(){4 spawns} for aptQueue causes a two second lag
        
        if !overrideTitle.isEmpty {
            self.updateButton(title: overrideTitle)
        } else if checkQueued(package: package) {
            self.updateButton(title: String(localizationKey: "Package_Queue_Action"))
        } else if installedPackage != nil {
            self.updateButton(title: String(localizationKey: "Package_Modify_Action"))
        } else if let price = paymentInfo?.price, package.commercial && !purchased {
            self.updateButton(title: price)
        } else {
            self.updateButton(title: String(localizationKey: "Package_Get_Action"))
            self.isProminent = true
        }
        
        self.isEnabled = versionGesture?.isEnabled == false || !DownloadManager.shared.queueRunning
    }
    
    func updateButton(title: String) {
        self.setTitle(title.uppercased(), for: .normal)
    }
    
    func actionItems() -> [CSActionItem] {
        guard let package = self.package else {
                return []
        }
        if package.isProvisional ?? false {
            guard let source = package.source else {
                return []
            }
            let action = CSActionItem(title: String(localizationKey: "Add_Source.Title"),
                                      image: UIImage(systemNameOrNil: "square.and.arrow.down"),
                                      style: .default) {
                self.hapticResponse()
                self.addRepo(source)
                CanisterResolver.shared.queuePackage(package)
            }
            return [action]
        }
        var actionItems: [CSActionItem] = []

        let downloadManager = DownloadManager.shared
        
        if downloadManager.queueRunning { return [] }

        //self.installedPackage may not be ready yet
        if let installedPackage = PackageListManager.shared.installedPackage(identifier: package.package) {
            if !package.commercial || (paymentInfo?.available ?? false) {
                var repo: Repo?
                for repoEntry in RepoManager.shared.repoList where
                    repoEntry.rawEntry == package.sourceFile {
                    repo = repoEntry
                }
                if package.filename != nil && repo != nil {
                    if DpkgWrapper.isVersion(package.version, greaterThan: installedPackage.version) {
                        let action = CSActionItem(title: String(localizationKey: "Package_Upgrade_Action"),
                                                  image: UIImage(systemNameOrNil: "icloud.and.arrow.down"),
                                                  style: .default) {
                            self.hapticResponse()
                            self.requestQueuePackage(package: package, queue: .upgrades)
                        }
                        actionItems.append(action)
                    } else if package.version == installedPackage.version {
                        let action = CSActionItem(title: String(localizationKey: "Package_Reinstall_Action"),
                                                  image: UIImage(systemNameOrNil: "arrow.clockwise.circle"),
                                                  style: .default) {
                            self.hapticResponse()
                            self.requestQueuePackage(package: package, queue: .installations)
                        }
                        actionItems.append(action)
                    }
                }
            }
            let action = CSActionItem(title: String(localizationKey: "Package_Uninstall_Action"),
                                      image: UIImage(systemNameOrNil: "trash.circle"),
                                      style: .destructive) {
                self.hapticResponse()
                self.requestQueuePackage(package: package, queue: .uninstallations)
            }
            actionItems.append(action)
        } else if !package.fromStatusFile {
            let action = CSActionItem(title: String(localizationKey: "Package_Get_Action"),
                                      image: UIImage(systemNameOrNil: "square.and.arrow.down"),
                                      style: .default) {
                
                NSLog("SileoLog: Package_Get_Action0 \(package.package) \(package.sourceRepo) \(package.commercial) \(self.paymentInfo?.purchased)")
                self.hapticResponse()
                self.requestQueuePackage(package: package, queue: .installations)
            }
            actionItems.append(action)
        }
    
        let copyBundleIDAction = CSActionItem(title: String(localizationKey: "Copy_ID"), image: .init(systemNameOrNil: "doc.on.doc"), style: .default) {
            UIPasteboard.general.string = package.package
        }
        actionItems.append(copyBundleIDAction)

        return actionItems + blockItems(for: package)
    }

    private func blockItems(for package: Package) -> [CSActionItem] {
        var actionItems = [CSActionItem]()
        // App-layer update block (not dpkg hold)
        if PackageListManager.shared.installedPackage(identifier: package.package) != nil {
            if UpdateBlockManager.shared.rule(for: package.package) != nil {
                let unblock = CSActionItem(
                    title: String(localizationKey: "Package_Block_Update_Unblock"),
                    image: UIImage(systemNameOrNil: "hand.raised.slash"),
                    style: .default
                ) {
                    UpdateBlockManager.shared.unblock(packageID: package.package)
                    NotificationCenter.default.post(name: PackageListManager.prefsNotification, object: nil)
                }
                actionItems.append(unblock)
            } else {
                let permanent = CSActionItem(
                    title: String(localizationKey: "Package_Block_Update_Permanent_Only"),
                    image: UIImage(systemNameOrNil: "hand.raised"),
                    style: .default
                ) {
                    UpdateBlockManager.shared.blockPermanently(packageID: package.package)
                    NotificationCenter.default.post(name: PackageListManager.prefsNotification, object: nil)
                }
                actionItems.append(permanent)

                if let newest = PackageListManager.shared.newestPackage(identifier: package.package),
                   let installed = PackageListManager.shared.installedPackage(identifier: package.package),
                   DpkgWrapper.isVersion(newest.version, greaterThan: installed.version) {
                    let title = String(format: String(localizationKey: "Package_Block_Update_This_Version"), newest.version)
                    let maxBlock = CSActionItem(
                        title: title,
                        image: UIImage(systemNameOrNil: "hand.raised.fill"),
                        style: .default
                    ) {
                        UpdateBlockManager.shared.blockMaxVersion(packageID: package.package, version: newest.version)
                        NotificationCenter.default.post(name: PackageListManager.prefsNotification, object: nil)
                    }
                    actionItems.append(maxBlock)
                }
            }
        }

        return actionItems
    }
    
    private func addRepo(_ source: ProvisionalRepo) {
        // sometimes self.window may be nil if QueueButton os not being shown
        //if let tabBarController = self.window?.rootViewController as? UITabBarController,
        if let tabBarController = TabBarController.singleton,
            let sourcesSVC = tabBarController.viewControllers?[2] as? UISplitViewController,
              let sourcesNavNV = sourcesSVC.viewControllers[0] as? SileoNavigationController {
              tabBarController.selectedViewController = sourcesSVC
              if let sourcesVC = sourcesNavNV.viewControllers[0] as? SourcesViewController {
                  if source.suite == "./" {
                      sourcesVC.presentAddSourceEntryField(url: source.uri)
                  } else {
                      sourcesVC.addDistRepo(string: source.uri.absoluteString, suites: source.suite, components: source.component)
                  }
              }
        }
    }
    
    private func handleButtonPress(_ package: Package, _ check: Bool = true) {
        if check {
            if package.isProvisional ?? false {
                guard let source = package.source else { return }
                self.addRepo(source)
                CanisterResolver.shared.queuePackage(package)
                return
            }
        }
        if DownloadManager.shared.queueRunning {
            TabBarController.singleton?.presentPopupController()
            return
        }
        self.hapticResponse()
        
        let downloadManager = DownloadManager.shared
        
        if(checkQueued(package: package)) {
            // but it's a already queued! user changed their mind about installing this new package => nuke it from the queue
            TabBarController.singleton?.presentPopupController()
            downloadManager.reloadData(recheckPackages: true)
            
            NotificationCenter.default.post(name: PackageQueueButton.actionPerformedNotification, object: nil)
                
        } else if let installedPackage = installedPackage {
            NSLog("SileoLog: \(package.package) commercial=\(package.commercial) purchased=\(paymentInfo?.purchased) price=\(paymentInfo?.price) available=\(paymentInfo?.available)")
            // road clear to modify an installed package, now we gotta decide what modification
            let downloadPopup: UIAlertController! = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
//            if !package.commercial || (paymentInfo?.available ?? false) {
                var repo: Repo?
                for repoEntry in RepoManager.shared.repoList where
                    repoEntry.rawEntry == package.sourceFile {
                    repo = repoEntry
                 }
                if !package.fromStatusFile {
                    if DpkgWrapper.isVersion(package.version, greaterThan: installedPackage.version) {
                        let upgradeAction = UIAlertAction(title: String(localizationKey: "Package_Upgrade_Action"), style: .default) { _ in
                            self.requestQueuePackage(package: package, queue: .upgrades)
                        }
                        downloadPopup.addAction(upgradeAction)
                    } else {
                        let reinstallAction = UIAlertAction(title: String(localizationKey: "Package_Reinstall_Action"), style: .default) { _ in
                            if package.version == installedPackage.version {
                                self.requestQueuePackage(package: package, queue: .installations)
                            } else {
                                downloadPopup.dismiss(animated: false) {
                                    self.showVersionPrompt(nil)
                                }
                            }
                        }
                        downloadPopup.addAction(reinstallAction)
                    }
                } else if let hasRepoPackage = PackageListManager.shared.newestPackage(identifier: package.package) {
                    let reinstallAction = UIAlertAction(title: String(localizationKey: "Package_Reinstall_Action"), style: .default) { _ in
                        downloadPopup.dismiss(animated: false) {
                            self.showVersionPrompt(nil)
                        }
                    }
                    downloadPopup.addAction(reinstallAction)
                }
//            }

            let removeAction = UIAlertAction(title: String(localizationKey: "Package_Uninstall_Action"), style: .default, handler: { _ in
                self.requestQueuePackage(package: package, queue: .uninstallations)
            })
            downloadPopup.addAction(removeAction)
            let cancelAction: UIAlertAction! = UIAlertAction(title: String(localizationKey: "Package_Cancel_Action"), style: .cancel)
            downloadPopup.addAction(cancelAction)
            if UIDevice.current.userInterfaceIdiom == .pad {
                downloadPopup.popoverPresentationController?.sourceView = self
            }
            let tintColor: UIColor! = self.tintColor
            if tintColor != nil {
                downloadPopup.view.tintColor = tintColor
            }
            self.viewControllerForPresentation?.present(downloadPopup, animated: true, completion: {
                if tintColor != nil {
                    downloadPopup.view.tintColor = tintColor
                }
            })
        } else if package.sourceRepo != nil || package.local_deb != nil {
            self.requestQueuePackage(package: package, queue: .installations)
        } else {
            self.showVersionPrompt(nil)
        }
    }
    
    @objc func buttonTapped(_ sender: Any?) {
        guard !DownloadManager.shared.queueRunning else { return }
        guard let package = self.package else {
            return
        }
        self.handleButtonPress(package)
    }
    
    private func transactionAvailable(for detailPackage: Package?) -> Bool {
        guard !DownloadManager.shared.queueRunning else { return false }
        guard let detailPackage = detailPackage else { return true }
        return package === detailPackage && DownloadManager.shared.find(package: detailPackage.package) == .none
    }

    private func queuePackage(_ package: Package, _ queue: DownloadManagerQueue, detailPackage: Package?)
    {
        guard transactionAvailable(for: detailPackage) else { return }
        DownloadManager.shared.add(package: package, queue: queue, explicitInstall: true) {
            DownloadManager.shared.reloadData(recheckPackages: true)
        }
        NotificationCenter.default.post(name: PackageQueueButton.actionPerformedNotification, object: nil)
    }
    
    private var hasPurchased: Bool {
        guard let paymentInfo=self.paymentInfo else {
            return false
        }
        return paymentInfo.purchased && paymentInfo.available
    }
    
    private func requestQueuePackage(package: Package, queue: DownloadManagerQueue, detailPackage: Package? = nil)
    {
        NSLog("SileoLog: requestQueuePackage \(package.package)=\(package.version) commercial=\(package.commercial) \(package.sourceRepo):\(package.sourceRepo?.rawURL) purchased=\(self.hasPurchased) queue=\(queue.rawValue)")
        
        guard transactionAvailable(for: detailPackage) else { return }
        
        //some repos(eg:Chariz) only set the latest packages as cydia::commercial
        guard let mainPackage = self.package else {
            return
        }
        
        //local deb?
        guard let repo = package.sourceRepo, queue != .uninstallations else {
            return queuePackage(package, queue, detailPackage: detailPackage)
        }
        let sameSource = mainPackage.sourceRepo === repo
        let commercial = package.commercial || (sameSource && mainPackage.commercial) || repo.newestPackage(identifier: package.package)?.commercial == true
        guard commercial, !(sameSource && hasPurchased) else {
            return queuePackage(package, queue, detailPackage: detailPackage)
        }
        
        PaymentManager.shared.getPaymentProvider(for: repo) { error, provider in
            if let error = error {
                self.presentAlert(paymentError: error, title: String(localizationKey: "Purchase_Auth_Complete_Fail.Title", type: .error))
                return
            }
            guard let provider = provider else {
                self.presentAlert(paymentError: .noPaymentProvider, title: String(localizationKey: "Purchase_Auth_Complete_Fail.Title", type: .error))
                return
            }

            if !provider.isAuthenticated {
                return self.authenticate(provider: provider, package: package, completion: {
                    self.requestQueuePackage(package: package, queue: queue, detailPackage: detailPackage)
                })
            }
            
            self.updatePurchaseStatus(provider, package) { purchased in
                guard self.transactionAvailable(for: detailPackage) else { return }
                if purchased {
                    NSLog("SileoLog: updatePurchaseStatus add(package=\(package))")
                    self.queuePackage(package, queue, detailPackage: detailPackage)
                } else {
                    self.initatePurchase(provider: provider, package: package, queue: queue, detailPackage: detailPackage)
                }
            }
        }
    }
    
    private func updatePurchaseStatus(_ provider: PaymentProvider, _ package: Package, _ completion: ((Bool) -> Void)?) {
        provider.getPackageInfo(forIdentifier: package.package) { error, info in
            if let error = error {
                return self.presentAlert(paymentError: error, title: String(localizationKey: "Purchase_Auth_Complete_Fail.Title", type: .error))
            }
            guard let info = info else {
                return self.presentAlert(paymentError: .invalidResponse, title: String(localizationKey: "Purchase_Auth_Complete_Fail.Title", type: .error))
            }
            if !info.available {
                return self.presentAlert(paymentError: PaymentError(message: String(localizationKey: "Package_Unavailable")),
                                  title: String(localizationKey: "Purchase_Auth_Complete_Fail.Title", type: .error))
            }
            
            if self.package?.package == package.package, self.package?.sourceRepo === package.sourceRepo { self.paymentInfo = info }
            
            completion?(info.purchased)
            return
        }
    }
    
    private func initatePurchase(provider: PaymentProvider, package: Package, queue: DownloadManagerQueue, detailPackage: Package?) {
        provider.initiatePurchase(forPackageIdentifier: package.package) { error, status, actionURL in
            if let error = error {
                if error.shouldInvalidate {
                    self.authenticate(provider: provider, package: package, completion: {
                        self.requestQueuePackage(package: package, queue: queue, detailPackage: detailPackage)
                    })
                    return
                }
                return self.presentAlert(paymentError: error, title: String(localizationKey: "Purchase_Initiate_Fail.Title", type: .error))
            }
            if status == .immediateSuccess {
                //it's necessary to check the purchase status again?
                //return return self.requestQueuePackage(package: package, queue: queue, detailPackage: detailPackage)
                
                self.updatePurchaseStatus(provider, package, nil) //update button info
                return self.queuePackage(package, queue, detailPackage: detailPackage)
            }
            else if status == .actionRequired {
                DispatchQueue.main.async {
                    PaymentAuthenticator.shared.handlePayment(actionURL: actionURL!, provider: provider, window: self.window) { error, success in
                        if let error = error {
                            let title = String(localizationKey: "Purchase_Complete_Fail.Title", type: .error)
                            return self.presentAlert(paymentError: error, title: title)
                        }
                        if success {
                            //it's necessary to check the purchase status again?
                            //return return self.requestQueuePackage(package: package, queue: queue, detailPackage: detailPackage)
                            
                            self.updatePurchaseStatus(provider, package, nil) //update button info
                            return self.queuePackage(package, queue, detailPackage: detailPackage)
                        }
                    }
                }
            }
        }
    }
    
    private func authenticate(provider: PaymentProvider, package: Package, completion:@escaping ()->Void) {
        DispatchQueue.main.async {
            PaymentAuthenticator.shared.authenticate(provider: provider, window: self.window) { error, success in
                if let error = error {
                    return self.presentAlert(paymentError: error, title: String(localizationKey: "Purchase_Auth_Complete_Fail.Title", type: .error))
                }
                if success {
                    return completion()
                }
            }
        }
    }
    
    private func presentAlert(paymentError: PaymentError?, title: String) {
        SileoAppDelegate.presentController(PaymentError.alert(for: paymentError, title: title))
    }
    
    private func hapticResponse() {
        if #available(iOS 13, *) {
            let generator = UIImpactFeedbackGenerator(style: .soft)
            generator.impactOccurred()
        } else {
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
        }
    }
}

/// Runs one archive export and presents its progress and results from a stable
/// host controller. The detail page and list context menus share this flow.
final class PackageArchiveDownload {
    private var export: PackageArchiveExport?

    var isDownloading: Bool { export != nil }

    func cancel() {
        export?.cancel()
        export = nil
    }

    func start(package: Package, from presenter: UIViewController, anchor: @escaping () -> UIView?) {
        guard export == nil, let repo = package.sourceRepo else { return }
        let request = PackageArchiveExport()
        export = request
        // Resolve the popover anchor now; the source cell may be reused by the
        // time a download finishes.
        let source = anchor()
        let title = String(localizationKey: "Download Package")
        let alert = UIAlertController(title: title, message: String(localizationKey: "Loading"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localizationKey: "Cancel"), style: .cancel) { [weak self] _ in
            request.cancel()
            if self?.export === request { self?.export = nil }
        })
        // The list already presents its search controller while searching, so
        // wait for any dismissing sheet and use the deepest live controller.
        present(alert, from: presenter, retries: 3, onUnavailable: { [weak self] in
            if self?.export === request { self?.export = nil }
        }) { [weak self, weak alert, weak presenter] host in
            guard let self = self, self.export === request else { return }
            guard let alert = alert else {
                self.export = nil
                return
            }
            request.download(package: package, repo: repo, progress: { [weak alert] update in
                alert?.message = update.expected > 0 ? "\(Int(update.fractionCompleted * 100))%" :
                    ByteCountFormatter.string(fromByteCount: update.total, countStyle: .file)
            }, completion: { [weak self, weak alert, weak presenter, weak host] result in
                guard let self = self, self.export === request else { return }
                guard let alert = alert, alert.presentingViewController != nil, !alert.isBeingDismissed else {
                    self.export = nil
                    return
                }
                alert.dismiss(animated: true) { [weak self, weak presenter, weak host] in
                    guard let self = self, self.export === request else { return }
                    self.export = nil
                    guard let presenter = presenter,
                          let host = self.resultHost(from: presenter, preferring: host) else { return }
                    switch result {
                    case .success(let archive):
                        host.present(self.shareSheet(for: archive, from: host, anchor: source), animated: true)
                    case .failure(let error):
                        let failure = UIAlertController(title: title, message: error.localizedDescription, preferredStyle: .alert)
                        failure.addAction(UIAlertAction(title: String(localizationKey: "OK"), style: .default))
                        host.present(failure, animated: true)
                    }
                }
            })
        }
    }

    /// Presents the progress alert from the deepest controller that can still
    /// show it. A sheet that is dismissing is skipped on a later main-queue turn.
    private func present(_ alert: UIAlertController, from presenter: UIViewController, retries: Int,
                         onUnavailable: @escaping () -> Void,
                         completion: @escaping (UIViewController) -> Void) {
        guard let host = presentationHost(from: presenter) else {
            guard retries > 0 else {
                onUnavailable()
                return
            }
            DispatchQueue.main.async { [weak self, weak presenter, weak alert] in
                guard let self = self, let presenter = presenter, let alert = alert else {
                    onUnavailable()
                    return
                }
                self.present(alert, from: presenter, retries: retries - 1, onUnavailable: onUnavailable, completion: completion)
            }
            return
        }
        host.present(alert, animated: true) { completion(host) }
    }

    /// Follows the presentation chain to the topmost controller that is not
    /// leaving the window, mirroring where UIKit would put a new modal.
    private func presentationHost(from presenter: UIViewController) -> UIViewController? {
        var host = presenter
        while let presented = host.presentedViewController {
            guard !presented.isBeingDismissed else { return nil }
            host = presented
        }
        return host.viewIfLoaded?.window != nil && !host.isBeingPresented ? host : nil
    }

    /// Keeps the progress alert's host for the result when it is still live,
    /// otherwise resolves a fresh host from the presenter that started the flow.
    private func resultHost(from presenter: UIViewController, preferring host: UIViewController?) -> UIViewController? {
        if let host = host, host.presentedViewController == nil,
           !host.isBeingDismissed, host.viewIfLoaded?.window != nil {
            return host
        }
        return presentationHost(from: presenter)
    }

    private func shareSheet(for archive: ExportedPackageArchive, from presenter: UIViewController, anchor: UIView?) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [archive.url], applicationActivities: nil)
        if let anchor = anchor, anchor.window != nil {
            sheet.popoverPresentationController?.sourceView = anchor
            sheet.popoverPresentationController?.sourceRect = anchor.bounds
        } else {
            let bounds = presenter.view.bounds
            sheet.popoverPresentationController?.sourceView = presenter.view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
        }
        // The recipient can read the file asynchronously until the activity completes.
        sheet.completionWithItemsHandler = { _, _, _, _ in withExtendedLifetime(archive) {} }
        return sheet
    }
}
