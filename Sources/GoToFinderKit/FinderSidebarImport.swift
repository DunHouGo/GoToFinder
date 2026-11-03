import Foundation

/// 从 Finder 侧边栏收藏文件（`*.sfl4` / sharedfilelist）里恢复目录路径。
/// 文件是 binary plist，`items[*].Bookmark` 是书签数据；解析失败要给可读错误，不能静默。
public enum FinderSidebarImport {
    public enum ImportError: Error, LocalizedError, Equatable {
        case unreadable

        public var errorDescription: String? {
            "无法解析 Finder 收藏文件"
        }
    }

    public static func paths(from data: Data) throws -> [String] {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let root = plist as? [String: Any] else {
            throw ImportError.unreadable
        }
        guard let items = root["items"] as? [[String: Any]] else { return [] }

        var result: [String] = []
        var seen = Set<String>()
        for item in items {
            guard let bookmark = item["Bookmark"] as? Data else { continue }
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI],
                                     relativeTo: nil, bookmarkDataIsStale: &stale) else { continue }
            let resolved = PathKey.standardized(url.resolvingSymlinksInPath().path)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: resolved, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            if seen.insert(PathKey.normalize(resolved)).inserted {
                result.append(resolved)
            }
        }
        return result
    }
}
