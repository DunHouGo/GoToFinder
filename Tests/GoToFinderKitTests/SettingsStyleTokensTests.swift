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
    }
}
