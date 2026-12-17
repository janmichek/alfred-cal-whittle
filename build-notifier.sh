#!/bin/bash
# Build CalNotifier.app - the clickable notification helper used by cal-handler.ts.
# Requires only the Xcode Command Line Tools (swiftc).
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$DIR/CalNotifier.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# The notification shows this app's icon - give it the workflow icon.
if [ -f "$DIR/media/icon.icns" ]; then
  cp "$DIR/media/icon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

swiftc -O -o "$APP/Contents/MacOS/CalNotifier" "$DIR/CalNotifier.swift"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>${BUNDLE_ID:-com.janmichek.cal-whittle}</string>
	<key>CFBundleName</key>
	<string>CalNotifier</string>
	<key>CFBundleDisplayName</key>
	<string>CalNotifier</string>
	<key>CFBundleExecutable</key>
	<string>CalNotifier</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>13.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHighResolutionCapable</key>
	<true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" 2>/dev/null || true

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
[ -x "$LSREGISTER" ] && "$LSREGISTER" -f "$APP" || true

echo "Built $APP"
