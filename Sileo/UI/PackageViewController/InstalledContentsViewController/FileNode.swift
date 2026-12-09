// Models the listed paths, including parents omitted from dpkg's .list file.
import Foundation
import Darwin

final class FileNode {
    struct Row {
        let node: FileNode
        // One flag per branch level: draw a continuation if a sibling follows.
        let hasFollowingSibling: [Bool]
    }

    let path: String
    let name: String
    private var children: [FileNode] = []
    var canCollapse: Bool { !children.isEmpty }
    private(set) var isDirectory = false
    private(set) var sizeText: String?

    private init(path: String, name: String) {
        self.path = path
        self.name = name
    }

    static func tree(paths: [String], diskPath: (String) -> String) -> FileNode {
        let root = FileNode(path: "/", name: "/")
        root.isDirectory = true
        var nodes = ["/": root]
        for path in paths where path.hasPrefix("/") {
            let parts = path.split(separator: "/")
            guard !parts.contains("..") else { continue }
            var parent = root
            for part in parts where part != "." {
                let key = (parent === root ? "/" : parent.path + "/") + part
                if let child = nodes[key] {
                    parent = child
                } else {
                    let child = FileNode(path: key, name: String(part))
                    nodes[key] = child
                    parent.isDirectory = true
                    parent.children.append(child)
                    parent = child
                }
            }
            if path.hasSuffix("/") { parent.isDirectory = true }
        }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        for node in nodes.values {
            if node.isDirectory {
                node.children.sort { $0.name < $1.name }
                continue
            }
            var info = stat()
            guard lstat(diskPath(node.path), &info) == 0 else {
                node.sizeText = "—"
                continue
            }
            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                node.isDirectory = true
            case S_IFREG:
                node.sizeText = info.st_size < 1000 ? "\(info.st_size) B" : formatter.string(fromByteCount: info.st_size)
            default:
                break
            }
        }
        return root
    }

    func rows(collapsed: Set<String>) -> [Row] {
        var result = [Row]()
        func append(_ node: FileNode, levels: [Bool]) {
            result.append(Row(node: node, hasFollowingSibling: levels))
            guard !collapsed.contains(node.path) else { return }
            for (index, child) in node.children.enumerated() {
                append(child, levels: levels + [index + 1 < node.children.count])
            }
        }
        append(self, levels: [])
        return result
    }
}
