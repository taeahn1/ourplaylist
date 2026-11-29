#!/bin/bash
# Run on the Mac. Archives, signs (automatic, via App Store Connect API key) and uploads to App Store Connect.
# Needs: ~/asc/AuthKey.p8 and env ASC_KEY_ID, ASC_ISSUER_ID, TEAM_ID
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${TEAM_ID:?}"
KEY=~/asc/AuthKey.p8
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
BUILD=$(date -u +%Y%m%d%H%M)

xcodegen generate -q
rm -rf /tmp/OurSongs.xcarchive /tmp/export
xcodebuild archive -project OurSongs.xcodeproj -scheme OurSongs \
  -destination generic/platform=iOS -archivePath /tmp/OurSongs.xcarchive \
  DEVELOPMENT_TEAM="$TEAM_ID" CURRENT_PROJECT_VERSION="$BUILD" "${AUTH[@]}" -quiet

cat > /tmp/ExportOptions.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath /tmp/OurSongs.xcarchive -exportPath /tmp/export \
  -exportOptionsPlist /tmp/ExportOptions.plist "${AUTH[@]}"
echo "Uploaded build $BUILD"
