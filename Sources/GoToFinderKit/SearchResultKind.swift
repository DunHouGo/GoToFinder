import Foundation

public enum SearchResultKind: String, Equatable, Sendable {
    case folder
    case file
}

public struct SearchResultItem: Equatable, Sendable {
    public let name: String
    public let path: String
    public let kind: SearchResultKind
    public let frecency: Double
    public let sizeBytes: Int64?
    public let modifiedAt: Date?

    public init(name: String, path: String, kind: SearchResultKind, frecency: Double,
                sizeBytes: Int64? = nil, modifiedAt: Date? = nil) {
        self.name = name
        self.path = path
        self.kind = kind
        self.frecency = frecency
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
    }

    /// 行图标：文件夹用实心文件夹，文件按扩展名分组。
    public var icon: String {
        kind == .folder ? SearchResultKind.icon(for: .folder) : SearchResultKind.icon(forFile: name)
    }

    public var sizeText: String? { SearchResultKind.sizeText(bytes: sizeBytes) }

    public func timeText(now: Date) -> String? {
        SearchResultKind.timeText(date: modifiedAt, now: now)
    }
}

/// 文件 / 文件夹的展示纯逻辑：分类、图标、元信息、排序、去重。
extension SearchResultKind {
    public static let textExtensions: Set<String> = [
        "txt", "md", "rtf", "doc", "docx", "pdf", "csv", "json", "xml", "yml", "yaml",
        "swift", "py", "js", "ts", "html", "css", "sh", "log",
    ]
    public static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "bmp", "svg", "icns",
    ]
    public static let archiveExtensions: Set<String> = [
        "zip", "rar", "7z", "tar", "gz", "bz2", "xz", "dmg", "pkg", "tgz",
    ]
    public static let executableExtensions: Set<String> = [
        "app", "command", "bin", "exe", "run", "tool", "sh",
    ]

    public static func classify(path: String, isDirectory: Bool) -> SearchResultKind {
        isDirectory ? .folder : .file
    }

    public static func icon(for kind: SearchResultKind) -> String {
        kind == .folder ? "folder.fill" : "doc"
    }

    public static func icon(forFile name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        if ext.isEmpty { return "gearshape.2" }
        if imageExtensions.contains(ext) { return "photo" }
        if archiveExtensions.contains(ext) { return "archivebox" }
        if executableExtensions.contains(ext) { return "gearshape.2" }
        if textExtensions.contains(ext) { return "doc.text" }
        return "doc"
    }

    /// 大小四舍五入到 KB/MB/GB；不可读（nil）时不显示占位符。
    public static func sizeText(bytes: Int64?) -> String? {
        guard let bytes, bytes >= 0 else { return nil }
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Int((Double(bytes) / 1024).rounded())
        if kb < 1024 { return "\(kb) KB" }
        let mb = Int((Double(bytes) / 1_048_576).rounded())
        if mb < 1024 { return "\(mb) MB" }
        let gb = Int((Double(bytes) / 1_073_741_824).rounded())
        return "\(gb) GB"
    }

    public static func timeText(date: Date?, now: Date) -> String? {
        guard let date else { return nil }
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) 小时前" }
        if seconds < 7 * 86_400 { return "\(Int(seconds / 86_400)) 天前" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// 文件夹优先 → frecency 高到低 → 名称（大小写不敏感），同名按路径稳定排序。
    public static func sorted(_ items: [SearchResultItem]) -> [SearchResultItem] {
        var order: [String: Int] = [:]
        for (index, item) in items.enumerated() { order[item.path] = index }
        return items.sorted { (a: SearchResultItem, b: SearchResultItem) -> Bool in
            if a.kind != b.kind { return a.kind == SearchResultKind.folder }
            if a.frecency != b.frecency { return a.frecency > b.frecency }
            let aName = a.name.lowercased(), bName = b.name.lowercased()
            if aName != bName { return aName < bName }
            if a.path != b.path { return a.path < b.path }
            return (order[a.path] ?? 0) < (order[b.path] ?? 0)
        }
    }

    /// 文件行按路径去重（保留 frecency 更高的），文件夹允许同名。
    public static func deduped(_ items: [SearchResultItem]) -> [SearchResultItem] {
        var fileIndex: [String: Int] = [:]
        var result: [SearchResultItem] = []
        for item in items {
            guard item.kind == SearchResultKind.file else {
                result.append(item)
                continue
            }
            if let index = fileIndex[item.path] {
                if item.frecency > result[index].frecency { result[index] = item }
            } else {
                fileIndex[item.path] = result.count
                result.append(item)
            }
        }
        return result
    }
}
