import Foundation
import GoToFinderKit

/// 参考样式的视觉规则：深色扁平横栏 + 紧凑间距的展开面板。
enum BarOverlayVisualStyleTests {
    static func register(_ suite: TestSuite) {
        suite.test("current chip shows a status dot and the current label, others do not") {
            let current = BarOverlayVisualStyle.chipPresentation(isCurrent: true)
            try expectEqual(current.showsStatusDot, true, "当前项前置绿点")
            try expectEqual(current.showsCurrentLabel, true, "当前项显示“当前”")
            let normal = BarOverlayVisualStyle.chipPresentation(isCurrent: false)
            try expectEqual(normal.showsStatusDot, false)
            try expectEqual(normal.showsCurrentLabel, false)
        }

        suite.test("chip fills stay flat until hovered or selected") {
            let normal = BarOverlayVisualStyle.chipFillOpacity(.normal)
            let hovered = BarOverlayVisualStyle.chipFillOpacity(.hovered)
            let pressed = BarOverlayVisualStyle.chipFillOpacity(.pressed)
            let selected = BarOverlayVisualStyle.chipFillOpacity(.selected)
            try expectEqual(normal, 0, accuracy: 0.001, "默认不画药丸背景")
            try expectGreaterThan(hovered, normal, "hover 才出现浅底")
            try expectGreaterThanOrEqual(pressed, hovered)
            try expectGreaterThanOrEqual(selected, hovered)
            try expectEqual(BarOverlayVisualStyle.chipBorderOpacity(.normal), 0,
                            accuracy: 0.001, "默认无边框")
            try expectGreaterThan(BarOverlayVisualStyle.chipBorderOpacity(.selected), 0,
                                  "选中才有细边框")
        }

        suite.test("expansion rows use subtle white emphasis with selected on top") {
            let none = BarOverlayVisualStyle.rowFillOpacity(.none)
            let hover = BarOverlayVisualStyle.rowFillOpacity(.hover)
            let selected = BarOverlayVisualStyle.rowFillOpacity(.selected)
            try expectEqual(none, 0, accuracy: 0.001)
            try expectGreaterThan(hover, none, "hover 有浅底")
            try expectGreaterThan(selected, hover, "选中比 hover 更明显")
        }

        suite.test("expansion selection is at least twice hover with border and indicator") {
            let hover = BarRowSelectionStyle.hoverFillOpacity
            let selected = BarRowSelectionStyle.selectedFillOpacity
            try expectGreaterThanOrEqual(selected, hover * 2, "选中至少是 hover 的两倍")
            try expectEqual(BarRowSelectionStyle.borderWidth, 1, accuracy: 0.001, "1pt 描边")
            try expectGreaterThan(BarRowSelectionStyle.indicatorWidth, 0, "左侧指示条")
            try expectGreaterThanOrEqual(BarRowSelectionStyle.indicatorHeight, 16)
            try expectEqual(BarOverlayVisualStyle.rowFillOpacity(.hover), hover, accuracy: 0.001)
            try expectEqual(BarOverlayVisualStyle.rowFillOpacity(.selected), selected, accuracy: 0.001)
        }

        suite.test("all controls share a 6pt corner radius") {
            try expectEqual(OverlayControlMetrics.cornerRadius, 6, accuracy: 0.001)
            try expectEqual(OverlayChipStyle.cornerRadius, OverlayControlMetrics.cornerRadius,
                            accuracy: 0.001, "chip")
            try expectEqual(OverlayFocusRing.cornerRadius, OverlayControlMetrics.cornerRadius,
                            accuracy: 0.001, "焦点环")
        }

        suite.test("status, folder and highlight colors live in tokens") {
            try expectEqual(BarOverlayVisualStyle.statusDotColor,
                            OverlayRGB(red: 0.36, green: 0.78, blue: 0.46))
            let light = BarOverlayVisualStyle.folderIconColor(ink: .light)
            let dark = BarOverlayVisualStyle.folderIconColor(ink: .dark)
            try expect(light != dark, "浅色/深色外观的文件夹色不同")
            try expect(BarOverlayVisualStyle.highlightColor(ink: .light)
                        != BarOverlayVisualStyle.highlightColor(ink: .dark),
                       "匹配高亮色也按墨色反转")
        }

        suite.test("section titles are sentence case in both languages") {
            try expectEqual(BarOverlayVisualStyle.sectionTitle(.recent, language: .zhHans), "最近访问")
            try expectEqual(BarOverlayVisualStyle.sectionTitle(.favorites, language: .zhHans), "收藏")
            try expectEqual(BarOverlayVisualStyle.sectionTitle(.recent, language: .en), "Recent",
                            "英文标题不再全大写")
            try expectEqual(BarOverlayVisualStyle.sectionTitle(.folders, language: .en), "Folders")
        }

        suite.test("all section titles share the caption role and stay at or above 11pt") {
            // 分段标题是辅助层级，不能和 13pt 正文抢层级；HIG 下限 11pt。
            try expectEqual(OverlayTypography.sectionTitleSize,
                            OverlayTypography.size(for: .caption),
                            "所有分段标题统一走 caption 角色")
            try expectGreaterThanOrEqual(OverlayTypography.sectionTitleSize,
                                         OverlayTypography.minimumSize,
                                         "caption 不得低于 11pt")
            try expectEqual(BarOverlayVisualStyle.sectionHeaderFontSize,
                            OverlayTypography.sectionTitleSize,
                            "展开面板与侧栏共用同一字号")
            for kind in BarExpansionSectionKind.allCases {
                for language in [AppLanguage.zhHans, .en] {
                    let title = BarOverlayVisualStyle.sectionTitle(kind, language: language)
                    try expect(!title.trimmingCharacters(in: .whitespaces).isEmpty,
                               "\(kind.rawValue) 在 \(language.rawValue) 下必须有标题")
                }
            }
        }

        suite.test("reference metrics are compact and share one radius") {
            try expectEqual(BarOverlayVisualStyle.barCornerRadius, 10, accuracy: 0.001)
            try expectEqual(BarOverlayVisualStyle.panelCornerRadius, 10, accuracy: 0.001)
            try expectGreaterThanOrEqual(BarOverlayVisualStyle.rowHeight, 34, "行高足够舒展")
            try expectLessThanOrEqual(BarOverlayVisualStyle.rowHeight, 40, "但不回到旧版的松散")
            try expectEqual(BarOverlayVisualStyle.sectionHeaderFontSize, 11, accuracy: 0.001)
            try expectGreaterThan(BarOverlayVisualStyle.rowDividerOpacity, 0, "行间有细分隔线")
        }

        suite.test("app badge uses the app initial and falls back to a placeholder") {
            try expectEqual(BarOverlayVisualStyle.appBadgeInitial(name: "OceanGen"), "O")
            try expectEqual(BarOverlayVisualStyle.appBadgeInitial(name: "preview"), "P")
            try expectEqual(BarOverlayVisualStyle.appBadgeInitial(name: ""), "?")
            try expectEqual(BarOverlayVisualStyle.appBadgeInitial(name: nil), "?")
        }
    }
}
