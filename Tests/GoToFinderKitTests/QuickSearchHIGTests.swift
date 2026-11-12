import Foundation
import GoToFinderKit

/// 快速搜索面板的 HIG 约束：字号不得低于 11pt，VoiceOver 行描述必须能独立读懂。
enum QuickSearchHIGTests {
    static func register(_ suite: TestSuite) {
        suite.test("every text role meets the 11pt floor") {
            for role in QuickSearchTextRole.allCases {
                try expectGreaterThanOrEqual(QuickSearchTypography.size(for: role),
                                             OverlayTypography.minimumSize,
                                             "role \(role.rawValue)")
            }
        }

        suite.test("body roles follow the overlay body size") {
            try expectEqual(QuickSearchTypography.size(for: .input), OverlayTypography.bodySize)
            try expectEqual(QuickSearchTypography.size(for: .rowName), OverlayTypography.bodySize)
            try expectEqual(QuickSearchTypography.size(for: .emptyTitle), OverlayTypography.bodySize)
        }

        suite.test("quick search chrome responds to increase contrast") {
            let normal = QuickSearchChrome.tokens(increaseContrast: false)
            let strong = QuickSearchChrome.tokens(increaseContrast: true)
            try expectGreaterThan(strong.borderOpacity, normal.borderOpacity, "描边必须更重")
            try expectGreaterThan(strong.selectionFillOpacity, normal.selectionFillOpacity,
                                  "选中底色必须更强")
        }

        suite.test("row label names the folder and where it comes from") {
            try expectEqual(QuickSearchAccessibility.rowLabel(name: "Documents", source: .favorite,
                                                              language: .zhHans),
                            "Documents，收藏")
            try expectEqual(QuickSearchAccessibility.rowLabel(name: "Documents", source: .recent,
                                                              language: .en),
                            "Documents, Recent")
            try expectEqual(QuickSearchAccessibility.rowLabel(name: "Documents", source: .app,
                                                              language: .zhHans),
                            "Documents，此 App")
            try expectEqual(QuickSearchAccessibility.rowLabel(name: "Documents", source: .finder,
                                                              language: .zhHans),
                            "Documents，Finder 当前目录")
            try expectEqual(QuickSearchAccessibility.rowLabel(name: "Xcode", source: .application,
                                                              language: .zhHans),
                            "Xcode，App")
        }
    }
}
