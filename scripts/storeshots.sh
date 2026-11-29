#!/bin/bash
# Run on the Mac: capture App Store screenshots into /tmp/store/<lang>/<device>/   (LANGS="en ko" by default)
set -uo pipefail
cd "$(dirname "$0")/.."
xcodegen generate -q
IFS=, ; for dev in ${DEVICES:-iPhone 16 Pro Max,iPad Pro 13-inch (M4)}; do unset IFS
  xcrun simctl shutdown all 2>/dev/null || true
  xcrun simctl boot "$dev" 2>/dev/null || true
  xcrun simctl status_bar "$dev" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 2>/dev/null || true
  for lang in ${LANGS:-en ko}; do
    out="/tmp/store/$lang/$(echo "$dev" | tr -cd '[:alnum:]')"
    rm -rf "$out" && mkdir -p "$out"
    TEST_RUNNER_SCREENSHOT_DIR="$out" TEST_RUNNER_STORE_LANG="$lang" xcodebuild test -project OurSongs.xcodeproj -scheme OurSongs \
      -destination "platform=iOS Simulator,name=$dev" \
      -only-testing:OurSongsUITests/StoreShots CODE_SIGNING_ALLOWED=NO -quiet 2>&1 | grep -E "error:|\*\*" || true
    echo "$lang $dev: $(ls "$out" | wc -l) shots"
  done
done
