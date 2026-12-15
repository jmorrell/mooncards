#!/usr/bin/env bash
set -euo pipefail
export PATH="$HOME/.moon/bin:/opt/homebrew/bin:$PATH"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR/core"

moon build --target js --release bridge_client bridge_worker
cp "$ROOT_DIR/core/_build/js/release/build/bridge_client/bridge_client.js" "$ROOT_DIR/src/shared/mooncards_client_core.mjs"
cp "$ROOT_DIR/core/_build/js/release/build/bridge_worker/bridge_worker.js" "$ROOT_DIR/src/shared/mooncards_worker_core.mjs"
echo "Built MoonBit JS client core -> src/shared/mooncards_client_core.mjs ($(wc -c < "$ROOT_DIR/src/shared/mooncards_client_core.mjs" | tr -d ' ') bytes)"
echo "Built MoonBit JS worker core -> src/shared/mooncards_worker_core.mjs ($(wc -c < "$ROOT_DIR/src/shared/mooncards_worker_core.mjs" | tr -d ' ') bytes)"
