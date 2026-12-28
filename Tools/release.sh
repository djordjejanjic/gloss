#!/bin/sh
# Builds Gloss, sends it to Apple for notarization, and puts Gloss.zip and its checksum in build/dist.
# You need an Apple developer account in Xcode, and its team in Config/Local.xcconfig.
set -eu
cd "$(dirname "$0")/.."
archive=build/Gloss.xcarchive
app=build/notarized/Gloss.app

xcodegen generate -q
rm -rf "$archive" build/notarized build/dist
xcodebuild -project Gloss.xcodeproj -scheme Gloss -configuration Release -derivedDataPath build/dist-dd \
    -destination 'generic/platform=macOS' -archivePath "$archive" -quiet archive
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist Tools/ExportOptions.plist \
    -exportPath build/upload -allowProvisioningUpdates

echo "Waiting for Apple"
tries=0
until xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath build/notarized >build/notarized.log 2>&1; do
    tries=$((tries + 1))
    [ "$tries" -lt 80 ] || { cat build/notarized.log >&2; exit 1; }
    sleep 15
done
xcrun stapler validate -q "$app"
spctl --assess --type execute "$app"

mkdir -p build/dist
ditto -c -k --keepParent "$app" build/dist/Gloss.zip
cd build/dist
shasum -a 256 Gloss.zip > Gloss.zip.sha256
cat Gloss.zip.sha256
