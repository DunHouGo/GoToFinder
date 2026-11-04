import Foundation

/// Open/Save 面板侧边栏里的一行。`path` 是已经知道的行对应目录
/// （标准位置、Finder 侧边栏收藏等）；只有显示名时传 nil。
public struct PanelSidebarEntry: Equatable, Sendable {
    public let name: String
    public let path: String?

    public init(name: String, path: String?) {
        self.name = name
        self.path = path
    }
}

/// 零表单覆盖判定：面板侧边栏行能否被证明就是目标目录。
///
/// 判定原则：
/// - 路径已知且相同 → 可以选（同名不同父目录因此不会误选）。
/// - 只有名称且唯一 → 可以先尝试，选完仍必须用 `panelDirAfter == target` 复核。
/// - 同名多行、名称路径不符、根目录、未列在侧边栏 → 直接回退 ⌘⇧G 表单。
public enum ZeroFormCoverage {
    public enum ZeroFormReason: Equatable, Sendable {
        case pathMatch
        case uniqueNameUnverified
    }

    public enum FallbackReason: Equatable, Sendable {
        case rootPath
        case notListed
        case nameMismatch
        case ambiguousName
    }

    public enum Decision: Equatable, Sendable {
        case zeroForm(reason: ZeroFormReason)
        case formFallback(reason: FallbackReason)

        public var usesZeroForm: Bool {
            if case .zeroForm = self { return true }
            return false
        }

        public var reasonText: String {
            switch self {
            case .zeroForm(let reason):
                switch reason {
                case .pathMatch: return "zeroForm/pathMatch"
                case .uniqueNameUnverified: return "zeroForm/uniqueNameUnverified"
                }
            case .formFallback(let reason):
                switch reason {
                case .rootPath: return "formFallback/rootPath"
                case .notListed: return "formFallback/notListed"
                case .nameMismatch: return "formFallback/nameMismatch"
                case .ambiguousName: return "formFallback/ambiguousName"
                }
            }
        }
    }

    /// `candidateNames` 由调用方给出（通常含本地化别名）；缺省只用目标路径的最后一段。
    public static func decide(entries: [PanelSidebarEntry],
                              target: String,
                              candidateNames: [String]? = nil) -> Decision {
        let path = PathKey.standardized(target)
        // “/” 与 “/Volumes” 是容器根，不是可选择的侧边栏目录。
        if path == "/" || path == "/Volumes" { return .formFallback(reason: .rootPath) }

        let targetKey = PathKey.normalize(path)
        let pathMatches = entries.filter { entry in
            entry.path.map { PathKey.normalize($0) == targetKey } ?? false
        }
        if !pathMatches.isEmpty { return .zeroForm(reason: .pathMatch) }

        let candidates = Set((candidateNames ?? [PathKey.displayName(for: path)])
            .map { $0.lowercased() })
        let nameMatches = entries.filter { candidates.contains($0.name.lowercased()) }
        guard !nameMatches.isEmpty else { return .formFallback(reason: .notListed) }

        if nameMatches.count == 1 {
            let entry = nameMatches[0]
            if let entryPath = entry.path, PathKey.normalize(entryPath) != targetKey {
                // 唯一的同名行指向别的父目录：这是典型的 false positive。
                return .formFallback(reason: .nameMismatch)
            }
            return .zeroForm(reason: .uniqueNameUnverified)
        }

        // 多行同名：只有全部能证明是同一个目标目录时才允许选，否则无法区分父目录。
        let allKnownAndMatching = nameMatches.allSatisfy { entry in
            entry.path.map { PathKey.normalize($0) == targetKey } ?? false
        }
        return allKnownAndMatching
            ? .zeroForm(reason: .pathMatch)
            : .formFallback(reason: .ambiguousName)
    }
}
