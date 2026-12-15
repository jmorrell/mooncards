///|
extern "js" fn make_test_sql_handle() -> @worker_runtime.SqlHandle =
  #| () => {
  #|   const { DatabaseSync } = require('node:sqlite');
  #|   const db = new DatabaseSync(':memory:');
  #|   return {
  #|     exec(sql, ...params) {
  #|       const raw = String(sql);
  #|       const stripped = raw.replace(/--[^\n]*/g, '').trim();
  #|       const firstWord = (stripped.match(/^[A-Za-z]+/) || [''])[0].toLowerCase();
  #|       if (
  #|         params.length === 0 &&
  #|         (stripped.includes(';') ||
  #|           ['create', 'drop', 'alter', 'pragma', 'begin', 'commit', 'rollback'].includes(firstWord))
  #|       ) {
  #|         db.exec(raw);
  #|         return { toArray: () => [], one: () => undefined, rowsWritten: 0 };
  #|       }
  #|       const stmt = db.prepare(raw);
  #|       const returnsRows =
  #|         firstWord === 'select' || firstWord === 'with' || /\breturning\b/i.test(stripped);
  #|       if (returnsRows) {
  #|         const rows = stmt.all(...params);
  #|         return { toArray: () => rows, one: () => rows[0], rowsWritten: 0 };
  #|       }
  #|       const info = stmt.run(...params);
  #|       const changes = Number(info.changes ?? 0);
  #|       const lastId =
  #|         info.lastInsertRowid !== undefined ? Number(info.lastInsertRowid) : 0;
  #|       return {
  #|         toArray: () => [],
  #|         one: () => undefined,
  #|         rowsWritten: changes,
  #|         lastInsertRowid: lastId,
  #|         changes: changes,
  #|       };
  #|     },
  #|   };
  #| }

///|
extern "js" fn make_test_env() -> @worker_runtime.EnvHandle =
  #| () => ({
  #|   AUTH_SECRET: 'test-oauth-secret-0123456789abcdef',
  #| })

///|
extern "js" fn test_response_status(
  res : @worker_runtime.ResponseHandle,
) -> Int32 =
  #| (res) => res.status

///|
extern "js" fn test_response_header(
  res : @worker_runtime.ResponseHandle,
  name : String,
) -> String =
  #| (res, name) => res.headers.get(name) || ''

///|
extern "js" fn test_response_text(
  res : @worker_runtime.ResponseHandle,
) -> @js_async.Promise[String] =
  #| (res) => res.text()

///|
fn setup_db(password_hash : String) -> @worker_runtime.SqlHandle {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO users (username, password_hash, card_style, speech_lang, created_at) VALUES (?, ?, ?, ?, ?)",
    [
      @worker_runtime.Str("alice"),
      @worker_runtime.Str(password_hash),
      @worker_runtime.Str("sans"),
      @worker_runtime.Str("en"),
      @worker_runtime.Str("2026-01-01T00:00:00.000Z"),
    ],
  )
  sql
}

///|
fn insert_oauth_code(
  sql : @worker_runtime.SqlHandle,
  code : String,
  client_id : String,
  redirect_uri : String,
  challenge : String,
  expires_at : String,
) -> Unit {
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO oauth_codes (code, client_id, user_id, redirect_uri, code_challenge, code_challenge_method, scope, expires_at, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
    [
      @worker_runtime.Str(code),
      @worker_runtime.Str(client_id),
      @worker_runtime.Int(1),
      @worker_runtime.Str(redirect_uri),
      @worker_runtime.Str(challenge),
      @worker_runtime.Str("S256"),
      @worker_runtime.Str("cards:read cards:write"),
      @worker_runtime.Str(expires_at),
      @worker_runtime.Str("2026-01-01T00:00:00.000Z"),
    ],
  )
}

///|
fn make_query(pairs : Array[(String, String)]) -> Map[String, String] {
  let m : Map[String, String] = Map([])
  for p in pairs {
    m.set(p.0, p.1)
  }
  m
}

///|
fn make_req(
  method_ : String,
  pathname : String,
  query : Map[String, String],
  headers : Map[String, String],
  body : String,
) -> @worker_runtime.HttpRequest {
  {
    method_,
    url: "https://cards.example" + pathname,
    origin: "https://cards.example",
    protocol: "https:",
    pathname,
    search: "",
    headers,
    query,
    body,
  }
}

///|
fn parse_obj(body : String) -> Map[String, Json] {
  let parsed = @json.parse(body) catch { _ => Json::object(Map([])) }
  match parsed {
    Object(m) => m
    _ => Map([])
  }
}

///|
fn form_encode(params : Array[(String, String)]) -> String {
  let buf = StringBuilder()
  let mut first = true
  for p in params {
    if !first {
      buf.write_char('&')
    }
    buf.write_string(percent_encode(p.0))
    buf.write_char('=')
    buf.write_string(percent_encode(p.1))
    first = false
  }
  buf.to_string()
}

///|
fn url_param(url : String, name : String) -> String? {
  let query = match url.split_once("?") {
    Some((_, rest)) =>
      match rest.split_once("#") {
        Some((q, _)) => q.to_owned()
        None => rest.to_owned()
      }
    None => return None
  }
  for seg in query.split("&") {
    let s = seg.to_owned()
    match s.split_once("=") {
      Some((k, v)) => if k.to_owned() == name { return Some(v.to_owned()) }
      None => ()
    }
  }
  None
}

///|
fn register_body(name : String, redirect_uris : Array[String]) -> String {
  let m : Map[String, Json] = Map([])
  m.set("client_name", Json::string(name))
  m.set("redirect_uris", json_string_array(redirect_uris))
  Json::object(m).stringify()
}

///|
async fn register_client(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  name : String,
  redirect_uris : Array[String],
) -> String {
  let headers = make_query([("content-type", "application/json")])
  let req = make_req(
    "POST",
    "/oauth/register",
    Map([]),
    headers,
    register_body(name, redirect_uris),
  )
  let res = handle_oauth_request(req, sql, env).unwrap()
  assert_eq(test_response_status(res), 201)
  let obj = parse_obj(test_response_text(res).wait())
  match @types.json_get_string(obj, "client_id") {
    Some(id) => id
    None => fail("expected client_id")
  }
}

///|
async test "oauth discovery metadata and cors preflight" {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
  let env = make_test_env()
  let res1 = handle_oauth_request(
    make_req(
      "GET",
      "/.well-known/oauth-protected-resource",
      Map([]),
      Map([]),
      "",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(res1), 200)
  assert_eq(test_response_header(res1, "access-control-allow-origin"), "*")
  assert_eq(
    test_response_header(res1, "access-control-allow-methods"),
    "GET, POST, OPTIONS",
  )
  assert_eq(
    test_response_header(res1, "access-control-allow-headers"),
    "Content-Type, Authorization, MCP-Protocol-Version",
  )
  let obj1 = parse_obj(test_response_text(res1).wait())
  assert_eq(
    @types.json_get_string(obj1, "resource"),
    Some("https://cards.example/mcp"),
  )
  assert_eq(
    @types.json_get_string_array(obj1, "authorization_servers"),
    Some(["https://cards.example"]),
  )
  assert_eq(
    @types.json_get_string_array(obj1, "scopes_supported"),
    Some(["cards:read", "cards:write"]),
  )
  assert_eq(
    @types.json_get_string_array(obj1, "bearer_methods_supported"),
    Some(["header"]),
  )

  let res2 = handle_oauth_request(
    make_req(
      "GET",
      "/.well-known/oauth-protected-resource/mcp",
      Map([]),
      Map([]),
      "",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(res2), 200)
  assert_eq(
    @types.json_get_string(
      parse_obj(test_response_text(res2).wait()),
      "resource",
    ),
    Some("https://cards.example/mcp"),
  )

  let res3 = handle_oauth_request(
    make_req(
      "GET",
      "/.well-known/oauth-authorization-server",
      Map([]),
      Map([]),
      "",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(res3), 200)
  let meta = parse_obj(test_response_text(res3).wait())
  assert_eq(
    @types.json_get_string(meta, "issuer"),
    Some("https://cards.example"),
  )
  assert_eq(
    @types.json_get_string(meta, "authorization_endpoint"),
    Some("https://cards.example/oauth/authorize"),
  )
  assert_eq(
    @types.json_get_string(meta, "token_endpoint"),
    Some("https://cards.example/oauth/token"),
  )
  assert_eq(
    @types.json_get_string(meta, "registration_endpoint"),
    Some("https://cards.example/oauth/register"),
  )
  assert_eq(
    @types.json_get_string_array(meta, "response_types_supported"),
    Some(["code"]),
  )
  assert_eq(
    @types.json_get_string_array(meta, "grant_types_supported"),
    Some(["authorization_code"]),
  )
  assert_eq(
    @types.json_get_string_array(meta, "token_endpoint_auth_methods_supported"),
    Some(["none"]),
  )
  assert_eq(
    @types.json_get_string_array(meta, "code_challenge_methods_supported"),
    Some(["S256"]),
  )
  assert_eq(
    @types.json_get_string_array(meta, "scopes_supported"),
    Some(["cards:read", "cards:write"]),
  )

  let res4 = handle_oauth_request(
    make_req("GET", "/.well-known/openid-configuration", Map([]), Map([]), ""),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(res4), 200)
  let oidc = parse_obj(test_response_text(res4).wait())
  assert_eq(
    @types.json_get_string(oidc, "issuer"),
    Some("https://cards.example"),
  )
  assert_eq(
    @types.json_get_string(oidc, "token_endpoint"),
    Some("https://cards.example/oauth/token"),
  )

  let preflight1 = handle_oauth_request(
    make_req("OPTIONS", "/oauth/token", Map([]), Map([]), ""),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(preflight1), 204)
  assert_eq(
    test_response_header(preflight1, "access-control-allow-origin"),
    "*",
  )
  assert_eq(
    test_response_header(preflight1, "access-control-allow-methods"),
    "GET, POST, OPTIONS",
  )

  let preflight2 = handle_oauth_request(
    make_req(
      "OPTIONS",
      "/.well-known/oauth-authorization-server",
      Map([]),
      Map([]),
      "",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(preflight2), 204)
  assert_eq(
    test_response_header(preflight2, "access-control-allow-headers"),
    "Content-Type, Authorization, MCP-Protocol-Version",
  )

  assert_true(
    handle_oauth_request(
      make_req("GET", "/api/cards", Map([]), Map([]), ""),
      sql,
      env,
    )
    is None,
  )
  assert_true(
    handle_oauth_request(
      make_req("GET", "/oauth/token", Map([]), Map([]), ""),
      sql,
      env,
    )
    is None,
  )
}

///|
async test "dynamic client registration validation and persistence" {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
  let env = make_test_env()
  let body = register_body("  Claude <Client>  ", [
    "https://claude.ai/callback", "http://localhost:3000/cb", "http://127.0.0.1:8080/cb",
    "http://[::1]:5173/cb", "http://evil.example/cb", "javascript:alert(1)",
  ])
  let res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/register",
      Map([]),
      make_query([("content-type", "application/json")]),
      body,
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(res), 201)
  assert_eq(test_response_header(res, "access-control-allow-origin"), "*")
  let obj = parse_obj(test_response_text(res).wait())
  let client_id = @types.json_get_string(obj, "client_id").unwrap()
  assert_true(client_id.has_prefix("mc_client_"))
  assert_eq(@types.json_get_string(obj, "client_name"), Some("Claude <Client>"))
  assert_eq(
    @types.json_get_string_array(obj, "redirect_uris"),
    Some([
      "https://claude.ai/callback", "http://localhost:3000/cb", "http://127.0.0.1:8080/cb",
      "http://[::1]:5173/cb",
    ]),
  )
  assert_eq(
    @types.json_get_string_array(obj, "grant_types"),
    Some(["authorization_code"]),
  )
  assert_eq(@types.json_get_string_array(obj, "response_types"), Some(["code"]))
  assert_eq(
    @types.json_get_string(obj, "token_endpoint_auth_method"),
    Some("none"),
  )
  assert_true(@types.json_get_int64(obj, "client_id_issued_at") is Some(_))

  let row = @worker_runtime.sql_first_json(
    sql,
    "SELECT client_id, client_name, redirect_uris_json, token_endpoint_auth_method FROM oauth_clients WHERE client_id = ?",
    [@worker_runtime.Str(client_id)],
  ).unwrap()
  assert_eq(@types.json_get_string(row, "client_name"), Some("Claude <Client>"))
  assert_eq(
    @types.json_get_string(row, "token_endpoint_auth_method"),
    Some("none"),
  )
  let stored_uris = parse_redirect_uris(
    @types.json_get_string(row, "redirect_uris_json").unwrap(),
  )
  assert_eq(stored_uris.length(), 4)
  assert_true(stored_uris.contains("http://[::1]:5173/cb"))
  assert_false(stored_uris.contains("http://evil.example/cb"))

  let long_name = "n".repeat(100)
  let long_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/register",
      Map([]),
      make_query([("content-type", "application/json")]),
      register_body(long_name, ["https://app.example/cb"]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(long_res), 201)
  let long_obj = parse_obj(test_response_text(long_res).wait())
  assert_eq(
    @types.json_get_string(long_obj, "client_name").unwrap().length(),
    80,
  )

  let missing = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/register",
      Map([]),
      make_query([("content-type", "application/json")]),
      "{}",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(missing), 400)
  assert_eq(
    @types.json_get_string(
      parse_obj(test_response_text(missing).wait()),
      "error",
    ),
    Some("invalid_client_metadata"),
  )

  let malformed = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/register",
      Map([]),
      make_query([("content-type", "application/json")]),
      "not-json",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(malformed), 400)
  assert_eq(
    @types.json_get_string(
      parse_obj(test_response_text(malformed).wait()),
      "error",
    ),
    Some("invalid_client_metadata"),
  )

  let invalid_uri = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/register",
      Map([]),
      make_query([("content-type", "application/json")]),
      register_body("Bad", ["http://example.com/cb", "ftp://example.com/cb"]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(invalid_uri), 400)
  assert_eq(
    @types.json_get_string(
      parse_obj(test_response_text(invalid_uri).wait()),
      "error",
    ),
    Some("invalid_redirect_uri"),
  )
}

///|
async test "authorize page validation rendering and html escaping" {
  let pw_hash = @worker_auth.hash_password("s3cret")
  let sql = setup_db(pw_hash)
  let env = make_test_env()
  let evil_name = "Evil </title><script>alert(1)</script>"
  let redirect_uri = "https://client.example/cb"
  let client_id = register_client(sql, env, evil_name, [redirect_uri])
  let query = make_query([
    ("client_id", client_id),
    ("redirect_uri", redirect_uri),
    ("response_type", "code"),
    ("state", "\"><img src=x onerror=1>"),
    ("code_challenge", "abc123_-"),
    ("code_challenge_method", "S256"),
    ("scope", "cards:read cards:write"),
  ])
  let res = handle_oauth_request(
    make_req("GET", "/oauth/authorize", query, Map([]), ""),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(res), 200)
  assert_eq(
    test_response_header(res, "content-type"),
    "text/html; charset=utf-8",
  )
  assert_eq(test_response_header(res, "access-control-allow-origin"), "*")
  assert_eq(test_response_header(res, "x-frame-options"), "DENY")
  assert_eq(
    test_response_header(res, "content-security-policy"),
    "frame-ancestors 'none'",
  )
  let html = test_response_text(res).wait()
  assert_true(
    html.contains("Evil &lt;/title&gt;&lt;script&gt;alert(1)&lt;/script&gt;"),
  )
  assert_false(html.contains("<script>alert(1)</script>"))
  assert_true(html.contains("&quot;&gt;&lt;img src=x onerror=1&gt;"))
  assert_true(html.contains("name=\"username\""))
  assert_true(html.contains("name=\"password\""))
  assert_true(html.contains("name=\"code_challenge\" value=\"abc123_-\""))
  assert_true(html.contains("value=\"deny\""))
  assert_true(html.contains("value=\"approve\""))

  let missing_challenge = handle_oauth_request(
    make_req(
      "GET",
      "/oauth/authorize",
      make_query([
        ("client_id", client_id),
        ("redirect_uri", redirect_uri),
        ("response_type", "code"),
      ]),
      Map([]),
      "",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(missing_challenge), 400)
  assert_true(
    test_response_text(missing_challenge)
    .wait()
    .contains("Invalid OAuth authorization request"),
  )

  let bad_method = handle_oauth_request(
    make_req(
      "GET",
      "/oauth/authorize",
      make_query([
        ("client_id", client_id),
        ("redirect_uri", redirect_uri),
        ("response_type", "code"),
        ("code_challenge", "abc"),
        ("code_challenge_method", "plain"),
      ]),
      Map([]),
      "",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(bad_method), 400)
  assert_eq(
    test_response_text(bad_method).wait(),
    "Only PKCE S256 is supported.",
  )

  let unknown = handle_oauth_request(
    make_req(
      "GET",
      "/oauth/authorize",
      make_query([
        ("client_id", "mc_client_unknown"),
        ("redirect_uri", redirect_uri),
        ("response_type", "code"),
        ("code_challenge", "abc"),
      ]),
      Map([]),
      "",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(unknown), 400)
  assert_eq(test_response_text(unknown).wait(), "Unknown OAuth client_id.")

  let wrong_redirect = handle_oauth_request(
    make_req(
      "GET",
      "/oauth/authorize",
      make_query([
        ("client_id", client_id),
        ("redirect_uri", "https://evil.example/cb"),
        ("response_type", "code"),
        ("code_challenge", "abc"),
      ]),
      Map([]),
      "",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(wrong_redirect), 400)
  assert_true(
    test_response_text(wrong_redirect)
    .wait()
    .contains("redirect_uri does not match"),
  )

  let session_token = @worker_auth.create_session_token(sql, env, 1)
  let signed_in = handle_oauth_request(
    make_req(
      "GET",
      "/oauth/authorize",
      query,
      make_query([("cookie", "mooncards_session=\{session_token}")]),
      "",
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(signed_in), 200)
  let signed_html = test_response_text(signed_in).wait()
  assert_true(signed_html.contains("Signed in as"))
  assert_true(signed_html.contains("<strong>alice</strong>"))
  assert_false(signed_html.contains("name=\"password\""))
}

///|
async test "full authorize pkce token exchange and bearer authentication" {
  let pw_hash = @worker_auth.hash_password("s3cret")
  let sql = setup_db(pw_hash)
  let env = make_test_env()
  let redirect_uri = "https://client.example/callback?foo=bar"
  let client_id = register_client(sql, env, "Claude Desktop", [redirect_uri])
  let verifier = "verifier-abcdefghijklmnopqrstuvwxyz-0123456789-ABCDEFGHIJKLMNOPQRSTUVWXYZ"
  let challenge = @worker_runtime.sha256_base64url(verifier)
  let state = "state123"
  let auth_body = form_encode([
    ("client_id", client_id),
    ("redirect_uri", redirect_uri),
    ("state", state),
    ("code_challenge", challenge),
    ("code_challenge_method", "S256"),
    ("scope", "cards:read cards:write"),
    ("decision", "approve"),
    ("username", "alice"),
    ("password", "s3cret"),
  ])
  let auth_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/authorize",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      auth_body,
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(auth_res), 302)
  assert_eq(test_response_header(auth_res, "access-control-allow-origin"), "*")
  let cookie = test_response_header(auth_res, "set-cookie")
  assert_true(cookie.contains("mooncards_session="))
  assert_true(cookie.contains("HttpOnly"))
  let location = test_response_header(auth_res, "location")
  assert_true(location.has_prefix("https://client.example/callback?"))
  assert_true(location.contains("foo=bar"))
  let code = url_param(location, "code").unwrap()
  assert_eq(code.length(), 48)
  assert_eq(url_param(location, "state"), Some("state123"))

  let code_row = @worker_runtime.sql_first_json(
    sql,
    "SELECT code, client_id, user_id, redirect_uri, code_challenge, scope FROM oauth_codes WHERE code = ?",
    [@worker_runtime.Str(code)],
  ).unwrap()
  assert_eq(@types.json_get_int(code_row, "user_id"), Some(1))
  assert_eq(
    @types.json_get_string(code_row, "redirect_uri"),
    Some(redirect_uri),
  )
  assert_eq(@types.json_get_string(code_row, "code_challenge"), Some(challenge))

  let token_body = form_encode([
    ("grant_type", "authorization_code"),
    ("code", code),
    ("redirect_uri", redirect_uri),
    ("client_id", client_id),
    ("code_verifier", verifier),
  ])
  let token_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      token_body,
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(token_res), 200)
  assert_eq(test_response_header(token_res, "cache-control"), "no-store")
  assert_eq(test_response_header(token_res, "pragma"), "no-cache")
  assert_eq(test_response_header(token_res, "access-control-allow-origin"), "*")
  let token_obj = parse_obj(test_response_text(token_res).wait())
  let access_token = @types.json_get_string(token_obj, "access_token").unwrap()
  assert_true(access_token.has_prefix("mc_"))
  assert_eq(@types.json_get_string(token_obj, "token_type"), Some("Bearer"))
  assert_eq(
    @types.json_get_string(token_obj, "scope"),
    Some("cards:read cards:write"),
  )
  assert_true(access_token.split("_").collect().length() == 3)

  let code_after = @worker_runtime.sql_first_json(
    sql,
    "SELECT code FROM oauth_codes WHERE code = ?",
    [@worker_runtime.Str(code)],
  )
  assert_eq(code_after, None)

  let key_row = @worker_runtime.sql_first_json(
    sql,
    "SELECT name FROM api_keys ORDER BY id DESC LIMIT 1",
    [],
  ).unwrap()
  assert_eq(
    @types.json_get_string(key_row, "name"),
    Some("OAuth: Claude Desktop"),
  )

  let auth_req = make_req(
    "GET",
    "/mcp",
    Map([]),
    make_query([("authorization", "Bearer \{access_token}")]),
    "",
  )
  let auth_user = @worker_auth.authenticate_request(sql, env, auth_req)
  assert_true(auth_user is Some(_))
  let user = auth_user.unwrap()
  assert_eq(user.id, 1)
  assert_eq(user.username, "alice")
  assert_true(user.auth_method == @worker_auth.ApiKey)

  let replay = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      token_body,
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(replay), 400)
  let replay_obj = parse_obj(test_response_text(replay).wait())
  assert_eq(@types.json_get_string(replay_obj, "error"), Some("invalid_grant"))
  assert_eq(
    @types.json_get_string(replay_obj, "error_description"),
    Some("Authorization code not found or already used"),
  )
}

///|
async test "token json exchange and session approved authorize" {
  let pw_hash = @worker_auth.hash_password("s3cret")
  let sql = setup_db(pw_hash)
  let env = make_test_env()
  let redirect_uri = "https://client.example/cb"
  let client_id = register_client(sql, env, "JSON Client", [redirect_uri])
  let verifier = "json-verifier-0123456789012345678901234567890123456789"
  let challenge = @worker_runtime.sha256_base64url(verifier)

  let login_body = form_encode([
    ("client_id", client_id),
    ("redirect_uri", redirect_uri),
    ("code_challenge", challenge),
    ("code_challenge_method", "S256"),
    ("decision", "approve"),
    ("username", "alice"),
    ("password", "s3cret"),
  ])
  let login_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/authorize",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      login_body,
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(login_res), 302)
  let set_cookie = test_response_header(login_res, "set-cookie")
  let cookie_pair = match set_cookie.split_once(";") {
    Some((c, _)) => c.to_owned()
    None => set_cookie
  }

  let session_location = test_response_header(login_res, "location")
  let code1 = url_param(session_location, "code").unwrap()
  let token_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/json; charset=utf-8")]),
      Json::object(
        Map([
          ("grant_type", Json::string("authorization_code")),
          ("code", Json::string(code1)),
          ("redirect_uri", Json::string(redirect_uri)),
          ("client_id", Json::string(client_id)),
          ("code_verifier", Json::string(verifier)),
        ]),
      ).stringify(),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(token_res), 200)
  let token_obj = parse_obj(test_response_text(token_res).wait())
  assert_true(
    @types.json_get_string(token_obj, "access_token").unwrap().has_prefix("mc_"),
  )

  // Session cookie is accepted for a second authorization without a password.
  let session_auth_body = form_encode([
    ("client_id", client_id),
    ("redirect_uri", redirect_uri),
    ("code_challenge", challenge),
    ("code_challenge_method", "S256"),
    ("decision", "approve"),
  ])
  let session_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/authorize",
      Map([]),
      make_query([
        ("content-type", "application/x-www-form-urlencoded"),
        ("cookie", cookie_pair),
      ]),
      session_auth_body,
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(session_res), 302)
  let code2 = url_param(test_response_header(session_res, "location"), "code").unwrap()
  assert_true(code2 != code1)

  // Deny path redirects with error and preserves existing query parameters.
  let deny_redirect = "https://client.example/cb?keep=1&state=old"
  let deny_client = register_client(sql, env, "Deny Client", [deny_redirect])
  let deny_body = form_encode([
    ("client_id", deny_client),
    ("redirect_uri", deny_redirect),
    ("state", "fresh"),
    ("code_challenge", challenge),
    ("decision", "deny"),
  ])
  let deny_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/authorize",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      deny_body,
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(deny_res), 302)
  let deny_loc = test_response_header(deny_res, "location")
  assert_true(deny_loc.contains("keep=1"))
  assert_eq(url_param(deny_loc, "error"), Some("access_denied"))
  assert_eq(url_param(deny_loc, "state"), Some("fresh"))
  assert_eq(url_param(deny_loc, "code"), None)
}

///|
async test "token rejects invalid pkce mismatch expired grant and bad requests" {
  let pw_hash = @worker_auth.hash_password("s3cret")
  let sql = setup_db(pw_hash)
  let env = make_test_env()
  let redirect_uri = "https://client.example/cb"
  let client_id = register_client(sql, env, "PKCE Client", [redirect_uri])
  let verifier = "correct-verifier-012345678901234567890123456789012345"
  let wrong_verifier = "wrong-verifier-01234567890123456789012345678901234567"
  let challenge = @worker_runtime.sha256_base64url(verifier)
  let auth_body = form_encode([
    ("client_id", client_id),
    ("redirect_uri", redirect_uri),
    ("code_challenge", challenge),
    ("code_challenge_method", "S256"),
    ("decision", "approve"),
    ("username", "alice"),
    ("password", "s3cret"),
  ])
  let auth_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/authorize",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      auth_body,
    ),
    sql,
    env,
  ).unwrap()
  let code = url_param(test_response_header(auth_res, "location"), "code").unwrap()
  let wrong_token = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("grant_type", "authorization_code"),
        ("code", code),
        ("redirect_uri", redirect_uri),
        ("client_id", client_id),
        ("code_verifier", wrong_verifier),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(wrong_token), 400)
  let wrong_obj = parse_obj(test_response_text(wrong_token).wait())
  assert_eq(@types.json_get_string(wrong_obj, "error"), Some("invalid_grant"))
  assert_eq(
    @types.json_get_string(wrong_obj, "error_description"),
    Some("PKCE code_verifier mismatch"),
  )

  // The code was consumed even on PKCE failure (single-use).
  let replay = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("grant_type", "authorization_code"),
        ("code", code),
        ("redirect_uri", redirect_uri),
        ("client_id", client_id),
        ("code_verifier", verifier),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(replay), 400)
  assert_eq(
    @types.json_get_string(
      parse_obj(test_response_text(replay).wait()),
      "error_description",
    ),
    Some("Authorization code not found or already used"),
  )

  let unsupported = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([("grant_type", "client_credentials")]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(unsupported), 400)
  assert_eq(
    @types.json_get_string(
      parse_obj(test_response_text(unsupported).wait()),
      "error",
    ),
    Some("unsupported_grant_type"),
  )

  let missing = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([("grant_type", "authorization_code")]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(missing), 400)
  let missing_obj = parse_obj(test_response_text(missing).wait())
  assert_eq(
    @types.json_get_string(missing_obj, "error"),
    Some("invalid_request"),
  )
  assert_eq(
    @types.json_get_string(missing_obj, "error_description"),
    Some("code and code_verifier are required"),
  )

  // Expired authorization code is rejected and removed.
  let expired_code = @worker_runtime.random_hex(24)
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO oauth_codes (code, client_id, user_id, redirect_uri, code_challenge, code_challenge_method, scope, expires_at, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
    [
      @worker_runtime.Str(expired_code),
      @worker_runtime.Str(client_id),
      @worker_runtime.Int(1),
      @worker_runtime.Str(redirect_uri),
      @worker_runtime.Str(challenge),
      @worker_runtime.Str("S256"),
      @worker_runtime.Str("cards:read cards:write"),
      @worker_runtime.Str("2020-01-01T00:00:00.000Z"),
      @worker_runtime.Str("2020-01-01T00:00:00.000Z"),
    ],
  )
  let expired_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("grant_type", "authorization_code"),
        ("code", expired_code),
        ("redirect_uri", redirect_uri),
        ("client_id", client_id),
        ("code_verifier", verifier),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(expired_res), 400)
  let expired_obj = parse_obj(test_response_text(expired_res).wait())
  assert_eq(
    @types.json_get_string(expired_obj, "error_description"),
    Some("Authorization code expired"),
  )

  // Wrong password fails with 401 and an HTML error page, and mints no code.
  let bad_login = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/authorize",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("client_id", client_id),
        ("redirect_uri", redirect_uri),
        ("code_challenge", challenge),
        ("code_challenge_method", "S256"),
        ("decision", "approve"),
        ("username", "alice"),
        ("password", "wrong"),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(bad_login), 401)
  assert_eq(test_response_header(bad_login, "set-cookie"), "")
  assert_eq(test_response_header(bad_login, "x-frame-options"), "DENY")
  assert_eq(
    test_response_header(bad_login, "content-security-policy"),
    "frame-ancestors 'none'",
  )
  assert_true(
    test_response_text(bad_login)
    .wait()
    .contains("Invalid username or password."),
  )
}

///|
async test "authorize post requires pkce s256 and token enforces binding and expiry" {
  let pw_hash = @worker_auth.hash_password("s3cret")
  let sql = setup_db(pw_hash)
  let env = make_test_env()
  let redirect_uri = "https://client.example/cb"
  let client_id = register_client(sql, env, "Hardened Client", [redirect_uri])
  let verifier = "hardened-verifier-0123456789012345678901234567890123"
  let challenge = @worker_runtime.sha256_base64url(verifier)

  let no_challenge = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/authorize",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("client_id", client_id),
        ("redirect_uri", redirect_uri),
        ("code_challenge_method", "S256"),
        ("decision", "approve"),
        ("username", "alice"),
        ("password", "s3cret"),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(no_challenge), 400)
  assert_true(
    test_response_text(no_challenge).wait().contains("missing code_challenge"),
  )

  let plain = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/authorize",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("client_id", client_id),
        ("redirect_uri", redirect_uri),
        ("code_challenge", challenge),
        ("code_challenge_method", "plain"),
        ("decision", "approve"),
        ("username", "alice"),
        ("password", "s3cret"),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(plain), 400)
  assert_eq(test_response_text(plain).wait(), "Only PKCE S256 is supported.")
  assert_eq(
    @worker_runtime.sql_first_json(
      sql,
      "SELECT code FROM oauth_codes LIMIT 1",
      [],
    ),
    None,
  )

  let missing_client_code = @worker_runtime.random_hex(24)
  insert_oauth_code(
    sql, missing_client_code, client_id, redirect_uri, challenge, "2099-01-01T00:00:00.000Z",
  )
  let missing_client_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("grant_type", "authorization_code"),
        ("code", missing_client_code),
        ("redirect_uri", redirect_uri),
        ("code_verifier", verifier),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(missing_client_res), 400)
  let missing_client_obj = parse_obj(
    test_response_text(missing_client_res).wait(),
  )
  assert_eq(
    @types.json_get_string(missing_client_obj, "error"),
    Some("invalid_grant"),
  )
  assert_eq(
    @types.json_get_string(missing_client_obj, "error_description"),
    Some("client_id mismatch"),
  )

  let missing_redirect_code = @worker_runtime.random_hex(24)
  insert_oauth_code(
    sql, missing_redirect_code, client_id, redirect_uri, challenge, "2099-01-01T00:00:00.000Z",
  )
  let missing_redirect_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("grant_type", "authorization_code"),
        ("code", missing_redirect_code),
        ("client_id", client_id),
        ("code_verifier", verifier),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(missing_redirect_res), 400)
  let missing_redirect_obj = parse_obj(
    test_response_text(missing_redirect_res).wait(),
  )
  assert_eq(
    @types.json_get_string(missing_redirect_obj, "error"),
    Some("invalid_grant"),
  )
  assert_eq(
    @types.json_get_string(missing_redirect_obj, "error_description"),
    Some("redirect_uri mismatch"),
  )

  let mismatched_client_code = @worker_runtime.random_hex(24)
  insert_oauth_code(
    sql, mismatched_client_code, client_id, redirect_uri, challenge, "2099-01-01T00:00:00.000Z",
  )
  let mismatched_client_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("grant_type", "authorization_code"),
        ("code", mismatched_client_code),
        ("redirect_uri", redirect_uri),
        ("client_id", "mc_client_other"),
        ("code_verifier", verifier),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(mismatched_client_res), 400)
  let mismatched_client_obj = parse_obj(
    test_response_text(mismatched_client_res).wait(),
  )
  assert_eq(
    @types.json_get_string(mismatched_client_obj, "error"),
    Some("invalid_grant"),
  )
  assert_eq(
    @types.json_get_string(mismatched_client_obj, "error_description"),
    Some("client_id mismatch"),
  )

  let mismatched_redirect_code = @worker_runtime.random_hex(24)
  insert_oauth_code(
    sql, mismatched_redirect_code, client_id, redirect_uri, challenge, "2099-01-01T00:00:00.000Z",
  )
  let mismatched_redirect_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("grant_type", "authorization_code"),
        ("code", mismatched_redirect_code),
        ("redirect_uri", "https://evil.example/cb"),
        ("client_id", client_id),
        ("code_verifier", verifier),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(mismatched_redirect_res), 400)
  let mismatched_redirect_obj = parse_obj(
    test_response_text(mismatched_redirect_res).wait(),
  )
  assert_eq(
    @types.json_get_string(mismatched_redirect_obj, "error"),
    Some("invalid_grant"),
  )
  assert_eq(
    @types.json_get_string(mismatched_redirect_obj, "error_description"),
    Some("redirect_uri mismatch"),
  )

  let corrupt_expiry_code = @worker_runtime.random_hex(24)
  insert_oauth_code(
    sql, corrupt_expiry_code, client_id, redirect_uri, challenge, "not-a-timestamp",
  )
  let corrupt_expiry_res = handle_oauth_request(
    make_req(
      "POST",
      "/oauth/token",
      Map([]),
      make_query([("content-type", "application/x-www-form-urlencoded")]),
      form_encode([
        ("grant_type", "authorization_code"),
        ("code", corrupt_expiry_code),
        ("redirect_uri", redirect_uri),
        ("client_id", client_id),
        ("code_verifier", verifier),
      ]),
    ),
    sql,
    env,
  ).unwrap()
  assert_eq(test_response_status(corrupt_expiry_res), 400)
  let corrupt_expiry_obj = parse_obj(
    test_response_text(corrupt_expiry_res).wait(),
  )
  assert_eq(
    @types.json_get_string(corrupt_expiry_obj, "error"),
    Some("invalid_grant"),
  )
  assert_eq(
    @types.json_get_string(corrupt_expiry_obj, "error_description"),
    Some("Authorization code expired"),
  )
}
