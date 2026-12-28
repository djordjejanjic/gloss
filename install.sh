#!/bin/sh
# Installs or updates Gloss: curl -fsSL https://raw.githubusercontent.com/djordjejanjic/gloss/main/install.sh | sh
# To use another folder, set GLOSS_DIR.
set -eu

fail() { echo "Gloss: $1" >&2; exit 1; }

main() {
    release="https://github.com/djordjejanjic/gloss/releases/latest/download"
    folder="${GLOSS_DIR:-/Applications}"
    app="$folder/Gloss.app"

    [ "$(uname -s)" = Darwin ] || fail "This app is for macOS only."
    [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || fail "You need macOS 26 or later."
    [ -w "$folder" ] || fail "You cannot write to $folder. Set GLOSS_DIR to another folder."

    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT
    echo "Downloading Gloss"
    curl -fsSL -o "$work/Gloss.zip" "$release/Gloss.zip" || fail "The download failed."
    curl -fsSL -o "$work/Gloss.zip.sha256" "$release/Gloss.zip.sha256" || fail "The download failed."
    (cd "$work" && shasum -a 256 -c Gloss.zip.sha256 >/dev/null 2>&1) || fail "The checksum of the download is not correct."
    ditto -x -k "$work/Gloss.zip" "$work"
    codesign --verify --strict "$work/Gloss.app" || fail "The app in the download is damaged."

    if [ -e "$app" ]; then
        pkill -f "^$app/Contents/MacOS/Gloss" || true
        rm -rf "$app"
        # macOS connects a permission to one build of the app. Remove the old entries, so that Gloss can ask again.
        tccutil reset Accessibility com.sysi.gloss >/dev/null 2>&1 || true
        tccutil reset ScreenCapture com.sysi.gloss >/dev/null 2>&1 || true
    fi
    ditto "$work/Gloss.app" "$app"
    open "$app"

    echo "Gloss is installed in $folder. Its icon is in the menu bar."
    if [ ! -d /Applications/Ollama.app ] && ! command -v ollama >/dev/null 2>&1; then
        echo "To translate on your Mac, you also need Ollama: https://ollama.com/download/mac"
    fi
}

main
