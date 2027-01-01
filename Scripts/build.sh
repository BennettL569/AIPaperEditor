#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release -j 5
bin="$(swift build -c release --show-bin-path)"
mkdir -p dist
stage="$(mktemp -d .build/demo-XXXXXXXX)"
app="$stage/AIPaperEditor.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -f "$bin/PaperApp" "$app/Contents/MacOS/AIPaperEditor"
cp -f "$bin/PaperDraft" "$app/Contents/MacOS/paper-draft"
cp -f "$bin/PaperKnowledge" "$app/Contents/MacOS/paper-knowledge"
cp -f LICENSE "$app/Contents/Resources/LICENSE.txt"
cp -f .build/checkouts/SwiftTerm/LICENSE "$app/Contents/Resources/SwiftTerm-LICENSE.txt"
mkdir -p .build/Paper.iconset
swift Scripts/Icon.swift .build/Paper.iconset
iconutil -c icns .build/Paper.iconset -o "$app/Contents/Resources/Paper.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AIPaperEditor</string>
<key>CFBundleIconFile</key><string>Paper</string>
<key>CFBundleName</key><string>AIPaperEditor</string>
<key>CFBundleDisplayName</key><string>AIPaperEditor</string>
<key>CFBundleIdentifier</key><string>com.BennettL569.AIPaperEditor</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.3.0</string>
<key>CFBundleVersion</key><string>6</string>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app/Contents/MacOS/paper-draft"
codesign --force --sign - "$app/Contents/MacOS/paper-knowledge"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [ -d dist/AIPaperEditor.app ]; then
  mv dist/AIPaperEditor.app "$stage/previous.app"
fi
mv "$app" dist/AIPaperEditor.app
archive="AIPaperEditor-macOS-$(uname -m).zip"
ditto -c -k --keepParent --norsrc dist/AIPaperEditor.app "$stage/$archive"
mv "$stage/$archive" "dist/$archive"
echo "dist/AIPaperEditor.app"
echo "dist/$archive"
