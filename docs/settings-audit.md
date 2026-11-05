# 设置项生效审计表

审计对象：所有落在 `UserDefaults` / `AppSettings` 的持久化项，以及两项非 UserDefaults 的系统授权/登录项。
审计时间：2026-11-06。代码位置以本表提交时的仓库为准。

结论先行：

- 18 个 UserDefaults 键全部有读取点，不存在“只写不读”的死键。
- 6 处原本“写完键但当前界面不变”的接线缺口已补齐（`SettingsChangePlan` → `AppCoordinator.applySettingsChange`）。
- 2 项无法在无面板/无权限环境复现的影响，已在文末“仍未验证项”逐条标注。

## 1. 设置项总表

| 键 / 来源 | 默认值 | UI 位置（tab · 行） | 读取代码位置 | 生效时机 | 证据 |
|---|---|---|---|---|---|
| `autoJumpEnabled` | `true` | 行为 · 跳转 · 自动跳转 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L546) | 下次面板决策 | `AutoJumpPolicy` / `--verify-auto-jump --expect-no-jump`（实机探针，需 Finder+面板） |
| `autoJumpFreshnessMinutes` | `30`（钳制 1–1440） | 行为 · 跳转 · Finder 目录时效 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L597) | 下次面板决策 | `PolicyVerifier`（`--verify-policies --freshness N`）；`SettingsDefaultsTests` |
| `autoJumpPriority` | `finderFirst` | 行为 · 跳转 · 目标优先级 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L605) | 下次面板决策 | `PolicyVerifier`；`AutoJumpPolicyTests` |
| `overlayClickMode` | `singleJump` | 行为 · 跳转 · 点击方式 | [OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L130)、[#L178](../Sources/GoToFinder/OverlayController.swift#L178)；[AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L521) | 下次浮层显示；改为 `off` 时**立即**收起当前浮层 | `OverlayInteractionTests`（"click mode persists all three values"、"click semantics..."）；`SettingsChangePlanTests` |
| `overlayPlacementMode` | `auto`（可选 `auto/bottom/top/side`） | 行为 · 跳转 · 浮层位置 | [OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L845)（`position`）、[#L613](../Sources/GoToFinder/OverlayController.swift#L613) | **立即**重排当前浮层；否则下次打开 | 实机探针：`--probe-overlay-bar bottom|top|side --gap 6` 输出三种几何；`PlacementModeSettingsTests`（含 4 个模式顺序） |
| `overlayBarGap` | `0`（钳制 0–16） | 行为 · 跳转 · 与面板的间距 | [OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L846)、[#L613](../Sources/GoToFinder/OverlayController.swift#L613) | **立即**重排当前浮层 | `--probe-overlay-bar bottom --gap 6` → panel 底 306、bar 顶 256，差值 = 44 + 6；`OverlayBarLayoutTests` |
| `jumpShowsAddressBar` | `false` | 行为 · 跳转 · 跳转时显示地址栏 | [DialogJumper.swift](../Sources/GoToFinderKit/DialogJumper.swift#L317)、[#L425](../Sources/GoToFinderKit/DialogJumper.swift#L425)、[#L459](../Sources/GoToFinderKit/DialogJumper.swift#L459)、[#L496](../Sources/GoToFinderKit/DialogJumper.swift#L496) | 下次跳转 | `SidebarSelectorTests` / `ZeroFormCoverageTests`（关闭时零表单侧栏优先，失败回退 ⌘⇧G 并复核目录） |
| `hasCompletedOnboarding` | `false`（内部键，无 UI） | 无 UI（引导页写入） | [AppDelegate.swift](../Sources/GoToFinder/AppDelegate.swift#L82)、[#L502](../Sources/GoToFinder/AppDelegate.swift#L502) | 下次启动 | 代码路径 + `--show-onboarding` 探针 |
| `typeToFilterPanel` | `true` | 行为 · 跳转 · 输入即过滤面板 | [OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L350) | 每次按键即时 | `PanelSearchSyncTests`（"sync state clears the panel on hide and show"）；`SettingsChangePlanTests`（"panel filtering ... applied at use time"） |
| `quickSearchHotkey` | `optionSpace`（⌥Space） | 行为 · 搜索 · 快速搜索快捷键 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L202)（`applyHotKey`）、[#L251](../Sources/GoToFinder/AppCoordinator.swift#L251)（状态文本） | **立即** `unregister` + 重新注册 | `HotkeyRegistrationTests`（"settings change triggers re-registration"）；运行时日志 `... hotkey ⌥Space registered mechanism=carbon` |
| `quickSearchDoubleControl` | `false` | 行为 · 搜索 · 双击 Ctrl 唤起搜索 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L153) | 下一次双击（事件回调实时读取） | `SettingsChangePlanTests`（列入“use time”）+ 代码路径 |
| `globalOverlayHotkey` | `optionG`（⌥G） | 行为 · 搜索 · 无面板浮层快捷键 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L209) | **立即** `unregister` + 重新注册 | `HotkeyRegistrationTests`；`GlobalOverlayTests` |
| `quickSearchScanDepth` | `1`（钳制 1–3） | 行为 · 搜索 · Finder 扫描深度 | [QuickSearchController.swift](../Sources/GoToFinder/QuickSearchController.swift#L285) | 下次快速搜索 | `QuickSearchSettingsTests`（"scan depth is clamped to one through three"） |
| `showInDock` | `false` | 通用 · 在 Dock 中显示 | [AppDelegate.swift](../Sources/GoToFinder/AppDelegate.swift#L455)、[#L35](../Sources/GoToFinder/AppDelegate.swift#L35)、[#L127](../Sources/GoToFinder/AppDelegate.swift#L127) | **立即** 切换 `activationPolicy` | `Phase2SettingsTests`（"show in dock defaults off, persists, and maps to the right activation policy"）；日志 `activation policy=regular showInDock=true` |
| `showFinderSidebar` | `true` | 通用 · 显示 Finder 侧边栏收藏 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L349) | **立即**刷新当前面板候选 | `FinderSidebarImportTests`；`SettingsChangePlanTests`（"candidate-affecting keys refresh the open panel"） |
| `diagnosticsEnabled` | `true` | 诊断 · 写入诊断日志 | [Diagnostics.swift](../Sources/GoToFinderKit/Diagnostics.swift#L15)（`isEnabled` 闭包） | 每条日志写入时 | `Phase2SettingsTests`（"disabled diagnostics writes nothing, enabled writes one line"） |
| `historyRetentionDays` | `30`（`0`=永久） | 记忆 · 保留周期 | [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L177)（启动）、[#L226](../Sources/GoToFinder/AppCoordinator.swift#L226)（变更时） | **立即**清理一次；否则下次启动 | `Phase2SettingsTests`（"pruning removes old visits but keeps favorites"、"history retention defaults to 30 days and clamps"）；`HistoryRetentionTests` |
| `appLanguage` | `system` | 通用 · 语言 | [Localization.swift](../Sources/GoToFinderKit/Localization.swift#L156)、[SettingsView.swift](../Sources/GoToFinder/SettingsView.swift#L230) | **立即**原地重绘并广播 | 实机：`--switch-language-after=2 --switch-language-to=en` 后窗口从中文切到英文，无需重启（截图 `artifacts/settings/lang-after-switch.png`）；`LocalizationTests`（缺键即失败） |
| `excludedFolders.v1` | 内置默认目录列表 | 行为 · 搜索 · 排除目录与后缀（子页） | [Exclusions.swift](../Sources/GoToFinderKit/Exclusions.swift#L80)、[AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L890)、[#L906](../Sources/GoToFinder/AppCoordinator.swift#L906) | **立即**刷新当前面板候选；快速搜索下次打开 | `ExclusionTests`（含 "suggestions skip user-excluded folders"）；`SettingsChangePlanTests` |
| `excludedExtensions.v1` | 内置默认后缀列表 | 同上 | [Exclusions.swift](../Sources/GoToFinderKit/Exclusions.swift#L102)、[QuickSearchController.swift](../Sources/GoToFinder/QuickSearchController.swift#L265) | 同上 | `ExclusionTests`（后缀大小写/多点后缀）；`FileSearchTests` |
| 登录项（`SMAppService`，非 UserDefaults） | 未注册 | 通用 · 登录时启动 | [SettingsView.swift](../Sources/GoToFinder/SettingsView.swift#L251)（`LaunchAtLogin.setEnabled`） | 立即调用系统 API；状态每秒刷新 | `--login-item status` 探针；`LaunchAtLogin.status` 四态文案 |
| `sidebarLabelCache`（内部缓存，非设置） | 空 | 无 UI | [SidebarReadiness.swift](../Sources/GoToFinderKit/SidebarReadiness.swift#L126) | 读取 Finder 侧边栏时 | `SidebarReadinessTests`（不参与设置审计，仅说明它不是用户设置） |

## 2. 高风险项逐条确认

| 风险项 | 结论 | 证据 |
|---|---|---|
| `overlayPlacementMode`（auto/bottom/top/side，side 保留） | 四种模式全部保留且可选；`side` 不是兜底死代码，显式选择即走旧侧栏几何 | `--probe-overlay-bar`：`bottom` → bar `(285,256,900,44)`；`top` → bar `(285,535,900,44)`；`side` → bar `(4,53,320,348)`；`PlacementModeSettingsTests` 断言四种模式顺序 |
| `overlayBarGap` | 0–16 步进；改后当前浮层立即重排 | probe `--gap 6`：bar 与 dialog 间距 = 6 |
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
| 浮层位置/间距 | 改完不动当前浮层，要等下次面板 | `.repositionOverlay → overlay.updatePosition` | 同上 | 同上 |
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
