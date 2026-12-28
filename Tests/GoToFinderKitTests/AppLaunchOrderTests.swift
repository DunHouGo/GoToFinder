import Foundation
import GoToFinderKit

/// App 模式的排序记忆：置顶（按置顶先后）与启动记录（最近启动在前）。
enum AppLaunchOrderTests {
    private static func app(_ name: String) -> QuickResult {
        QuickResult(path: "/Applications/\(name).app", displayName: name,
                    source: .application, kind: .application)
    }
    private static func path(_ name: String) -> String { "/Applications/\(name).app" }
    private static let rules = ExclusionRules(folderEntries: [])

    private static func store() -> AppLaunchStore {
        AppLaunchStore(defaults: UserDefaults(suiteName: "gtf-launch-\(UUID().uuidString)")!)
    }

    private static func session(_ names: [String], _ order: AppLaunchOrder) -> QuickSearchSession {
        var session = QuickSearchSession(base: names.map(app))
        session.setAppOrder(order, exclusions: rules)
        return session
    }

    static func register(_ suite: TestSuite) {
        suite.test("launches are remembered most recent first without duplicates") {
            let store = store()
            for name in ["A", "B", "A"] { store.recordLaunch(path(name)) }
            try expectEqual(store.order.recent, [path("A"), path("B")])
        }
        suite.test("launch history is capped") {
            let store = store()
            for index in 0..<60 { store.recordLaunch(path("App\(index)")) }
            try expectEqual(store.order.recent.count, AppLaunchStore.recentLimit)
            try expectEqual(store.order.recent.first, path("App59"))
        }
        suite.test("pins keep their order, toggle off, and survive clearing history") {
            let store = store()
            store.togglePin(path("B"))
            store.togglePin(path("A"))
            store.recordLaunch(path("C"))
            store.clearRecent()
            try expectEqual(store.order.pinned, [path("B"), path("A")])
            try expectEqual(store.order.recent, [])
            store.togglePin(path("B"))
            try expectEqual(store.order.pinned, [path("A")])
        }
        suite.test("empty query lists pinned, then recently launched, then by name") {
            let session = session(["Alpha", "Bravo", "Charlie", "Delta", "Echo"],
                                  AppLaunchOrder(pinned: [path("Echo")],
                                                 recent: [path("Delta"), path("Charlie")]))
            try expectEqual(session.results.map(\.displayName),
                            ["Echo", "Delta", "Charlie", "Alpha", "Bravo"])
        }
        suite.test("a typed query ranks by match first, then pins and history") {
            var session = session(["Notes", "Notion", "Keynote"],
                                  AppLaunchOrder(pinned: [path("Keynote")], recent: [path("Notion")]))
            session.update(query: "no", exclusions: rules)
            try expectEqual(session.results.map(\.displayName), ["Notion", "Notes", "Keynote"])
        }
        suite.test("pinning moves the row up and keeps it selected") {
            var session = session(["Alpha", "Bravo", "Charlie"], AppLaunchOrder())
            session.moveSelection(by: 2)
            session.setAppOrder(AppLaunchOrder(pinned: [path("Charlie")]), exclusions: rules)
            try expectEqual(session.results.first?.displayName, "Charlie")
            try expectEqual(session.selected?.displayName, "Charlie")
        }
        suite.test("only command P toggles a pin") {
            try expect(AppLaunchOrder.isPinShortcut(keyCode: 35, modifiers: .command), "⌘P")
            try expect(!AppLaunchOrder.isPinShortcut(keyCode: 35, modifiers: []), "单按 p 是输入")
            try expect(!AppLaunchOrder.isPinShortcut(keyCode: 35, modifiers: [.command, .shift]), "⌘⇧P")
        }
        suite.test("footer and clear-history copy mention the new behavior") {
            for language in [AppLanguage.zhHans, .en] {
                let footer = L10n.t(.quickFooter, language: language)
                try expect(footer.contains("⌘P"), "页脚要提示 ⌘P，got \(footer)")
                let message = L10n.t(.diagnosticsClearMessage, language: language)
                try expect(message.contains("App 启动记录") || message.contains("app launch history"),
                           "清空历史要说明包含启动记录，got \(message)")
            }
        }
    }
}
