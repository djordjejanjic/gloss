#!/bin/sh
# Builds Gloss.zip and its checksum in build/dist. The app has no Apple certificate in it.
set -eu
cd "$(dirname "$0")/.."
xcodegen generate -q
xcodebuild -project Gloss.xcodeproj -scheme Gloss -configuration Release -derivedDataPath build/dist-dd \
    -destination 'generic/platform=macOS' -quiet \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=all build
rm -rf build/dist
mkdir -p build/dist
ditto -c -k --keepParent build/dist-dd/Build/Products/Release/Gloss.app build/dist/Gloss.zip
cd build/dist
shasum -a 256 Gloss.zip > Gloss.zip.sha256
cat Gloss.zip.sha256
