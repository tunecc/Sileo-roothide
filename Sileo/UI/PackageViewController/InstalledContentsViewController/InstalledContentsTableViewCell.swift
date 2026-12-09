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

class InstalledContentsTableViewCell: UITableViewCell {
    
    var fileManager: InstalledFileManager?
    public var node: FileNode?
    
    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        
        self.backgroundColor = .clear
        
        weak var weakSelf = self
        NotificationCenter.default.addObserver(weakSelf as Any,
                                               selector: #selector(updateSileoColors),
                                               name: SileoThemeManager.sileoChangedThemeNotification,
                                               object: nil)
        self.textLabel?.textColor = .sileoLabel
    }
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        
        self.backgroundColor = .clear
        
        weak var weakSelf = self
        NotificationCenter.default.addObserver(weakSelf as Any,
                                               selector: #selector(updateSileoColors),
                                               name: SileoThemeManager.sileoChangedThemeNotification,
                                               object: nil)
        self.textLabel?.textColor = .sileoLabel
    }
    
    @objc func updateSileoColors() {
        self.textLabel?.textColor = .sileoLabel
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()

        guard var imageFrame = imageView?.frame else {
            return
        }

        let offset = CGFloat(indentationLevel) * indentationWidth
        imageFrame.origin.x += offset
        imageView?.frame = imageFrame
    }
    
    @objc func openInFileManager(_ sender: UIMenuController?) {
        guard let node = node, let url = fileManager?.viewURL(path: jbroot(node.path)) else { return }
        UIApplication.shared.open(url)
    }
    
    @objc public func copyPath(_ sender: UIMenuController?) {
        guard let node = node else { return }
        UIPasteboard.general.string = node.path
    }
}
