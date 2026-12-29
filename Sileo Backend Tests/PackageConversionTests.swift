import XCTest
import Network
@testable import Sileo

final class PackageConversionTests: XCTestCase {
    func testAutomaticMode() {
        XCTAssertEqual(PackageConversionMode.choices(for: .rootless, hasMatchingPatch: false), [.compatibility, .direct])
        XCTAssertEqual(PackageConversionMode.choices(for: .rootful, hasMatchingPatch: true), [.direct])
        XCTAssertEqual(PackageConversionMode.choices(for: .roothide, hasMatchingPatch: true), [])
        XCTAssertEqual(PackageConversionMode.choices(for: nil, hasMatchingPatch: true), [])
    }

    func testExplicitUpgradeAttemptsConversionOnRootHide() {
        XCTAssertTrue(DownloadManager.shouldAttemptConversion(explicitInstall: true, queue: .upgrades, roothide: true, restricted: false))
    }

    func testConversionGateRejectsNonExplicitAndRestrictedInstalls() {
        XCTAssertTrue(DownloadManager.shouldAttemptConversion(explicitInstall: true, queue: .installations, roothide: true, restricted: false))
        XCTAssertFalse(DownloadManager.shouldAttemptConversion(explicitInstall: false, queue: .installations, roothide: true, restricted: false))
        XCTAssertFalse(DownloadManager.shouldAttemptConversion(explicitInstall: true, queue: .installations, roothide: true, restricted: true))
        XCTAssertFalse(DownloadManager.shouldAttemptConversion(explicitInstall: true, queue: .installations, roothide: false, restricted: false))
        XCTAssertFalse(DownloadManager.shouldAttemptConversion(explicitInstall: true, queue: .uninstallations, roothide: true, restricted: false))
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

    func testPendingConversionsDeduplicateAndBlockTheInstallBarrier() {
        let manager = DownloadManager()
        let first = Package(package: "fixture.one", version: "1.0")
        let second = Package(package: "fixture.two", version: "1.0")
        first.architecture = DPKGArchitecture.Architecture.rootful.rawValue
        second.architecture = first.architecture
        let queued = expectation(description: "All selections observed")
        queued.expectedFulfillmentCount = 3
        for package in [first, first, second] {
            manager.enqueueConversion(package) { queued.fulfill() }
        }
        wait(for: [queued], timeout: 5)
        XCTAssertEqual(manager.operationCount(), 2)
        XCTAssertEqual(manager.preparationRows.map { $0.stage }, ["Queue_WaitingConversion", "Queue_WaitingConversion"])
        XCTAssertTrue(manager.vars.installations.isEmpty)
        XCTAssertFalse(manager.verifyComplete())
        manager.remove(package: first.package)
        XCTAssertEqual(manager.preparationRows.map { $0.package.package }, [second.package])
        XCTAssertEqual(manager.find(package: first), .none)
    }

    func testBatchRetryKeepsReadyOutputAndOwnedImportedInputs() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: parent) }
        var calls = [String]()
        let manager = DownloadManager { workspace, package, _, log, verify in
            calls.append(package.package)
            log("fixture converter " + package.package)
            if calls.count == 2 { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.copyItem(at: workspace.input, to: workspace.output)
            verify()
            let converted = Package(package: package.package.lowercased(), version: package.version)
            converted.architecture = DPKGArchitecture.Architecture.roothide.rawValue
            converted.convertedSHA256 = workspace.output.hash(ofType: .sha256)
            return converted
        }
        let queued = expectation(description: "both imported and queued")
        queued.expectedFulfillmentCount = 2
        for id in ["fixture.One", "fixture.two"] {
            let file = parent.appendingPathComponent(id + ".deb")
            try Data(id.utf8).write(to: file)
            let package = Package(package: id, version: "1")
            package.local_deb = file.path
            package.architecture = DPKGArchitecture.Architecture.rootful.rawValue
            manager.enqueueConversion(package) {
                try? FileManager.default.removeItem(at: file)
                queued.fulfill()
            }
        }
        wait(for: [queued], timeout: 5)
        manager.queueRunning = true
        let failed = expectation(description: "failed attempt holds batch")
        manager.prepareConfirmedBatch(manager.currentPlan()) { plan, log in
            XCTAssertNil(plan)
            XCTAssertTrue(log.contains("fixture converter fixture.two"))
            XCTAssertEqual(manager.preparationRows.map { $0.stage }, ["Queue_Prepared", "Queue_ConversionFailed"])
            XCTAssertTrue(manager.vars.installations.isEmpty)
            failed.fulfill()
        }
        wait(for: [failed], timeout: 5)
        let retry = expectation(description: "only failed item retried")
        manager.prepareConfirmedBatch(manager.currentPlan()) { plan, log in
            XCTAssertFalse(log.contains("fixture converter fixture.One"))
            XCTAssertTrue(log.contains("fixture converter fixture.two"))
            XCTAssertNotNil(plan)
            XCTAssertEqual(calls, ["fixture.One", "fixture.two", "fixture.two"])
            XCTAssertEqual(manager.vars.installations.count, 2)
            XCTAssertEqual(manager.preparationCount, 0)
            XCTAssertFalse(manager.verifyComplete(), "APT still requires normal archive verification")
            retry.fulfill()
        }
        wait(for: [retry], timeout: 5)
        manager.removeAllItems()
    }

    func testNativeLocalArchiveIdentitySurvivesStagingButChangesOnReimport() {
        func selection(_ package: Package) -> DownloadManager.Plan {
            DownloadManager.Plan(installs: [DownloadPackage(package: package)], upgrades: [], removals: [], pending: [])
        }
        let original = Package(package: "fixture.native", version: "1")
        original.local_deb = "/imports/fixture.deb"
        let approved = selection(original)
        original.local_deb = "/apt/cache/fixture_1.deb"
        XCTAssertEqual(approved, selection(original))
        let replacement = Package(package: original.package, version: original.version)
        replacement.local_deb = "/imports/fixture.deb"
        XCTAssertNotEqual(approved, selection(replacement))
    }

    func testOrdinaryQueueWaitsForVerifiedDownload() {
        let manager = DownloadManager()
        let package = Package(package: "fixture.native", version: "1")
        manager.vars.installations.insert(DownloadPackage(package: package))
        let download = Download(package: package, session: 1)
        manager.vars.queuedDownloads[package.package] = download
        XCTAssertEqual(manager.preparationCount, 0)
        XCTAssertFalse(manager.verifyComplete())
        download.success = true
        XCTAssertTrue(manager.verifyComplete())
    }

    func testHTTP404StopsPreparationAndIncludesStatusInDiagnostic() throws {
        let repo = try XCTUnwrap(RepoManager.shared.activeRepoList().first)
        let queue = DispatchQueue(label: "test.loopback.404")
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        defer { listener.cancel() }
        let listening = expectation(description: "Loopback HTTP fixture is ready")
        listener.stateUpdateHandler = { if case .ready = $0 { listening.fulfill() } }
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { _, _, _, _ in
                let reply = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
                connection.send(content: reply, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: queue)
        wait(for: [listening], timeout: 5)
        let port = try XCTUnwrap(listener.port)
        let manager = DownloadManager { _, _, _, _, _ in
            XCTFail("A missing archive must never be converted")
            throw CocoaError(.fileNoSuchFile)
        }
        let package = Package(package: "fixture.missing", version: "1")
        package.sourceFile = repo.rawEntry
        package.architecture = DPKGArchitecture.Architecture.rootful.rawValue
        package.filename = "http://127.0.0.1:\(port.rawValue)/missing.deb"
        let queued = expectation(description: "selected")
        manager.enqueueConversion(package) { queued.fulfill() }
        wait(for: [queued], timeout: 5)
        manager.queueRunning = true
        let failed = expectation(description: "404 reaches queue")
        manager.prepareConfirmedBatch(manager.currentPlan()) { plan, log in
            XCTAssertNil(plan)
            XCTAssertTrue(log.contains("404"), log)
            XCTAssertEqual(manager.preparationRows.first?.stage, "Conversion_DownloadFailed")
            XCTAssertFalse(manager.verifyComplete())
            failed.fulfill()
        }
        wait(for: [failed], timeout: 10)
    }

    func testEditedSelectionCannotUsePreviousConfirmation() {
        let manager = DownloadManager { _, _, _, _, _ in
            XCTFail("An edited selection must never start conversion")
            throw CocoaError(.userCancelled)
        }
        let p = Package(package: "fixture.changed", version: "1")
        p.architecture = DPKGArchitecture.Architecture.rootful.rawValue
        let added = expectation(description: "pending selection")
        manager.enqueueConversion(p) { added.fulfill() }
        wait(for: [added], timeout: 5)
        let shown = manager.currentPlan()
        manager.remove(package: p.package)
        manager.queueRunning = true
        let stopped = expectation(description: "completion even when the last item disappeared")
        manager.prepareConfirmedBatch(shown) { plan, _ in
            XCTAssertNil(plan)
            XCTAssertTrue(manager.vars.installations.isEmpty)
            stopped.fulfill()
        }
        wait(for: [stopped], timeout: 5)
    }

    func testFailedImportCleansUpJobDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertThrowsError(try PackageConversionWorkspace(copying: root.appendingPathComponent("missing.deb"), under: root))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }
}

final class PackageConversionEligibilityTests: XCTestCase {
    private func makePackage(_ id: String, architecture: DPKGArchitecture.Architecture = .rootless) -> Package {
        let package = Package(package: id, version: "1.0")
        package.architecture = architecture.rawValue
        package.filename = id + ".deb"
        return package
    }

    func testEligibilityRequiresRootHideConvertibleRootlessArchive() {
        let package = makePackage("com.example.tweak")
        XCTAssertTrue(PackageConversionEligibility.isConvertibleRootlessPackage(package, roothide: true, sourceHost: "example.com"))
        XCTAssertFalse(PackageConversionEligibility.isConvertibleRootlessPackage(package, roothide: false, sourceHost: "example.com"))
        XCTAssertFalse(PackageConversionEligibility.isConvertibleRootlessPackage(package, roothide: true, sourceHost: "apt.procurs.us"))
        XCTAssertFalse(PackageConversionEligibility.isConvertibleRootlessPackage(package, roothide: true, sourceHost: "ellekit.space"))

        package.filename = nil
        XCTAssertFalse(PackageConversionEligibility.isConvertibleRootlessPackage(package, roothide: true, sourceHost: "example.com"))

        let native = makePackage("com.example.native", architecture: .roothide)
        XCTAssertFalse(PackageConversionEligibility.isConvertibleRootlessPackage(native, roothide: true, sourceHost: "example.com"))
    }

    func testEligibilityMirrorsPatcherIncompatiblePackages() {
        for id in ["com.example.Sileo", "com.tigisoftware.filza", "com.example.preferenceloader",
                   "com.example.xinamine", "ellekit", "oldabi"] {
            let package = makePackage(id)
            XCTAssertFalse(PackageConversionEligibility.isConvertibleRootlessPackage(package, roothide: true, sourceHost: "example.com"),
                           id)
        }

        let procursus = makePackage("com.example.tweak")
        procursus.maintainer = Maintainer(string: "Procursus Team <support@procurs.us>")
        XCTAssertFalse(PackageConversionEligibility.isConvertibleRootlessPackage(procursus, roothide: true, sourceHost: "example.com"))

        procursus.maintainer = Maintainer(string: "Example Dev <dev@example.com>")
        XCTAssertTrue(PackageConversionEligibility.isConvertibleRootlessPackage(procursus, roothide: true, sourceHost: "example.com"))
    }
}

final class RootlessUpdateCandidateTests: XCTestCase {
    private let native: (Package) -> Bool = { $0.architecture == DPKGArchitecture.Architecture.roothide.rawValue }
    private let convertible: (Package) -> Bool = { $0.architecture == DPKGArchitecture.Architecture.rootless.rawValue }

    private func makePackage(_ version: String, architecture: DPKGArchitecture.Architecture,
                             id: String = "com.example.tweak") -> Package {
        let package = Package(package: id, version: version)
        package.architecture = architecture.rawValue
        package.filename = "\(id)_\(version).deb"
        return package
    }

    func testConvertibleRootlessAppearsWhenNoNativeUpdateExists() {
        let rootless = makePackage("2.0", architecture: .rootless)
        XCTAssertEqual(PackageListManager.updateCandidate(from: [rootless], isNative: native, isConvertible: convertible), rootless)
    }

    func testNativeRootHideWinsWhenVersionsMatch() {
        let nativePackage = makePackage("2.0", architecture: .roothide)
        let rootless = makePackage("2.0", architecture: .rootless)
        XCTAssertEqual(PackageListManager.updateCandidate(from: [rootless, nativePackage],
                                                         isNative: native, isConvertible: convertible), nativePackage)
    }

    func testNewerRootlessBeatsOlderRootHide() {
        let nativePackage = makePackage("1.0", architecture: .roothide)
        let rootless = makePackage("2.0", architecture: .rootless)
        XCTAssertEqual(PackageListManager.updateCandidate(from: [nativePackage, rootless],
                                                         isNative: native, isConvertible: convertible), rootless)
    }

    func testIneligibleCandidateIsIgnored() {
        let nativePackage = makePackage("1.0", architecture: .roothide)
        let rootless = makePackage("2.0", architecture: .rootless)
        XCTAssertEqual(PackageListManager.updateCandidate(from: [nativePackage, rootless],
                                                         isNative: native, isConvertible: { _ in false }), nativePackage)
    }

    func testRepositoryCandidateUsesAllArchitecturesInsteadOfPreferredOnly() {
        let repo = Repo()
        repo.rawURL = "https://example.com/"
        repo.suite = "./"
        let nativePackage = makePackage("1.0", architecture: .roothide)
        let rootless = makePackage("2.0", architecture: .rootless)
        repo.packageDict = [
            DPKGArchitecture.Architecture.roothide.rawValue: ["com.example.tweak": ["1.0": nativePackage]],
            DPKGArchitecture.Architecture.rootless.rawValue: ["com.example.tweak": ["2.0": rootless]]
        ]
        XCTAssertEqual(PackageListManager.updateCandidate(fromRepositories: [repo], identifier: "com.example.tweak",
                                                         isNative: native, isConvertible: convertible), rootless)
    }

    func testDynamicConvertedInstalledVersionDoesNotRepeatSameRootlessUpdate() {
        let rootless = makePackage("1.0", architecture: .rootless)
        XCTAssertTrue(PackageListManager.isSameDynamicConvertedVersion(candidate: rootless,
                                                                       installedVersion: "1.0~roothide"))
        XCTAssertFalse(PackageListManager.isSameDynamicConvertedVersion(candidate: rootless,
                                                                        installedVersion: "0.9~roothide"))
        let nativePackage = makePackage("1.0", architecture: .roothide)
        XCTAssertFalse(PackageListManager.isSameDynamicConvertedVersion(candidate: nativePackage,
                                                                        installedVersion: "1.0~roothide"))
    }

    func testUpgradeAllRoutesConvertibleRootlessToConversionPreparation() {
        let manager = DownloadManager()
        let nativePackage = makePackage("2.0", architecture: .roothide, id: "com.example.native")
        let rootless = makePackage("2.0", architecture: .rootless, id: "com.example.rootless")
        let queued = expectation(description: "upgrade all queued")
        manager.upgradeAll(packages: [nativePackage], conversions: [rootless]) {
            queued.fulfill()
        }
        wait(for: [queued], timeout: 5)
        XCTAssertEqual(manager.vars.upgrades.map { $0.package.package }, [nativePackage.package])
        XCTAssertEqual(manager.preparationRows.map { $0.package.package }, [rootless.package])
        XCTAssertEqual(manager.preparationRows.first?.mode, .compatibility)
        XCTAssertTrue(manager.vars.installations.isEmpty)
        manager.removeAllItems()
    }
}

#if canImport(UIKit)
import UIKit

extension PackageConversionTests {
    @MainActor
    func testQueueActivityStartsWhenHeaderEntersWindowAndStopsOnFailure() throws {
        guard !UIAccessibility.isReduceMotionEnabled else { throw XCTSkip("Motion disabled") }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 200))
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        let header = QueuePhaseHeader()
        func movingArcs(_ layer: CALayer) -> Int {
            let moving = layer is CAShapeLayer && !(layer.animationKeys() ?? []).isEmpty
            return (moving ? 1 : 0) + (layer.sublayers ?? []).map(movingArcs).reduce(0, +)
        }
        header.display(title: "Downloading", current: .download, completed: [.prepare], failed: false, count: "", width: 390)
        window.rootViewController?.view.addSubview(header)
        XCTAssertEqual(movingArcs(header.layer), 1)
        header.display(title: "Failed", current: .download, completed: [.prepare], failed: true, count: "", width: 390)
        XCTAssertEqual(movingArcs(header.layer), 0)
    }

    @MainActor
    func testQueuePhasePlanOnlyIncludesOccurringSteps() {
        XCTAssertEqual(QueuePhasePlan.make(hasInstall: true, hasUninstall: false,
                                           needsDownload: true, hasConversion: false).steps,
                       [.prepare, .download, .install, .finish])
        XCTAssertEqual(QueuePhasePlan.make(hasInstall: true, hasUninstall: false,
                                           needsDownload: false, hasConversion: false).steps,
                       [.prepare, .install, .finish])
        XCTAssertEqual(QueuePhasePlan.make(hasInstall: true, hasUninstall: false,
                                           needsDownload: true, hasConversion: true).steps,
                       [.prepare, .download, .convert, .install, .finish])
        XCTAssertEqual(QueuePhasePlan.make(hasInstall: false, hasUninstall: true,
                                           needsDownload: false, hasConversion: false).steps,
                       [.prepare, .uninstall, .finish])
        XCTAssertEqual(QueuePhasePlan.make(hasInstall: true, hasUninstall: true,
                                           needsDownload: true, hasConversion: false).steps,
                       [.prepare, .download, .install, .uninstall, .finish])
        XCTAssertEqual(QueuePhasePlan.make(hasInstall: false, hasUninstall: false,
                                           needsDownload: false, hasConversion: false).steps,
                       [])
    }

    @MainActor
    func testQueueExecutionStateTracksActiveAndCompletedSteps() {
        let installing = QueueExecutionState.make(
            activities: [.init(isRemoval: false, isComplete: false, lastActiveTick: 1)], isFinished: false)
        XCTAssertEqual(installing.current, .install)
        XCTAssertTrue(installing.completed.isEmpty)

        let installDone = QueueExecutionState.make(
            activities: [.init(isRemoval: false, isComplete: true, lastActiveTick: 1)], isFinished: false)
        XCTAssertEqual(installDone.current, .finish)
        XCTAssertEqual(installDone.completed, [.install])

        let removing = QueueExecutionState.make(
            activities: [.init(isRemoval: true, isComplete: false, lastActiveTick: 1)], isFinished: false)
        XCTAssertEqual(removing.current, .uninstall)
        XCTAssertTrue(removing.completed.isEmpty)
    }

    @MainActor
    func testQueueExecutionStateUsesMostRecentMixedActivity() {
        let removalLast = QueueExecutionState.make(activities: [
            .init(isRemoval: false, isComplete: false, lastActiveTick: 1),
            .init(isRemoval: true, isComplete: false, lastActiveTick: 2)
        ], isFinished: false)
        XCTAssertEqual(removalLast.current, .uninstall)

        let installLast = QueueExecutionState.make(activities: [
            .init(isRemoval: false, isComplete: false, lastActiveTick: 3),
            .init(isRemoval: true, isComplete: false, lastActiveTick: 2)
        ], isFinished: false)
        XCTAssertEqual(installLast.current, .install)
    }

    @MainActor
    func testQueueExecutionStateMarksBothCompleteWhenFinished() {
        let finished = QueueExecutionState.make(activities: [
            .init(isRemoval: false, isComplete: false, lastActiveTick: 1),
            .init(isRemoval: true, isComplete: false, lastActiveTick: 2)
        ], isFinished: true)
        XCTAssertEqual(finished.current, .finish)
        XCTAssertEqual(finished.completed, [.install, .uninstall])
    }

    @MainActor
    func testQueueHeaderRendersOnlyProvidedSteps() {
        let header = QueuePhaseHeader()
        header.display(title: "Removing", current: .uninstall, completed: [.prepare], failed: false,
                       count: "", width: 320, steps: [.prepare, .uninstall, .finish])
        let names = Set([QueuePhaseHeader.Step.prepare.name,
                         QueuePhaseHeader.Step.uninstall.name,
                         QueuePhaseHeader.Step.finish.name])
        let captions = queueHeaderCaptions(header).filter { names.contains($0) }
        XCTAssertEqual(captions, [QueuePhaseHeader.Step.prepare.name,
                                  QueuePhaseHeader.Step.uninstall.name,
                                  QueuePhaseHeader.Step.finish.name])
        XCTAssertFalse(queueHeaderCaptions(header).contains(QueuePhaseHeader.Step.convert.name))
    }

    @MainActor
    func testQueueHeaderFitsSixStepsAtNarrowWidth() {
        let header = QueuePhaseHeader()
        header.display(title: "Working", current: .convert, completed: [.prepare], failed: false,
                       count: "1 / 2", width: 320)
        XCTAssertEqual(header.bounds.width, 320)
        XCTAssertGreaterThan(header.bounds.height, 44)
        XCTAssertEqual(queueHeaderCaptions(header).filter { QueuePhaseHeader.Step.allCases.map(\.name).contains($0) },
                       QueuePhaseHeader.Step.allCases.map(\.name))
    }

    @MainActor
    func testQueueHeaderUsesVerticalLayoutForAccessibilitySizes() throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("traitOverrides requires iOS 17") }
        let header = QueuePhaseHeader()
        header.traitOverrides.preferredContentSizeCategory = .accessibilityExtraLarge
        header.display(title: "Working", current: .convert, completed: [.prepare], failed: false,
                       count: "1 / 2", width: 390)
        XCTAssertGreaterThan(header.bounds.height, 200)
        for step in QueuePhaseHeader.Step.allCases {
            XCTAssertTrue(header.accessibilityValue?.contains(step.name) == true)
        }
    }

    @MainActor
    func testQueueUninstallStepNameIsLocalized() {
        let name = QueuePhaseHeader.Step.uninstall.name
        XCTAssertFalse(name.isEmpty)
        XCTAssertNotEqual(name, "Queue_StepUninstall")
    }

    @MainActor
    func testQueuePhasePlanIncludesDownloadForConversionSource() {
        XCTAssertEqual(QueuePhasePlan.make(hasInstall: false, hasUninstall: false,
                                           needsDownload: false, hasConversion: true).steps,
                       [.prepare, .download, .convert, .install, .finish])
    }

    @MainActor
    func testQueueExecutionStateFindsMostRecentFailureStep() {
        XCTAssertEqual(QueueExecutionState.failedStep(activities: []), nil)
        XCTAssertEqual(QueueExecutionState.failedStep(activities: [
            .init(isRemoval: false, isComplete: false, lastActiveTick: 4),
            .init(isRemoval: true, isComplete: false, lastActiveTick: 5)
        ]), .uninstall)
        XCTAssertEqual(QueueExecutionState.failedStep(activities: [
            .init(isRemoval: false, isComplete: false, lastActiveTick: 6),
            .init(isRemoval: true, isComplete: false, lastActiveTick: 3)
        ]), .install)
        XCTAssertEqual(QueueExecutionState.failedStep(activities: [
            .init(isRemoval: false, isComplete: false, lastActiveTick: 1),
            .init(isRemoval: true, isComplete: true, lastActiveTick: 5)
        ]), nil)
        XCTAssertEqual(QueueExecutionState.failedStep(activities: [
            .init(isRemoval: false, isComplete: true, lastActiveTick: 2),
            .init(isRemoval: true, isComplete: true, lastActiveTick: 1)
        ]), nil)
        XCTAssertEqual(QueueExecutionState.failedStep(activities: [
            .init(isRemoval: false, isComplete: false, lastActiveTick: 0),
            .init(isRemoval: true, isComplete: false, lastActiveTick: 0)
        ]), .uninstall)
    }

    @MainActor
    func testQueueFailureCompletionExcludesFailedStep() {
        let steps: [QueuePhaseHeader.Step] = [.prepare, .download, .install, .uninstall, .finish]
        XCTAssertEqual(QueueExecutionState.completedBeforeFailure(
            preparation: [.prepare, .download], executed: [.install, .uninstall],
            failed: .install, steps: steps), [.prepare, .download, .uninstall])
        XCTAssertEqual(QueueExecutionState.completedBeforeFailure(
            preparation: [.prepare, .uninstall], executed: [],
            failed: .uninstall, steps: [.prepare, .uninstall, .finish]), [.prepare])
        XCTAssertEqual(QueueExecutionState.completedBeforeFailure(
            preparation: [.prepare], executed: [.install],
            failed: .install, steps: [.prepare, .install, .finish]), [.prepare])
    }

    @MainActor
    func testQueueHeaderVisibilityRequiresPreparationOrConfirmedBatch() {
        let install = QueuePhasePlan.make(hasInstall: true, hasUninstall: false,
                                          needsDownload: true, hasConversion: false)
        XCTAssertFalse(QueuePhasePresentation.shouldShow(hasPreparationRows: false,
                                                         isBatchConfirmed: false, plan: install))
        XCTAssertTrue(QueuePhasePresentation.shouldShow(hasPreparationRows: false,
                                                        isBatchConfirmed: true, plan: install))
        XCTAssertFalse(QueuePhasePresentation.shouldShow(hasPreparationRows: false,
                                                         isBatchConfirmed: true, plan: QueuePhasePlan(steps: [])))
        XCTAssertTrue(QueuePhasePresentation.shouldShow(hasPreparationRows: true,
                                                        isBatchConfirmed: false, plan: install))
    }

    @MainActor
    func testQueuePhasePresentationFreezesConfirmedPlan() {
        let frozen = QueuePhasePlan.make(hasInstall: true, hasUninstall: false,
                                         needsDownload: true, hasConversion: false)
        let current = QueuePhasePlan.make(hasInstall: true, hasUninstall: false,
                                          needsDownload: false, hasConversion: false)
        XCTAssertEqual(QueuePhasePresentation.plan(frozen: frozen, current: current), frozen)
        XCTAssertEqual(QueuePhasePresentation.plan(frozen: nil, current: current), current)
    }

    @MainActor
    private func queueHeaderCaptions(_ header: QueuePhaseHeader) -> [String] {
        func descendants(_ view: UIView) -> [UIView] {
            view.subviews + view.subviews.flatMap(descendants)
        }
        return descendants(header).compactMap { view -> String? in
            guard let label = view as? UILabel, !label.isHidden else { return nil }
            return label.text
        }
    }

    @MainActor
    func testQueueHeaderUsesReadableStatusAndAdaptsToWidth() {
        let header = QueuePhaseHeader()
        header.display(title: "Converting", current: .convert, completed: [.prepare], failed: false, count: "2 / 3", width: 320)
        let names = QueuePhaseHeader.Step.allCases.map { $0.name }
        func descendants(_ view: UIView) -> [UIView] {
            view.subviews + view.subviews.flatMap(descendants)
        }
        let captions = descendants(header).compactMap { ($0 as? UILabel)?.text }
        XCTAssertEqual(captions.filter { names.contains($0) }, names)
        XCTAssertTrue(header.accessibilityValue?.contains(QueuePhaseHeader.Step.download.name + ", " + String(localizationKey: "Queue_StepPending")) == true)
        XCTAssertEqual(header.accessibilityLabel, "Converting, 2 / 3")
        XCTAssertGreaterThan(header.bounds.height, 44)
        header.display(title: "Install failed", current: .install, completed: [.prepare, .download, .convert], failed: true, count: "", width: 320)
        XCTAssertTrue(header.accessibilityValue?.contains(QueuePhaseHeader.Step.install.name + ", " + String(localizationKey: "Queue_StepFailed")) == true)
        XCTAssertTrue(header.accessibilityValue?.contains(QueuePhaseHeader.Step.finish.name + ", " + String(localizationKey: "Queue_StepPending")) == true)
        header.display(title: "Installed", current: .finish, completed: Set(QueuePhaseHeader.Step.allCases), failed: false, count: "", width: 390)
        XCTAssertEqual(header.accessibilityLabel, "Installed")
        XCTAssertEqual(header.bounds.width, 390)
        if #available(iOS 13, *) {
            for style in [UIUserInterfaceStyle.light, .dark] {
                let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 160))
                let controller = UIViewController()
                window.overrideUserInterfaceStyle = style
                window.rootViewController = controller
                window.isHidden = false
                defer { window.isHidden = true }
                let header = QueuePhaseHeader()
                controller.view.addSubview(header)
                window.layoutIfNeeded()
                XCTAssertEqual(header.traitCollection.userInterfaceStyle, style)
                header.display(title: String(localizationKey: "Conversion_Working"), current: .convert, completed: [.prepare, .download], failed: false, count: "1 / 2", width: 320)
                header.backgroundColor = .systemBackground
                header.setNeedsLayout()
                header.layoutIfNeeded()
                let image = UIGraphicsImageRenderer(bounds: header.bounds).image { ctx in
                    header.traitCollection.performAsCurrent {
                        header.layer.render(in: ctx.cgContext)
                    }
                }
                let attachment = XCTAttachment(image: image)
                attachment.name = style == .dark ? "queue-header-dark" : "queue-header-light"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }
}
#endif
