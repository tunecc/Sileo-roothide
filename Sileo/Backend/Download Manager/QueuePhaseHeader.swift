import UIKit

/// Batch milestones stay visible while the heading describes the current package or error.
final class QueuePhaseHeader: UIView {
    enum Step: Int, CaseIterable {
        case prepare, download, convert, install, uninstall, finish

        var name: String {
            let key: String
            switch self {
            case .prepare: key = "Queue_StepPrepare"
            case .download: key = "Queue_StepDownload"
            case .convert: key = "Queue_StepConvert"
            case .install: key = "Queue_StepInstall"
            case .uninstall: key = "Queue_StepUninstall"
            case .finish: key = "Queue_StepFinish"
            }
            return String(localizationKey: key)
        }
    }

    private let title = UILabel()
    private let count = UILabel()
    private let content = UIView()
    private let captions = Step.allCases.map { _ in UILabel() }
    private let markers = Step.allCases.map { _ in UILabel() }
    private let connectors = Step.allCases.dropFirst().map { _ in UIView() }
    private let activityRing = CAShapeLayer()
    private var showsActivity = false
    private var previousTitle: String?
    private(set) var displayedCategory: UIContentSizeCategory?

    init() {
        super.init(frame: .zero)
        content.layer.cornerRadius = 16
        addSubview(content)
        content.addSubview(title)
        content.addSubview(count)
        title.font = .preferredFont(forTextStyle: .headline)
        title.numberOfLines = 0
        title.adjustsFontForContentSizeCategory = true
        count.font = .preferredFont(forTextStyle: .subheadline)
        count.adjustsFontForContentSizeCategory = true
        for connector in connectors {
            connector.layer.cornerRadius = 1
            content.addSubview(connector)
        }
        activityRing.fillColor = UIColor.clear.cgColor
        activityRing.lineCap = .round
        activityRing.lineWidth = 2.5
        activityRing.strokeEnd = 0.68
        content.layer.addSublayer(activityRing)
        for step in Step.allCases {
            let marker = markers[step.rawValue]
            marker.font = .systemFont(ofSize: 13, weight: .bold)
            marker.textAlignment = .center
            marker.layer.cornerRadius = 11
            marker.layer.borderWidth = 1.5
            marker.clipsToBounds = true
            let label = captions[step.rawValue]
            label.text = step.name
            label.textAlignment = .center
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
            content.addSubview(marker)
            content.addSubview(label)
        }
        isAccessibilityElement = true
        accessibilityTraits = .header
        NotificationCenter.default.addObserver(self, selector: #selector(updateMotion),
                                               name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateMotion()
    }

    @objc private func updateMotion() {
        guard showsActivity, window != nil, !UIAccessibility.isReduceMotionEnabled else {
            activityRing.removeAnimation(forKey: "rotation")
            return
        }
        guard activityRing.animation(forKey: "rotation") == nil else { return }
        let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
        rotation.fromValue = 0
        rotation.toValue = CGFloat.pi * 2
        rotation.duration = 1.65
        rotation.repeatCount = .infinity
        rotation.timingFunction = CAMediaTimingFunction(name: .linear)
        activityRing.add(rotation, forKey: "rotation")
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    func display(title text: String, current: Step, completed: Set<Step>, failed: Bool, count value: String, width: CGFloat, running: Bool = true, steps: [Step] = Step.allCases) {
        let changed = previousTitle != text
        let primary: UIColor
        let secondary: UIColor
        let surface: UIColor
        if #available(iOS 13, *) {
            primary = .label
            secondary = .secondaryLabel
            surface = .secondarySystemGroupedBackground
        } else {
            primary = .darkText
            secondary = .darkGray
            surface = .white
        }
        title.textColor = primary
        title.text = text
        count.text = value
        count.textColor = secondary
        count.font = .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .medium)
        content.backgroundColor = surface
        content.layer.borderWidth = 1 / UIScreen.main.scale
        content.layer.borderColor = secondary.withAlphaComponent(0.26).cgColor
        showsActivity = running && !failed && steps.contains(current) && !completed.contains(current)
        activityRing.isHidden = !showsActivity
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for step in Step.allCases {
            let visible = steps.contains(step)
            markers[step.rawValue].isHidden = !visible
            captions[step.rawValue].isHidden = !visible
        }
        for (index, connector) in connectors.enumerated() {
            connector.isHidden = index >= max(steps.count - 1, 0)
        }

        let font = UIFont.preferredFont(forTextStyle: .caption1, compatibleWith: traitCollection)
        let bold = UIFont(descriptor: font.fontDescriptor.withSymbolicTraits(.traitBold) ?? font.fontDescriptor, size: font.pointSize)
        let w = max(width - 32, 1)
        let inset: CGFloat = 12
        let gap: CGFloat = 4
        let usable = max(w - inset * 2, 1)
        let columnWidth = max((usable - gap * CGFloat(max(steps.count - 1, 0))) / CGFloat(max(steps.count, 1)), 1)
        displayedCategory = traitCollection.preferredContentSizeCategory
        let vertical = traitCollection.preferredContentSizeCategory.isAccessibilityCategory || steps.contains {
            ceil((($0.name) as NSString).size(withAttributes: [.font: bold]).width) > columnWidth
        }
        let unlimited = CGFloat.greatestFiniteMagnitude
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        func rect(_ leading: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: rtl ? w - leading - width : leading, y: y, width: width, height: height)
        }
        let countSize = count.sizeThatFits(CGSize(width: usable, height: unlimited))
        let countWidth = min(ceil(countSize.width), usable / 2)
        let titleWidth = max(1, usable - countWidth - (value.isEmpty ? 0 : 8))
        let headerHeight = ceil(max(title.sizeThatFits(CGSize(width: titleWidth, height: unlimited)).height, countSize.height))
        title.frame = rect(inset, 14, titleWidth, headerHeight)
        count.frame = rect(w - inset - countWidth, 14, countWidth, headerHeight)
        let top = headerHeight + 28
        var bottom = top
        var descriptions: [String] = []
        for (position, step) in steps.enumerated() {
            let index = step.rawValue
            let marker = markers[index]
            let label = captions[index]
            label.textAlignment = vertical ? .natural : .center
            let active = current == step && !completed.contains(step)
            let done = completed.contains(step)
            let error = active && failed
            let accent: UIColor = error ? Dusk.errorColor : tintColor
            let diameter: CGFloat = 24
            marker.layer.cornerRadius = diameter / 2
            marker.layer.borderWidth = active || done ? 0 : 1
            marker.layer.borderColor = secondary.withAlphaComponent(0.32).cgColor
            marker.backgroundColor = done ? accent : (active ? accent.withAlphaComponent(0.13) : surface)
            marker.textColor = done ? .white : (active ? accent : secondary)
            marker.text = error ? "!" : (done ? "✓" : String(position + 1))
            label.font = active ? bold : font
            label.textColor = active || done ? primary : secondary
            if vertical {
                let labelWidth = max(usable - diameter - 8, 1)
                let height = ceil(max(diameter, label.sizeThatFits(CGSize(width: labelWidth, height: unlimited)).height))
                let y = position == 0 ? top : bottom + 14
                marker.frame = rect(inset, y + (height - diameter) / 2, diameter, diameter)
                label.frame = rect(inset + diameter + 8, y, labelWidth, height)
                bottom = y + height
            } else {
                let leading = inset + CGFloat(position) * (columnWidth + gap)
                marker.frame = rect(leading + (columnWidth - diameter) / 2, top, diameter, diameter)
                let height = ceil(label.sizeThatFits(CGSize(width: columnWidth, height: unlimited)).height)
                label.frame = rect(leading, top + diameter + 5, columnWidth, height)
                bottom = max(bottom, label.frame.maxY)
            }
            let key = error ? "Queue_StepFailed" : (done ? "Queue_StepDone" : (active ? "Queue_StepCurrent" : "Queue_StepPending"))
            descriptions.append(step.name + ", " + String(localizationKey: key))
            if active {
                activityRing.bounds = CGRect(x: 0, y: 0, width: diameter + 6, height: diameter + 6)
                activityRing.position = marker.center
                activityRing.path = UIBezierPath(ovalIn: activityRing.bounds.insetBy(dx: 2, dy: 2)).cgPath
                activityRing.strokeColor = accent.cgColor
            }
            if position > 0 {
                let previous = markers[steps[position - 1].rawValue].center
                let center = marker.center
                let clearance = diameter / 2 + 3
                let link = connectors[position - 1]
                if vertical {
                    link.frame = CGRect(x: center.x - 1, y: previous.y + clearance, width: 2,
                                        height: max(0, center.y - previous.y - 2 * clearance))
                } else {
                    link.frame = CGRect(x: min(previous.x, center.x) + clearance, y: center.y - 1,
                                        width: max(0, abs(center.x - previous.x) - 2 * clearance), height: 2)
                }
                link.backgroundColor = completed.contains(steps[position - 1]) && (active || done)
                    ? tintColor.withAlphaComponent(0.65) : secondary.withAlphaComponent(0.22)
            }
        }
        CATransaction.commit()
        updateMotion()
        if changed && window != nil && !UIAccessibility.isReduceMotionEnabled {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.18
            title.layer.add(fade, forKey: "queuePhase")
        }
        previousTitle = text
        accessibilityLabel = [text, value].filter { !$0.isEmpty }.joined(separator: ", ")
        accessibilityValue = descriptions.joined(separator: ". ")
        if changed && window != nil && UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: accessibilityLabel)
        }
        let height = bottom + 14
        frame.size = CGSize(width: width, height: height + 16)
        content.frame = CGRect(x: 16, y: 8, width: w, height: height)
    }
}

/// Ordered stages for one confirmed queue batch. Steps that do not occur are omitted.
struct QueuePhasePlan: Equatable {
    let steps: [QueuePhaseHeader.Step]

    static func make(hasInstall: Bool, hasUninstall: Bool, needsDownload: Bool, hasConversion: Bool) -> QueuePhasePlan {
        guard hasInstall || hasUninstall || hasConversion else { return QueuePhasePlan(steps: []) }
        var steps: [QueuePhaseHeader.Step] = [.prepare]
        if needsDownload || hasConversion { steps.append(.download) }
        if hasConversion { steps.append(.convert) }
        if hasInstall || hasConversion { steps.append(.install) }
        if hasUninstall { steps.append(.uninstall) }
        steps.append(.finish)
        return QueuePhasePlan(steps: steps)
    }
}

/// Header visibility and plan selection for the current queue batch.
enum QueuePhasePresentation {
    static func plan(frozen: QueuePhasePlan?, current: @autoclosure () -> QueuePhasePlan) -> QueuePhasePlan {
        frozen ?? current()
    }

    static func shouldShow(hasPreparationRows: Bool, isBatchConfirmed: Bool, plan: QueuePhasePlan) -> Bool {
        hasPreparationRows || (isBatchConfirmed && !plan.steps.isEmpty)
    }
}

/// Installation/removal activity used to highlight the active execution step.
struct QueueExecutionState: Equatable {
    struct Activity: Equatable {
        let isRemoval: Bool
        let isComplete: Bool
        let lastActiveTick: Int
    }

    let current: QueuePhaseHeader.Step?
    let completed: Set<QueuePhaseHeader.Step>

    /// Attributes a failed transaction to the most recently active incomplete action.
    /// Stale incomplete actions, fully completed batches and silent failures return nil;
    /// the caller then falls back to the batch plan.
    static func failedStep(activities: [Activity]) -> QueuePhaseHeader.Step? {
        guard let latestTick = activities.map(\.lastActiveTick).max(),
              let latest = activities.last(where: { !$0.isComplete && $0.lastActiveTick == latestTick })
        else { return nil }
        return latest.isRemoval ? .uninstall : .install
    }

    static func completedBeforeFailure(preparation: Set<QueuePhaseHeader.Step>,
                                       executed: Set<QueuePhaseHeader.Step>,
                                       failed: QueuePhaseHeader.Step,
                                       steps: [QueuePhaseHeader.Step]) -> Set<QueuePhaseHeader.Step> {
        preparation.union(executed).subtracting([failed]).intersection(steps)
    }

    static func make(activities: [Activity], isFinished: Bool) -> QueueExecutionState {
        let installs = activities.filter { !$0.isRemoval }
        let removals = activities.filter { $0.isRemoval }
        var completed = Set<QueuePhaseHeader.Step>()

        if isFinished {
            if !installs.isEmpty { completed.insert(.install) }
            if !removals.isEmpty { completed.insert(.uninstall) }
            return QueueExecutionState(current: .finish, completed: completed)
        }

        if !installs.isEmpty && installs.allSatisfy({ $0.isComplete }) { completed.insert(.install) }
        if !removals.isEmpty && removals.allSatisfy({ $0.isComplete }) { completed.insert(.uninstall) }

        let activeInstalls = installs.filter { !$0.isComplete }
        let activeRemovals = removals.filter { !$0.isComplete }
        let current: QueuePhaseHeader.Step?
        if !activeInstalls.isEmpty && !activeRemovals.isEmpty {
            let installTick = activeInstalls.map(\.lastActiveTick).max() ?? 0
            let removalTick = activeRemovals.map(\.lastActiveTick).max() ?? 0
            current = removalTick > installTick ? .uninstall : .install
        } else if !activeInstalls.isEmpty {
            current = .install
        } else if !activeRemovals.isEmpty {
            current = .uninstall
        } else if !installs.isEmpty || !removals.isEmpty {
            current = .finish
        } else {
            current = nil
        }
        return QueueExecutionState(current: current, completed: completed)
    }
}
