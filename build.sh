#!/bin/zsh
# Baut build/DockMirror.app
set -euo pipefail
cd "$(dirname "$0")"
VERSION=1.0.1
BUILD=3   # vor jeder Veröffentlichung um eins erhöhen
swift build -c release
APP=build/DockMirror.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$(swift build -c release --show-bin-path)/DockMirror" "$APP/Contents/MacOS/"
cp -R Resources/ "$APP/Contents/Resources/"
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$APP/Contents/Frameworks/Sparkle.framework"
# App-Symbol; AppIcon.icon lässt sich in Icon Composer öffnen und ändern.
xcrun actool AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 26.0 --output-partial-info-plist "$(mktemp)" --errors --warnings >/dev/null
[[ -f "$APP/Contents/Resources/Assets.car" ]] || { echo "App-Symbol fehlt" >&2; exit 1; }
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>de.vanradecke.dockmirror</string>
<key>CFBundleName</key><string>DockMirror</string>
<key>CFBundleExecutable</key><string>DockMirror</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>CFBundleDevelopmentRegion</key><string>de</string>
<key>CFBundleLocalizations</key><array><string>de</string><string>en</string></array>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHumanReadableCopyright</key><string>© 2026 Stephan van Radecke</string>
<key>SUFeedURL</key><string>${FEED_URL-https://fu-sion.info/dockmirror/updates/appcast.xml}</string>
<key>SUPublicEDKey</key><string>esjtkmxUZ3YnyRv6KWrda+icU9RIM2E7+U6ntaYRPXw=</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Leert den Papierkorb über den Finder, wenn du es im Menü auswählst.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Zeigt den Inhalt des Ordners aus deinem Dock.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Zeigt den Inhalt des Ordners aus deinem Dock.</string>
<key>NSDesktopFolderUsageDescription</key><string>Zeigt den Inhalt des Ordners aus deinem Dock.</string>
<key>NSRemovableVolumesUsageDescription</key><string>Zeigt den Inhalt des Ordners aus deinem Dock.</string>
</dict></plist>
P
# Feste Signatur, damit macOS erteilte Freigaben nach einem Neubau behält.
IDENTITY=${IDENTITY-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')}
SIGN=(codesign --force "${TIMESTAMP:---timestamp=none}" --sign "${IDENTITY:--}")
# Ohne Zertifikat verweigert die gehärtete Laufzeit das Laden von Sparkle.
[[ -n "$IDENTITY" ]] && SIGN+=(--options runtime)
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
for part in "$SPARKLE"/Versions/B/XPCServices/*.xpc "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"; do
  "${SIGN[@]}" --preserve-metadata=entitlements "$part"
done
"${SIGN[@]}" --entitlements DockMirror.entitlements "$APP"
echo "Fertig: $APP – Version $VERSION ($BUILD)"
