import UIKit

enum DetailLongPressProvider: String, CaseIterable {
    case external, sileo

    static let didChange = Notification.Name("DetailLongPressProviderDidChange")
    private static let key = "DetailLongPressProvider"

    var title: String {
        String(localizationKey: self == .sileo ? "Sileo Full-Page Translation" : "External Tweak")
    }

    static func current(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .external
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.key)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}

/// All UI and cache access is serialized on the main actor.
@available(iOS 15, *)
@MainActor
final class DetailTranslationController: NSObject, UIGestureRecognizerDelegate {
    private enum Mode: String, CaseIterable {
        case original = "Original", translated = "Translated", bilingual = "Compared"
    }

    private struct Reading {
        var mode = Mode.original
        var source: Locale?
        var target = SystemTranslator.preferredTarget
    }

    private let defaults: UserDefaults
    private let targetKey = "DepictionTranslationTargetLanguage"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var preferredTarget: Locale {
        defaults.string(forKey: targetKey).map(Locale.init(identifier:)) ?? SystemTranslator.preferredTarget
    }

    private static let cache = TranslationCache()
    private var reading = Reading()
    private var refreshing: Reading?
    private var sourcePage = [String: Any]()
    private var packageKey = ""
    private var task: Task<Void, Never>?
    private weak var progress: UIAlertController?
    weak var host: UIViewController?
    var render: (([String: Any]) -> Void)?

    private var longPress: UILongPressGestureRecognizer?

    func updateLongPress(on body: UIView?) {
        let target = DetailLongPressProvider.current(in: defaults) == .sileo ? body : nil
        if let existing = longPress {
            if let target = target, existing.view === target { return }
            existing.view?.removeGestureRecognizer(existing)
            longPress = nil
        }
        guard let target = target else { return }
        let gesture = UILongPressGestureRecognizer(target: self, action: #selector(translateBody(_:)))
        gesture.delegate = self
        target.addGestureRecognizer(gesture)
        longPress = gesture
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        var prose = false
        while let current = view {
            if current is UIControl || (current as? DepictionBaseView)?.isActionable == true { return false }
            if let text = current as? CSTextView {
                if text.renderView.hasLink(at: touch.location(in: text.renderView)) { return false }
                prose = true
            }
            if current is DepictionLabelView || current is DepictionHeaderView || current is DepictionSubheaderView { prose = true }
            if current === gestureRecognizer.view { return prose }
            view = current.superview
        }
        return false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other is UILongPressGestureRecognizer && other.view is CSTextView
    }

    @objc private func translateBody(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, !sourcePage.isEmpty, host?.presentedViewController == nil else { return }
        var next = reading
        next.target = preferredTarget
        next.mode = .translated
        apply(next)
    }

    func replaceSource(_ page: [String: Any], package: Package) {
        cancel()
        let key = [package.package, package.version, package.sourceFile ?? ""].joined(separator: "\n")
        var previous = key == packageKey ? (refreshing ?? reading) : Reading()
        previous.target = preferredTarget
        refreshing = nil
        reading = previous
        reading.mode = .original
        packageKey = key
        sourcePage = page
        if previous.mode != .original { apply(previous, interactive: false) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        progress?.dismiss(animated: false)
        progress = nil
    }

    func menu() -> UIMenu? {
        guard SystemTranslator.isPresent, !sourcePage.isEmpty else { return nil }
        let modes = Mode.allCases.map { mode in
            UIAction(title: String(localizationKey: mode.rawValue), state: reading.mode == mode ? .on : .off) { [weak self] _ in
                guard let self = self else { return }
                var next = self.reading
                next.target = self.preferredTarget
                next.mode = mode
                self.apply(next)
            }
        }
        return UIMenu(title: String(localizationKey: "Translate"), image: UIImage(systemName: "character.bubble"), children: [
            UIMenu(options: .displayInline, children: modes), languageMenu(source: true), languageMenu(source: false)
        ])
    }

    private func languageName(_ locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    func languageMenu(source: Bool) -> UIMenu {
        let chosen = source ? reading.source : preferredTarget
        let detect = String(localizationKey: "Detect Language")
        var children = [UIMenuElement]()
        if source {
            children.append(languageAction(nil, title: detect, selected: chosen == nil, source: true))
        }
        children.append(UIDeferredMenuElement.uncached { [weak self] complete in
            Task { @MainActor in
                guard let self = self, let list = await SystemTranslator.languages() else {
                    complete([UIAction(title: String(localizationKey: "Translation Unavailable"), attributes: .disabled) { _ in }])
                    return
                }
                complete(self.languageOptions(source ? list.sources : list.targets, source: source, chosen: chosen))
            }
        })
        let menu = UIMenu(title: String(localizationKey: source ? "Source Language" : "Target Language"), children: children)
        menu.subtitle = chosen.map(languageName) ?? detect
        return menu
    }

    func languageOptions(_ locales: [Locale], source: Bool, chosen: Locale?) -> [UIAction] {
        let sorted = locales.map { (locale: $0, title: languageName($0)) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let selected = chosen.flatMap { choice in
            sorted.first { $0.locale == choice } ?? sorted.first { SystemTranslator.equivalentLanguage($0.locale, choice) }
        }
        return sorted.map { option in
            languageAction(option.locale, title: option.title, selected: option.locale == selected?.locale, source: source)
        }
    }

    private func languageAction(_ locale: Locale?, title: String, selected: Bool, source: Bool) -> UIAction {
        UIAction(title: title, state: selected ? .on : .off) { [weak self] _ in
            guard let self = self else { return }
            var next = self.reading
            if source {
                next.source = locale
            } else if let target = locale {
                self.defaults.set(target.identifier, forKey: self.targetKey)
            }
            next.target = self.preferredTarget
            self.apply(next)
        }
    }

    private func apply(_ next: Reading, interactive: Bool = true) {
        cancel()
        refreshing = interactive ? nil : next
        guard let host = host else { return }
        if next.mode == .original {
            reading = next
            render?(sourcePage)
            return
        }
        let pair = (next.source?.identifier ?? "auto") + ">" + next.target.identifier
        let known = Self.cache.translations(package: packageKey, pair: pair) ?? [:]
        let missing = DepictionTranslation.texts(in: sourcePage).filter { known[$0] == nil }
        func display(_ translations: [String: String]) {
            self.reading = next
            self.refreshing = nil
            self.render?(DepictionTranslation.replacing(self.sourcePage, with: translations, comparing: next.mode == .bilingual))
        }
        if missing.isEmpty { display(known); return }
        let alert = UIAlertController(title: String(localizationKey: "Translating…"), message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localizationKey: "Package_Cancel_Action"), style: .cancel) { [weak self] _ in self?.cancel() })
        progress = interactive ? alert : nil
        let start = { [weak self] in
            guard let self = self, !interactive || self.progress === alert else { return }
            self.task = Task {
                var message: String?
                do {
                    let values = try await SystemTranslator.translate(missing, from: next.source, to: next.target)
                    try Task.checkCancellation()
                    if let values = values {
                        let translations = known.merging(Dictionary(uniqueKeysWithValues: zip(missing, values))) { _, new in new }
                        Self.cache.store(translations, package: self.packageKey, pair: pair)
                        display(translations)
                    } else {
                        message = String(localizationKey: "Nothing to Translate")
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    switch error {
                    case SystemTranslator.Failure.failed(let reason): message = reason
                    case SystemTranslator.Failure.unsupportedLanguage: message = String(localizationKey: "Unsupported Language Pair")
                    default: message = String(localizationKey: "Translation Unavailable")
                    }
                }
                guard !Task.isCancelled else { return }
                if !interactive { self.refreshing = nil; self.task = nil; return }
                guard self.progress === alert else { return }
                self.progress = nil
                self.task = nil
                alert.dismiss(animated: true) { [weak self] in
                    guard let message = message, let host = self?.host, host.viewIfLoaded?.window != nil,
                          host.presentedViewController == nil else { return }
                    let note = UIAlertController(title: String(localizationKey: "Translate"), message: message, preferredStyle: .alert)
                    note.addAction(UIAlertAction(title: "OK", style: .default))
                    host.present(note, animated: true)
                }
            }
        }
        if interactive {
            host.present(alert, animated: true, completion: start)
        } else {
            start()
        }
    }
}
