//
//  UpdateBlockManager.swift
//  Sileo
//

import Foundation

enum UpdateBlockMode: String, Codable {
    case permanent
    case maxVersion
}

struct UpdateBlockRule: Codable, Equatable {
    var packageID: String
    var mode: UpdateBlockMode
    var maxVersion: String?
    var createdAt: Date
}

final class UpdateBlockManager {
    static let shared = UpdateBlockManager()
    static let didChangeNotification = Notification.Name("SileoUpdateBlockDidChange")

    private static let storageKey = "UpdateBlockRules"

    /// The durable copy lives outside the app container; reinstalling Sileo can
    /// replace the app data that backs `UserDefaults`.
    static let defaultStoreURL: URL? = {
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        return nil
        #else
        return URL(fileURLWithPath: "/var/mobile/Library/Sileo/UpdateBlockRules.json")
        #endif
    }()

    private let defaults: UserDefaults
    private let storeURL: URL?
    private let lock = NSLock()

    private(set) var rulesByID: [String: UpdateBlockRule] = [:]

    /// Returns true when lhs is strictly greater than rhs (dpkg order).
    var versionIsGreater: (String, String) -> Bool = { lhs, rhs in
        DpkgWrapper.isVersion(lhs, greaterThan: rhs)
    }

    init(defaults: UserDefaults = .standard, storeURL: URL? = UpdateBlockManager.defaultStoreURL) {
        self.defaults = defaults
        self.storeURL = storeURL
        reloadFromDefaults()
    }

    func rule(for packageID: String) -> UpdateBlockRule? {
        let id = normalize(packageID)
        lock.lock(); defer { lock.unlock() }
        return rulesByID[id]
    }

    func isUpdateBlocked(packageID: String, candidateVersion: String) -> Bool {
        let id = normalize(packageID)
        guard !id.isEmpty else { return false }
        lock.lock()
        let rule = rulesByID[id]
        lock.unlock()
        guard let rule else { return false }
        switch rule.mode {
        case .permanent:
            return true
        case .maxVersion:
            guard let max = rule.maxVersion, !max.isEmpty else { return false }
            // Block when candidate is NOT strictly greater than max ⇒ candidate ≤ max
            return !versionIsGreater(candidateVersion, max)
        }
    }

    func blockPermanently(packageID: String) {
        let id = normalize(packageID)
        guard !id.isEmpty else { return }
        let rule = UpdateBlockRule(packageID: id, mode: .permanent, maxVersion: nil, createdAt: Date())
        setRule(rule)
    }

    func blockMaxVersion(packageID: String, version: String) {
        let id = normalize(packageID)
        let ver = version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !ver.isEmpty else { return }
        let rule = UpdateBlockRule(packageID: id, mode: .maxVersion, maxVersion: ver, createdAt: Date())
        setRule(rule)
    }

    func unblock(packageID: String) {
        let id = normalize(packageID)
        guard !id.isEmpty else { return }
        lock.lock()
        rulesByID.removeValue(forKey: id)
        persistLocked()
        lock.unlock()
        notify()
    }

    func clearAll() {
        lock.lock()
        rulesByID.removeAll()
        persistLocked()
        lock.unlock()
        notify()
    }

    func allRulesSorted() -> [UpdateBlockRule] {
        lock.lock()
        let values = Array(rulesByID.values)
        lock.unlock()
        return values.sorted { $0.packageID.localizedCaseInsensitiveCompare($1.packageID) == .orderedAscending }
    }

    // MARK: - Private

    private func normalize(_ packageID: String) -> String {
        packageID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func setRule(_ rule: UpdateBlockRule) {
        lock.lock()
        rulesByID[rule.packageID] = rule
        persistLocked()
        lock.unlock()
        notify()
    }

    private func reloadFromDefaults() {
        lock.lock()
        defer { lock.unlock() }
        let stored = loadStoredRules()
        var map: [String: UpdateBlockRule] = [:]
        for var rule in stored.rules {
            rule.packageID = normalize(rule.packageID)
            if rule.packageID.isEmpty { continue }
            if rule.mode == .maxVersion {
                let v = rule.maxVersion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if v.isEmpty { continue }
                rule.maxVersion = v
            }
            map[rule.packageID] = rule
        }
        rulesByID = map
        if stored.needsMigration {
            persistLocked()
        }
    }

    /// Prefers the durable file and falls back to the legacy UserDefaults copy.
    /// `needsMigration` asks the caller to write the legacy copy to disk.
    private func loadStoredRules() -> (rules: [UpdateBlockRule], needsMigration: Bool) {
        if let storeURL, let data = try? Data(contentsOf: storeURL),
           let rules = try? JSONDecoder().decode([UpdateBlockRule].self, from: data) {
            return (rules, false)
        }
        guard let data = defaults.data(forKey: Self.storageKey),
              let rules = try? JSONDecoder().decode([UpdateBlockRule].self, from: data) else {
            return ([], false)
        }
        return (rules, storeURL != nil)
    }

    private func persistLocked() {
        let array = Array(rulesByID.values)
        guard let data = try? JSONEncoder().encode(array) else { return }
        defaults.set(data, forKey: Self.storageKey)
        guard let storeURL else { return }
        do {
            try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: storeURL, options: .atomic)
        } catch {
            NSLog("SileoLog: update block rules durable write failed: \(error)")
            // Stay consistent on the next launch instead of resurrecting an
            // older rule set from a stale file.
            try? FileManager.default.removeItem(at: storeURL)
        }
    }

    private func notify() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        }
    }
}
