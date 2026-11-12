import Foundation
import GoToFinderKit

enum FinderPathTests {
    private static let home = "/Users/tester"
    private static let existing: Set<String> = [
        "/Users/tester/Documents",
        "/Users/tester/Projects",
        "/Users/tester/Projects/App",
        "/Volumes/Data/Work",
    ]

    private static func isDirectory(_ path: String) -> Bool {
        existing.contains(path)
    }

    private static func resolve(_ candidates: [AXPathCandidate]) -> (path: String, source: String)? {
        AXPathResolver.resolve(candidates, homeDirectory: home, isDirectory: isDirectory)
    }

    static func register(_ suite: TestSuite) {
        suite.test("unreadable panel falls back to the finder directory") {
            // Save 面板读不到完整目录（只有位置显示名），此时才轮到 Finder 目录兜底；
            // 读得到时必须以面板真实目录为准，不能再拿 Finder 目录冒充“当前目录”。
            let panel = PanelInfo(pid: 999_999, bundleID: "com.example.missing", appName: "Missing",
                                  kind: .open, frame: .zero, identifier: "missing", title: "Missing")
            let resolved = PanelPathReader.currentDirectory(for: panel,
                                                            fallback: "/Users/tester/Documents")
            try expectEqual(resolved, "/Users/tester/Documents", "fallback")
        }
        suite.test("AXDocument absolute path resolves") {
            let result = try expectNotNil(resolve([
                AXPathCandidate(kind: .document, source: "AXDocument", raw: "/Users/tester/Documents"),
            ]))
            try expectEqual(result.path, "/Users/tester/Documents", "path")
            try expectEqual(result.source, "AXDocument", "source")
        }

        suite.test("file URL resolves to POSIX path") {
            let result = try expectNotNil(resolve([
                AXPathCandidate(kind: .url, source: "AXURL", raw: "file:///Users/tester/Documents/"),
            ]))
            try expectEqual(result.path, "/Users/tester/Documents", "path")
        }

        suite.test("tilde title expands against home") {
            let result = try expectNotNil(resolve([
                AXPathCandidate(kind: .title, source: "AXTitle", raw: "~/Documents"),
            ]))
            try expectEqual(result.path, "/Users/tester/Documents", "path")
        }

        suite.test("plain title expands to home child") {
            let result = try expectNotNil(resolve([
                AXPathCandidate(kind: .title, source: "AXTitle", raw: "Documents"),
            ]))
            try expectEqual(result.path, "/Users/tester/Documents", "path")
        }

        suite.test("title with slash expands under home") {
            let result = try expectNotNil(resolve([
                AXPathCandidate(kind: .title, source: "AXTitle", raw: "Projects/App"),
            ]))
            try expectEqual(result.path, "/Users/tester/Projects/App", "path")
        }

        suite.test("path bar without volume name resolves") {
            let result = try expectNotNil(resolve([
                AXPathCandidate(kind: .pathBar, source: "pathBar.dropVolume",
                                raw: "Users/tester/Projects"),
            ]))
            try expectEqual(result.path, "/Users/tester/Projects", "path")
        }

        suite.test("path field relative fragments resolve") {
            let result = try expectNotNil(resolve([
                AXPathCandidate(kind: .pathField, source: "AXPathField.value",
                                raw: "Users/tester/Projects/App"),
            ]))
            try expectEqual(result.path, "/Users/tester/Projects/App", "path")
        }

        suite.test("bare path field value is not treated as a directory") {
            try expectNil(resolve([
                AXPathCandidate(kind: .pathField, source: "AXPathField.value", raw: "Documents"),
            ]))
        }

        suite.test("skips non-existing candidate and uses later source") {
            let result = try expectNotNil(resolve([
                AXPathCandidate(kind: .document, source: "AXDocument", raw: "/missing/folder"),
                AXPathCandidate(kind: .title, source: "AXTitle", raw: "Documents"),
            ]))
            try expectEqual(result.path, "/Users/tester/Documents", "path")
            try expectEqual(result.source, "AXTitle", "source")
        }

        suite.test("AXDocument wins over title") {
            let result = try expectNotNil(resolve([
                AXPathCandidate(kind: .document, source: "AXDocument", raw: "/Users/tester/Projects"),
                AXPathCandidate(kind: .title, source: "AXTitle", raw: "Documents"),
            ]))
            try expectEqual(result.path, "/Users/tester/Projects", "path")
            try expectEqual(result.source, "AXDocument", "source")
        }

        suite.test("volume path bar falls back to /Volumes") {
            let result = try expectNotNil(resolve([
                AXPathCandidate(kind: .pathBar, source: "pathBar.full", raw: "Data/Work"),
            ]))
            try expectEqual(result.path, "/Volumes/Data/Work", "path")
        }
    }
}
