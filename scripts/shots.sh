#!/bin/bash
# Run on the Mac: regenerate project, build, run screenshot UI tests into /tmp/shots.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate -q
rm -rf /tmp/shots && mkdir -p /tmp/shots
SCREENSHOT_DIR=/tmp/shots xcodebuild test \
  -project OurSongs.xcodeproj -scheme OurSongs \
  -destination "platform=iOS Simulator,name=iPhone 16 Pro" \
  -only-testing:OurSongsUITests ${ONLY:+-only-testing:OurSongsUITests/ScreenshotTests/$ONLY} \
  CODE_SIGNING_ALLOWED=NO -quiet 2>&1 | grep -E "error:|warning: unre|Test Case|\*\*" || true
ls /tmp/shots
