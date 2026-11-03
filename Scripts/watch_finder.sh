#!/bin/bash
# 一键自证“Finder 目录被记下来了”。
# 你只需要做一件事：运行本脚本后，在 Finder 里切换一次目录。
set -euo pipefail

cd "$(dirname "$0")/.."
APP="$(pwd)/dist/GoToFinder.app"
LOG_DIR="$HOME/Library/Logs/GoToFinder"

if [[ ! -x "$APP/Contents/MacOS/GoToFinder" ]]; then
  echo "找不到 $APP，请先运行 ./Scripts/build_app.sh"
  exit 1
fi

mkdir -p "$LOG_DIR"
BEFORE="$(ls -t "$LOG_DIR"/watch-finder-*.txt 2>/dev/null | head -1 || true)"

echo "==> 启动 watch-finder（45 秒）"
open -n "$APP" --args --watch-finder --seconds 45
echo "==> 现在请在 Finder 里切换一次目录（⌘1/⌘2、点击侧栏、前进后退都可以）"
echo "    识别到的目录与写入的行会实时打印在下面；Ctrl-C 结束。"

FOUND=""
for _ in $(seq 1 120); do
  NEWEST="$(ls -t "$LOG_DIR"/watch-finder-*.txt 2>/dev/null | head -1 || true)"
  if [[ -n "$NEWEST" && "$NEWEST" != "$BEFORE" ]]; then
    FOUND="$NEWEST"
    break
  fi
  sleep 0.5
done

if [[ -z "$FOUND" ]]; then
  echo "没有找到 watch-finder transcript；请检查 $LOG_DIR/gotofinder-*.log"
  exit 1
fi

echo "==> transcript: $FOUND"
tail -f "$FOUND"
