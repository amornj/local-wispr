#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
version='0.40.19'
expected='c335802128e9ac33fc0599fa9da661c3d44fbe0dc0176bb6a2f4134386205942'
archive="$PWD/.build/runtime-cache/ollama-v${version}-darwin.tgz"
destination="$PWD/.build/ollama-runtime/v${version}"
mkdir -p "${archive:h}" "$destination"
if [[ ! -f "$archive" ]]; then
  curl --fail --location --retry 2 --silent --show-error \
    "https://github.com/ollama/ollama/releases/download/v${version}/ollama-darwin.tgz" -o "$archive"
fi
actual=$(shasum -a 256 "$archive")
if [[ "${actual%% *}" != "$expected" ]]; then
  print -u2 'The cached Ollama archive failed its SHA-256 check. Remove it and retry.'
  exit 1
fi
if [[ ! -f "$destination/.verified-runtime" ]]; then
  tar -xzf "$archive" -C "$destination"
  print "$expected" > "$destination/.verified-runtime"
fi
print "Verified Ollama v${version}: $destination"
