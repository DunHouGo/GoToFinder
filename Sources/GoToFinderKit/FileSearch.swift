import Foundation

/// 横栏二次弹出一行：文件夹是既有候选，文件来自当前目录一层扫描。
public enum BarResultRow: Equatable, Sendable {
    case folder(FolderSuggestion)
    case file(SearchResultItem)

    public var name: String {
        switch self {
        case .folder(let item): return item.displayName
        case .file(let item): return item.name
        }
    }

    public var path: String {
        switch self {
        case .folder(let item): return item.path
        case .file(let item): return item.path
        }
    }

    public var isMissing: Bool {
        if case .folder(let item) = self { return item.isMissing }
        return false
    }

    public var icon: String {
        switch self {
        case .folder(let item): return item.isMissing ? "folder.badge.questionmark" : "folder.fill"
        case .file(let item): return item.icon
        }
    }

    public var kind: SearchResultKind {
        switch self {
        case .folder: return .folder
        case .file: return .file
        }
    }
}

public struct BarResultGroup: Equatable, Sendable {
    public let kind: SearchResultKind
    public let rows: [BarResultRow]

    public init(kind: SearchResultKind, rows: [BarResultRow]) {
        self.kind = kind
        self.rows = rows
    }
}

public enum BarResultGrouping {
    /// 文件夹在前、文件在后；数量为 0 的组直接省略（不占位）。
    public static func groups(folders: [FolderSuggestion], files: [SearchResultItem]) -> [BarResultGroup] {
        var groups: [BarResultGroup] = []
        if !folders.isEmpty {
            groups.append(BarResultGroup(kind: .folder, rows: folders.map(BarResultRow.folder)))
        }
        if !files.isEmpty {
            groups.append(BarResultGroup(kind: .file, rows: files.map(BarResultRow.file)))
        }
        return groups
    }
}

/// 文件搜索范围只有“当前目录一层”，沿用同一套后缀排除规则；不做全盘索引。
public enum FileSearch {
    public static func list(directory: String, query: String,
                            exclusions: ExclusionRules, limit: Int = 80,
                            fileManager: FileManager = .default) -> [SearchResultItem] {
        let root = (directory as NSString).expandingTildeInPath
        guard !root.isEmpty, limit > 0 else { return [] }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey,
                                      .fileSizeKey, .contentModificationDateKey,
                                      .isSymbolicLinkKey]
        guard let entries = try? fileManager.contentsOfDirectory(
            at: URL(fileURLWithPath: root, isDirectory: true),
            includingPropertiesForKeys: keys, options: []) else { return [] }

        var items: [SearchResultItem] = []
        for entry in entries {
            guard items.count < limit else { break }
            let values = try? entry.resourceValues(forKeys: Set(keys))
            guard values?.isDirectory != true, values?.isSymbolicLink != true else { continue }
            guard !exclusions.isExcluded(path: entry.path, isDirectory: false) else { continue }
            let name = entry.lastPathComponent
            guard QuickSearch.rank(name: name, path: entry.path, query: query) != nil else { continue }
            items.append(SearchResultItem(name: name, path: entry.path, kind: .file,
                                          frecency: 0,
                                          sizeBytes: values?.fileSize.map(Int64.init),
                                          modifiedAt: values?.contentModificationDate))
        }
        return SearchResultKind.sorted(SearchResultKind.deduped(items))
    }
}
