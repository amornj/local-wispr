#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p .build dist
module_cache="${LOCAL_WISPR_MODULE_CACHE:-${TMPDIR:-/private/tmp}/local-wispr-module-cache}"
mkdir -p "$module_cache"
release=false
case "${1:-}" in
  --release) release=true ;;
  '') ;;
  *) print -u2 'Usage: zsh scripts/build.sh [--release]'; exit 2 ;;
esac
# File providers (including iCloud Documents) can add FinderInfo immediately
# after xattr clearing. Sign outside those folders, then copy without metadata.
staging=$(mktemp -d /private/tmp/local-wispr-build.XXXXXX)
trap 'rm -rf "$staging"' EXIT
app="$staging/Local Wispr.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
sources=(Sources/Core.swift Sources/SpeechService.swift Sources/SystemIntegration.swift Sources/LocalRuntime.swift Sources/AppState.swift Sources/ContentView.swift Sources/main.swift)
architectures=("$(uname -m)")
if $release; then architectures=(arm64 x86_64); fi
binaries=()
for architecture in "${architectures[@]}"; do
  print "Building Local Wispr for $architecture…"
  binary="$staging/LocalWispr-$architecture"
  swiftc -swift-version 5 -O -target "$architecture-apple-macosx14.0" \
    -module-cache-path "$module_cache" "${sources[@]}" -o "$binary" \
    -framework AppKit -framework SwiftUI -framework AVFoundation -framework Speech -framework Carbon -framework ApplicationServices
  binaries+=("$binary")
done
if $release; then
  lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/LocalWispr"
  zsh scripts/fetch-runtime.sh
  ditto --norsrc --noextattr --noqtn .build/ollama-runtime/v0.40.19 "$app/Contents/Resources/Ollama"
fi
if ! $release; then cp "${binaries[1]}" "$app/Contents/MacOS/LocalWispr"; fi
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/ThirdPartyNotices.txt Resources/Ollama-LICENSE.txt "$app/Contents/Resources/"
swiftc -module-cache-path "$module_cache" scripts/make-icon.swift -o .build/make-icon
.build/make-icon "$PWD/.build/AppIcon.iconset"
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
xattr -cr "$app"
identity="${LOCAL_WISPR_SIGN_IDENTITY:--}"
signing=(--force --sign "$identity")
if [[ "$identity" != '-' ]]; then signing+=(--options runtime --timestamp); fi
if $release; then
  while IFS= read -r -d '' candidate; do
    if /usr/bin/file -b "$candidate" | /usr/bin/grep -q 'Mach-O'; then
      codesign "${signing[@]}" "$candidate"
    fi
  done < <(find "$app/Contents/Resources/Ollama" -type f -print0)
fi
codesign "${signing[@]}" --entitlements Resources/LocalWispr.entitlements --identifier com.geoecho.localwispr "$app"
codesign --verify --deep --strict "$app"
ditto --norsrc --noextattr --noqtn "$app" "$PWD/dist/Local Wispr.app"
ditto -c -k --keepParent --norsrc --noextattr --noqtn "$app" "$PWD/dist/Local Wispr.zip"
print "Built: $PWD/dist/Local Wispr.app"
print "Packaged: $PWD/dist/Local Wispr.zip"
if $release; then
  version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
  stem="Local-Wispr-${version}-macOS-universal-preview"
  ditto -c -k --keepParent --norsrc --noextattr --noqtn "$app" "$PWD/dist/$stem.zip"
  mkdir -p "$staging/dmg"
  ditto --norsrc --noextattr --noqtn "$app" "$staging/dmg/Local Wispr.app"
  ln -s /Applications "$staging/dmg/Applications"
  cp Resources/Install-Preview.txt "$staging/dmg/Read Me First.txt"
  hdiutil create -quiet -volname 'Local Wispr' -srcfolder "$staging/dmg" -ov -format UDZO "$PWD/dist/$stem.dmg"
  python3 - "$PWD/dist/release-manifest.json" <<'PY'
import json, subprocess, sys, plistlib
from pathlib import Path
info=plistlib.loads(Path('Resources/Info.plist').read_bytes())
commit=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
dirty=bool(subprocess.check_output(['git','status','--porcelain','--untracked-files=normal'],text=True).strip())
Path(sys.argv[1]).write_text(json.dumps({'version':info['CFBundleShortVersionString'],'source_commit':commit,'source_dirty':dirty,'architectures':['arm64','x86_64'],'minimum_macos':'14.0','ollama_version':'0.40.19','notarized':False,'distribution':'preview'},indent=2)+'\n')
PY
  (cd dist; shasum -a 256 "$stem.zip" "$stem.dmg" release-manifest.json > SHA256SUMS)
  print "Preview downloads: dist/$stem.dmg and .zip"
fi
