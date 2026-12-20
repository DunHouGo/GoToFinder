import Foundation
import CoreGraphics

public enum PanelKind: String, Sendable {
    case open
    case save
    case folderPicker

    public var displayName: String {
        switch self {
        case .open: return "Open"
        case .save: return "Save"
        case .folderPicker: return "Folder"
        }
    }
}

/// 一次被识别到的文件对话框。
public struct PanelInfo: Sendable {
    public let pid: pid_t
    public let bundleID: String
    public let appName: String
    public let kind: PanelKind
    public let frame: CGRect
    public let identifier: String?
    public let title: String
    /// 用于确认面板仍存活的轻量标识（窗口序号 + identifier）。
    public let fingerprint: String
    /// 面板事件到达时刻（AX 通知 / 轮询触发）；耗时的起点。
    public let appearedAt: CFAbsoluteTime
    /// AX 面板信息读取完成时刻。
    public let infoReadyAt: CFAbsoluteTime

    /// 面板身份：不含 frame。窗口移动/缩放不应被视为“换了面板”。
    public var identity: String { "\(pid)-\(identifier ?? "")-\(title)" }

    public init(pid: pid_t, bundleID: String, appName: String, kind: PanelKind,
                frame: CGRect, identifier: String?, title: String,
                appearedAt: CFAbsoluteTime = CFAbsoluteTimeGetCurrent(),
                infoReadyAt: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) {
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.kind = kind
        self.frame = frame
        self.identifier = identifier
        self.title = title
        self.fingerprint = "\(pid)-\(identifier ?? title)-\(Int(frame.origin.x))-\(Int(frame.origin.y))"
        self.appearedAt = appearedAt
        self.infoReadyAt = infoReadyAt
    }

    /// 只替换 frame，其余身份信息保持不变。
    public func withFrame(_ frame: CGRect) -> PanelInfo {
        PanelInfo(pid: pid, bundleID: bundleID, appName: appName, kind: kind,
                  frame: frame, identifier: identifier, title: title,
                  appearedAt: appearedAt, infoReadyAt: infoReadyAt)
    }
}

/// 浮层里的一行建议。
public struct FolderSuggestion: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let path: String
    public let displayName: String
    public let score: Double
    public let visitCount: Int
    public let lastVisited: Date?
    public let isFavorite: Bool
    public let isAppMemory: Bool
    /// 是否是当前 App 通过 `app_memory` 显式设定的默认目录（区别于普通历史访问）。
    public let isAppDefault: Bool
    public let isMissing: Bool
    /// 该 App 自己的访问次数：frecency 同分时用它做第二排序键。
    public let appVisitCount: Int
    /// 来自 Finder 侧边栏收藏（不是 GoToFinder 自己的收藏）。
    public let isFinderSidebar: Bool

    public init(id: Int64, path: String, displayName: String, score: Double,
                visitCount: Int, lastVisited: Date?, isFavorite: Bool,
                isAppMemory: Bool, isMissing: Bool, appVisitCount: Int = 0,
                isFinderSidebar: Bool = false, isAppDefault: Bool = false) {
        self.id = id
        self.path = path
        self.displayName = displayName
        self.score = score
        self.visitCount = visitCount
        self.lastVisited = lastVisited
        self.isFavorite = isFavorite
        self.isAppMemory = isAppMemory
        self.isAppDefault = isAppDefault
        self.isMissing = isMissing
        self.appVisitCount = appVisitCount
        self.isFinderSidebar = isFinderSidebar
    }

    /// 目录存在性检查发生在排序截断之后，这里用于把结果写回展示项。
    public func withMissing(_ missing: Bool) -> FolderSuggestion {
        FolderSuggestion(id: id, path: path, displayName: displayName, score: score,
                         visitCount: visitCount, lastVisited: lastVisited,
                         isFavorite: isFavorite, isAppMemory: isAppMemory, isMissing: missing,
                         appVisitCount: appVisitCount, isFinderSidebar: isFinderSidebar,
                         isAppDefault: isAppDefault)
    }
}

public struct JumpRecord: Sendable {
    public enum Source: String, Sendable {
        case dialogJump = "dialog_jump"
        case dialogOpen = "dialog_open"
        case favorite = "favorite"
        case overlay = "overlay"
        case manual = "manual"
        case finderBrowse = "finder_browse"
    }

    public let path: String
    public let bundleID: String?
    public let appName: String?
    public let source: Source

    public init(path: String, bundleID: String?, appName: String?, source: Source) {
        self.path = path
        self.bundleID = bundleID
        self.appName = appName
        self.source = source
    }
}

public enum JumpFailure: Error, LocalizedError, Sendable {
    case accessibilityNotTrusted
    case postEventNotTrusted
    case panelGone
    case secureInput
    /// 新请求已作废本次请求：不显示失败横幅，也不得再发 Return。
    case cancelled
    case shortcutPostFailed
    case goToFolderFormNotFound(field: String)
    case returnKeyFailed
    case fallbackTypingFailed(detail: String)
    /// Return 发出后，面板实际目录没变（或表单仍在）——以面板真实状态为准的失败。
    case jumpNotConfirmed(detail: String)

    /// 给浮层显示的短句，避免把整段 AX 细节塞进 UI。
    public var errorDescription: String? {
        switch self {
        case .accessibilityNotTrusted:
            return L10n.t(.errorAccessibility)
        case .postEventNotTrusted:
            return L10n.t(.errorPostEvent)
        case .panelGone:
            return L10n.t(.errorPanelGone)
        case .secureInput:
            return L10n.t(.errorSecureInput)
        case .cancelled:
            return L10n.t(.errorSuperseded)
        case .shortcutPostFailed:
            return L10n.t(.errorShortcut)
        case .goToFolderFormNotFound:
            return L10n.t(.errorForm)
        case .returnKeyFailed:
            return L10n.t(.errorReturn)
        case .fallbackTypingFailed:
            return L10n.t(.errorTyping)
        case .jumpNotConfirmed(let detail):
            return L10n.format(.errorNotConfirmedFormat, detail)
        }
    }

    /// 完整诊断信息（含 AXError 码与元素属性），写日志用。
    public var diagnostics: String {
        switch self {
        case .goToFolderFormNotFound(let field):
            return "goToFolderFormNotFound; lastFocused=[\(field)]"
        case .fallbackTypingFailed(let detail):
            return "fallbackTypingFailed; \(detail)"
        case .jumpNotConfirmed(let detail):
            return "jumpNotConfirmed; \(detail)"
        case .cancelled:
            return "cancelled; superseded by a newer jump request"
        default:
            return errorDescription ?? "unknown"
        }
    }
}
