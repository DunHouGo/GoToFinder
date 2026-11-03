import Foundation
import GoToFinderKit

enum QuickSearchTests {
    static func register(_ suite: TestSuite) {
        suite.test("ranking goes prefix, word prefix, substring, pinyin, initials, path") {
            try expectEqual(QuickSearch.rank(name: "Documents", path: "/x", query: "doc"), 0, "名称前缀")
            try expectEqual(QuickSearch.rank(name: "My Documents", path: "/x", query: "doc"), 1, "词前缀")
            try expectEqual(QuickSearch.rank(name: "xdocuments", path: "/x", query: "doc"), 2, "名称子串")
            try expectEqual(QuickSearch.rank(name: "文档", path: "/x", query: "wend"), 3, "全拼")
            try expectEqual(QuickSearch.rank(name: "文档", path: "/x", query: "wd"), 4, "拼音首字母")
            try expectEqual(QuickSearch.rank(name: "src", path: "/Users/x/docs", query: "docs"), 5, "路径")
            try expectNil(QuickSearch.rank(name: "src", path: "/Users/x/docs", query: "qqq"), "不匹配")
        }

        suite.test("merge labels sources and dedupes by path") {
            let groups: [(QuickSource, [String])] = [
                (.favorite, ["/Users/x/Downloads"]),
                (.app, ["/Users/x/Documents"]),
                (.recent, ["/Users/x/Downloads", "/Users/x/Desktop"]),
            ]
            let results = QuickSearch.merge(groups, query: "", exclusions: ExclusionRules(folderEntries: []))
            try expectEqual(results.map(\.path), ["/Users/x/Downloads", "/Users/x/Documents", "/Users/x/Desktop"],
                           "收藏优先且去重")
            try expectEqual(results.map(\.source), [.favorite, .app, .recent], "来源标注")
        }

        suite.test("merge applies excluded folders") {
            let groups: [(QuickSource, [String])] = [
                (.favorite, ["/Users/x/proj/node_modules"]),
                (.recent, ["/Users/x/proj/src"]),
            ]
            let rules = ExclusionRules(folderEntries: ["node_modules"], extensionEntries: [])
            let results = QuickSearch.merge(groups, query: "", exclusions: rules)
            try expectEqual(results.map(\.path), ["/Users/x/proj/src"], "排除目录不进全局搜索")
        }

        suite.test("indexing indicator can start before any query") {
            var session = QuickSearchSession()
            session.beginScan()
            try expect(session.isIndexing, "空查询也要能显示 indexing…")
        }

        suite.test("typing and navigation work while indexing") {
            let base = QuickSearch.merge([(.recent, ["/Users/x/Documents", "/Users/x/Desktop"])],
                                         query: "", exclusions: ExclusionRules(folderEntries: []))
            var session = QuickSearchSession(base: base)
            session.update(query: "d", exclusions: ExclusionRules(folderEntries: []))
            try expectEqual(session.results.count, 2, "d 同时匹配 Desktop/Documents")
            session.beginScan()
            try expect(session.isIndexing, "扫描中")
            try expectGreaterThan(session.selectedIndex ?? -1, -1, "扫描中仍能选中")
            try expectEqual(session.results.count, 2, "扫描中已有结果不消失")
            session.moveSelection(by: 1)
            try expectEqual(session.selected?.path, "/Users/x/Documents", "扫描中仍能上下移动")
            session.update(query: "doc", exclusions: ExclusionRules(folderEntries: []))
            try expectEqual(session.results.map(\.path), ["/Users/x/Documents"], "扫描中仍能继续输入")
            session.finishScan([QuickResult(path: "/Users/x/dev/doc", displayName: "doc", source: .finder)],
                               exclusions: ExclusionRules(folderEntries: []))
            try expect(!session.isIndexing, "扫描结束")
            try expect(session.results.contains { $0.path == "/Users/x/dev/doc" }, "扫描结果合入")
        }

        suite.test("query stays under 30ms for 3000 in-memory entries") {
            let many = (0..<3000).map {
                QuickResult(path: "/Users/x/folder\($0)", displayName: "folder\($0)", source: .recent)
            }
            var session = QuickSearchSession(base: many)
            let start = Date().timeIntervalSinceReferenceDate
            session.update(query: "folder1", exclusions: ExclusionRules(folderEntries: []))
            let elapsed = Date().timeIntervalSinceReferenceDate - start
            try expectLessThanOrEqual(elapsed * 1000, 30, "单次查询 ≤ 30ms")
            try expectGreaterThan(session.results.count, 0, "有结果")
        }

        suite.test("directory scan honors depth and exclusions") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("scan-\(UUID().uuidString)", isDirectory: true)
            let fm = FileManager.default
            try fm.createDirectory(at: root.appendingPathComponent("a/b"), withIntermediateDirectories: true)
            try fm.createDirectory(at: root.appendingPathComponent("node_modules/pkg"), withIntermediateDirectories: true)
            try fm.createDirectory(at: root.appendingPathComponent("foo.zip"), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: root.appendingPathComponent("file.zip"))
            let rules = ExclusionRules(folderEntries: ["node_modules"], extensionEntries: [".zip"])

            let depth1 = DirectoryScan.scan(root: root.path, depth: 1, exclusions: rules)
            try expect(depth1.contains { $0.displayName == "a" }, "一级目录")
            try expect(depth1.contains { $0.displayName == "foo.zip" }, "同名目录不能被后缀误伤")
            try expect(!depth1.contains { $0.displayName == "node_modules" }, "排除目录不进扫描")
            try expect(!depth1.contains { $0.displayName == "file.zip" }, "文件后缀排除")

            let depth2 = DirectoryScan.scan(root: root.path, depth: 2, exclusions: rules)
            try expect(depth2.contains { $0.displayName == "b" }, "二级目录")
        }
    }
}
