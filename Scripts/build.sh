#!/bin/bash
# Compile dongslide et crée build/dongslide.app, plus build/dongslide.zip pour le partager.
# Option : --install copie l'app dans /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="1.1.0"
APP="build/dongslide.app"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Une compilation par type de Mac (Apple Silicon et Intel), en parallèle.
build_arch() {
    local args=(-c release --triple "$1-apple-macosx14.0" --scratch-path ".build/$1" -Xswiftc -gnone)
    swift build "${args[@]}" --product dongslide
    cp "$(swift build "${args[@]}" --show-bin-path)/dongslide" "build/dongslide-$1"
}
build_arch arm64 & ARM=$!
build_arch x86_64 & INTEL=$!
wait "$ARM"
wait "$INTEL"
lipo -create build/dongslide-arm64 build/dongslide-x86_64 -output "$APP/Contents/MacOS/dongslide"
strip -S -x "$APP/Contents/MacOS/dongslide"
rm build/dongslide-arm64 build/dongslide-x86_64

swift Scripts/make-icon.swift build/icon.iconset
iconutil -c icns build/icon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
rm -r build/icon.iconset

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.github.gabriel-trupiano.dongslide</string>
    <key>CFBundleName</key><string>dongslide</string>
    <key>CFBundleExecutable</key><string>dongslide</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>CFBundleDevelopmentRegion</key><string>fr</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Signature locale, sans compte développeur Apple ni nom dans l'app.
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
ditto -c -k --keepParent "$APP" build/dongslide.zip
echo "Prêt : $APP"

if [[ "${1:-}" == "--install" ]]; then
    TARGET="/Applications/dongslide.app"
    pkill -x dongslide || true
    rm -rf "$TARGET"
    ditto "$APP" "$TARGET"
    echo "Installé : $TARGET"
fi
