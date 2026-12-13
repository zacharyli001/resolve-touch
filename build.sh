#!/bin/bash
# Resolve Touch 可重复构建脚本
# 用法：./build.sh [--no-clean]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

APP_NAME="Resolve Touch"
APP="$ROOT/dist/$APP_NAME.app"
CONFIG="${CONFIG:-release}"
DIST="$ROOT/dist"

export TMPDIR="$ROOT/.tmp"
export CLANG_MODULE_CACHE_PATH="$ROOT/.modcache"
export SWIFT_MODULECACHE_PATH="$ROOT/.modcache"
mkdir -p "$TMPDIR" "$ROOT/.modcache" "$DIST"

if [ "${1:-}" != "--no-clean" ]; then
    rm -rf "$APP"
fi

echo "==> 1/5 生成图标"
if python3 -c "import PIL" >/dev/null 2>&1; then
    python3 scripts/make_icon.py Resources/AppIcon-1024.png >/dev/null
    ICONSET="$ROOT/.build/AppIcon.iconset"
    rm -rf "$ICONSET"
    mkdir -p "$ICONSET"
    for spec in "16:16x16" "32:16x16@2x" "32:32x32" "64:32x32@2x" "128:128x128" "256:128x128@2x" "256:256x256" "512:256x256@2x" "512:512x512" "1024:512x512@2x"; do
        px="${spec%%:*}"
        name="${spec##*:}"
        sips -z "$px" "$px" Resources/AppIcon-1024.png --out "$ICONSET/icon_${name}.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$ROOT/Resources/AppIcon.icns"
else
    echo "    未检测到 Pillow，跳过图标生成（应用仍可构建）"
fi

echo "==> 2/5 编译（${CONFIG}）"
SWIFT_FLAGS=(--disable-sandbox --scratch-path "$ROOT/.build" --cache-path "$ROOT/.spm/cache" --config-path "$ROOT/.spm/config" --security-path "$ROOT/.spm/security")
swift build -c "$CONFIG" "${SWIFT_FLAGS[@]}"
BIN_DIR="$(swift build -c "$CONFIG" "${SWIFT_FLAGS[@]}" --show-bin-path)"
BIN="$BIN_DIR/ResolveTouch"
test -x "$BIN"

echo "==> 3/5 组装 .app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ResolveTouch"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> 4/5 签名（ad-hoc）"
codesign --force --sign - --timestamp=none "$APP" >/dev/null
codesign --verify --deep --strict "$APP"
echo "    $(codesign -dv "$APP" 2>&1 | grep -E 'Identifier|Signature' | tr '\n' ' ')"

echo "==> 5/5 清理扩展属性并打包"
xattr -cr "$APP" || true
rm -f "$DIST/ResolveTouch-1.0.1.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/ResolveTouch-1.0.1.zip"

echo ""
echo "构建完成："
echo "  $APP"
echo "  $DIST/ResolveTouch-1.0.1.zip"
echo ""
echo "首次运行："
echo "  1. 双击 $APP"
echo "  2. 在系统设置 → 隐私与安全性 → 辅助功能 中勾选 Resolve Touch"
echo "  3. 回到达芬奇剪辑页，菜单栏图标 → 重新校准时间线区域"
