#!/bin/sh
# Installs or updates Gloss: curl -fsSL https://raw.githubusercontent.com/djordjejanjic/gloss/main/install.sh | sh
# To use another folder, set GLOSS_DIR.
set -eu

fail() { echo "Gloss: $1" >&2; exit 1; }

# The Developer ID signature of Gloss. macOS connects the permissions to it, so they stay after an update.
signature='identifier "com.sysi.gloss" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = "3M5542X5FX"'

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
    codesign --verify --strict -R="$signature" "$work/Gloss.app" 2>/dev/null || fail "The signature of the app is not correct."

    if [ -e "$app" ]; then
        pkill -f "^$app/Contents/MacOS/Gloss" || true
        if ! codesign --verify -R="$signature" "$app" 2>/dev/null; then
            # Version 0.1.0 and local builds have a different signature. Their permissions do not work for this app.
            tccutil reset Accessibility com.sysi.gloss >/dev/null 2>&1 || true
            tccutil reset ScreenCapture com.sysi.gloss >/dev/null 2>&1 || true
            echo "The signature of Gloss changed. Give the permissions again, one time only."
        fi
        rm -rf "$app"
    fi
    ditto "$work/Gloss.app" "$app"
    open "$app"

    echo "Gloss is installed in $folder. Its icon is in the menu bar."
    if [ ! -d /Applications/Ollama.app ] && ! command -v ollama >/dev/null 2>&1; then
        echo "To translate on your Mac, you also need Ollama: https://ollama.com/download/mac"
    fi
}

main
