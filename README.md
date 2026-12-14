# Moon Cards

Moon Cards is an offline-first flashcard app with a **native Web UI (Svelte 5 + Tailwind)**, **native iOS UI (SwiftUI)**, and **Cloudflare Worker + SQLite Durable Object backend** — powered by a single shared **Sans-I/O MoonBit core** compiled directly to both **native JS ESM (`--target js`, no Wasm)** and **native C static library (`--target native`, `libmooncards_core.a`)**.

## Architecture

```
core/ (MoonBit v1.0.0-rc2 — strictly Sans-I/O)
├── types/         Domain DTOs, snake_case JSON codecs, pure UTC ISO-8601 date math, normalization
├── fsrs/          Deterministic FSRS-5 scheduler (parity-verified against ts-fsrs 4.7.1)
├── starter/       20-card Mexican Spanish starter deck
├── choices/       Multiple-choice distractor generator (deterministic xorshift64 PRNG)
├── practice/      Practice queue, StudySession state machine, card search, tag summaries
├── sync/          Offline mutation/review replay, sync reconciliation, study stats, URL/MCP/clipboard helpers
├── worker_logic/  API/sync/chat validators, list/due queries, Markdown export, auth parsing, Workers AI + search parsers
└── bridge/        foreign_library (#export_name) with conditional targets:
                   ├── bridge_js.mbt     -> src/shared/mooncards_core.mjs (Web UI + Cloudflare Worker)
                   └── bridge_native.mbt -> ios/MoonCardsCore/libmooncards_core.a (iOS SwiftUI via CMoonCardsCore)
```

Platform shells provide only thin I/O capabilities (HTTP, local storage, Keychain/WebCrypto, Durable Object SQLite, Workers AI) and native UI:
- **Cloudflare Worker + SQLite Durable Object (`src/worker/`):** Edge entrypoint serves Svelte 5 PWA assets directly and routes `/health`, `/api/*`, `/mcp*`, `/oauth/*`, and `/.well-known/*` into `MoonCardsDO` (co-located SQLite via `ctx.storage.sql` with automatic schema init — zero external D1 setup or migrations), delegating all domain/validation/FSRS/query logic to `src/shared/core.ts`.
- **Native Web UI (`src/client/`):** Svelte 5 runes + Tailwind CSS v4 + IndexedDB PWA calling `src/shared/core.ts`.
- **Native iOS UI (`ios/MoonCards/`):** SwiftUI + `@Observable` `AppStore` + `URLSession` + `OfflineStore` calling `MoonCore.swift` -> `CMoonCardsCore` (`libmooncards_core.a`).

## Commands

```bash
# 1. Test MoonBit core on BOTH JS and Native targets
cd core && moon test --target js -d && moon test --target native -d

# 2. Build JS core + run Vitest unit & SQLite Durable Object tests
npm test

# 3. Build Svelte 5 Web UI + Cloudflare Worker/DO bundles and run tsc + svelte-check
npm run build

# 4. Build iOS native static library (iphonesimulator/arm64; pass SDK=iphoneos for device)
./scripts/build-ios-core.sh

# 5. Generate Xcode project and run iOS Simulator XCTests against libmooncards_core.a
cd ios && xcodegen generate
xcodebuild test -project MoonCards.xcodeproj -scheme MoonCards \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' CODE_SIGNING_ALLOWED=NO
```
