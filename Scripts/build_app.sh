#!/bin/bash
# 组装可安装的 GoToFinder.app（含图标），签名后产出 DMG + zip。
# 用法：
#   ./Scripts/build_app.sh          # release
#   ./Scripts/build_app.sh --debug  # debug
#   ./Scripts/build_app.sh --skip-dmg
#   ./Scripts/build_app.sh --adhoc  # CI 用：ad-hoc 签名，不要求本机自签名证书
#   ./Scripts/build_app.sh --probes # 带自检/基准启动参数的本机测试构建，不出 DMG，不可发布
# 可用 GOTOFINDER_SIGN_IDENTITY 覆盖身份名（默认 GoToFinder Self-Signed）。
# --adhoc 产物仅供测试，不可直接分发（无 Developer ID / 未公证）。
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"

CONFIG=release
SKIP_DMG=0
ADHOC=0
PROBES=0
for arg in "$@"; do
  case "$arg" in
    --debug) CONFIG=debug ;;
    --skip-dmg) SKIP_DMG=1 ;;
    --adhoc) ADHOC=1 ;;
    --probes) PROBES=1; SKIP_DMG=1 ;;
    *) echo "unknown option: $arg"; exit 2 ;;
  esac
done

IDENTITY="${GOTOFINDER_SIGN_IDENTITY:-GoToFinder Self-Signed}"
APP="$ROOT/dist/GoToFinder.app"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)"
BUILD="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Resources/Info.plist)"

echo "==> swift build -c $CONFIG --product GoToFinder"
source Scripts/sdk.sh
gf_select_sdk
SWIFT_FLAGS=(-c "$CONFIG" --product GoToFinder)
# 发布版出通用二进制，Intel 机器（macOS 14+）也能运行。
[[ "$CONFIG" == release ]] && SWIFT_FLAGS+=(--arch arm64 --arch x86_64)
if [[ "$PROBES" -eq 1 ]]; then
  echo "==> 探针构建：接受自检启动参数，仅供本机测试，不可发布"
  SWIFT_FLAGS+=(-Xswiftc -DGTF_PROBES)
fi
swift build "${SWIFT_FLAGS[@]}"

# 非发布构建的压缩包和 DMG 带后缀，避免和发布产物混淆。
SUFFIX=""
[[ "$CONFIG" == debug ]] && SUFFIX="-debug"
[[ "$PROBES" -eq 1 ]] && SUFFIX="-probes"

BIN="$(swift build "${SWIFT_FLAGS[@]}" --show-bin-path)/GoToFinder"

echo "==> assemble $APP (version $VERSION build $BUILD)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GoToFinder"
cp Resources/Info.plist "$APP/Contents/Info.plist"
for lproj in Resources/*.lproj; do
  [[ -d "$lproj" ]] && cp -R "$lproj" "$APP/Contents/Resources/"
done
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> generate AppIcon.icns"
ICON_WORK="$ROOT/dist/.iconbuild"
rm -rf "$ICON_WORK" && mkdir -p "$ICON_WORK"
swift Scripts/make_icon.swift "$ICON_WORK/AppIcon.icns"
cp "$ICON_WORK/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

if [[ "$ADHOC" -eq 1 ]]; then
  echo "==> codesign ad-hoc (仅供测试，不可直接分发)"
  codesign --force --deep --options runtime --entitlements Resources/GoToFinder.entitlements \
    --timestamp=none --sign - "$APP"
else
  if ! security find-identity -v -p codesigning 2>/dev/null | grep -qF "$IDENTITY"; then
    echo "ERROR: 找不到代码签名身份 \"$IDENTITY\"（security find-identity -v -p codesigning 为空）。"
    echo "       先创建并信任自签名证书，或设置 GOTOFINDER_SIGN_IDENTITY；CI 请加 --adhoc。"
    exit 1
  fi

  echo "==> codesign with identity: $IDENTITY"
  codesign --force --deep --options runtime --entitlements Resources/GoToFinder.entitlements \
    --timestamp=none --sign "$IDENTITY" "$APP"
fi

echo "==> verify"
codesign --verify --deep --strict --verbose=2 "$APP"
echo "==> identity / cdhash"
codesign -dv --verbose=4 "$APP" 2>&1 | grep -E "Identifier|Authority|TeamIdentifier|Signature|CDHash="
echo "==> designated requirement"
codesign -d -r- "$APP" 2>&1 | tail -2

echo "==> bundle layout"
find "$APP/Contents" -maxdepth 2 -mindepth 1 | sed "s|$APP/||" | sort

echo "==> zip backup"
ZIP="$ROOT/dist/GoToFinder-$VERSION$SUFFIX.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "zip: $ZIP"

if [[ "$SKIP_DMG" -eq 0 ]]; then
  echo "==> build DMG"
  STAGE="$ROOT/dist/.dmg-stage"
  DMG="$ROOT/dist/GoToFinder-$VERSION$SUFFIX.dmg"
  rm -rf "$STAGE" && mkdir -p "$STAGE"
  ditto "$APP" "$STAGE/GoToFinder.app"
  ln -s /Applications "$STAGE/Applications"
  rm -f "$DMG"
  hdiutil create -volname "GoToFinder $VERSION" -srcfolder "$STAGE" \
    -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null
  rm -rf "$STAGE"
  hdiutil verify "$DMG"
  echo "dmg: $DMG"
fi

echo "==> done"
echo "install: ./Scripts/install.sh                 # 复制到 /Applications（推荐）"
echo "manual:  open dist/GoToFinder-$VERSION$SUFFIX.dmg    # 拖到 Applications"
echo "run:     open /Applications/GoToFinder.app"
echo "perm:    /Applications/GoToFinder.app/Contents/MacOS/GoToFinder --check-permissions"
