#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
stem="Local-Wispr-${version}-macOS-universal-preview"
staging=$(mktemp -d /private/tmp/local-wispr-qa.XXXXXX)
mounted=false
trap 'if $mounted; then hdiutil detach -quiet "$staging/mount"; fi; rm -rf "$staging"' EXIT
(cd dist; shasum -a 256 -c SHA256SUMS)
ditto -x -k "dist/$stem.zip" "$staging/zip"
app="$staging/zip/Local Wispr.app"
codesign --verify --deep --strict "$app"
for executable in "$app/Contents/MacOS/LocalWispr" "$app/Contents/Resources/Ollama/ollama" "$app/Contents/Resources/Ollama/llama-server"; do
  architectures=$(lipo -archs "$executable")
  [[ "$architectures" == *arm64* && "$architectures" == *x86_64* ]] || { print -u2 "Missing universal architecture: $executable"; exit 1; }
done
test -s "$app/Contents/Resources/Ollama-LICENSE.txt"
test -s "$app/Contents/Resources/Ollama/GO_LICENSE"
port=$(python3 - <<'PY'
import socket
with socket.socket() as s:
    s.bind(('127.0.0.1',0))
    print(s.getsockname()[1])
PY
)
mkdir -p "$staging/empty-models"
OLLAMA_MODELS="$staging/empty-models" "$app/Contents/MacOS/LocalWispr" --runtime-self-test --port "$port" > "$staging/runtime.json"
python3 - "$staging/runtime.json" <<'PY'
import json,sys
status=json.load(open(sys.argv[1]))
assert status['runtime']=='bundled' and status['owned_runtime'] is True, status
assert status['models']==[], status
print('PASS: bundled engine starts independently with no installed Qwen models')
PY
hdiutil verify -quiet "dist/$stem.dmg"
mkdir -p "$staging/mount"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$staging/mount" "dist/$stem.dmg"
mounted=true
codesign --verify --deep --strict "$staging/mount/Local Wispr.app"
[[ "$(readlink "$staging/mount/Applications")" == /Applications ]]
test -s "$staging/mount/Read Me First.txt"
hdiutil detach -quiet "$staging/mount"
mounted=false
print 'PASS: DMG is readable, has a valid app bundle, and includes drag-to-install and preview instructions'
print 'Release artifact checks passed.'
