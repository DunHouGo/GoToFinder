# GoToFinder HIG 差距清单

审查日期 2026-11-06，补审 2026-11-08（快速搜索面板）。依据为 Apple Human Interface Guidelines
（本地快照核对日期 2026-10-09）：macOS 的 Typography、Layout、Hit targets、Selection、Menus、Settings、
Accessibility（Increase Contrast / Reduce Motion / VoiceOver）章节。项目自身约束：正文 13pt、辅助文字
11pt、不得再小；可点击目标 ≥ 28pt。

审查对象：`Sources/GoToFinder/OverlayView.swift`、`BarExpansionView.swift`、`OverlayController.swift`、
`QuickSearchController.swift`（快速搜索面板，2026-11-08 补入）、`SettingsView.swift`、
`AppDelegate.swift`（状态栏菜单）、`Sources/GoToFinderKit/BarOverlayVisualStyle.swift`、
`OverlayBarLayout.swift`、`OverlayContextMenu.swift`、`AppChrome.swift`、`BarExpansionLayout.swift`。
截图基线：`artifacts/overlay-bar-bottom.png`、`artifacts/overlay-bar-side.png`、
`artifacts/settings/v2-after-*.png`。

严重度：P0 阻塞可用性 / P1 影响可读性与可达性 / P2 一致性与打磨。

---

## 一、浮层（横栏 / 侧栏 / 二次展开面板）

| 编号 | 条目 | 现状 | HIG 依据 | 改法 | 影响面 | 严重度 |
| --- | --- | --- | --- | --- | --- | --- |
| OV-1 | 字号低于下限 | 侧栏行名 12.5pt、路径 10.5pt、徽章 8pt、段标题 9pt（硬编码）、页脚提示 9pt；横栏 chip 11.5pt、输入框 11.5pt、快捷键提示 10pt、CURRENT 9.5pt、`+N` 10pt | macOS 默认正文档 13pt；11pt 为可读下限，仅装饰性标记可更小 | 新增 `OverlayTypography` 角色映射：正文 13、辅助/徽章/页脚 11；层级改用字重与透明度而非缩小字号 | `OverlayView`、`BarExpansionView`、`BarOverlayVisualStyle`、`OverlayBarLayout` | P1 |
| OV-2 | 点击目标过小 | chip 最小高度 24pt；齿轮 18×18；省略号 16×18；搜索框高 26pt；撤销链接只有文字且 10.5pt | macOS 控件默认 28×28，最小可接受 20×20；项目要求 ≥ 28 | 新增 `OverlayMetrics.minimumHitTarget = 28`；字形不放大，命中框与内边距补到 28 | `OverlayView`、`OverlayBarLayout` | P1 |
| OV-3 | 非激活窗口看起来像 key window | 浮层窗口 `canBecomeKey = false` 恒为非激活，但侧栏选中行用 `accentColor` 填充 + 2.5pt 强调色左条 + 强调色描边 | HIG：非激活窗口的选择态用中性灰，不应用强调色，否则误导焦点归属 | 新增 `OverlayWindowChrome.tokens(isKey:increaseContrast:)`；浮层恒取 `isKey=false`：选中底 0.14、1pt 描边 0.22、左侧指示条改中性色 | `OverlayView` 行背景/描边/指示条、chip 选中边框 | P1 |
| OV-4 | 选中 / hover / pressed 区分不足 | 选中 chip 边框 0.20、hover 底 0.06、选中底 0.11，三者差值很小；行选中与 hover 只差 0.09 | HIG：状态切换必须清晰可辨，且不能只靠颜色 | 选中底 ≥ hover 底 2 倍（0.14 vs 0.06）；选中加 1pt 描边；保留左侧指示条作为非颜色线索 | `BarOverlayVisualStyle`、`OverlayChipStyle` | P1 |
| OV-5 | 未响应 Increase Contrast | `secondaryTextOpacity`、`tertiaryTextOpacity`、`surfaceBorderOpacity`、分隔线全部写死 | Accessibility：开启「增强对比度」时应提高文本与描边对比，不能只依赖提高饱和度 | `OverlaySurfaceStyle.tokens(tone:increaseContrast:)` 提供 `secondaryTextOpacity` / `tertiaryTextOpacity`，`OverlayWindowChrome.tokens(isKey:increaseContrast:)` 提供 `surfaceBorderOpacity` / `dividerOpacity`：开启时次要文字 0.58→0.82（浅色底 0.68→0.86）、描边 0.14→0.32、分隔线 0.10→0.20 | `OverlayView`、`BarExpansionView`、`BarOverlayVisualStyle` | P1 |
| OV-6 | 深色表面写死，不区分外观 | 横栏恒为黑 0.58 + 白 0.06，二次面板黑 0.52 + 白 0.13；浅色外观下仍是深色 HUD | HIG：界面应尊重系统浅色/深色外观；自定义表面需在两套外观下都满足可读性 | 新增 `OverlaySurfaceTone`（dark/light）：深色沿用现状；浅色用浅色玻璃（白 0.70 + 黑 0.10）、文字反转为深色 | `OverlayView` 横栏表面、`BarExpansionView` 面板表面 | P1 |
| OV-7 | 圆角不一致 | 侧栏 12、横栏 10、二次面板 10、窗口宿主层 12 | HIG：同类容器圆角应一致 | 统一表面圆角 10（宿主层跟随），控件圆角 6 | `OverlayView`、`OverlayController`、`BarExpansionLayout` | P2 |
| OV-8 | 焦点环语义缺失 | 键盘 ↑↓ 只改透明度；`selected` chip 边框几乎不可见 | HIG：键盘焦点/选择必须有清晰的环或填充，且与非 key 窗口的选择态区分 | 见 OV-3/OV-4：选择态用中性填充 + 1pt 描边 + 左侧指示条 | 同 OV-3 | P2 |
| OV-9 | 键盘不可达控件 | 齿轮、省略号、撤销按钮、搜索框在非 key 窗口里无法 Tab 到达 | HIG：所有控件应可通过键盘到达，或提供等效快捷键 | 本次不新增快捷键矩阵（会改动键盘接管语义，风险高）；在报告中列为未实现项并给出候选方案（⌘, 打开设置） | — | P2（未实现） |

## 二、设置页

| 编号 | 条目 | 现状 | HIG 依据 | 改法 | 影响面 | 严重度 |
| --- | --- | --- | --- | --- | --- | --- |
| ST-1 | 分组卡片多一圈描边 | `SettingsCard` 用 `controlBackgroundColor` + `Color.primary.opacity(0.08)` 描边 + 圆角 8 | macOS Settings 的分组卡片是无边框的圆角块，靠底色与间距分组 | 去掉描边，圆角改 10；分组间用 10pt 间距 | `SettingsView.SettingsCard` | P2 |
| ST-2 | 自造底栏 | 页面底部固定 `Divider()` + `footerNote`，即使无提示也占位 | Settings 窗口惯例没有底栏；空白装饰会削弱窗口边界 | 移除 `Divider`；`footerNote` 只在有提示时出现，改为卡片下方的一行 caption | `SettingsView` body | P2 |
| ST-3 | 按钮层级不明确 | 权限页「请求权限 / 打开系统设置」同为 `.small`；内存页三个「清除」没有 destructive role | HIG：每个视图只有一个主操作；破坏性操作应有明确语义 | 未授权时「请求权限」用 `.borderedProminent` 主按钮，其余次按钮；三个「清除」加 `role: .destructive` | `SettingsView` 权限页 / 内存页 | P1 |
| ST-4 | 标签对齐 | 权限页固定 210pt 标题列，其它页标签随内容宽度浮动 | HIG：同一分组内标签应左对齐到同一列 | 保持现状（不同页独立分组，无跨页对比）；报告说明判断依据 | — | P3（不改） |
| ST-5 | 行高与留白 | 行高 29pt、卡片内边距 3pt、页面内边距 16/10/8 | HIG：macOS 表单行高 28–32pt 属正常区间 | 保持行高 29；仅调整卡片圆角与分组间距 | 同 ST-1 | P3 |

## 三、菜单栏菜单与右键菜单

| 编号 | 条目 | 现状 | HIG 依据 | 改法 | 影响面 | 严重度 |
| --- | --- | --- | --- | --- | --- | --- |
| MN-1 | 菜单顺序与分隔线错误 | 状态栏菜单为：设置 / 打开日志 / 清理面板 / 退出 / 版本 / 热键状态 / 分隔线 / 测试对话框 / 诊断。退出不在末尾，诊断类项排在退出之后 | HIG：命令按功能分组、用分隔线隔开；退出固定在最末 | 改为：设置 / 打开日志 / 清理面板 ｜ 测试对话框 / 诊断 ｜ 版本 / 热键状态 / 退出；分隔线由 Kit 数据生成 | `AppChrome`、`AppDelegate.installStatusItem`、`AppChromeTests` | P1 |
| MN-2 | 设置没有标准快捷键 | 「设置…」无 ⌘, | HIG：设置窗口的通用快捷键是 ⌘, | `AppMenuAction.openSettings` 携带 `,` + command；AppDelegate 写进 `keyEquivalent` | `AppChrome`、`AppDelegate` | P1 |
| MN-3 | 右键菜单无分组 | 行右键为：Pin / Set as default / Remove from list / Copy / Reveal / Settings，一路平铺 | HIG：移除类与跳转类操作应分组；设置类固定在末尾并分隔 | `OverlayContextMenu` 输出分组（`[动作]` 数组），组间插入分隔线；横栏「…」菜单同源 | `OverlayContextMenu`、`OverlayView`、`OverlayController` | P1 |
| MN-4 | 菜单项语言残留 | `Pin as favorite` / `Unpin` / `Set as default for <App>` 固定英文 | 用户要求：按钮、菜单、提示语跟随所选语言（行内 label 可保留英文） | 新增 L10n 键（中英）；`OverlayContextAction.title(language:)` 全部走本地化 | `OverlayContextMenu`、`Localization` | P1 |
| MN-5 | 图标冗余 | `+N` 溢出菜单每项都塞一个图标，同一分组里图标重复且无信息增量 | HIG：菜单图标应克制，只在能加速识别时使用 | 溢出菜单去掉图标，保留 `toolTip` 路径 | `OverlayController.showOverflowMenu` | P2 |

## 四、无障碍

| 编号 | 条目 | 现状 | HIG 依据 | 改法 | 影响面 | 严重度 |
| --- | --- | --- | --- | --- | --- | --- |
| AX-1 | 横栏控件无 label | chip、齿轮、省略号、输入区只有 `.help`，没有 `accessibilityLabel` / `accessibilityValue` | HIG：VoiceOver 需要可朗读的名称与值；tooltip 不等于 label | 逐个补 `.accessibilityElement(children: .ignore)` + label/value（含「当前目录」「路径」） | `OverlayView` | P1 |
| AX-2 | 二次面板行无 label | `BarExpansionView` 行只有文本节点 | 同上 | 行合并为一个元素，label = 名称，value = 类型/路径 | `BarExpansionView` | P1 |
| AX-3 | Reduce Motion 未降级 | 展开面板淡入、hover 淡出、chip 动画固定时长 | Accessibility：开启「减弱动态效果」时应取消非必要动画 | 新增 `OverlayMotion.duration(_:reduceMotion:)`，Reduce Motion 时返回 0 | `OverlayView`、`BarExpansionView`、`OverlayController` | P1 |
| AX-4 | 字号硬编码过小 | 见 OV-1（8pt / 9pt / 9.5pt / 10pt） | HIG：不要硬编码小于可读下限的字号 | 由 OV-1 一并解决 | 同 OV-1 | P1 |

## 四·补、快速搜索面板（2026-11-08 补审）

该面板此前不在审查对象里，导致 OV-1 / AX-4 的“字号已修”结论没有覆盖它。

| 编号 | 条目 | 现状（补审前） | HIG 依据 | 改法 | 影响面 | 严重度 |
| --- | --- | --- | --- | --- | --- | --- |
| QS-1 | 字号绕过下限 | 输入框 15、行名 12.5、路径 10.5、空态标题 12、作用域 10.5、底栏 9.5、结果数 9、徽章 8、索引提示 10（全部硬编码） | 正文档 13pt、辅助文字下限 11pt | 新增 `QuickSearchTypography` 角色映射到 `OverlayTypography`：正文 13、辅助/徽章/底栏 11；`QuickSearchHIGTests` 守住 11pt 下限 | `QuickSearchController` | P1 |
| QS-2 | 结果行无 VoiceOver 描述 | 行只有文本节点，读不出“来源”和“已选中” | Accessibility：每个可选项要有名称、值、选中 trait | 行合并为一个元素：label = `QuickSearchAccessibility.rowLabel`（名称 + 收藏/最近/此 App/Finder 当前目录/App），value = 路径，选中时加 `.isSelected`；底栏合并读“按键提示 + 结果数”，空态合并朗读 | `QuickSearchController`、`QuickSearchHIG.swift` | P1 |
| QS-3 | 例外说明 | 搜索图标 14pt、空态图标 20pt、行图标 15pt | 11pt 下限针对文本；SF Symbol 图形不适用 | 保持图形尺寸，文本全部走 QS-1 的角色映射；本行即例外记录，不再留硬编码文本字号 | `QuickSearchController` | — |

快速搜索面板没有分组标题（结果是单一平铺列表，来源由徽章和 VoiceOver label 表达），
所以本次没有“分组标题无障碍”条目。

## 五、文案

| 编号 | 条目 | 现状 | HIG 依据 | 改法 | 影响面 | 严重度 |
| --- | --- | --- | --- | --- | --- | --- |
| TX-1 | 侧栏段标题硬编码英文大写 | `listView` 里 `"FINDER SIDEBAR"` / `"FAVORITES"` / `"THIS APP"` / `"RECENT"` / `"RESULTS"` 写死，且 `.tracking(1.1)` 全大写 | 文案应跟随 App 语言；段标题不是行内 label | 改用 `BarOverlayVisualStyle.sectionTitle`，新增 `overlaySectionFinderSidebar` / `overlaySectionResults` 键，句式大小写 | `OverlayView`、`Localization` | P1 |
| TX-2 | 徽章英文 | `PINNED` / `APP` / `RECENT` / `FINDER` / `MISSING` 为行内 label | 用户既定：行内 label 保留英文 | 保持；只把字号提到 11pt | `OverlayView` | — |
| TX-3 | 术语不一致 | 同一概念在设置页叫「浮层」，菜单里叫「浮层」，文档叫「横栏」；「清理遗留面板」与「诊断」并列 | 术语应统一，同一对象只有一个名字 | 统一用户可见文案为「浮层」；「横栏/侧栏/二次面板」只出现在内部文档与代码注释 | `Localization` | P2 |

---

## 本次不改变的行为（红线）

单击/双击跳转语义、齿轮优先于行命中、`OverlayChromeHitTesting` 的命中优先级、z 序跟随面板、
`.side` 形态保留、数值输入非法值回退（`NumericInput`）、`SettingsChangePlan` 接线、
跳转成功判定 `panelDirAfter == target`。

## 验证计划

1. 纯逻辑（字号映射、命中下限、外观/对比度 token、Reduce Motion 降级、菜单分组）放 `GoToFinderKit`，先写失败用例。
2. 每个受影响界面出改前/改后真实窗口截图；dark mode 至少覆盖浮层 + 设置页。
3. `./Scripts/check.sh` 全绿；`--bench-panels --iterations 20` p50 ≤ 75ms、p95 ≤ 110ms。
4. `build_app.sh --skip-dmg` + `install.sh`，md5 一致，不触碰 TCC。
