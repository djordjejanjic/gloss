#!/bin/sh
# Gets llama.cpp, which runs the translation model on the iPhone, and puts it in Vendor/.
set -eu

build=b13747
checksum=fa8ae75385eeda514f4f19eb9617fc43618d81e62316df4df00ee5a17e242b53

cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

curl -fsSL -o "$work/llama.zip" \
    "https://github.com/ggml-org/llama.cpp/releases/download/$build/llama-$build-xcframework.zip"
echo "$checksum  $work/llama.zip" | shasum -a 256 -c - >/dev/null
ditto -xk "$work/llama.zip" "$work"
mkdir -p Vendor
rm -rf Vendor/llama.framework
ditto "$work/build-apple/llama.xcframework/ios-arm64/llama.framework" Vendor/llama.framework
echo "llama.cpp $build is in Vendor/."
