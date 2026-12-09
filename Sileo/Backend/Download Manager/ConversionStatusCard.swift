import UIKit

/// Lives on the install screen's window so queue refreshes do not replace progress.
final class ConversionStatusCard: UIStackView {
    private let icon = UIImageView()
    private let sweep = CAGradientLayer()
    private let stage = UILabel()
    private let indicator = UIActivityIndicatorView(style: .gray)
    private let details = UITextView()
    private let actions = UIStackView()
    private var handlers: [() -> Void] = []

    init(package: Package, host: UIView) {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 6
        isLayoutMarginsRelativeArrangement = true
        layoutMargins = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        let panel = UIView()
        if #available(iOS 13, *) { panel.backgroundColor = .secondarySystemBackground }
        else { panel.backgroundColor = .white }
        panel.layer.cornerRadius = 14
        panel.layer.borderColor = host.tintColor.withAlphaComponent(0.35).cgColor
        panel.layer.borderWidth = 1
        panel.translatesAutoresizingMaskIntoConstraints = false
        insertSubview(panel, at: 0)
        NSLayoutConstraint.activate([panel.topAnchor.constraint(equalTo: topAnchor), panel.bottomAnchor.constraint(equalTo: bottomAnchor),
                                     panel.leadingAnchor.constraint(equalTo: leadingAnchor), panel.trailingAnchor.constraint(equalTo: trailingAnchor)])
        let title = UILabel()
        title.font = .preferredFont(forTextStyle: .headline)
        title.text = "\(package.name) · \(package.version)"
        icon.image = package.defaultIcon
        icon.contentMode = .scaleAspectFit
        icon.clipsToBounds = true
        icon.layer.cornerRadius = 8
        icon.widthAnchor.constraint(equalToConstant: 36).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 36).isActive = true
        sweep.colors = [UIColor.clear.cgColor, host.tintColor.withAlphaComponent(0.6).cgColor, UIColor.clear.cgColor]
        sweep.startPoint = CGPoint(x: 0, y: 0.5)
        sweep.endPoint = CGPoint(x: 1, y: 0.5)
        sweep.frame = CGRect(x: 0, y: 0, width: 36, height: 36)
        icon.layer.addSublayer(sweep)
        let heading = UIStackView(arrangedSubviews: [icon, title, indicator])
        heading.alignment = .center
        heading.spacing = 8
        addArrangedSubview(heading)
        stage.font = .preferredFont(forTextStyle: .subheadline)
        stage.numberOfLines = 4
        addArrangedSubview(stage)
        details.isEditable = false
        details.isSelectable = true
        details.backgroundColor = .clear
        details.font = .preferredFont(forTextStyle: .footnote)
        details.isHidden = true
        addArrangedSubview(details)
        let detailsHeight = details.heightAnchor.constraint(equalToConstant: 92)
        detailsHeight.priority = .defaultHigh
        detailsHeight.isActive = true
        actions.axis = .vertical
        addArrangedSubview(actions)
        host.addSubview(self)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([leadingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.leadingAnchor, constant: 12),
                                     trailingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.trailingAnchor, constant: -12),
                                     bottomAnchor.constraint(equalTo: host.safeAreaLayoutGuide.bottomAnchor, constant: -8)])
    }

    required init(coder: NSCoder) { fatalError("Use init(package:host:)") }

    func display(_ message: String, working: Bool) {
        sweep.removeAllAnimations()
        sweep.isHidden = !working || UIAccessibility.isReduceMotionEnabled
        if !sweep.isHidden {
            let motion = CABasicAnimation(keyPath: "transform.translation.x")
            motion.fromValue = -36
            motion.toValue = 36
            motion.duration = 1.3
            motion.repeatCount = .infinity
            sweep.add(motion, forKey: "conversionSweep")
        }
        details.text = nil
        details.isHidden = true
        stage.text = message
        if working && !UIAccessibility.isReduceMotionEnabled { indicator.startAnimating() }
        else { indicator.stopAnimating() }
        if UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: stage, duration: 0.12, options: .transitionCrossDissolve, animations: nil)
        }
        actions.arrangedSubviews.forEach { $0.removeFromSuperview() }
        handlers.removeAll()
    }

    func displayFailure(stage: String, detail: String) {
        display(stage, working: false)
        details.isHidden = false
        details.text = detail
        details.setContentOffset(.zero, animated: false)
        action(String(localizationKey: "Conversion_CopyLog")) { UIPasteboard.general.string = detail }
    }

    func action(_ title: String, _ handler: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.tag = handlers.count
        handlers.append(handler)
        button.addTarget(self, action: #selector(performAction(_:)), for: .touchUpInside)
        actions.addArrangedSubview(button)
    }

    @objc private func performAction(_ button: UIButton) { handlers[button.tag]() }
}
