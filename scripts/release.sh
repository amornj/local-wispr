#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
tag="localwispr2-v${version}-preview"
stem="Local-Wispr-${version}-macOS-universal-preview"
[[ "$(git branch --show-current)" == localwispr2 ]] || { print -u2 'Release from localwispr2 only.'; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { print -u2 'Commit the release source before publishing.'; exit 1; }
python3 - <<'PY'
import json,subprocess
manifest=json.load(open('dist/release-manifest.json'))
head=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
assert manifest['source_commit']==head and not manifest['source_dirty'], 'Rebuild release from the current clean commit.'
assert manifest['distribution']=='preview' and not manifest['notarized']
PY
zsh scripts/verify-release.sh
git push origin localwispr2
gh release create "$tag" --repo amornj/local-wispr --target "$(git rev-parse HEAD)" \
  --title "Local Wispr $version — Mac Preview" --notes-file docs/RELEASE-1.3.0.md --prerelease --latest=false \
  "dist/$stem.dmg#Mac installer (Universal)" "dist/$stem.zip#Mac app ZIP (Universal)" \
  dist/SHA256SUMS dist/release-manifest.json
