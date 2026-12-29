import Foundation

enum PackageConversionMode: Equatable {
    case compatibility
    case direct
    case dynamic

    /// The first choice is used for an ordinary install.
    static func choices(for architecture: DPKGArchitecture.Architecture?, hasMatchingPatch: Bool) -> [Self] {
        switch architecture {
        case .rootless: return hasMatchingPatch ? [.compatibility, .direct, .dynamic] : [.compatibility, .direct]
        case .rootful: return [.direct]
        default: return []
        }
    }

    var argument: String {
        switch self {
        case .compatibility: return "AutoPatches"
        case .direct: return ""
        case .dynamic: return "DynamicPatches"
        }
    }

    var label: String {
        switch self {
        case .compatibility: return "Conversion_Compatibility"
        case .direct: return "Conversion_Direct"
        case .dynamic: return "Conversion_Dynamic"
        }
    }

    func outputVersion(for version: String) -> String {
        self == .dynamic ? version + "~roothide" : version
    }
}

enum PackageConversionEligibility {
    static let restrictedSourceHosts: Set<String> = ["apt.procurs.us", "ellekit.space"]

    // Mirrors the checks in RootHidePatcher/patch.sh.
    private static let incompatiblePackageFragments = [
        "xinam1ne", "xinamine", "legizmo", "vnodebypass", "voicechangerx-rootless",
        "appsyncunified", "choicy", "com.tigisoftware.filza", "sileo", "zebra",
        "com.opa334.ccsupport", "ws.hbang.common", "libsandy", "preferenceloader",
        "newterm3", "altlist"
    ]
    private static let nonTweakPackageIDs: Set<String> = ["ellekit", "oldabi"]
    private static let procursusMaintainer = "Procursus Team <support@procurs.us>"

    static func isRestrictedSourceHost(_ host: String?) -> Bool {
        guard let host else { return false }
        return restrictedSourceHosts.contains(host.lowercased())
    }

    static func canConvertRootless(packageID: String, maintainer: String?, sourceHost: String?,
                                   roothide: Bool = Bootstrap.roothide) -> Bool {
        guard roothide, !isRestrictedSourceHost(sourceHost) else { return false }
        let normalizedID = packageID.lowercased()
        guard !nonTweakPackageIDs.contains(normalizedID) else { return false }
        guard maintainer?.trimmingCharacters(in: .whitespacesAndNewlines) != procursusMaintainer else { return false }
        return !incompatiblePackageFragments.contains(where: { normalizedID.contains($0) })
    }

    static func isConvertibleRootlessPackage(_ package: Package, roothide: Bool = Bootstrap.roothide,
                                             sourceHost: String? = nil) -> Bool {
        guard package.architecture == DPKGArchitecture.Architecture.rootless.rawValue,
              package.filename?.isEmpty == false,
              !PackageConversionMode.choices(for: .rootless, hasMatchingPatch: false).isEmpty else {
            return false
        }
        return canConvertRootless(packageID: package.package, maintainer: package.maintainer?.string,
                                  sourceHost: sourceHost ?? package.sourceRepo?.url?.host, roothide: roothide)
    }
}

struct PackageConversionWorkspace {
    private let directory: URL
    var input: URL { directory.appendingPathComponent("input.deb") }
    var output: URL { directory.appendingPathComponent("output.deb") }

    init(copying source: URL, under parent: URL) throws {
        let manager = FileManager.default
        directory = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let attributes = try manager.attributesOfItem(atPath: source.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw CocoaError(.fileReadUnsupportedScheme, userInfo: [NSURLErrorKey: source])
        }
        try manager.createDirectory(at: directory, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        do {
            try manager.copyItem(at: source, to: input)
        } catch {
            try manager.removeItem(at: directory)
            throw error
        }
    }

    /// Call after the queue has consumed the output, or after a terminal failure.
    func remove() throws {
        try FileManager.default.removeItem(at: directory)
    }
}
