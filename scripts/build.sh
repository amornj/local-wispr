#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p .build dist
# File providers (including iCloud Documents) can add FinderInfo immediately
# after xattr clearing. Sign outside those folders, then copy without metadata.
staging=$(mktemp -d /private/tmp/local-wispr-build.XXXXXX)
trap 'rm -rf "$staging"' EXIT
app="$staging/Local Wispr.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
print 'Building Local Wispr for Apple silicon…'
swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 \
  -module-cache-path "$PWD/.build/ModuleCache" \
  Sources/Core.swift Sources/SpeechService.swift Sources/SystemIntegration.swift Sources/AppState.swift Sources/ContentView.swift Sources/main.swift \
  -o "$app/Contents/MacOS/LocalWispr" \
  -framework AppKit -framework SwiftUI -framework AVFoundation -framework Speech -framework Carbon -framework ApplicationServices
cp Resources/Info.plist "$app/Contents/Info.plist"
swiftc -module-cache-path "$PWD/.build/ModuleCache" scripts/make-icon.swift -o .build/make-icon
.build/make-icon "$PWD/.build/AppIcon.iconset"
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
xattr -cr "$app"
codesign --force --sign - --entitlements Resources/LocalWispr.entitlements --identifier com.geoecho.localwispr "$app"
codesign --verify --deep --strict "$app"
ditto --norsrc --noextattr --noqtn "$app" "$PWD/dist/Local Wispr.app"
ditto -c -k --keepParent --norsrc --noextattr --noqtn "$app" "$PWD/dist/Local Wispr.zip"
print "Built: $PWD/dist/Local Wispr.app"
print "Packaged: $PWD/dist/Local Wispr.zip"
