import Foundation
import GoToFinderKit

/// 文件 / 文件夹区分：分类、图标、元信息格式化、排序、去重。
enum SearchResultKindTests {
    static let now = Date(timeIntervalSince1970: 1_700_000_000)

    static func register(_ suite: TestSuite) {
        suite.test("directories classify as folders and files by extension") {
            try expectEqual(SearchResultKind.classify(path: "/Users/dunhou/Desktop", isDirectory: true),
                            .folder)
            try expectEqual(SearchResultKind.classify(path: "/Users/dunhou/a.txt", isDirectory: false),
                            .file)
        }

        suite.test("file icons follow the extension groups") {
            try expectEqual(SearchResultKind.icon(forFile: "notes.txt"), "doc.text")
            try expectEqual(SearchResultKind.icon(forFile: "photo.PNG"), "photo")
            try expectEqual(SearchResultKind.icon(forFile: "bundle.zip"), "archivebox")
            try expectEqual(SearchResultKind.icon(forFile: "tool"), "gearshape.2")
            try expectEqual(SearchResultKind.icon(forFile: "weird.xyz"), "doc")
            try expectEqual(SearchResultKind.icon(for: .folder), "folder.fill")
        }

        suite.test("size text rounds to KB and MB") {
            try expectEqual(SearchResultKind.sizeText(bytes: nil), nil, "不可读就留空")
            try expectEqual(SearchResultKind.sizeText(bytes: 512), "512 B")
            try expectEqual(SearchResultKind.sizeText(bytes: 1536), "2 KB", "1.5 KB 四舍五入")
            try expectEqual(SearchResultKind.sizeText(bytes: 15_728_640), "15 MB")
            try expectEqual(SearchResultKind.sizeText(bytes: 2_147_483_648), "2 GB")
        }

        suite.test("relative time text") {
            try expectEqual(SearchResultKind.timeText(date: nil, now: now), nil)
            try expectEqual(SearchResultKind.timeText(date: now.addingTimeInterval(-30), now: now), "刚刚")
            try expectEqual(SearchResultKind.timeText(date: now.addingTimeInterval(-180), now: now), "3 分钟前")
            try expectEqual(SearchResultKind.timeText(date: now.addingTimeInterval(-7200), now: now), "2 小时前")
            try expectEqual(SearchResultKind.timeText(date: now.addingTimeInterval(-86_400 * 2), now: now), "2 天前")
        }

        suite.test("sort puts folders first, then frecency, then name") {
            let items = [
                make("b.txt", .file, frecency: 9),
                make("Zeta", .folder, frecency: 1),
                make("a.txt", .file, frecency: 9),
                make("Alpha", .folder, frecency: 5),
            ]
            let sorted = SearchResultKind.sorted(items)
            try expectEqual(sorted.map(\.name), ["Alpha", "Zeta", "a.txt", "b.txt"])
        }

        suite.test("file paths are deduped while folders can share names") {
            let items = [
                make("report.pdf", .file, frecency: 1, path: "/a/report.pdf"),
                make("report.pdf", .file, frecency: 2, path: "/b/report.pdf"),
                make("report.pdf", .file, frecency: 3, path: "/a/report.pdf"),
                make("Docs", .folder, frecency: 1, path: "/a/Docs"),
            ]
            let deduped = SearchResultKind.deduped(items)
            try expectEqual(deduped.count, 3, "同路径文件只保留一条")
        }
    }

    static func make(_ name: String, _ kind: SearchResultKind, frecency: Double,
                     path: String? = nil) -> SearchResultItem {
        SearchResultItem(name: name, path: path ?? "/tmp/\(name)", kind: kind, frecency: frecency)
    }
}
