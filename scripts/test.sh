#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p .build
module_cache="${LOCAL_WISPR_MODULE_CACHE:-${TMPDIR:-/private/tmp}/local-wispr-module-cache}"
mkdir -p "$module_cache"
swiftc -swift-version 5 -module-cache-path "$module_cache" Sources/Core.swift Sources/SystemIntegration.swift Tests/TestMain.swift -o .build/core-tests -framework AppKit -framework ApplicationServices -framework Carbon
.build/core-tests "$@"
