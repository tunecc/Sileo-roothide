import Foundation

/// Accessed on DownloadManager.aptQueue. Late callbacks cannot complete a newer confirmation.
struct QueuePreparationState {
    private var active: UUID?

    mutating func begin() -> UUID? {
        guard active == nil else { return nil }
        let token = UUID()
        active = token
        return token
    }

    func accepts(_ token: UUID) -> Bool { active == token }

    mutating func finish(_ token: UUID) -> Bool {
        guard accepts(token) else { return false }
        active = nil
        return true
    }

    mutating func cancel() { active = nil }
}
