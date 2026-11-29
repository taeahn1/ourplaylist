#!/bin/bash
# Run on the Mac: capture App Store screenshots on 6.9" iPhone and 13" iPad into /tmp/store/<device>/
set -uo pipefail
cd "$(dirname "$0")/.."
xcodegen generate -q
rm -rf /tmp/store && mkdir -p /tmp/store
for dev in "iPhone 16 Pro Max" "iPad Pro 13-inch (M4)"; do
  out="/tmp/store/$(echo "$dev" | tr -cd '[:alnum:]')"
  mkdir -p "$out"
  xcrun simctl shutdown all 2>/dev/null || true
  xcrun simctl boot "$dev" 2>/dev/null || true
  xcrun simctl status_bar "$dev" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 2>/dev/null || true
  TEST_RUNNER_SCREENSHOT_DIR="$out" xcodebuild test -project OurSongs.xcodeproj -scheme OurSongs \
    -destination "platform=iOS Simulator,name=$dev" \
    -only-testing:OurSongsUITests/StoreShots CODE_SIGNING_ALLOWED=NO -quiet 2>&1 | grep -E "error:|\*\*" || true
  ls "$out"
done
