import Foundation
import Evander

/// The share sheet retains this file until the receiving activity finishes.
final class ExportedPackageArchive {
    let url: URL
    private let directory: URL

    init(taking source: URL, package: Package) throws {
        let manager = FileManager.default
        directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.+~-")
        let parts = [package.package, package.version, package.architecture].compactMap { $0 }.map {
            $0.components(separatedBy: allowed.inverted).joined(separator: "_")
        }
        let name = parts.joined(separator: "_").prefix(220)
        url = directory.appendingPathComponent(String(name) + ".deb")
        try manager.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            try manager.moveItem(at: source, to: url)
        } catch {
            try? manager.removeItem(at: directory)
            throw error
        }
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}

/// Start, cancel and deliver the result on the main queue. File verification runs off it.
final class PackageArchiveExport {
    private var task: EvanderDownloader?
    private var active = true
    private let verification = Progress(totalUnitCount: 1)

    func cancel() {
        active = false
        verification.cancel()
        task?.cancel()
        task = nil
    }

    func download(package: Package, repo: Repo, manager: DownloadManager = .shared,
                  progress: @escaping (DownloadProgress) -> Void,
                  completion: @escaping (Result<ExportedPackageArchive, Swift.Error>) -> Void) {
        func finish(_ result: Result<ExportedPackageArchive, Swift.Error>) {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.active else { return }
                self.active = false
                self.task = nil
                completion(result)
            }
        }
        manager.resolveArchiveExportURL(package: package, repo: repo) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, self.active, self.task == nil else { return }
                switch result {
                case .failure(let error): finish(.failure(error))
                case .success(let url):
                    let verification = self.verification
                    self.task = RepoManager.shared.queue(from: url, progress: { [weak self] _, update in
                        DispatchQueue.main.async {
                            if self?.active == true { progress(update) }
                        }
                    }, success: { _, _, file in
                        defer { try? FileManager.default.removeItem(at: file) }
                        finish(Result { try manager.prepareArchiveForSharing(package, downloadedFile: file, cancelled: { verification.isCancelled }) })
                    }, failure: { _, status, error in
                        let message = String(format: String(localizationKey: "Download_Failing_Status_Code", type: .error), status)
                        finish(.failure(error ?? NSError(domain: NSURLErrorDomain, code: status,
                                                         userInfo: [NSLocalizedDescriptionKey: message])))
                    })
                    guard let task = self.task else { finish(.failure(URLError(.badURL))); return }
                    task.resume()
                }
            }
        }
    }
}
