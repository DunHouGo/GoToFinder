#!/usr/bin/env bash
# 唯一的验收闸门：swift build → 全量测试。任一步失败即以非零码退出。
#
#   ./Scripts/check.sh                       # 构建 + 全部用例
#   ./Scripts/check.sh --filter FolderSearch # 构建 + 只跑匹配的用例（先定位再跑全量）
#   ./Scripts/check.sh --list                # 列出所有用例（suite.case）
#
# 失败时脚本最后一行是 "CHECK FAILED: ..."，可直接粘进报告。
# SDK 探测见 Scripts/sdk.sh（默认 SDK 的 SwiftUI 宏插件缺失时自动回退）。
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

source Scripts/sdk.sh
gf_select_sdk

echo "== swift build =="
if ! swift build; then
    echo "CHECK FAILED: build"
    exit 1
fi

echo
echo "== swift run GoToFinderKitTests =="
swift run GoToFinderKitTests -- "$@"
status=$?
if [ "$status" -ne 0 ]; then
    echo
    echo "CHECK FAILED: tests exit=$status"
    exit "$status"
fi

echo
echo "CHECK PASSED: build + all tests"
