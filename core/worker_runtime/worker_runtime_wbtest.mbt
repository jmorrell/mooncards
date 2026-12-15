///|
fn test_request(
  headers : Map[String, String],
  query : Map[String, String],
) -> HttpRequest {
  {
    method_: "GET",
    url: "https://example.com/path?a=1",
    origin: "https://example.com",
    protocol: "https:",
    pathname: "/path",
    search: "?a=1",
    headers,
    query,
    body: "",
  }
}

///|
test "http request header and cookie parsing" {
  let headers : Map[String, String] = Map([])
  headers.set("cookie", "session=abc123; theme=dark; empty=; token=a=b=c")
  headers.set("content-type", "application/json")
  let query : Map[String, String] = Map([])
  query.set("a", "1")
  let req = test_request(headers, query)
  assert_eq(req.header("Content-Type"), Some("application/json"))
  assert_eq(
    req.header("COOKIE"),
    Some("session=abc123; theme=dark; empty=; token=a=b=c"),
  )
  assert_eq(req.header("missing"), None)
  assert_eq(req.cookie("session"), Some("abc123"))
  assert_eq(req.cookie("theme"), Some("dark"))
  assert_eq(req.cookie("empty"), Some(""))
  assert_eq(req.cookie("token"), Some("a=b=c"))
  assert_eq(req.cookie("missing"), None)
  assert_eq(req.query_param("a"), Some("1"))
  assert_eq(req.query_param("b"), None)
}

///|
test "form urlencoded parsing" {
  let parsed = parse_form_urlencoded(
    "name=Moon+Cards&email=test%40example.com&empty=",
  )
  assert_eq(parsed.get("name"), Some("Moon Cards"))
  assert_eq(parsed.get("email"), Some("test@example.com"))
  assert_eq(parsed.get("empty"), Some(""))
  assert_eq(parse_form_urlencoded("").length(), 0)
}

///|
test "timing safe equal" {
  assert_true(timing_safe_equal_str("secret-token", "secret-token"))
  assert_false(timing_safe_equal_str("secret-token", "secret-tokeN"))
  assert_false(timing_safe_equal_str("short", "longer"))
  assert_true(timing_safe_equal_str("", ""))
  assert_true(timing_safe_equal_str("héllo😀", "héllo😀"))
}

///|
test "base64url encode and decode roundtrip" {
  assert_eq(base64url_encode_str("hello"), "aGVsbG8")
  assert_eq(base64url_decode_str("aGVsbG8"), Some("hello"))
  assert_eq(base64url_encode_str(""), "")
  assert_eq(base64url_decode_str(""), Some(""))
  let unicode = "héllo 😀 moon/cards+test"
  let encoded = base64url_encode_str(unicode)
  assert_false(encoded.contains("="))
  assert_false(encoded.contains("+"))
  assert_false(encoded.contains("/"))
  assert_eq(base64url_decode_str(encoded), Some(unicode))
  assert_eq(base64url_decode_str("not valid!"), None)
}

///|
test "random hex and uuid" {
  let hex16 = random_hex(16)
  assert_eq(hex16.length(), 32)
  for c in hex16.iter() {
    let code = c.to_int()
    let is_digit = code >= 48 && code <= 57
    let is_lower_hex = code >= 97 && code <= 102
    assert_true(is_digit || is_lower_hex)
  }
  assert_eq(random_hex(0), "")
  assert_eq(random_hex(-4), "")
  let uuid1 = random_uuid()
  let uuid2 = random_uuid()
  assert_eq(uuid1.length(), 36)
  assert_true(uuid1 != uuid2)
  assert_eq(uuid1.get_char(8), Some('-'))
  assert_eq(uuid1.get_char(13), Some('-'))
  assert_eq(uuid1.get_char(18), Some('-'))
  assert_eq(uuid1.get_char(23), Some('-'))
}

///|
async test "sha256 helpers" {
  assert_eq(
    sha256_hex("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    sha256_base64url("abc"),
    "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0",
  )
  assert_eq(
    sha256_hex(""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
}

///|
async test "pbkdf2 sha256 hex" {
  assert_eq(
    pbkdf2_sha256_hex("password", "73616c74", 1),
    "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b",
  )
  assert_eq(
    pbkdf2_sha256_hex("password", "73616c74", 2),
    "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43",
  )
}

///|
async test "hmac sha256 base64url" {
  assert_eq(
    hmac_sha256_base64url("secret", "data"),
    "GywWt1vSqHDBFBU8zaW8_KYzFLxyL6Fg1pDeEzzLuds",
  )
  assert_eq(
    hmac_sha256_base64url("secret", "data") !=
    hmac_sha256_base64url("secret", "other"),
    true,
  )
}

///|
test "runtime clock" {
  let ms = now_ms()
  let sec = now_sec()
  assert_true(ms > 1_700_000_000_000L)
  assert_true(sec > 1_700_000_000L)
  assert_true(sec <= ms / 1000L)
}

///|
extern "js" fn make_test_sql_handle() -> SqlHandle =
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
test "sql runtime with DatabaseSync adapter" {
  let sql = make_test_sql_handle()
  sql_exec(
    sql, "CREATE TABLE items (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, qty INTEGER, score REAL, note TEXT);",
  )
  let inserted = sql_run(
    sql,
    "INSERT INTO items (name, qty, score, note) VALUES (?, ?, ?, ?)",
    [Str("cards"), Int(3), Float(1.5), Null],
  )
  assert_eq(inserted.last_row_id, 1)
  assert_eq(inserted.changes, 1)
  let rows = sql_all_json(
    sql,
    "SELECT id, name, qty, score, note FROM items WHERE qty >= ?",
    [Int(1)],
  )
  assert_eq(rows.length(), 1)
  let row = rows[0]
  assert_eq(row.get("name"), Some(Json::string("cards")))
  assert_eq(row.get("qty"), Some(Json::number(3.0)))
  assert_eq(row.get("score"), Some(Json::number(1.5)))
  assert_eq(row.get("note"), Some(Json::null()))
  let first = sql_first_json(sql, "SELECT name FROM items WHERE name = ?", [
    Str("cards"),
  ])
  assert_eq(first, Some(Map([("name", Json::string("cards"))])))
  assert_eq(
    sql_first_json(sql, "SELECT name FROM items WHERE name = ?", [Str("none")]),
    None,
  )
  let updated = sql_run(sql, "UPDATE items SET qty = ? WHERE id = ?", [
    Int64(7L),
    Int(1),
  ])
  assert_eq(updated.changes, 1)
  let updated_row = sql_first_json(sql, "SELECT qty FROM items WHERE id = 1", [])
  assert_eq(updated_row, Some(Map([("qty", Json::number(7.0))])))
}

///|
extern "js" fn test_response_status(res : ResponseHandle) -> Int32 =
  #| (res) => res.status

///|
extern "js" fn test_response_header(
  res : ResponseHandle,
  name : String,
) -> String =
  #| (res, name) => res.headers.get(name) || ''

///|
extern "js" fn test_response_set_cookies(res : ResponseHandle) -> String =
  #| (res) => res.headers.getSetCookie().join('|')

///|
extern "js" fn test_response_text(
  res : ResponseHandle,
) -> @js_async.Promise[String] =
  #| (res) => res.text()

///|
async test "response helpers" {
  let json_body : Map[String, Json] = Map([("ok", Json::boolean(true))])
  let res = json_response(201, Json::object(json_body), headers=[
    ("Set-Cookie", "a=1; Path=/"),
    ("Set-Cookie", "b=2; Path=/"),
  ])
  assert_eq(test_response_status(res), 201)
  assert_eq(
    test_response_header(res, "content-type"),
    "application/json; charset=utf-8",
  )
  assert_eq(test_response_set_cookies(res), "a=1; Path=/|b=2; Path=/")
  assert_eq(test_response_text(res).wait(), "{\"ok\":true}")

  let html = html_response(200, "<h1>Hi</h1>")
  assert_eq(
    test_response_header(html, "content-type"),
    "text/html; charset=utf-8",
  )
  assert_eq(test_response_text(html).wait(), "<h1>Hi</h1>")

  let redirect = redirect_response("https://example.com/next", status=307)
  assert_eq(test_response_status(redirect), 307)
  assert_eq(
    test_response_header(redirect, "location"),
    "https://example.com/next",
  )

  let empty = empty_response(204)
  assert_eq(test_response_status(empty), 204)
  assert_eq(test_response_text(empty).wait(), "")
}

///|
extern "js" fn make_test_ai_env(return_response : Bool) -> EnvHandle =
  #| (returnResponse) => ({
  #|   AI: {
  #|     async run(model, payload) {
  #|       return { model: model, echo: payload.q };
  #|     },
  #|     async websearch(options) {
  #|       const body = { query: options.query, limit: options.limit, gateway: options.gatewayId };
  #|       if (returnResponse) {
  #|         return new Response(JSON.stringify(body), {
  #|           status: 200,
  #|           headers: { 'content-type': 'application/json' },
  #|         });
  #|       }
  #|       return body;
  #|     },
  #|   },
  #| })

///|
async test "ai runtime helpers" {
  let env = make_test_ai_env(false)
  assert_eq(
    ai_run_json(env, "@cf/test/model", "{\"q\":\"hola\"}"),
    Ok("{\"model\":\"@cf/test/model\",\"echo\":\"hola\"}"),
  )
  let search_obj = ai_websearch_json(env, "gw-1", "moon cards", 5)
  assert_eq(
    search_obj,
    Ok("{\"query\":\"moon cards\",\"limit\":5,\"gateway\":\"gw-1\"}"),
  )
  let env_response = make_test_ai_env(true)
  let search_res = ai_websearch_json(env_response, "gw-2", "fsrs", 3)
  assert_eq(
    search_res,
    Ok("{\"query\":\"fsrs\",\"limit\":3,\"gateway\":\"gw-2\"}"),
  )
  assert_true(
    match ai_run_json(env, "@cf/test/model", "not json") {
      Err(_) => true
      Ok(_) => false
    },
  )
}
