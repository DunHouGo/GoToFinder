#!/usr/bin/env bash
# 选择可用的 macOS SDK，供 check.sh / build_app.sh source。
#
# 背景：新版 Command Line Tools 的默认 SDK 可能夹带依赖宏插件的 SwiftUI
# （例如 MacOSX27.2.sdk 的 @State 走 SwiftUIMacros，而本机工具链没有该插件），
# 直接 `swift build` 会在与本项目无关的地方编译失败。这里用一个最小 SwiftUI
# 片段实测每个候选 SDK，第一个能编过的才拿来用；都编不过就退回默认，让真实错误暴露。
# 显式设置 SDKROOT 时尊重用户选择，不再探测。
#
# 调用方式（在仓库根目录）：
#   source Scripts/sdk.sh
#   gf_select_sdk

gf_select_sdk() {
    local probe_dir="$PWD/.build/check-sdk"
    local probe_src="$probe_dir/probe.swift"
    mkdir -p "$probe_dir" || return 0
    cat > "$probe_src" <<'SWIFT'
import SwiftUI
struct CheckSDKProbeView: View {
    @State private var value = 0
    var body: some View { Text("\(value)") }
}
SWIFT

    local toolchain_stamp
    toolchain_stamp="$(xcrun --find swiftc 2>/dev/null || echo swiftc)$(swift --version 2>/dev/null | head -1)"

    # 探测结果按 (SDK 路径, 工具链) 缓存，避免每次构建都多花一轮类型检查。
    gf_sdk_works() {
        local sdk="$1" marker
        marker="$probe_dir/$(printf '%s\n%s' "${sdk:-<default>}" "$toolchain_stamp" \
            | shasum -a 256 | cut -c1-16).ok"
        [ -f "$marker" ] && return 0
        if [ -n "$sdk" ]; then
            swiftc -typecheck -sdk "$sdk" "$probe_src" >/dev/null 2>&1 || return 1
        else
            swiftc -typecheck "$probe_src" >/dev/null 2>&1 || return 1
        fi
        : > "$marker"
    }

    local chosen_sdk=""
    if [ -n "${SDKROOT:-}" ]; then
        echo "SDK: $SDKROOT (from SDKROOT)"
        return 0
    fi
    if gf_sdk_works ""; then
        echo "SDK: default ($(xcrun --show-sdk-path 2>/dev/null || echo unknown))"
        return 0
    fi

    local default_sdk candidate
    default_sdk="$(xcrun --show-sdk-path 2>/dev/null || true)"
    for candidate in $(ls -d /Library/Developer/CommandLineTools/SDKs/*.sdk \
        /Applications/Xcode*.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/*.sdk \
        2>/dev/null | sort -r); do
        [ -d "$candidate" ] || continue
        [ "$candidate" = "$default_sdk" ] && continue
        if gf_sdk_works "$candidate"; then
            chosen_sdk="$candidate"
            break
        fi
    done
    if [ -n "$chosen_sdk" ]; then
        export SDKROOT="$chosen_sdk"
        echo "SDK: $chosen_sdk (default SDK failed the SwiftUI macro probe)"
    else
        echo "SDK: default ($(xcrun --show-sdk-path 2>/dev/null || echo unknown)); no SDK passed the probe, build errors will be shown as-is"
    fi
}
