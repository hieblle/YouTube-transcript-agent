#!/bin/bash
#
# Builds YTScribe.app from the Swift package.
#
#   ./Scripts/build_app.sh              # build into ./dist
#   ./Scripts/build_app.sh --install    # build and copy to /Applications
#   ./Scripts/build_app.sh --run        # build and launch
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="YTScribe"
BUNDLE_ID="academy.dbrains.ytscribe"
VERSION="1.0.0"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"

INSTALL=0
RUN=0
for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=1 ;;
        --run) RUN=1 ;;
        *) echo "Unbekannte Option: $arg" >&2; exit 1 ;;
    esac
done

if [[ "$(uname)" != "Darwin" ]]; then
    echo "Dieses Skript läuft nur auf macOS." >&2
    exit 1
fi

echo "==> Baue Release-Binary"
cd "$ROOT"
if swift build -c release --arch arm64 --arch x86_64 2>/dev/null; then
    BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"
    echo "    universal (arm64 + x86_64)"
else
    echo "    universal build nicht möglich, baue für diese Architektur"
    swift build -c release
    BIN="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

echo "==> Baue App-Bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>YTScribe</string>
</dict>
</plist>
PLIST

printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> Signiere ad-hoc"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || \
    echo "    Signieren übersprungen (codesign nicht verfügbar)"

echo "==> Fertig: $APP"

if [[ $INSTALL -eq 1 ]]; then
    echo "==> Installiere nach /Applications"
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP" "/Applications/$APP_NAME.app"
    APP="/Applications/$APP_NAME.app"
    echo "    $APP"
fi

if [[ $RUN -eq 1 ]]; then
    echo "==> Starte $APP_NAME"
    open "$APP"
fi
