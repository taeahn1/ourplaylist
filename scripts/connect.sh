#!/bin/bash
# Local (Windows) helper: attach to the newest dev-mac session and install signing material.
# Secrets live in ~/.sharelist-ci (never in the repo).
set -uo pipefail
export PATH="/c/Program Files/GitHub CLI:$PATH"
CI=~/.sharelist-ci
R=taeahn1/ourplaylist

for i in $(seq 1 60); do
  B=$(gh issue list -R $R -s open -L 1 --json body -q '.[0].body' 2>/dev/null)
  [ -n "$B" ] && break; sleep 10
done
H=$(echo "$B" | sed -n 's/.*host=\(.*\)/\1/p')
[ -z "$H" ] && { echo "no session host"; exit 1; }
sed -i "s/HostName .*/HostName $H/" ~/.ssh/config
for i in $(seq 1 12); do ssh -o ConnectTimeout=20 mac true 2>/dev/null && break; sleep 10; done
echo "connected: $H"

read APP EXT < $CI/profiles.txt
scp -q -o LogLevel=ERROR $CI/dist2.p12 mac:/tmp/dist.p12
scp -q -o LogLevel=ERROR ${ASC_KEY_PATH:-$HOME/Downloads/AuthKey_${ASC_KEY_ID:?set ASC_KEY_ID}.p8} mac:/tmp/AuthKey.p8
scp -q -o LogLevel=ERROR "$CI/$APP.mobileprovision" "$CI/$EXT.mobileprovision" mac:/tmp/
ssh mac "set -e
mkdir -p ~/asc && mv /tmp/AuthKey.p8 ~/asc/AuthKey.p8 && chmod 600 ~/asc/AuthKey.p8
mkdir -p ~/Library/MobileDevice/Provisioning\ Profiles
mv /tmp/$APP.mobileprovision /tmp/$EXT.mobileprovision ~/Library/MobileDevice/Provisioning\ Profiles/
security create-keychain -p build build.keychain 2>/dev/null || true
security unlock-keychain -p build build.keychain
security set-keychain-settings -lut 21600 build.keychain
security list-keychains -d user -s build.keychain \$(security list-keychains -d user | tr -d '\"')
security default-keychain -s build.keychain
security import /tmp/dist.p12 -k build.keychain -P sharelist-ci -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k build build.keychain >/dev/null 2>&1
rm -f /tmp/dist.p12
security find-identity -v -p codesigning build.keychain | tail -2" 2>&1 | grep -v Warning
echo "APP_PROFILE=$APP EXT_PROFILE=$EXT"
