# GoToFinder 代码审阅报告（Bug 与功能性建议）

> 日期：2026-12-04  
> 审阅范围：`Sources/GoToFinder/` 与 `Sources/GoToFinderKit/` 核心链路（入口、面板监听、跳转引擎、存储、快速搜索、浮层交互与设置页）

---

## 一、Bug 清单

### 1. 高优先级 / 核心功能 Bug

#### 1.1 “设为 App 默认目录”写入 `app_memory`，但候选查询完全未关联 `app_memory`
- **位置**：
  - [SQLiteStore.swift](../Sources/GoToFinderKit/SQLiteStore.swift#L628-L690)（`suggestions(for:now:limit:exclusions:trace:)`）
  - [SQLiteStore.swift](../Sources/GoToFinderKit/SQLiteStore.swift#L740-L763)（`setAppDefault(bundleID:path:)`）
  - [OverlayView.swift](../Sources/GoToFinder/OverlayView.swift#L266-L270)（`OverlayModel.currentFolderIsDefaultForApp`）
- **原因**：
  - `setAppDefault(bundleID:path:)` 只向 `app_memory` 表写入 `folder_id` 和 `pinned = 1`，不写 `visits`。
  - 但 `suggestions(for:...)` 的 SQL 只 `LEFT JOIN visits`，直接以 `isAppMemory: r.appVisits > 0` 标记“当前 App”，完全没有读取 `app_memory`。
- **影响**：
  1. 将一个尚未在 `visits` 中被该 App 访问过的目录设为默认目录后，浮层 `THIS APP` 分组里不会出现该目录；一旦清空“最近访问”，`THIS APP` 分组也会连带变空。
  2. 如果某 App 曾访问过目录 A（有 `visits`），之后用户把目录 B 设为默认目录，菜单判断 `currentFolderIsDefaultForApp` 时会在 A 中误判“已是默认”并隐藏菜单项，而在 B 中又误判“非默认”导致重复出现“设为默认”。
- **修复方向**：在 `suggestions(for:...)` 中关联 `app_memory`（区分当前 App 的 `app_memory` 目标与历史 `visits`），或单独透出当前 App 的默认目录标识。

#### 1.2 `SidebarSelector.panelWindow(for:)` 未适配 `AXSheet` 形态的 Save 面板
- **位置**：[SidebarSelector.swift](../Sources/GoToFinderKit/SidebarSelector.swift#L230-L236)（对比 [PanelMonitor.swift](../Sources/GoToFinderKit/PanelMonitor.swift#L211-L220) 与 [PanelFilenameWriter.swift](../Sources/GoToFinder/PanelFilenameWriter.swift#L30-L42)）
- **原因**：`NSSavePanel` 在 macOS 上常以 `AXSheet` 挂在宿主文档窗口之下，不在 `AXWindows` 顶层列表中。`PanelMonitor` 和 `PanelFilenameWriter` 都显式遍历了窗口子元素里的 `AXSheet`，但 `SidebarSelector.panelWindow(for:)` 只查 `AXSupport.windows(of:)`，匹配不到 `frame` 时直接回退 `?? windows.first`（宿主文档主窗口）。
- **影响**：带侧边栏的文档型 App（编辑器、IDE、笔记软件等）弹出 Save Sheet 时，零表单侧边栏跳转会在**宿主主窗口**而不是 Save Sheet 里寻找 `AXOutline`，可能误选中宿主软件自身的侧边栏并在等待 400ms 后才回退 `⌘⇧G`。
- **连带问题**：[PanelSearchBridge.swift](../Sources/GoToFinder/PanelSearchBridge.swift#L28-L42) 同样直接从进程 `AXWindows` 搜第一个 `AXIdentifier == "Search"` 的输入框；若宿主文档窗口自身也有 `Search` 搜索框，存在写错位置的风险，应优先限定在 `PanelPathReader.window(for:)` 对应的面板窗口内查找。

#### 1.3 多显示器纵向错位时，横栏二次展开面板 `panelTL` Y 坐标计算错误
- **位置**：[OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L984-L997)（`refreshExpansion()`）
- **原因**：`barTL` 计算时减去了当前屏幕顶边（`top - bar.frame.maxY`），而 `panelTL` 直接把 AX 全局坐标 `info.frame.minY`（原点在**主屏**左上角）当作当前屏幕内局部坐标使用。
- **影响**：副屏与主屏顶边不齐平（例如外接显示器上下摆放或纵向错位）时，`panelTL.y` 存在 `screen.frame.maxY - mainScreenHeight` 的固定偏差，导致 `BarExpansionLayout.layout` 误判面板相对横栏的位置与剩余空间，可能将二次展开面板叠到文件对话框上或使高度塌陷。
- **修复方向**：先用 `OverlayPlacement.cocoaFrame(fromAX: info.frame, mainScreenHeight: mainHeight)` 转到 AppKit 全局坐标，再与 `barTL` 一样用 `top - panelCocoa.maxY` 计算 `panelTL.y`。

#### 1.4 快速搜索选中目录后跳回面板存在前台 App 切换竞态
- **位置**：[QuickSearchController.swift](../Sources/GoToFinder/QuickSearchController.swift#L306-L325)、[QuickSearchController.swift](../Sources/GoToFinder/QuickSearchController.swift#L380-L398)、[DialogJumper.swift](../Sources/GoToFinderKit/DialogJumper.swift#L297-L299)
- **原因**：`QuickSearchController.show()` 会调用 `NSRunningApplication.current.activate(...)` 把 GoToFinder 设为前台 App；选中结果后 `activate(_:)` 调用 `hide()`（内部异步执行 `previousApp.activate()`），紧接着同一同步链路立即发起跳转。`DialogJumper.jump` 在前置校验直接检查 `guard frontmostPID() == panel.pid else { return .failure(.panelGone) }`。
- **影响**：由于 `NSRunningApplication.activate()` 是异步操作，`frontmostPID()` 在检查瞬间往往仍停留在 GoToFinder，导致有面板时通过快速搜索跳转直接误报 `.panelGone`。
- **修复方向**：由快速搜索跳回已有面板时，先短暂等待 `frontmostApplication?.processIdentifier == panel.pid`（或由 `AppCoordinator` 在发起前确保激活目标 App 并等待其就绪）。

#### 1.5 `NSSavePanel` 允许跳过路径不可读检查继续自动跳转，但验证必失败并弹红错
- **位置**：[AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L627-L634)、[AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L691-L706)、[DialogJumper.swift](../Sources/GoToFinderKit/DialogJumper.swift#L543-L550)
- **原因**：`AppCoordinator.present(_:)` 允许 `panel.kind == .save` 在 `panelDirectoryPath == nil` 时发起自动跳转；但 `JumpVerification.evaluate`（遵循“唯一权威为 `panelDirAfter == target`”的红线）在目录不可读时一律返回 `.unverified`。
- **影响**：对于默认收起列表、仅暴露“位置:”下拉显示名的 Save 面板，自动跳转发出 `⌘⇧G` 完成跳转后，仍会轮询满 1.2s 并将结果判为 `.jumpNotConfirmed`，弹出红色失败横幅且不写入历史。
- **修复方向**：两者口径需统一——要么在不可读 `panelDir` 的 Save 面板上不主动触发自动跳转（仅展示浮层建议，由用户手动点击），要么研究折叠态 Save 面板下是否有其他可靠可读路径（或提示用户展开 Save 面板）。

---

### 2. 中优先级 / 交互与状态机 Bug

#### 2.1 双击模式下点击 `+N` 溢出菜单项不会触发跳转
- **位置**：[OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L1354-L1364)（`showOverflowMenu()`）
- **原因**：菜单项回调调用 `self.model.handleClick(item, mode: self.model.clickMode, clickCount: 1)`。
- **影响**：当用户设为「双击跳转（`doubleJump`）」时，原生 `NSMenu` 无法双击；点击菜单项只触发 `.select`，既不跳转也没有可见高亮（该 chip 本身不在可见横栏内）。溢出菜单属于明确动作触发，应直接调用 `self.model.jump(item)`。

#### 2.2 反馈横幅显示时点击原 `+N` 所在区域会误触溢出菜单
- **位置**：[OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L1130-L1150)、[OverlayView.swift](../Sources/GoToFinder/OverlayView.swift#L36-L43)
- **原因**：错误/状态/撤销横幅显示时，`barChipsRow` 不渲染、`+N` 按钮已隐藏，但 `OverlayBarOverflowRectKey.reduce` 仅在 `next.width > 0` 时写值，旧的 `model.barOverflowRect` 未清零；且 `handleOverlayClick` 在判断 `hasFeedbackBanner` 之前就先判定了 `model.barOverflowRect.contains(point)`。
- **影响**：点击失败横幅或状态横幅中原 `+N` 按钮所在的坐标区间时，会弹出溢出菜单而非命中 Retry / Copy Path / 关闭按钮。

#### 2.3 设置窗口打开后切回面板，`passthroughKeys` 与 `zOrderSuppressed` 持续锁死
- **位置**：[AppDelegate.swift](../Sources/GoToFinder/AppDelegate.swift#L510-L517)、[AppDelegate.swift](../Sources/GoToFinder/AppDelegate.swift#L593-L595)、[AppDelegate.swift](../Sources/GoToFinder/AppDelegate.swift#L610-L615)
- **原因**：`openSettings()` 将 `passthroughKeys` 和 `zOrderSuppressed` 置为 `true`，但仅在 `windowWillClose` 才恢复为 `false`。
- **影响**：用户开着设置窗口（未关闭）点回文件面板或浮层边看边试时，浮层的键盘拦截与 z 序跟随一直处于失效状态。应随设置窗口的 `didBecomeKey` / `didResignKey`（或实时判断 `settingsWindow?.isKeyWindow == true`）动态切换。

#### 2.4 输入态下查询为空时按退格键（Backspace）会穿透到宿主对话框
- **位置**：[OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L642-L645)、[OverlayKeyTap.swift](../Sources/GoToFinder/OverlayKeyTap.swift#L858-L859)
- **原因**：`keyCode == 51`（退格）在 `reservedKeyCodes` 中被拦下后交由 `handleKey(.deleteBackward)` 处理，而该分支要求 `!model.query.isEmpty` 才返回 `true`。
- **影响**：当焦点已在浮层输入区（`model.inputFocused == true`）且搜索框刚被删空时，多按一下退格会返回 `false` 放行给背后对话框，可能误删 Save 面板文件名或触发 Finder/Open 面板操作。

#### 2.5 `PanelMonitor.evaluate` 前置过滤与 `PanelClassifier` 词表不一致
- **位置**：[PanelMonitor.swift](../Sources/GoToFinderKit/PanelMonitor.swift#L228-L240) vs [PanelClassifier.swift](../Sources/GoToFinderKit/PanelClassifier.swift#L19-L50)
- **原因**：`PanelClassifier` 支持 `export` / `choose` / `select` / `导出` / `选择` / `開啟` / `儲存` / `另存為`，以及无标题 `AXSheet` 的“取消 + 打开/存储”成对兜底识别；但 `PanelMonitor` 在调用 `classify` 前先用 `maybePanel` 硬过滤，只放行 `open` / `save` / `打开` / `存储` / `另存`。
- **影响**：未带 `open-panel`/`save-panel` identifier 且标题为「导出」「选择」「Export」「Choose」或标题为空的 `AXSheet` 对话框会被前置过滤直接跳过，导致 `PanelClassifier` 的兜底规则部分不可达（且被跳过的 `AXSheet` 在第 236 行仍已扫过 `buttonTitles`）。

#### 2.6 其他逻辑与边界 Bug
- **无面板浮层右键操作不刷新且 `⌘Tab` 切 App 不关闭**：
  - [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L86)、[AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L106)：`onToggleFavorite` 与 `onRemoveFromRecent` 只在 `tracker.current != nil` 时刷新列表，无面板模式（`global`）下右键收藏/取消收藏/移除后 UI 不会即时更新。
  - [OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L1243-L1254)：无面板浮层仅监听了全局左键点击外部关闭，未监听切换应用事件（如 `⌘Tab`）或右键点击外部。
- **切换 Space 后回来会重复触发自动跳转**：
  - [AppCoordinator.swift](../Sources/GoToFinder/AppCoordinator.swift#L150-L157)：`zOrderMonitor.onHide`（包含 `panelOffScreen`）会调用 `autoJumpGate.panelClosed(pid:)`。用户带着打开的文件面板切到另一个 Space 再切回来时，已打开且用户可能已手动定位好的面板会再次被自动跳转。
- **二次展开面板快速双击会发两次跳转**：
  - [BarExpansionView.swift](../Sources/GoToFinder/BarExpansionView.swift#L43-L49)：`ExpansionClickHostView.mouseDown` 直接触发 `activateExpansionRow` 调 `model.jump`，未经过 `JumpClickCoalescer`，快速双击同一行会由 `jumpGate` 作废前一次跳转并重跑。
- **`ExclusionRules.normalizedFolderEntry(_:home:)` 参数未生效 & 裸目录名大小写敏感**：
  - [Exclusions.swift](../Sources/GoToFinderKit/Exclusions.swift#L21-L33)、[Exclusions.swift](../Sources/GoToFinderKit/Exclusions.swift#L64-L67)：`home` 参数未被使用（内部仍调 `expandingTildeInPath`）；裸目录名匹配（如 `node_modules`）区分大小写，与后缀匹配的忽略大小写不一致。
- **输入法组词未上屏时清除按钮不可点**：
  - [OverlayController.swift](../Sources/GoToFinder/OverlayController.swift#L1158)：`clearQueryRect` 仅在 `!model.query.isEmpty` 时生效，若 `query` 为空而 `markedText` 非空，界面已画出清除按钮但点击无响应。
- **只读提示在全局模式下也会渲染**：
  - [OverlayView.swift](../Sources/GoToFinder/OverlayView.swift#L783-L786)：`sideLayout` 在 `sessionMode == .global`（只需在 Finder 中打开，不依赖辅助功能/PostEvent 跳面板）时也会展示 `readOnlyBanner`。

---

## 二、功能性与体验建议

### 1. 入口与搜索能力补全
- **菜单栏与全局搜索互通**：目前 [AppDelegate.statusItemClicked](../Sources/GoToFinder/AppDelegate.swift#L290-L304) 左键打开的是旧版无面板浮层，而快速搜索（`QuickSearch`）完全依赖热键/双击 Ctrl 唤起。建议在菜单栏菜单中增加「快速搜索…」入口，或允许配置左键菜单栏图标默认打开快速搜索。
- **直接路径输入与路径补全**：[QuickSearchController.swift](../Sources/GoToFinder/QuickSearchController.swift#L107-L111) 在输入 `/` 或 `~` 时会自动切回目录模式，但 `QuickSearchSession` 与横栏展开面板仍只匹配已有候选和 Finder 有限深度扫描结果，输入 `/usr/local` 或 `~/Desktop/xxx` 等未缓存路径会显示无结果。建议对 `/` 或 `~` 开头输入直接解析父目录并列举实时子目录做前缀补全，命中存在目录即可直接回车直达。
- **应用列表缓存刷新**：[QuickApplicationCatalog](../Sources/GoToFinderKit/QuickSearch.swift#L67-L72) 使用 `static let` 一次性缓存所有 `.app`，应用运行期间新安装或卸载 App 无法感知。可按几个应用根目录的修改时间（mtime）或定期懒刷新来更新缓存。

### 2. 浮层输入与键盘体验增强
- **补齐横栏搜索框基础文本编辑快捷键**：当前基于 `OverlayIMEInputView` 与 `BarInputCaretModel` 的输入态仅支持末尾追加与退格，不支持 `⌘V` 粘贴路径、`⌘A` 全选、`←`/`→` 移动光标。对于“从聊天/终端复制路径直接粘贴跳转”的高频场景，支持 `⌘V`（及 `←`/`→` 放行给自身而非宿主对话框）能大幅提升实用性。
- **侧栏模式输入态增加明确视觉提示**：[OverlayView.swift](../Sources/GoToFinder/OverlayView.swift#L1441-L1449) 在侧栏模式点击标题栏进入输入态后，在未敲出第一个字符前界面没有光标或搜索框提示，用户难以判断是否已进入输入态。建议进入 `inputFocused` 时在 header 展示轻量搜索条或高亮输入提示。
- **全局 `QuickSearch` 与 `/ ` 键的冲突提示优化**：在横栏下按 `/` 聚焦搜索会接管系统 Open/Save 面板原生 `/` 呼出“前往文件夹”的快捷键且不写入 `/` 字符；可在设置页或输入区 tooltip 中清晰说明，或提供选项控制是否启用 `/` 快速聚焦。

### 3. 性能、稳定性与代码维护
- **缓存 `OverlayModel` 派生搜索与分组结果**：[OverlayView.swift](../Sources/GoToFinder/OverlayView.swift#L193-L246) 中的 `expansionSections`、`expansionRows`、`barChipSet`、`focusChain` 均为计算属性，单次渲染周期内会被反复求值；[BarExpansionView.swift](../Sources/GoToFinder/BarExpansionView.swift#L184-L191) 的 `rowsWithIndex(of:)` 也会按分段数量多次读取 `expansionSections`，每次都会重跑分组、去重和拼音转换（`CFStringTransform`）。建议在 `items`、`query`、`fileItems` 变更时集中重算并缓存。
- **文件图标异步缓存**：[OverlayView.swift](../Sources/GoToFinder/OverlayView.swift#L1840) 与 [QuickSearchController.swift](../Sources/GoToFinder/QuickSearchController.swift#L196) 在 SwiftUI `body` 评估期间同步调用 `NSWorkspace.shared.icon(forFile:)`。若历史记录包含网络挂载卷、外置休眠盘或大量目录，可能阻塞主线程，建议增加 `NSCache` 缓存并在后台异步加载。
- **非 key 窗口悬停与光标统一走 AppKit**：[BarExpansionView.swift](../Sources/GoToFinder/BarExpansionView.swift#L17) 已明确指出非 key `NSPanel` 中 SwiftUI `.onHover` 不可靠而改用了 `NSTrackingArea`，但 [OverlayView.swift](../Sources/GoToFinder/OverlayView.swift#L1204) 与 [OverlayView.swift](../Sources/GoToFinder/OverlayView.swift#L1699) 仍保留着 `.onHover` 与直接 `NSCursor.set()`（快速移过相邻 chip 时容易被前一个 chip 的退出回调把光标重置成箭头）。建议统一迁移到 AppKit `NSTrackingArea` / `resetCursorRects`。
- **诊断日志跨天切分与保留期清理**：[Diagnostics.swift](../Sources/GoToFinderKit/Diagnostics.swift#L22-L24) 目前在 `init` 时固定当天日志文件名且默认持续写盘，长驻后台跨天运行会一直写入启动日文件且无自动清理。建议在写入前按日期滚动文件，并参照数据库备份逻辑保留最近 N 天日志。
- **清理未接线方法**：[SQLiteStore.removeMissing(now:)](../Sources/GoToFinderKit/SQLiteStore.swift#L466-L476) 目前未在主流程中调用，可评估是否纳入启动/定期清理任务，或移除以减少维护负担。
