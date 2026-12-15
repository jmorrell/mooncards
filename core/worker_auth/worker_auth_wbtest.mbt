///|
extern "js" fn make_test_sql_handle() -> @worker_runtime.SqlHandle =
  #| () => {
  #|   const { DatabaseSync } = require('node:sqlite');
  #|   const db = new DatabaseSync(':memory:');
  #|   return {
  #|     exec(sql, ...params) {
  #|       const trimmed = sql.trim();
  #|       if (params.length === 0 && /^(create|drop|alter|pragma)\b/i.test(trimmed)) {
  #|         db.exec(sql);
  #|         return { toArray: () => [], one: () => undefined, rowsWritten: 0 };
  #|       }
  #|       const stmt = db.prepare(sql);
  #|       if (/^select\b/i.test(trimmed)) {
  #|         const rows = stmt.all(...params);
  #|         return { toArray: () => rows, one: () => rows[0], rowsWritten: 0 };
  #|       }
  #|       const info = stmt.run(...params);
  #|       return {
  #|         toArray: () => [],
  #|         one: () => undefined,
  #|         rowsWritten: Number(info.changes),
  #|       };
  #|     },
  #|   };
  #| }

///|
extern "js" fn make_test_env(
  auth_secret : String,
  mcp_api_key : String,
) -> @worker_runtime.EnvHandle =
  #| (authSecret, mcpApiKey) => {
  #|   const env = {};
  #|   if (authSecret) env.AUTH_SECRET = authSecret;
  #|   if (mcpApiKey) env.MCP_API_KEY = mcpApiKey;
  #|   return env;
  #| }

///|
fn setup_auth_db(sql : @worker_runtime.SqlHandle) -> Unit {
  @worker_runtime.sql_exec(
    sql,
    "CREATE TABLE app_config (key TEXT PRIMARY KEY, value TEXT NOT NULL);\n" +
    "CREATE TABLE users (id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT NOT NULL, card_style TEXT NOT NULL DEFAULT 'sans', speech_lang TEXT NOT NULL DEFAULT 'en');\n" +
    "CREATE TABLE api_keys (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, name TEXT NOT NULL, lookup TEXT NOT NULL UNIQUE, key_hash TEXT NOT NULL, created_at TEXT NOT NULL, last_used_at TEXT);",
  )
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO users (id, username, card_style, speech_lang) VALUES (?, ?, ?, ?)",
    [
      @worker_runtime.Int(1),
      @worker_runtime.Str("owner"),
      @worker_runtime.Str("sans"),
      @worker_runtime.Str("en"),
    ],
  )
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO users (id, username, card_style, speech_lang) VALUES (?, ?, ?, ?)",
    [
      @worker_runtime.Int(2),
      @worker_runtime.Str("alice"),
      @worker_runtime.Str("serif"),
      @worker_runtime.Str("es"),
    ],
  )
}

///|
fn make_req(
  protocol : String,
  headers : Map[String, String],
  query : Map[String, String],
) -> @worker_runtime.HttpRequest {
  {
    method_: "GET",
    url: "https://example.com/api/test",
    origin: "https://example.com",
    protocol,
    pathname: "/api/test",
    search: "",
    headers,
    query,
    body: "",
  }
}

///|
async test "password hashing and verification" {
  let hash = hash_password("correct horse")
  assert_true(hash.has_prefix("pbkdf2$100000$"))
  let parts = hash.split("$").collect()
  assert_eq(parts.length(), 4)
  assert_eq(parts[0].to_owned(), "pbkdf2")
  assert_eq(parts[1].to_owned(), "100000")
  assert_eq(parts[2].to_owned().length(), 32)
  assert_eq(parts[3].to_owned().length(), 64)
  assert_true(verify_password("correct horse", hash))
  assert_false(verify_password("wrong horse", hash))
  assert_false(verify_password("correct horse", ""))
  assert_false(verify_password("correct horse", "not-a-hash"))
  assert_false(verify_password("correct horse", "pbkdf2$1000$abcd$ef01"))
  assert_false(verify_password("correct horse", "pbkdf2$100000$abcd$zz01"))
  let salt = parts[2].to_owned()
  let bogus_hash = "0".repeat(64)
  let tampered = "pbkdf2$100000$\{salt}$\{bogus_hash}"
  assert_false(verify_password("correct horse", tampered))
  let hash2 = hash_password("correct horse")
  assert_true(hash != hash2)
  assert_true(verify_password("correct horse", hash2))
}

///|
async test "signing secret generation and AUTH_SECRET override" {
  let sql = make_test_sql_handle()
  setup_auth_db(sql)
  let env_empty = make_test_env("", "")
  let secret1 = get_signing_secret(sql, env_empty)
  assert_eq(secret1.length(), 64)
  let secret2 = get_signing_secret(sql, env_empty)
  assert_eq(secret1, secret2)
  let row = @worker_runtime.sql_first_json(
    sql,
    "SELECT value FROM app_config WHERE key = ?",
    [@worker_runtime.Str("cookie_secret")],
  )
  assert_true(row is Some(_))
  assert_eq(@types.json_get_string(row.unwrap(), "value"), Some(secret1))
  let env_override = make_test_env("0123456789abcdef", "")
  assert_eq(get_signing_secret(sql, env_override), "0123456789abcdef")
  let env_short = make_test_env("too-short", "")
  assert_eq(get_signing_secret(sql, env_short), secret1)
}

///|
async test "session token roundtrip tamper and expiry" {
  let sql = make_test_sql_handle()
  setup_auth_db(sql)
  let env = make_test_env("", "")
  let token = create_session_token(sql, env, 42)
  let parts = token.split(".").collect()
  assert_eq(parts.length(), 2)
  let encoded = parts[0].to_owned()
  let sig = parts[1].to_owned()
  assert_true(encoded.length() > 0)
  assert_true(sig.length() > 0)
  assert_eq(verify_session_token(sql, env, token), Some(42))
  assert_eq(verify_session_token(sql, make_test_env("", ""), token), Some(42))

  let tampered_sig = "\{encoded}.\{sig}A"
  assert_eq(verify_session_token(sql, env, tampered_sig), None)
  let payload_json = @worker_runtime.base64url_decode_str(encoded).unwrap()
  assert_true(payload_json.contains("\"uid\":42"))
  assert_true(payload_json.contains("\"exp\":"))
  let other_payload = "{\"uid\":43,\"exp\":4102444800}"
  let other_encoded = @worker_runtime.base64url_encode_str(other_payload)
  let swapped = "\{other_encoded}.\{sig}"
  assert_eq(verify_session_token(sql, env, swapped), None)

  let env_a = make_test_env("secret-aaaaaaaaaaaaaaaa", "")
  let env_b = make_test_env("secret-bbbbbbbbbbbbbbbb", "")
  let token_a = create_session_token(sql, env_a, 7)
  assert_eq(verify_session_token(sql, env_a, token_a), Some(7))
  assert_eq(verify_session_token(sql, env_b, token_a), None)

  assert_eq(verify_session_token(sql, env, ""), None)
  assert_eq(verify_session_token(sql, env, "no-dot"), None)
  assert_eq(verify_session_token(sql, env, ".sig"), None)
  assert_eq(verify_session_token(sql, env, "encoded."), None)
  assert_eq(verify_session_token(sql, env, "a.b.c"), None)
  assert_eq(verify_session_token(sql, env, "!!!.!!!"), None)

  let secret = get_signing_secret(sql, env)
  let expired_payload = "{\"uid\":42,\"exp\":1}"
  let expired_encoded = @worker_runtime.base64url_encode_str(expired_payload)
  let expired_sig = @worker_runtime.hmac_sha256_base64url(
    secret, expired_encoded,
  )
  let expired_token = "\{expired_encoded}.\{expired_sig}"
  assert_eq(verify_session_token(sql, env, expired_token), None)
  let invalid_payload = "not-json"
  let invalid_encoded = @worker_runtime.base64url_encode_str(invalid_payload)
  let invalid_sig = @worker_runtime.hmac_sha256_base64url(
    secret, invalid_encoded,
  )
  let invalid_token = "\{invalid_encoded}.\{invalid_sig}"
  assert_eq(verify_session_token(sql, env, invalid_token), None)
}

///|
test "session cookie headers" {
  let https_req = make_req("https:", Map([]), Map([]))
  assert_eq(
    build_session_cookie_header(https_req, "abc.def"),
    (
      "Set-Cookie", "mooncards_session=abc.def; Path=/; HttpOnly; SameSite=Lax; Max-Age=7776000; Secure",
    ),
  )
  let http_req = make_req("http:", Map([]), Map([]))
  assert_eq(
    build_session_cookie_header(http_req, "abc.def"),
    (
      "Set-Cookie", "mooncards_session=abc.def; Path=/; HttpOnly; SameSite=Lax; Max-Age=7776000",
    ),
  )
  assert_eq(
    build_clear_cookie_header(),
    (
      "Set-Cookie", "mooncards_session=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0",
    ),
  )
  assert_eq(
    build_clear_cookie_header(is_https=false),
    (
      "Set-Cookie", "mooncards_session=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0",
    ),
  )
  let (clear_key, clear_https) = build_clear_cookie_header(is_https=true)
  assert_eq(clear_key, "Set-Cookie")
  assert_true(clear_https.contains("; Secure"))
  let (_, clear_plain) = build_clear_cookie_header(is_https=false)
  assert_false(clear_plain.contains("; Secure"))
  assert_eq(SESSION_COOKIE, "mooncards_session")
  assert_eq(SESSION_TTL_SECONDS, 7_776_000L)
  assert_eq(PBKDF2_ITERATIONS, 100_000)
}

///|
async test "mint api key and user lookups" {
  let sql = make_test_sql_handle()
  setup_auth_db(sql)
  let minted = mint_api_key(sql, 2, "  Test Key  ")
  assert_true(minted.plaintext.has_prefix("mc_"))
  let parts = minted.plaintext.split("_").collect()
  assert_eq(parts.length(), 3)
  assert_eq(parts[1].to_owned(), minted.lookup)
  assert_eq(minted.lookup.length(), 16)
  assert_eq(parts[2].to_owned().length(), 48)
  assert_eq(minted.created_at.length(), 24)
  assert_true(@types.parse_iso8601_ms(minted.created_at) is Some(_))
  let row = @worker_runtime.sql_first_json(
    sql,
    "SELECT user_id, name, lookup, key_hash, created_at, last_used_at FROM api_keys WHERE id = ?",
    [@worker_runtime.Int(minted.id)],
  ).unwrap()
  assert_eq(@types.json_get_int(row, "user_id"), Some(2))
  assert_eq(@types.json_get_string(row, "name"), Some("Test Key"))
  assert_eq(@types.json_get_string(row, "lookup"), Some(minted.lookup))
  assert_eq(@types.json_get_string(row, "created_at"), Some(minted.created_at))
  assert_eq(
    @types.json_get_string(row, "key_hash"),
    Some(@worker_runtime.sha256_hex(minted.plaintext)),
  )
  assert_eq(row.get("last_used_at"), Some(Json::null()))

  let minted_blank = mint_api_key(sql, 2, "   ")
  let blank_row = @worker_runtime.sql_first_json(
    sql,
    "SELECT name FROM api_keys WHERE id = ?",
    [@worker_runtime.Int(minted_blank.id)],
  ).unwrap()
  assert_eq(@types.json_get_string(blank_row, "name"), Some("API Key"))
  assert_true(minted_blank.lookup != minted.lookup)

  assert_eq(fetch_user_by_id(sql, 2), Some((2, "alice", Serif, "es")))
  assert_eq(fetch_user_by_id(sql, 999), None)
  assert_eq(fetch_primary_user(sql), Some((1, "owner", Sans, "en")))
  let user = AuthUser::{
    id: 2,
    username: "alice",
    card_style: Serif,
    speech_lang: "es",
    auth_method: Session,
  }
  let profile = user.to_profile()
  assert_eq(profile.username, "alice")
  assert_eq(profile.card_style, Serif)
  assert_eq(profile.speech_lang, "es")
}

///|
async test "authenticate request via api key mcp key and session" {
  let sql = make_test_sql_handle()
  setup_auth_db(sql)
  let env = make_test_env("", "mcp-secret-key-123")
  let minted = mint_api_key(sql, 2, "CLI")
  let expected_alice = Some({
    id: 2,
    username: "alice",
    card_style: Serif,
    speech_lang: "es",
    auth_method: ApiKey,
  })

  let headers : Map[String, String] = Map([])
  headers.set("authorization", "Bearer \{minted.plaintext}")
  let bearer_req = make_req("https:", headers, Map([]))
  assert_eq(authenticate_request(sql, env, bearer_req), expected_alice)
  let used_row = @worker_runtime.sql_first_json(
    sql,
    "SELECT last_used_at FROM api_keys WHERE id = ?",
    [@worker_runtime.Int(minted.id)],
  ).unwrap()
  assert_true(@types.json_get_string(used_row, "last_used_at") is Some(_))

  let x_headers : Map[String, String] = Map([])
  x_headers.set("x-api-key", minted.plaintext)
  let x_req = make_req("https:", x_headers, Map([]))
  assert_eq(authenticate_request(sql, env, x_req), expected_alice)

  let query : Map[String, String] = Map([])
  query.set("token", minted.plaintext)
  let query_req = make_req("https:", Map([]), query)
  assert_eq(authenticate_request(sql, env, query_req), expected_alice)

  let fallback_query : Map[String, String] = Map([])
  fallback_query.set("token", "")
  fallback_query.set("api_key", minted.plaintext)
  let fallback_query_req = make_req("https:", Map([]), fallback_query)
  assert_eq(authenticate_request(sql, env, fallback_query_req), expected_alice)

  let mcp_headers : Map[String, String] = Map([])
  mcp_headers.set("authorization", "Bearer mcp-secret-key-123")
  let mcp_req = make_req("https:", mcp_headers, Map([]))
  assert_eq(
    authenticate_request(sql, env, mcp_req),
    Some({
      id: 1,
      username: "owner",
      card_style: Sans,
      speech_lang: "en",
      auth_method: EnvKey,
    }),
  )

  let session_token = create_session_token(sql, env, 2)
  let cookie_headers : Map[String, String] = Map([])
  cookie_headers.set(
    "cookie",
    "theme=dark; mooncards_session=\{session_token}; other=1",
  )
  let cookie_req = make_req("https:", cookie_headers, Map([]))
  assert_eq(
    authenticate_request(sql, env, cookie_req),
    Some({
      id: 2,
      username: "alice",
      card_style: Serif,
      speech_lang: "es",
      auth_method: Session,
    }),
  )

  // Invalid bearer credentials must not fall through to a valid session cookie.
  let bad_bearer_headers : Map[String, String] = Map([])
  bad_bearer_headers.set("authorization", "Bearer not-a-valid-key")
  bad_bearer_headers.set("cookie", "mooncards_session=\{session_token}")
  let bad_bearer_req = make_req("https:", bad_bearer_headers, Map([]))
  assert_eq(authenticate_request(sql, env, bad_bearer_req), None)

  let wrong_headers : Map[String, String] = Map([])
  wrong_headers.set(
    "authorization",
    "Bearer mc_\{minted.lookup}_000000000000000000000000000000000000000000000000",
  )
  wrong_headers.set("cookie", "mooncards_session=\{session_token}")
  let wrong_req = make_req("https:", wrong_headers, Map([]))
  assert_eq(authenticate_request(sql, env, wrong_req), None)

  let unknown_headers : Map[String, String] = Map([])
  unknown_headers.set(
    "authorization", "Bearer mc_0000000000000000_111111111111111111111111111111111111111111111111",
  )
  let unknown_req = make_req("https:", unknown_headers, Map([]))
  assert_eq(authenticate_request(sql, env, unknown_req), None)

  // Missing, malformed, expired, and orphaned session cookies.
  let no_auth_req = make_req("https:", Map([]), Map([]))
  assert_eq(authenticate_request(sql, env, no_auth_req), None)
  let bad_cookie_headers : Map[String, String] = Map([])
  bad_cookie_headers.set("cookie", "mooncards_session=not.a.valid.token")
  let bad_cookie_req = make_req("https:", bad_cookie_headers, Map([]))
  assert_eq(authenticate_request(sql, env, bad_cookie_req), None)

  let orphan_token = create_session_token(sql, env, 999)
  let orphan_headers : Map[String, String] = Map([])
  orphan_headers.set("cookie", "mooncards_session=\{orphan_token}")
  let orphan_req = make_req("https:", orphan_headers, Map([]))
  assert_eq(authenticate_request(sql, env, orphan_req), None)

  let secret = get_signing_secret(sql, env)
  let expired_encoded = @worker_runtime.base64url_encode_str(
    "{\"uid\":2,\"exp\":1}",
  )
  let expired_sig = @worker_runtime.hmac_sha256_base64url(
    secret, expired_encoded,
  )
  let expired_headers : Map[String, String] = Map([])
  expired_headers.set(
    "cookie",
    "mooncards_session=\{expired_encoded}.\{expired_sig}",
  )
  let expired_req = make_req("https:", expired_headers, Map([]))
  assert_eq(authenticate_request(sql, env, expired_req), None)

  // Too-short MCP_API_KEY is ignored.
  let short_env = make_test_env("", "short")
  let short_headers : Map[String, String] = Map([])
  short_headers.set("authorization", "Bearer short")
  let short_req = make_req("https:", short_headers, Map([]))
  assert_eq(authenticate_request(sql, short_env, short_req), None)
}
