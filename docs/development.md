# 开发说明

开发规则（先红后绿的 TDD、红线）见 [AGENTS.md](../AGENTS.md)。

## 结构

```
Sources/GoToFinderKit/    可测试的逻辑
Sources/GoToFinder/       AppKit / SwiftUI 接线与探针
Tests/GoToFinderKitTests/ 自建测试 runner（不依赖 XCTest）
Scripts/                  构建、检查、安装
Resources/                Info.plist、权限与本地化
```

## 构建与测试

```bash
./Scripts/check.sh                    # 唯一验收闸门
./Scripts/check.sh --filter PathKey   # 只跑匹配的用例
./Scripts/build_app.sh                # 通用二进制 + zip + DMG
./Scripts/build_app.sh --probes       # 带探针参数的本机测试构建
./Scripts/build_install.sh --launch   # 构建并覆盖安装
```

## 性能基准

先用 `--probes` 构建，并给该 App 授权；运行时 TextEdit 需已打开。

```bash
open -n -W --stdout /tmp/bench.txt dist/GoToFinder.app \
  --args --bench-panels --iterations 20 --trigger-app com.apple.TextEdit
```

闸门是 `panelOnScreen→overlay` 的 p50 ≤ 75ms、p95 ≤ 110ms。

## 探针参数

只在 debug 或 `--probes` 构建里生效；发布版只接受 `--check-permissions`。参数用法见
`Sources/GoToFinder/main.swift`。

| 参数 | 用途 |
|---|---|
| `--diagnose` | 导出前台对话框的 AX 树 |
| `--verify-all` / `--verify-jump` / `--verify-auto-jump` | 端到端跳转验证 |
| `--watch-panels` / `--watch-finder` | 观察面板与访达目录事件 |
| `--dump-memory` / `--dump-favorites` | 查看本地记忆库 |

## 已验证的系统限制

公开的辅助功能接口不能直接修改文件对话框的目录，也不能可靠地隐藏“前往文件夹”表单，
所以跳转走侧边栏选择，失败时回退到 `⌘⇧G`。跳转成功只认面板当前目录等于目标。
