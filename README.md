# GoToFinder

Quickly jump between folders in macOS. 一个菜单栏工具：在任意 App 的 Open/Save 面板旁挂一条非激活浮层，默认**单击直接跳转**（可切换为“单击选中 · 双击跳转”，或关闭浮层），跳到收藏 / 最近 / 该 App 上次使用的目录。

用户指南：[中文](readme-cn.md) · [English](readme-en.md)

> 完整的产品规划、竞品拆解、权限矩阵与实测记录见
> [docs/GoToFinder-功能规划.md](docs/GoToFinder-功能规划.md)。

## 工程形态

**SwiftPM 可执行包 + 脚本组装 `.app`，不是 Xcode 工程。**

理由：本机只安装了 Command Line Tools，没有 Xcode，`xcodebuild` 不可用。SwiftPM 可以完成编译与测试；`.app` 由 `Scripts/build_app.sh` 组装并用本机稳定自签名 identity 签名。AX / CGEvent / NSPanel 全部是 AppKit 层能力，不依赖 Xcode 工程。

- 最低系统：macOS 14.0（`Resources/Info.plist` → `LSMinimumSystemVersion`）
- 架构：当前构建产物为 arm64（本机 Apple Silicon）
- 签名：本机稳定自签名 identity `GoToFinder Self-Signed`（非 ad-hoc、非 Developer ID）。
  签名绑定的是证书根（designated requirement 里不含 cdhash），因此**重新构建不会改变 App 身份**，
  授权一次后不需要再重新授权。
- 沙盒：非沙盒；App Sandbox 会禁止辅助功能 API 与在系统面板中合成输入，所以只能走直发路线

## 目录结构

```
Package.swift
Sources/
  GoToFinderKit/          # 可复用逻辑，全部可单测
    Models.swift          # PanelKind / PanelInfo / FolderSuggestion / JumpRecord
    PathKey.swift         # 路径规范化、去重 key、排除规则
    Frecency.swift        # 7 天半衰 + 收藏 2x + 同 App 1.35x
    SQLiteStore.swift     # folders / visits / app_memory / favorites / settings
    PanelClassifier.swift # AXIdentifier / 标题 / 按钮的纯函数分类
    AXSupport.swift       # AX 读写、frame、权限检测与提示
    AXPathReader.swift    # Finder 窗口 / 面板的路径候选读取与规范化解析
    FinderDirectoryTracker.swift # 常驻跟踪 Finder 当前目录（AXObserver + 轮询 + AppleScript 兜底）
    AutoJumpPolicy.swift  # 面板打开时的自动跳转优先级（P0 Finder / P1 App 记忆）
    PanelMonitor.swift    # AXObserver 监听窗口创建/移动/关闭
    DialogJumper.swift    # ⌘⇧G → 轮询表单就绪 → AX 写值 → 回读校验 → Return；回退 Unicode
    JumpVerifier.swift    # --verify-jump：逐步骤打印 AX 结果（错误码 + 元素属性）
    AutoJumpVerifier.swift# --verify-auto-jump：A→B→打开面板→自动跳 B 的完整留证
    WatchFinder.swift     # --watch-finder：切一次 Finder 目录即可自证写入链路
    FinderProbe.swift     # --probe-finder：打印 Finder 路径候选与解析来源
    MemoryDump.swift      # --dump-memory：打印四条记忆链路内容与写入条件
    OverlayPlacement.swift# 多屏贴边几何（纯函数）
    AXTreeDumper.swift    # S1/S2 诊断 dump
    Diagnostics.swift     # os.Logger + 落盘日志
    AppSettings.swift     # UserDefaults 开关
  GoToFinder/             # App 入口与 UI
    main.swift            # 参数分发 / NSApplication
    AppDelegate.swift     # 菜单栏、窗口、测试面板、诊断
    AppCoordinator.swift  # 监听 / 浮层 / 自动跳转 / 失败恢复
    OverlayView.swift     # 浮层 UI（三种点击模式 + 方向键/Return/Esc）
    OverlayController.swift # 非激活 NSPanel
    SettingsView.swift    # 设置 + 首次授权引导
    OverlayProbe.swift    # 非激活点击探针
Resources/Info.plist
Resources/GoToFinder.entitlements   # automation.apple-events（Finder 路径兜底）
Scripts/build_app.sh
Scripts/watch_finder.sh             # 一键自证 Finder 目录写入
Tests/GoToFinderKitTests/ # 零依赖测试 runner
docs/                     # 产品规划、调研笔记、抽样报告、实验脚本（保留原始文件名）
dist/GoToFinder.app       # 构建产物（不入库）
```

## 构建

```bash
swift build                                     # debug，编译 App 与测试 target
swift build -c release --product GoToFinder     # release
./Scripts/build_app.sh                          # 组装 .app（含图标）+ 签名 + DMG + zip
./Scripts/build_app.sh --debug                  # 用 debug 产物组装
./Scripts/build_app.sh --skip-dmg               # 只要 .app 和 zip
./Scripts/build_app.sh --adhoc                  # CI 用 ad-hoc 签名（产物仅供测试，不可直接分发）
./Scripts/build_install.sh                      # Release 构建并替换 /Applications 安装版
./Scripts/build_install.sh --debug --launch     # Debug 构建、安装并启动
./Scripts/build_install.sh --dmg                # 同时生成 DMG
```

如果机器上装了 Xcode，可以在 Finder 里双击 `Package.swift`，或在终端执行 `open Package.swift` 用 Xcode 打开；但构建与打包仍以这里的 SwiftPM 命令为准。

## 测试

本机没有 XCTest 模块，因此测试是一个零依赖的可执行 target（断言失败抛错、非零退出码）：

```bash
swift run GoToFinderKitTests
```

当前结果：**125/125 passed, 0 failed**。覆盖：

- `Frecency`：半衰、频率、收藏 2x、同 App 1.35x、零访问
- `PathKey`：尾斜杠、大小写、`..`、`~`、排除目录
- `PanelClassifier`：`open-panel` / `save-panel` / 中英文标题 / 非面板
- `SQLiteStore`：同一路径去重、recency 排序、收藏置顶、按 App 记忆、清空；
  `finder_state` 与 visits 分开存储、收藏 upsert 未访问目录
- `FinderPath`：`AXDocument` / file URL / `~` 展开 / 纯标题 / pathBar / pathField / 候选优先级
- `AutoJumpPolicy`：P0 Finder → P1 App 记忆、新鲜度边界、同目录不跳、四种优先级、诊断原因
- `DialogJumper`：成功路径、字段延迟就绪、值不可读、各 AXError 码回退、AX 假成功但回读不一致、
  字段不可写、回退失败携带错误码、回读不一致失败、焦点未离开 baseline、快捷键发送失败、面板不在前台、无权限、修饰键未释放、
  **Return 后面板目录没变 → 判定失败且不报成功**、**轮询到 panelDir 真的变化才成功**、**导航成功但表单残留 → 补一次终止 Return + AXConfirm**、
  **字段没有 AXFocused 时先聚焦再写值**、**Save 面板用 where 显示名确认跳转（路径不可读时不误报失败）**
- `OverlayPlacement`：右侧优先、左侧回退、可见区夹取、左右副屏、Dock 夹取
- `OverlayInteraction`：单击模式默认值与三态持久化、方向键循环选择、Return/Esc 键码映射、
  键盘顺序与界面分组一致、耗时分段/总耗时与 p50/p95/max、目录存在性缓存

> 如果之后装了 Xcode，可把 `Package.swift` 里的 `GoToFinderKitTests` 从 `.executableTarget` 改回 `.testTarget(path: "Tests/GoToFinderKitTests")`，即可用 `swift test`（测试文件里的 `import GoToFinderKit` 需改回 `@testable import`）。

## 安装与分发

构建产物（`./Scripts/build_app.sh` 一次产出三个）：

| 文件 | 用途 |
|---|---|
| `dist/GoToFinder.app` | 已签名的 App bundle（含 `Contents/Resources/AppIcon.icns`） |
| `dist/GoToFinder-0.1.0.dmg` | 拖放安装镜像：App + `Applications` 快捷方式 |
| `dist/GoToFinder-0.1.0.zip` | 备用压缩包（`ditto` 保留签名与图标） |

安装方式（二选一）：

```bash
# 方式 A：打开 DMG，把 GoToFinder 拖到 Applications
open dist/GoToFinder-0.1.0.dmg

# 方式 B：脚本安装（会先退出运行中的实例、覆盖旧版本、清理 quarantine）
./Scripts/install.sh

# 确认
/Applications/GoToFinder.app/Contents/MacOS/GoToFinder --check-permissions
```

安装脚本是幂等的：重复执行会先退出旧实例再覆盖，不会残留第二个副本。

### 登录时启动

设置页 → **Startup → Launch at login**，底层是 `SMAppService.mainApp`（macOS 13+），
也可以用命令行自检：

```bash
/Applications/GoToFinder.app/Contents/MacOS/GoToFinder --login-item status
/Applications/GoToFinder.app/Contents/MacOS/GoToFinder --login-item enable
/Applications/GoToFinder.app/Contents/MacOS/GoToFinder --login-item disable
```

前提是 App 位于 `/Applications`；从 `dist` 里直接注册通常返回 `App not found`。
自签名但未公证的构建如果被系统拒绝，设置页会显示系统返回的真实错误，而不是静默失败。

### 换路径后重新授权

TCC 可能把“使用辅助功能 / 输入监控”的授权和 App 位置绑定。把 App 从 `dist` 移到
`/Applications` 后，如果设置页显示 `Accessibility` 未授权：

1. 系统设置 → 隐私与安全性 → 辅助功能，删掉列表里的旧 GoToFinder 条目；
2. 用 `+` 添加 `/Applications/GoToFinder.app` 并勾选；
3. 退出再启动一次。首次启动或权限缺失时 App 会自动弹出两步授权引导。

本机实测：因为签名身份（证书根）没变，从 `/Applications` 运行时 `ax=true postEvent=true`，
原有授权仍然有效；换机器或换证书时才需要重新授权。

### 能给谁装（三种情况，结论不同）

| 场景 | 能否直接双击打开 | 需要做什么 |
|---|---|---|
| **这台机器自己用** | 能 | 直接 `./Scripts/install.sh` 或拖进 Applications。App 已用本机自签名 `GoToFinder Self-Signed` 签名，本机信任链成立 |
| **其它 Mac（带着这个自签名包）** | 通常不能 | 对方没有这张证书，Gatekeeper 会拦。最可靠：`xattr -d com.apple.quarantine /Applications/GoToFinder.app`；或者把证书导入对方钥匙串并设为“始终信任”，然后右键 → 打开。是否还能用右键绕过取决于系统版本与 Gatekeeper 策略 |
| **要真正无警告分发给任何人** | 能，但当前构建做不到 | 需要 Apple Developer Program：用 `Developer ID Application` 证书重签、`notarytool` 提交公证、`stapler staple` 装订票据。当前包没有公证票据（`stapler validate` 报 `does not have a ticket`），Gatekeeper 在正常开启的机器上会拒绝 |

所以：**这份构建适合本机安装使用，或发给愿意手动去隔离属性的技术用户；不能宣称“任何人双击即装”。**

### 卸载

```bash
# 1. 退出 App（菜单栏图标 → Quit），并关闭“登录时启动”
# 2. 删除 App
rm -rf /Applications/GoToFinder.app
# 3. 可选：删除数据库、日志与偏好
rm -rf "$HOME/Library/Application Support/GoToFinder"
rm -rf "$HOME/Library/Logs/GoToFinder"
defaults delete com.gotofinder.app 2>/dev/null || true
# 4. 可选：到 系统设置 → 隐私与安全性，移除 GoToFinder 的辅助功能 / 输入监控条目
```

## 运行与授权（一次性）

```bash
open /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app
```

启动后 App 会自己调用 `AXIsProcessTrustedWithOptions(prompt: true)` 弹出系统引导，**你只需要**：

1. 在弹窗里点 **「打开系统设置」**。
2. 在「隐私与安全性 → 辅助功能」里：先把列表里**旧的 GoToFinder 条目**点 `−` 删除，
   再用 `+` 添加 `/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app`，打开开关。
3. 菜单栏 GoToFinder 图标 → **Quit**，再启动一次。

确认（应打印 `ax=true`、退出码 0）：

```bash
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --check-permissions
```

`CGEvent` 发送按键（PostEvent）权限同理：若 `--check-permissions` 里 `postEvent=false`，
在设置页点 “Request”，按系统实际弹出的面板把同一个 App 加进去并勾选；若已是 `true` 就不用管。

> 签名已固定在自签名证书 `GoToFinder Self-Signed`（designated requirement 绑证书根，不含 cdhash），
> 所以之后 `./Scripts/build_app.sh` 重建**不会**让授权失效，不需要每次重新添加。
> 唯一例外：证书本身过期（当前有效期到 2036-10-31）或手动从钥匙串删除该 identity。
>
> ⚠️ 如果 `--check-permissions` 在终端里打印 `ax=false`，通常不是授权丢了，而是 TCC 把请求
> 归因到了终端/IDE（responsible process）。请以 `open` 启动的 App 实例日志
> `panel monitor started ax=…` 为准；需要 AX 的命令请统一用 `open -n … --args …` 运行。
>
> 空文件夹兜底会读取 Finder 的 AppleScript target，首次触发时系统会弹一次
> “GoToFinder 想要控制 Finder”，点允许即可；这不会影响已有的辅助功能授权。


## 自测流程（不需要跳转引擎权限）

1. 菜单栏图标 → **Open a test dialog**：打开一个本 App 自己的 `NSOpenPanel`。
2. 菜单栏图标 → **Settings…**：查看两项权限状态、开关自动跳转、切换浮层点击模式、清空数据。
3. 菜单栏图标 → **Diagnose panel (3s delay)**：3 秒后 dump 面板 AX 树，弹窗给出报告路径。

自动化方式（不需要辅助功能授权，因为读的是本进程自己的 AX 树）：

```bash
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --test-dialog
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --open-settings
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --show-onboarding
```

启动 1 秒后自动打开测试面板；日志里出现
`panel appeared pid=… app=com.gotofinder.app kind=open` 就说明“面板识别 → 浮层触发”链路正常。

### 持续观察面板事件（`--watch-panels`）

```bash
# 只观察：打开任意 App 的 Open/Save 面板，事件会实时追加到日志
open -n /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app --args --watch-panels

# 自证：自动把 ⌘O 发给 TextEdit，复现一次真实的跨 App Open 面板
open -n /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app --args --watch-panels --trigger-app com.apple.TextEdit
sleep 6
cat "$(ls -t /Users/dunhou/Library/Logs/GoToFinder/watch-panels-*.txt | head -1)"
```

预期看到 `APPEAR pid=… app=com.apple.TextEdit kind=open`，随后一行
`OVERLAY show reason=watch-panels … total=…ms ax=…ms … show=…ms`（面板出现 → 浮层可见的端到端耗时）。
按 Esc/Cancel 关闭后出现 `CLOSE pid=…`。
注意：**Finder 的 ⌘O 是“打开选中项”，不会产生 Open/Save 面板**；自测请用真正会弹 Open 对话框的 App
（TextEdit、Preview 等）。

## Finder 目录记忆与自动跳转（Listary 式）

运行中的 App 会**常驻**跟踪 Finder 的“最后激活目录”（与面板是否打开无关），存进独立的
`finder_state` 表；它和 `folders/visits`（GoToFinder 自己跳转过的目录）语义分开。

打开文件选择器时的自动跳转优先级：

| 优先级 | 来源 | 条件 |
|---|---|---|
| P0 | 最近一次在 Finder 里激活的目录 | 在新鲜度阈值内（默认 30 分钟，可调 1–1440）且目录仍存在 |
| P1 | 该 App 的历史记忆目录（`app_memory`） | 目录仍存在 |
| P2 | 收藏 / 最近 | 只在浮层里由用户手动选择，不参与自动跳转 |

- 自动跳转**默认开启**；设置里可关闭、可调新鲜度、可切换优先级
  （Finder 优先 / App 记忆优先 / 仅 Finder / 仅 App 记忆）。
- 每个对话框只自动跳一次；跳转目标与面板当前目录相同时不跳。

Finder 路径的读取顺序：窗口 `AXDocument` → `AXURL` / `AXPathField` → 路径栏按钮 → 文件列表项
`AXURL` 的父目录 → `AXTitle`。实测 macOS 15.8 的 Finder 窗口 `AXDocument` 返回 `noValue`，
因此主力是“当前列任一子项 URL 取父目录”（`source=itemURL.parent`）；空文件夹再退到 AppleScript。

### 一条命令自证“Finder 目录记下来了”

```bash
./Scripts/watch_finder.sh
# 运行后你只需要做一件事：在 Finder 里切换一次目录。
# 会实时打印 CAPTURED path=… source=… 与 DB finder_state …
```

等价的手动方式：

```bash
open -n /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app --args --watch-finder --seconds 45
cat "$(ls -t /Users/dunhou/Library/Logs/GoToFinder/watch-finder-*.txt | head -1)"
```

### 查看记忆库内容与写入条件

```bash
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --dump-memory
```

会打印 `finder_state`、最近目录、收藏、按 App 记忆、自动跳转设置，以及每条链路“什么条件下才写入”。

### 收藏现状 / 收藏链路自证

```bash
# 只看收藏现状（顺序 = 浮层 FAVORITES 分组顺序）
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --dump-favorites

# 真实写入 favorites 表并验证：置顶、全局跨 App 可见、与最近去重
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder \
  --verify-favorites /Users/dunhou/gtf-verify/B --app com.apple.TextEdit

# 连 Unpin 一起验证（并清理测试收藏）
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder \
  --verify-favorites /Users/dunhou/gtf-verify/B --unpin
```

### 四种自动跳转优先级（不打开面板的决策验证）

```bash
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder \
  --verify-policies --dir-a /Users/dunhou/gtf-verify/A --dir-b /Users/dunhou/gtf-verify/B
```

逐条打印 `finderFirst / appMemoryFirst / finderOnly / appMemoryOnly`、新鲜度超时回退、
边界值（等于阈值仍算新鲜）、同目录不跳；最后 `RESULT: PASS`。
真实写入侧的验证用 `--watch-finder` + `--dump-memory`（Finder 切换目录 → `finder_state` 立即更新，重启后仍有效）。


### 查看 Finder 路径来源

```bash
open -n /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app --args --probe-finder
cat "$(ls -t /Users/dunhou/Library/Logs/GoToFinder/probe-finder-*.txt | head -1)"
```

### 自动跳转端到端留证（A→B→打开面板→跳 B）

先退出正在运行的 GoToFinder（避免两个实例同时响应面板），然后：

```bash
open -n /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app \
  --args --verify-auto-jump /Users/dunhou/gtf-verify/B --finder-a /Users/dunhou/gtf-verify/A
sleep 14
cat "$(ls -t /Users/dunhou/Library/Logs/GoToFinder/auto-jump-*.txt | head -1)"
```

预期包含 `APPEAR` → `decision jump … source=finder` → `AXSetValue -> 0 success` →
`compareAXWrite target="…/B" readback="…/B" equal=true` → `jump ok` →
`[8] compare target="…/B" panelDirAfter="…/B" saveWhere="-" equal=true` → `RESULT: PASS`。

反向场景（面板目录就是 Finder 目录，不应跳）：

```bash
open -n /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app \
  --args --verify-auto-jump /Users/dunhou/gtf-verify/B --expect-no-jump --panel-dir /Users/dunhou/gtf-verify/B
```

### 面板类型覆盖（真机实测）

| 面板类型 | 触发方式 | 结果 | 证据 |
|---|---|---|---|
| `NSOpenPanel`（TextEdit/Preview） | `⌘O` / `--verify-auto-jump` | **通过** | `AXWindow id=open-panel`，跳转后 `panelDir` 等于目标 |
| `NSSavePanel`（TextEdit 另存为） | `--panel-kind-save`（点 File → Save As） | **通过** | `AXSheet id=save-panel`；保存面板只暴露 `where popup` 显示名，用同名比对确认（见下） |
| 文件夹选择器（`canChooseDirectories=true`） | `--verify-all` 的受控面板 / 菜单 Test dialog | **通过** | 与 Open 面板同一条识别/跳转链路 |
| 第三方 App（VS Code） | `--trigger-app com.microsoft.VSCode`，⌘O | **通过** | 日志 `APPEAR app=com.microsoft.VSCode kind=open`；`--verify-auto-jump --app com.microsoft.VSCode` 得到 `equal=true` |

保存面板的命令：

```bash
# 监听到保存面板出现
open -n /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app \
  --args --watch-panels --trigger-app com.apple.TextEdit --trigger-save-as

# 保存面板的自动跳转验证
open -n /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app \
  --args --verify-auto-jump /Users/dunhou/gtf-verify/B --finder-a /Users/dunhou/gtf-verify/A --panel-kind-save
```

保存面板的限制：`PanelPathReader` 读不到保存面板的完整目录，只能读“位置”下拉的显示名（目标目录的最后一段）。
因此确认逻辑是 `saveWhere == basename(target)`，日志会打印 `jump confirmed via saveWhere`；
真实 App 的自动跳转还会在跳转前比对显示名，同名就跳过，避免“跳到自己已经在的目录”。

### 浮层清理（关闭 / Esc / ⌘H / App 退出）

```bash
# 面板出现后自动发 ⌘H，验证浮层消失（日志出现 CLOSE + OVERLAY hide）
open -n /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app \
  --args --watch-panels --trigger-app com.apple.TextEdit --trigger-hide
```

面板 Esc/Cancel 关闭、面板所属 App 隐藏（⌘H）、App 退出都会走同一条 `closeSession → overlay.hide`；
实测⌘H 与退出 TextEdit 均输出 `OVERLAY hide visible=false`，没有残留窗口。
`--close-panels --app <bundle>` 可关闭遗留面板（用 GoToFinder 自己的权限发两次 Esc）。


### 跳转成功以「面板真实目录」为准（防假成功）

跳转不再只凭“Return 已发出”就报成功。每次跳转都会带 `t=+Nms` 时间线：

```
t=+1239ms ⌘⇧G issued
t=+1398ms form ready field=[... id=PathTextField focused=true value="…/B"]
t=+1401ms AXSetValue -> 0 success readback="/Users/dunhou/gtf-verify/B"
t=+1401ms compareAXWrite target="/Users/dunhou/gtf-verify/B" readback="/Users/dunhou/gtf-verify/B" equal=true
t=+1442ms Return issued (after AX value)
t=+2180ms panelDir before="/Users/dunhou/gtf-verify/A" afterReturn="/Users/dunhou/gtf-verify/B"
t=+2574ms verify[0] compare target="/Users/dunhou/gtf-verify/B" panelDirBefore="/Users/dunhou/gtf-verify/A" panelDirAfter="/Users/dunhou/gtf-verify/B" equal=true saveWhere="-" labelEqual=false form=false
t=+2848ms jump confirmed target="/Users/dunhou/gtf-verify/B" panelDir="/Users/dunhou/gtf-verify/B" form=false
```

`match` 明确比较的是 **target 与 panelDirAfter**；`AXSetValue -> 0` 还会再比较 **target 与 readback**。
只要 `code=0` 但 readback 与 target 不一致，立即判 FAIL 并走 Unicode 键入回退；路径一律打印完整值，不再用 `…/` 截断。

若导航成功但表单还挂着，会补一次终止 Return（有 `AXConfirm` 时再补一次动作，不用 Esc，避免把目录退回去）；
两者都等不到就是 FAIL，浮层显示失败态 + 重试，绝不显示 “Jumped to”。

实测两条结论（`--probe-panel-writes <dir>` 与 `--probe-key-tap`）：

- **公开 AX API 不能直接改面板目录**：`--probe-panel-writes` 枚举了面板内所有可写 `AXValue/AXDocument/AXURL/AXFilename`
  （只有搜索框/滚动条等），写入后 `navigated=false`；面板窗口的 `AXDocument`/`AXURL` 不可写。所以必须走 ⌘⇧G。
- **Return 曾被自己的浮层吞掉**：`--probe-key-tap` 输出 `tapSwallowsUnmarkedReturn=true passesMarkedReturn=true`。
  现在跳转引擎发出的按键都带 `CGEventPoster.syntheticMarker`，浮层的 CGEvent tap 识别后放行。
- 关闭“跳转时显示地址栏”时，表单出现后的前 6 次检测每次间隔 15ms；明确聚焦的 `PathTextField` 单次确认即可写入，回读成功后等待 20ms 即提交。若字段状态不明确，继续稳定性检测并保留原有超时兜底。
- 显式开启“跳转时显示地址栏”时，保留 75ms 轮询、连续两次稳定确认和 40ms 提交缓冲。
- Go to Folder 表单在 macOS 15.8 **不以独立 AXSheet 暴露**（但保存面板本身是 AXSheet），
  因此“表单是否还在”以“焦点是否落在 PathTextField”判断；保存面板的目录用 `where popup` 显示名确认。



## 无面板全局浮层（⌥G）

文件选择器不存在时，按 **⌥G**（默认，可在设置页 `Global overlay hotkey` 改，另有两个预设 `⌃G` / `⌥⇧G`）随时唤起同一条浮层：

- 内容：FAVORITES / RECENT / THIS APP（THIS APP 取当前前台 App 的跳转记忆；自己是前台时退到菜单栏 App）。
- 执行：点收藏 / 最近目录 → **在 Finder 中打开该目录并关闭浮层**；底部一行小字会明确写出这一点。之后即使立刻弹出文件选择器，也不会自动串接（不猜用户意图）。
- 关闭：Esc、点击浮层外部、再按一次 ⌥G。
- 不抢焦点：沿用非激活面板与现有键盘 tap；与面板浮层互斥，同一时刻只有一个浮层。
- 面板出现会收起无面板浮层；面板关闭只结束面板会话，不会误关无面板浮层。
- 设置入口：浮层右上角 **齿轮**（SF Symbol `gearshape`）与右键菜单 **Settings…**；菜单栏的设置项保留。设置窗口打开时浮层**保持打开**，方便对照调整（此时键盘归设置页）。
- 快捷键注册失败（被别的 App 占用）时，设置页显示真实 `handler=<code> register=<code>`，并建议改用另一个预设。

## 需要授权后的验证（S2 与跳转成功率）

### 一条命令跑完全部验证（推荐）

授权确认 `ax=true` 后，执行（绝对路径，可在任意目录照抄）：

```bash
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --verify-all /Users/dunhou/dev
```

它自己打开一个受控 `NSOpenPanel`（真实走 `openAndSavePanelService` XPC），然后依次打印：

1. `[0] permissions` — `ax=` / `postEvent=` 真实值
2. `[1] controlled panel` — 面板 pid 与前台状态
3. `[2] S2 目录候选（跳转前）`
4. `[3] S2 报告` — `~/Library/Logs/GoToFinder/s2-*.txt`
5. `[4] jump begin` → `⌘⇧G`
6. `[6] AX 写值证据` — `AXSetValue` 原始码、错误名、元素快照（role/subrole/identifier/title/settable）、回读值
7. `[7] 回退键入证据`（仅当走了 Unicode 键入回退）
8. `[5] S2 目录候选（跳转后）` + `[8] RESULT`
9. `[10] transcript` — `~/Library/Logs/GoToFinder/verify-*.txt`（完整记录）

退出码：`0` 通过；`2` 受控面板未出现；`3` 缺辅助功能权限；`4` 跳转失败（看 `RESULT` 行）。

如果终端里报 `ax=false`（TCC 可能按 responsible process 归到终端），改用 GUI 上下文，读最新 transcript：

```bash
open -n /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app --args --verify-all /Users/dunhou/dev
sleep 10
cat "$(ls -t /Users/dunhou/Library/Logs/GoToFinder/verify-*.txt | head -1)"
```

### 只验证一次跳转到别的 App 的面板

先打开目标 App 的 Open/Save 对话框并保持显示，再执行：

```bash
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --verify-jump /Users/dunhou/dev
```

输出同样的逐步 AX 结果，但没有受控面板与前后目录复核。

### S2 面板 AX 树

```bash
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --diagnose
# 指定 App pid：
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --diagnose --pid <pid>
```

- 报告写到 `~/Library/Logs/GoToFinder/s2-<timestamp>.txt`，并打印到终端。
- 若退出码为 `2`，说明仍未获得辅助功能权限，按上面的三步重新授权。
- S2 判定：报告里出现以 `/` 开头的完整 POSIX 路径（`AXDocument` 或面包屑/路径控件），并能通过 `opendir`，即成功；只有 `Documents` 这类显示名则按规划降级。

### 手动验收清单（核心功能，≤10 条）

照着点一遍即可判断是否达标；每条都对应上面的自动化证据。

- [ ] **1. 识别**：TextEdit 按 `⌘O` → 浮层出现，分组标题是英文 `FAVORITES / THIS APP / RECENT`（不汉化），路径用 `~` 缩写。
- [ ] **2. 点击跳转**：单击任意最近目录 → 面板跳到该目录，前台仍是 TextEdit，浮层显示 `Jumped to …`。
- [ ] **3. 收藏写入**：右键某行 → Pin → 关闭并重新打开面板，该行出现在 `FAVORITES` 顶部；`--dump-favorites` 能看到同一条。
- [ ] **4. 收藏全局 + 去重**：在 TextEdit 收藏的目录，打开 Preview 的 `⌘O` 也出现在 `FAVORITES`；同一路径在列表里只出现一次。
- [ ] **5. 收藏管理**：设置页能看到收藏列表；点 `Unpin` 或 `Clear all favorites` 后，`--dump-favorites` 同步减少。
- [ ] **6. Finder 记忆**：Finder 切到 A → 打开面板自动跳到 A（只跳一次）；再切到 B 且面板仍开着 → 不会被第二次拽走。
- [ ] **7. 新鲜度**：把阈值设为 1 分钟，等待超过 1 分钟且该 App 无记忆，再打开面板 → 不自动跳。
- [ ] **8. 四种优先级**：设置切到 `Finder only` / `App memory only`，行为分别只跟 Finder / 只跟 App 记忆；也可直接跑 `--verify-policies` 看全 PASS。
- [ ] **9. 保存面板 + 第三方**：TextEdit `File → Save As` 出现浮层，点收藏后“位置”变为目标；VS Code 的 `⌘O` 也出现浮层且可跳。
- [ ] **10. 失败恢复 + 清理**：删掉一个记忆目录后点它 → 红字“跳转未生效”+ Retry + 路径已复制（绝不显示绿色成功）；浮层可见时 `Esc` / `⌘H` / 退出面板 App / 关闭面板，浮层都消失且无残留窗口。


## 诊断与探针

```bash
# 一次完整验证（需要辅助功能 + PostEvent）
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --verify-all /Users/dunhou/dev

# 一次真实跳转到别的 App 面板的逐步 AX 取证
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --verify-jump /Users/dunhou/dev

# 权限速查（打印 ax= / postEvent=）
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --check-permissions

# S2 / 面板 AX 树（需要辅助功能权限）
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --diagnose

# 多显示器贴边几何（无需权限）
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --probe-displays

# 非激活 NSPanel 收鼠标探针（需人工点击，12 秒）
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --probe-overlay

# 自动探针：真实 OverlayView + 合成单击 + 方向键/Return/Esc（需 PostEvent）
open -n --stdout /tmp/gtf-probe.out /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app --args --probe-overlay --auto
```

`--probe-overlay` 步骤：先点一下别的 App 窗口，再单击屏幕中央的蓝色浮层；终端会打印
`clicks=…` 以及点击时 GoToFinder 是否被激活。预期 `PASS: 非激活 NSPanel 收到点击，且没有抢走前台焦点`。
`--auto` 版会先激活 Finder，再合成一次单击（命中真实的第一行），然后验证
`singleClick / focusKept / arrowSelect / returnJump / escHidesOverlay` 五项均为 true。

### 菜单栏图标 / 托盘入口（`--dump-status-items`）

菜单栏图标左键 = 唤起无面板全局浮层（与 ⌥G 一致）；右键 = 弹菜单（收藏 / 最近 / 设置 / 日志 / 退出等）。

排查“装了但看不到图标”：

```bash
/Users/dunhou/dev/GoToFinder/dist/GoToFinder.app/Contents/MacOS/GoToFinder --dump-status-items
```

会打印 `count`、`item.visible/length`、`button.frame`、`image` 尺寸与 `template`、
`ContentVisible`、`onScreen` 及各屏 `frame`。`onScreen=false` 且 `button.frame.x` 为大负数，
说明状态项被 **Hidden Bar / Bartender** 这类菜单栏管理工具折叠到了屏幕外
（实测 Hidden Bar 折叠时本项窗口在 `x=-4417`）；展开隐藏区或把 GoToFinder 加入其常显列表即可。
图标本身有三级兜底：SF Symbol → 打包 `AppIcon`（18pt template）→ 文字 `GF`。

菜单栏槽位由系统与菜单栏管理工具决定，应用无法强制位置。若不想改 Hidden Bar/Bartender 配置，
可在 设置 → 通用 → **在 Dock 中显示** 打开 Dock 入口（默认关闭）：立即切换
`activationPolicy` 为 `.regular`，⌘Tab 可切，Dock 图标点击会打开设置页；关闭即恢复 `.accessory`。
该开关持久化在 `showInDock`；也可命令行设置：

```bash
defaults write com.gotofinder.app showInDock -bool true
```

### 端到端耗时基准（`--bench-panels`）

```bash
open -n --stdout /tmp/gtf-bench.out /Users/dunhou/dev/GoToFinder/dist/GoToFinder.app \
  --args --bench-panels --iterations 10 --trigger-app com.apple.TextEdit
# 约 18 秒后读取
cat /tmp/gtf-bench.out
```

每个样本输出 `total=…ms ax=…ms query=…ms db=…ms build=…ms window=…ms layout=…ms show=…ms`，
最后一行是 `samples/p50/p95/max/first`。目标：面板出现 → 浮层可见 ≤ 80ms。
修前同脚本 p50 129.1ms / p95 207.2ms；第一次优化后 10 轮 p50 65.1ms / p95 73.5ms。
核心功能改动后的 20 轮复测：**p50 69.8ms / p95 93.2ms / max 116.3ms**（20/20 完成）。
逐样本 `ax` 段仍是 58.6–69.4ms，是**绝对瓶颈**（等 TextEdit 面板就绪 + 读 AX）；query/db/build/layout/show 合计通常 < 2ms。
这轮没有再把 p95 压下去，也没有宣称优化成功——瓶颈是面板自身就绪时间，不是我们的构建或布局。


## 日志与数据位置

- 日志：`~/Library/Logs/GoToFinder/gotofinder-YYYY-MM-DD.log`
- 诊断报告：`~/Library/Logs/GoToFinder/s2-<timestamp>.txt`
- 数据库：`~/Library/Application Support/GoToFinder/gotofinder.sqlite`
- 设置：`UserDefaults`（`autoJumpEnabled` 默认 `true`，`autoJumpFreshnessMinutes` 默认 `30`，
  `autoJumpPriority` 默认 `finderFirst`，`overlayClickMode` 默认 `singleJump`，
  可选 `doubleJump` / `off`）

## 当前已知限制

- 未授予辅助功能权限时，**其它 App** 的 Open/Save 面板监听收不到事件，浮层不会出现；
  但本进程自己的测试面板仍能被识别（实测日志 `panel appeared pid=… app=com.gotofinder.app kind=open`）。
- 跨进程面板跳转已实测：`--verify-auto-jump` 在 TextEdit ⌘O 上取得
  `AXSetValue -> 0 success` / `readback=/目标路径` / `after panelDir match=true`。
- **Finder 不暴露窗口级路径**：macOS 15.8 实测 Finder 窗口 `AXDocument` 返回 `noValue`、
  `AXURL` 返回 `attributeUnsupported`；当前用“文件列表项 `AXURL` 取父目录”命中，
  因此**空文件夹**只能退回 AppleScript（首次会弹一次“控制 Finder”的自动化授权）。
- TCC 可能按 responsible process 归因：在终端里直接跑 CLI 可能打印 `ax=false`，
  而用 `open` 启动的 App 实例是 `ax=true`。以运行实例的启动日志 `panel monitor started ax=…` 为准。
- 只在 macOS 15.8 / Apple Silicon 上运行过；macOS 14 与 26.x 未实测。
- 真实双屏未实测，多屏逻辑目前只有几何单测。
- 实测支持 `NSOpenPanel`、`NSSavePanel`（TextEdit Save As）、`canChooseDirectories` 选择器，
  以及 VS Code（Electron 原生 `open-panel`）。Java/Qt/完全自绘的对话框不识别。
- 保存面板只暴露 `where popup` 的目录显示名，读不到完整路径；成功确认用 `saveWhere == basename(target)`，
  同名但不同父目录的极端情况可能误判，日志里会打印两个值便于核对。

