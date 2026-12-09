import UIKit

class InstalledContentsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    var packageId = ""
    private let table = UITableView(frame: .zero, style: .plain)
    private var fileManager: InstalledFileManager?
    private var root: FileNode?
    private var rows: [FileNode.Row] = []
    private var collapsed = Set<String>()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localizationKey: "Package_Installed_Files_Page")
        navigationItem.largeTitleDisplayMode = .never
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.rowHeight = compactRowHeight
        table.dataSource = self
        table.delegate = self
        table.register(InstalledContentsTableViewCell.self, forCellReuseIdentifier: "path")
        view.addSubview(table)
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged),
                                               name: SileoThemeManager.sileoChangedThemeNotification, object: nil)
        fileManager = InstalledFileManager.preferred(canOpen: UIApplication.shared.canOpenURL)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                guard let root = try self?.readContents() else { return }
                let rows = root.rows(collapsed: [])
                DispatchQueue.main.async {
                    self?.root = root
                    self?.rows = rows
                    self?.table.reloadData()
                }
            } catch {
                DispatchQueue.main.async {
                    let label = UILabel()
                    label.text = error.localizedDescription
                    label.numberOfLines = 0
                    label.textAlignment = .center
                    self?.table.backgroundView = label
                }
            }
        }
    }

    func readContents() throws -> FileNode {
        #if targetEnvironment(simulator) || TARGET_SANDBOX
        let listURL = Bundle.main.url(forResource: "dpkg", withExtension: "list")
        #else
        let listURL: URL? = CommandPath.dpkgDir.appendingPathComponent("info").appendingPathComponent(packageId + ".list")
        #endif

        guard let listURL = listURL else { throw CocoaError(.fileNoSuchFile) }
        let contents = try String(contentsOf: listURL, encoding: .utf8)
        return FileNode.tree(paths: contents.components(separatedBy: .newlines), diskPath: { jbroot($0) })
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    @objc private func themeChanged() { table.reloadData() }

    private var compactRowHeight: CGFloat {
        ceil(InstalledContentsTableViewCell.nameFont.lineHeight) + 8
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            table.rowHeight = compactRowHeight
            table.reloadData()
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "path", for: indexPath) as! InstalledContentsTableViewCell
        let row = rows[indexPath.row]
        cell.configure(row, collapsed: collapsed.contains(row.node.path), manager: fileManager)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        let node = rows[indexPath.row].node
        guard node.canCollapse, let root = root else { return }
        if !collapsed.insert(node.path).inserted { collapsed.remove(node.path) }
        rows = root.rows(collapsed: collapsed)
        tableView.reloadData()
    }

    func tableView(_ tableView: UITableView, shouldShowMenuForRowAt indexPath: IndexPath) -> Bool {
        let copy = UIMenuItem(title: String(localizationKey: "Copy_Path"), action: #selector(InstalledContentsTableViewCell.copyPath(_:)))
        var items = [copy]
        if let manager = fileManager {
            items.append(UIMenuItem(title: manager.menuTitle, action: #selector(InstalledContentsTableViewCell.openInFileManager(_:))))
        }
        UIMenuController.shared.menuItems = items
        return true
    }

    func tableView(_ tableView: UITableView, canPerformAction action: Selector, forRowAt indexPath: IndexPath, withSender sender: Any?) -> Bool {
        action == #selector(InstalledContentsTableViewCell.copyPath(_:)) ||
            (fileManager != nil && action == #selector(InstalledContentsTableViewCell.openInFileManager(_:)))
    }

    func tableView(_ tableView: UITableView, performAction action: Selector, forRowAt indexPath: IndexPath, withSender sender: Any?) {
        guard let cell = tableView.cellForRow(at: indexPath) as? InstalledContentsTableViewCell else { return }
        if action == #selector(InstalledContentsTableViewCell.copyPath(_:)) { cell.copyPath(nil) }
        if action == #selector(InstalledContentsTableViewCell.openInFileManager(_:)) { cell.openInFileManager(nil) }
    }
}
