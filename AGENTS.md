# Moon Cards — Agent Architecture & MoonBit v1.0-rc2 Guide

Moon Cards is a brand-new offline-first flashcard app (Svelte 5 Web PWA + Cloudflare Worker with SQLite Durable Object + Native iOS SwiftUI) whose entire domain, scheduling, practice, offline sync, and server business logic is written in **MoonBit** (`core/`), compiled to:
- **`--target js`** (native ES module, no Wasm) for the Web UI and Cloudflare Worker
- **`--target native`** (C static library `libmooncards_core.a` via `CMoonCardsCore`) for the native iOS SwiftUI app

Native Web UI (`src/client/`) and Native iOS UI (`ios/MoonCards/`) are thin platform shells. All domain logic stays strictly **Sans-I/O** inside `core/`.

---

## Toolchain & Shell Environment

Subshells may not load `~/.zshrc`. Always prefix commands with:
```bash
export PATH="$HOME/.moon/bin:/opt/homebrew/bin:$PATH"
```

## Verification Commands

- MoonBit tests (BOTH targets must pass with zero errors):
  ```bash
  cd core && moon test --target js && moon test --target native
  ```
- MoonBit check & format:
  ```bash
  cd core && moon check --target js && moon check --target native && moon fmt
  ```
- Build JS core for Web + Worker:
  ```bash
  ./scripts/build-core.sh
  ```
- Build Native iOS static library:
  ```bash
  ./scripts/build-ios-core.sh
  ```
- Web + Worker tests & build:
  ```bash
  npm test && npm run build
  ```

---

## MoonBit v1.0.0-rc2 Syntax & Stdlib Cheatsheet

### Module & Package Files
- Root module manifest is `core/moon.mod` (DSL, NOT JSON).
- Each package directory has `moon.pkg` (DSL, NOT `moon.pkg.json`):
  ```moonbit
  import {
    "jmorrell/mooncards_core/types",
    "moonbitlang/core/json",
    "moonbitlang/core/math",
  }
  ```
- Per-file conditional compilation in `moon.pkg`:
  ```moonbit
  options(
    targets: {
      "bridge_js.mbt": ["js"],
      "bridge_native.mbt": ["native"],
    },
  )
  ```
- Foreign library package (`core/bridge/moon.pkg`):
  ```moonbit
  pkgtype(kind: "foreign_library")
  ```
  Export functions with `#export_name("mc_fn_name")` directly above `pub fn`. Do NOT use deprecated `link.js.exports`.

### Language Syntax (v1.0.0-rc2 — IMPORTANT: Avoid Pre-1.0 Deprecated Syntax!)
- Separate top-level items with `///|`.
- **Derives go BEFORE the declaration with `#derive(...)`**, and use `Debug` instead of `Show`:
  ```moonbit
  ///|
  #derive(Eq, Debug)
  pub(all) struct CardRecord {
    uuid : String
    front : String
    back : String
    context : String?
    tags : Array[String]
    flagged : Bool
  }
  ```
  (Use `pub(all) struct` / `pub(all) enum` so other packages can construct and pattern-match fields directly.)
- **Error handling (`try?` was REMOVED in v1.0-rc2!):**
  Never write `try? expr`. Always write:
  ```moonbit
  let parsed = try Some(@json.parse(raw)) catch { _ => None }
  // or:
  let parsed = @json.parse(raw) catch { _ => return None }
  ```
- **Maps & StringBuilders:**
  - Use `let m : Map[String, Json] = Map([])` (do NOT use `Map::new()` or `{}` — both produce warnings!).
  - Use `let buf = StringBuilder()` (do NOT use `StringBuilder::new()`, which is deprecated).
- **Strings & StringViews:**
  - Use `s.trim().to_owned()` (do NOT use `trim_space()` or `StringView::to_string()`, both deprecated!).
  - `s.split(",")` yields `StringView`; convert each with `seg.to_owned()`.
  - `s.to_lower()`, `s.contains(sub)`, `s.has_prefix(pre)`, `s.has_suffix(suf)`, `s.replace_all(old="a", new="b")`.
  - `s.length()` is UTF-16 code units; `s.char_length()` is Unicode scalar count; `s.iter()` yields `Char`.
- **String parsing (`moonbitlang/core/string`, NOT `strconv`!):**
  - `@string.parse_int(s)`, `@string.parse_int64(s)`, `@string.parse_double(s)` (all `raise`).
- Loops: `for i = 0; i < arr.length(); i = i + 1 { ... }` or `for item in arr { ... }`.
- String interpolation: `"hello \{name}, count=\{n}"`.
- Optional parameters: `pub fn foo(x : Int, y? : Int = 0) -> Int`.
- Tests live in `*_test.mbt` (blackbox — import packages in `moon.pkg` `import { ... } for "test"`) or `*_wbtest.mbt` (whitebox — sees internal & public items directly, prefer `*_wbtest.mbt` or blackbox with `@pkg`):
  ```moonbit
  ///|
  test "example" {
    assert_eq(1 + 1, 2)
  }
  ```

### Standard Library (`moonbitlang/core`) APIs Verified in v1.0.0-rc2
- **JSON (`moonbitlang/core/json`)**:
  - `Json` enum is in prelude; import `"moonbitlang/core/json"` only if calling `@json.parse(...)`!
  - Constructors: `Json::null()`, `Json::boolean(b)`, `Json::number(d)`, `Json::string(s)`, `Json::array(arr)`, `Json::object(map)` (where `map : Map[String, Json]`).
  - Pattern matching on `Json`: `Null`, `True`, `False`, `Number(n, ..)`, `String(s)`, `Array(arr)`, `Object(map)`.
  - `@json.parse(str)` -> `Json raise @json.ParseError`.
  - `json.stringify()` -> `String`.
  - Do NOT use deprecated `Json::as_string` / `as_number` / `as_object` / `as_array` / `as_bool`; pattern-match on `Json` directly!
- **Math (`moonbitlang/core/math`)**:
  - `@math.exp(x : Double) -> Double`
  - `@math.pow(base : Double, exp : Double) -> Double`
  - `@math.floor(x : Double) -> Double`
  - `@math.round(x : Double) -> Double`
  - `@math.ceil(x : Double) -> Double`
- **UTF-8 (`moonbitlang/core/encoding/utf8`)**:
  - `@utf8.encode(s)` -> `Bytes`
  - `@utf8.decode(bytes)` -> `String raise @utf8.Malformed`
- **Collections (builtin)**:
  - `Array[T]`: `.push(x)`, `.length()`, `.sort()`, `.sort_by(fn(a, b) { ... })`, `.map(...)`, `.filter(...)`, `.contains(x)`, `.copy()`.
  - `Map[K, V]`: `let m : Map[K, V] = Map([])`, `m.get(k)` -> `V?`, `m.set(k, v)`, `m.remove(k)`, `m.contains(k)`, `m.values()`, `m.iter()`.
  - `StringBuilder`: `StringBuilder()`, `buf.write_string(s)`, `buf.write_char(c)`, `buf.to_string()`.

### Cross-Target Pitfalls to Avoid
- Never rely on JS-only APIs (`Date`, `RegExp`, `Math.random`) in shared MoonBit packages. Implement ISO-8601 UTC parsing/formatting, simple pattern checks, and deterministic PRNG (e.g. xorshift64 / LCG seeded by caller) in pure MoonBit so `--target js` and `--target native` produce bit-for-bit identical results!
- `Int` is 32-bit signed on BOTH targets. Use `Int64` for Unix epoch milliseconds (`epoch_ms : Int64`).
- Keep `String` length checks clear: `is_short_answer` checks UTF-16 code units (`s.length() <= 80`, matching JS `.length` and Swift `utf16.count` — note `String(repeating: "😀", count: 41)` is 82 UTF-16 code units so it fails `<= 80`!).
- Always avoid compiler warnings; run `moon check --target js && moon check --target native` and `moon test --target js && moon test --target native` before finishing.
