///|
fn json_object(pairs : Array[(String, Json)]) -> Json {
  let m : Map[String, Json] = Map([])
  for pair in pairs {
    let (key, value) = pair
    m.set(key, value)
  }
  Json::object(m)
}

///|
fn error_response(
  status : Int32,
  message : String,
) -> @worker_runtime.ResponseHandle {
  @worker_runtime.json_response(
    status,
    json_object([("error", Json::string(message))]),
  )
}

///|
fn error_response_with_headers(
  status : Int32,
  message : String,
  headers : Array[(String, String)],
) -> @worker_runtime.ResponseHandle {
  @worker_runtime.json_response(
    status,
    json_object([("error", Json::string(message))]),
    headers~,
  )
}

///|
fn ok_response() -> @worker_runtime.ResponseHandle {
  @worker_runtime.json_response(200, json_object([("ok", Json::boolean(true))]))
}

///|
fn parse_json_or_null(raw : String) -> Json {
  let parsed = @json.parse(raw) catch { _ => return Json::null() }
  parsed
}

///|
fn is_falsy_json(j : Json) -> Bool {
  match j {
    Null | False => true
    Number(n, ..) => n == 0.0
    String(s) => s.length() == 0
    _ => false
  }
}

///|
fn body_string(j : Json, key : String) -> String {
  match j {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => s
        _ => ""
      }
    _ => ""
  }
}

///|
fn body_opt_string(j : Json, key : String) -> String? {
  match j {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => Some(s)
        _ => None
      }
    _ => None
  }
}

///|
fn split_csv_nonempty(raw : String) -> Array[String] {
  let out : Array[String] = []
  for part in raw.split(",") {
    let s = part.to_owned()
    if s.length() > 0 {
      out.push(s)
    }
  }
  out
}

///|
fn int_query(value : String?, fallback : Int32) -> Int32 {
  match value {
    None => fallback
    Some(raw) => {
      let trimmed = raw.trim().to_owned()
      if trimmed.length() == 0 {
        return fallback
      }
      let parsed = @string.parse_int(trimmed) catch {
        _ => {
          let d = @string.parse_double(trimmed) catch { _ => return fallback }
          if d == 0.0 {
            return fallback
          } else {
            return d.to_int()
          }
        }
      }
      if parsed == 0 {
        fallback
      } else {
        parsed
      }
    }
  }
}

///|
fn parse_int_strict(raw : String) -> Int32? {
  let trimmed = raw.trim().to_owned()
  if trimmed.length() == 0 {
    return None
  }
  let parsed = @string.parse_int(trimmed) catch { _ => return None }
  Some(parsed)
}

///|
fn path_param(path : String, prefix : String) -> String? {
  if !path.has_prefix(prefix) {
    return None
  }
  let rest = path[prefix.length():].to_owned()
  if rest.length() == 0 || rest.contains("/") {
    return None
  }
  Some(rest)
}

///|
fn strip_json_ext(param : String) -> String {
  if param.has_suffix(".json") {
    param[:param.length() - 5].to_owned()
  } else {
    param
  }
}

///|
fn strip_card_ext(param : String) -> String {
  if param.has_suffix(".json") {
    param[:param.length() - 5].to_owned()
  } else if param.has_suffix(".md") {
    param[:param.length() - 3].to_owned()
  } else {
    param
  }
}

///|
fn count_users(sql : @worker_runtime.SqlHandle) -> Int32 {
  let row = @worker_runtime.sql_first_json(
    sql,
    "SELECT COUNT(*) as cnt FROM users",
    [],
  )
  match row {
    Some(r) => @types.json_get_int(r, "cnt").unwrap_or(0)
    None => 0
  }
}

///|
fn user_profile_json(
  username : String,
  card_style : String,
  speech_lang : String,
) -> Json {
  json_object([
    ("username", Json::string(username)),
    ("card_style", Json::string(card_style)),
    ("speech_lang", Json::string(speech_lang)),
  ])
}

///|
async fn auth_status_response(
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> @worker_runtime.ResponseHandle {
  let count = count_users(sql)
  let initialized = count > 0
  let user = if initialized {
    @worker_auth.authenticate_request(sql, env, req)
  } else {
    None
  }
  let user_json = match user {
    Some(u) =>
      user_profile_json(u.username, u.card_style.to_wire(), u.speech_lang)
    None => Json::null()
  }
  @worker_runtime.json_response(
    200,
    json_object([
      ("initialized", Json::boolean(initialized)),
      ("authenticated", Json::boolean(user is Some(_))),
      ("user", user_json),
    ]),
  )
}

///|
async fn auth_setup_response(
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> @worker_runtime.ResponseHandle {
  if count_users(sql) > 0 {
    return error_response(403, "Account already initialized. Please log in.")
  }
  let body = parse_json_or_null(req.body)
  let username = body_string(body, "username")
  let password = body_string(body, "password")
  let (clean_username, clean_password) = match
    @worker_logic.validate_auth_credentials(username, password, true) {
    Ok(v) => v
    Err(e) => return error_response(400, e)
  }
  let password_hash = @worker_auth.hash_password(clean_password)
  let now = @types.format_iso8601_ms(@worker_runtime.now_ms())
  let res = @worker_runtime.sql_run(
    sql,
    "INSERT INTO users (username, password_hash, card_style, speech_lang, created_at, last_login)\n" +
    "VALUES (?, ?, 'sans', 'es-MX', ?, ?)",
    [
      @worker_runtime.Str(clean_username),
      @worker_runtime.Str(password_hash),
      @worker_runtime.Str(now),
      @worker_runtime.Str(now),
    ],
  )
  let token = @worker_auth.create_session_token(sql, env, res.last_row_id)
  let cookie = @worker_auth.build_session_cookie_header(req, token)
  let response_body = json_object([
    ("ok", Json::boolean(true)),
    ("user", user_profile_json(clean_username, "sans", "es-MX")),
  ])
  @worker_runtime.json_response(201, response_body, headers=[cookie])
}

///|
async fn auth_login_response(
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> @worker_runtime.ResponseHandle {
  let body = parse_json_or_null(req.body)
  let username = body_string(body, "username")
  let password = body_string(body, "password")
  let (clean_username, clean_password) = match
    @worker_logic.validate_auth_credentials(username, password, false) {
    Ok(v) => v
    Err(e) => return error_response(400, e)
  }
  let row = @worker_runtime.sql_first_json(
    sql,
    "SELECT id, username, password_hash, card_style, speech_lang FROM users WHERE username = ?",
    [@worker_runtime.Str(clean_username)],
  )
  let user_id = match row {
    None => return error_response(401, "Invalid username or password.")
    Some(r) => {
      let stored_hash = @types.json_get_string(r, "password_hash").unwrap_or("")
      if !@worker_auth.verify_password(clean_password, stored_hash) {
        return error_response(401, "Invalid username or password.")
      }
      @types.json_get_int(r, "id").unwrap_or(0)
    }
  }
  let r = row.unwrap()
  let login_username = @types.json_get_string(r, "username").unwrap_or(
    clean_username,
  )
  let card_style = @types.json_get_string(r, "card_style").unwrap_or("sans")
  let speech_lang = @types.json_get_string(r, "speech_lang").unwrap_or("es-MX")
  let now = @types.format_iso8601_ms(@worker_runtime.now_ms())
  let _ = @worker_runtime.sql_run(
    sql,
    "UPDATE users SET last_login = ? WHERE id = ?",
    [@worker_runtime.Str(now), @worker_runtime.Int(user_id)],
  )
  let token = @worker_auth.create_session_token(sql, env, user_id)
  let cookie = @worker_auth.build_session_cookie_header(req, token)
  let response_body = json_object([
    ("ok", Json::boolean(true)),
    ("user", user_profile_json(login_username, card_style, speech_lang)),
  ])
  @worker_runtime.json_response(200, response_body, headers=[cookie])
}

///|
fn auth_logout_response(
  req : @worker_runtime.HttpRequest,
) -> @worker_runtime.ResponseHandle {
  let cookie = @worker_auth.build_clear_cookie_header(
    is_https=req.protocol == "https:",
  )
  @worker_runtime.json_response(
    200,
    json_object([("ok", Json::boolean(true))]),
    headers=[cookie],
  )
}

///|
async fn chat_response(
  user : @worker_auth.AuthUser,
  req : @worker_runtime.HttpRequest,
  chat_handler : async (Int32, @types.ChatRequest) -> Result[Json, String],
) -> @worker_runtime.ResponseHandle {
  let no_store = [("Cache-Control", "no-store")]
  let body = parse_json_or_null(req.body)
  let chat_req = match @worker_logic.parse_chat_request_json(body) {
    Ok(v) => v
    Err(e) => return error_response_with_headers(400, e, no_store)
  }
  match chat_handler(user.id, chat_req) {
    Ok(json) => @worker_runtime.json_response(200, json, headers=no_store)
    Err(_) =>
      error_response_with_headers(
        502, "AI is unavailable right now. Please try again.", no_store,
      )
  }
}

///|
fn list_keys_response(
  user : @worker_auth.AuthUser,
  sql : @worker_runtime.SqlHandle,
) -> @worker_runtime.ResponseHandle {
  let keys = @worker_db.list_api_keys(sql, user.id)
  let arr = keys.map(fn(k) { k.to_wire_json() })
  @worker_runtime.json_response(200, json_object([("keys", Json::array(arr))]))
}

///|
async fn create_key_response(
  user : @worker_auth.AuthUser,
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
) -> @worker_runtime.ResponseHandle {
  let parsed = parse_json_or_null(req.body)
  let raw_name = match parsed {
    Object(m) =>
      match m.get("name") {
        Some(String(s)) => if s.length() > 0 { s } else { "MCP Agent" }
        _ => "MCP Agent"
      }
    _ => "MCP Agent"
  }
  let trimmed = raw_name.trim().to_owned()
  let name = if trimmed.length() > 80 {
    trimmed[:80].to_owned()
  } else {
    trimmed
  }
  let minted = @worker_auth.mint_api_key(sql, user.id, name)
  let key_json = json_object([
    ("id", Json::number(minted.id.to_double())),
    ("name", Json::string(name)),
    ("lookup", Json::string(minted.lookup)),
    ("created_at", Json::string(minted.created_at)),
    ("last_used_at", Json::null()),
  ])
  let response_body = json_object([
    ("api_key", Json::string(minted.plaintext)),
    ("key", key_json),
  ])
  @worker_runtime.json_response(201, response_body)
}

///|
fn sync_response_for(
  user : @worker_auth.AuthUser,
  sql : @worker_runtime.SqlHandle,
  payload : @types.SyncRequest,
) -> @worker_runtime.ResponseHandle {
  let result = @worker_db.process_sync(sql, user.id, user.to_profile(), payload)
  @worker_runtime.json_response(200, @worker_db.sync_response_to_json(result))
}

///|
fn starter_deck_response(
  user : @worker_auth.AuthUser,
  sql : @worker_runtime.SqlHandle,
) -> @worker_runtime.ResponseHandle {
  let inputs : Array[@worker_logic.ValidatedCardCreate] = []
  for item in @starter.mexico_starter_cards() {
    inputs.push({
      uuid: None,
      front: item.front,
      back: item.back,
      context: @types.Omit,
      tags: @types.normalize_tags(item.tags),
      flagged: false,
    })
  }
  let result = @worker_db.bulk_create_cards(
    sql,
    user.id,
    inputs,
    skip_duplicates=true,
  )
  @worker_runtime.json_response(
    200,
    json_object([
      ("created_count", Json::number(result.created.length().to_double())),
      ("skipped_count", Json::number(result.skipped.to_double())),
    ]),
  )
}

///|
fn cards_create_response(
  user : @worker_auth.AuthUser,
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
) -> @worker_runtime.ResponseHandle {
  let body = parse_json_or_null(req.body)
  let parsed = match @worker_logic.parse_card_create_json(body) {
    Ok(v) => v
    Err(e) => return error_response(400, e)
  }
  let card_json = match @worker_db.create_card(sql, user.id, parsed) {
    Some(card) => card.to_wire_json()
    None => Json::null()
  }
  @worker_runtime.json_response(201, json_object([("card", card_json)]))
}

///|
fn cards_list_response(
  user : @worker_auth.AuthUser,
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
) -> @worker_runtime.ResponseHandle {
  let search = match req.query_param("search") {
    Some(s) => if s.length() > 0 { Some(s) } else { None }
    None => None
  }
  let tags = match req.query_param("tags") {
    Some(raw) => if raw.length() > 0 { split_csv_nonempty(raw) } else { [] }
    None => []
  }
  let flagged : Bool? = match req.query_param("flagged") {
    Some("true") | Some("1") => Some(true)
    Some("false") | Some("0") => Some(false)
    _ => None
  }
  let page = int_query(req.query_param("page"), 1)
  let per_page = int_query(req.query_param("per_page"), 50)
  let res = @worker_db.list_cards(
    sql,
    user.id,
    search~,
    tags~,
    flagged~,
    page~,
    per_page~,
  )
  @worker_runtime.json_response(200, res.to_wire_json())
}

///|
fn card_get_response(
  user : @worker_auth.AuthUser,
  sql : @worker_runtime.SqlHandle,
  param : String,
) -> @worker_runtime.ResponseHandle {
  let is_md = param.has_suffix(".md")
  let uuid = strip_card_ext(param)
  match @worker_db.get_card_by_uuid(sql, user.id, uuid) {
    None => error_response(404, "Card not found")
    Some(found) =>
      if is_md {
        @worker_runtime.text_response(
          200,
          @worker_logic.format_card_markdown(found.card),
          content_type="text/markdown; charset=utf-8",
        )
      } else {
        @worker_runtime.json_response(
          200,
          json_object([("card", found.card.to_wire_json())]),
        )
      }
  }
}

///|
fn card_patch_response(
  user : @worker_auth.AuthUser,
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
  card_param : String?,
) -> @worker_runtime.ResponseHandle {
  let body = parse_json_or_null(req.body)
  let parsed = match @worker_logic.parse_card_patch_json(body) {
    Ok(v) => v
    Err(e) => return error_response(400, e)
  }
  let path_uuid = match card_param {
    Some(param) => {
      let stripped = strip_json_ext(param)
      if stripped.length() > 0 {
        Some(stripped)
      } else {
        None
      }
    }
    None => None
  }
  let uuid = match path_uuid {
    Some(u) => Some(u)
    None => parsed.uuid
  }
  let target_uuid = match uuid {
    Some(u) => u
    None => return error_response(400, "Card UUID is required.")
  }
  match @worker_db.update_card(sql, user.id, target_uuid, parsed) {
    None => error_response(404, "Card not found")
    Some(card) =>
      @worker_runtime.json_response(
        200,
        json_object([("card", card.to_wire_json())]),
      )
  }
}

///|
fn card_delete_response(
  user : @worker_auth.AuthUser,
  sql : @worker_runtime.SqlHandle,
  param : String,
) -> @worker_runtime.ResponseHandle {
  let uuid = strip_json_ext(param)
  if @worker_db.delete_card(sql, user.id, uuid) {
    ok_response()
  } else {
    error_response(404, "Card not found")
  }
}

///|
fn tags_list_response(
  user : @worker_auth.AuthUser,
  sql : @worker_runtime.SqlHandle,
) -> @worker_runtime.ResponseHandle {
  let cards = @worker_db.get_all_active_cards(sql, user.id)
  let summaries = @practice.compute_tag_summaries(
    cards,
    @worker_runtime.now_ms(),
  )
  let names = summaries.map(fn(s) { Json::string(s.name) })
  let summary_json = summaries.map(fn(s) { s.to_wire_json() })
  @worker_runtime.json_response(
    200,
    json_object([
      ("tags", Json::array(names)),
      ("summaries", Json::array(summary_json)),
    ]),
  )
}

///|
fn review_due_response(
  user : @worker_auth.AuthUser,
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
) -> @worker_runtime.ResponseHandle {
  let limit = int_query(req.query_param("limit"), 20)
  let tags = match req.query_param("tags") {
    Some(raw) => if raw.length() > 0 { split_csv_nonempty(raw) } else { [] }
    None => []
  }
  let include_new = match req.query_param("include_new") {
    Some("0") | Some("false") => false
    _ => true
  }
  let res = @worker_db.select_due_cards(
    sql,
    user.id,
    limit~,
    tags~,
    include_new~,
  )
  @worker_runtime.json_response(200, res.to_wire_json())
}

///|
fn review_post_response(
  user : @worker_auth.AuthUser,
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
  param : String,
) -> @worker_runtime.ResponseHandle {
  let uuid = strip_json_ext(param)
  let body = parse_json_or_null(req.body)
  let rating = match body {
    Object(m) =>
      match m.get("rating") {
        Some(String(s)) => if s.length() > 0 { Some(s) } else { None }
        _ => None
      }
    _ => None
  }
  let rating_str = match rating {
    Some(r) => r
    None =>
      return error_response(400, "rating is required (Again, Hard, Good, Easy)")
  }
  let reviewed_at = body_opt_string(body, "reviewed_at")
  let mode = match body_opt_string(body, "mode") {
    Some(s) => @types.parse_review_mode(s)
    None => @types.Flashcard
  }
  let client_review_id = body_opt_string(body, "client_review_id")
  let outcome = @worker_db.apply_review(
    sql,
    user.id,
    uuid,
    rating_str,
    client_review_id~,
    mode~,
    reviewed_at~,
  )
  match outcome {
    @worker_db.InvalidRating => error_response(400, "Invalid rating")
    @worker_db.NotFound => error_response(404, "Card not found")
    @worker_db.Stale(card) =>
      @worker_runtime.json_response(
        409,
        json_object([
          ("error", Json::string("Stale review timestamp")),
          ("card", card.to_wire_json()),
        ]),
      )
    @worker_db.Applied(card) =>
      @worker_runtime.json_response(
        200,
        json_object([
          ("status", Json::string("applied")),
          ("card", card.to_wire_json()),
        ]),
      )
    @worker_db.Duplicate(card_opt) => {
      let card_json = match card_opt {
        Some(card) => card.to_wire_json()
        None => Json::null()
      }
      @worker_runtime.json_response(
        200,
        json_object([("status", Json::string("duplicate")), ("card", card_json)]),
      )
    }
  }
}

///|
pub async fn handle_api_request(
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  chat_handler : async (Int32, @types.ChatRequest) -> Result[Json, String],
) -> @worker_runtime.ResponseHandle {
  let http_method = req.method_
  let path = req.pathname
  // --- Public auth endpoints ---
  if http_method == "GET" && path == "/api/auth/status" {
    return auth_status_response(req, sql, env)
  }
  if http_method == "POST" && path == "/api/auth/setup" {
    return auth_setup_response(req, sql, env)
  }
  if http_method == "POST" && path == "/api/auth/login" {
    return auth_login_response(req, sql, env)
  }
  if http_method == "POST" && path == "/api/auth/logout" {
    return auth_logout_response(req)
  }
  // --- Authenticated middleware for everything else under /api ---
  let user = match @worker_auth.authenticate_request(sql, env, req) {
    Some(u) => u
    None => return error_response(401, "Unauthorized")
  }
  // --- Chat ---
  if http_method == "POST" && path == "/api/chat" {
    return chat_response(user, req, chat_handler)
  }
  // --- Profile & API keys ---
  if http_method == "PATCH" && path == "/api/profile" {
    let body = parse_json_or_null(req.body)
    if is_falsy_json(body) {
      return error_response(400, "Invalid JSON")
    }
    let card_style = body_opt_string(body, "card_style")
    let speech_lang = body_opt_string(body, "speech_lang")
    let (style, lang) = @worker_logic.validate_profile_patch(
      card_style,
      speech_lang,
      user.card_style,
      user.speech_lang,
    )
    let _ = @worker_runtime.sql_run(
      sql,
      "UPDATE users SET card_style = ?, speech_lang = ? WHERE id = ?",
      [
        @worker_runtime.Str(style.to_wire()),
        @worker_runtime.Str(lang),
        @worker_runtime.Int(user.id),
      ],
    )
    return @worker_runtime.json_response(
      200,
      json_object([
        ("user", user_profile_json(user.username, style.to_wire(), lang)),
      ]),
    )
  }
  if http_method == "POST" && path == "/api/auth/password" {
    let body = parse_json_or_null(req.body)
    let current_password = body_string(body, "current_password")
    let new_password = body_string(body, "new_password")
    match
      @worker_logic.validate_password_change(current_password, new_password) {
      Err(e) => return error_response(400, e)
      Ok(_) => ()
    }
    let row = @worker_runtime.sql_first_json(
      sql,
      "SELECT password_hash FROM users WHERE id = ?",
      [@worker_runtime.Int(user.id)],
    )
    match row {
      None => return error_response(401, "Current password is incorrect.")
      Some(r) => {
        let stored = @types.json_get_string(r, "password_hash").unwrap_or("")
        if !@worker_auth.verify_password(current_password, stored) {
          return error_response(401, "Current password is incorrect.")
        }
      }
    }
    let new_hash = @worker_auth.hash_password(new_password)
    let _ = @worker_runtime.sql_run(
      sql,
      "UPDATE users SET password_hash = ? WHERE id = ?",
      [@worker_runtime.Str(new_hash), @worker_runtime.Int(user.id)],
    )
    return ok_response()
  }
  if http_method == "GET" && path == "/api/keys" {
    return list_keys_response(user, sql)
  }
  if http_method == "POST" && path == "/api/keys" {
    return create_key_response(user, req, sql)
  }
  match path_param(path, "/api/keys/") {
    Some(id_raw) =>
      if http_method == "DELETE" {
        let id = match parse_int_strict(id_raw) {
          Some(v) => v
          None => return error_response(400, "Invalid key id")
        }
        let _ = @worker_runtime.sql_run(
          sql,
          "DELETE FROM api_keys WHERE id = ? AND user_id = ?",
          [@worker_runtime.Int(id), @worker_runtime.Int(user.id)],
        )
        return ok_response()
      }
    None => ()
  }
  // --- Offline Sync ---
  if http_method == "GET" && path == "/api/sync" {
    let empty : @types.SyncRequest = { reviews: [], mutations: [], }
    return sync_response_for(user, sql, empty)
  }
  if http_method == "POST" && path == "/api/sync" {
    let body = parse_json_or_null(req.body)
    let payload = match @worker_logic.parse_sync_request_json(body) {
      Ok(v) => v
      Err(e) => return error_response(400, e)
    }
    return sync_response_for(user, sql, payload)
  }
  if http_method == "GET" && path == "/api/stats" {
    let stats = @worker_db.get_study_stats(sql, user.id)
    return @worker_runtime.json_response(200, stats.to_wire_json())
  }
  if http_method == "POST" && path == "/api/starter-deck" {
    return starter_deck_response(user, sql)
  }
  // --- Moon Cards v1-compatible REST API ---
  if http_method == "GET" && path == "/api/v1/cards.json" {
    return cards_list_response(user, req, sql)
  }
  if http_method == "POST" && path == "/api/v1/cards.json" {
    return cards_create_response(user, req, sql)
  }
  let card_param = path_param(path, "/api/v1/cards/")
  match card_param {
    Some(param) => {
      if http_method == "GET" {
        return card_get_response(user, sql, param)
      }
      if http_method == "DELETE" {
        return card_delete_response(user, sql, param)
      }
    }
    None => ()
  }
  if http_method == "PATCH" &&
    (path == "/api/v1/cards.json" || card_param is Some(_)) {
    return card_patch_response(user, req, sql, card_param)
  }
  if http_method == "GET" && path == "/api/v1/tags.json" {
    return tags_list_response(user, sql)
  }
  if http_method == "GET" && path == "/api/v1/review/due.json" {
    return review_due_response(user, req, sql)
  }
  match path_param(path, "/api/v1/review/") {
    Some(param) =>
      if http_method == "POST" {
        return review_post_response(user, req, sql, param)
      }
    None => ()
  }
  error_response(404, "Not Found")
}
