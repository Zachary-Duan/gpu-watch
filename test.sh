#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -module-cache-path .build/cache Sources/Model.swift Sources/Session.swift Sources/Monitor.swift Tests/main.swift -o .build/tests
.build/tests
