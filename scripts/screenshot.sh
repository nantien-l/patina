#!/bin/sh
# 把 screens.txt 列出的畫面（最多 4 個）拍到 $FRIDAY_SCREENSHOT_DIR，沒設定就放 screenshots/。
# 可用的畫面名稱見 patina/Program/DebugScreen.swift。用自己的模擬器，不碰你開著的。
set -eu
cd "$(dirname "$0")/.."
BUILD="${TMPDIR:-/tmp}/patina-check"
OUT="${FRIDAY_SCREENSHOT_DIR:-screenshots}"
NAME="Patina House Party"
mkdir -p "$BUILD" "$OUT"

xcodebuild -project patina.xcodeproj -scheme patina -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$BUILD/app" \
  -quiet CODE_SIGNING_ALLOWED=NO build
APP="$BUILD/app/Build/Products/Debug-iphonesimulator/patina.app"
ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")

DEVICE=$(xcrun simctl list devices available | sed -n "s/^ *$NAME (\([0-9A-F-]*\)).*/\1/p" | head -1)
[ -n "$DEVICE" ] || DEVICE=$(xcrun simctl create "$NAME" "iPhone 17")
# 拍完就關掉，把記憶體還給本機模型。
trap 'xcrun simctl shutdown "$DEVICE" >/dev/null 2>&1 || true' EXIT
xcrun simctl bootstatus "$DEVICE" -b >/dev/null
xcrun simctl status_bar "$DEVICE" override --time 9:41 --batteryState charged --batteryLevel 100
xcrun simctl install "$DEVICE" "$APP"

n=0
for screen in $(head -4 scripts/screens.txt); do
  n=$((n + 1))
  xcrun simctl launch --terminate-running-process "$DEVICE" "$ID" -screen "$screen" >/dev/null
  # 連續兩張一樣就是轉場結束；指揮台一直有動畫，所以最多試 6 次。
  before=""
  for _ in 1 2 3 4 5 6; do
    sleep 1
    xcrun simctl io "$DEVICE" screenshot --type=png "$BUILD/$screen.png" >/dev/null 2>&1
    now=$(shasum < "$BUILD/$screen.png")
    [ "$now" != "$before" ] || break
    before=$now
  done
  sips --resampleHeight 1400 "$BUILD/$screen.png" --out "$OUT/$n-$screen.png" >/dev/null
  echo "$OUT/$n-$screen.png"
done
