import Foundation

/// 仓库卫生：不带个人信息，README 简短且图片都在。
enum RepoHygieneTests {
    private static let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    /// 示例路径只用这些占位用户名。
    private static let placeholders: Set<String> = ["demo", "me", "x", "t", "a", "b", "alice", "tester", "shared", "Shared"]

    private static func textFiles() -> [URL] {
        let extensions: Set<String> = ["swift", "sh", "md", "yml", "plist", "strings"]
        let skipped: Set<String> = [".build", ".git", "dist", "artifacts", ".swiftpm", ".vscode"]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
            return []
        }
        var files: [URL] = []
        for case let url as URL in walker {
            if skipped.contains(url.lastPathComponent) { walker.skipDescendants(); continue }
            if extensions.contains(url.pathExtension) { files.append(url) }
        }
        return files
    }

    static func register(_ suite: TestSuite) {
        suite.test("no real user names or personal mail in the tree") {
            let pattern = try NSRegularExpression(
                pattern: "/Users/([A-Za-z0-9_.-]+)|[A-Za-z0-9._-]+@(qq|163|gmail|outlook|foxmail)\\.com")
            var offenders: [String] = []
            for file in textFiles() {
                let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                let range = NSRange(text.startIndex..., in: text)
                for match in pattern.matches(in: text, range: range) {
                    if let name = Range(match.range(at: 1), in: text),
                       placeholders.contains(String(text[name])) { continue }
                    offenders.append(file.lastPathComponent)
                    break
                }
            }
            try expectEqual(offenders.sorted(), [])
        }
        suite.test("throwaway defaults never land in Library/Preferences") {
            let defaults = temporaryDefaults("gtf-hygiene")
            defaults.set(1, forKey: "k")
            defaults.synchronize()
            // cfprefsd 异步落盘：给它时间写出来再看。
            try await Task.sleep(nanoseconds: 3_000_000_000)
            let preferences = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Preferences").path
            let leftovers = try FileManager.default.contentsOfDirectory(atPath: preferences)
                .filter { $0.hasPrefix("gtf-hygiene") }
            try expectEqual(leftovers.count, 0, "测试偏好写进了用户目录")
        }
        suite.test("changelog and download link cover the app version") {
            let plist = try String(contentsOf: root.appendingPathComponent("Resources/Info.plist"), encoding: .utf8)
            let version = plist.components(separatedBy: "<key>CFBundleShortVersionString</key>")[1]
                .components(separatedBy: "<string>")[1].components(separatedBy: "</string>")[0]
            let changelog = try String(contentsOf: root.appendingPathComponent("CHANGELOG.md"), encoding: .utf8)
            try expect(changelog.contains("## \(version) "), "更新日志缺 \(version) 的标题")
            let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
            try expect(readme.contains("/releases/latest"), "README 要给出下载链接")
        }
        suite.test("README is short and every image it shows exists") {
            let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
            try expectLessThanOrEqual(readme.components(separatedBy: "\n").count, 90, "README 行数")
            let images = readme.components(separatedBy: "](").dropFirst()
                .compactMap { $0.components(separatedBy: ")").first }
                .filter { $0.hasSuffix(".png") }
            try expectGreaterThanOrEqual(images.count, 2, "至少两张截图")
            for image in images {
                try expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(image).path),
                           "缺图片 \(image)")
            }
        }
    }
}
