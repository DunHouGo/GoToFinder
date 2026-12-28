import Foundation

/// Open/Save 面板侧边栏里的一行。`path` 是已经解析出的行对应目录
/// （AXURL、试探选择后回读的 panelDir 等）；只有显示名时传 nil。
/// `selectable` 来自该行的 `AXSelected` 是否可写：不可写的行点了也不会跳转。
public struct PanelSidebarEntry: Equatable, Sendable {
    public let name: String
    public let path: String?
    public let selectable: Bool

    public init(name: String, path: String?, selectable: Bool = true) {
        self.name = name
        self.path = path
        self.selectable = selectable
    }
}

/// 零表单覆盖判定：面板侧边栏行能否被证明就是目标目录。
///
/// 判定原则：
/// - 路径已知且 canonical 相同（卷别名、大小写、符号链接）→ 可以选。
/// - 只有名称且唯一 → 可以先尝试，选完仍必须用 `panelDirAfter == target` 复核。
/// - 同名多行、名称路径不符、根目录、未列在侧边栏、行不可选 → 回退 ⌘⇧G 表单。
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
        case notSelectable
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
                case .notSelectable: return "formFallback/notSelectable"
                }
            }
        }
    }

    /// `candidateNames` 由调用方给出（通常含本地化别名）；缺省只用目标路径的最后一段。
    /// `caseSensitivity` 缺省按卷探测；测试可显式注入大小写敏感/不敏感语义。
    public static func decide(entries: [PanelSidebarEntry],
                              target: String,
                              candidateNames: [String]? = nil,
                              caseSensitivity: PathCaseSensitivity = .volume) -> Decision {
        // 裸卷名（如 `MacApps`）按 `/Volumes/MacApps` 理解；不要用 URL 相对路径补成当前目录。
        let targetKey = PathCanonical.canonical(target, caseSensitivity: caseSensitivity)
        // “/” 与 “/Volumes” 是容器根，不是可选择的侧边栏目录。
        // 大小写敏感卷上 canonical 会保留 "/Volumes" 原大小写，两种形式都要拦下。
        let foldedTargetKey = targetKey.lowercased()
        if foldedTargetKey.isEmpty || foldedTargetKey == "/" || foldedTargetKey == "/volumes" {
            return .formFallback(reason: .rootPath)
        }
        let selectable = entries.filter(\.selectable)
        let pathMatches = selectable.filter { entry in
            entry.path.map {
                PathCanonical.canonical($0, caseSensitivity: caseSensitivity) == targetKey
            } ?? false
        }
        if !pathMatches.isEmpty { return .zeroForm(reason: .pathMatch) }

        // 路径能对上但行不可选（AXSelected 不可写）：不能假装能跳。
        let unselectablePathMatch = entries.filter { entry in
            !entry.selectable && (entry.path.map {
                PathCanonical.canonical($0, caseSensitivity: caseSensitivity) == targetKey
            } ?? false)
        }
        if !unselectablePathMatch.isEmpty { return .formFallback(reason: .notSelectable) }

        let candidates = Set((candidateNames ?? [(target as NSString).lastPathComponent])
            .map { $0.lowercased() })
        let nameMatches = selectable.filter { candidates.contains($0.name.lowercased()) }
        guard !nameMatches.isEmpty else {
            let unselectableNameMatch = entries.contains {
                !$0.selectable && candidates.contains($0.name.lowercased())
            }
            return .formFallback(reason: unselectableNameMatch ? .notSelectable : .notListed)
        }

        if nameMatches.count == 1 {
            let entry = nameMatches[0]
            if let entryPath = entry.path,
               PathCanonical.canonical(entryPath, caseSensitivity: caseSensitivity) != targetKey {
                // 唯一的同名行指向别的父目录：这是典型的 false positive。
                return .formFallback(reason: .nameMismatch)
            }
            return .zeroForm(reason: .uniqueNameUnverified)
        }

        // 多行同名：只有全部能证明是同一个目标目录时才允许选，否则无法区分父目录。
        let allKnownAndMatching = nameMatches.allSatisfy { entry in
            entry.path.map {
                PathCanonical.canonical($0, caseSensitivity: caseSensitivity) == targetKey
            } ?? false
        }
        return allKnownAndMatching
            ? .zeroForm(reason: .pathMatch)
            : .formFallback(reason: .ambiguousName)
    }
}
