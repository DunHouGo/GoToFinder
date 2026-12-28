import Foundation
import GoToFinderKit

/// 升级检测：只读 GitHub 最新发布，有新版就提示并打开下载页。
enum UpdateCheckTests {
    private static let page = "https://github.com/DunHouGo/GoToFinder/releases/tag/v0.2.0"

    private static func evaluate(_ url: String?, status: Int = 200) -> UpdateStatus {
        UpdateCheck.evaluate(current: "0.1.0", status: status, finalURL: url.flatMap(URL.init(string:)))
    }

    private static func tag(_ name: String) -> String {
        "https://github.com/DunHouGo/GoToFinder/releases/tag/\(name)"
    }

    static func register(_ suite: TestSuite) {
        suite.test("versions compare numerically") {
            func version(_ text: String) throws -> AppVersion {
                try expectNotNil(AppVersion(text), text)
            }
            try expect(try version("v0.2.0") > version("0.1.0"), "新版本更大")
            try expect(try version("0.10.0") > version("0.9.9"), "按数字不按字符串")
            try expectEqual(try version("0.1"), try version("0.1.0"))
            try expectNil(AppVersion("latest"))
            try expectNil(AppVersion(""))
        }

        suite.test("the check avoids the rate limited api") {
            // api.github.com 匿名只给每个出口 IP 每小时 60 次，代理用户会一直失败。
            try expectEqual(UpdateCheck.feed.host, "github.com")
            try expectEqual(UpdateCheck.feed.path, "/DunHouGo/GoToFinder/releases/latest")
        }

        suite.test("a newer release is offered with its page") {
            try expectEqual(evaluate(page),
                            .available(AvailableUpdate(version: "0.2.0", page: URL(string: page)!)))
        }

        suite.test("same and older releases are not offered") {
            try expectEqual(evaluate(tag("v0.1.0")), .upToDate)
            try expectEqual(evaluate(tag("v0.0.9")), .upToDate)
        }

        suite.test("a redirect outside this repository is refused") {
            for url in ["https://example.com/releases/tag/v9.0.0",
                        "http://github.com/DunHouGo/GoToFinder/releases/tag/v9.0.0",
                        "https://github.com/someone/else/releases/tag/v9.0.0", "file:///Applications"] {
                try expectEqual(evaluate(url), .failed, url)
            }
        }

        suite.test("http errors and unreadable answers fail quietly") {
            try expectEqual(evaluate(page, status: 404), .failed)
            try expectEqual(evaluate(nil), .failed)
            // 还没有任何发布时，latest 会停在 /releases。
            try expectEqual(evaluate("https://github.com/DunHouGo/GoToFinder/releases"), .failed)
            try expectEqual(evaluate(tag("nightly")), .failed)
        }

        suite.test("automatic checks run at most once a day") {
            let now = Date(timeIntervalSince1970: 1_000_000)
            try expect(UpdateCheck.isDue(lastCheck: nil, now: now), "没查过就要查")
            try expect(!UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-3_600), now: now), "一小时内不重复")
            try expect(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-90_000), now: now), "超过一天")
        }
        suite.test("automatic checking defaults on and can be turned off") {
            let settings = AppSettings(defaults: temporaryDefaults("gtf-update"))
            try expectEqual(settings.automaticUpdateCheck, true)
            settings.automaticUpdateCheck = false
            try expectEqual(settings.automaticUpdateCheck, false)
        }
        suite.test("the checker asks the release feed and survives network errors") {
            var asked: URL?
            let found = await UpdateCheck.run(current: "0.1.0") { url in
                asked = url
                return (URL(string: page), 200)
            }
            try expectEqual(asked, UpdateCheck.feed)
            try expectEqual(asked?.scheme, "https")
            try expect(found != .failed && found != .upToDate, "应发现新版本")
            let failed = await UpdateCheck.run(current: "0.1.0") { _ in throw URLError(.notConnectedToInternet) }
            try expectEqual(failed, .failed)
        }
        suite.test("the menu offers a download only when an update exists") {
            let plain = AppMenu.items(version: "0.1.0", language: .en)
            try expect(!plain.contains { $0.action == .openUpdate }, "没有新版不显示")
            let items = AppMenu.items(version: "0.1.0", updateVersion: "0.2.0", language: .en)
            try expectEqual(items.first?.action, .openUpdate)
            try expect(items.first?.title.contains("0.2.0") == true, items.first?.title ?? "")
        }
        suite.test("tagged builds become draft releases whose version matches the app") {
            let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            let workflow = try String(contentsOf: root.appendingPathComponent(".github/workflows/release.yml"),
                                      encoding: .utf8)
            try expect(workflow.contains("gh release create") && workflow.contains("--draft"), "只建草稿发布")
            try expect(workflow.contains("CFBundleShortVersionString"), "标签要和 App 版本一致")
            let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
            try expect(readme.contains("检查更新") && !readme.contains("应用不联网"), "README 要说明联网行为")
        }
    }
}
