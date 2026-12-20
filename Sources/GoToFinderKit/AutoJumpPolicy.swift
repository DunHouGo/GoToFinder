import Foundation

public enum AutoJumpPriority: String, CaseIterable, Sendable, Identifiable {
    /// P0：最近一次在 Finder 里激活的目录；P1：该 App 的历史记忆目录。
    case finderFirst
    /// P1：该 App 的历史记忆目录；P0：最近一次 Finder 目录。
    case appMemoryFirst
    case finderOnly
    case appMemoryOnly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .finderFirst: return "Finder folder first"
        case .appMemoryFirst: return "App memory first"
        case .finderOnly: return "Finder folder only"
        case .appMemoryOnly: return "App memory only"
        }
    }

    public var detail: String {
        switch self {
        case .finderFirst:
            return "P0 最近激活的 Finder 目录 → P1 该 App 上次跳转的目录"
        case .appMemoryFirst:
            return "P1 该 App 上次跳转的目录 → P0 最近激活的 Finder 目录"
        case .finderOnly:
            return "只使用最近激活的 Finder 目录"
        case .appMemoryOnly:
            return "只使用该 App 上次跳转的目录"
        }
    }
}

public struct AutoJumpInput: Sendable {
    public let finderPath: String?
    public let finderCapturedAt: Date?
    public let appMemoryPath: String?
    /// 面板打开时自己所在的目录，用来避免“跳到自己已经在的地方”。
    public let panelCurrentPath: String?
    public let now: Date
    public let freshness: TimeInterval
    public let priority: AutoJumpPriority
    /// 安全输入开启时不能合成按键，自动跳转必须整体跳过。
    public let secureInputActive: Bool

    public init(finderPath: String?, finderCapturedAt: Date?, appMemoryPath: String?,
                panelCurrentPath: String?, now: Date, freshness: TimeInterval,
                priority: AutoJumpPriority, secureInputActive: Bool = false) {
        self.finderPath = finderPath
        self.finderCapturedAt = finderCapturedAt
        self.appMemoryPath = appMemoryPath
        self.panelCurrentPath = panelCurrentPath
        self.now = now
        self.freshness = freshness
        self.priority = priority
        self.secureInputActive = secureInputActive
    }
}

public enum AutoJumpDecision: Equatable, Sendable {
    public enum Source: String, Sendable {
        case finder
        case appMemory
    }

    case jump(path: String, source: Source, reason: String)
    case none(reason: String)

    public var path: String? {
        if case .jump(let path, _, _) = self { return path }
        return nil
    }

    public var summary: String {
        switch self {
        case .jump(let path, let source, let reason):
            return "jump path=\(path) source=\(source.rawValue) reason=\(reason)"
        case .none(let reason):
            return "none reason=\(reason)"
        }
    }
}

/// 自动跳转目标选择：纯函数，便于覆盖优先级、新鲜度与“同目录不跳”。
public enum AutoJumpPolicy {
    /// 与红线 `panelDirAfter == target` 口径一致：读不到面板自身目录（含折叠态 Save 面板）
    /// 时不触发自动跳转，避免跳完必判 `.unverified` 并弹红色失败横幅。
    public static func canAutoJump(panelDirectoryPath: String?) -> Bool {
        guard let panelDirectoryPath else { return false }
        return !panelDirectoryPath.isEmpty
    }

    public static func decide(_ input: AutoJumpInput,
                              isDirectory: (String) -> Bool = PathKey.isExistingDirectory)
        -> AutoJumpDecision {
        if input.secureInputActive {
            return .none(reason: "secure input is enabled")
        }

        let finder = finderCandidate(input, isDirectory: isDirectory)
        let app = appMemoryCandidate(input, isDirectory: isDirectory)

        var ordered: [(AutoJumpDecision.Source, String, String)] = []
        switch input.priority {
        case .finderFirst:
            ordered = [finder, app].compactMap { $0 }
        case .appMemoryFirst:
            ordered = [app, finder].compactMap { $0 }
        case .finderOnly:
            ordered = [finder].compactMap { $0 }
        case .appMemoryOnly:
            ordered = [app].compactMap { $0 }
        }

        var skippedAsCurrent: [AutoJumpDecision.Source] = []
        for (source, path, reason) in ordered {
            // 当前候选已经在面板目录里：只跳过这一条，继续试下一个候选。
            // 以前这里直接返回 .none，会连带放弃后面仍有效的候选（例如 Finder 目录恰好就是
            // 面板目录时，App 记忆目录本来还能用）。
            if let panel = input.panelCurrentPath,
               PathKey.normalize(panel) == PathKey.normalize(path) {
                skippedAsCurrent.append(source)
                continue
            }
            return .jump(path: path, source: source, reason: reason)
        }

        var missing: [String] = []
        if input.finderPath == nil {
            missing.append("no Finder directory captured")
        } else if finder == nil {
            let age = input.finderCapturedAt.map { input.now.timeIntervalSince($0) } ?? .infinity
            if age > input.freshness {
                let minutes = max(0, input.freshness / 60)
                missing.append(String(format: "Finder directory stale (%.0f min > %.0f min)",
                                      age / 60, minutes))
            } else {
                missing.append("Finder directory does not exist")
            }
        }
        if app == nil { missing.append("no app memory") }
        if missing.isEmpty, !skippedAsCurrent.isEmpty {
            return .none(reason: "no auto-jump target (every candidate is already the panel directory)")
        }
        return .none(reason: missing.isEmpty ? "no auto-jump target" : missing.joined(separator: "; "))
    }

    private static func finderCandidate(_ input: AutoJumpInput,
                                        isDirectory: (String) -> Bool)
        -> (AutoJumpDecision.Source, String, String)? {
        guard let path = input.finderPath, let captured = input.finderCapturedAt else { return nil }
        let age = input.now.timeIntervalSince(captured)
        guard age <= input.freshness, isDirectory(path) else { return nil }
        return (.finder, path, String(format: "finder folder captured %.0f min ago", max(0, age / 60)))
    }

    private static func appMemoryCandidate(_ input: AutoJumpInput,
                                           isDirectory: (String) -> Bool)
        -> (AutoJumpDecision.Source, String, String)? {
        guard let path = input.appMemoryPath, isDirectory(path) else { return nil }
        return (.appMemory, path, "app memory")
    }
}
