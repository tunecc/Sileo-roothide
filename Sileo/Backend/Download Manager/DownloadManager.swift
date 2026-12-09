//
//  DownloadManager.swift
//  Sileo
//
//  Created by CoolStar on 8/2/19.
//  Copyright © 2022 Sileo Team. All rights reserved.
//

import Foundation
import Evander

public enum DownloadManagerQueue: Int {
    case upgrades
    case installations
    case uninstallations
    case installdeps
    case uninstalldeps
    case none
}

final class DownloadManager {
    public static let lockStateChangeNotification = Notification.Name("SileoDownloadManagerLockStateChanged")
    
    private static let aptQueueContext = 50
    private static let aptQueueKey = DispatchSpecificKey<Int>()
    public static let aptQueue: DispatchQueue = {
        let queue = DispatchQueue(label: "Sileo.AptQueue", qos: .userInteractive)
        queue.setSpecific(key: aptQueueKey, value: aptQueueContext)
        return queue
    }()
    
    enum Error: LocalizedError {
        case hashMismatch(packageHash: String, refHash: String)
        case untrustedPackage(packageID: String)
        case debugNotAllowed
        
        public var errorDescription: String? {
            switch self {
            case let .hashMismatch(packageHash, refHash):
                return String(format: String(localizationKey: "Download_Hash_Mismatch", type: .error), packageHash, refHash)
            case let .untrustedPackage(packageID):
                return String(format: String(localizationKey: "Untrusted_Package", type: .error), packageID)
            case .debugNotAllowed:
                return "Packages cannot be added to the queue during install"
            }
        }
    }
    
    enum PackageHashType: String, CaseIterable {
        case sha256
        case sha512
        
        var hashType: HashType {
            switch self {
            case .sha256: return .sha256
            case .sha512: return .sha512
            }
        }
    }
    
    public static let shared = DownloadManager()

    public var aptRunning = false
    public var aptFinished = false
    public var queueRunning = false
    public var totalProgress = CGFloat(0)
    
//    private static let dataQueueContext = 50
//    private static let dataQueueKey = DispatchSpecificKey<Int>()
//    private static let dataQueue: DispatchQueue = {
//        let queue = DispatchQueue(label: "Sileo.dataQueue", qos: .userInitiated)
//        queue.setSpecific(key: dataQueueKey, value: dataQueueContext)
//        return queue
//    }()
        private static let dataQueueContext = aptQueueContext
        private static let dataQueueKey = aptQueueKey
        private static let dataQueue = aptQueue
    
    struct TSyncVars {
        public var upgrades = SafeSet<DownloadPackage>(queue: dataQueue, key: dataQueueKey, context: dataQueueContext)
        public var installations = SafeSet<DownloadPackage>(queue: dataQueue, key: dataQueueKey, context: dataQueueContext)
        public var uninstallations = SafeSet<DownloadPackage>(queue: dataQueue, key: dataQueueKey, context: dataQueueContext)
        public var installdeps = SafeSet<DownloadPackage>(queue: dataQueue, key: dataQueueKey, context: dataQueueContext)
        public var uninstalldeps = SafeSet<DownloadPackage>(queue: dataQueue, key: dataQueueKey, context: dataQueueContext)
        public var errors = SafeSet<APTBrokenPackage>(queue: dataQueue, key: dataQueueKey, context: dataQueueContext)
        
        public var queuedDownloads = SafeDictionary<String,Download>(queue: dataQueue, key: dataQueueKey, context: dataQueueContext)
        public var cachedDownloadFiles = SafeArray<URL>(queue: dataQueue, key: dataQueueKey, context: dataQueueContext)
        
        public var repoDownloadOverrideProviders = SafeDictionary<String, Set<AnyHashable>>(queue: dataQueue, key: dataQueueKey, context: dataQueueContext)
    }
    
    public var vars = TSyncVars()
    
    public lazy var viewController: DownloadsTableViewController = DownloadsTableViewController(nibName: "DownloadsTableViewController", bundle: nil)
    
    public var currentDownloads = 0
    public var maxParallelDownloads = 5
    public var currentDownloadSession:UInt32 = 0
    
    public func installingPackages() -> Int {
        self.vars.upgrades.count + self.vars.installations.count + self.vars.installdeps.count
    }
    
    public func uninstallingPackages() -> Int {
        self.vars.uninstallations.count + self.vars.uninstalldeps.count
    }
    
    public func operationCount() -> Int {
        self.vars.upgrades.count + self.vars.installations.count + self.vars.uninstallations.count + self.vars.installdeps.count + self.vars.uninstalldeps.count
    }
        
    public func downloadingPackages() -> Int {
        var downloadsCount = 0
        for keyValue in self.vars.queuedDownloads.raw where keyValue.value.progress < 1 {
            downloadsCount += 1
        }
        return downloadsCount
    }
    
    public func readyPackages() -> Int {
        var readyCount = 0
        for keyValue in self.vars.queuedDownloads.raw {
            let download = keyValue.value
            if download.progress == 1 && download.success == true {
                readyCount += 1
            }
        }
        return readyCount
    }
    
    public func verifyComplete() -> Bool {
        let allRawDownloads = self.vars.upgrades.raw.union(self.vars.installations.raw).union(self.vars.installdeps.raw)
        for dlPackage in allRawDownloads {
            guard let download = self.vars.queuedDownloads[dlPackage.package.package],
                  download.success else { return false }
        }
        return true
    }
    
    private func startPackageDownload(download: Download) {
        NSLog("SileoLog: startPackageDownload \(download.package.package)")
        
        let package = download.package
        
        // If it's a local file we can verify it immediately
        if package.local_deb != nil {
            if self.verifyLocalPackage(package: package) {
                download.progress = 1
                download.success = true
                download.completed = true
            } else {
                download.failureReason = String(localizationKey: "Unknown", type: .error)
            }
            
            self.viewController.updateDownloadStatus(download: download)
            
            NSLog("SileoLog: startMoreDownloads (startPackageDownload) 1")
            self.currentDownloads -= 1
            self.startMoreDownloads()
            return
        }
        
        guard let filename = package.filename, let repo = package.sourceRepo, let repoURL = URL(string: repo.rawURL) else {
            
            download.failureReason = String(localizationKey: "Unknown", type: .error)
            
            self.viewController.updateDownloadStatus(download: download)
            
            NSLog("SileoLog: startMoreDownloads (startPackageDownload) 2")
            self.currentDownloads -= 1
            self.startMoreDownloads()
            
            return
        }
        
        download.beginBackgroundTask()
        
        var packageURL = filename
        if !packageURL.hasPrefix("https://") && !packageURL.hasPrefix("http://") {
            packageURL = repoURL.appendingPathComponent(filename).absoluteString
        }
        
        download.started = true
        self.viewController.updateDownloadStatus(download: download)
        
        // See if theres an overriding web URL for downloading the package from
        self.overrideDownloadURL(package: package, repo: repo) { errorMessage, overrideURL in DownloadManager.aptQueue.async {
            if overrideURL == nil && errorMessage != nil {
                
                download.endBackgroundTask()
                
                download.failureReason = errorMessage
                
                self.viewController.updateDownloadStatus(download: download)
                
                NSLog("SileoLog: startMoreDownloads (startPackageDownload) 3")
                self.currentDownloads -= 1
                self.startMoreDownloads()
                
                return
            }
            
            let downloadURL = overrideURL ?? URL(string: packageURL)
            
            download.task = RepoManager.shared.queue(from: downloadURL, progress: { task, progress in DownloadManager.aptQueue.async {
                NSLog("SileoLog: download progress \(task.task)")
                
                guard download.session == self.currentDownloadSession else {
                    return
                }
                
                download.message = nil
                download.progress = CGFloat(progress.fractionCompleted)
                download.totalBytesWritten = progress.total
                download.totalBytesExpectedToWrite = progress.expected
                
                self.viewController.updateDownloadStatus(download: download)
                
            }}, success: { task, status, fileURL in DownloadManager.aptQueue.async {
                NSLog("SileoLog: download success \(task.task)")
                
                download.endBackgroundTask()
                
                guard download.session == self.currentDownloadSession else {
                    try? FileManager.default.removeItem(at: fileURL)
                    return
                }
                
                let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
                let fileSize = attributes?[FileAttributeKey.size] as? Int
                let fileSizeStr = String(format: "%ld", fileSize ?? 0)
                
                download.message = nil
                if fileSizeStr != package.size {
                    download.failureReason = String(format: String(localizationKey: "Download_Size_Mismatch", type: .error),
                                                    package.size ?? "nil", fileSizeStr)
                    download.success = false
                    download.progress = 0
                    
                } else {
                    
                    do {
                        download.success = try self.verifyRepoPackage(package: package, fileURL: fileURL)
                        download.progress = 1
                    } catch let error {
                        download.success = false
                        download.progress = 0
                        download.failureReason = error.localizedDescription
                    }
                    
#if TARGET_SANDBOX || targetEnvironment(simulator)
                    try? FileManager.default.removeItem(at: fileURL)
#endif
                }
                
                self.viewController.updateDownloadStatus(download: download)
                
                NSLog("SileoLog: startMoreDownloads (startPackageDownload) 4")
                self.currentDownloads -= 1
                self.startMoreDownloads()
                
            }}, failure: { task, statusCode, error in DownloadManager.aptQueue.async {
                NSLog("SileoLog: download failure \(task?.task)")
                
                download.endBackgroundTask()
                
                guard download.session == self.currentDownloadSession else {
                    return
                }
                
                download.failureReason = error?.localizedDescription ?? String(format: String(localizationKey: "Download_Failing_Status_Code", type: .error), statusCode)
                download.message = nil
                
                self.viewController.updateDownloadStatus(download: download)
                
                NSLog("SileoLog: startMoreDownloads (startPackageDownload) 5")
                self.currentDownloads -= 1
                self.startMoreDownloads()
                
            }}, waiting: { task, message in DownloadManager.aptQueue.async {
                NSLog("SileoLog: download waiting \(task.task)")
                
                guard download.session == self.currentDownloadSession else {
                    return
                }
                
                download.message = message
                self.viewController.updateDownloadStatus(download: download)
            }})
            
            download.task?.resume()
        }}
    }
    
    private func startMoreDownloads() {
        NSLog("SileoLog: startMoreDownloads")
//        Thread.callStackSymbols.forEach{NSLog("SileoLog: callstack=\($0)")}
        DownloadManager.aptQueue.async { [self] in
            guard self.currentDownloadSession != 0 else { return }
            // We don't want more than one download at a time
            guard currentDownloads <= maxParallelDownloads else { return }
            // Get a list of downloads that need to take place
            let allRawDownloads = self.vars.upgrades.raw.union(self.vars.installations.raw).union(self.vars.installdeps.raw)
            for dlPackage in allRawDownloads {
                // Get the download object, we don't want to create multiple
                let download: Download
                let package = dlPackage.package
                if let tmp = self.vars.queuedDownloads[package.package] {
                    download = tmp
                } else {
                    download = Download(package: package, session: self.currentDownloadSession)
                    self.vars.queuedDownloads[package.package] = download
                }
                
                // Means download has already started / completed
                if download.queued { continue }
                download.queued = true
                
                currentDownloads += 1
                startPackageDownload(download: download)
                
                guard currentDownloads <= maxParallelDownloads else { break }
            }
        }
    }
    
    public func startDownloads() {
        DownloadManager.aptQueue.async {
            assert(self.currentDownloadSession == 0)
            self.currentDownloadSession = arc4random()
            NSLog("SileoLog: startMoreDownloads (startDownloads)")
            self.startMoreDownloads()
        }
    }
    
    public func retryDownload(package: String) {
        NSLog("SileoLog: startMoreDownloads (retryDownload)")
        self.vars.queuedDownloads.removeValue(forKey: package)
        self.startMoreDownloads()
    }
 
    public func queuedDownload(package: String) -> Download? {
        self.vars.queuedDownloads[package]
    }
    
    private func aptEncoded(string: String, isArch: Bool) -> String {
        var encodedString = string.replacingOccurrences(of: "_", with: "%5f")
        encodedString = encodedString.replacingOccurrences(of: ":", with: "%3a")
        if isArch {
            encodedString = encodedString.replacingOccurrences(of: ".", with: "%2e")
        }
        return encodedString
    }
    
    private func verifyLocalPackage(package: Package) -> Bool {
        let packageID = aptEncoded(string: package.package, isArch: false)
        let version = aptEncoded(string: package.version, isArch: false)
        let architecture = aptEncoded(string: package.architecture ?? "", isArch: true)
        
        let destFileName = "\(CommandPath.prefix)/var/cache/apt/archives/\(packageID)_\(version)_\(architecture).deb"
        let destURL = URL(fileURLWithPath: destFileName)
        
        guard let local_deb = package.local_deb else { return false }
        
        moveFileAsRoot(from: URL(fileURLWithPath: local_deb), to: URL(fileURLWithPath: destFileName))
        
        guard FileManager.default.fileExists(atPath: destFileName) else { return false }
        if let digest = package.convertedSHA256 {
            guard destURL.hash(ofType: .sha256) == digest else { return false }
            if let workspace = package.conversionWorkspace {
                do { try workspace.remove() } catch { NSLog("Conversion cleanup: %@", error.localizedDescription) }
                package.conversionWorkspace = nil
            }
        }
        
        self.vars.cachedDownloadFiles.append(URL(fileURLWithPath: local_deb))
        package.local_deb = destFileName
        
        return true
    }
    
    private func validateRepositoryArchive(package: Package, fileURL: URL) throws {
        let packageControl = package.rawControl
    
        let supportedHashTypes = PackageHashType.allCases.compactMap { type in packageControl[type.rawValue].map { (type, $0) } }
        let packageContainsHashes = !supportedHashTypes.isEmpty
        
        guard packageContainsHashes else {
            throw Error.untrustedPackage(packageID: package.package)
        }
        
        var badHash = ""
        var badRefHash = ""
        
        let packageIsValid = supportedHashTypes.allSatisfy {
            let hash = $1
            guard let refHash = fileURL.hash(ofType: $0.hashType) else { return false }
          
            if hash != refHash {
                badHash = hash
                badRefHash = refHash
                return false
            } else {
                return true
            }
        }
        guard packageIsValid else {
            throw Error.hashMismatch(packageHash: badHash, refHash: badRefHash)
        }
    }

    private func verifyRepoPackage(package: Package, fileURL: URL) throws -> Bool {
        try validateRepositoryArchive(package: package, fileURL: fileURL)

        #if !TARGET_SANDBOX && !targetEnvironment(simulator)
        let packageID = aptEncoded(string: package.package, isArch: false)
        let version = aptEncoded(string: package.version, isArch: false)
        let architecture = aptEncoded(string: package.architecture ?? "", isArch: true)
        
        let destFileName = "\(CommandPath.prefix)/var/cache/apt/archives/\(packageID)_\(version)_\(architecture).deb"
        let destURL = URL(fileURLWithPath: destFileName)

        moveFileAsRoot(from: fileURL, to: destURL)
        #endif
        self.vars.cachedDownloadFiles.append(fileURL)
        return true
    }
    
    //running in aptQueue
    private func recheckTotalOps() throws {
        NSLog("SileoLog: recheckTotalOps")
        if Thread.isMainThread {
            fatalError("This cannot be called from the main thread!")
        }
        
        // Clear any current depends
        self.vars.installdeps.removeAll()
        self.vars.uninstalldeps.removeAll()
        self.vars.errors.removeAll()
        
        // Get a total of depends to be installed and break if empty
        let installationsAndUpgrades = self.vars.installations.raw.union(self.vars.upgrades.raw)
        guard !(installationsAndUpgrades.isEmpty && self.vars.uninstallations.isEmpty) else {
            return
        }

        do {
            // Run the dep accelerator for any packages that have not already been cared about
            try DependencyResolverAccelerator.shared.getDependencies(packages: installationsAndUpgrades.map { $0.package })
        } catch {
            throw error
        }
        #if TARGET_SANDBOX || targetEnvironment(simulator)
        return
        #endif
        var aptOutput: APTOutput
        do {
            // Get the full list of packages to be installed and removed from apt
            aptOutput = try APTWrapper.operationList(installList: installationsAndUpgrades, removeList: self.vars.uninstallations.raw)
            NSLog("SileoLog: aptOutput=\(aptOutput.operations), \(aptOutput.conflicts)")
        } catch {
            throw error
        }
        
        // Get every package to be uninstalled
        var uninstallIdentifiers = [String]()
        for operation in aptOutput.operations where operation.type == .remove {
            uninstallIdentifiers.append(operation.packageID)
        }
        
        var uninstallations = self.vars.uninstallations.raw
        let rawUninstalls = PackageListManager.shared.packages(identifiers: uninstallIdentifiers, sorted: false, packages: Array(PackageListManager.shared.installedPackages.values))
        guard rawUninstalls.count == uninstallIdentifiers.count else {
            rawUninstalls.map({NSLog("SileoLog: rawUninstalls=\($0.package) \($0.package)")})
            uninstallIdentifiers.map({NSLog("SileoLog: uninstallIdentifiers=\($0)")})
            throw APTParserErrors.blankJsonOutput(error: "Uninstall Identifiers Mismatch")
        }
        var uninstallDeps = Set<DownloadPackage>(rawUninstalls.compactMap { DownloadPackage(package: $0) })
        
        // Get the list of packages to be installed, including depends
        var installDepOperation = [String: (String, [String])]()
        for operation in aptOutput.operations where operation.type == .install {

            //there may be multiple repos in the release: \
            //{"Version":"2021.07.18","Package":"chariz-keyring","Release":"192.168.2.171, local-deb [all]","Type":"Inst"}
            //{"Version":"62","Package":"lsof","Release":"roothide.github.io, iosjb.top [iphoneos-arm64e]","Type":"Inst"}
            //{"Version":"0.3.8","Package":"com.nan.dpkg-fill","Release":"invalidunit.github.io [iphoneos-arm64e]","Type":"Inst"}
            
            var hosts = [String]()
            if let releases = operation.release?.split(separator: ",") {
                for release in releases {
                    guard let host = release.trimmingCharacters(in: .whitespaces).split(separator: " ").first else { continue }
                    hosts.append(String(host))
                }
            }

            installDepOperation[operation.packageID] = (operation.version, hosts)
        }
        NSLog("SileoLog: installDepOperation=\(installDepOperation)")
        var rawInstalls = ContiguousArray<Package>()
        for (packageID, (packageVersion,hosts)) in installDepOperation {
                
            if let pinned = installationsAndUpgrades.first(where: { $0.package.package == packageID && $0.package.convertedSHA256 != nil })?.package {
                guard pinned.version == packageVersion, pinned.local_deb != nil, checkRootHide(pinned) else {
                    throw APTParserErrors.blankJsonOutput(error: "Converted package identity changed during dependency resolution")
                }
                rawInstalls.append(pinned)
            } else if hosts.contains("local-deb") {
                if let localPackage = PackageListManager.shared.localPackages[packageID] {
                    if checkRootHide(localPackage) {
                        if localPackage.version == packageVersion {
                            NSLog("SileoLog: using local package=\(localPackage.package),\(localPackage.version),\(localPackage.local_deb)")
                            rawInstalls.append(localPackage)
                        }
                    }
                }
            } else {
                //hosts may be empty?
                hostLoop: for host in hosts {
                    // there may be multiple repos with the same host
                    for repo in RepoManager.shared.repoList where repo.url?.host == host {
                        if let repoPackage = repo.getPackage(identifier: packageID, version: packageVersion)
                        {
                            NSLog("SileoLog: using repoPackage=\(repoPackage.package),\(repoPackage.version),\(repoPackage.sourceRepo?.url)")
                            if checkRootHide(repoPackage) {
                                rawInstalls.append(repoPackage)
                                break hostLoop
                            }
                        }
                    }
                }
            }
        }
        
        rawInstalls.map({NSLog("SileoLog: rawInstalls: \($0.package)=\($0.version) \($0.local_deb ?? $0.sourceRepo?.url)")})

        guard rawInstalls.count == installDepOperation.count else {
            throw APTParserErrors.blankJsonOutput(error: "Install Identifier Mismatch for Identifiers")
        }
        var installDeps = Set<DownloadPackage>(rawInstalls.compactMap { DownloadPackage(package: $0) })
        var installations = self.vars.installations.raw
        var upgrades = self.vars.upgrades.raw

        //Remove the package resolved by apt from the user-specified installation packages
        if aptOutput.conflicts.isEmpty {
            installations.removeAll { uninstallDeps.contains($0) }
            uninstallations.removeAll { installDeps.contains($0) }
            
            installations.removeAll { !installDeps.contains($0) }
            upgrades.removeAll { !installDeps.contains($0) }
            uninstallations.removeAll { !uninstallDeps.contains($0) }
            uninstallDeps.removeAll { uninstallations.contains($0) }
            installDeps.removeAll { installations.contains($0) }
            installDeps.removeAll { upgrades.contains($0) }
        }
  
        let retained = installations.union(upgrades).union(installDeps)
        for removed in installationsAndUpgrades.subtracting(retained) { releaseConversion(removed.package) }
        self.vars.upgrades.setTo(upgrades)
        self.vars.installations.setTo(installations)
        self.vars.installdeps.setTo(installDeps)
        self.vars.uninstallations.setTo(uninstallations)
        self.vars.uninstalldeps.setTo(uninstallDeps)
        self.vars.errors.setTo(Set<APTBrokenPackage>(aptOutput.conflicts))
        
        NSLog("SileoLog: upgrades=\(self.vars.upgrades.count), installations=\(self.vars.installations.count), installdeps=\(self.vars.installdeps.count) uninstallations=\(self.vars.uninstallations.count) uninstalldeps=\(self.vars.uninstalldeps.count) errors=\(self.vars.errors.count)")
        for p in self.vars.upgrades.raw { NSLog("SileoLog: self.upgrades: \(p.package.package)=\(p.package.version), \(p.package.local_deb ?? p.package.sourceRepo?.url)") }
        for p in self.vars.installations.raw { NSLog("SileoLog: self.installations: \(p.package.package)=\(p.package.version), \(p.package.local_deb ?? p.package.sourceRepo?.url)") }
        for p in self.vars.installdeps.raw { NSLog("SileoLog: self.installdeps: \(p.package.package)=\(p.package.version), \(p.package.local_deb ?? p.package.sourceRepo?.url)") }
        for p in self.vars.uninstallations.raw { NSLog("SileoLog: self.uninstallations: \(p.package.package)=\(p.package.version), \(p.package.local_deb ?? p.package.sourceRepo?.url)") }
        for p in self.vars.uninstalldeps.raw { NSLog("SileoLog: self.uninstalldeps: \(p.package.package)=\(p.package.version), \(p.package.local_deb ?? p.package.sourceRepo?.url)") }
    }
    
    private func checkInstalled()
    {
        var reinstallPackages = [Package]()
        var uninstallPackages = [Package]()

        let installedPackages = PackageListManager.shared.installedPackages.values
        for package in installedPackages
        {
            if package.eFlag == .reinstreq {
                reinstallPackages.append(package)
            } else if package.eFlag == .ok {
                if package.wantInfo == .deinstall || package.wantInfo == .purge {
                    uninstallPackages.append(package)
                } else if package.status == .halfconfigured || package.status == .unpacked || package.status == .halfinstalled {
                    if package.essential == "yes" {
                        reinstallPackages.append(package)
                    } else {
                        /* remove broken packages(status=unpacked) so that apt can correctly resolve the dependencies of the packages to be installed. */
                        uninstallPackages.append(package)
                    }
                }
            }
        }

        for package in reinstallPackages {
            guard let newestPackage = PackageListManager.shared.newestPackage(identifier: package.package, repoContext: nil) else {
                uninstallPackages.append(package)
                continue
            }

            if !checkRootHide(newestPackage) {
                uninstallPackages.append(package)
                continue
            }

            let downloadPackage = DownloadPackage(package: newestPackage)

            if !self.vars.installations.contains(downloadPackage) && !self.vars.uninstallations.contains(downloadPackage) {
                NSLog("SileoLog: wantInfo \(downloadPackage.package.package) = \(downloadPackage.package.wantInfo.rawValue)")
                self.vars.installations.insert(downloadPackage)
            }
        }

        for package in uninstallPackages
        {
            let downloadPackage = DownloadPackage(package: package)
            if !self.vars.installations.contains(downloadPackage) && !self.vars.uninstallations.contains(downloadPackage) {
                NSLog("SileoLog: wantInfo \(downloadPackage.package.package) = \(downloadPackage.package.wantInfo.rawValue)")
                self.vars.uninstallations.insert(downloadPackage)
            }
        }
    }
    
    public func cancelDownloads() {
        if DispatchQueue.getSpecific(key: DownloadManager.aptQueueKey) == DownloadManager.aptQueueContext {
            DownloadManager.shared.currentDownloadSession = 0
        } else {
            DownloadManager.aptQueue.sync {
                DownloadManager.shared.currentDownloadSession = 0
            }
        }
        
        for download in self.vars.queuedDownloads.raw.values {
            download.task?.cancel()
            download.endBackgroundTask()
        }
        //how about cachedDownloadFiles?
        self.vars.queuedDownloads.removeAll()
        currentDownloads = 0
    }
    
    public func removeAllItems() {
        NSLog("SileoLog: DownloadManager.removeAllItems")
        for item in vars.installations.raw.union(vars.upgrades.raw) { releaseConversion(item.package) }
        self.vars.upgrades.removeAll()
        self.vars.installdeps.removeAll()
        self.vars.installations.removeAll()
        self.vars.uninstalldeps.removeAll()
        self.vars.uninstallations.removeAll()
        self.vars.errors.removeAll()
        self.cancelDownloads()
    }
    
    public func reloadData(recheckPackages: Bool) {
        reloadData(recheckPackages: recheckPackages, completion: nil)
    }
    
    public func reloadData(recheckPackages: Bool, completion: (() -> Void)?) {
        NSLog("SileoLog: DownloadManager.reloadData \(recheckPackages) \(completion)")
        assert(recheckPackages==true)
        
        DownloadManager.aptQueue.async { [self] in
            assert(queueRunning==false)
            
            do {
                self.checkInstalled()
                try self.recheckTotalOps()
            } catch {
                removeAllItems()
                checkInstalled()
                TabBarController.singleton?.displayError(error.localizedDescription)
            }
            
            DispatchQueue.main.async {
                self.viewController.reloadData()
                TabBarController.singleton?.updatePopup(completion: completion)
                NotificationCenter.default.post(name: PackageListManager.stateChange, object: nil)
            }
        }
    }
    
    public func findDownloadPackage(package: Package) -> DownloadPackage? {
        let downloadPackage = DownloadPackage(package: package)
        if let found = self.vars.installations.filter( { $0.package.package == package.package }).first {
            return found
        } else if let found = self.vars.uninstallations.filter( { $0.package.package == package.package }).first {
            return found
        } else if let found = self.vars.upgrades.filter( { $0.package.package == package.package }).first {
            return found
        } else if let found = self.vars.installdeps.filter( { $0.package.package == package.package }).first {
            return found
        } else if let found = self.vars.uninstalldeps.filter( { $0.package.package == package.package }).first {
            return found
        }
        return nil
    }
    
    public func find(package: Package) -> DownloadManagerQueue {
        let downloadPackage = DownloadPackage(package: package)
        if self.vars.installations.contains(downloadPackage) {
            return .installations
        } else if self.vars.uninstallations.contains(downloadPackage) {
            return .uninstallations
        } else if self.vars.upgrades.contains(downloadPackage) {
            return .upgrades
        } else if self.vars.installdeps.contains(downloadPackage) {
            return .installdeps
        } else if self.vars.uninstalldeps.contains(downloadPackage) {
            return .uninstalldeps
        }
        return .none
    }
    
    public func find(package: String) -> DownloadManagerQueue {
        if self.vars.installations.contains(where: { $0.package.package == package }) {
            return .installations
        } else if self.vars.uninstallations.contains(where: { $0.package.package == package }) {
            return .uninstallations
        } else if self.vars.upgrades.contains(where: { $0.package.package == package }) {
            return .upgrades
        } else if self.vars.installdeps.contains(where: { $0.package.package == package }) {
            return .installdeps
        } else if self.vars.uninstalldeps.contains(where: { $0.package.package == package }) {
            return .uninstalldeps
        }
        return .none
    }
    
    public func remove(package: String) {
        for item in vars.installations.raw.union(vars.upgrades.raw) where item.package.package == package {
            releaseConversion(item.package)
        }
        self.vars.installations.remove { $0.package.package == package }
        self.vars.upgrades.remove { $0.package.package == package }
        self.vars.installdeps.remove { $0.package.package == package }
        self.vars.uninstallations.remove { $0.package.package == package }
        self.vars.uninstalldeps.remove { $0.package.package == package }
    }
    
    
    private func checkRootlessV2(package: Package, fileURL: URL) {
        NSLog("SileoLog: checkRootlessV2 \(package.package) \(fileURL)")
        
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try! FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false, attributes: nil)
        
        var (status, output, errorOutput) = spawn(command: CommandPath.dpkgdeb, args: ["dpkg-deb", "-R", rootfs(fileURL.path), rootfs(temp.path)], root: true)
        guard status==0 else {return}
        
        let controlFilePath = temp.path.appending("/DEBIAN/control")
        
        spawn(command: CommandPath.chmod, args: ["chmod", "0666", rootfs(controlFilePath)], root: true)
        spawn(command: CommandPath.chmod, args: ["chmod", "0777", rootfs(temp.path.appending("/DEBIAN"))], root: true)
        
        guard var controlFileData = try? String(contentsOfFile: controlFilePath, encoding: .utf8) else {
            NSLog("SileoLog: read err \(controlFilePath)")
            return
        }
        
        let pattern = "^Architecture:\\s*(.+)\\s*$"
        let regexp = try! NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        let range = NSRange(location: 0, length: controlFileData.count)
        let archNSRange = regexp.rangeOfFirstMatch(in: controlFileData, range: range)
        guard let archRange = Range(archNSRange, in: controlFileData) else { return }
        let archString = String(controlFileData[archRange])
        let archStringRange = NSRange(location: 0, length: archString.count)
        let origArch = regexp.stringByReplacingMatches(in: archString, range: archStringRange, withTemplate: "$1")
        
        controlFileData = regexp.stringByReplacingMatches(in: controlFileData, range: range, withTemplate: "Architecture: all")
        NSLog("SileoLog: origArch=\(origArch) controlFileData=\(controlFileData)")

        do {
            try controlFileData.write(toFile: controlFilePath, atomically: true, encoding: .utf8)
        } catch {
            NSLog("SileoLog: write err \(error)")
            return
        }
        
        spawn(command: CommandPath.chmod, args: ["chmod", "0644", rootfs(controlFilePath)], root: true)
        spawn(command: CommandPath.chmod, args: ["chmod", "0755", rootfs(temp.path.appending("/DEBIAN"))], root: true)
        
        var newPkgPath = temp.path
        if FileManager.default.fileExists(atPath: temp.path.appending("/var/jb")) {
            newPkgPath = temp.path.appending("/var/jb")
            spawn(command: CommandPath.mv, args: ["mv", "-f", rootfs(temp.path.appending("/DEBIAN")), rootfs(newPkgPath)], root: true)
        }
        
        let outPath = temp.path.appending(".deb")
        
        (status, output, errorOutput) = spawn(command: CommandPath.dpkgdeb, args: ["dpkg-deb", "-b", rootfs(newPkgPath), rootfs(outPath)], root: true)
        guard status==0 else {return}

        guard let newPackage = PackageListManager.shared.package(url: URL(fileURLWithPath: outPath)) else {
            return
        }
        
        if checkRootHide(newPackage) {
            newPackage.origArchitecture = origArch
            self.add(package: newPackage, queue: .installations) {
                self.reloadData(recheckPackages: true)
            }
        }
    }
    
    // Accessed on the main queue. A single card follows the current install.
    private var conversionCard: ConversionStatusCard?

    private func modes(for package: Package) -> [PackageConversionMode] {
        let id = "patches-" + package.package
        let version = PackageConversionMode.dynamic.outputVersion(for: package.version)
        let installed = PackageListManager.shared.installedPackage(identifier: id)
        let matched = (installed?.status == .installed && installed?.version == version) ||
            RepoManager.shared.activeRepoList().contains {
                guard let candidate = $0.getPackage(identifier: id, version: version) else { return false }
                return checkRootHide(candidate) && candidate.filename != nil
            }
        return PackageConversionMode.choices(for: package.architecture.flatMap(DPKGArchitecture.Architecture.init(rawValue:)),
                                             hasMatchingPatch: matched)
    }

    private func beginConversion(_ package: Package, completion: (() -> Void)?) {
        dispatchPrecondition(condition: .onQueue(.main))
        func text(_ key: String) -> String { String(localizationKey: key) }
        guard let window = UIApplication.shared.keyWindow else { return }
        guard conversionCard == nil else {
            let notice = UIAlertController(title: package.name, message: text("Conversion_Busy"), preferredStyle: .alert)
            notice.addAction(UIAlertAction(title: text("OK"), style: .default))
            SileoAppDelegate.presentController(notice)
            return
        }
        let card = ConversionStatusCard(package: package, host: window)
        conversionCard = card
        var source: PackageConversionWorkspace?
        func close() {
            card.display("", working: false)
            card.removeFromSuperview()
            self.conversionCard = nil
            if let source = source {
                do { try source.remove() } catch { NSLog("Conversion cleanup: %@", error.localizedDescription) }
            }
            source = nil
        }
        var cancelled = false
        var currentStage = ""
        func cancelWorking() {
            cancelled = true
            // Background workers own their input until their completion reaches the main queue.
            source = nil
            card.display(text("Conversion_Cancelling"), working: true)
        }
        func progress(_ message: String) {
            currentStage = message
            card.display(message, working: true)
            card.action(text("Cancel"), cancelWorking)
        }
        func discard(_ workspace: PackageConversionWorkspace) {
            do { try workspace.remove() } catch { NSLog("Conversion cleanup: %@", error.localizedDescription) }
        }
        func failed(_ detail: String, mode: PackageConversionMode) {
            card.displayFailure(stage: currentStage, detail: detail)
            card.action(text("Conversion_Retry")) { run(mode) }
            let options = self.modes(for: package)
            if options.contains(where: { $0 != mode }) {
                card.action(text("Conversion_Options")) {
                    card.displayFailure(stage: currentStage, detail: detail)
                    for choice in options { card.action(text(choice.label)) { run(choice) } }
                    card.action(text("Cancel"), close)
                }
            }
            card.action(text("Cancel"), close)
        }
        func run(_ mode: PackageConversionMode) {
            guard !self.queueRunning, self.modes(for: package).contains(mode) else {
                failed(text("Conversion_Unavailable"), mode: mode)
                return
            }
            func transform(_ workspace: PackageConversionWorkspace) {
                progress(text("Conversion_Working"))
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        if package.local_deb == nil {
                            do { try self.validateRepositoryArchive(package: package, fileURL: workspace.input) }
                            catch {
                                DispatchQueue.main.async {
                                    discard(workspace)
                                    source = nil
                                    if cancelled { close() } else { failed(error.localizedDescription, mode: mode) }
                                }
                                return
                            }
                        }
                        let converted = try self.convertArchive(workspace, package: package, mode: mode) {
                            DispatchQueue.main.async { if !cancelled { progress(text("Conversion_Verifying")) } }
                        }
                        DispatchQueue.main.async {
                            guard !cancelled else { discard(workspace); close(); return }
                            guard !self.queueRunning, self.modes(for: package).contains(mode) else {
                                failed(text("Conversion_Unavailable"), mode: mode)
                                return
                            }
                            converted.conversionWorkspace = workspace
                            converted.local_deb = workspace.output.path
                            self.add(package: converted, queue: .installations) {
                                source = nil  // Queue owns the output now.
                                do { try FileManager.default.removeItem(at: workspace.input) }
                                catch { NSLog("Conversion cleanup: %@", error.localizedDescription) }
                                completion?()
                                card.display(text("Conversion_Queued"), working: false)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: close)
                            }
                        }
                    } catch {
                        DispatchQueue.main.async {
                            if cancelled { discard(workspace); close() } else { failed(error.localizedDescription, mode: mode) }
                        }
                    }
                }
            }
            if let source = source { transform(source); return }
            progress(text("Conversion_Downloading"))
            self.fetchPackageForConversion(package) { result in
                DispatchQueue.main.async {
                    if cancelled {
                        if case .success(let workspace) = result { discard(workspace) }
                        close()
                        return
                    }
                    switch result {
                    case .failure(let error):
                        currentStage = text(package.local_deb == nil ? "Conversion_DownloadFailed" : "Conversion_ImportFailed")
                        failed(error.localizedDescription, mode: mode)
                    case .success(let workspace): source = workspace; transform(workspace)
                    }
                }
            }
        }
        if let mode = modes(for: package).first { run(mode) }
        else { card.display(text("Conversion_Unavailable"), working: false); card.action(text("Cancel"), close) }
    }

    private func fetchPackageForConversion(_ package: Package,
        completion: @escaping (Result<PackageConversionWorkspace, Swift.Error>) -> Void) {
        func copy(_ url: URL) {
            completion(Result { try PackageConversionWorkspace(copying: url, under: FileManager.default.temporaryDirectory) })
        }
        if let local = package.local_deb {
            DispatchQueue.global(qos: .userInitiated).async { copy(URL(fileURLWithPath: local)) }
            return
        }
        guard let repo = package.sourceRepo, let filename = package.filename, let base = URL(string: repo.rawURL) else {
            completion(.failure(URLError(.badURL))); return
        }
        overrideDownloadURL(package: package, repo: repo) { message, overrideURL in
            if let message = message, overrideURL == nil {
                completion(.failure(NSError(domain: "Sileo.Conversion", code: 1, userInfo: [NSLocalizedDescriptionKey: message])))
                return
            }
            let remote = URL(string: filename)
            let url = overrideURL ?? (remote?.scheme == nil ? base.appendingPathComponent(filename) : remote)
            guard let url = url else { completion(.failure(URLError(.badURL))); return }
            let task = RepoManager.shared.queue(from: url, progress: nil, success: { _, _, file in copy(file) },
                                                failure: { _, status, error in
                if let error = error {
                    completion(.failure(error))
                    return
                }
                let detail: String
                if status == 404 {
                    detail = String(localizationKey: "Conversion_DownloadNotFound")
                } else if (100...599).contains(status) {
                    detail = String(format: String(localizationKey: "Conversion_DownloadHTTP"), status)
                } else {
                    detail = String(localizationKey: "Conversion_DownloadUnavailable")
                }
                completion(.failure(NSError(domain: "Sileo.Download", code: status,
                                            userInfo: [NSLocalizedDescriptionKey: detail])))
            })
            guard let task = task else { completion(.failure(URLError(.badURL))); return }
            task.resume()
        }
    }

    private func convertArchive(_ workspace: PackageConversionWorkspace, package: Package, mode: PackageConversionMode,
                                verifying: () -> Void) throws -> Package {
        func failure(_ message: String) -> NSError {
            NSError(domain: "Sileo.Conversion", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
        }
        func metadata(_ url: URL) throws -> Package {
            let (status, fields, message) = spawn(command: CommandPath.dpkgdeb, args: ["dpkg-deb", "--field", rootfs(url.path)])
            guard status == 0 else { throw failure(message) }
            let control = try ControlFileParser.dictionary(controlFile: fields, isReleaseFile: true)
            guard let parsed = PackageListManager.package(packageEnum: control) else { throw failure(String(localizationKey: "Conversion_Invalid")) }
            return parsed
        }
        let script = Bundle.main.bundleURL.appendingPathComponent("RootHidePatcher/patch.sh")
        guard getuid() != 0, geteuid() != 0, FileManager.default.fileExists(atPath: script.path) else {
            throw failure(String(localizationKey: "Conversion_Runtime"))
        }
        if FileManager.default.fileExists(atPath: workspace.output.path) { try FileManager.default.removeItem(at: workspace.output) }
        let (status, log, error) = spawn(command: jbroot("/usr/bin/bash"),
            args: ["bash", rootfs(script.path), rootfs(workspace.input.path), rootfs(workspace.output.path), mode.argument, package.package, package.version, package.architecture ?? ""])
        guard status == 0 else {
            let diagnostic = [error, log].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }.joined(separator: "\n\n")
            throw failure(diagnostic + "\n[wait status: \(status)]")
        }
        verifying()
        let output = try metadata(workspace.output)
        guard output.package == package.package, output.version == mode.outputVersion(for: package.version),
              output.architecture == DPKGArchitecture.Architecture.roothide.rawValue else {
            throw failure(String(localizationKey: "Conversion_Invalid"))
        }
        guard let digest = workspace.output.hash(ofType: .sha256) else { throw failure(String(localizationKey: "Conversion_Invalid")) }
        output.convertedSHA256 = digest
        return output
    }

    // call in main queue
    private func downloadDeb(package: Package, msg: String, handler: @escaping ((Package,URL) -> Void)) {
        var task:EvanderDownloader?
        
        let alert = UIAlertController(title: msg, message: msg, preferredStyle: .alert)
        
        let cancel = UIAlertAction(title: String(localizationKey: "Cancel"), style: .cancel) { _ in
            alert.dismiss(animated: true, completion: nil)
            task?.cancel()
        }
        alert.addAction(cancel)
        
        SileoAppDelegate.presentController(alert)
        
        func updateMsg(msg: String) {
            NSLog("SileoLog: updateMsg=\(msg)")
            DispatchQueue.main.async {
                alert.message = "\n \(msg) \n"
            }
        }
        
        func finishDownload(fileURL: URL) {
            NSLog("SileoLog: finishDownload=\(fileURL.path)")
            DispatchQueue.main.async {
                    alert.dismiss(animated: true, completion: {
                        handler(package,fileURL)
                })
            }
        }
        
        if let local_deb = package.local_deb {
            finishDownload(fileURL: URL(fileURLWithPath: local_deb))
            return
        }
        
        guard let filename = package.filename, let repo = package.sourceRepo, let repoURL = URL(string: repo.rawURL) else {
            updateMsg(msg: String(localizationKey: "Unknown", type: .error))
            return
        }
        
        var packageURL = filename
        if !packageURL.hasPrefix("https://") && !packageURL.hasPrefix("http://") {
            packageURL = repoURL.appendingPathComponent(filename).absoluteString
        }
        
        // See if theres an overriding web URL for downloading the package from
        self.overrideDownloadURL(package: package, repo: repo) { errorMessage, overrideURL in
            if overrideURL == nil && errorMessage != nil {
                updateMsg(msg: "\(errorMessage)")
                return
            }
            let downloadURL = overrideURL ?? URL(string: packageURL)
            NSLog("SileoLog: downloadURL=\(downloadURL)")
            task = RepoManager.shared.queue(from: downloadURL, progress: { task, progress in
                var msg:String
                if progress.expected==NSURLSessionTransferSizeUnknown {
                    msg = "\(progress.total) bytes ..."
                } else {
                    msg = "\(Int(progress.fractionCompleted * 100))% ..."
                }
                updateMsg(msg: msg)
            }, success: { task, status, fileURL in
                
                let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
                let fileSize = attributes?[FileAttributeKey.size] as? Int
                let fileSizeStr = String(format: "%ld", fileSize ?? 0)
                
                if package.local_deb==nil && (fileSizeStr != package.size) {
                    let failureReason = String(format: String(localizationKey: "Download_Size_Mismatch", type: .error),
                                               package.size ?? "nil", fileSizeStr)
                    updateMsg(msg: "\(failureReason)")
                } else {
                    finishDownload(fileURL: fileURL)
                }
                
            }, failure: { task, statusCode, error in
                let failureReason = error?.localizedDescription ?? String(format: String(localizationKey: "Download_Failing_Status_Code", type: .error), statusCode)
                
                updateMsg(msg: "\(failureReason)")
                
            }, waiting: { task, message in
                updateMsg(msg: "\(message)")
            })
            task?.resume()
        }
    }
    

    
    public func add(package: Package, queue: DownloadManagerQueue, explicitInstall: Bool = false, approved: Bool = false, completion: (() -> Void)?=nil) {
        NSLog("SileoLog: addPackage=\(package.name), queue=\(queue.rawValue), approved=\(approved) package=\(package.package), repo=\(package.sourceRepo?.url) depends=\(package.rawControl["depends"]) arch=\(package.architecture)")
//        Thread.callStackSymbols.forEach{NSLog("SileoLog: callstack=\($0)")}

        CanisterResolver.shared.ingest(packages: [package])
        
        var package = package
        if queue == .uninstallations || queue == .uninstalldeps {
            guard let installedPackage = PackageListManager.shared.installedPackage(identifier: package.package) else {
                return
            }
            package = installedPackage
        }
        
        if queue != .uninstallations && queue != .uninstalldeps {
            if !checkRootHide(package) {
                
                if package.tags.contains(.roothide) && FileManager.default.fileExists(atPath: jbroot("/usr/lib/libroot.dylib")) {
                    NSLog("SileoLog: roothide suppport: \(package.package)")
                    self.downloadDeb(package:package, msg: String(localizationKey: "Loading"), handler: self.checkRootlessV2)
                    return
                }
                
                let restricted = ["apt.procurs.us", "ellekit.space"].contains(package.sourceRepo?.url?.host)
                if explicitInstall && queue == .installations && Bootstrap.roothide && !restricted {
                    DispatchQueue.main.async { self.beginConversion(package, completion: completion) }
                } else {
                    DispatchQueue.main.async {
                        let alert = UIAlertController(title: String(localizationKey: "Not Updated"),
                            message: String(localizationKey: "please contact @roothideDev to update it"), preferredStyle: .alert)
                        alert.addAction(UIAlertAction(title: String(localizationKey: "OK"), style: .cancel))
                        SileoAppDelegate.presentController(alert)
                    }
                }
                return
            }
        }
        
        if queue == .uninstallations {
            if approved == false && isEssential(package) {
                let message = String(format: String(localizationKey: "Essential_Warning"),
                                     "\n\(package.name ?? package.package)")
                let alert = UIAlertController(title: String(localizationKey: "Warning"),
                                              message: message,
                                              preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: String(localizationKey: "Cancel"), style: .default, handler: { _ in
                    alert.dismiss(animated: true)
                }))
                alert.addAction(UIAlertAction(title: String(localizationKey: "Dangerous_Repo.Last_Chance.Continue"), style: .destructive, handler: { _ in
                    self.add(package: package, queue: .uninstallations, approved: true, completion: completion)
                }))
                SileoAppDelegate.presentController(alert)
                return
            }
        }

        let downloadPackage = DownloadPackage(package: package)
        let found = find(package: downloadPackage.package)
        if found != .none {
            remove(downloadPackage: downloadPackage, queue: found)
        }

        switch queue {
        case .none:
            return
        case .installations:
            self.vars.installations.insert(downloadPackage)
        case .uninstallations:
            self.vars.uninstallations.insert(downloadPackage)
        case .upgrades:
            self.vars.upgrades.insert(downloadPackage)
        case .installdeps:
            self.vars.installdeps.insert(downloadPackage)
        case .uninstalldeps:
            self.vars.uninstalldeps.insert(downloadPackage)
        }
        
        completion?()
    }
    
    public func upgradeAll(packages: Set<Package>, _ completion: @escaping () -> ()) {
        Self.aptQueue.async { [self] in
            
            if queueRunning {
                completion()
                return
            }
            
            var packages = packages
            let mapped = self.vars.upgrades.map { $0.package.package }
            packages.removeAll { mapped.contains($0.package) }
            for package in packages {
                let downloadPackage = DownloadPackage(package: package)
                let found = find(package: package.package)
                if found == .upgrades { continue }
                remove(downloadPackage: downloadPackage, queue: found)
                self.vars.upgrades.insert(downloadPackage)
            }
            completion()
        }
    }
  
    public func remove(package: Package, queue: DownloadManagerQueue) {
        let downloadPackage = DownloadPackage(package: package)
        remove(downloadPackage: downloadPackage, queue: queue)
    }
    
    private func releaseConversion(_ package: Package) {
        guard let workspace = package.conversionWorkspace else { return }
        do { try workspace.remove() } catch { NSLog("Conversion cleanup: %@", error.localizedDescription) }
        package.conversionWorkspace = nil
    }

    public func remove(downloadPackage: DownloadPackage, queue: DownloadManagerQueue) {
        if let existing = findDownloadPackage(package: downloadPackage.package), find(package: existing.package) == queue {
            releaseConversion(existing.package)
        }
        switch queue {
        case .none:
            return
        case .installations:
            self.vars.installations.remove(downloadPackage)
        case .uninstallations:
            self.vars.uninstallations.remove(downloadPackage)
        case .upgrades:
            self.vars.upgrades.remove(downloadPackage)
        case .installdeps:
            self.vars.installdeps.remove(downloadPackage)
        case .uninstalldeps:
            self.vars.uninstalldeps.remove(downloadPackage)
        }
    }

    public func register(downloadOverrideProvider: DownloadOverrideProviding, repo: Repo) {
        if self.vars.repoDownloadOverrideProviders[repo.repoURL] == nil {
            self.vars.repoDownloadOverrideProviders[repo.repoURL] = Set()
        }
        self.vars.repoDownloadOverrideProviders[repo.repoURL]?.insert(downloadOverrideProvider.hashableObject)
    }
    
    public func deregister(downloadOverrideProvider: DownloadOverrideProviding, repo: Repo) {
        self.vars.repoDownloadOverrideProviders[repo.repoURL]?.remove(downloadOverrideProvider.hashableObject)
    }
    
    public func deregister(downloadOverrideProvider: DownloadOverrideProviding) {
        for keyVal in self.vars.repoDownloadOverrideProviders.raw {
            self.vars.repoDownloadOverrideProviders[keyVal.key]?.remove(downloadOverrideProvider.hashableObject)
        }
    }
    
    private func overrideDownloadURL(package: Package, repo: Repo, completionHandler: @escaping (String?, URL?) -> Void) {
        guard  let providers = self.vars.repoDownloadOverrideProviders[repo.repoURL], !providers.isEmpty else {
            return completionHandler(nil, nil)
        }

        // The number of providers checked so far
        var checked = 0
        let total = providers.count
        for obj in providers {
            guard let downloadProvider = obj as? DownloadOverrideProviding else {
                continue
            }
            var willProvideURL = false
            willProvideURL = downloadProvider.downloadURL(for: package, from: repo, completionHandler: { errorMessage, url in
                // Ensure that this provider didn't say no and then try to call the completion handler
                if willProvideURL {
                    completionHandler(errorMessage, url)
                }
            })
            checked += 1
            if willProvideURL {
                break
            } else if checked >= total {
                // No providers offered an override URL for this download
                completionHandler(nil, nil)
            }
        }
    }
    
    public func repoRefresh() {
        NSLog("SileoLog: repoRefresh lock=\(aptRunning) upgrades=\(self.vars.upgrades.count) installations=\(self.vars.installations.count) installdeps=\(self.vars.installdeps.count) errors=\(self.vars.errors.count)")
        
        if queueRunning { return }
        
        var reloadNeeded = false
        
        if self.vars.errors.count > 0 {
            reloadNeeded = true
        }
        
        // Check for essential
        var allowedHosts = [String]()
        #if targetEnvironment(macCatalyst)
        allowedHosts = ["apt.procurs.us"]
        #else
        if Jailbreak.bootstrap == .procursus {
            allowedHosts = ["apt.procurs.us", "roothide.github.io"]
        } else {
            allowedHosts = [
                "apt.bingner.com",
                "test.apt.bingner.com",
                "apt.elucubratus.com"
            ]
        }
        #endif
        
        let installedPackages = PackageListManager.shared.installedPackages
        
        for repo in allowedHosts {
            if let repo = RepoManager.shared.repoList.first(where: { $0.url?.host == repo }) {
                for package in repo.packageArray where package.essential == "yes" &&
                                                            installedPackages[package.package] == nil &&
                                                            find(package: package) == .none {
                                                                if checkRootHide(package) {
                                                                    reloadNeeded = true
                                                                    add(package: package, queue: .installdeps)
                                                                }
                }
            }
        }
        
        // Don't bother to reloadData if there's nothing to reload, it's a waste of resources
        if reloadNeeded {
            reloadData(recheckPackages: true)
        }
    }
    
    public func isEssential(_ package: Package) -> Bool {
        // Check for essential
        var allowedHosts = [String]()
        #if targetEnvironment(macCatalyst)
        allowedHosts = ["apt.procurs.us"]
        #else
        if Jailbreak.bootstrap == .procursus {
            allowedHosts = ["apt.procurs.us","roothide.github.io"]
        } else {
            allowedHosts = [
                "apt.bingner.com",
                "test.apt.bingner.com",
                "apt.elucubratus.com"
            ]
        }
        #endif
        var inAllowedRepos = false
        var inDisallowedRepos = false
        for repo in RepoManager.shared.repoList where repo.packageArray.count > 0 {
            if repo.newestPackage(identifier: package.package) != nil {
                if let host=repo.url?.host, allowedHosts.contains(host) {
                    inAllowedRepos = true
                } else {
                    inDisallowedRepos = true
                }
            }
        }
        return (inAllowedRepos || !inDisallowedRepos) && package.essential == "yes"
    }
    
    private func performOperations(progressCallback: @escaping (Double, Bool, String, String) -> Void,
                                  outputCallback: @escaping (String, Int) -> Void,
                                  completionCallback: @escaping (Int, APTWrapper.FINISH, Bool) -> Void) {
        var installs = Array(self.vars.installations.raw)
        installs += self.vars.upgrades.raw
        let removals = Array(self.vars.uninstallations.raw) + Array(self.vars.uninstalldeps.raw)
        let installdeps = Array(self.vars.installdeps.raw)
        APTWrapper.performOperations(installs: installs,
                                     removals: removals,
                                     installDeps: installdeps,
                                     progressCallback: progressCallback,
                                     outputCallback: outputCallback,
                                     completionCallback: completionCallback)
    }
}
