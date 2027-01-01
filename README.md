# GoToFinder

**Mac 上的 Listary 式体验**：在“打开 / 保存”对话框里直接跳到目标文件夹，另带 App 与目录快速搜索。
本项目与 Listary 官方无关。

[English](README.en.md)

![打开对话框下方的跳转栏](docs/images/overlay-bar.png)

## 功能

- **对话框跳转栏**：列出当前目录、收藏、最近目录和访达边栏，单击即跳转；直接输入可搜索，支持中文名称、全拼与拼音首字母，中文输入法组词时实时过滤。
- **自动跳转**：打开对话框时，切到最近在访达里用过的文件夹。
- **检查更新**：有新版本时在菜单和设置里提示，打开下载页，不会自动安装。
- **快速搜索**（默认 `⌥Space`）：启动 App 或打开目录；支持按中文名（如“微信”“终端”）、英文原名、拼音或系统提供的其他语言本地化名称搜索 App；可置顶，最近启动的排在前面；可添加外置硬盘上的 App 目录。

![快速搜索](docs/images/quick-search.png)

## 安装

需要 macOS 14 或更新版本，支持 Apple 芯片和 Intel。

**下载**：[最新版本](https://github.com/DunHouGo/GoToFinder/releases/latest)。安装包未经 Apple 公证，首次打开请在访达里右键选“打开”，
或到“系统设置 → 隐私与安全性”里点“仍要打开”。

**从源码构建**：

```bash
git clone https://github.com/DunHouGo/GoToFinder.git && cd GoToFinder
./Scripts/build_app.sh --adhoc
./Scripts/install.sh --launch
```

`--adhoc` 签名在每次重新构建后都要重新授权。想保留授权，可用自己的签名证书：
`GOTOFINDER_SIGN_IDENTITY="证书名" ./Scripts/build_app.sh`。

## 权限

| 权限 | 用途 |
|---|---|
| 辅助功能 | 识别文件对话框（必需） |
| 输入监控 | 向对话框发送跳转按键（必需） |
| 自动化（访达） | 读取访达当前文件夹 |
| 完全磁盘访问 | 显示访达边栏收藏（可选） |

## 快捷键

| 按键 | 作用 |
|---|---|
| `⌥Space` | 快速搜索（可在设置里修改，或改用双击 `Ctrl`） |
| `⌘1` / `⌘2` | 快速搜索切换 App / 目录 |
| `⌘P` | 置顶 App |
| `↑` `↓` `Return` `Esc` | 选择、执行、关闭 |
| `⌃1`–`⌃9` | 跳转栏：跳到第 n 个收藏 |
| `⌃⌥F` | 跳转栏：跳到访达当前文件夹 |

## 隐私

- 只在检查更新时访问 GitHub（每天一次，可在设置里关闭），不上传任何数据。
- 目录历史和设置只保存在本机，可在设置里清空。
- 日志（`~/Library/Logs/GoToFinder`）含目录路径，发给别人前请先检查。
- 剪贴板路径检测默认关闭。

## 开发

`./Scripts/check.sh` 构建并运行全部测试。更多见 [docs/development.md](docs/development.md) 和 [CHANGELOG.md](CHANGELOG.md)。

## 许可

[Apache-2.0](LICENSE)
