import UIKit

struct PackageVersionList {
    struct Section {
        let repo: Repo?
        let packages: [Package]
    }

    let sections: [Section]

    init(displayed: Package, candidates: [Package]) {
        let currentRepo = displayed.fromStatusFile ? nil : displayed.sourceRepo
        let grouped = Dictionary(grouping: candidates.filter { $0.package == displayed.package }) { $0.sourceRepo.map(ObjectIdentifier.init) }
        sections = grouped.values.compactMap { packages in
            guard let first = packages.first else { return nil }
            var versions: [String: Package] = [:]
            for package in packages {
                if let old = versions[package.version], old === displayed ||
                    (package !== displayed && !preferredPackage(old: old, new: package)) { continue }
                versions[package.version] = package
            }
            let sorted = versions.values.sorted { DpkgWrapper.isVersion($0.version, greaterThan: $1.version) }
            return Section(repo: first.sourceRepo, packages: sorted)
        }.sorted { (lhs: Section, rhs: Section) in
            let leftCurrent = lhs.repo === currentRepo
            let rightCurrent = rhs.repo === currentRepo
            if leftCurrent != rightCurrent { return leftCurrent }
            let order = (lhs.repo?.displayName ?? "").localizedStandardCompare(rhs.repo?.displayName ?? "")
            if order != .orderedSame { return order == .orderedAscending }
            return (lhs.repo?.refreshStateKey ?? "") < (rhs.repo?.refreshStateKey ?? "")
        }
    }

    var singleVersion: Package? {
        guard let first = sections.first?.packages.first,
              sections.allSatisfy({ $0.packages.count == 1 && $0.packages[0].version == first.version }) else { return nil }
        return first
    }
}

final class PackageVersionPicker: UITableViewController {
    private let displayed: Package
    private let choices: PackageVersionList
    private let installedVersion: String?
    private let onPick: (Package) -> Void

    init(title: String, displayed: Package, choices: PackageVersionList, onPick: @escaping (Package) -> Void) {
        self.displayed = displayed
        self.choices = choices
        self.onPick = onPick
        installedVersion = PackageListManager.shared.installedPackage(identifier: displayed.package)?.version
        if #available(iOS 13, *) { super.init(style: .insetGrouped) } else { super.init(style: .grouped) }
        self.title = title
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func sheet() -> UINavigationController {
        let navigation = UINavigationController(rootViewController: self)
        navigation.modalPresentationStyle = .pageSheet
        if #available(iOS 15, *) {
            navigation.sheetPresentationController?.detents = [.medium(), .large()]
            navigation.sheetPresentationController?.prefersGrabberVisible = true
        }
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        if displayed.fromStatusFile || displayed.local_deb != nil {
            navigationItem.prompt = String(localizationKey: "Current Local Version") + " · " + displayed.version
        }
    }

    @objc private func cancel() { dismiss(animated: true) }
    override func numberOfSections(in tableView: UITableView) -> Int { choices.sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        choices.sections[section].packages.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard let repo = choices.sections[section].repo else { return String(localizationKey: "Current Local Version") }
        if choices.sections.contains(where: { $0.repo !== repo && $0.repo?.displayName == repo.displayName }) {
            return repo.displayName + " · " + repo.repoURL
        }
        return repo.displayName
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let section = choices.sections[indexPath.section]
        let package = section.packages[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "version") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "version")
        cell.textLabel?.text = package.version
        cell.detailTextLabel?.text = installedVersion == package.version ? String(localizationKey: "Installed_Heading") : nil
        let sameSource = !displayed.fromStatusFile && displayed.sourceRepo === section.repo
        cell.accessoryType = sameSource && package.version == displayed.version ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let package = choices.sections[indexPath.section].packages[indexPath.row]
        tableView.isUserInteractionEnabled = false
        dismiss(animated: true) { [onPick] in onPick(package) }
    }
}
