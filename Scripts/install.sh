#!/bin/bash
# 把 GoToFinder.app 安装到 /Applications。
# 用法：
#   ./Scripts/install.sh                       # 用 dist/GoToFinder.app
#   ./Scripts/install.sh /path/GoToFinder.app  # 用指定 App（例如挂载 DMG 后拖出来的）
#   ./Scripts/install.sh --launch              # 安装后启动
# 幂等：重复执行会先退出运行中的实例、删除旧版本，再覆盖安装。
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
DEST="/Applications/GoToFinder.app"

SOURCE=""
LAUNCH=0
for arg in "$@"; do
  case "$arg" in
    --launch) LAUNCH=1 ;;
    *) SOURCE="$arg" ;;
  esac
done

if [[ -z "$SOURCE" ]]; then
  SOURCE="$ROOT/dist/GoToFinder.app"
fi
if [[ ! -d "$SOURCE" ]]; then
  echo "ERROR: 找不到 App: $SOURCE"
  echo "       先运行 ./Scripts/build_app.sh，或挂载 DMG 后传入 GoToFinder.app 的路径。"
  exit 2
fi
SOURCE="$(cd "$SOURCE/.." && pwd)/$(basename "$SOURCE")"

if [[ ! -w "/Applications" ]]; then
  echo "ERROR: 当前用户对 /Applications 没有写权限。请用管理员账户执行，或手动把 App 拖进去。"
  exit 3
fi

echo "==> quit running instances"
if pgrep -x GoToFinder >/dev/null 2>&1; then
  osascript -e 'tell application "GoToFinder" to quit' >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6; do
    pgrep -x GoToFinder >/dev/null 2>&1 || break
    sleep 0.5
  done
  if pgrep -x GoToFinder >/dev/null 2>&1; then
    echo "    still running, sending SIGTERM"
    pkill -x GoToFinder || true
    sleep 1
  fi
fi
if pgrep -x GoToFinder >/dev/null 2>&1; then
  echo "WARN: 无法退出旧的 GoToFinder 实例，继续覆盖安装。"
fi

echo "==> remove old $DEST"
rm -rf "$DEST"

echo "==> copy $SOURCE -> $DEST"
ditto "$SOURCE" "$DEST"

echo "==> clear quarantine attribute"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

echo "==> verify signature"
codesign --verify --deep --strict --verbose=2 "$DEST"

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$DEST/Contents/Info.plist")"
echo "installed: $DEST (version $VERSION)"
echo "icon:      $DEST/Contents/Resources/AppIcon.icns"

cat <<'NOTICE'

NOTE: 这是本机自签名的构建，只能在这台机器上直接打开：
  1. 安装后如果系统设置里「辅助功能 / 输入监控」对 GoToFinder 的勾选失效
     （App 路径从 dist 换到 /Applications 后，TCC 可能要求重新确认），
     请在 系统设置 → 隐私与安全性 里删掉旧条目，重新添加
     /Applications/GoToFinder.app 并勾选。
  2. 其它 Mac 没有这张自签名证书，首次打开需右键 → 打开，
     或执行 xattr -d com.apple.quarantine /Applications/GoToFinder.app
     （详见 README「安装与分发」）。
NOTICE

echo "check: $DEST/Contents/MacOS/GoToFinder --check-permissions"
if [[ "$LAUNCH" -eq 1 ]]; then
  echo "==> launch"
  open "$DEST"
else
  echo "run:   open $DEST"
fi
echo "done"
