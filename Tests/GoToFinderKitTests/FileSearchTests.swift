import Foundation
import GoToFinderKit

/// 二次弹出的分组：文件夹优先、文件来自当前目录一层、空组不占位。
enum FileSearchTests {
    static func register(_ suite: TestSuite) {
        suite.test("empty groups are dropped and folders come first") {
            let folder = FolderSuggestion(id: 1, path: "/tmp/Docs", displayName: "Docs",
                                          score: 1, visitCount: 1, lastVisited: nil,
                                          isFavorite: true, isAppMemory: false, isMissing: false)
            let file = SearchResultItem(name: "a.txt", path: "/tmp/a.txt", kind: .file, frecency: 0)
            let groups = BarResultGrouping.groups(folders: [folder], files: [file])
            try expectEqual(groups.count, 2)
            try expectEqual(groups[0].kind, .folder)
            try expectEqual(groups[1].kind, .file)
            let onlyFiles = BarResultGrouping.groups(folders: [], files: [file])
            try expectEqual(onlyFiles.count, 1, "数量为 0 的组不占位")
        }

        suite.test("one-level scan respects query and exclusions") {
            let root = NSTemporaryDirectory() + "gotofinder-filesearch-\(UUID().uuidString)"
            let fm = FileManager.default
            try fm.createDirectory(atPath: root + "/sub", withIntermediateDirectories: true)
            try "hello".write(toFile: root + "/note.txt", atomically: true, encoding: .utf8)
            try "x".write(toFile: root + "/note.tmp", atomically: true, encoding: .utf8)
            try "x".write(toFile: root + "/deep.txt", atomically: true, encoding: .utf8)
            defer { try? fm.removeItem(atPath: root) }

            let rules = ExclusionRules(extensionEntries: [".tmp"])
            let items = FileSearch.list(directory: root, query: "note", exclusions: rules)
            try expectEqual(items.map(\.name), ["note.txt"], "子目录不递归，排除规则生效")
        }

        suite.test("file row metadata omits unreadable fields") {
            let item = SearchResultItem(name: "a.txt", path: "/tmp/a.txt", kind: .file, frecency: 0)
            try expectNil(item.sizeText, "不可读大小留空")
            try expectNil(item.timeText(now: Date()), "不可读时间留空")
        }
    }
}
