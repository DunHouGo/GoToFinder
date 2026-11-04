#!/bin/bash
# 构建 GoToFinder.app 并覆盖安装到 /Applications。
# 用法：
#   ./Scripts/build_install.sh
#   ./Scripts/build_install.sh --debug
#   ./Scripts/build_install.sh --launch
#   ./Scripts/build_install.sh --dmg
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_CONFIG=release
BUILD_DMG=0
LAUNCH=0

usage() {
  cat <<'USAGE'
用法: ./Scripts/build_install.sh [选项]

构建并覆盖安装版 /Applications/GoToFinder.app。默认使用 Release 构建，安装后不启动。

选项:
  --debug    使用 Debug 构建
  --launch   安装后启动 GoToFinder
  --dmg      同时生成 DMG 安装镜像
  -h, --help 显示帮助
USAGE
}

for arg in "$@"; do
  case "$arg" in
    --debug)
      BUILD_CONFIG=debug
      ;;
    --launch)
      LAUNCH=1
      ;;
    --dmg)
      BUILD_DMG=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: 未知选项: $arg" >&2
      usage >&2
      exit 2
      ;;
  esac
done

cd "$ROOT"
if [[ "$BUILD_CONFIG" == debug ]]; then
  if [[ "$BUILD_DMG" -eq 1 ]]; then
    "$ROOT/Scripts/build_app.sh" --debug
  else
    "$ROOT/Scripts/build_app.sh" --debug --skip-dmg
  fi
elif [[ "$BUILD_DMG" -eq 1 ]]; then
  "$ROOT/Scripts/build_app.sh"
else
  "$ROOT/Scripts/build_app.sh" --skip-dmg
fi

if [[ "$LAUNCH" -eq 1 ]]; then
  "$ROOT/Scripts/install.sh" --launch
else
  "$ROOT/Scripts/install.sh"
fi
