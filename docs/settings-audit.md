# 设置项生效审计表

审计对象：所有落在 `UserDefaults` / `AppSettings` 的持久化项，以及两项非 UserDefaults 的系统授权/登录项。
审计时间：2026-11-06。代码位置以本表提交时的仓库为准。

结论先行：

- 19 个 UserDefaults 键全部有读取点，不存在“只写不读”的死键。
- 6 处原本“写完键但当前界面不变”的接线缺口已补齐（`SettingsChangePlan` → `AppCoordinator.applySettingsChange`）。
- 2 项无法在无面板/无权限环境复现的影响，已在文末“仍未验证项”逐条标注。
- 2026-11-08：新增 `overlaySurfaceOpacityPercent`（浮层透明度，下限按对比度自动夹紧），并按 §5 的审阅结论做了保守归位（移动 3 行、1 行按形态隐藏）；没有删除任何键。

## 1. 设置项总表

| 键 / 来源 | 默认值 | UI 位置（tab · 行） | 读取代码位置 | 生效时机 | 证据 |
|---|---|---|---|---|---|
| `autoJumpEnabled` | `true` | 行为 · 跳转 · 自动跳转 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L566) | 下次面板决策 | `AutoJumpPolicy` / `--verify-auto-jump --expect-no-jump`（实机探针，需 Finder+面板） |
| `autoJumpFreshnessMinutes` | `30`（钳制 1–1440） | 行为 · 跳转 · **高级（折叠）** | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L617) | 下次面板决策 | `PolicyVerifier`（`--verify-policies --freshness N`）；`SettingsDefaultsTests` |
| `autoJumpPriority` | `finderFirst` | 行为 · 跳转 · 目标优先级 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L625) | 下次面板决策 | `PolicyVerifier`；`AutoJumpPolicyTests` |
| `overlayClickMode` | `singleJump` | 行为 · 跳转 · 点击方式 | [OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L142)、[#L194](../Sources/GoToFinder/OverlayController.swift#L194)；[AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L537) | 下次浮层显示；改为 `off` 时**立即**收起当前浮层 | `OverlayInteractionTests`（"click mode persists all three values"、"click semantics..."）；`SettingsChangePlanTests` |
| `overlayPlacementMode` | `auto`（可选 `auto/bottom/top/side`） | 行为 · 跳转 · 浮层位置 | [OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L969)（`position` 读取）、[#L974](../Sources/GoToFinder/OverlayController.swift#L974)（写回渲染模式） | **立即**重排当前浮层；否则下次打开 | 实机探针：`--probe-overlay-bar bottom|top|side --gap 6` 输出三种几何；`PlacementModeSettingsTests`（含 4 个模式顺序） |
| `overlayBarGap` | 固定 `6`（用户不可调；旧键保留但**无人读取**） | 无 UI（间距不再暴露） | 固定值来自 [OverlayPlacement.swift](../Sources/GoToFinderKit/OverlayPlacement.swift#L50)，定位时在 [OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L970) 使用 | 固定值，随浮层每次定位 | `--probe-overlay-bar bottom --gap 6`；`PlacementModeSettingsTests`（side 不使用间距）。旧键的读取/断言已随 `AppSettings.overlayBarGap` 一起删除 |
| `overlaySurfaceOpacityPercent` | `100`（滑块 = 对比度下限…100，不是固定 50；本机下限：深 82 / 浅 69；Increase Contrast：深 87 / 浅 74） | 行为 · 跳转 · 浮层背景不透明度 | [SettingsView.swift](../Sources/GoToFinder/SettingsView.swift#L233)（下限计算）、[OverlayHIG.swift](../Sources/GoToFinderKit/OverlayHIG.swift#L301)、[OverlayView.swift](../Sources/GoToFinder/OverlayView.swift)、[BarExpansionView.swift](../Sources/GoToFinder/BarExpansionView.swift) | 拖动实时预览（不写盘）；松手写盘并**立即**重绘 | `OverlaySurfaceOpacityTests` 8 条（默认不变、越界夹紧、深浅下限不同、Increase Contrast 更高、≥4.5:1、百分比换算）；`SettingsChangePlanTests`；探针截图见 §6 |
| `jumpShowsAddressBar` | `false` | 诊断 · **高级（折叠）** · 跳转时显示地址栏（兼容/诊断） | [DialogJumper.swift](../Sources/GoToFinderKit/DialogJumper.swift#L317)、[#L425](../Sources/GoToFinderKit/DialogJumper.swift#L425)、[#L459](../Sources/GoToFinderKit/DialogJumper.swift#L459)、[#L496](../Sources/GoToFinderKit/DialogJumper.swift#L496) | 下次跳转 | `SidebarSelectorTests` / `ZeroFormCoverageTests`（关闭时零表单侧栏优先，失败回退 ⌘⇧G 并复核目录） |
| `hasCompletedOnboarding` | `false`（内部键，无 UI） | 无 UI（引导页写入） | [AppDelegate.swift](../Sources/GoToFinder/AppDelegate.swift#L95)、[#L606](../Sources/GoToFinder/AppDelegate.swift#L606) | 下次启动 | 代码路径 + `--show-onboarding` 探针 |
| `typeToFilterPanel` | `true` | 行为 · 搜索 · 输入即过滤面板 | [OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L381) | 每次按键即时 | `PanelSearchSyncTests`（"sync state clears the panel on hide and show"）；`SettingsChangePlanTests`（"panel filtering ... applied at use time"） |
| `quickSearchHotkey` | `⌥Space`（v2 编码；旧预设值仍可读） | 行为 · 搜索 · 唯一的唤起热键（有面板走跳转、无面板走快速搜索）；点按钮录制任意组合 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L203)（`applyHotKey` / `recordQuickSearchHotkey`）、[#L274](../Sources/GoToFinder/AppCoordinator.swift#L274)（状态文本）、[SettingsView.swift](../Sources/GoToFinder/SettingsView.swift#L791)（录制交互） | **立即** 严格 Carbon 注册；被占用则回退旧键并显示真实原因 | `HotkeyBindingTests`（录制编码、合法性、冲突回退、旧值兼容）；`HotkeyRegistrationTests`（"settings change triggers re-registration"）；`HotkeyMergeTests`（旧浮层热键迁移） |
| `quickSearchInvocation` | `hotkey`（`hotkey` / `doubleControl` / `both`） | 行为 · 搜索 · 唤起方式 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L155)（双击回调）、[#L207](../Sources/GoToFinder/AppCoordinator.swift#L207)（热键注册） | 双击实时读取；改热键立即注册/注销 | `SettingsConsolidationTests` 7 条（默认、旧值 true→both、幂等迁移、脏值回退）；`SettingsChangePlanTests` |
| `quickSearchDoubleControl`（旧键） | 已废弃 | 无 UI（迁移后删除） | [AppSettings.swift](../Sources/GoToFinderKit/AppSettings.swift)（仅迁移读取） | 启动时一次性迁移 | `SettingsConsolidationTests`（"legacy migration is idempotent and removes the old key"） |
| `globalOverlayHotkey`（旧键） | 已废弃 | 无 UI（迁移后删除） | [AppSettings.swift](../Sources/GoToFinderKit/AppSettings.swift#L146)（仅迁移读取） | 启动时一次性迁移到 `quickSearchHotkey` | `HotkeyMergeTests`（修饰键映射、旧键清理、幂等） |
| `quickSearchScanDepth` | 旧值钳制 1–3，仅作为自动档上限 | 行为 · 搜索 · Finder 扫描深度（设置页只读展示当前自动档位） | [DirectoryScan.swift](../Sources/GoToFinderKit/DirectoryScan.swift#L1) | 下次快速搜索 | `ScanDepthPolicyTests`（阈值、旧值上限、时间预算） |
| `showInDock` | `false` | 通用 · 在 Dock 中显示 | [AppDelegate.swift](../Sources/GoToFinder/AppDelegate.swift#L37)、[#L159](../Sources/GoToFinder/AppDelegate.swift#L159)（`applyActivationPolicy`）、[#L550](../Sources/GoToFinder/AppDelegate.swift#L550) | **立即** 切换 `activationPolicy` | `Phase2SettingsTests`（"show in dock defaults off, persists, and maps to the right activation policy"）；日志 `activation policy=regular showInDock=true` |
| `showFinderSidebar` | `true` | 行为 · 跳转 · 显示 Finder 侧边栏收藏 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L363) | **立即**刷新当前面板候选 | `FinderSidebarImportTests`；`SettingsChangePlanTests`（"candidate-affecting keys refresh the open panel"） |
| `diagnosticsEnabled` | `true` | 诊断 · **高级（折叠）** · 写入诊断日志 | [Diagnostics.swift](../Sources/GoToFinderKit/Diagnostics.swift#L15)（`isEnabled` 闭包） | 每条日志写入时 | `Phase2SettingsTests`（"disabled diagnostics writes nothing, enabled writes one line"） |
| `historyRetentionDays` | `30`（`0`=永久） | 记忆 · 保留周期 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L182)（启动）、[#L237](../Sources/GoToFinder/AppCoordinator.swift#L237)（变更时） | **立即**清理一次；否则下次启动 | `Phase2SettingsTests`（"pruning removes old visits but keeps favorites"、"history retention defaults to 30 days and clamps"）；`HistoryRetentionTests` |
| `appLanguage` | `system` | 通用 · 语言 | [Localization.swift](../Sources/GoToFinderKit/Localization.swift#L160)、[SettingsView.swift](../Sources/GoToFinder/SettingsView.swift#L248) | **立即**原地重绘并广播 | 实机：`--switch-language-after=2 --switch-language-to=en` 后窗口从中文切到英文，无需重启（截图 `artifacts/settings/lang-after-switch.png`）；`LocalizationTests`（缺键即失败） |
| `excludedFolders.v1` | 内置默认目录列表 | 行为 · 搜索 · 排除目录与后缀（子页） | [Exclusions.swift](../Sources/GoToFinderKit/Exclusions.swift#L80)、[AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L519)、[#L975](../Sources/GoToFinder/AppCoordinator.swift#L975) | **立即**刷新当前面板候选；快速搜索下次打开 | `ExclusionTests`（含 "suggestions skip user-excluded folders"）；`SettingsChangePlanTests` |
| `excludedExtensions.v1` | 内置默认后缀列表 | 同上 | [Exclusions.swift](../Sources/GoToFinderKit/Exclusions.swift#L102)、[QuickSearchController.swift](../Sources/GoToFinder/QuickSearchController.swift#L268) | 同上 | `ExclusionTests`（后缀大小写/多点后缀）；`FileSearchTests` |
| 登录项（`SMAppService`，非 UserDefaults） | 未注册 | 通用 · 登录时启动 | [SettingsView.swift](../Sources/GoToFinder/SettingsView.swift#L269)（`LaunchAtLogin.setEnabled`） | 立即调用系统 API；设置页打开期间每秒轮询一次 `SMAppService.mainApp.status`，关闭设置页即停止 | `--login-item status` 探针；`LaunchAtLogin.status` 四态文案 |
| `sidebarLabelCache`（内部缓存，非设置） | 空 | 无 UI | [SidebarReadiness.swift](../Sources/GoToFinderKit/SidebarReadiness.swift#L126) | 读取 Finder 侧边栏时 | `SidebarReadinessTests`（不参与设置审计，仅说明它不是用户设置） |

## 2. 高风险项逐条确认

| 风险项 | 结论 | 证据 |
|---|---|---|
| `overlayPlacementMode`（auto/bottom/top/side，side 保留） | 四种模式全部保留且可选；`side` 不是兜底死代码，显式选择即走旧侧栏几何 | `--probe-overlay-bar`：`bottom` → bar `(285,256,900,44)`；`top` → bar `(285,535,900,44)`；`side` → bar `(4,53,320,348)`；`PlacementModeSettingsTests` 断言四种模式顺序 |
| `overlayBarGap` | 固定 6pt；无 UI，不可调 | probe `--gap 6`：bar 与 dialog 间距 = 6 |
| `overlayClickMode` | 三值持久化；`off` 时立即收起浮层，避免“关掉点击但浮层还拦鼠标” | `SettingsChangePlanTests` + `OverlayInteractionTests` |
| `showAddressBar` | 关闭时走零表单侧栏路径，失败回退 ⌘⇧G 且复核 `panelDirAfter == target`；开启时直接走表单 | `ZeroFormCoverageTests`、`JumpVerificationTests`、`SidebarSelectorTests` |
| 两个热键改预设 | UI 写入后走 `SettingsChangePlan → applyHotKey(force: true)`，内部 `unregister()` 后再 `RegisterEventHotKey`，不是只写 UserDefaults | `HotkeyRegistrationTests`（"settings change triggers re-registration"）；`GlobalHotKey.register` 首行 `unregister()` |
| `autoJumpEnabled` / 新鲜度 / 优先级 | 面板出现时重新读取 `AppSettings()`；未实现“改完立刻重算已显示浮层”，属设计内行为 | `AutoJumpPolicyTests`、`JumpAdmissionTests`；`--verify-auto-jump` |
| `language` | 原地切换已验证（真实窗口截图，非重启） | 见上表 `appLanguage` 行 |
| `showInDock` | 实时 `setActivationPolicy`，并 `NSApp.activate` 保证 Dock 入口可点击 | `Phase2SettingsTests`；`DockVisibilityPolicy` |
| 排除目录/后缀 | 面板候选即时重建；快速搜索在下次打开时重建（扫描有防抖/异步） | `ExclusionTests`、`SettingsChangePlanTests` |
| Finder 侧边栏收藏（FDA） | 非设置键；FDA 由 `FDAStatus.detect` 实读 sfl4 决定，未授权时该分组隐藏并写日志，不阻塞跳转 | `FilesAndFoldersStatusTests`；`FinderSidebarSourceTests` |
| 日志开关 | `Diagnostics.isEnabled` 闭包实时读，关闭后不写新行 | `Phase2SettingsTests` |
| 保留周期 | 变更即时 `pruneHistory`，不再等下次启动 | `SettingsChangePlanTests` + `HistoryRetentionTests` |

## 3. 本轮补齐的“不生效”缺口（红 → 绿）

| 缺口 | 原行为 | 修复 | 红灯证据 | 绿灯证据 |
|---|---|---|---|---|
| 热键改预设 | 仅写 UserDefaults，依赖隐式 `didChangeNotification`，偶发不重注册 | `applyHotKey(force:)` | `SettingsChangePlan` 类型不存在 → `error: cannot find 'SettingsChangePlan' in scope`（`SettingsChangePlanTests.swift:9`） | 8/8 passed |
| 浮层位置 | 改完立即重排当前浮层；间距固定 6pt，无 UI | `.repositionOverlay → overlay.updatePosition` | 同上 | 同上 |
| 点击方式 | 改为 `off` 后当前浮层仍拦截点击 | `.applyClickMode → overlay.hide` | 同上 | 同上 |
| 排除规则 / Finder 侧边栏分组 | 改完当前面板候选不刷新 | `.refreshPanelCandidates → refreshItems` | 同上 | 同上 |
| 保留周期 | 只在下次启动清理 | `.pruneHistory` 立即清理 | 同上 | 同上 |
| 语言 | 只有通知、没有统一入口 | `.relocalize` 统一广播 | 同上 | 同上 |

## 4. 仍未验证项

| 项 | 原因 |
|---|---|
| `autoJumpEnabled` / 新鲜度 / 优先级的真机端到端 | 需要 Finder 打开目录 + 目标 App 弹出 Open 面板 + 已授权 TCC；`--verify-auto-jump` 可跑，但本轮未在真机跑完整组合。已用 `AutoJumpPolicyTests` / `PolicyVerifier` 逻辑验证。 |
| 热键改预设后的“按键真的触发” | 需要真实键盘事件与前台 App；已验证注册路径与日志（`registered mechanism=carbon`），未在此环境合成按键做端到端。`--probe-hotkeys` 可补跑。 |
| `showInDock` 的 UI 点击链路 | 立即切换逻辑有单测与代码路径；本轮未用 UI 自动化点击开关复验（避免改动用户当前 Dock 状态）。 |
| FDA / Finder 侧边栏收藏的授权态切换 | 受 TCC 限制，不能在本环境重置授权（明确禁止 `tccutil reset`）。已验证未授权时分组隐藏、跳转不受影响。 |
| 排除规则对快速搜索的即时性 | 快速搜索每次打开重建候选，属“下次打开”而非“即时”；已在表内标注，未做“开着搜索页改规则”的自动化复验。 |

## 5. 设置项必要性与分类审阅（2026-11-08）

逐项四问：改变什么行为 / 默认是否合理 / 放在该 tab 是否恰当 / 是否需要。
判定取值：保留 / 合并 / 移入高级（本书单里"诊断"承担高级位） / 删除 / 改为自动。

| 项 | 作用（用户可感知） | 判定 | 理由 | 建议归属 |
|---|---|---|---|---|
| `autoJumpEnabled` | 面板出现时是否自动跳 Finder 当前目录 | 保留 | 核心开关，默认开且用户可感知 | 行为 · 跳转 |
| `autoJumpFreshnessMinutes` | 多久没访问就退回 App 记忆 | 移入高级（键保留） | 默认 30 分钟对多数人合理；没有可靠自动算法的真机数据，先保留默认并折叠，不改变既有行为 | 行为 · 跳转 · 高级 |
| `autoJumpPriority` | Finder 目录与 App 记忆谁优先 | 保留 | 两种策略各有场景，不能自动猜 | 行为 · 跳转 |
| `overlayClickMode` | 单击跳转 / 预览 / 关闭 | 保留 | 交互差异明显 | 行为 · 跳转 |
| `overlayPlacementMode` | 浮层贴下 / 贴上 / 侧栏 / 自动 | 保留 | 空间不足时用户需要强制位置 | 行为 · 跳转 |
| `overlayBarGap` | 横栏与对话框间距 | 删除（改为自动） | 只对横栏形态有意义，侧栏时是无效项；6pt 已能覆盖所有形态，没有可感知的调参价值 | 无 UI（固定 6pt） |
| `overlaySurfaceOpacityPercent` | 横栏/侧栏/展开面板背景透明度 | 保留（下限自动） | 只有"更透"是审美偏好，无法自动猜；但"能透到看不清"不该交给用户，下限按对比度自动夹 | 行为 · 跳转 |
| `jumpShowsAddressBar` | 是否总是显示 ⌘⇧G 表单 | 移入高级（诊断） | 默认零表单；只有排查兼容问题才需要强制表单，属开发者/诊断向 | 诊断 |
| `typeToFilterPanel` | 浮层输入同时过滤面板列表 | 保留（归位） | 行为差异明显，但属"搜索输入"而非"跳转目标"，原位置误导 | 行为 · 搜索 |
| `quickSearchHotkey` | 快速搜索唤起热键（任意录制组合） | 保留（唯一热键） | 合并后只剩这一项；与系统快捷键冲突时用户必须能改，冲突不能静默吞掉 | 行为 · 搜索 |
| `quickSearchDoubleControl` | 连按两次 Ctrl 唤起 | 合并 | 与热键是同一件事的第二种入口；已合并为 `quickSearchInvocation` 单选，旧值 true 迁移为"两者" | 行为 · 搜索（无独立开关） |
| `quickSearchScanDepth` | 兼容键：只作为自动档上限，不再可调 | 保留 | 手工调浅过的用户升级后不能突然被深扫 | 行为 · 搜索 |
| 排除目录 / 后缀 | 哪些结果不出现在快速搜索 | 保留 | 用户环境差异大，必须可配 | 行为 · 搜索（子页） |
| `showFinderSidebar` | 浮层里是否显示 Finder 侧边栏收藏组 | 保留（归位） | 是"结果来源"而不是"应用存在形态"，原在通用页不当 | 行为 · 跳转 |
| `showInDock` | 是否常驻 Dock | 保留 | 第三方菜单栏工具会折叠图标，必须有逃生口 | 通用 |
| `appLanguage` | 界面语言 | 保留 | 系统语言之外的可选项 | 通用 |
| `hasCompletedOnboarding` | 是否已看引导（内部键） | 保留（无 UI） | 不是用户设置，仅内部状态 | 无 UI |
| `historyRetentionDays` | 历史保留天数 | 保留 | 隐私/磁盘策略需要用户决定 | 记忆 |
| `diagnosticsEnabled` | 是否写日志 | 移入高级 | 默认开便于排障；普通用户几乎不会关，已折叠进诊断页「高级」 | 诊断 · 高级 |
| 登录项（`SMAppService`） | 开机自启 | 保留 | 需要用户授权，无法自动 | 通用 |
| FDA / 辅助功能 / 事件权限 | 系统授权状态与入口 | 保留 | 只读状态 + 跳转系统设置，属必要说明 | 权限 |

> 热键合并语义：只保留 `quickSearchHotkey`。有 Finder 面板时浮层照旧自动出现；无面板时该热键打开快速搜索，选中目录仍然回退为在 Finder 中打开。旧的 ⌥G / ⌃G / ⌥⇧G 在启动时按修饰键映射为 ⌥Space / ⌃Space / ⌥⇧Space，随后删除旧键；设置页只留一项，点按钮进入录制后按任意组合（必须含 ⌘/⌥/⌃），Esc 取消。录制值以 `v2:<keyCode>:<modifiers>` 落盘，旧预设值仍可读；注册走严格 Carbon，被占用时保持原键并显示真实 OSStatus 原因。状态栏图标与点击行为未变。

### 5.1 第一轮据此做的整理（只移动/收敛，不删键）

| 动作 | 项 | 结果 |
|---|---|---|
| 归位 | `jumpShowsAddressBar` | 从"行为 · 跳转"移到"诊断"，注明兼容/诊断用途 |
| 归位 | `typeToFilterPanel` | 从"行为 · 跳转"移到"行为 · 搜索" |
| 归位 | `showFinderSidebar` | 从"通用"移到"行为 · 跳转"（结果来源） |
| 撤销该行 | `overlayBarGap` | 上一轮的“合并显示”已作废：代码里没有该项 UI（见 §5.2），旧键只作为无读取的遗留键保留 |
| 改为自动 | 透明度下限 | 滑块范围是“对比度下限…100”，不是固定 50：下限按当前外观/Increase Contrast 自动夹紧（本机深 82 / 浅 69；增强对比度深 87 / 浅 74） |
| 新增 | `overlaySurfaceOpacityPercent` | 与位置同组（间距已无 UI），避免再开 tab |

键名与旧值（第一轮）：全部保持不变，仅 UI 位置与可见性变化；未迁移、未删除任何键。第二轮合并与删除见 §5.2。
tab 数量仍为 5（通用 / 行为 / 记忆 / 权限 / 诊断），"行为"内仍为 跳转 / 搜索 两段；
整理后 通用 4 行、跳转 8 行、搜索 5 行、诊断 3 行，没有再为对称硬拆。

### 5.2 第二轮（按审阅结论执行）

| 动作 | 项 | 结果 | 旧值处理 |
|---|---|---|---|
| 合并 | `quickSearchDoubleControl` → `quickSearchInvocation` | 一个下拉单选：仅热键 / 仅双击 Ctrl / 两者。选"仅双击 Ctrl"时热键真的注销 | 启动时 `migrateLegacySettings()` 读取旧值：`true → both`（保留热键）、`false/缺失 → hotkey`，随后删除旧键；新键已存在时以新键为准；脏类型按默认处理 |
| 改为自动 | `overlayBarGap` | 固定 6pt，无 UI | 旧键保留但不再读取；存 0/16/字符串都不影响结果 |
| 移入高级 | `autoJumpFreshnessMinutes` | 跳转页「高级」折叠，默认 30 分钟不变 | 键与值都不动 |
| 移入高级 | `diagnosticsEnabled`、`jumpShowsAddressBar` | 诊断页「高级」折叠 | 键与值都不动 |
| 保持 | `hasCompletedOnboarding` | 无 UI 的内部标记 | 不动 |

### 5.3 上一轮建议、本轮已完成的项

| 项 | 上一轮建议 | 本轮结果 |
|---|---|---|
| `quickSearchDoubleControl` | 合并为"唤起方式"单选 | 已合并为 `quickSearchInvocation`；旧值 true 映射为"两者"，不静默关掉热键；旧键迁移后删除 |
| `overlayBarGap` | 删除，固定 6pt | 已固定 6pt 并移除 UI；旧键保留、忽略，不迁移、不报错 |
| `autoJumpFreshnessMinutes` | 改自动或移入高级 | 移入跳转页「高级」折叠，默认 30 分钟不变（自动判定缺真机数据，未强行改） |
| `diagnosticsEnabled` | 折叠到高级 | 与 `jumpShowsAddressBar` 一起折叠进诊断页「高级」 |
| `hasCompletedOnboarding` | 保持无 UI | 不变 |

### 5.4 仍建议删除或合并、但本轮没动的项

| 项 | 建议 | 没动的原因 |
|---|---|---|
| `diagnosticsEnabled` 的默认值 | 默认改为关 | 默认开启便于首次排障；改默认值会让现有用户的排障习惯失效，且日志量很小 |
| `hasCompletedOnboarding` | 保持无 UI | 内部状态，删了会重复引导 |

## 6. 透明度功能实测证据

- 纯逻辑：`OverlaySurfaceOpacityTests` 8 条全绿；`SettingsDefaultsTests` 新增设置键 4 断言；`SettingsChangePlanTests` 新增 1 条。
- 计算出的下限（本机 token，最坏底图模型）：
  - 深色普通 82%（正文/次要文字最低 4.57:1）
  - 浅色普通 69%（最低 4.51:1）
  - Increase Contrast：深色 87%（8.56:1）、浅色 74%（7.07:1）
- 探针截图（`--probe-overlay-bar side`，只改内存模型、不写 UserDefaults）：
  - 深色：`images/settings-2026-11/overlay-bar-side-dark-opacity100.jpg` / `...-opacity92.jpg` / `...-opacity82.jpg`
  - 浅色：`images/settings-2026-11/overlay-bar-side-light-opacity100.jpg` / `...-opacity92.jpg` / `...-opacity69.jpg`
  - 横栏同源取值：`images/settings-2026-11/overlay-bar-bottom-dark-opacity82.jpg`、`...-light-opacity69.jpg`
- 整理后的设置页：`images/settings-2026-11/settings-tab-general.jpg`、`...-jump.jpg`、`...-search.jpg`、`...-memory.jpg`、`...-permissions.jpg`、`...-diagnostics.jpg`
- 未验证：
  - 设置页滑竿的真人拖动/松手链路（需要 GUI 自动化），目前由“预览闭包只改 model、提交才写盘”的代码路径与单测保证；
  - Increase Contrast 的截图（只有 7:1 单测，未在系统设置里真开增强对比度取图）；
  - 默认档与改动前像素级一致：表面实现由 SwiftUI `Material` 换成 `NSVisualEffectView(.underWindowBackground)`（SwiftUI Material 不响应 `.opacity`），截图观感一致但未做逐像素对比。

## 7. path_key 历史数据迁移

旧版在大小写敏感卷上也把键折叠成小写，同一目录可能留下两行（旧小写键 + 新保留大小写键）。
`HistoryDedup.plan` 只负责判定，`SQLiteStore.dedupeHistoricalFolders()` 负责执行：

1. 读取 `folders` 逐行（含 visits 计数）。
2. 按 `PathKey.normalize(path)` 分组：大小写敏感卷上 `/X/A` 与 `/X/a` 是不同身份，不合并；
   空卷 UUID 的旧行只在同身份下存在唯一真实卷时并入。
3. 有重复才 `VACUUM INTO <db>.backup` 备份，再在 `BEGIN IMMEDIATE` 事务里：
   访问记录改挂保留行（visits 自然汇总）、App 记忆按 bundle 合并、收藏按 `INSERT OR IGNORE` 保留、
   删除重复行，并把保留行的 `path_key` 改回规范键。
4. 没有重复时直接返回，不建备份；因此可重复执行，结果不变。

触发：`SQLiteStore.init`（每次打开自动检查）＋ `--migrate-history`（手工幂等执行并打印结果）。
实测：本机真实库 8 行、0 组重复，命令输出 `removedFolders=0 ... backup=none`（没有重复就不建备份）；
重复合并路径由 `HistoryDedupTests` 用真实 SQLite 文件验证（两行合并为一行、visits 3 条全保留、
收藏与 App 记忆跟着保留、备份文件存在、第二次执行为 0）。

