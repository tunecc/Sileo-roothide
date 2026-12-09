//
//  InstalledContentsTableViewCell.swift
//  Sileo
//
//  Created by CoolStar on 8/4/19.
//  Copyright © 2022 Sileo Team. All rights reserved.
//

import Foundation

enum InstalledFileManager: String, CaseIterable {
    case filza
    case fila

    static func preferred(canOpen: (URL) -> Bool) -> Self? {
        allCases.first { manager in
            guard let url = URL(string: manager.rawValue + "://") else { return false }
            return canOpen(url)
        }
    }

    var menuTitle: String {
        let name = self == .filza ? "Filza" : "Fila"
        return String(format: String(localizationKey: "Open_In_File_Manager"), name)
    }

    func viewURL(path: String) -> URL? {
        guard path.hasPrefix("/") else { return nil }
        var components = URLComponents()
        components.scheme = rawValue
        components.host = "view"
        // Filza's existing route includes a slash before the absolute path.
        components.path = self == .filza ? "/" + path : path
        return components.url
    }
}

private final class TreeGuides: UIView {
    static let indent: CGFloat = 14
    var levels = [Bool]() { didSet { setNeedsDisplay() } }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0 else { return }
        let pixel = 1 / contentScaleFactor
        context.setLineWidth(pixel)
        context.setStrokeColor(UIColor.sileoLabel.withAlphaComponent(0.60).cgColor)
        let count = Int(bounds.width / Self.indent)
        let visible = levels.suffix(count)
        for (column, continues) in visible.enumerated() {
            let last = column == visible.count - 1
            guard last || continues else { continue }
            let x = Self.indent * (CGFloat(column) + 0.5) + pixel / 2
            let middle = floor(bounds.midY / pixel) * pixel + pixel / 2
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: continues ? bounds.height : middle))
            if last {
                context.move(to: CGPoint(x: x, y: middle))
                context.addLine(to: CGPoint(x: bounds.width - 1, y: middle))
            }
        }
        context.strokePath()
    }
}

class InstalledContentsTableViewCell: UITableViewCell {
    private let guides = TreeGuides()
    private let nameLabel = UILabel()
    private let sizeLabel = UILabel()
    private var node: FileNode?
    private var fileManager: InstalledFileManager?

    static var nameFont: UIFont {
        let base: UIFont
        if #available(iOS 13.0, *) {
            base = .monospacedSystemFont(ofSize: 14, weight: .regular)
        } else {
            base = UIFont(name: "Menlo-Regular", size: 14) ?? .systemFont(ofSize: 14)
        }
        return UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: base)
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        guides.backgroundColor = .clear
        guides.isOpaque = false
        guides.contentMode = .redraw
        nameLabel.lineBreakMode = .byTruncatingMiddle
        sizeLabel.textAlignment = .right
        for child in [guides, nameLabel, sizeLabel] { contentView.addSubview(child) }
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError("Use the registered table cell class") }

    func configure(_ row: FileNode.Row, collapsed: Bool, manager: InstalledFileManager?) {
        let node = row.node
        self.node = node
        fileManager = manager
        guides.levels = row.hasFollowingSibling
        let name = node.path == "/" ? (Bootstrap.roothide ? "jbroot:/" : "/") : node.name + (node.isDirectory ? "/" : "")
        nameLabel.text = collapsed ? "▸ " + name : name
        nameLabel.font = Self.nameFont
        nameLabel.textColor = .sileoLabel
        sizeLabel.text = node.sizeText
        sizeLabel.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .monospacedDigitSystemFont(ofSize: 12, weight: .regular))
        sizeLabel.textColor = UIColor.sileoLabel.withAlphaComponent(0.72)
        accessibilityLabel = node.path
        accessibilityValue = node.sizeText
        accessibilityTraits = node.canCollapse ? .button : .staticText
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = contentView.bounds.insetBy(dx: 10, dy: 0)
        let sizeWidth = min(max(0, ceil(sizeLabel.intrinsicContentSize.width)), bounds.width / 2)
        let space = sizeLabel.text == nil ? 0 : sizeWidth + 8
        let maxColumns = max(0, Int((bounds.width - space - 88) / TreeGuides.indent))
        let indent = CGFloat(min(maxColumns, guides.levels.count)) * TreeGuides.indent
        guides.frame = CGRect(x: bounds.minX, y: 0, width: indent, height: bounds.height)
        nameLabel.frame = CGRect(x: bounds.minX + indent, y: 0, width: max(0, bounds.width - indent - space), height: bounds.height)
        sizeLabel.frame = CGRect(x: bounds.maxX - sizeWidth, y: 0, width: sizeWidth, height: bounds.height)
    }

    @objc func openInFileManager(_ sender: UIMenuController?) {
        guard let node = node, let url = fileManager?.viewURL(path: jbroot(node.path)) else { return }
        UIApplication.shared.open(url)
    }

    @objc func copyPath(_ sender: UIMenuController?) {
        guard let node = node else { return }
        UIPasteboard.general.string = node.path
    }
}
