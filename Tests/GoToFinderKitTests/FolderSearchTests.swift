import Foundation
import GoToFinderKit

/// 浮层内搜索：名称前缀优先 → 子串 → 全拼首字母；空查询保持原排序。
enum FolderSearchTests {
    private static func item(_ id: Int64, _ name: String, _ path: String) -> FolderSuggestion {
        FolderSuggestion(id: id, path: path, displayName: name, score: 0, visitCount: 1,
                         lastVisited: nil, isFavorite: false, isAppMemory: false,
                         isMissing: false, appVisitCount: 0)
    }

    static func register(_ suite: TestSuite) {
        let items = [
            item(1, "Desktop", "/Users/demo/Desktop"),
            item(2, "Code", "/Users/demo/Code"),
            item(3, "桌面", "/Users/demo/桌面"),
            item(4, "Downloads", "/Users/demo/Downloads"),
        ]

        suite.test("empty query keeps the ranked order") {
            try expectEqual(FolderSearch.filter(items, query: "").map(\.id), [1, 2, 3, 4], "原顺序")
            try expectEqual(FolderSearch.filter(items, query: "   ").map(\.id), [1, 2, 3, 4], "空白查询")
        }

        suite.test("name prefix ranks above substring") {
            let filtered = FolderSearch.filter(items, query: "de")
            try expectEqual(filtered.first?.id, 1, "Desktop 是前缀，应排第一")
            try expect(filtered.contains { $0.id == 2 }, "Code 含 de，仍应出现")
        }

        suite.test("substring match is case insensitive") {
            try expectEqual(FolderSearch.filter(items, query: "LOAD").map(\.id), [4], "Downloads")
        }

        suite.test("pinyin initials match Chinese folder names") {
            try expectEqual(FolderSearch.filter(items, query: "zm").map(\.id), [3], "桌面 的首字母")
            try expectEqual(FolderSearch.filter(items, query: "zhuomian").map(\.id), [3], "全拼也能命中")
        }

        suite.test("IME marked pinyin drives the same folder search") {
            let effective = SearchQuery.effective(committed: "", marked: "zhuomian")
            try expectEqual(effective, "zhuomian", "组词中的拼音也要参与搜索")
            try expectEqual(FolderSearch.filter(items, query: effective).map(\.id), [3],
                            "组词中的全拼就能命中中文目录")
            try expectEqual(SearchQuery.effective(committed: "桌面", marked: ""), "桌面",
                            "没有组词时就是已提交文本")
            let mixed = SearchQuery.effective(committed: "zm", marked: "桌面")
            try expectEqual(mixed, "zm桌面", "已提交文本与组词按显示顺序拼接")
        }

        suite.test("no match yields an empty list") {
            try expectEqual(FolderSearch.filter(items, query: "qqq").map(\.id), [], "无命中")
        }

        suite.test("filtered empty means Return must not jump") {
            let filtered = FolderSearch.filter(items, query: "qqq")
            try expectEqual(filtered.count, 0, "先确认过滤为空")
            try expect(!OverlayKeyPolicy.consumesReturn(isVisible: true, hasItems: !filtered.isEmpty,
                                                        selectionUserDriven: true, focusIsTextEntry: false),
                       "没有可见结果时 Return 不能跳")
        }

        suite.test("Esc clears the query first, closes only when already empty") {
            try expectEqual(OverlayEscape.outcome(query: "desk"), .clearQuery, "先清空过滤")
            try expectEqual(OverlayEscape.outcome(query: ""), .closeOverlay, "再按一次才关")
            try expectEqual(OverlayEscape.outcome(query: "  "), .closeOverlay, "空白视为已清空")
        }
    }
}
