#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
installed="$HOME/Applications/Local Wispr.app"
if [[ -x "$installed/Contents/MacOS/LocalWispr" ]]; then
  open "$installed"
else
  zsh scripts/install.sh
fi
