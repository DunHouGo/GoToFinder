# GoToFinder 技术调研笔记（工作材料）

> 日期：2026-11-03
> 本机：macOS 15.8 (24H23)，Apple Silicon（`swift 6.1.2`）
> 说明：本文件是过程材料，结论已汇总进 `../outputs/GoToFinder-功能规划.md`。

## 1. 证据分级

- ✅ 已验证：本机实验或官方文档原文可直接确认
- 📚 有据可查：官方文档 / 产品文档 / 公开源码可确认，但未在本机复现
- 🧪 待实测：需要授权辅助功能后跑专项实验
- ⚠️ 推测：基于机制推理，未证实

## 2. 本机实验

### 实验 1：NSOpenPanel / NSSavePanel 的 AX 顶层属性

脚本：`experiments/axdump2.swift`（自建 AppKit 程序，打开面板后 dump 自身进程的 AX 树）

运行：

```bash
swift experiments/axdump2.swift experiments/open2.txt open
swift experiments/axdump2.swift experiments/save2.txt save
```

原始输出：`experiments/open2.txt`、`experiments/save2.txt`

观察（✅ macOS 15.8）：

| 观察 | Open 面板 | Save 面板 |
|---|---|---|
| 顶层窗口 AXRole / AXSubrole | `AXWindow` / `AXStandardWindow` | `AXWindow` / `AXStandardWindow` |
| AXTitle | `Open` | `Save` |
| **AXIdentifier** | **`open-panel`** | **`save-panel`** |
| AXChildren 数量 | 9 | 19 |
| AXSheets | 不支持（-25205） | 不支持（-25205） |
| 内容子元素 | 全部 `-25211`（API disabled） | 文件浏览区 `-25211`；取消/确定按钮等 4 个子元素可读 |

结论：

1. 宿主 App 的 AX 树里能稳定看到面板**顶层窗口**，且 `AXIdentifier` 是非常强的识别信号。
2. 面板主体内容由独立 XPC 进程承载。实验时 `ps` 同时看到
   `com.apple.appkit.xpc.openAndSavePanelService`（每个面板一个实例）。
   未授权 Accessibility 时，跨进程子元素返回 `kAXErrorAPIDisabled` (-25211)。
3. `AXIsProcessTrusted()` 在本机当前进程返回 `false`（实验 2），因此无法继续 dump 面板内部控件；面板内部的完整层级、当前目录字段属于 🧪 待实测。

### 实验 2：辅助功能授权状态

```bash
# /tmp/axcheck.swift: print(AXIsProcessTrusted())
# 输出：AXIsProcessTrusted=false
```

说明：终端 / 编辑器进程本身未获得“辅助功能”授权，所以任何跨进程 AX 读取都会失败。这与普通用户首次安装 GoToFinder 的状态一致。

### 实验 3：Finder 最近目录的本地数据

```bash
defaults read com.apple.finder FXRecentFolders
```

✅ 可以读到数组，元素形如：

```
{
  "file-bookmark" = {length = 676, bytes = 0x626f6f6b ...};
  name = dev;
}
```

即 Finder「前往 > 最近使用的文件夹」的数据源是 `com.apple.finder` 的 `FXRecentFolders`，里面是 **bookmark 二进制 + 显示名**，需要解析 bookmark 才能得到完整路径。

```bash
defaults read -g NSNavRecentPlaces
# 本机不存在该键
```

`NSNavRecentPlaces` / `NSNavRecentPlacesLimit` 是旧版打开/保存面板的最近位置键；本机（macOS 15.8）未写入，📚 文档与社区仍有引用，但应视为“可能已弱化/弃用”，不纳入主数据源。

```bash
ls ~/Library/Application\ Support/com.apple.sharedfilelist/
# Operation not permitted
```

✅ 未授权“完全磁盘访问”时，sharedfilelist 目录不可读。该目录内的 `FavoriteItems.sfl4`、`RecentDocuments.sfl4` 等是 Finder 边栏收藏与最近文档的来源；PathPal 也是用 FDA 读取收藏项（见其 `PermissionsService.swift` 与 FAQ）。

### 实验 4：公开源码对照（PathPal）

仓库：https://github.com/NSEvent/path-pal-mac-app （PolyForm Noncommercial，仅作事实参考，不复制代码）

关键实现：

- 监听：对每个普通 App 建立 `AXObserver`，注册
  `kAXWindowCreatedNotification`、`kAXSheetCreatedNotification`；
  对通知元素做 0.05/0.15/0.3/0.8/1.5 秒多次重试。
  文件：`AccessibilityService.swift` L103-L115。
- 识别：`AXRole`/`AXSubrole` 为 `AXSheet`/`AXDialog`，或窗口标题 `Open`/`Save`/`Save As`，或同时出现 `Cancel` + `Open/Save/Export/Upload/Choose` 按钮。
  文件：`DialogInfo.swift` L56-L75。
- 跳转：先 `app.activate()` 等 0.3s，再发 `⌘⇧G`（keycode 5）；
  轮询 system-wide 的 `kAXFocusedUIElementAttribute`，找到新的 `AXTextField`/`AXComboBox`；
  用 `AXUIElementSetAttributeValue(..., kAXValueAttribute, path)` 写入；
  0.15s 后发 Return（keycode 36）；失败则 `⌘A` + Unicode 逐段输入 + Return。
  文件：`DialogNavigationService.swift` L43-L136。
- 发送事件前等待物理修饰键释放（最多 ~900ms），避免用户按住的 ⇧/⌃⌥ 污染合成事件。
- 分发：非沙盒（entitlements 中 `com.apple.security.app-sandbox = false`），Developer ID 签名 + 公证，官网明确“不能上 Mac App Store”。
- 权限：Accessibility、Automation(Finder)、可选 Full Disk Access；不申请屏幕录制。

## 3. 官方文档关键原文

### 3.1 App Sandbox 明确禁止的活动

来源：https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox

> The restricted activities are:
> - Use of accessibility APIs in assistive apps.
> - Sending Apple Events to arbitrary apps.
> - ...
> - **Simulating user input in Open and Save dialogs.**
> - Accessing or modifying preferences in other apps.

✅ 这直接判定了“沙盒 + App Store”方案不可行（核心功能同时踩中两条）。

### 3.2 合成事件（CGEvent）的授权

来源：https://developer.apple.com/documentation/coregraphics/cgrequestposteventaccess()
及 Apple Developer Forums #724603 / #730441

- 发送事件需要用户批准，独立于 Accessibility 的 **PostEvent** 权限；
- 提供 `CGPreflightPostEventAccess()` / `CGRequestPostEventAccess()`；
- 论坛工程师指出 PostEvent 本身“compatible with the App Sandbox”，但沙盒规则另有一条“不得在 Open/Save 对话框中模拟输入”的禁令，因此仍不能用于本产品。

### 3.3 Finder Sync 与 Open/Save 面板

来源：https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html

> The system creates additional instances of your extension for any Open and Save dialogs. These extensions receive their own calls to `beginObservingDirectoryAtURL:` ...

📚 含义：Finder Sync 扩展可以**观察到**打开/保存面板正在浏览的目录，但扩展没有 API 去改变面板位置或注入 UI。可作为“当前目录”的辅助信号（🧪 待实测），不能作为跳转方案。

### 3.4 NSSavePanel.directoryURL

来源：https://developer.apple.com/documentation/appkit/nssavepanel/directoryurl

`directoryURL` 是“面板当前显示的目录”，但这是**面板所属 App 进程内**的 API，第三方进程无法调用。

## 4. 竞品资料

### Listary（Windows）

- Quick Switch：https://help.listary.com/quick-switch
  - 文件对话框下方出现 Quick Switch 窗口；
  - 搜索文件夹；点击建议的“最近打开文件夹”；`Ctrl+G` 跳到资源管理器当前文件夹；
  - 右侧图标打开收藏/历史；
  - 从资源管理器切回对话框时自动跳转。
- 快捷键：https://www.listarypro.com/docs/hotkeys/
  - `Ctrl+G` 让对话框跳到资源管理器当前文件夹。
- V7：https://www.listary.com/v7
  - 列出“所有打开的文件夹”而不只是最近一个；
  - 可自定义推荐、置顶文件/文件夹；
  - 最近访问目录自动去重。

### Default Folder X（macOS，最成熟的对照品）

- 官网：https://stclairsoft.com/DefaultFolderX/
- FAQ：https://stclairsw.com/DefaultFolderX/faq.html
- 机制：在 Open/Save 对话框旁挂工具栏；收藏、最近文件夹、按 App 记忆默认文件夹。
- 权限：Accessibility（驱动对话框）、Automation（脚本）、Screen Recording（FAQ 说明用于遮挡菜单展开的瞬间，并判断深色模式）、Full Disk Access（读边栏等）。
- 分发：Developer ID，不在 Mac App Store。

### PathPal（macOS，源码可见的直接竞品）

- 官网：https://kevintang.xyz/apps/pathpal/
- 源码：https://github.com/NSEvent/path-pal-mac-app
- 交互：对话框旁浮层；列出打开的 Finder 窗口、Quick Access、收藏、最近；点击跳转；`⌘L` 模糊路径栏；阴影窗口点击跳转。
- 权限与分发同上（非沙盒 + 公证）。

### Pulse

用户提到的 “Pulse” 未能核实到与“文件对话框快速跳转”对应的产品。搜索命中的是 Pulse SMS、Pulse Network Logger、Pulse Secure VPN 等无关产品。🗣 待用户提供链接后在竞品表中补齐；当前按 Listary 同类机制处理。

## 5. 待实测清单（P0 Spike）

| 编号 | 问题 | 方法 | 通过标准 |
|---|---|---|---|
| S1 | 授权 AX 后，open/save 面板内部完整 AX 层级 | 签名 App + 授权，dump `AXUIElementCopyAttributeNames` 全量 | 能列出文件名框、Where 弹出按钮、路径面包屑等 |
| S2 | 能否读取面板“当前目录”的完整 POSIX 路径 | 依次测 `AXDocument`、`Where` 弹出按钮 `AXValue`、面包屑元素、Finder Sync `beginObservingDirectoryAtURL` | ≥4/5 常用 App 可拿到完整路径 |
| S3 | `⌘⇧G` + AX 写值的成功率与时序 | TextEdit/Pages/Safari/VS Code 各 20 次 | ≥95% 成功，P95 延迟 < 1.2s |
| S4 | AXSetValue 失败时的 Unicode 输入回退 | 人为构造失败，统计 | 回退成功率 ≥90% |
| S5 | 安全输入 / 密码框 / 全屏 / 多显示器下行为 | 手动矩阵测试 | 有明确降级，不误发按键 |
| S6 | macOS 26/27 上 XPC 面板服务与 AXIdentifier 是否变化 | 在目标系统复跑实验 1 | `open-panel`/`save-panel` 仍存在，或找到替代识别 |
| S7 | Finder Sync 是否能稳定提供“对话框当前目录” | 写最小扩展打日志 | 可拿到且能归属到具体 App/面板 |

## 6. 权限与分发要点

- Accessibility：TCC，手动开关；`AXIsProcessTrustedWithOptions` 只能弹系统引导，不能代授权。
- PostEvent：独立 TCC；`CGPreflightPostEventAccess` / `CGRequestPostEventAccess`。
- Automation（Finder）：Apple Events，需 `NSAppleEventsUsageDescription`，系统弹“允许 GoToFinder 控制 Finder？”。
- Full Disk Access：可选，仅用于读 sharedfilelist。
- 输入监控：若只用 Carbon `RegisterEventHotKey`，不需要。
- 屏幕录制：不需要（DFX 属于“为了视觉遮挡/深色判断”的可选能力）。
- SIP：不阻止 AX；但阻止代码注入 / 库注入，因此 SIMBL 类方案不可行。
- Hardened Runtime：不阻止 AX；与 Developer ID + 公证一起使用。
- 签名变化会导致 TCC 授权失效，Sparkle 更新必须保持同一 Developer ID 签名。

## 7. 来源清单

- Apple App Sandbox: https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox
- Apple NSSavePanel.directoryURL: https://developer.apple.com/documentation/appkit/nssavepanel/directoryurl
- Apple CGRequestPostEventAccess: https://developer.apple.com/documentation/coregraphics/cgrequestposteventaccess()
- Apple AXError: https://developer.apple.com/documentation/applicationservices/axerror
- Apple AXNotificationConstants: https://developer.apple.com/documentation/applicationservices/axnotificationconstants
- Apple Finder Sync Guide: https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html
- Apple Developer Forums（沙盒 AX）: https://developer.apple.com/forums/thread/854711
- Apple Developer Forums（CGEvent）: https://developer.apple.com/forums/thread/724603
- Listary Quick Switch: https://help.listary.com/quick-switch
- Listary Hotkeys: https://www.listarypro.com/docs/hotkeys/
- Listary V7: https://www.listary.com/v7
- Default Folder X: https://stclairsoft.com/DefaultFolderX/
- Default Folder X FAQ: https://stclairsw.com/DefaultFolderX/faq.html
- PathPal: https://kevintang.xyz/apps/pathpal/
- PathPal 源码: https://github.com/NSEvent/path-pal-mac-app
- 读取“Where:”弹出按钮（Keyboard Maestro 论坛）: https://forum.keyboardmaestro.com/t/how-do-i-programmatically-access-the-open-choose-file-dialog-folder-name/51327
- Finder 最近位置数据源讨论: https://discussions.apple.com/thread/1841368
- NSNavRecentPlacesLimit: https://communities.apple.com/de/thread/255556664
