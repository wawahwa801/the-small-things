#!/bin/zsh
# Builds the app into ./build and registers its Safari extension.
set -euo pipefail
cd "$(dirname "$0")/.."

# A random token, private to this machine, stops websites from driving the app's URL scheme.
mkdir -p Config
if [[ ! -f Config/Secrets.xcconfig ]]; then
  echo "SMALLTHINGS_TOKEN = $(uuidgen)" > Config/Secrets.xcconfig
fi

[[ -f Extension/Resources/icon-128.png ]] || swift scripts/make_icons.swift Extension/Resources

xcodegen generate --quiet
xcodebuild -project TheSmallThings.xcodeproj -scheme TheSmallThings -configuration Release \
  -derivedDataPath build/derived -quiet build

pkill -x TheSmallThings || true
rm -rf build/TheSmallThings.app
cp -R build/derived/Build/Products/Release/TheSmallThings.app build/
# Only the copy in build/ should handle links, or a stale build could answer them.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
for product in build/{derived,review}/Build/Products/Release/TheSmallThings.app; do
  if [[ -d "$product" ]]; then
    pluginkit -r "$product/Contents/PlugIns/TheSmallThingsExtension.appex" || true
    $LSREGISTER -u "$product" || true
  fi
done
$LSREGISTER -f build/TheSmallThings.app
pluginkit -a build/TheSmallThings.app/Contents/PlugIns/TheSmallThingsExtension.appex
echo "Built: $PWD/build/TheSmallThings.app"
