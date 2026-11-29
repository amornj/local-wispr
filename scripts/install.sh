#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
if pgrep -x LocalWispr >/dev/null; then
  print -u2 'Quit Local Wispr before installing an update. This keeps an active dictation safe.'
  exit 1
fi
if [[ ! -x 'dist/Local Wispr.app/Contents/MacOS/LocalWispr' ]]; then
  zsh scripts/build.sh
fi
destination="$HOME/Applications/Local Wispr.app"
if [[ -e "$destination" ]]; then
  identifier=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$destination/Contents/Info.plist" 2>/dev/null || true)
  if [[ "$identifier" != 'com.geoecho.localwispr' ]]; then
    print -u2 "An unrelated app already exists at $destination. Move it before installing."
    exit 1
  fi
fi
mkdir -p "$HOME/Applications"
ditto --norsrc --noextattr --noqtn 'dist/Local Wispr.app' "$destination"
codesign --verify --deep --strict "$destination"
if (( $# )); then
  open "$destination" --args "$@"
else
  open "$destination"
fi
print "Installed and opened: $destination"
