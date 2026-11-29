#!/bin/bash
# Run on the Mac. Archives, signs (automatic, via App Store Connect API key) and uploads to App Store Connect.
# Needs: ~/asc/AuthKey.p8 and env ASC_KEY_ID, ASC_ISSUER_ID, TEAM_ID
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${TEAM_ID:?}" "${PROFILE_UUID:?}" "${EXT_PROFILE_UUID:?}"
export DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
KEY=~/asc/AuthKey.p8
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
BUILD=$(date -u +%Y%m%d%H%M)

# Unlocked keychain so xcodebuild can create/store signing certificates without prompts
KC=~/Library/Keychains/build.keychain-db
if [ ! -f "$KC" ]; then
  security create-keychain -p build build.keychain
fi
security unlock-keychain -p build build.keychain
security set-keychain-settings -lut 21600 build.keychain
security list-keychains -d user -s build.keychain $(security list-keychains -d user | tr -d '"')
security default-keychain -s build.keychain
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k build build.keychain >/dev/null 2>&1 || true

xcodegen generate -q
rm -rf /tmp/OurSongs.xcarchive /tmp/export
xcodebuild archive -project OurSongs.xcodeproj -scheme OurSongs   -destination generic/platform=iOS -archivePath /tmp/OurSongs.xcarchive   DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution"   APP_PROFILE="$PROFILE_UUID" EXT_PROFILE="$EXT_PROFILE_UUID" CURRENT_PROJECT_VERSION="$BUILD" -quiet

cat > /tmp/ExportOptions.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>export</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>provisioningProfiles</key><dict><key>io.github.taeahn1.sharelist</key><string>$PROFILE_UUID</string><key>io.github.taeahn1.sharelist.share</key><string>$EXT_PROFILE_UUID</string></dict>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath /tmp/OurSongs.xcarchive -exportPath /tmp/export \
  -exportOptionsPlist /tmp/ExportOptions.plist "${AUTH[@]}"
# Upload with altool + API key (more reliable than Xcode's account session on CI)
mkdir -p ~/private_keys && cp "$KEY" ~/private_keys/AuthKey_$ASC_KEY_ID.p8
xcrun altool --upload-app -f /tmp/export/*.ipa -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" 2>&1 | tail -3
echo "Uploaded build $BUILD"
