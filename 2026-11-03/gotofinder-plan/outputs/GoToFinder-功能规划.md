# GoToFinder 功能规划

> 版本：v1.0（可行性探索 + 开发规划）
> 日期：2026-11-03
> 适用仓库：`/Users/dunhou/dev/GoToFinder`（当前为空仓库）
> 目标平台：macOS 原生（SwiftUI + AppKit）
> 证据标记：✅ 已验证 ｜ 📚 有据可查 ｜ 🧪 待实测 ｜ ⚠️ 推测

---

## 0. 一页结论

**技术路径只有一个可行组合：非沙盒 App + 辅助功能（Accessibility）监听 + 合成 `⌘⇧G` 调起面板内建的 “Go to Folder” 表单 + 用 AX 写入路径 + 回车确认。** 这是 Default Folder X、PathPal 等同类产品实际采用的路线；其中 PathPal 的公开源码可以直接对照（[PathPal 源码](https://github.com/NSEvent/path-pal-mac-app)）。不存在公开的 `AXGoToFolder` 动作，也没有任何公开 API 能让第三方 App 直接设置别人 `NSOpenPanel` 的 `directoryURL`。

**必须接受三个硬约束：**

1. 需要“辅助功能”授权，并需要“合成事件（PostEvent）”授权；用户必须在系统设置里手动开启，App 无法代授权。
2. **不能上架 Mac App Store**。Apple 的 App Sandbox 文档明确把“在辅助功能类 App 中使用 Accessibility API”和“在 Open/Save 对话框中模拟用户输入”列为禁止活动（[官方原文](https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox)）。只能走 Developer ID 签名 + 公证 + 官网/Gumroad 直发。
3. 面板内容由系统 XPC 服务 `com.apple.appkit.xpc.openAndSavePanelService` 承载，AX 细节会随 macOS 版本变化，需要把“识别 + 跳转”做成可降级、可诊断的独立模块。

**MVP 建议只做六件事：**

1. 识别任意 App 的 Open/Save 面板（以 `AXIdentifier = open-panel / save-panel` 为主信号，标题/按钮为兜底）。
2. 把面板跳到指定目录（`⌘⇧G` → AX 写值 → Return，失败时 Unicode 逐字输入兜底）。
3. 对话框旁的**非激活浮层**：打开的 Finder 窗口 / 收藏 / 最近目录，单击预览、双击跳转。
4. 本地 SQLite 目录历史 + 收藏 + 按 App 记忆。
5. **“智能自动跳转”（Listary 式）**：常驻跟踪 Finder 最后激活目录；打面板时 P0 跳到该 Finder 目录（新鲜度内），P1 退到该 App 历史记忆；默认开启、可关、可调阈值与优先级。
6. 首次启动授权引导 + 设置 + 失败提示/撤销入口。

**明确不做（MVP）：** 全盘文件搜索、应用启动器、Windows 支持、注入对话框自定义视图、Mac App Store 版本。

---

## 1. 产品定位与目标用户场景

### 1.1 一句话定位

**GoToFinder 是 macOS 的“文件对话框记忆层”：让每次打开/保存文件时，对话框已经站在你最可能要去的那一层目录。**

它不替代 Finder，也不做全盘搜索；它只解决一个高频、低价值、极其打断心流的小动作——在 Open/Save 面板里一层层点回目标文件夹。

### 1.2 与 Listary 的关系

Listary 的 Quick Switch 是 Windows 上该品类的标杆：对话框下方浮出建议，`Ctrl+G` 跳到资源管理器当前目录，收藏/历史一键切换（[Listary Quick Switch](https://help.listary.com/quick-switch)）。GoToFinder 在 macOS 上复刻其“对话框联动 + 目录记忆 + 收藏跳转”的核心，但交互要改成 Mac 习惯：

| Listary 交互 | macOS 改造 | 原因 |
|---|---|---|
| 对话框下方挂一条 Quick Switch 条 | 对话框右侧/下方浮层，`NSPanel` 非激活 | macOS 面板高度有限，右侧更稳；非激活可避免打断文件名输入 |
| `Ctrl+G` 跳到资源管理器当前文件夹 | `⌃⌥F` 跳到当前 Finder 窗口目录 | `⌘⇧G` 被系统 “Go to Folder” 占用；`⌘G` 在多数 App 是 Find Again；`⌃⌥G` 留给打开浮层 |
| 双击 Ctrl 唤起 | 菜单栏图标 + 全局快捷键 | macOS 没有“双击 Ctrl”惯例，且需要输入监控权限 |
| 资源管理器右键菜单 | Finder 右键 Service / Finder Sync 工具栏（V2） | 平台差异，非核心 |
| 最近列表 | 原生“最近目录”+ 按 App 记忆 | 更符合 Mac 的多 App 工作流 |

### 1.3 目标用户（按优先级）

1. **多项目开发者 / 设计师**：一天几十次在 VS Code、Xcode、Figma、浏览器之间打开/保存文件，目录经常跨项目。
2. **文档工作者**：Pages / Word / Keynote / Preview 反复“另存为”到固定几个客户文件夹。
3. **素材与运营**：在浏览器、聊天工具、下载目录之间搬运文件，Open 面板每次都从“下载”或“上次目录”开始。
4. **重度 Finder 用户**：习惯同时开多个 Finder 窗口，希望对话框直接跳到“已经打开的那个文件夹”。

### 1.4 核心场景（按频次）

| 场景 | 用户动作 | 现在的痛点 | GoToFinder 之后 |
|---|---|---|---|
| 另存为到项目目录 | `⌘S` / `⌘⇧S` | 面板停在上次另一个项目的目录 | 面板自动落在该项目上次使用的目录 |
| 从 Finder 打开刚找到的文件 | 在 Finder 定位 → 切到 App → `⌘O` | 要重新在面板里点回同一目录 | 面板直接跳到前台 Finder 窗口目录 |
| 保存到固定客户文件夹 | 每次点侧边栏/收藏 | 收藏夹层级深、点击多 | 浮层收藏一键 / `⌃1–9` |
| 在多个项目间切换 | 反复打开/保存 | 最近目录混在一起 | 按 App + 项目上下文排序，去重 |
| 临时跳到深层目录 | 手动输入路径 | 路径长、易错 | 模糊路径搜索 + Tab 补全（V1） |

### 1.5 非目标

- 不做全盘文件索引与内容搜索（Spotlight 已覆盖，成本极高）。
- 不做应用启动器 / 剪贴板管理器。
- 不修改系统文件对话框的视觉样式（不注入、不替换）。
- 不支持 Java/Qt/自绘的非原生文件对话框（只能识别标准 AppKit 面板）。
- 不做 Windows 版本。

---

## 2. 竞品拆解与对比

### 2.1 Listary（Windows，功能基准）

| 能力 | 具体表现 | 证据 |
|---|---|---|
| 唤起/联动 | Open/Save 对话框出现时，Quick Switch 窗口贴在对话框下方 | [Quick Switch](https://help.listary.com/quick-switch) |
| 搜索目录 | 在 Quick Switch 搜索框输入文件夹名，实时过滤 | 同上 |
| 最近建议 | 自动推荐最近打开的文件夹，点击即跳 | 同上 |
| 资源管理器同步 | 先在 Explorer 打开目标文件夹，再切回对话框，自动跳转 | 同上；[快捷键](https://www.listarypro.com/docs/hotkeys/) |
| 收藏/历史 | 右侧图标打开收藏夹和历史目录 | 同上 |
| 全局面板 | 双击 `Ctrl` 唤起搜索条；文件搜索窗口；智能排序 | [Search Files](https://help.listary.com/search-file) |
| V7 增强 | 列出所有打开的文件夹；自定义推荐；置顶；最近目录自动去重 | [Listary V7](https://www.listary.com/v7) |

**可 1:1 复刻：** 最近建议、收藏、历史、从 Finder 当前目录跳转、按 App 记忆、去重排序。
**需要改造：** 唤起方式（双击 Ctrl → 菜单栏 + 快捷键）、浮层位置与激活策略、全盘搜索（不做）。

### 2.2 Default Folder X（macOS，成熟对照）

| 能力 | 说明 |
|---|---|
| 对话框工具栏 | 在所有原生 Open/Save 对话框旁挂工具栏，提供收藏、最近、操作菜单 |
| 按 App 默认目录 | 可为每个 App 设默认文件夹；记住上次保存位置 |
| 最近文件/文件夹 | 记录并快速回到最近使用的目录 |
| 权限 | Accessibility、Automation、Screen Recording、Full Disk Access（[FAQ](https://stclairsw.com/DefaultFolderX/faq.html)） |
| 分发 | Developer ID，非 Mac App Store |

**启示：** 功能宽度很大，但 GoToFinder 应聚焦“对话框跳转 + 目录记忆”，不做全功能文件工具。DFX 用屏幕录制只是为了遮挡菜单展开瞬间和判断深色模式，不是跳转必需；我们可以不申请。

### 2.3 PathPal（macOS，直接竞品，源码可见）

| 能力 | 说明 |
|---|---|
| 对话框浮层 | 打开的 Finder 窗口、Quick Access、Finder 收藏、最近目录 |
| 阴影窗口 | 高亮所有打开的 Finder 窗口，点击任意窗口即跳转 |
| `⌘L` 路径栏 | Spotlight 风格模糊路径补全，可在 Finder 和对话框中使用 |
| 键盘操作 | `⌃⌥↑/↓` 选择、`⌃⌥↩` 打开、`⌃1–9` 跳转 |
| 权限 | Accessibility、Automation(Finder)、可选 FDA |
| 分发 | 非沙盒、签名 + 公证、官网直发，明确“不能上 Mac App Store” |
| 实现 | AXObserver 监听窗口创建 + 按钮标题分类 + `⌘⇧G` + AX 写值 |

PathPal 已验证了本项目的关键技术路径，但它**不读取对话框当前目录，也不自动跳转**——这正好是 GoToFinder 的差异化空间，也是最大技术风险所在。

> 说明：PathPal 采用 PolyForm Noncommercial 源码可见许可。本规划只把它作为事实证据，不复制其代码。

### 2.4 Pulse（Windows，源码可见）

**先校准对象：** 用户提供的仓库 [`jimmgreen/pulse`](https://github.com/jimmgreen/pulse) 是一个**Windows 文件管理器**，不是 macOS 的对话框工具，也不是 PathPal 的 macOS 同类。README 首句是“为 Windows 打造的文件管理器”，发布页只提供 `PulseSetup-*.exe`（Windows 10/11 x64）与 Windows 8.1 兼容版。因此它只能作为**产品交互与行为的参考**，不能作为 macOS 技术路径的证据。以下只写仓库源码、README 与 release notes 可见的内容。

| 能力 | 仓库中的实际做法 | 证据 |
|---|---|---|
| 唤起与入口 | 全局快速搜索 `Alt+Space`（`RegisterHotKey`）；可选“双击 Ctrl”（默认开启，两次间隔 200/300/400 ms 可调）；另有托盘与命令面板 `Ctrl+Shift+K`，但不属于对话框跳转链路 | `app_prefs.h`（`global_search_key=32`、`global_search_double_ctrl=true`、`global_search_double_ctrl_ms=300`）、`double_ctrl.h`、README |
| 对话框联动 | 当**其他（非提权）程序**的 Open/Save 对话框在前台时，在对话框**下方**挂一条 44 DIP 高的跳转栏（底部空间不足时翻到上方，再不行放到对话框内侧）；栏内有搜索框、Pulse 已打开文件夹的 chips、`Ctrl+G` 跳到 Pulse 当前文件夹、Quick access / 最近地点菜单。不新开独立文件对话框，直接驱动原对话框 | `dialog_jump.h/.cpp`、v1.0.58 release notes |
| 识别方式 | `SetWinEventHook(EVENT_SYSTEM_FOREGROUND)` 取前台窗口 → `ProbeDialog` 判定窗口类 `#32770` + `DUIViewWndClassName`/`SHELLDLL_DefView` + 文件名控件 `0x47C`/`0x480` + 类型过滤器 `0x470`（文件夹选择器没有）；挂 `EVENT_OBJECT_DESTROY`/`LOCATIONCHANGE` 跟随或关闭；用 `TokenIntegrityLevel` 比较完整性级别，**跳过更高权限（UIPI）进程的对话框** | `dialog_jump.cpp` `ProbeDialog()`、`ReachableProcess()` |
| 跳转方式 | 有文件名框的对话框：把目录路径写进**文件名输入框**，再 `WM_COMMAND IDOK`（旧路径）；文件夹选择器或无文件名框：`Alt+D` 聚焦地址栏 → 等焦点落到地址 `Edit` → `WM_SETTEXT` → `SendInput` 回车。**没有使用 Accessibility API**（Windows 上也没有对应的 AX 层），也不需要 macOS 式辅助功能授权 | `dialog_jump.cpp` `Navigate()` / `NavigateAddressBar()` / `SendAddressKeys()` |
| 自动跳转 | **不是**“跳到该 App 上次用的目录”。设置项原意“打开对话框时自动跳到 Pulse 目前文件夹”，默认**关闭**，每个新对话框只跳**一次**（700 ms 后，或上下文到达后 150 ms），用户手动换位置后不再干预；目标是 `ctx.current`，即 Pulse 当前活动标签页的目录，与目标 App 无关 | `app_prefs.h`（`dialog_jump_auto=false`）、`dialog_jump.cpp` `kTimerAuto`、中文本地化串 |
| 按 App 记忆 | 记录每次通过跳转栏/快速搜索发生的跳转，按**进程 exe 名**分别累计；只用于**建议列表排序**，不参与自动跳转目标选择 | `jump_history.h/.cpp`、`ProcessExeName()`、`history->Top(dlg_app, 24)` |
| 最近目录与排序 | 自建 frecency：`score * 2^(-age/14天)`，每次访问 +1；同一路径按 App 额外叠加一份该 App 的衰减分数；最多 300 条、最多 4 个 App；空搜索框获得焦点时按该 App 分数最多列 6 条 | `jump_history.h/.cpp` |
| 收藏/常用 | Quick access 固定项（Pulse 侧栏/收藏栏，`F6` 直达）作为 `pinned` 分组置顶，其次“常去”，再“最近使用”；最多 8 条地点、4 个 chips | `dialog_jump.cpp` `BuildPlaceRows()`、v1.0.58 release notes |
| 模糊搜索 | 跳转栏搜索框先匹配 Pulse 已知目录（精确名 > 名称前缀 > 词前缀 > 子串 > 全拼 > 全拼其他位置 > 首字母），再查 PulseIndex 全盘索引（Open 对话框里也可列文件）；保存/文件夹选择器只列文件夹；最多 6 行 | `jump_match.h`、`dialog_jump.cpp` `BuildSearchRows()` |
| 目录历史来源 | 只记“通过 Pulse 的跳转动作”；**不记录用户在对话框里手动导航后的目录**。仓库中的 PR #484 描述明确写 “This change does not add tracking of manual Open/Save history” | `jump_history.cpp`、[PR #484](https://github.com/jimmgreen/pulse/pull/484) |
| 已知问题 | issue #495（open）：用户反馈跳转栏默认会遮住对话框，且不随窗体移动（附截图）；代码里已有 `LOCATIONCHANGE → Place()` 的跟随逻辑，实际效果仍需实机确认 | [issue #495](https://github.com/jimmgreen/pulse/issues/495)、`dialog_jump.cpp` |
| 技术栈 | C++20、Win32、Direct2D、DirectComposition；CMake 3.25+ / VS2022 v143；Windows 10/11 x64，另发 Windows 8.1 兼容版 | README |
| 分发 | GitHub Releases 提供 `.exe` 安装包 + 自带更新器（更新清单签名，下载源 ghproxy / gh-proxy / GitHub）；Apache-2.0 开源；**仓库未体现** Microsoft Store 上架，也**未体现**安装包的 Authenticode 签名细节 | README、`.github/workflows/release.yml` |

**对 GoToFinder 的意义：**

- 它证明“对话框下方/侧边挂一条跳转栏 + 搜索 + 收藏/最近 + 按 App 排序”这套交互在真实产品里成立（v1.0.58，2026-10-27 发布）。
- 但它**没有做**本项目最核心的第 1 条：没有“按 App 记住上次目录并自动跳过去”，也不读取对话框当前目录。它的“自动跳转”只是“跳到 Pulse 当前文件夹一次”，默认关闭。
- 它的实现是 Win32 窗口消息 + `SendInput`，与 macOS 的 AX + 合成 `⌘⇧G` 属于两套完全不同的机制；**不能把它的实现当作 macOS 可行性证据**，只能当作产品行为参考。

### 2.5 对比总表

| 维度 | Listary (Win) | Pulse (Win) | Default Folder X | PathPal | GoToFinder（目标） |
|---|---|---|---|---|---|
| 对话框联动 | 下方 Quick Switch 条 | 对话框下方跳转栏 | 工具栏 | 侧边浮层 | 侧边非激活浮层 |
| 自动跳转 | 从 Explorer 切回时自动 | 可选，仅跳到当前文件夹一次 | 按 App 默认目录 | 不自动，点击跳 | 默认开启：P0 Finder 最后激活目录 → P1 按 App 记忆（可关/可调） |
| 最近目录 | 有，去重 | frecency + 按 exe 加权 | 有 | 有 | 有，frecency + 按 App |
| 收藏 | 有 | Quick access / 收藏栏（F6） | 有 | 有 | 有，支持快捷键 |
| 当前文件夹信号 | Explorer 当前目录（`Ctrl+G`） | Pulse 打开的文件夹 chips + `Ctrl+G` | 有 | Finder 窗口阴影点击 | Finder 窗口列表 + `⌃⌥F` |
| 模糊路径搜索 | 有 | 跳转栏搜索 + 拼音 + 索引 | 有 | `⌘L` | V1：`⌃⌥L` |
| 全盘文件搜索 | 有 | 有（PulseIndex） | 无 | 无 | 不做 |
| 权限 | Windows 无 macOS 式授权 | 无 macOS 式授权；跳过提权进程 | AX + 自动化 + 屏幕录制 + FDA | AX + 自动化 + 可选 FDA | AX + PostEvent + 可选自动化/FDA |
| 分发 | Windows | Windows 安装包 + 自更新 | 非 MAS | 非 MAS | 非 MAS（Developer ID + 公证） |

> Pulse 与 Listary 均为 Windows 产品，其“权限”列描述的是 Windows 的完整性级别/提权模型，不能与 macOS 的 TCC 直接类比。

---

## 3. 技术可行性结论

### 3.1 方案总表

| # | 方案 | 能识别面板？ | 能改变面板目录？ | 结论 |
|---|---|---|---|---|
| A | Accessibility 监听 + 合成 `⌘⇧G` + AX 写路径 | ✅ 能（窗口/Sheet 通知 + AX 属性） | ✅ 能（借面板内建 Go to Folder） | **主方案** |
| B | 纯 AX（找 `AXGoToFolder` 动作/直接写目录属性） | ✅ 能 | ❌ 不能 | 不存在该公开动作；面板不暴露可写目录属性 |
| C | 纯 CGEvent（盲发 `⌘⇧G` + 键入路径） | ❌ 不能可靠识别 | ⚠️ 能但脆弱 | 只能作为 A 的输入兜底 |
| D | Finder Sync Extension | ⚠️ 能观察到面板浏览的目录 | ❌ 不能 | 可做辅助信号（当前目录），不能跳转 |
| E | FileProvider Extension | ❌ | ❌ | 只服务自有云盘域，与任意 App 面板无关 |
| F | QuickLook 插件 | ❌ | ❌ | 只做预览 |
| G | AppleScript / System Events UI Scripting | ✅ 能（本质同一 AX 层） | ✅ 能（但更慢、更脆） | 仅用于读 Finder 窗口，不用于跳转 |
| H | 代码注入 / SIMBL / mach_inject | ✅ 理论可 | ✅ 理论可 | SIP + Hardened Runtime + 库验证阻止；不合规，放弃 |
| I | 公开 AppKit API（设置别人面板 `directoryURL`） | ❌ | ❌ | 仅面板所属进程可调用 |

### 3.2 主方案 A：完整机制

#### 3.2.1 识别面板

**✅ 已验证（本机 macOS 15.8）：**

- 面板顶层窗口在宿主 App 的 AX 树中可见：
  - `AXRole = AXWindow`
  - `AXSubrole = AXStandardWindow`
  - `AXTitle = Open` / `Save`
  - **`AXIdentifier = open-panel` / `save-panel`**（本机自建面板实测通过；第三方 App 需在 M0 复验；见 `work/experiments/open2.txt`、`save2.txt`）
  - `AXPosition` / `AXSize` 可读，用于把浮层贴到对话框旁
- 未授权 AX 时，面板内容子元素返回 `kAXErrorAPIDisabled (-25211)`（✅ 实测）；同机每个面板对应一个 `com.apple.appkit.xpc.openAndSavePanelService` 实例（✅ 实测），因此内部控件需要跨进程 AX 读取（⚠️ 机制推断）。

**📚 有据可查 + 已验证的监听方式：**

- 对每个普通 App（`NSWorkspace.runningApplications` 中 `activationPolicy == .regular`）创建 `AXObserver`。
- 注册：
  - `kAXWindowCreatedNotification`
  - `kAXSheetCreatedNotification`
- 通知回调里拿到的 element 可能还不是完整面板，需要短间隔重试（PathPal 使用 0.05 / 0.15 / 0.3 / 0.8 / 1.5 秒）。
- 额外兜底：监听 `kAXUIElementDestroyedNotification` 或 0.5s 轮询判断面板关闭。

**识别优先级（建议）：**

1. `AXIdentifier` 命中 `open-panel` / `save-panel` → 直接判定。
2. `AXRole == AXSheet` / `AXSubrole == AXSheet`，且包含 `AXButton` 标题为 Open/Save/Cancel（或本地化等价物）。
3. 窗口标题匹配 `Open` / `Save` / `Save As`（**不要只依赖英文标题**，中文系统可能是“打开/存储/另存为”）。
4. 按钮标题集合命中：`Cancel` + (`Open` / `Save` / `Export` / `Upload` / `Choose`)；需同时支持中文本地化词。

> 重要修正：PathPal 的分类器只用英文按钮标题，在中文系统上可能失效。GoToFinder 应以 `AXIdentifier` 为主，按钮/标题只做兜底，并建立本地化词表。

**排除项：**

- Finder 自身窗口不监听（避免把自己人当对话框）。
- 系统级窗口（`AXRole = AXSystemDialog` 等）与权限弹窗不处理。
- 浏览器内嵌的“上传”条、网页自绘弹窗不处理（没有标准按钮组合）。
- 尺寸过小（< 240×120）的临时条排除。

#### 3.2.2 跳转

**关键结论：不存在 `AXGoToFolder` 这一 AX 动作。** AX 的标准动作集合是 `AXPress`、`AXShowMenu`、`AXConfirm`、`AXCancel`、`AXIncrement` 等（[AXActionConstants](https://developer.apple.com/documentation/applicationservices/axactionconstants)）。跳转必须借面板自带的 “Go to Folder” 表单：

```
1. 确认目标 App 仍在前台、面板仍存在（AX 查询）
2. 若物理修饰键仍被按住，等待释放（最多 ~900ms）
3. 合成 ⌘⇧G：CGEvent(keyboardEventSource: nil, virtualKey: 5 /* G */, keyDown: true/false)
   flags = [.maskCommand, .maskShift]
   post(tap: .cghidEventTap)
4. 轮询 system-wide 的 kAXFocusedUIElementAttribute（每 100ms，最多 ~3s）
5. 找到焦点元素后确认：
   - AXRole ∈ {AXTextField, AXComboBox, AXTextArea}
   - 与按键前的焦点元素不同（CFEqual 比较）
6. AXUIElementSetAttributeValue(focusedElement, kAXValueAttribute, path)
7. 成功 → 150ms 后发 Return（keycode 36）
   失败 → 发 ⌘A 全选 → Unicode 逐段输入路径 → 200ms 后 Return
```

**✅ 有据可查：** 该流程与 PathPal `DialogNavigationService.swift` 的实现一致（含“等修饰键释放”“system-wide 焦点元素”“AXSetValue 失败回退键入”）。**🧪 待实测：** 在目标 macOS 与目标 App 上的成功率、时序、焦点竞争。

**真实可用的 attribute / action / notification 清单：**

| 名称 | 类型 | 用途 | 需 AX 授权 | 沙盒内 | SIP 影响 | 状态 |
|---|---|---|---|---|---|---|
| `AXUIElementCreateApplication(pid)` | 函数 | 取目标 App 的 AX 根元素 | 是 | ❌ 被拒 | 无 | 📚 |
| `kAXWindowsAttribute` / `kAXFocusedWindowAttribute` | attribute | 找面板窗口 | 是 | ❌ 被拒 | 无 | ✅ |
| `kAXRoleAttribute` / `kAXSubroleAttribute` / `kAXTitleAttribute` | attribute | 识别窗口/Sheet | 是 | ❌ 被拒 | 无 | ✅ |
| `kAXIdentifierAttribute` | attribute | 读 `open-panel` / `save-panel` | 是 | ❌ 被拒 | 无 | ✅ 本机自建面板 |
| `kAXPositionAttribute` / `kAXSizeAttribute` | attribute | 浮层定位 | 是 | ❌ 被拒 | 无 | ✅ |
| `kAXChildrenAttribute` | attribute | 遍历按钮/字段 | 是 | ❌ 被拒 | 无 | ✅（未授权返回 -25211） |
| `kAXSheetsAttribute` | attribute | 取 Sheet 形态面板 | 是 | ❌ 被拒 | 无 | ⚠️ 独立面板不支持；Sheet 🧪 |
| `kAXDocumentAttribute` | attribute | 候选：当前目录 URL | 是 | ❌ 被拒 | 无 | 🧪 本次 nil |
| `kAXFocusedUIElementAttribute`（system-wide） | attribute | 定位 Go to Folder 输入框 | 是 | ❌ 被拒 | 无 | 📚 |
| `kAXValueAttribute` | attribute（可写） | 把路径写入输入框 | 是 | ❌ 被拒 | 无 | 📚 |
| `kAXPressAction` | action | 按 Open/Save/Cancel 按钮 | 是 | ❌ 被拒 | 无 | 📚；不能替代 Go to Folder |
| `kAXWindowCreatedNotification` | notification | 新窗口出现 | 是 | ❌ 被拒 | 无 | 📚 |
| `kAXSheetCreatedNotification` | notification | 新 Sheet 出现 | 是 | ❌ 被拒 | 无 | 📚 |
| `kAXUIElementDestroyedNotification` | notification | 面板关闭 | 是 | ❌ 被拒 | 无 | 📚 |
| `kAXFocusedUIElementChangedNotification` | notification | 焦点变化（辅助定位输入框） | 是 | ❌ 被拒 | 无 | 📚 |
| `AXGoToFolder` | action | —— | —— | —— | —— | ❌ **不存在** |
| `AXPathField` | attribute | —— | —— | —— | —— | ❌ 未找到该公开属性；🧪 内部确认 |
| `AXFilenameField` | attribute | —— | —— | —— | —— | ❌ 未找到该公开属性；实际是 `AXTextField` + `AXValue` |
| `CGEvent.post` / `CGEventPostToPid` | 事件 | 发 `⌘⇧G` / Return / 键入 | PostEvent | ⚠️ 机制可申请，本用例被沙盒规则禁止 | 无 | 📚 |
| `NSSavePanel.directoryURL` | AppKit API | 当前显示目录 | 否 | 可用（仅本进程） | 无 | 📚，不能跨进程 |

> SIP 本身不拦截 AX 读取/写入；它拦截代码注入与受保护路径修改。Hardened Runtime 同样不拦截 AX，但会阻止向其他 App 注入库。因此“注入自定义视图”不可行，AX + 合成事件可行。

**时序风险：**

- `app.activate()` 是异步的，立即发键会打到旧前台 App。自动跳转场景面板已经在前台，不必 activate；手动点击浮层时需要让目标 App 重新成为前台（工程阶段已改用非激活 `NSPanel` + `orderFrontRegardless`，并加了 `--probe-overlay` 探针；人工点击验证见 §3.8）。
- 用户按住 `⌘/⇧/⌃/⌥` 时，合成事件会带上物理修饰键，导致 `⌘⇧G` 变成别的组合；必须先等释放。
- Secure Input（密码框）会拦截合成事件；检测 `IsSecureEventInputEnabled()`，为真则跳过并提示。
- 面板刚创建时 AX 子树尚未完成，过早发键会丢；需重试 + 确认焦点已在面板。
- 快速连续点击多个候选，必须做“导航代际”控制（generation token），否则会叠加多条轮询/按键链（PathPal 已踩过这个坑）。

#### 3.2.3 读取“当前目录”（自动跳转质量的关键）

**这是本项目最不确定的一点，必须作为 P0 Spike（S2）。**

候选方法：

| 方法 | 能拿到什么 | 状态 |
|---|---|---|
| `AXDocument` | 可能是当前目录 file URL | 🧪 本次实验中为 nil（未授权 AX，不能据此判定无此属性） |
| “Where:” 弹出按钮 `AXValue` | 当前目录的**显示名**（如 `Documents`），不是完整路径 | 📚（[Keyboard Maestro 论坛](https://forum.keyboardmaestro.com/t/how-do-i-programmatically-access-the-open-choose-file-dialog-folder-name/51327)） |
| 面包屑/路径栏 AX 元素 | 可能逐级给出完整路径 | 🧪 需授权后 dump 内部层级 |
| `AXPathField` | —— | ❌ 未找到该公开属性；🧪 内部层级确认 |
| Finder Sync `beginObservingDirectoryAtURL` | 面板正在浏览的目录 | 📚 官方文档；🧪 归属到具体面板 |
| OCR 截图面包屑 | 完整路径 | 不推荐：需屏幕录制、慢、易错 |

**如果 S2 失败，自动跳转的降级设计：**

- 只用“按 App 记忆”：记录用户上次**通过 GoToFinder 跳转到**的目录，作为该 App 的默认目标。
- 首次使用某 App 不自动跳，只弹建议。
- “当前目录”只用于**抑制误跳**：用 `Where` 的显示名与目标目录最后一段比较；同名则不跳。
- 设置里提供“只在同一 App 连续使用时自动跳”的保守模式。
- **质量代价要如实说明：** 读不到当前目录时，记忆只能来自“GoToFinder 的跳转动作”，用户手动导航后的最终目录不会被学习；这会让自动跳转在几次之后变“钝”。因此 S2 不是锦上添花，而是决定自动跳转上限的关键实验。

**Pulse 不能为 S2 提供证据：** Pulse（Windows）同样不读取对话框当前目录，其 PR #484 还明确写着“不增加手动 Open/Save 历史记录”，只记录经自己跳转的动作。这说明该信息缺口并非 macOS 独有，但也说明没有现成的跨平台答案，S2 仍必须按附录 B 实机验证。

#### 3.2.4 数据源：目录历史

| 数据源 | 内容 | 可靠性 | 成本/权限 | 用途 |
|---|---|---|---|---|
| 自建 SQLite | 每次跳转、收藏点击、面板打开（若可读） | 高（自己写入） | 无 | 主数据源 |
| Finder 窗口（AppleScript） | 当前打开的 Finder 窗口路径与窗口 bounds | 高 | Automation 授权 | 浮层“打开的窗口” |
| `com.apple.finder` → `FXRecentFolders` | Finder“前往 > 最近使用的文件夹”，bookmark + name | 中 | 无需 FDA（✅ 本机可读） | 冷启动种子 |
| `NSGlobalDomain` → `NSNavRecentPlaces` | 旧版面板最近位置 | 低（本机不存在） | 无 | 不采用为主源 |
| `sharedfilelist` `.sfl4` | Finder 边栏收藏、最近文档 | 高 | **Full Disk Access**（✅ 未授权时目录 Operation not permitted） | 可选导入 |
| Finder Sync 扩展 | 面板浏览目录 | 🧪 | 需用户启用扩展 | 可选当前目录信号 |
| Spotlight 元数据 | 最近使用文件 | 中 | 无 | 不做（与目录无关） |

**结论：MVP 以“自建记录 + Finder 窗口 + FXRecentFolders 种子”为主；FDA 只用于可选的边栏收藏导入，不作为启动必需。**

### 3.3 其它入口为什么不行

#### Finder Sync Extension

官方文档写明：系统会为 Open/Save 对话框创建额外的 Finder Sync 扩展实例，并调用 `beginObservingDirectoryAtURL:`（[App Extension Programming Guide](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html)）。

- ✅ 可以观察：对话框正在浏览哪个目录。
- ❌ 不能做：改变对话框目录、在对话框里加按钮、拦截打开/保存动作。
- 额外成本：需要用户在“系统设置 > 登录项与扩展”里启用；扩展本身沙盒化；拿到的目录难以精确归属到某个 App 的某个面板。
- 定位：V2 可选的“当前目录增强信号”，不是主方案。

#### FileProvider Extension

只服务于你自己的云盘/同步域；无法介入系统其他 App 的 NSOpenPanel。❌

#### QuickLook 插件

只能预览文件，不能拦截对话框。❌

#### 代码注入

SIP 保护系统进程，Hardened Runtime + Library Validation 阻止向其他 App 注入动态库；SIMBL 类方案在现代化 macOS 上不可行，也不符合分发合规。❌

#### 公开 API

`NSSavePanel.directoryURL` 只在面板所属进程内可写（[Apple 文档](https://developer.apple.com/documentation/appkit/nssavepanel/directoryurl)）。没有跨进程公开 API。❌

### 3.4 权限矩阵

| 权限 | 系统名称 / TCC | 用途 | 必须？ | 沙盒内可用？ | MAS 可用？ | 申请方式 | 拒绝后的表现 |
|---|---|---|---|---|---|---|---|
| 辅助功能 | Accessibility | 跨 App 读 AX、监听窗口、写 Go to Folder 输入框 | **是** | ❌（官方列为禁止活动） | ❌ | `AXIsProcessTrustedWithOptions` 弹引导 + 深链 | 无法识别/无法跳转；`-25211` |
| 合成事件 | PostEvent（`CGPreflightPostEventAccess`） | 发送 `⌘⇧G`、Return、Unicode 输入 | **是** | ⚠️ 机制上可申请，但“在 Open/Save 对话框模拟输入”被沙盒规则禁止 | ❌ | `CGRequestPostEventAccess` | `⌘⇧G` 不生效 / 只读浮层 |
| 自动化（Finder） | Automation / Apple Events | 读 Finder 窗口路径、窗口 bounds；打开 Finder | 建议（浮层“窗口”与 `⌃⌥F` 需要） | ⚠️ 需 `com.apple.security.automation.apple-events`，且只能定向 Finder | ⚠️ 可申请但功能仍受 AX 限制 | `osascript` 触发首次系统弹窗 + `NSAppleEventsUsageDescription` | 浮层少一块；“跳 Finder 当前目录”不可用 |
| 完全磁盘访问 | Full Disk Access | 读 `sharedfilelist` 导入 Finder 收藏 | 可选 | 可（需用户授权） | ⚠️ 可申请 | 深链 `Privacy_AllFiles` | 仅“导入收藏”不可用 |
| 输入监控 | Input Monitoring | 监听全局按键（CGEventTap） | 不需要 | — | — | 用 Carbon `RegisterEventHotKey` 可避开 | 无影响 |
| 屏幕录制 | Screen Recording | 截图遮挡菜单/判断深色 | 不需要 | — | — | 不使用 | 无影响 |

**说明：**

- ✅ Apple 文档明确沙盒禁止“Accessibility API in assistive apps”和“Simulating user input in Open and Save dialogs”。
- 📚 Apple 工程师论坛指出 PostEvent 是独立权限，且“机制上兼容沙盒”（[#730441](https://developer.apple.com/forums/thread/730441)），但本产品的**使用场景**仍被沙盒规则禁止，不能据此认为可上 MAS。
- ✅ 未授权 AX 时，跨进程 AX 调用返回 `-25211`（API disabled），这与本机实验一致。

### 3.5 分发结论

| 维度 | Mac App Store | Developer ID + 公证 |
|---|---|---|
| 核心功能 | ❌ 不可行 | ✅ 可行 |
| 沙盒 | 强制 | 可关闭 |
| Accessibility | 禁止 | 允许（用户授权） |
| 模拟输入到对话框 | 明确禁止 | 允许（用户授权） |
| 更新 | App Store | Sparkle / 自建 |
| 用户信任 | 高 | 需签名 + 公证 + 官网说明 |
| 结论 | 放弃 | **唯一选择** |

参考：PathPal FAQ 明确“Watching for dialogs and driving them requires Accessibility access and Finder scripting, which App Store sandboxing forbids”，DFX 同样走直发。

**取舍：**

- 放弃 MAS 的代价：没有商店流量、商店支付、商店自动更新；需要自己做 Developer ID 签名、公证、Sparkle 更新、官网/支付与隐私说明；用户首次打开会看到 Gatekeeper 的“已公证”提示（比未签名好，但仍不是商店背书）。
- 直发的好处：可以使用 AX 与合成事件；可以自由选择最低系统版本；可以快速迭代 AX 适配，不受审核周期影响。
- 团队若没有 Developer ID，可先用本地开发签名跑通；但 TCC 授权会随签名变化失效，正式分发前必须固定证书。

> 可选“MAS 轻量版”：只做收藏面板 + 复制路径 + 引导用户自己按 `⌘⇧G`，不碰对话框。价值有限，不建议 MVP 投入。

### 3.6 风险与降级路径

| 风险 | 影响 | 概率 | 降级/缓解 |
|---|---|---|---|
| 用户拒绝 AX/PostEvent | 核心功能全失效 | 中 | 首次引导解释；状态检测；提供“只读浮层 + 复制路径 + 手动 ⌘⇧G”模式 |
| macOS 升级改变 XPC 面板/AXIdentifier | 识别失败 | 中 | `AXIdentifier` + 角色 + 标题 + 按钮多级兜底；版本化诊断；灰度 |
| Secure Input 拦截合成事件 | 跳转无效 | 低 | 检测 `IsSecureEventInputEnabled()`，跳过并提示 |
| AXSetValue 被拒 | 路径写不进 | 中 | Unicode 逐段输入回退；再失败则提示手动 `⌘⇧G` |
| 焦点竞争 / 面板未就绪 | 按键打空 | 中 | 多级重试 + 焦点确认 + generation 代际控制 |
| 非原生对话框（Java/Qt/网页自绘） | 无法识别 | 中 | 明确提示“不支持该对话框”，不误发按键 |
| 中文/本地化标题导致分类失败 | 误判 | 中 | 主用 AXIdentifier；本地化词表；不依赖英文 |
| 签名变化导致 TCC 授权失效 | 更新后失效 | 中 | 固定 Developer ID 签名；更新后引导重新授权 |
| 频繁 AX 监听带来 CPU/耗电 | 用户反感 | 低 | 仅监听 regular App；面板关闭即停轮询；采样诊断 |
| 隐私担忧（记录目录） | 信任问题 | 中 | 全本地、无遥测、可清空、可导出、权限说明透明 |
| 自动跳转劫持用户意图 | 体验变差 | 中高 | 默认“有记忆才跳”；首次只建议；按 App 开关；撤销 |

**保底方案（S2 失败也能交付）：** 不做“读当前目录”的精细逻辑，MVP 仍以“按 App 记忆 + 浮层手动跳转 + 收藏/最近”为核心；自动跳转只在已有记忆的 App 生效，首次不跳。这样产品依然成立，只是自动化的“聪明程度”低一档。

### 3.7 与 Pulse 实现的对照：是否趋同、证据级别

| 问题 | Pulse 的做法 | 证据级别 | 对 GoToFinder 的结论 |
|---|---|---|---|
| 面板识别 | `SetWinEventHook` 前台钩子 + `#32770` 窗口类 + 控件 ID 判定 | ✅ 源码可见（`dialog_jump.cpp`） | 机制不可跨平台复用；macOS 仍用 AX 通知 + `AXIdentifier`，§3.2.1 不变 |
| 跳转方式 | 写文件名框 + `WM_COMMAND IDOK`（旧）/ `Alt+D` 地址栏 + `SendInput` 回车（现代） | ✅ 源码可见 | **不趋同**；macOS 无等价控件消息，仍走 `⌘⇧G` + AX 写值 + Return |
| 自动跳转目标 | 可选，跳到 Pulse 当前文件夹**一次**，默认关闭 | ✅ 源码可见 | 与我们的“按 App 记忆自动跳”**不是同一功能**；它更接近我们的 `⌃⌥F`（跳当前 Finder 目录） |
| 是否读取对话框当前目录 | 不读取；也不记录手动导航历史 | ✅ 源码 + PR #484 明确说明 | 不能作为 S2 的证据；S2 仍需实测 |
| 按 App 记忆 | 按 exe 名分别累计，只用于建议排序 | ✅ 源码可见 | 可作为数据模型的旁证；不构成 macOS 实现证据 |
| 收藏 / 最近 / 搜索 | Quick access 置顶 + frecency + 拼音/索引 | ✅ 源码 + release notes | 交互可参考；数据源需换成 Finder 与自建记录 |
| 权限 | 无 macOS 式辅助功能授权；靠完整性级别跳过提权进程 | ✅ 源码可见 | 说明权限模型由平台决定，不能推出 macOS 可免授权；§3.4 权限矩阵不变 |
| 分发 | Windows `.exe` + 自更新，Apache-2.0 | ✅ 仓库可见 | 与“非 MAS 直发”方向一致，但不构成 App Store 可行性证据 |

**结论：产品交互趋同，技术实现不趋同。** 具体说：

- **可作为“可用证据”的**：对话框挂栏的位置与结构、搜索/收藏/最近/按 App 排序的产品组合、自动跳转“只跳一次”的防打扰策略，以及“不追踪手动导航历史”这一已知缺口。这些都能在源码与 release notes 里对上。
- **明确不采用的做法**：Pulse 的“自动跳转默认关闭、目标只取 Pulse 当前文件夹”。用户实测明确要求“在 Finder 里激活其他目录后，选择器自动跳到最后激活的地址”，因此 GoToFinder 的 P0 是 Finder 最后激活目录，且默认开启。
- **只能算“产品描述/跨平台参考”的**：它如何识别对话框、如何写入路径。这些是 Win32 专有机制，macOS 上无法照搬，也不构成对 AX 方案的支持或否定。
- 因此 §3.1 的主方案、§3.4 的权限矩阵、§3.6 的降级路径均**不因 Pulse 改变**；Pulse 可以直接借鉴的是“每个新面板只跳一次”，以及把“跳到当前工作目录”作为显式快捷键；但默认值与目标来源按用户需求反转（默认开启、优先 Finder 最后激活目录）。

### 3.8 工程阶段（M0）实测记录（2026-11-03）

环境：macOS 15.8，Apple Silicon，Swift 6.1.2，仅 Command Line Tools（无 Xcode / XCTest 模块）。

| 验证项 | 状态 | 证据 / 结论 |
|---|---|---|
| 工程形态 | ✅ | SwiftPM 包 + 脚本组装 `.app`。理由：本机无 Xcode，`xcodebuild` 不可用；AX/CGEvent/NSPanel 仍走 AppKit，SwiftPM 只影响打包方式，不影响运行能力 |
| 构建 | ✅ | `swift build`、`swift build -c release --product GoToFinder`、ad-hoc `codesign` 均通过（构建命令与输出摘要见仓库 `README.md`） |
| 单元测试 | ✅ | 91/91 通过：frecency、路径去重/大小写/尾斜杠、面板识别、SQLite（去重/收藏/按 App 记忆/`finder_state` 独立表）、跳转引擎（可注入桥接，13 例，覆盖 7 种 AXError 码与回退）、多屏几何、Finder 路径解析（11 例）、自动跳转优先级（11 例） |
| 启动与本地库 | ✅ | `open dist/GoToFinder.app` 后进程存活；创建 `~/Library/Application Support/GoToFinder/gotofinder.sqlite`；日志写入 `~/Library/Logs/GoToFinder/` |
| 面板识别 → 浮层触发链路（自进程） | ✅ | `--test-dialog` 自动打开本进程的 `NSOpenPanel`；日志出现 `panel appeared pid=… app=com.gotofinder.app kind=open`，证明 `AXIdentifier=open-panel` 分类、监听、浮层触发链路可用（读本进程 AX 不需要全局授权）。**跨 App 识别仍需授权** |
| S2 读当前完整 POSIX 目录 | ✅ 实测 | `--verify-auto-jump` 在 TextEdit ⌘O 上读到面板当前目录（跳前 `~/Desktop/apple-hig`，跳后 `match=true` 为目标 B）。Finder 窗口侧 `AXDocument` 返回 `noValue`，改用“文件列表项 `AXURL` 取父目录”（`source=itemURL.parent`），空文件夹退 AppleScript |
| M0-1 面板内部 AX 层级 | ✅ | `--probe-panel` / `s2-*.txt` 可读到 `PathTextField`、路径栏与文件列表；Finder 窗口侧已由 `--probe-finder` 落盘完整 AX 树 |
| 多显示器定位 | ⚠️ 部分 | 几何算法已单元测试（右侧优先、左侧回退、可见区夹取、左右副屏）；本机仅 1 块 1470×956（缩放 2x）显示器，**真实双屏未实测**。`--probe-displays` 可随时复验 |
| 非激活 NSPanel 收鼠标 | 🧪 | 探针已实现：`GoToFinder.app/Contents/MacOS/GoToFinder --probe-overlay`。12 秒内先切到别的 App、再单击蓝色浮层，程序会打印是否收到点击以及是否抢焦点。**本机尚未人工点击，待执行一次** |
| 跳转引擎真实成功率 | ✅ 实测 | 13 个注入式单测全通过；真实跨进程实测 TextEdit ⌘O：`AXSetValue -> 0 success`、`readback=B`、`Return` 后面板目录复核 `match=true`。证据落盘 `~/Library/Logs/GoToFinder/auto-jump-*.txt` |
| 自动跳转策略 | ✅（产品决策 + 实测） | `autoJumpEnabled` 默认 `true`；P0 Finder 最后激活目录（默认 30 分钟新鲜度，可调）→ P1 `app_memory` → 无候选不跳；按面板 fingerprint 去重，每个对话框只跳一次；目标与面板当前目录相同则跳过。`--verify-auto-jump` 实测 A→B→TextEdit ⌘O 跳到 B（AXSetValue=0，回读=目标，跳后复核 match=true） |
| macOS 26/27 兼容 | 🧪 | 本机仅 15.8，未装 26.x，无法验证 |
| 最低系统版本 | ✅（仅配置） | `LSMinimumSystemVersion=14.0`，代码未使用 macOS 15+ 独有 API；实际运行验证仅在 15.8 完成 |

**S2 授权后的复测方式（一条命令）：**

```bash
dist/GoToFinder.app/Contents/MacOS/GoToFinder --diagnose
# 或指定 pid：--diagnose --pid <目标App pid>
```

报告落在 `~/Library/Logs/GoToFinder/s2-<timestamp>.txt`，同时打印到终端。判定标准：在 `AXDocument` 或面包屑/路径控件中能看到完整 POSIX 路径（以 `/` 开头、且能 `opendir`），即 S2 成功；只有显示名（如 `Documents`）则按 §3.2.3 的降级设计处理。

> ✅ 签名已稳定：`GoToFinder Self-Signed`（设计需求 = identifier + 证书根），重建只改 cdhash，
> 不会把 App 当成“新 App”，**不需要重新授权**。ad-hoc 签名阶段“移除后重新添加”的坑已不再适用。
>
> ⚠️ TCC responsible process：在终端里直接跑 CLI 可能打印 `ax=false`（归因到终端/IDE）；
> 用 `open -n dist/GoToFinder.app --args …` 启动的实例才是 `ax=true`。以运行实例日志为准。

**本轮「记忆功能不起作用」的收尾（2026-11-03）：**

- 写入侧根因：旧构建没有 Finder 跟踪；`app_memory` 只在成功跳转后写入，而自动跳转默认关闭 → 表全空。
  现在 `FinderDirectoryTracker` 随 App 常驻启动（与面板无关），Finder 目录写入独立的 `finder_state` 表。
- Finder 路径来源：实测窗口 `AXDocument` 返回 `noValue`、`AXURL` 返回 `attributeUnsupported`，
  改用“文件列表项 `AXURL` 取父目录”（`source=itemURL.parent`）；空文件夹退 AppleScript。
- 新增自证入口：`--watch-finder`（切一次目录即证明写入）、`--dump-memory`（打印四条链路内容与写入条件）、
  `--probe-finder`（打印路径候选与来源）、`--verify-auto-jump`（A→B→TextEdit ⌘O 全链路留证）。

**已知的实现边界（工程阶段确认）：**

- 没有辅助功能权限时，`PanelMonitor` 收不到任何面板事件，浮层不会出现——这是权限缺失的必然结果，不是 bug；设置页会显示权限状态。
- 浮层点击跳转依赖目标面板仍在前台；`DialogJumper` 在发键前校验前台 pid，不在前台直接返回 `.panelGone`，避免把按键打到别的 App。
- 跳转失败不会静默：浮层底部显示失败原因，并把目标路径复制到剪贴板，提示用户手动按 `⌘⇧G`。

---


## 4. 功能清单（P0 / P1 / P2）

> 优先级定义：P0 = MVP 必须；P1 = V1；P2 = V2/可选。
> 验收标准统一用 Given / When / Then 描述。

### P0（MVP）

#### F0-1 首次启动与权限引导

- **用户故事：** 作为新用户，我打开 App 后能清楚知道它要什么权限、为什么、怎么开，并且不会在没授权时假装能用。
- **验收标准：**
  - Given 首次启动，When 进入欢迎页，Then 显示 4 张权限卡（Accessibility / PostEvent / Finder 自动化 / Full Disk Access 可选），每张有“为什么要这个权限”和“打开设置”按钮。
  - Given 点击“授予辅助功能”，When 系统弹窗出现，Then 只弹一次；用户拒绝后显示“未授权”状态与重试入口，不循环弹窗。
  - Given 授权完成，When 点击“重新检测”，Then 状态变为绿色，并出现“打开测试面板”按钮。
  - Given 未授权 AX，When 使用 App，Then 浮层显示“需要辅助功能才能跳转”，不发送任何合成按键。

#### F0-2 面板识别

- **用户故事：** 作为用户，我在任意使用标准 Open/Save 面板的 App 里打开对话框，GoToFinder 都能识别到它。
- **验收标准：**
  - Given TextEdit/Pages/Safari/VS Code 打开 Open 或 Save 面板，When 面板出现，Then 1.5 秒内检测到（典型 <500ms），并记录 App、类型（open/save）、窗口 bounds。
  - Given 中文系统，When 面板标题为“打开/存储”，Then 仍能通过 `AXIdentifier` 正确识别。
  - Given 面板关闭，When 用户取消或完成，Then 2 秒内浮层收起且状态清理。
  - Given 非标准自绘对话框，When 打开，Then 不误判、不发送按键。
  - Given 同时存在主窗口和 Sheet，When 打开，Then 只处理最前面的那个面板。

#### F0-3 跳转引擎

- **用户故事：** 作为用户，我点击一个目录后，当前文件对话框立刻切换到该目录，文件名输入不丢。
- **验收标准：**
  - Given 面板已识别，When 选择目标目录，Then 在 1.5 秒内完成跳转；成功率在常用 App 上 ≥ 95%（单机 20 次抽样）。
  - Given 用户仍按着修饰键，When 触发跳转，Then 等待释放后再发送，不出现错误组合键。
  - Given AXSetValue 失败，When 触发跳转，Then 自动回退 Unicode 输入，仍能完成。
  - Given 面板已关闭或目标 App 不在前台，When 触发跳转，Then 中止并提示，不发送按键。
  - Given 连续快速点击 3 个目录，When 最后一个生效，Then 只跳到最后一次，不叠加。
  - Given Secure Input 开启，When 触发跳转，Then 跳过并提示“当前处于安全输入状态”。

#### F0-4 对话框浮层

- **用户故事：** 作为用户，对话框出现时我能在旁边看到“打开的 Finder 窗口 / 收藏 / 最近”，不用回到主窗口操作。
- **验收标准：**
  - Given 面板出现，When 浮层显示，Then 定位在对话框右侧（空间不足时下方），不遮挡文件名输入框和 Open/Save 按钮。
  - Given 浮层显示，When 用户点击浮层，Then 目标 App 不失焦（使用非激活 NSPanel；若系统限制则回退为“点击后重新激活目标 App”）。
  - Given 列表行，When 单击，Then 右侧预览该目录内容摘要；When 双击，Then 执行跳转。
  - Given 浮层显示，When 对话框移动/缩放，Then 浮层跟随或自动收起，不出现错位残影。
  - Given 前台有一个 Finder 窗口，When 按 `⌃⌥F`，Then 对话框跳到该 Finder 窗口的目录。
  - Given 无候选，When 显示，Then 有空状态文案与“添加收藏”入口。

#### F0-5 收藏

- **用户故事：** 作为用户，我可以把常用目录固定下来，并用一个快捷键跳到它。
- **验收标准：**
  - Given 任意目录，When 选择“添加到收藏”，Then 出现在浮层与主窗口收藏列表。
  - Given 收藏列表，When 拖拽排序，Then 顺序持久化。
  - Given 收藏项，When 按 `⌃1–9`，Then 跳到对应收藏（仅浮层可见时生效）。
  - Given 收藏目录被移动/重命名，When 解析 bookmark，Then 仍能定位；失败则标记“失效”并可移除。
  - Given 删除收藏，When 确认，Then 从列表移除但不删除目录本身。

#### F0-6 目录历史

- **用户故事：** 作为用户，我能看到最近用过的目录，并按“常用 + 最近”排序。
- **验收标准：**
  - Given 每次成功跳转/收藏点击，When 完成，Then 写入一条 visit（含 App bundle id、时间、来源）。
  - Given 同一路径多次访问，When 列表展示，Then 只出现一条，次数累加。
  - Given 最近列表，When 排序，Then 按 frecency（近 7 天半衰）+ 频率，收藏置顶。
  - Given 历史记录，When 用户清空，Then 数据库清空但收藏保留。
  - Given 已删除目录，When 启动/刷新，Then 自动过滤或标记失效。

#### F0-7 智能自动跳转

- **用户故事：** 作为用户，我在 Finder 里刚切到某个目录，切到 TextEdit 按 ⌘O，面板应自动落到那个 Finder 目录；没有 Finder 目录时退到我上次在这个 App 用的目录。
- **优先级（写进设置界面）：**
  - **P0**：最近一次在 Finder 里激活的目录（默认 30 分钟内有效，阈值可调 1–1440 分钟）。
  - **P1**：该 App 的历史记忆目录（`app_memory`）。
  - **P2**：收藏 / 最近目录（只由用户在浮层里手动选择，不参与自动跳转）。
  - 设置里可切换：Finder 优先 / App 记忆优先 / 仅 Finder / 仅 App 记忆。
- **验收标准：**
  - Given Finder 依次进 A→B，When 打开 TextEdit 的 ⌘O，Then 面板自动跳到 B，并落盘 `APPEAR / decision / AXSetValue 码 / 回读值 / Return / 跳转后复核`。
  - Given Finder 目录超过新鲜度且该 App 无记忆，When 打开面板，Then 不自动跳，只显示浮层。
  - Given 自动跳转执行，When 完成，Then 显示 3 秒非阻塞提示“已跳转到 X”，并提供“撤销”（仅当能读回原目录时可用）。
  - Given 用户在设置里关闭自动跳转，When 打开面板，Then 不自动跳。
  - Given 检测到 Secure Input / 修饰键按住 / 面板未就绪，When 自动跳转，Then 跳过本次，不报错。
  - Given 目标目录与面板当前目录相同（路径规范化后比较，不靠显示名），When 自动跳转，Then 跳过，避免无意义跳转。
  - Given 同一个对话框，When 已经自动跳过或用户手动导航，Then 本对话框内不再自动跳。

#### F0-8 设置

- **用户故事：** 作为用户，我能控制自动跳转、快捷键、历史保留、权限状态。
- **验收标准：**
  - Given 设置窗口，When 打开，Then 含 General / Favorites / History / Apps / Shortcuts / Privacy & Permissions 六个分区。
  - Given 修改设置，When 重启，Then 全部持久化。
  - Given 权限状态，When 查看，Then 显示实时状态与深链按钮。
  - Given 导出/清空数据，When 操作，Then 生成 JSON 或彻底删除本地数据库。

#### F0-9 失败与恢复

- **用户故事：** 作为用户，当跳转失败时我能知道原因，并能手动完成。
- **验收标准：**
  - Given 跳转失败，When 超时，Then 浮层显示“未能跳转”，给出“重试 / 手动 ⌘⇧G”两个操作。
  - Given 权限被撤销，When 启动，Then 明确提示，不静默失效。
  - Given 诊断模式，When 开启，Then 本地记录结构化日志（不含文件内容），可导出。

### P1（V1）

- **F1-1 模糊路径搜索（实现方案已改为 ⌥Space，2026-11-04 裁决）：** 无面板时用 ⌥Space 唤起全局浮层；输入 `fbm` 可匹配 `folder-buddy-mac-app`；↑↓ 选择；Return 跳转。
  - 不实现 `⌃⌥L` + Tab 补全。理由：`⌃⌥L` 属于系统输入源切换快捷键族（⌃⌥Space/⌃⌥L），长期冲突；面板出现时浮层已自动弹出，缺的只是无面板时的入口，已由 ⌥Space 覆盖；Tab 补全需要逐键扫盘，与“输入即过滤”和 p50 ≤ 75ms 冲突。验收改为：常用 20 个目录，3 键内命中 ≥ 90%（输入即过滤，无 Tab）。
- **F1-2 按 App 默认目录——已实现（2026-11-04）：** 设置页 Apps 列表可查看每 App 默认目录，`固定记忆` 后新跳转不再覆盖该 App 的默认目录；`自动跳转` 可按 App 关闭（关闭后该 App 面板不自动跳）。
- **F1-3 Finder 窗口阴影高亮：** 面板打开时高亮所有 Finder 窗口，点击窗口跳到其目录。需要 Automation 读 bounds；验收：多显示器下坐标正确，不挡对话框操作。
- **F1-4 菜单栏快速入口——已实现（2026-11-04）：** 菜单栏展开时动态重建“收藏 / 最近目录”子菜单（收藏在前、最近去重、每段最多 8 条，失效收藏不显示），点击用 Finder 打开目录。
- **F1-5 导入 Finder 收藏——已实现（2026-11-04）：** 设置页“从 Finder 导入…”读取 `.sfl4/sharedfilelist` 的 bookmark 数据；解析失败弹出可读提示，不静默、不阻塞启动。
- **F1-6 撤销自动跳转——已实现（2026-11-04）：** 自动跳转后 3 秒提示条提供“撤销”；读不到原目录时隐藏。撤销复用同一跳转链路，成功后同样复核 `panelDirAfter == target`，失败不弹误报。
- **F1-7 多显示器 / Stage Manager / 全屏适配——部分验证（2026-11-04）：** 真实环境只有单屏；`--probe-displays` 验证单屏几何，`--probe-displays --virtual` 用负坐标副屏验证跨屏落点（inside=true）。真实双屏/全屏仍未实测，作为已知未覆盖项保留。
- **F1-8 键盘全流程——已实现（2026-11-04）：** ↑/↓ 选择（含 ⌃⌥↑/↓ 修饰）、Return/⌃⌥↩ 跳转、⌃1–9 收藏、Esc 关闭浮层、过滤为空时空格显示目录信息。模式切换不抢焦点，键盘事件由本地监听统一分发。

### P2（V2）

- **F2-1 文件暂存架（File Drawer）——已否决（2026-11-04）：** 与 Finder 侧边栏/桌面暂存重复，需要常驻拖拽面板与跨进程文件协调，收益低于维护成本。
- **F2-2 Finder Sync 工具栏按钮——已否决（2026-11-04）：** 需要独立 Finder Sync 扩展 target、App Group 与额外签名/权限；跳转不依赖它，投入产出比低。
- **F2-3 Quick Look 预览——部分实现：** 空格在过滤为空时显示“目录信息浮层”（路径/是否存在/来源）；完整 Quick Look 已否决，因为它要求浮层抢焦点并激活 QLPreviewPanel，会破坏非激活浮层的键盘直达路径。
- **F2-4 收藏/设置 iCloud 同步——已否决（2026-11-04）：** 端到端加密、冲突合并与账号态处理成本高；产品定位是本地工具，默认不联网。
- **F2-5 本地化与 VoiceOver：** 中英双语已实现；浮层行已补 `accessibilityLabel/Value`（目录名 + 路径 + 缺失状态）。系统词保留英文按原设计。
- **F2-6 Sparkle 自动更新 + 崩溃日志本地收集：** 崩溃日志本地收集已实现（未捕获异常写入诊断日志，受日志开关控制）；Sparkle 已否决（2026-11-04）：需要 EdDSA 签名、appcast 托管与公证链路，当前是本地构建安装，无分发通道。

### 明确砍掉

| 功能 | 砍掉原因 |
|---|---|
| 全盘文件搜索 / 内容索引 | 成本高、与 Spotlight 重叠、偏离定位 |
| 应用启动器 | 与核心场景无关 |
| 注入对话框自定义控件 | SIP/Hardened Runtime 阻止；不可维护 |
| Mac App Store 版本 | 沙盒明确禁止核心能力 |
| 自绘皮肤 / 非原生视觉 | 违背“原生观感” |
| Windows 版 | 平台差异大，单点突破优先 |

---

## 5. 交互与界面草案

### 5.1 设计原则

1. **原生优先：** SwiftUI 控件 + `NSVisualEffectView` 材质；系统字体、系统色、SF Symbols；不做大面积自绘。
2. **不打断：** 浮层是非激活 `NSPanel`，点击不抢焦点；不做全屏遮罩；不用模态弹窗打断保存流程。
3. **一键可达：** 收藏有数字快捷键；最近列表默认选中第一项；键盘全程可操作。
4. **可解释：** 每个自动行为都有可见提示与撤销/关闭入口；权限说明写人话。
5. **克制的自动：** 首次不自动跳；有记忆才自动；按 App 可关。

### 5.2 关键界面清单

| 界面 | 形态 | 作用 |
|---|---|---|
| 欢迎/授权向导 | 独立窗口（首次启动） | 解释价值与权限，逐项授权 |
| 菜单栏图标 | `NSStatusItem` | 常驻入口、暂停监听、打开主窗口 |
| 跳转浮层 | 非激活 `NSPanel` + SwiftUI | 面板旁的候选列表与预览 |
| 目录预览卡 | 浮层内右侧/浮层弹出 | 单击预览目录内容摘要 |
| 主窗口 | 普通 `NSWindow`（可关） | 收藏 / 历史 / 按 App 记忆 / 设置 |
| 设置窗口 | SwiftUI `Settings` 或主窗口分区 | 自动跳转、快捷键、数据管理 |
| 提示条（Toast） | 浮层底部 | “已跳转到 X / 撤销 / 重试” |

### 5.3 跳转浮层（核心界面）

```
┌──────────────────────────────────────────────┐
│  OPEN PANEL · TextEdit                    ✕  │  ← 英文系统词 + 小号大写，视觉区分
│                                              │
│  WINDOWS                                     │
│  ● dev                        ~/dev          │
│  ● Design Assets              ~/Work/Design  │
│                                              │
│  FAVORITES                                   │
│  ★ 客户合同          ⌃1     ~/Work/Clients   │
│  ★ 素材库            ⌃2     ~/Design/Assets  │
│                                              │
│  RECENT                                      │
│  ○ 2026-Q4          2 小时前  ~/Work/2026-Q4 │
│  ○ screenshots      昨天     ~/Pictures/...  │
│                                              │
│  ┌ 预览 ─────────────────────────────────┐  │
│  │ 2026-Q4/  12 个文件夹 · 38 个文件       │  │
│  │ ▸ contracts  ▸ drafts  ▸ exports        │  │
│  └────────────────────────────────────────┘  │
│                                              │
│  ↑↓ 选择   ↩ 跳转   双击跳转   ESC 关闭     │
└──────────────────────────────────────────────┘
```

- 宽度约 300–340pt；行高 28–32pt；圆角 12；材质 `.popover` / `.underWindowBackground`。
- 位置：优先面板右侧 12pt；右侧空间不足放下方；再不足放左侧。
- 分组顺序：**WINDOWS → FAVORITES → RECENT**（离“用户当下意图”从近到远）。
- 行内容：图标、名称、父路径（次要色、截断中间）、可选时间/次数。
- 选中态：系统强调色左侧细条 + 浅色背景，不使用大面积高亮。
- 单击 = 预览（右侧预览卡或浮层内嵌下半区）；双击 = 跳转；Return = 跳转；Esc = 关闭。
- 数字快捷键 `⌃1–9` 只对收藏生效，避免误触。
- **键盘焦点策略：** 浮层有两种状态。**被动态**用非激活 `NSPanel`，鼠标可点但不抢焦点，保证文件名输入不断；**键盘态**由用户按 `⌃⌥G` 主动进入，浮层临时成为 key window，接收 `↑↓ / ↩ / Esc / ⌃1–9`，执行跳转前重新激活目标 App。若非激活面板在目标系统上无法稳定接收鼠标事件，回退为“点击浮层即进入键盘态”，并在 M0 实测确认。

### 5.4 视觉区分（对应用户偏好）

- **系统/功能词保留英文**：`OPEN`、`SAVE`、`WINDOWS`、`FAVORITES`、`RECENT`、`BACK`、`FUNCTION`、`GO TO FOLDER`。
- **呈现方式**：11pt、`Semibold`、字距 +0.5、全大写、次要色；必要时加浅色圆角胶囊底（`Color.secondary.opacity(0.12)`）。
- **中文描述用主文本**：目录名、说明句、空状态用系统正文，避免“全部英文”造成理解成本。
- 不翻译系统返回的按钮/字段名（如 `Open`、`Cancel`），但可在旁加中文提示；不改变系统控件本身。
- 颜色：仅用系统语义色（accent、secondary、separator），不引入品牌重色；收藏星标用系统黄色。

### 5.5 快捷键设计

| 快捷键 | 作用 | 范围 | 冲突/说明 |
|---|---|---|---|
| `⌃⌥G` | 打开/聚焦跳转浮层（手动） | 全局 | 避开 `⌘⇧G`（系统 Go to Folder）、`⌘G`（Find Again） |
| `⌃⌥F` | 跳到当前前台 Finder 窗口的目录 | 全局（需 Finder 自动化） | 对应 Listary `Ctrl+G`；可配置 |
| `⌃⌥↩` | 跳转到当前选中项 | 浮层键盘态 | 可配置 |
| `⌃⌥↑ / ⌃⌥↓` | 选择上一项/下一项 | 浮层键盘态 | 可配置 |
| `⌃1–9` | 跳到第 N 个收藏 | 浮层键盘态 | 可配置；避开系统截图等 |
| `⌃⌥L` | 模糊路径搜索 | 浮层/Finder | V1；避开 `⌘L` |
| `␣` | 预览选中目录 | 浮层键盘态 | 单击已是预览，空格为快捷 |
| `Esc` | 关闭浮层 | 浮层键盘态 | — |
| `⌘,` | 打开设置 | 全局（App 菜单） | 系统惯例 |

**冲突原则：** 默认值避开 macOS 系统快捷键与主流 App 快捷键；所有全局快捷键可改；注册失败时提示冲突。

### 5.6 首次启动授权引导

**页面结构（单页可滚动，按顺序展示）：**

1. **价值页**：“每次打开/保存文件，省掉 5–10 秒找目录。”一句说明 + 一个 3 秒动图/示意图。
2. **必需权限：Accessibility**
   - 文案：“GoToFinder 需要‘辅助功能’来发现文件对话框，并把它们切到你选的目录。它不会读取你的文档内容，也不会记录键盘输入。”
   - 按钮：`Open System Settings`（英文，符合偏好）；状态：未授权 / 已授权。
3. **必需权限：PostEvent（合成按键）**
   - 文案：“macOS 没有公开 API 可以让第三方切换文件对话框，所以 GoToFinder 会模拟一次 `⌘⇧G` 并输入路径。这个权限只用于这一步。”
   - 按钮：`Request Access`；若系统把它合并到辅助功能列表，文案说明“可能出现在同一列表”。
4. **可选权限：Finder 自动化 / Full Disk Access**
   - Finder 自动化：“读取你打开的 Finder 窗口，让对话框直接跳到当前文件夹。”
   - FDA：“仅用于一次性导入 Finder 边栏收藏，可跳过。”
5. **完成页**：`Open a test panel`（用内置示例触发一次 TextEdit 打开面板）；`Start using GoToFinder`。

**授权细节：**

- 不自动连续弹窗；每个权限一个按钮，用户主动触发。
- 深链：
  - Accessibility: `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`
  - Automation: `...?Privacy_Automation`
  - Full Disk Access: `...?Privacy_AllFiles`
- 授权后需重启 App 才生效的项（如 FDA）明确说明。
- 未授权时 App 仍可打开主窗口管理收藏，但浮层显示禁用态。

### 5.7 主窗口（收藏/历史/按 App）

- 左侧边栏：`Favorites` / `History` / `Apps` / `Settings`（英文标签 + 中文说明，符合偏好）。
- 列表：表格（可排序、可搜索）；**单击行预览右侧详情，双击进入编辑**（沿用用户既有习惯）。
- 详情面板：路径、来源、最近访问、访问次数、所属 App、书签状态；按钮“在 Finder 中显示 / 设为收藏 / 删除记录”。
- 空状态：一句说明 + “从 Finder 添加”按钮。

### 5.8 深色模式 / 辅助功能

- 全部使用系统语义色与材质，自动适配深色。
- VoiceOver：浮层每行提供 `label`（目录名 + 完整路径）；跳转结果有 announcement。
- 减少动态效果：无自定义位移动画；跟随系统“减弱动态效果”。

---

## 6. 数据模型与本地存储

### 6.1 存储选型

- **SQLite（WAL）**，通过 GRDB.swift 或原生 SQLite3 封装。
- 位置：`~/Library/Application Support/GoToFinder/GoToFinder.sqlite`
- 非沙盒 App 直接使用真实用户目录；不写入容器。
- 附件：`backups/` 每日一份；`logs/` 诊断日志（默认关闭详细日志）。
- 不使用 Core Data / SwiftData：迁移与批量查询可控性更好，便于做 frecency 聚合。

### 6.2 表结构（建议）

```sql
-- 目录（去重后的规范路径）
CREATE TABLE folders (
  id            INTEGER PRIMARY KEY,
  path          TEXT NOT NULL,
  path_key      TEXT NOT NULL,     -- 规范化 + lowercased，用于去重
  volume_uuid   TEXT,
  display_name  TEXT NOT NULL,
  bookmark      BLOB,              -- 可选：应对移动/重命名
  created_at    INTEGER NOT NULL,
  updated_at    INTEGER NOT NULL,
  is_missing    INTEGER NOT NULL DEFAULT 0,
  UNIQUE(path_key, volume_uuid)
);
CREATE INDEX idx_folders_path_key ON folders(path_key, volume_uuid);

-- 访问流水
CREATE TABLE visits (
  id             INTEGER PRIMARY KEY,
  folder_id      INTEGER NOT NULL REFERENCES folders(id) ON DELETE CASCADE,
  app_bundle_id  TEXT,             -- 触发访问的 App
  app_name       TEXT,
  source         TEXT NOT NULL,    -- dialog_open | dialog_jump | favorite | finder_window | manual
  visited_at     INTEGER NOT NULL
);
CREATE INDEX idx_visits_time ON visits(visited_at);
CREATE INDEX idx_visits_app  ON visits(app_bundle_id, visited_at);

-- 按 App 记忆
CREATE TABLE app_memory (
  app_bundle_id  TEXT PRIMARY KEY,
  folder_id      INTEGER NOT NULL REFERENCES folders(id) ON DELETE CASCADE,
  last_used_at   INTEGER NOT NULL,
  use_count      INTEGER NOT NULL DEFAULT 1,
  auto_jump      INTEGER NOT NULL DEFAULT 1,   -- 该 App 是否允许自动跳
  pinned         INTEGER NOT NULL DEFAULT 0    -- 用户为 App 固定默认目录
);

-- 收藏
CREATE TABLE favorites (
  folder_id      INTEGER PRIMARY KEY REFERENCES folders(id) ON DELETE CASCADE,
  sort_order     INTEGER NOT NULL,
  shortcut_index INTEGER,           -- 1..9
  note           TEXT
);

-- 设置（也可用 UserDefaults，键值表便于导出）
CREATE TABLE settings (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
```

### 6.3 路径规范化与去重

- 写入前：`URL(fileURLWithPath:).standardizedFileURL`；可选 `resolvingSymlinksInPath()`（默认开启，避免别名重复）。
- 大小写：APFS 默认大小写不敏感；比较时用 `lowercased()` 生成 `path_key` 列（可加唯一索引），显示保留原始大小写。
- 卷：记录 `volumeUUID`；同一路径在不同卷不合并。
- 排除：`/`, `/System`, `/Library`, `/private/var`, `~/Library`, `~/Library/Containers`, `~/.Trash`, 临时目录（`/tmp`, `/private/var/folders`），以及用户自定义排除。
- 失效：路径不存在时 `is_missing = 1`，列表中置灰，7 天后自动清理（收藏不自动删）。

### 6.4 排序：frecency

```
ageDays   = (now - last_visited) / 86400
recency   = pow(0.5, ageDays / 7)          // 7 天半衰
frequency = log1p(visit_count)
score     = 0.55 * recency + 0.45 * (frequency / ln(1 + maxCount))
appBoost  = (app_bundle_id == 当前 App) ? 1.35 : 1.0
favBoost  = is_favorite ? 2.0 : 1.0
final     = score * appBoost * favBoost
```

- 查询时聚合 `visits`（按 folder + app），不额外维护分数列，避免漂移。
- 最近列表默认 12 条；收藏独立分组，不受分数影响。
- 同一路径在同一 App 的连续打开算 1 次（5 分钟内去抖），避免刷新/重开面板刷次数。

### 6.5 多 App 归属

- `app_bundle_id` 来自 `NSRunningApplication.bundleIdentifier`；无 bundle id 的（脚本、命令行）归为 `unknown`，不参与按 App 记忆。
- 显示名用 `localizedName`，仅展示，不作为主键。
- App 卸载后保留记忆 90 天，之后清理；用户可在 `Apps` 页手动删除。

### 6.6 数据来源写入规则

| 事件 | 写入 |
|---|---|
| 成功跳转 | visit(source=dialog_jump) + 更新 app_memory |
| 点击收藏 | visit(source=favorite) |
| 面板打开且能读当前目录 | visit(source=dialog_open)（权重较低，避免把“被动打开”当成用户意图） |
| Finder 窗口发现 | 仅作为浮层候选，不写 visit（避免污染），除非用户点击跳转 |
| 导入 FXRecentFolders | 作为冷启动种子，`source=manual`，权重 0.5 |

### 6.7 隐私与数据管理

- 全部数据本地；无账号、无网络（更新检查除外，可关闭）。
- 不记录文件名、文档内容；只记录目录路径与 App bundle id。
- 主窗口提供：导出 JSON、清空历史、清空全部数据、关闭诊断日志。
- 隐私说明放在首次启动与设置页，语气直白。

---

## 7. 分阶段实施计划

> 不给时间估算，只给可验证的里程碑与退出标准。

### Phase 0：技术验证（Spike）

**目标：** 在真实签名 App 上验证 S1–S7，确定“自动跳转”的可行边界。

| 里程碑 | 内容 | 退出标准 |
|---|---|---|
| M0-1 | 签名 App + 授权 AX，dump 面板内部 AX 全量属性 | 能列出文件名框、Where 弹出按钮、路径面包屑；记录每个 App 的差异 |
| M0-2 | 跳转引擎原型（`⌘⇧G` + AX 写值 + Return） | TextEdit / Pages / Safari / VS Code 各 20 次，成功率 ≥95%，P95 <1.5s |
| M0-3 | 当前目录读取实验（S2） | ≥4/5 App 能拿到完整 POSIX 路径；否则确定降级方案 |
| M0-4 | 中文/本地化识别实验 | 中文系统下 4/4 App 正确识别，不依赖英文标题 |
| M0-5 | macOS 目标版本矩阵（至少 15.x + 最新版） | `open-panel`/`save-panel` 仍可用；记录差异 |
| M0-6 | 安全输入 / 修饰键 / 多显示器 | 有明确跳过与降级，无错误按键 |

**工程阶段现状（2026-11-03）：** M0 的代码与诊断入口已落地（见 §3.8），`--diagnose` 一条命令即可产出 AX 树报告；M0-2 的真实成功率、M0-3 的 S2、M0-5 的版本矩阵仍需授予辅助功能后在真机上执行。

**Spike 交付物：** `work/experiments/` 下的脚本与原始 dump、一页结论（更新本文件 §3.2.3 与风险表）。

### Phase 1：MVP

**目标：** 一个可日常使用的版本，核心四件事：识别、跳转、浮层、记忆。

| 里程碑 | 内容 | 退出标准 |
|---|---|---|
| M1 | 工程骨架 + 菜单栏 + 授权向导 + SQLite | 首次启动可完成授权；数据可写入/读取；崩溃率 0 |
| M2 | 面板识别 + 跳转引擎 + 失败回退 | 5 个常用 App 手动跳转成功率 ≥95%；失败有提示 |
| M3 | 浮层 + 收藏 + 历史 + 预览 | 单击预览、双击跳转；收藏快捷键可用；最近列表排序正确 |
| M4 | 智能自动跳转 + 设置 + 撤销/诊断 | 有记忆才跳；首次不跳；按 App 可关；提示条可见 |
| M5 | 稳定性与兼容性收尾 | 通过 §7.4 测试矩阵；连续使用 8 小时无内存/CPU 异常 |

**MVP 完成定义（DoD）：**

- 在 TextEdit、Pages、Safari、VS Code、Preview 中，打开/保存面板均可识别并跳转。
- 用户首次安装后，无需文档即可完成授权并成功跳转一次。
- 拒绝任一权限时，App 不崩溃、不静默失效、不误发按键。
- 所有数据本地可清空；无网络请求（除可选更新检查）。

### Phase 2：V1

- 模糊路径搜索、按 App 默认目录、Finder 窗口阴影、菜单栏快速入口、导入 Finder 收藏、撤销完善、多显示器/Stage Manager 适配。
- 退出标准：模糊搜索 3 键命中 ≥90%；阴影窗口在多显示器坐标正确；FDA 导入失败不影响启动。

### Phase 3：V2

- 文件暂存架、Finder Sync 工具栏、Quick Look 预览、可选 iCloud 同步、本地化/VoiceOver、Sparkle 更新。
- 退出标准：每项均可独立开关；关闭后不影响 MVP 核心路径。

### 7.4 测试矩阵

| 维度 | 覆盖 |
|---|---|
| macOS | 15.x、26.x（及发布时最新版）；Apple Silicon + Intel（若支持） |
| App | TextEdit、Pages、Keynote、Preview、Safari、Chrome、VS Code、Xcode、Figma、Adobe PS、Electron 类 App |
| 面板形态 | 独立窗口、Sheet、另存为、导出、多选打开、目录选择 |
| 语言 | 简体中文、英文；本地化标题/按钮 |
| 显示 | 单屏/多屏、缩放、深色/浅色、全屏、Stage Manager |
| 输入 | 物理修饰键按住、Secure Input、输入法组合态、连续快速点击 |
| 异常 | 面板提前关闭、App 崩溃、权限撤销、目录被删、外接卷拔出 |
| 性能 | 空闲 CPU <1%、内存 <150MB、面板出现到浮层 <500ms |

---

## 8. 待定问题

1. **是否复刻 Pulse 的“跳到当前文件夹一次”作为显式动作？** 已按用户新需求给出结论：**不再作为默认行为复刻**。Pulse 是 Windows 文件管理器，“跳到当前文件夹”指它自己的活动目录；GoToFinder 把这件事升级为 P0 自动跳转（Finder 最后激活目录 + 新鲜度阈值），并保留 `⌃⌥F` 作为手动显式动作。
2. **自动跳转默认策略：** 已定：**默认开启**，P0 Finder 最后激活目录（30 分钟新鲜度，可调）→ P1 该 App 历史记忆；每对话框只跳一次，同目录不跳。用户仍可在设置里关闭、改阈值或切换优先级（见 §3.8 / F0-7）。
3. **当前目录能否可靠读取（S2）：** 已解决。面板侧可读到当前目录（`--verify-auto-jump` 跳后复核 `match=true`）；Finder 窗口侧 `AXDocument` 不暴露，改用文件列表项 `AXURL` 的父目录，空文件夹退 AppleScript（首次触发会弹一次自动化授权）。“原目录撤销”仍只在能读回面板当前目录时可用。
4. **最低系统版本：** 已定为 **macOS 14**（`LSMinimumSystemVersion=14.0`，代码未用 15+ 独有 API）；本机实际只在 15.8 运行验证，26.x 兼容性仍待测。
5. **App 名称与 Bundle ID：** 开发期暂定 `GoToFinder` / `com.gotofinder.app`；正式签名团队与 Sparkle 更新通道待定。
6. **分发与定价：** 官网直发 / Gumroad / 是否开源；是否提供免费试用。
7. **是否支持 Intel：** Universal Binary 会增加测试面；目标用户以 Apple Silicon 为主可先只发 arm64。
8. **浮层是否可非激活点击：** 代码已用 `.nonactivatingPanel` + `orderFrontRegardless` 实现；`--probe-overlay` 探针已就绪，**待人工执行一次确认**。若不行，采用“点击后重新激活目标 App”的方案。
9. **中文系统下系统词保留英文的范围：** 浮层标签按本规划；系统按钮/菜单是否也强制英文不现实，按系统语言显示。
10. **是否需要 Finder 右键 Service：** V2 再评估，避免 MVP 范围膨胀。
11. **无 Xcode 环境如何跑单测：** 当前用零依赖的可执行测试 target（`swift run GoToFinderKitTests`）；迁到 Xcode 后可改回 `.testTarget` 并用 `swift test`。

---

## 附录 A：本机实验摘要

环境：macOS 15.8 (24H23)，Apple Silicon，Swift 6.1.2。

| 实验 | 结果 | 文件 |
|---|---|---|
| 打开 NSOpenPanel，dump 自身 AX | `AXIdentifier = open-panel`，`AXTitle = Open`，`AXRole = AXWindow`，`AXSubrole = AXStandardWindow`；`AXSheets` 不支持（-25205）；内容子元素 -25211 | `work/experiments/open2.txt` |
| 打开 NSSavePanel，dump 自身 AX | `AXIdentifier = save-panel`，`AXTitle = Save`；内容子元素多数 -25211 | `work/experiments/save2.txt` |
| 检查授权 | `AXIsProcessTrusted() = false` | 终端输出 |
| 进程检查 | 面板对应独立 `com.apple.appkit.xpc.openAndSavePanelService` | `work/experiments/*.txt` |
| Finder 最近目录 | `defaults read com.apple.finder FXRecentFolders` 可读到 bookmark + name | 终端输出 |
| sharedfilelist | 未授权 FDA 时 `Operation not permitted` | 终端输出 |

> 说明：上述 dump 是在**未授权 AX** 的进程里做的，因此只能看到宿主进程顶层与少数本地子控件；面板内部的完整层级、当前目录字段需要在 M0-1 用已授权 App 重跑。

## 附录 B：复现实验

```bash
cd 2026-11-03/gotofinder-plan/work/experiments
swift axdump2.swift open2.txt open
swift axdump2.swift save2.txt save
```

授权后建议增加：
- dump `AXUIElementCopyAttributeNames` 于面板内部所有元素；
- 记录 `Where:` 弹出按钮的 `AXValue`；
- 记录 `AXDocument`；
- 记录 `kAXFocusedUIElementAttribute` 在 `⌘⇧G` 前后的变化；
- 统计 20 次跳转的成功率与耗时。

## 附录 C：关键来源

- Apple App Sandbox 限制：https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox
- Apple `NSSavePanel.directoryURL`：https://developer.apple.com/documentation/appkit/nssavepanel/directoryurl
- Apple `CGRequestPostEventAccess`：https://developer.apple.com/documentation/coregraphics/cgrequestposteventaccess()
- Apple `AXError`：https://developer.apple.com/documentation/applicationservices/axerror
- Apple `AXActionConstants`：https://developer.apple.com/documentation/applicationservices/axactionconstants
- Apple `AXNotificationConstants`：https://developer.apple.com/documentation/applicationservices/axnotificationconstants
- Apple Finder Sync 指南：https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html
- Apple 论坛（沙盒与 AX）：https://developer.apple.com/forums/thread/854711
- Apple 论坛（CGEvent/PostEvent）：https://developer.apple.com/forums/thread/724603
- Listary Quick Switch：https://help.listary.com/quick-switch
- Listary 快捷键：https://www.listarypro.com/docs/hotkeys/
- Listary V7：https://www.listary.com/v7
- Default Folder X：https://stclairsoft.com/DefaultFolderX/
- Default Folder X FAQ：https://stclairsw.com/DefaultFolderX/faq.html
- PathPal 官网：https://kevintang.xyz/apps/pathpal/
- PathPal 源码：https://github.com/NSEvent/path-pal-mac-app
- Pulse 仓库：https://github.com/jimmgreen/pulse
- Pulse Releases：https://github.com/jimmgreen/pulse/releases
- Pulse 对话框跳转实现：`src/app/dialog_jump.cpp`、`src/app/jump_history.cpp`、`src/app/jump_match.h`
- Pulse 手动历史缺口（PR #484）：https://github.com/jimmgreen/pulse/pull/484
- Pulse 跳转栏遮挡反馈（issue #495）：https://github.com/jimmgreen/pulse/issues/495
- “Where:” 弹出按钮读法：https://forum.keyboardmaestro.com/t/how-do-i-programmatically-access-the-open-choose-file-dialog-folder-name/51327
- Finder 最近位置：https://discussions.apple.com/thread/1841368
- NSNavRecentPlacesLimit：https://communities.apple.com/de/thread/255556664
