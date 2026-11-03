import Foundation
import GoToFinderKit

enum FinderSidebarImportTests {
    static func register(_ suite: TestSuite) {
        suite.test("sfl4 items resolve bookmark data to paths") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-sfl4-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appendingPathComponent("Favorite")
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let bookmark = try url.bookmarkData(options: [], relativeTo: nil)
            let plist: [String: Any] = ["items": [["Bookmark": bookmark, "Name": "Favorite"],
                                                  ["Name": "no bookmark here"]]]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)

            let paths = try FinderSidebarImport.paths(from: data)
            try expectEqual(paths.count, 1, "only entries with bookmark data count")
            try expectEqual(paths.first, url.resolvingSymlinksInPath().path,
                            "bookmark resolves to the canonical folder path (/var → /private/var)")
        }

        suite.test("garbage input reports a readable error") {
            let data = Data("not a shared file list".utf8)
            var thrown: Error?
            do {
                _ = try FinderSidebarImport.paths(from: data)
            } catch {
                thrown = error
            }
            guard let error = thrown as? FinderSidebarImport.ImportError else {
                throw failure("unreadable data must throw ImportError, got \(String(describing: thrown))")
            }
            try expectEqual(error.errorDescription, "无法解析 Finder 收藏文件")
        }

        suite.test("plist without items reports empty instead of crashing") {
            let plist: [String: Any] = ["something": 1]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
            try expectEqual(try FinderSidebarImport.paths(from: data), [])
        }
    }
}
