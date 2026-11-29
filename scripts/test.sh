#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p .build
swiftc -swift-version 5 -module-cache-path "$PWD/.build/ModuleCache" Sources/Core.swift Sources/SystemIntegration.swift Tests/TestMain.swift -o .build/core-tests -framework AppKit -framework ApplicationServices -framework Carbon
.build/core-tests "$@"
