//
//  DepictionSubheaderView.swift
//  Sileo
//
//  Created by CoolStar on 7/6/19.
//  Copyright © 2022 Sileo Team. All rights reserved.
//

import Foundation

class DepictionSubheaderView: DepictionBaseView {
    var headerLabel: CopyableLabel?
    let useMargins: Bool
    let useBottomMargin: Bool

    required init?(dictionary: [String: Any], viewController: UIViewController, tintColor: UIColor, isActionable: Bool) {
        guard let title = dictionary["title"] as? String else {
            return nil
        }
        useMargins = (dictionary["useMargins"] as? Bool) ?? true
        useBottomMargin = (dictionary["useBottomMargin"] as? Bool) ?? true

        headerLabel = CopyableLabel(frame: .zero)
        super.init(dictionary: dictionary, viewController: viewController, tintColor: tintColor, isActionable: isActionable)

        let useBoldText = (dictionary["useBoldText"] as? Bool) ?? false
        if useBoldText {
            headerLabel?.textColor = .sileoLabel
            headerLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
            
            weak var weakSelf = self
            NotificationCenter.default.addObserver(weakSelf as Any,
                                                   selector: #selector(updateSileoColors),
                                                   name: SileoThemeManager.sileoChangedThemeNotification,
                                                   object: nil)
        } else {
            headerLabel?.textColor = UIColor(white: 175.0/255.0, alpha: 1)
            headerLabel?.font = UIFont.systemFont(ofSize: 14)
        }
        headerLabel?.numberOfLines = title.contains("\n") ? 0 : 1
        headerLabel?.text = title

        let alignment = (dictionary["alignment"] as? Int) ?? 0
        switch alignment {
        case 1: do {
            headerLabel?.textAlignment = .center
            break
            }
        case 2: do {
            headerLabel?.textAlignment = .right
            break
            }
        default: do {
            headerLabel?.textAlignment = .left
            break
            }
        }

        addSubview(headerLabel!)
    }

    required public init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    @objc func updateSileoColors() {
        headerLabel?.textColor = .sileoLabel
    }

    private func textHeight(width: CGFloat) -> CGFloat {
        guard let label = headerLabel, label.numberOfLines == 0 else { return 20 }
        let size = CGSize(width: max(1, width - (useMargins ? 32 : 0)), height: .greatestFiniteMagnitude)
        return max(20, ceil(label.sizeThatFits(size).height))
    }

    override func depictionHeight(width: CGFloat) -> CGFloat {
        textHeight(width: width) + (useMargins ? (useBottomMargin ? 40 : 20) : 0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset: CGFloat = useMargins ? 16 : 0
        headerLabel?.frame = CGRect(x: inset, y: useMargins ? 20 : 0, width: bounds.width - inset * 2,
                                    height: textHeight(width: bounds.width))
    }
}
