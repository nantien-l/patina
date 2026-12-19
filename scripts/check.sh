#!/bin/sh
# 專案的自動檢查：揮拍重播、邏輯測試、編譯 App。House Party 每做完一步都會跑。
set -eu
cd "$(dirname "$0")/.."
BUILD="${TMPDIR:-/tmp}/patina-check"
mkdir -p "$BUILD"

echo "== Replay"
swiftc patina/Motion/BeatDetector.swift Tests/Motion/Replay.swift -o "$BUILD/replay"
"$BUILD/replay"

echo "== Logic tests"
swift test --package-path Tests/Logic --scratch-path "$BUILD/logic" --disable-xctest

echo "== App build"
xcodebuild -project patina.xcodeproj -scheme patina -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$BUILD/app" \
  -quiet CODE_SIGNING_ALLOWED=NO build
echo "All checks passed"
