#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.moon/bin:/opt/homebrew/bin:$PATH"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR/core"

moon build --target js --release bridge
cp "$ROOT_DIR/core/_build/js/release/build/bridge/bridge.js" "$ROOT_DIR/src/shared/mooncards_core.mjs"
echo "Built MoonBit JS core -> src/shared/mooncards_core.mjs ($(wc -c < "$ROOT_DIR/src/shared/mooncards_core.mjs" | tr -d ' ') bytes)"
