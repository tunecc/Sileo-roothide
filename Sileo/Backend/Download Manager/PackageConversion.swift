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
