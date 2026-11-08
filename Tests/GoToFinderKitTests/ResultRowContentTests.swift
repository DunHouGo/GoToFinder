import Foundation
import GoToFinderKit

/// 结果行来源标签：来源已由分组标题表达，行内不再渲染来源徽章；
/// 语义（VoiceOver / tooltip）必须继续携带来源，行宽预算随徽章消失而增大。
enum ResultRowContentTests {
    static func register(_ suite: TestSuite) {
        suite.test("overlay rows drop every source badge but keep the source in accessibility and tooltip") {
            for source in SuggestionSource.allCases {
                let row = ResultRowContent.folder(name: "Desktop",
                                                  path: "/tmp/Desktop",
                                                  source: source,
                                                  language: .en)
                let text = source.displayName(language: .en)
                let label = row.accessibilityLabel(language: .en)
                try expectNil(row.badge, "\(source) must not render a row badge anymore")
                try expect(label.contains(text),
                           "accessibility label keeps \(source): \(label)")
                try expect(row.tooltip.contains(text),
                           "tooltip keeps \(source): \(row.tooltip)")
            }
        }

        suite.test("missing folder keeps only the MISSING state badge") {
            let row = ResultRowContent.folder(name: "Gone", path: "/tmp/Gone",
                                              source: .recent, isMissing: true,
                                              language: .en)
            try expectEqual(row.badge, "MISSING")
            try expect(row.accessibilityLabel(language: .en).contains("Recent"),
                       "missing rows still name their source: \(row.accessibilityLabel(language: .en))")
            try expect(row.accessibilityValue.contains(L10n.t(.overlayMissingFolder, language: .en)),
                       "value still says the folder is missing: \(row.accessibilityValue)")
        }

        suite.test("quick search rows drop FAVORITE/APP/RECENT/FINDER/LAUNCH badges") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            for source in QuickSource.allCases {
                let result = QuickResult(path: home + "/Documents",
                                         source: source,
                                         kind: source == .application ? .application : .folder)
                let row = ResultRowContent.quick(result, language: .en)
                let text = QuickSearchAccessibility.sourceDescription(source, language: .en)
                let label = row.accessibilityLabel(language: .en)
                try expectNil(row.badge, "\(source) must not render a row badge anymore")
                try expect(label.contains(text),
                           "accessibility label keeps \(source): \(label)")
                try expect(row.tooltip.contains(text),
                           "tooltip keeps \(source): \(row.tooltip)")
                try expectEqual(row.accessibilityValue, "~/Documents")
            }
        }

        suite.test("name budget grows by exactly the source badge it no longer reserves") {
            let withBadge = ResultRowLayout.nameWidth(rowWidth: 302, trailingWidth: 40, badgeWidth: 52)
            let withoutBadge = ResultRowLayout.nameWidth(rowWidth: 302, trailingWidth: 40)
            try expectEqual(withoutBadge - withBadge, 56, accuracy: 0.001,
                            "52pt badge + 4pt spacing returns to the name")
            try expectGreaterThanOrEqual(withoutBadge, 200,
                                         "name keeps a usable width after the badge is gone")
        }
    }
}
