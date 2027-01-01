import Foundation
import GoToFinderKit

enum QuickApplicationCatalogTests {
    static func register(_ suite: TestSuite) {
        suite.test("catalog finds app bundles, uses display names, and skips bundle contents") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-app-catalog-\(UUID().uuidString)", isDirectory: true)
            let editor = root.appendingPathComponent("Editor.app", isDirectory: true)
            let nested = editor.appendingPathComponent("Contents/Helpers/Helper.app", isDirectory: true)
            let utility = root.appendingPathComponent("Utilities/Previewer.app", isDirectory: true)
            try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: utility, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }

            let info = ["CFBundleDisplayName": "Editor Pro"]
            let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try plist.write(to: editor.appendingPathComponent("Contents/Info.plist"))

            let results = QuickApplicationCatalog.scan(roots: [root])
            try expectEqual(results.map(\.path), [editor.path, utility.path], "stable catalog paths")
            try expectEqual(results.map(\.displayName), ["Editor Pro", "Previewer"], "display names")
            try expect(results.allSatisfy { $0.kind == .application && $0.source == .application },
                       "all catalog entries must be app launch results")
        }

        suite.test("catalog resolves localized Chinese app names and keeps base names as aliases") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-app-l10n-\(UUID().uuidString)", isDirectory: true)
            let app = root.appendingPathComponent("WeChat.app", isDirectory: true)
            let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
            let zh = resources.appendingPathComponent("zh-Hans.lproj", isDirectory: true)
            try FileManager.default.createDirectory(at: zh, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }

            let info: [String: Any] = ["CFBundleDisplayName": "WeChat", "CFBundleName": "WeChat"]
            let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try infoData.write(to: app.appendingPathComponent("Contents/Info.plist"))
            let strings: [String: Any] = ["CFBundleDisplayName": "微信", "CFBundleName": "微信"]
            let stringsData = try PropertyListSerialization.data(fromPropertyList: strings, format: .xml, options: 0)
            try stringsData.write(to: zh.appendingPathComponent("InfoPlist.strings"))

            let chinese = QuickApplicationCatalog.scan(roots: [root],
                                                       preferredLanguages: ["zh-Hans-CN", "en-US"])
            try expectEqual(chinese.map(\.displayName), ["微信"], "中文系统显示本地化名称")
            try expect(chinese.first?.aliases.contains("WeChat") == true,
                       "英文原名必须保留为别名：\(chinese.first?.aliases ?? [])")

            let english = QuickApplicationCatalog.scan(roots: [root],
                                                       preferredLanguages: ["en-US"])
            try expectEqual(english.map(\.displayName), ["WeChat"], "英文系统显示 Base 名称")
            try expect(english.first?.aliases.contains("微信") == true,
                       "中文名称必须保留为别名：\(english.first?.aliases ?? [])")

            var session = QuickSearchSession(base: english)
            let rules = ExclusionRules(folderEntries: [])
            session.update(query: "weixin", exclusions: rules)
            try expectEqual(session.results.map(\.displayName), ["WeChat"], "拼音命中中文别名")
        }

        suite.test("legacy zh-CN and zh-TW preferred languages map to script localizations") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-app-legacy-lang-\(UUID().uuidString)", isDirectory: true)
            let app = root.appendingPathComponent("WeChat.app", isDirectory: true)
            let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
            let hans = resources.appendingPathComponent("zh-Hans.lproj", isDirectory: true)
            let hant = resources.appendingPathComponent("zh-Hant.lproj", isDirectory: true)
            try FileManager.default.createDirectory(at: hans, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: hant, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }

            let info: [String: Any] = ["CFBundleDisplayName": "WeChat", "CFBundleName": "WeChat"]
            let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try infoData.write(to: app.appendingPathComponent("Contents/Info.plist"))
            for (dir, name) in [(hans, "微信"), (hant, "微信繁體")] {
                let strings: [String: Any] = ["CFBundleDisplayName": name, "CFBundleName": name]
                let data = try PropertyListSerialization.data(fromPropertyList: strings, format: .xml, options: 0)
                try data.write(to: dir.appendingPathComponent("InfoPlist.strings"))
            }

            let simplified = QuickApplicationCatalog.scan(roots: [root],
                                                          preferredLanguages: ["zh-CN", "en-US"])
            try expectEqual(simplified.map(\.displayName), ["微信"], "zh-CN 仍要匹配 zh-Hans.lproj")
            let traditional = QuickApplicationCatalog.scan(roots: [root],
                                                           preferredLanguages: ["zh-TW", "en-US"])
            try expectEqual(traditional.map(\.displayName), ["微信繁體"], "zh-TW 仍要匹配 zh-Hant.lproj")
        }

        suite.test("catalog reads Chinese names from InfoPlist.loctable for system apps") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-app-loctable-\(UUID().uuidString)", isDirectory: true)
            let app = root.appendingPathComponent("Terminal.app", isDirectory: true)
            let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
            try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }

            let info: [String: Any] = ["CFBundleDisplayName": "Terminal", "CFBundleName": "Terminal"]
            let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try infoData.write(to: app.appendingPathComponent("Contents/Info.plist"))
            let loctable: [String: Any] = [
                "en": ["CFBundleDisplayName": "Terminal", "CFBundleName": "Terminal"],
                "zh_CN": ["CFBundleDisplayName": "终端", "CFBundleName": "终端"],
                "zh_TW": ["CFBundleDisplayName": "終端機", "CFBundleName": "終端機"],
            ]
            let loctableData = try PropertyListSerialization.data(fromPropertyList: loctable,
                                                                 format: .xml, options: 0)
            try loctableData.write(to: resources.appendingPathComponent("InfoPlist.loctable"))

            let chinese = QuickApplicationCatalog.scan(roots: [root],
                                                        preferredLanguages: ["zh-Hans-CN", "en-US"])
            try expectEqual(chinese.map(\.displayName), ["终端"], "中文系统显示 loctable 里的中文名")
            try expect(chinese.first?.aliases.contains("Terminal") == true,
                       "英文原名保留为别名：\(chinese.first?.aliases ?? [])")

            let english = QuickApplicationCatalog.scan(roots: [root], preferredLanguages: ["en-US"])
            try expectEqual(english.map(\.displayName), ["Terminal"], "英文系统显示英文名")
            try expect(english.first?.aliases.contains("终端") == true,
                       "中文别名必须保留：\(english.first?.aliases ?? [])")

            let traditional = QuickApplicationCatalog.scan(roots: [root],
                                                           preferredLanguages: ["zh-Hant-TW", "en-US"])
            try expectEqual(traditional.map(\.displayName), ["終端機"], "繁体系统显示繁体名")

            var session = QuickSearchSession(base: english)
            let rules = ExclusionRules(folderEntries: [])
            session.update(query: "终端", exclusions: rules)
            try expectEqual(session.results.map(\.displayName), ["Terminal"], "中文名命中")
            session.update(query: "zhongduan", exclusions: rules)
            try expectEqual(session.results.map(\.displayName), ["Terminal"], "全拼命中")
            session.update(query: "zd", exclusions: rules)
            try expectEqual(session.results.map(\.displayName), ["Terminal"], "拼音首字母命中")
        }

        suite.test("catalog indexes localized names in other languages for search") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-app-all-langs-\(UUID().uuidString)", isDirectory: true)
            let calc = root.appendingPathComponent("Calculator.app", isDirectory: true)
            let calcResources = calc.appendingPathComponent("Contents/Resources", isDirectory: true)
            let editor = root.appendingPathComponent("Editor.app", isDirectory: true)
            let editorResources = editor.appendingPathComponent("Contents/Resources", isDirectory: true)
            let fr = editorResources.appendingPathComponent("fr.lproj", isDirectory: true)
            let ja = editorResources.appendingPathComponent("ja.lproj", isDirectory: true)
            for dir in [calcResources, fr, ja] {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            defer { try? FileManager.default.removeItem(at: root) }

            func writePlist(_ object: [String: Any], to url: URL) throws {
                let data = try PropertyListSerialization.data(fromPropertyList: object,
                                                              format: .xml, options: 0)
                try data.write(to: url)
            }
            try writePlist(["CFBundleDisplayName": "Calculator", "CFBundleName": "Calculator"],
                           to: calc.appendingPathComponent("Contents/Info.plist"))
            try writePlist([
                "en": ["CFBundleDisplayName": "Calculator", "CFBundleName": "Calculator"],
                "zh_CN": ["CFBundleDisplayName": "计算器", "CFBundleName": "计算器"],
                "fr": ["CFBundleDisplayName": "Calculatrice", "CFBundleName": "Calculatrice"],
                "ja": ["CFBundleDisplayName": "電卓", "CFBundleName": "電卓"],
                "de": ["CFBundleDisplayName": "Rechner", "CFBundleName": "Rechner"],
                "ru": ["CFBundleDisplayName": "Калькулятор", "CFBundleName": "Калькулятор"],
            ], to: calcResources.appendingPathComponent("InfoPlist.loctable"))
            try writePlist(["CFBundleDisplayName": "Editor", "CFBundleName": "Editor"],
                           to: editor.appendingPathComponent("Contents/Info.plist"))
            try writePlist(["CFBundleDisplayName": "Éditeur", "CFBundleName": "Éditeur"],
                           to: fr.appendingPathComponent("InfoPlist.strings"))
            try writePlist(["CFBundleDisplayName": "エディタ", "CFBundleName": "エディタ"],
                           to: ja.appendingPathComponent("InfoPlist.strings"))

            let results = QuickApplicationCatalog.scan(roots: [root],
                                                       preferredLanguages: ["zh-Hans-CN", "en-US"])
            let calcResult = try expectNotNil(results.first { $0.displayName == "计算器" },
                                              "当前系统语言仍决定展示名")
            for alias in ["Calculator", "Calculatrice", "電卓", "Rechner", "Калькулятор"] {
                try expect(calcResult.aliases.contains(alias),
                           "其他语言的本地化名要成为别名：缺 \(alias) in \(calcResult.aliases)")
            }
            let editorResult = try expectNotNil(results.first { $0.displayName == "Editor" },
                                                "英文系统展示 Base 名")
            try expect(editorResult.aliases.contains("Éditeur"), "lproj InfoPlist.strings 的其他语言")
            try expect(editorResult.aliases.contains("エディタ"), "日文 lproj 名称")

            var session = QuickSearchSession(base: results)
            session.setMode(.applications, exclusions: ExclusionRules(folderEntries: []))
            for query in ["calculatrice", "電卓", "rechner", "калькулятор", "计算器", "calculator"] {
                session.update(query: query, exclusions: ExclusionRules(folderEntries: []))
                try expect(session.results.contains { $0.path == calc.path },
                           "查询 \(query) 应命中 Calculator")
            }
            for query in ["Éditeur", "editeur", "エディタ", "editor"] {
                session.update(query: query, exclusions: ExclusionRules(folderEntries: []))
                try expect(session.results.contains { $0.path == editor.path },
                           "查询 \(query) 应命中 Editor")
            }
        }

        suite.test("catalog honors a total result limit across all roots") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-app-limit-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root.appendingPathComponent("A.app"),
                                                    withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: root.appendingPathComponent("B.app"),
                                                    withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }

            let results = QuickApplicationCatalog.scan(roots: [root, root], limit: 1)
            try expectEqual(results.count, 1, "limit applies across duplicate roots")
        }
    }
}
