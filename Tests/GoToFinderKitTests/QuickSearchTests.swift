import Foundation
import GoToFinderKit

enum QuickSearchTests {
    static func register(_ suite: TestSuite) {
        suite.test("localized app aliases match Chinese names and pinyin") {
            let app = QuickResult(path: "/Applications/WeChat.app", displayName: "微信",
                                  source: .application, kind: .application,
                                  aliases: ["WeChat"])
            var session = QuickSearchSession(base: [app])
            let rules = ExclusionRules(folderEntries: [])
            session.update(query: "微信", exclusions: rules)
            try expectEqual(session.results.map(\.displayName), ["微信"], "中文名称")
            session.update(query: "weixin", exclusions: rules)
            try expectEqual(session.results.map(\.displayName), ["微信"], "全拼")
            session.update(query: "wx", exclusions: rules)
            try expectEqual(session.results.map(\.displayName), ["微信"], "拼音首字母")
            session.update(query: "wechat", exclusions: rules)
            try expectEqual(session.results.map(\.displayName), ["微信"], "英文原名别名")
            session.update(query: "qqq", exclusions: rules)
            try expect(session.results.isEmpty, "不匹配的查询不得命中")
            try expectEqual(QuickSearch.rank(name: "微信", path: "/x", query: "weixin",
                                             aliases: ["WeChat"]), 3, "别名不影响全拼档位")
        }

        suite.test("ranking goes prefix, word prefix, substring, pinyin, initials, path, fuzzy") {
            try expectEqual(QuickSearch.rank(name: "Documents", path: "/x", query: "doc"), 0, "名称前缀")
            try expectEqual(QuickSearch.rank(name: "My Documents", path: "/x", query: "doc"), 1, "词前缀")
            try expectEqual(QuickSearch.rank(name: "xdocuments", path: "/x", query: "doc"), 2, "名称子串")
            try expectEqual(QuickSearch.rank(name: "文档", path: "/x", query: "wend"), 3, "全拼")
            try expectEqual(QuickSearch.rank(name: "文档", path: "/x", query: "wd"), 4, "拼音首字母")
            try expectEqual(QuickSearch.rank(name: "src", path: "/Users/x/docs", query: "docs"), 5, "路径")
            try expectEqual(QuickSearch.rank(name: "Xcode", path: "/x", query: "xd"), 6, "模糊子序列")
            try expectNil(QuickSearch.rank(name: "src", path: "/Users/x/docs", query: "qqq"), "不匹配")
        }

        suite.test("quick search yields navigation keys while IME is composing") {
            let rules = HotkeyModifierSet()
            let composingReturn = QuickSearchKeyPolicy.action(
                keyCode: 36, modifiers: [], composing: true, mode: .applications)
            try expectEqual(composingReturn, .pass, "组词中 Return 交给输入法确认候选")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 53, modifiers: [], composing: true,
                                                        mode: .applications),
                            .pass, "组词中 Esc 取消组词，不关闭面板")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 126, modifiers: [], composing: true,
                                                        mode: .applications),
                            .pass, "组词中 ↑ 选候选")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 125, modifiers: [], composing: true,
                                                        mode: .applications),
                            .pass, "组词中 ↓ 选候选")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 48, modifiers: [], composing: true,
                                                        mode: .applications),
                            .pass, "组词中 Tab 不移动结果列表")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 19, modifiers: .command,
                                                        composing: true, mode: .applications),
                            .switchMode(.folders), "组词中 ⌘2 仍切换目录模式")

            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 36, modifiers: [], composing: false,
                                                        mode: .applications),
                            .activate, "上屏后 Return 激活")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 53, modifiers: [], composing: false,
                                                        mode: .applications),
                            .close, "上屏后 Esc 关闭")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 126, modifiers: [], composing: false,
                                                        mode: .applications),
                            .move(-1), "上屏后 ↑ 向上")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 125, modifiers: [], composing: false,
                                                        mode: .applications),
                            .move(1), "上屏后 ↓ 向下")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 48, modifiers: .shift,
                                                        composing: false, mode: .applications),
                            .move(-1), "Shift+Tab 反向")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 35, modifiers: .command,
                                                        composing: false, mode: .applications),
                            .togglePin, "App 模式 ⌘P 置顶")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 35, modifiers: .command,
                                                        composing: true, mode: .applications),
                            .pass, "组词中不触发置顶")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 35, modifiers: .command,
                                                        composing: false, mode: .folders),
                            .pass, "目录模式 ⌘P 不置顶")
            try expectEqual(QuickSearchKeyPolicy.action(keyCode: 0, modifiers: rules,
                                                        composing: false, mode: .applications),
                            .pass, "普通字母交给输入框")
        }

        suite.test("camel case names split into words for prefix and initials tiers") {
            // Raycast 式缩写：GoToFinder → gtf；camel 词边界让 search 命中词前缀而不是子串。
            let initials = QuickSearch.rank(name: "GoToFinder", path: "/x", query: "gtf")
            try expectNotNil(initials, "camelCase 缩写必须能命中")
            try expectLessThanOrEqual(initials ?? 99, 4, "缩写在首字母档命中，而不是落空或退化到路径")
            try expectEqual(QuickSearch.rank(name: "QuickSearchController", path: "/x", query: "search"), 1,
                            "camel 词边界按词前缀命中")
        }

        suite.test("initials tier matches beyond a prefix of the initials string") {
            // Visual Studio Code 的首字母串是 vsc：查询 sc 不是它的前缀，但含义明确。
            try expectEqual(QuickSearch.rank(name: "Visual Studio Code", path: "/x", query: "sc"), 4,
                            "首字母档按包含匹配，不再只认前缀")
        }

        suite.test("fuzzy tier matches subsequences in name, latin, and initials") {
            try expectEqual(QuickSearch.rank(name: "Xcode", path: "/x", query: "xd"), 6, "名称子序列")
            try expectEqual(QuickSearch.rank(name: "Finder", path: "/x", query: "fdr"), 6, "跳位缩写")
            try expectEqual(QuickSearch.rank(name: "网易云音乐", path: "/x", query: "wyue"), 6,
                            "全拼子序列也要能命中")
            try expectNil(QuickSearch.rank(name: "Xcode", path: "/x", query: "zz"), "乱序乱码不得误命中")
        }

        suite.test("quick search opens on apps and lists them before any typing") {
            let session = QuickSearchSession(base: [
                QuickResult(path: "/Users/x/Projects", source: .favorite),
                QuickResult(path: "/Applications/Editor.app", displayName: "Editor",
                            source: .application, kind: .application),
            ])
            try expectEqual(session.results.map(\.path), ["/Applications/Editor.app"],
                            "唤起即默认 App 模式，空查询也要列出 App")
        }

        suite.test("command 1 opens apps and command 2 opens folders") {
            try expectEqual(QuickSearchMode.forShortcut(keyCode: 18, modifiers: .command), .applications, "⌘1")
            try expectEqual(QuickSearchMode.forShortcut(keyCode: 19, modifiers: .command), .folders, "⌘2")
            try expectEqual(QuickSearchMode.forShortcut(keyCode: 83, modifiers: .command), .applications, "小键盘 ⌘1")
            try expectEqual(QuickSearchMode.forShortcut(keyCode: 84, modifiers: .command), .folders, "小键盘 ⌘2")
        }

        suite.test("mode shortcuts leave typing and other combos alone") {
            try expectNil(QuickSearchMode.forShortcut(keyCode: 18, modifiers: []), "单按 1 是输入")
            try expectNil(QuickSearchMode.forShortcut(keyCode: 18, modifiers: [.command, .shift]), "⌘⇧1")
            try expectNil(QuickSearchMode.forShortcut(keyCode: 19, modifiers: .control), "⌃2")
            try expectNil(QuickSearchMode.forShortcut(keyCode: 20, modifiers: .command), "⌘3")
        }

        suite.test("footer advertises the mode shortcuts in both languages") {
            for language in [AppLanguage.zhHans, .en] {
                let footer = L10n.t(.quickFooter, language: language)
                try expect(footer.contains("⌘1/⌘2"), "页脚要提示 ⌘1/⌘2，got \(footer)")
            }
        }

        suite.test("typing selects the best match instead of keeping the old row") {
            var session = QuickSearchSession(base: ["Alpha Cat", "Cat"].map {
                QuickResult(path: "/Applications/\($0).app", displayName: $0,
                            source: .application, kind: .application)
            })
            try expectEqual(session.selected?.displayName, "Alpha Cat", "空查询选中第一行")
            session.update(query: "cat", exclusions: ExclusionRules(folderEntries: []))
            try expectEqual(session.selected?.displayName, "Cat", "输入后回车应启动排第一的结果")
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

        suite.test("application results remain distinguishable after search filtering") {
            let application = QuickResult(path: "/Applications/Editor.app", displayName: "Editor",
                                          source: .application, kind: .application)
            var session = QuickSearchSession(base: [application])
            try expectEqual(session.results.map(\.kind), [.application], "default app mode lists apps")
            session.setMode(.folders, exclusions: ExclusionRules(folderEntries: []))
            session.update(query: "edit", exclusions: ExclusionRules(folderEntries: []))
            try expect(session.results.isEmpty, "folder mode should not return launch targets")
            session.setMode(.applications, exclusions: ExclusionRules(folderEntries: []))
            try expectEqual(session.results.map(\.kind), [.application], "app result keeps launch kind")
        }

        suite.test("quick search kind filter switches between folders and launchable apps") {
            var session = QuickSearchSession(base: [
                QuickResult(path: "/Users/x/Editor", displayName: "Editor", source: .favorite),
                QuickResult(path: "/Applications/Editor.app", displayName: "Editor",
                            source: .application, kind: .application),
            ])
            session.setMode(.folders, exclusions: ExclusionRules(folderEntries: []))
            session.update(query: "edit", exclusions: ExclusionRules(folderEntries: []))
            try expectEqual(session.results.map(\.kind), [.folder], "folder mode only shows folders")
            session.setMode(.applications, exclusions: ExclusionRules(folderEntries: []))
            try expectEqual(session.results.map(\.kind), [.application], "app mode only shows launch targets")
        }

        suite.test("application activation launches regardless of a visible file panel") {
            let application = QuickResult(path: "/Applications/Editor.app", displayName: "Editor",
                                          source: .application, kind: .application)
            try expectEqual(QuickSearchActivation.action(for: application, panelVisible: true),
                            .launchApplication(path: application.path),
                            "an app result launches instead of navigating the panel")
        }

        suite.test("folder activation keeps panel and Finder destinations") {
            let folder = QuickResult(path: "/Users/x/Projects", source: .favorite)
            try expectEqual(QuickSearchActivation.action(for: folder, panelVisible: true),
                            .jumpToPanel(path: folder.path), "visible panel destination")
            try expectEqual(QuickSearchActivation.action(for: folder, panelVisible: false),
                            .openInFinder(path: folder.path), "no-panel destination")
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
            session.setMode(.folders, exclusions: ExclusionRules(folderEntries: []))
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

        suite.test("parallel directory and app scans merge and keep indexing until both finish") {
            var session = QuickSearchSession()
            session.setMode(.folders, exclusions: ExclusionRules(folderEntries: []))
            session.update(query: "tool", exclusions: ExclusionRules(folderEntries: []))
            session.beginScan()
            session.beginScan()

            session.finishScan([QuickResult(path: "/Users/x/Tools", displayName: "Toolbox",
                                            source: .finder)],
                               exclusions: ExclusionRules(folderEntries: []))
            try expect(session.isIndexing, "one completed scan must not finish the other scan")

            session.finishScan([QuickResult(path: "/Applications/Toolbox.app", displayName: "Toolbox",
                                            source: .application, kind: .application)],
                               exclusions: ExclusionRules(folderEntries: []))
            try expect(!session.isIndexing, "all completed scans clear the indexing state")
            try expectEqual(session.results.map(\.path), ["/Users/x/Tools"],
                            "folder results remain visible in folder mode")
            session.setMode(.applications, exclusions: ExclusionRules(folderEntries: []))
            try expectEqual(session.results.map(\.path), ["/Applications/Toolbox.app"],
                            "parallel app scan remains available after switching mode")
        }

        suite.test("query stays under 30ms for 3000 in-memory entries") {
            let many = (0..<3000).map {
                QuickResult(path: "/Users/x/folder\($0)", displayName: "folder\($0)", source: .recent)
            }
            var session = QuickSearchSession(base: many)
            session.setMode(.folders, exclusions: ExclusionRules(folderEntries: []))
            let start = Date().timeIntervalSinceReferenceDate
            session.update(query: "folder1", exclusions: ExclusionRules(folderEntries: []))
            let elapsed = Date().timeIntervalSinceReferenceDate - start
            // 预算只在开发机上断言：托管机器速度差太多（实测本机约 26ms，arm64 托管机 42ms，
            // Intel 托管机 286ms），在那里比绝对耗时没有意义。
            if ProcessInfo.processInfo.environment["CI"] == nil {
                try expectLessThanOrEqual(elapsed * 1000, 30, "单次查询耗时（ms）")
            }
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

        suite.test("path completion parses slash and tilde queries and lists live subdirectories") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("path-comp-\(UUID().uuidString)", isDirectory: true)
            let fm = FileManager.default
            defer { try? fm.removeItem(at: root) }
            try fm.createDirectory(at: root.appendingPathComponent("Alpha"), withIntermediateDirectories: true)
            try fm.createDirectory(at: root.appendingPathComponent("Alpine"), withIntermediateDirectories: true)
            try fm.createDirectory(at: root.appendingPathComponent("Beta"), withIntermediateDirectories: true)
            try fm.createDirectory(at: root.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
            try Data("file".utf8).write(to: root.appendingPathComponent("AlphaFile.txt"))

            try expectEqual(PathCompletion.isPathQuery("/usr"), true)
            try expectEqual(PathCompletion.isPathQuery("~/Desktop"), true)
            try expectEqual(PathCompletion.isPathQuery("Desktop"), false)

            let parsed = PathCompletion.parse("~/Doc", home: "/Users/alice")
            try expectEqual(parsed?.parentDirectory, "/Users/alice")
            try expectEqual(parsed?.prefix, "doc")

            let rules = ExclusionRules(folderEntries: ["node_modules"], extensionEntries: [])
            let children = PathCompletion.complete(root.path + "/al", exclusions: rules)
            try expectEqual(children.map(\.displayName), ["Alpha", "Alpine"], "只补全匹配目录并过滤文件")

            let exact = PathCompletion.complete(root.path + "/Alpha", exclusions: rules)
            try expectEqual(exact.first?.displayName, "Alpha", "精确存在目录置顶直达")

            let all = PathCompletion.complete(root.path + "/", exclusions: rules)
            try expect(!all.contains { $0.displayName == "node_modules" }, "排除目录不进实时补全")
        }
    }
}
