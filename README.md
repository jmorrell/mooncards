# Moon Cards

Moon Cards is an offline-first flashcard app with a **native Web UI (Svelte 5 + Tailwind)**, **native iOS UI (SwiftUI)**, and a **100% MoonBit Cloudflare Worker + SQLite Durable Object (`MoonCardsDO`)** — all powered by a shared **MoonBit core** compiled directly to **native JS ESM (`--target js`, no Wasm)** and a **native iOS C static library (`--target native`, `libmooncards_core.a`)**.

## Architecture

```
core/ (MoonBit v1.0.0-rc2)
├── Pure target-agnostic core (js + native):
│   ├── types/          Domain DTOs, snake_case JSON codecs, pure UTC ISO-8601 math, normalization
│   ├── fsrs/           Deterministic FSRS-5 scheduler (parity-verified against ts-fsrs 4.7.1)
│   ├── starter/        20-card Mexican Spanish starter deck
│   ├── choices/        Multiple-choice distractor generator (deterministic xorshift64 PRNG)
│   ├── practice/       Practice queue, StudySession state machine, card search, tag summaries
│   ├── sync/           Offline mutation/review replay, sync reconciliation, study stats, URL/MCP/clipboard
│   ├── markdown/       Safe Markdown AST/IR parser + URL sanitizer (no raw HTML, no marked/DOMPurify)
│   ├── client_store/   Unified Sans-I/O client store (draft diffing, sync coalescing, conflict guards, HTTP contract)
│   └── worker_logic/   API/sync/chat validators, list/due queries, Markdown export, auth & Workers AI parsers
├── MoonBit Cloudflare Worker + Durable Object (js):
│   ├── worker_runtime/ Thin extern "js" bindings (SqlStorage, WebCrypto, Request/Response, Workers AI, DO class factory)
│   ├── worker_db/      SQLite schema init + CRUD/tags/reviews/sync/stats/keys queries
│   ├── worker_auth/    PBKDF2 password hashing, HMAC sessions, cookies, mc_ API keys
│   ├── worker_api/     All /api/* REST endpoints
│   ├── worker_mcp/     Native Streamable HTTP MCP JSON-RPC 2.0 server (all 12 tools)
│   ├── worker_oauth/   OAuth 2.1 + PKCE S256 + Dynamic Client Registration
│   └── worker_chat/    6-turn sequential Workers AI tool loop (Qwen 3.8 27B + Llama 3.3 70B fallback)
└── Bridges:
    ├── bridge/         Native C ABI foreign_library -> ios/MoonCardsCore/libmooncards_core.a
    ├── bridge_client/  Direct JS-object foreign_library -> src/shared/mooncards_client_core.mjs (zero core/json)
    └── bridge_worker/  Worker + MoonCardsDO entrypoint -> src/shared/mooncards_worker_core.mjs
```

Platform shells are thin native layers:
- **Cloudflare Worker (`src/worker/index.ts`, 11 lines):** `export const MoonCardsDO = create_do_class(DurableObject)` + `fetch: worker_fetch`. Zero Hono, zero `@modelcontextprotocol/sdk`, zero `zod`, zero external D1 setup.
- **Native Web UI (`src/client/`):** Svelte 5 runes + Tailwind CSS v4 + IndexedDB PWA + pure Svelte `MarkdownBlocks`/`MarkdownInlines` AST renderer (zero `{@html}`, zero `marked`, zero `DOMPurify`; only `svelte` + `lucide-svelte` runtime deps).
- **Native iOS UI (`ios/MoonCards/`):** SwiftUI + `@Observable AppStore` + `URLSession` + `OfflineStore` + native SwiftUI `MarkdownText` AST renderer calling `MoonCore.swift` → `CMoonCardsCore` (`libmooncards_core.a`).

## Commands

```bash
# 1. Check & test MoonBit core on BOTH JS and Native targets
cd core && moon check --target js && moon check --target native && moon test --target js -d && moon test --target native -d

# 2. Build JS cores + run Vitest & live Miniflare 5 MoonBit DO tests
npm test

# 3. Build Svelte 5 Web UI + MoonBit Worker/DO bundle and run tsc + svelte-check
npm run build

# 4. Build iOS native static library (iphonesimulator/arm64; pass SDK=iphoneos for device)
./scripts/build-ios-core.sh

# 5. Generate Xcode project and run iOS Simulator XCTests against libmooncards_core.a
cd ios && xcodegen generate
xcodebuild test -project MoonCards.xcodeproj -scheme MoonCards \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' CODE_SIGNING_ALLOWED=NO
```
