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
  #| () => ({ AUTH_SECRET: 'test-auth-secret-0123456789' })

///|
extern "js" fn response_status(res : @worker_runtime.ResponseHandle) -> Int32 =
  #| (res) => res.status

///|
extern "js" fn response_header(
  res : @worker_runtime.ResponseHandle,
  name : String,
) -> String =
  #| (res, name) => res.headers.get(name) || ''

///|
extern "js" fn response_text(
  res : @worker_runtime.ResponseHandle,
) -> @js_async.Promise[String] =
  #| (res) => res.text()

///|
fn mk_req(
  http_method : String,
  path : String,
  body~ : String = "",
  headers~ : Map[String, String] = Map([]),
  query~ : Map[String, String] = Map([]),
) -> @worker_runtime.HttpRequest {
  {
    method_: http_method,
    url: "https://example.com" + path,
    origin: "https://example.com",
    protocol: "https:",
    pathname: path,
    search: "",
    headers,
    query,
    body,
  }
}

///|
async fn response_json(
  res : @worker_runtime.ResponseHandle,
) -> Map[String, Json] {
  let text = response_text(res).wait()
  let parsed = @json.parse(text) catch {
    _ => fail("invalid JSON response body: " + text)
  }
  match parsed {
    Object(m) => m
    _ => fail("expected JSON object response body: " + text)
  }
}

///|
fn json_obj_field(
  m : Map[String, Json],
  key : String,
) -> Map[String, Json] raise {
  match m.get(key) {
    Some(Object(obj)) => obj
    _ => fail("missing object field: " + key)
  }
}

///|
fn json_array_field(m : Map[String, Json], key : String) -> Array[Json] raise {
  match m.get(key) {
    Some(Array(arr)) => arr
    _ => fail("missing array field: " + key)
  }
}

///|
fn json_to_obj(j : Json) -> Map[String, Json] raise {
  match j {
    Object(m) => m
    _ => fail("expected JSON object")
  }
}

///|
fn cookie_pair(res : @worker_runtime.ResponseHandle) -> String raise {
  let raw = response_header(res, "set-cookie")
  let segments = raw.split(";").collect()
  if segments.length() == 0 {
    fail("missing Set-Cookie header")
  }
  segments[0].to_owned()
}

///|
async fn chat_ok(
  user_id : Int32,
  req : @types.ChatRequest,
) -> Result[Json, String] {
  @async.pause()
  let last = req.messages[req.messages.length() - 1]
  let m : Map[String, Json] = Map([])
  m.set("reply", Json::string(last.content))
  m.set("user_id", Json::number(user_id.to_double()))
  Ok(Json::object(m))
}

///|
async fn chat_fail(
  _user_id : Int32,
  _req : @types.ChatRequest,
) -> Result[Json, String] {
  @async.pause()
  Err("down")
}

///|
async fn setup_alice(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> String {
  let res = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/setup",
      body="{\"username\":\"alice\",\"password\":\"secret1\"}",
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(res), 201)
  cookie_pair(res)
}

///|
async test "public auth setup login logout and status" {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
  let env = make_test_env()

  let status0 = handle_api_request(
    mk_req("GET", "/api/auth/status"),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(status0), 200)
  let status0_body = response_json(status0)
  assert_eq(@types.json_get_bool(status0_body, "initialized"), Some(false))
  assert_eq(@types.json_get_bool(status0_body, "authenticated"), Some(false))
  assert_eq(status0_body.get("user"), Some(Json::null()))

  let unauth = handle_api_request(mk_req("GET", "/api/keys"), sql, env, chat_ok)
  assert_eq(response_status(unauth), 401)
  let unauth_body = response_json(unauth)
  assert_eq(@types.json_get_string(unauth_body, "error"), Some("Unauthorized"))

  let bad_setup = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/setup",
      body="{\"username\":\"a\",\"password\":\"123\"}",
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(bad_setup), 400)
  let bad_setup_body = response_json(bad_setup)
  assert_true(@types.json_get_string(bad_setup_body, "error") is Some(_))

  let setup = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/setup",
      body="{\"username\":\" alice \",\"password\":\"secret1\"}",
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(setup), 201)
  let set_cookie = response_header(setup, "set-cookie")
  assert_true(set_cookie.contains("HttpOnly"))
  assert_true(set_cookie.contains("SameSite=Lax"))
  let cookie = cookie_pair(setup)
  assert_true(cookie.has_prefix("mooncards_session="))
  let setup_body = response_json(setup)
  assert_eq(@types.json_get_bool(setup_body, "ok"), Some(true))
  let setup_user = json_obj_field(setup_body, "user")
  assert_eq(@types.json_get_string(setup_user, "username"), Some("alice"))
  assert_eq(@types.json_get_string(setup_user, "card_style"), Some("sans"))
  assert_eq(@types.json_get_string(setup_user, "speech_lang"), Some("es-MX"))

  let setup2 = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/setup",
      body="{\"username\":\"bob\",\"password\":\"secret2\"}",
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(setup2), 403)
  let setup2_body = response_json(setup2)
  assert_eq(
    @types.json_get_string(setup2_body, "error"),
    Some("Account already initialized. Please log in."),
  )

  let status1 = handle_api_request(
    mk_req("GET", "/api/auth/status", headers=Map([("cookie", cookie)])),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(status1), 200)
  let status1_body = response_json(status1)
  assert_eq(@types.json_get_bool(status1_body, "initialized"), Some(true))
  assert_eq(@types.json_get_bool(status1_body, "authenticated"), Some(true))
  let status1_user = json_obj_field(status1_body, "user")
  assert_eq(@types.json_get_string(status1_user, "username"), Some("alice"))

  let status_no_cookie = handle_api_request(
    mk_req("GET", "/api/auth/status"),
    sql,
    env,
    chat_ok,
  )
  let status_no_cookie_body = response_json(status_no_cookie)
  assert_eq(
    @types.json_get_bool(status_no_cookie_body, "authenticated"),
    Some(false),
  )
  assert_eq(status_no_cookie_body.get("user"), Some(Json::null()))

  let login_missing = handle_api_request(
    mk_req("POST", "/api/auth/login", body="{}"),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(login_missing), 400)
  let login_missing_body = response_json(login_missing)
  assert_eq(
    @types.json_get_string(login_missing_body, "error"),
    Some("Username is required."),
  )

  let login_bad = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/login",
      body="{\"username\":\"alice\",\"password\":\"wrong\"}",
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(login_bad), 401)
  let login_bad_body = response_json(login_bad)
  assert_eq(
    @types.json_get_string(login_bad_body, "error"),
    Some("Invalid username or password."),
  )

  let login = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/login",
      body="{\"username\":\"alice\",\"password\":\"secret1\"}",
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(login), 200)
  assert_true(cookie_pair(login).has_prefix("mooncards_session="))
  let login_body = response_json(login)
  assert_eq(@types.json_get_bool(login_body, "ok"), Some(true))
  let login_user = json_obj_field(login_body, "user")
  assert_eq(@types.json_get_string(login_user, "username"), Some("alice"))
  assert_eq(@types.json_get_string(login_user, "card_style"), Some("sans"))
  assert_eq(@types.json_get_string(login_user, "speech_lang"), Some("es-MX"))

  let logout = handle_api_request(
    mk_req("POST", "/api/auth/logout"),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(logout), 200)
  let logout_body = response_json(logout)
  assert_eq(@types.json_get_bool(logout_body, "ok"), Some(true))
  assert_true(response_header(logout, "set-cookie").contains("Max-Age=0"))

  let unknown = handle_api_request(
    mk_req("GET", "/api/does-not-exist", headers=Map([("cookie", cookie)])),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(unknown), 404)
  let unknown_body = response_json(unknown)
  assert_eq(@types.json_get_string(unknown_body, "error"), Some("Not Found"))

  let unknown_unauth = handle_api_request(
    mk_req("GET", "/api/does-not-exist"),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(unknown_unauth), 401)
}

///|
async test "profile password and api keys" {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
  let env = make_test_env()
  let cookie = setup_alice(sql, env)
  let headers = Map([("cookie", cookie)])

  let profile = handle_api_request(
    mk_req(
      "PATCH",
      "/api/profile",
      body="{\"card_style\":\"serif\",\"speech_lang\":\"en\"}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(profile), 200)
  let profile_body = response_json(profile)
  let profile_user = json_obj_field(profile_body, "user")
  assert_eq(@types.json_get_string(profile_user, "username"), Some("alice"))
  assert_eq(@types.json_get_string(profile_user, "card_style"), Some("serif"))
  assert_eq(@types.json_get_string(profile_user, "speech_lang"), Some("en"))

  let status_after_profile = handle_api_request(
    mk_req("GET", "/api/auth/status", headers~),
    sql,
    env,
    chat_ok,
  )
  let status_after_profile_body = response_json(status_after_profile)
  let status_user = json_obj_field(status_after_profile_body, "user")
  assert_eq(@types.json_get_string(status_user, "card_style"), Some("serif"))
  assert_eq(@types.json_get_string(status_user, "speech_lang"), Some("en"))

  let bad_profile = handle_api_request(
    mk_req("PATCH", "/api/profile", body="{", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(bad_profile), 400)
  let bad_profile_body = response_json(bad_profile)
  assert_eq(
    @types.json_get_string(bad_profile_body, "error"),
    Some("Invalid JSON"),
  )

  let null_profile = handle_api_request(
    mk_req("PATCH", "/api/profile", body="null", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(null_profile), 400)

  let short_pw = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/password",
      body="{\"current_password\":\"secret1\",\"new_password\":\"123\"}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(short_pw), 400)
  let short_pw_body = response_json(short_pw)
  assert_eq(
    @types.json_get_string(short_pw_body, "error"),
    Some("New password must be at least 6 characters."),
  )

  let wrong_pw = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/password",
      body="{\"current_password\":\"wrongpw\",\"new_password\":\"newsecret\"}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(wrong_pw), 401)
  let wrong_pw_body = response_json(wrong_pw)
  assert_eq(
    @types.json_get_string(wrong_pw_body, "error"),
    Some("Current password is incorrect."),
  )

  let change_pw = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/password",
      body="{\"current_password\":\"secret1\",\"new_password\":\"newsecret\"}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(change_pw), 200)
  let change_pw_body = response_json(change_pw)
  assert_eq(@types.json_get_bool(change_pw_body, "ok"), Some(true))

  let login_old = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/login",
      body="{\"username\":\"alice\",\"password\":\"secret1\"}",
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(login_old), 401)
  let login_new = handle_api_request(
    mk_req(
      "POST",
      "/api/auth/login",
      body="{\"username\":\"alice\",\"password\":\"newsecret\"}",
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(login_new), 200)

  let keys_empty = handle_api_request(
    mk_req("GET", "/api/keys", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(keys_empty), 200)
  let keys_empty_body = response_json(keys_empty)
  assert_eq(json_array_field(keys_empty_body, "keys").length(), 0)

  let key_default = handle_api_request(
    mk_req("POST", "/api/keys", body="", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(key_default), 201)
  let key_default_body = response_json(key_default)
  let api_key_default = @types.json_get_string(key_default_body, "api_key").unwrap()
  assert_true(api_key_default.has_prefix("mc_"))
  let key_default_obj = json_obj_field(key_default_body, "key")
  assert_eq(@types.json_get_string(key_default_obj, "name"), Some("MCP Agent"))
  assert_eq(key_default_obj.get("last_used_at"), Some(Json::null()))
  assert_true(@types.json_get_int(key_default_obj, "id").unwrap() > 0)
  let lookup_default = @types.json_get_string(key_default_obj, "lookup").unwrap()
  assert_eq(lookup_default.length(), 16)
  assert_true(@types.json_get_string(key_default_obj, "created_at") is Some(_))

  let key_named = handle_api_request(
    mk_req("POST", "/api/keys", body="{\"name\":\"  CLI  \"}", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(key_named), 201)
  let key_named_body = response_json(key_named)
  let key_named_obj = json_obj_field(key_named_body, "key")
  assert_eq(@types.json_get_string(key_named_obj, "name"), Some("CLI"))
  let named_id = @types.json_get_int(key_named_obj, "id").unwrap()

  let keys_list = handle_api_request(
    mk_req("GET", "/api/keys", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(keys_list), 200)
  let keys_list_body = response_json(keys_list)
  assert_eq(json_array_field(keys_list_body, "keys").length(), 2)

  let bearer_keys = handle_api_request(
    mk_req(
      "GET",
      "/api/keys",
      headers=Map([("authorization", "Bearer " + api_key_default)]),
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(bearer_keys), 200)
  let bearer_keys_body = response_json(bearer_keys)
  let bearer_keys_arr = json_array_field(bearer_keys_body, "keys")
  assert_eq(bearer_keys_arr.length(), 2)
  let mut saw_used = false
  for item in bearer_keys_arr {
    let key_obj = json_to_obj(item)
    if key_obj.get("last_used_at") is Some(String(_)) {
      saw_used = true
    }
  }
  assert_true(saw_used)

  let bad_delete = handle_api_request(
    mk_req("DELETE", "/api/keys/not-a-number", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(bad_delete), 400)
  let bad_delete_body = response_json(bad_delete)
  assert_eq(
    @types.json_get_string(bad_delete_body, "error"),
    Some("Invalid key id"),
  )

  let delete_key = handle_api_request(
    mk_req("DELETE", "/api/keys/\{named_id}", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(delete_key), 200)
  let delete_key_body = response_json(delete_key)
  assert_eq(@types.json_get_bool(delete_key_body, "ok"), Some(true))

  let keys_after = handle_api_request(
    mk_req("GET", "/api/keys", headers~),
    sql,
    env,
    chat_ok,
  )
  let keys_after_body = response_json(keys_after)
  assert_eq(json_array_field(keys_after_body, "keys").length(), 1)
}

///|
async test "chat endpoint validation handler and cache header" {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
  let env = make_test_env()
  let cookie = setup_alice(sql, env)
  let headers = Map([("cookie", cookie)])

  let bad = handle_api_request(
    mk_req("POST", "/api/chat", body="{}", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(bad), 400)
  assert_eq(response_header(bad, "cache-control"), "no-store")
  let bad_body = response_json(bad)
  assert_eq(
    @types.json_get_string(bad_body, "error"),
    Some("Send a valid card and a user message."),
  )

  let valid_body = "{\"messages\":[{\"role\":\"user\",\"content\":\"hola\"}]}"
  let ok = handle_api_request(
    mk_req("POST", "/api/chat", body=valid_body, headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(ok), 200)
  assert_eq(response_header(ok, "cache-control"), "no-store")
  let ok_body = response_json(ok)
  assert_eq(@types.json_get_string(ok_body, "reply"), Some("hola"))
  assert_eq(@types.json_get_int(ok_body, "user_id"), Some(1))

  let failed = handle_api_request(
    mk_req("POST", "/api/chat", body=valid_body, headers~),
    sql,
    env,
    chat_fail,
  )
  assert_eq(response_status(failed), 502)
  assert_eq(response_header(failed, "cache-control"), "no-store")
  let failed_body = response_json(failed)
  assert_eq(
    @types.json_get_string(failed_body, "error"),
    Some("AI is unavailable right now. Please try again."),
  )
}

///|
async test "sync stats and starter deck" {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
  let env = make_test_env()
  let cookie = setup_alice(sql, env)
  let headers = Map([("cookie", cookie)])

  let sync_get = handle_api_request(
    mk_req("GET", "/api/sync", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(sync_get), 200)
  let sync_get_body = response_json(sync_get)
  assert_eq(@types.json_get_int(sync_get_body, "applied_reviews"), Some(0))
  assert_eq(@types.json_get_int(sync_get_body, "applied_mutations"), Some(0))
  assert_eq(json_array_field(sync_get_body, "cards").length(), 0)
  let sync_user = json_obj_field(sync_get_body, "user")
  assert_eq(@types.json_get_string(sync_user, "username"), Some("alice"))
  assert_eq(@types.json_get_string(sync_user, "card_style"), Some("sans"))
  assert_eq(@types.json_get_string(sync_user, "speech_lang"), Some("es-MX"))

  let sync_bad = handle_api_request(
    mk_req("POST", "/api/sync", body="{\"mutations\":\"nope\"}", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(sync_bad), 400)
  let sync_bad_body = response_json(sync_bad)
  assert_eq(
    @types.json_get_string(sync_bad_body, "error"),
    Some("Invalid sync payload or card context."),
  )

  let sync_payload = "{\"mutations\":[{\"id\":\"m1\",\"type\":\"create\",\"card_uuid\":\"sync-1\",\"front\":\"Hola\",\"back\":\"Hello\",\"tags\":[\"spanish\"],\"timestamp\":\"2026-01-01T00:00:00.000Z\"}]}"
  let sync_post = handle_api_request(
    mk_req("POST", "/api/sync", body=sync_payload, headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(sync_post), 200)
  let sync_post_body = response_json(sync_post)
  assert_eq(@types.json_get_int(sync_post_body, "applied_mutations"), Some(1))
  let sync_cards = json_array_field(sync_post_body, "cards")
  assert_eq(sync_cards.length(), 1)
  let sync_card = json_to_obj(sync_cards[0])
  assert_eq(@types.json_get_string(sync_card, "uuid"), Some("sync-1"))
  assert_eq(@types.json_get_string(sync_card, "front"), Some("Hola"))

  let starter1 = handle_api_request(
    mk_req("POST", "/api/starter-deck", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(starter1), 200)
  let starter1_body = response_json(starter1)
  assert_eq(@types.json_get_int(starter1_body, "created_count"), Some(20))
  assert_eq(@types.json_get_int(starter1_body, "skipped_count"), Some(0))

  let starter2 = handle_api_request(
    mk_req("POST", "/api/starter-deck", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(starter2), 200)
  let starter2_body = response_json(starter2)
  assert_eq(@types.json_get_int(starter2_body, "created_count"), Some(0))
  assert_eq(@types.json_get_int(starter2_body, "skipped_count"), Some(20))

  let stats = handle_api_request(
    mk_req("GET", "/api/stats", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(stats), 200)
  let stats_body = response_json(stats)
  assert_eq(@types.json_get_int(stats_body, "total_cards"), Some(21))
  assert_eq(@types.json_get_int(stats_body, "new_cards"), Some(21))
  assert_true(json_array_field(stats_body, "tags").length() > 0)
}

///|
async test "v1 cards REST CRUD tags and markdown" {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
  let env = make_test_env()
  let cookie = setup_alice(sql, env)
  let headers = Map([("cookie", cookie)])

  let create_bad = handle_api_request(
    mk_req("POST", "/api/v1/cards.json", body="{\"front\":\"only\"}", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(create_bad), 400)
  let create_bad_body = response_json(create_bad)
  assert_eq(
    @types.json_get_string(create_bad_body, "error"),
    Some("Invalid card. Both front and back are required."),
  )

  let create1 = handle_api_request(
    mk_req(
      "POST",
      "/api/v1/cards.json",
      body="{\"uuid\":\"card-1\",\"front\":\"Hola\",\"back\":\"Hello\",\"context\":\"greeting\",\"tags\":[\"spanish\",\"greetings\"],\"flagged\":true}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(create1), 201)
  let create1_body = response_json(create1)
  let card1_obj = json_obj_field(create1_body, "card")
  assert_eq(@types.json_get_string(card1_obj, "uuid"), Some("card-1"))
  assert_eq(@types.json_get_string(card1_obj, "front"), Some("Hola"))
  assert_eq(@types.json_get_string(card1_obj, "context"), Some("greeting"))
  assert_eq(@types.json_get_bool(card1_obj, "flagged"), Some(true))
  let card1_tags = json_array_field(card1_obj, "tags")
  assert_eq(card1_tags.length(), 2)
  assert_true(card1_tags.contains(Json::string("greetings")))
  assert_true(card1_tags.contains(Json::string("spanish")))

  let create2 = handle_api_request(
    mk_req(
      "POST",
      "/api/v1/cards.json",
      body="{\"uuid\":\"card-2\",\"front\":\"Adios\",\"back\":\"Goodbye\",\"tags\":\"spanish,travel\"}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(create2), 201)
  let create2_body = response_json(create2)
  let card2_obj = json_obj_field(create2_body, "card")
  let card2_tags = json_array_field(card2_obj, "tags")
  assert_eq(card2_tags.length(), 2)
  assert_true(card2_tags.contains(Json::string("spanish")))
  assert_true(card2_tags.contains(Json::string("travel")))

  let list_all = handle_api_request(
    mk_req("GET", "/api/v1/cards.json", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(list_all), 200)
  let list_all_body = response_json(list_all)
  assert_eq(@types.json_get_int(list_all_body, "total"), Some(2))
  assert_eq(@types.json_get_int(list_all_body, "page"), Some(1))
  assert_eq(@types.json_get_int(list_all_body, "per_page"), Some(50))
  assert_eq(json_array_field(list_all_body, "cards").length(), 2)

  let list_search = handle_api_request(
    mk_req(
      "GET",
      "/api/v1/cards.json",
      headers~,
      query=Map([("search", "hola")]),
    ),
    sql,
    env,
    chat_ok,
  )
  let list_search_body = response_json(list_search)
  assert_eq(@types.json_get_int(list_search_body, "total"), Some(1))
  let list_search_cards = json_array_field(list_search_body, "cards")
  assert_eq(
    @types.json_get_string(json_to_obj(list_search_cards[0]), "uuid"),
    Some("card-1"),
  )

  let list_tags = handle_api_request(
    mk_req(
      "GET",
      "/api/v1/cards.json",
      headers~,
      query=Map([("tags", "travel")]),
    ),
    sql,
    env,
    chat_ok,
  )
  let list_tags_body = response_json(list_tags)
  assert_eq(@types.json_get_int(list_tags_body, "total"), Some(1))
  let list_tags_cards = json_array_field(list_tags_body, "cards")
  assert_eq(
    @types.json_get_string(json_to_obj(list_tags_cards[0]), "uuid"),
    Some("card-2"),
  )

  let list_flagged = handle_api_request(
    mk_req(
      "GET",
      "/api/v1/cards.json",
      headers~,
      query=Map([("flagged", "true")]),
    ),
    sql,
    env,
    chat_ok,
  )
  let list_flagged_body = response_json(list_flagged)
  assert_eq(@types.json_get_int(list_flagged_body, "total"), Some(1))

  let list_paged = handle_api_request(
    mk_req(
      "GET",
      "/api/v1/cards.json",
      headers~,
      query=Map([("page", "2"), ("per_page", "1")]),
    ),
    sql,
    env,
    chat_ok,
  )
  let list_paged_body = response_json(list_paged)
  assert_eq(@types.json_get_int(list_paged_body, "page"), Some(2))
  assert_eq(@types.json_get_int(list_paged_body, "per_page"), Some(1))
  assert_eq(json_array_field(list_paged_body, "cards").length(), 1)

  let list_defaults = handle_api_request(
    mk_req(
      "GET",
      "/api/v1/cards.json",
      headers~,
      query=Map([("page", "bad"), ("per_page", "0")]),
    ),
    sql,
    env,
    chat_ok,
  )
  let list_defaults_body = response_json(list_defaults)
  assert_eq(@types.json_get_int(list_defaults_body, "page"), Some(1))
  assert_eq(@types.json_get_int(list_defaults_body, "per_page"), Some(50))

  let get_json = handle_api_request(
    mk_req("GET", "/api/v1/cards/card-1.json", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(get_json), 200)
  let get_json_body = response_json(get_json)
  let get_json_card = json_obj_field(get_json_body, "card")
  assert_eq(@types.json_get_string(get_json_card, "uuid"), Some("card-1"))

  let get_md = handle_api_request(
    mk_req("GET", "/api/v1/cards/card-1.md", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(get_md), 200)
  assert_eq(
    response_header(get_md, "content-type"),
    "text/markdown; charset=utf-8",
  )
  let md_text = response_text(get_md).wait()
  assert_true(md_text.contains("uuid: card-1"))
  assert_true(md_text.contains("Hola"))
  assert_true(md_text.contains("Hello"))

  let get_missing = handle_api_request(
    mk_req("GET", "/api/v1/cards/missing.json", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(get_missing), 404)
  let get_missing_body = response_json(get_missing)
  assert_eq(
    @types.json_get_string(get_missing_body, "error"),
    Some("Card not found"),
  )

  let patch1 = handle_api_request(
    mk_req(
      "PATCH",
      "/api/v1/cards/card-1.json",
      body="{\"front\":\"Hola!\",\"context\":null,\"tags\":[\"new\"]}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(patch1), 200)
  let patch1_body = response_json(patch1)
  let patch1_card = json_obj_field(patch1_body, "card")
  assert_eq(@types.json_get_string(patch1_card, "front"), Some("Hola!"))
  assert_eq(@types.json_get_string(patch1_card, "back"), Some("Hello"))
  assert_eq(patch1_card.get("context"), Some(Json::null()))
  assert_eq(@types.json_get_bool(patch1_card, "flagged"), Some(true))
  let patch1_tags = json_array_field(patch1_card, "tags")
  assert_eq(patch1_tags.length(), 1)
  assert_eq(patch1_tags[0], Json::string("new"))

  let patch_body_uuid = handle_api_request(
    mk_req(
      "PATCH",
      "/api/v1/cards.json",
      body="{\"uuid\":\"card-2\",\"flagged\":true}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(patch_body_uuid), 200)
  let patch_body_uuid_body = response_json(patch_body_uuid)
  let patch_body_uuid_card = json_obj_field(patch_body_uuid_body, "card")
  assert_eq(@types.json_get_bool(patch_body_uuid_card, "flagged"), Some(true))

  let patch_no_uuid = handle_api_request(
    mk_req(
      "PATCH",
      "/api/v1/cards.json",
      body="{\"front\":\"No uuid\"}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(patch_no_uuid), 400)
  let patch_no_uuid_body = response_json(patch_no_uuid)
  assert_eq(
    @types.json_get_string(patch_no_uuid_body, "error"),
    Some("Card UUID is required."),
  )

  let patch_missing = handle_api_request(
    mk_req(
      "PATCH",
      "/api/v1/cards/missing.json",
      body="{\"front\":\"Nope\"}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(patch_missing), 404)

  let patch_invalid = handle_api_request(
    mk_req("PATCH", "/api/v1/cards/card-1.json", body="{", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(patch_invalid), 400)
  let patch_invalid_body = response_json(patch_invalid)
  assert_eq(
    @types.json_get_string(patch_invalid_body, "error"),
    Some("Invalid card update."),
  )

  let tags_res = handle_api_request(
    mk_req("GET", "/api/v1/tags.json", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(tags_res), 200)
  let tags_body = response_json(tags_res)
  let tags_arr = json_array_field(tags_body, "tags")
  assert_true(tags_arr.length() >= 3)
  assert_true(tags_arr.contains(Json::string("new")))
  assert_true(tags_arr.contains(Json::string("spanish")))
  let summaries = json_array_field(tags_body, "summaries")
  assert_eq(summaries.length(), tags_arr.length())
  let mut saw_new_summary = false
  for item in summaries {
    let summary = json_to_obj(item)
    if @types.json_get_string(summary, "name") == Some("new") {
      saw_new_summary = true
      assert_eq(@types.json_get_int(summary, "total"), Some(1))
    }
  }
  assert_true(saw_new_summary)

  let delete1 = handle_api_request(
    mk_req("DELETE", "/api/v1/cards/card-1.json", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(delete1), 200)
  let delete1_body = response_json(delete1)
  assert_eq(@types.json_get_bool(delete1_body, "ok"), Some(true))

  let get_deleted = handle_api_request(
    mk_req("GET", "/api/v1/cards/card-1.json", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(get_deleted), 404)

  let delete_again = handle_api_request(
    mk_req("DELETE", "/api/v1/cards/card-1.json", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(delete_again), 404)
}

///|
async test "v1 review due and post review outcomes" {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
  let env = make_test_env()
  let cookie = setup_alice(sql, env)
  let headers = Map([("cookie", cookie)])

  let create1 = handle_api_request(
    mk_req(
      "POST",
      "/api/v1/cards.json",
      body="{\"uuid\":\"card-1\",\"front\":\"Hola\",\"back\":\"Hello\",\"tags\":[\"spanish\"]}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(create1), 201)
  let create2 = handle_api_request(
    mk_req(
      "POST",
      "/api/v1/cards.json",
      body="{\"uuid\":\"card-2\",\"front\":\"Adios\",\"back\":\"Goodbye\",\"tags\":[\"travel\"]}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(create2), 201)

  let due_all = handle_api_request(
    mk_req("GET", "/api/v1/review/due.json", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(due_all), 200)
  let due_all_body = response_json(due_all)
  assert_eq(@types.json_get_int(due_all_body, "new_total"), Some(2))
  assert_eq(@types.json_get_int(due_all_body, "due_total"), Some(0))
  assert_eq(json_array_field(due_all_body, "cards").length(), 2)

  let due_limit = handle_api_request(
    mk_req(
      "GET",
      "/api/v1/review/due.json",
      headers~,
      query=Map([("limit", "1")]),
    ),
    sql,
    env,
    chat_ok,
  )
  let due_limit_body = response_json(due_limit)
  assert_eq(json_array_field(due_limit_body, "cards").length(), 1)

  let due_tag = handle_api_request(
    mk_req(
      "GET",
      "/api/v1/review/due.json",
      headers~,
      query=Map([("tags", "travel")]),
    ),
    sql,
    env,
    chat_ok,
  )
  let due_tag_body = response_json(due_tag)
  assert_eq(@types.json_get_int(due_tag_body, "new_total"), Some(1))
  let due_tag_cards = json_array_field(due_tag_body, "cards")
  assert_eq(due_tag_cards.length(), 1)
  assert_eq(
    @types.json_get_string(json_to_obj(due_tag_cards[0]), "uuid"),
    Some("card-2"),
  )

  let due_no_new = handle_api_request(
    mk_req(
      "GET",
      "/api/v1/review/due.json",
      headers~,
      query=Map([("include_new", "false")]),
    ),
    sql,
    env,
    chat_ok,
  )
  let due_no_new_body = response_json(due_no_new)
  assert_eq(@types.json_get_int(due_no_new_body, "new_total"), Some(0))
  assert_eq(json_array_field(due_no_new_body, "cards").length(), 0)

  let review_missing_rating = handle_api_request(
    mk_req("POST", "/api/v1/review/card-1.json", body="{}", headers~),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(review_missing_rating), 400)
  let review_missing_rating_body = response_json(review_missing_rating)
  assert_eq(
    @types.json_get_string(review_missing_rating_body, "error"),
    Some("rating is required (Again, Hard, Good, Easy)"),
  )

  let review_missing_card = handle_api_request(
    mk_req(
      "POST",
      "/api/v1/review/missing.json",
      body="{\"rating\":\"Good\"}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(review_missing_card), 404)
  let review_missing_card_body = response_json(review_missing_card)
  assert_eq(
    @types.json_get_string(review_missing_card_body, "error"),
    Some("Card not found"),
  )

  let review_invalid_rating = handle_api_request(
    mk_req(
      "POST",
      "/api/v1/review/card-1.json",
      body="{\"rating\":\"bogus\"}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(review_invalid_rating), 400)
  let review_invalid_rating_body = response_json(review_invalid_rating)
  assert_eq(
    @types.json_get_string(review_invalid_rating_body, "error"),
    Some("Invalid rating"),
  )

  let now = @worker_runtime.now_ms()
  let t1 = @types.format_iso8601_ms(now - 10_000L)
  let t0 = @types.format_iso8601_ms(now - 20_000L)
  let applied_body_str = "{\"rating\":\"Good\",\"reviewed_at\":\"" +
    t1 +
    "\",\"mode\":\"choice\",\"client_review_id\":\"rev-1\"}"
  let applied = handle_api_request(
    mk_req(
      "POST",
      "/api/v1/review/card-1.json",
      body=applied_body_str,
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(applied), 200)
  let applied_body = response_json(applied)
  assert_eq(@types.json_get_string(applied_body, "status"), Some("applied"))
  let applied_card = json_obj_field(applied_body, "card")
  assert_eq(@types.json_get_int(applied_card, "times_reviewed"), Some(1))
  assert_eq(@types.json_get_string(applied_card, "last_rating"), Some("Good"))

  let duplicate = handle_api_request(
    mk_req(
      "POST",
      "/api/v1/review/card-1.json",
      body=applied_body_str,
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(duplicate), 200)
  let duplicate_body = response_json(duplicate)
  assert_eq(@types.json_get_string(duplicate_body, "status"), Some("duplicate"))
  let duplicate_card = json_obj_field(duplicate_body, "card")
  assert_eq(@types.json_get_int(duplicate_card, "times_reviewed"), Some(1))

  let stale = handle_api_request(
    mk_req(
      "POST",
      "/api/v1/review/card-1.json",
      body="{\"rating\":\"Easy\",\"reviewed_at\":\"" + t0 + "\"}",
      headers~,
    ),
    sql,
    env,
    chat_ok,
  )
  assert_eq(response_status(stale), 409)
  let stale_body = response_json(stale)
  assert_eq(
    @types.json_get_string(stale_body, "error"),
    Some("Stale review timestamp"),
  )
  let stale_card = json_obj_field(stale_body, "card")
  assert_eq(@types.json_get_int(stale_card, "times_reviewed"), Some(1))

  let due_after = handle_api_request(
    mk_req("GET", "/api/v1/review/due.json", headers~),
    sql,
    env,
    chat_ok,
  )
  let due_after_body = response_json(due_after)
  assert_eq(@types.json_get_int(due_after_body, "new_total"), Some(1))
  assert_eq(json_array_field(due_after_body, "cards").length(), 1)
}
