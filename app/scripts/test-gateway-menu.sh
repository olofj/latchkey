#!/bin/bash
# Compile and run the wide bar's layout rule and the gateway menu table on
# the host (F28 §6).
set -euo pipefail

cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT

cp scripts/test-gateway-menu.swift "$OUT/main.swift"
# -O and the app's isolation flags, as the other host tests (AGENTS.md).
xcrun swiftc -O -swift-version 6 -strict-concurrency=complete -default-isolation MainActor \
    App/Browser/GatewayChipState.swift \
    App/Browser/AppBarLayout.swift \
    "$OUT/main.swift" \
    -o "$OUT/gateway-menu-tests"
"$OUT/gateway-menu-tests"
