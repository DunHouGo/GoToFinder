import Foundation
import GoToFinderKit
/// 设置页视觉规范的单源令牌：字号角色不低于 11pt 下限，控件列宽、行高、卡片圆角、
/// 分隔线缩进与卡片内边距全部来自同一个 SettingsMetrics/SettingsTypography。
enum SettingsStyleTokensTests {
    static func register(_ suite: TestSuite) {
        suite.test("typography roles never drop below the HIG floor") {
            for role in SettingsTextRole.allCases {
                let size = SettingsTypography.size(for: role)
                try expectGreaterThanOrEqual(size, OverlayTypography.minimumSize,
                                              "\(role.rawValue) 字号不得低于 11pt 下限")
            }
            try expectEqual(SettingsTypography.size(for: .rowLabel), OverlayTypography.bodySize,
                            "行标签与浮层正文同层级（13pt）")
            try expectEqual(SettingsTypography.size(for: .sectionHeader),
                            SettingsTypography.headerSize, "段标题走 headerSize")
        }
        suite.test("metrics stay in HIG-sane ranges and stay mutually aligned") {
            try expectLessThanOrEqual(SettingsMetrics.cardCornerRadius, 14,
                                      "卡片圆角不得超过 14pt，保持与系统分组表单同量级")
            try expectGreaterThanOrEqual(SettingsMetrics.cardCornerRadius,
                                          OverlayControlMetrics.cornerRadius,
                                          "卡片圆角必须大于控件圆角，形成层级")
            try expectGreaterThanOrEqual(SettingsMetrics.rowHeight, 28, "行高不得小于默认控件高度")
            try expectGreaterThanOrEqual(SettingsMetrics.controlWidth, 150,
                                          "统一控件列宽必须覆盖最长的下拉内容")
            try expectLessThanOrEqual(SettingsMetrics.controlWidth, 220,
                                      "统一控件列宽不得挤压标签列")
            try expectEqual(SettingsMetrics.dividerInset, SettingsMetrics.cardPadding,
                            "分隔线缩进必须等于卡片内边距，才与行文字左缘对齐")
            try expectEqual(SettingsMetrics.controlCornerRadius, OverlayControlMetrics.cornerRadius,
                            "设置页输入/徽章圆角复用浮层控件圆角，跨表面一致")
            try expectGreaterThanOrEqual(SettingsMetrics.rowSpacing, 6,
                                          "行内标签与控件的间距不得为负或过窄")
        }
        suite.test("slider row labels fit the longest English copy") {
            for key in [L10nKey.overlayOpacity, .freshnessLabel] {
                let text = L10n.t(key, language: .en)
                try expectLessThanOrEqual(
                    OverlayTextBudget.estimatedWidth(text, fontSize: SettingsTypography.rowLabelSize),
                    SettingsMetrics.sliderLabelWidth, "\(text) 会被截断")
            }
        }
        suite.test("settings window stays narrow and sheets never exceed it") {
            try expectLessThanOrEqual(SettingsMetrics.windowWidth, 500,
                                      "设置窗口不得超过 500pt")
            try expectGreaterThanOrEqual(SettingsMetrics.windowWidth, 460,
                                          "窄于 460pt 时英文热键行会截断")
            try expectLessThanOrEqual(SettingsMetrics.sheetWidth, SettingsMetrics.windowWidth,
                                      "弹出的管理面板不得比设置窗口宽")
        }
    }
}

/// 快速搜索面板的表面度量：面板尺寸/圆角、头部与页脚内边距、行距、空态图标，
/// 全部来自 QuickSearchMetrics，禁止视图层散写字面量。
enum QuickSearchSurfaceMetricsTests {
    static func register(_ suite: TestSuite) {
        suite.test("panel chrome tokens stay in sane ranges") {
            try expectGreaterThanOrEqual(QuickSearchMetrics.panelWidth, 480,
                                         "面板宽度不得窄于结果行路径的可读宽度")
            try expectLessThanOrEqual(QuickSearchMetrics.panelWidth, 640,
                                      "全局唤起面板不得超过 640pt，保持 HUD 体量")
            try expectGreaterThanOrEqual(QuickSearchMetrics.panelHeight, 360)
            try expectLessThanOrEqual(QuickSearchMetrics.panelHeight, 480)
            try expectGreaterThan(QuickSearchMetrics.panelCornerRadius,
                                  OverlayControlMetrics.cornerRadius,
                                  "面板圆角必须大于行内控件圆角，形成表面层级")
            try expectLessThanOrEqual(QuickSearchMetrics.panelCornerRadius, 16)
        }
        suite.test("content spacing tokens keep rows readable and clickable") {
            try expectLessThanOrEqual(QuickSearchMetrics.listRowSpacing, 4,
                                      "结果行间距保持紧凑，不把 36pt 行高撑破")
            try expectGreaterThanOrEqual(ResultRowLayout.rowVerticalPadding, 4,
                                         "行内上下内边距保证命中区不小于控件下限")
            try expectGreaterThanOrEqual(QuickSearchMetrics.emptyIconSize, 18,
                                         "空态图标不小于正文层级")
            try expectGreaterThanOrEqual(QuickSearchMetrics.searchIconSize, 12)
            for padding in [QuickSearchMetrics.headerHorizontalPadding,
                            QuickSearchMetrics.headerVerticalPadding,
                            QuickSearchMetrics.footerHorizontalPadding,
                            QuickSearchMetrics.footerVerticalPadding] {
                try expectGreaterThanOrEqual(padding, 6, "表面内边距不得为负或过窄")
                try expectLessThanOrEqual(padding, 20, "表面内边距不得超过 20pt")
            }
        }
    }
}
