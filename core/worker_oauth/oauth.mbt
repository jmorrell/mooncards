///|
const DEFAULT_SCOPE : String = "cards:read cards:write"

///|
fn cors_headers(extra : Array[(String, String)]) -> Array[(String, String)] {
  let out : Array[(String, String)] = [
    ("Access-Control-Allow-Origin", "*"),
    ("Access-Control-Allow-Methods", "GET, POST, OPTIONS"),
    (
      "Access-Control-Allow-Headers", "Content-Type, Authorization, MCP-Protocol-Version",
    ),
  ]
  for entry in extra {
    out.push(entry)
  }
  out
}

///|
fn json_string_array(items : Array[String]) -> Json {
  let arr : Array[Json] = []
  for item in items {
    arr.push(Json::string(item))
  }
  Json::array(arr)
}

///|
fn json_field(obj : Map[String, Json], key : String) -> String {
  match obj.get(key) {
    Some(String(s)) => s
    _ => ""
  }
}

///|
fn query_or_default(
  req : @worker_runtime.HttpRequest,
  name : String,
  default : String,
) -> String {
  match req.query_param(name) {
    Some(v) => if v.length() > 0 { v } else { default }
    None => default
  }
}

///|
fn form_or_default(
  form : Map[String, String],
  name : String,
  default : String,
) -> String {
  match form.get(name) {
    Some(v) => if v.length() > 0 { v } else { default }
    None => default
  }
}

///|
fn escape_html(input : String) -> String {
  input
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
  .replace_all(old="\"", new="&quot;")
  .replace_all(old="'", new="&#39;")
}

///|
fn truncate_utf16(s : String, max_units : Int32) -> String {
  let buf = StringBuilder()
  let mut count = 0
  for c in s.iter() {
    if count >= max_units {
      break
    }
    let units = if c.to_int() > 0xFFFF { 2 } else { 1 }
    if count + units > max_units {
      break
    }
    buf.write_char(c)
    count = count + units
  }
  buf.to_string()
}

///|
fn write_hex_byte(buf : StringBuilder, byte : Int32) -> Unit {
  let hi = byte / 16
  let lo = byte % 16
  buf.write_char('%')
  buf.write_char((if hi < 10 { 48 + hi } else { 55 + hi }).unsafe_to_char())
  buf.write_char((if lo < 10 { 48 + lo } else { 55 + lo }).unsafe_to_char())
}

///|
fn is_unreserved_char(c : Char) -> Bool {
  let code = c.to_int()
  (code >= 65 && code <= 90) ||
  (code >= 97 && code <= 122) ||
  (code >= 48 && code <= 57) ||
  c == '-' ||
  c == '_' ||
  c == '.' ||
  c == '~'
}

///|
fn percent_encode(s : String) -> String {
  let buf = StringBuilder()
  for c in s.iter() {
    if is_unreserved_char(c) {
      buf.write_char(c)
    } else {
      let code = c.to_int()
      if code < 0x80 {
        write_hex_byte(buf, code)
      } else if code < 0x800 {
        write_hex_byte(buf, 0xC0 + (code >> 6))
        write_hex_byte(buf, 0x80 + (code & 0x3F))
      } else if code < 0x10000 {
        write_hex_byte(buf, 0xE0 + (code >> 12))
        write_hex_byte(buf, 0x80 + ((code >> 6) & 0x3F))
        write_hex_byte(buf, 0x80 + (code & 0x3F))
      } else {
        write_hex_byte(buf, 0xF0 + (code >> 18))
        write_hex_byte(buf, 0x80 + ((code >> 12) & 0x3F))
        write_hex_byte(buf, 0x80 + ((code >> 6) & 0x3F))
        write_hex_byte(buf, 0x80 + (code & 0x3F))
      }
    }
  }
  buf.to_string()
}

///|
fn url_with_params(base : String, params : Array[(String, String)]) -> String {
  let (without_fragment, fragment) = match base.split_once("#") {
    Some((before, frag)) => (before.to_owned(), Some(frag.to_owned()))
    None => (base, None)
  }
  let (path_part, existing_query) = match without_fragment.split_once("?") {
    Some((before, query)) => (before.to_owned(), query.to_owned())
    None => (without_fragment, "")
  }
  let query_buf = StringBuilder()
  let mut has_query = false
  if existing_query.length() > 0 {
    for segment in existing_query.split("&") {
      let seg = segment.to_owned()
      if seg.length() == 0 {
        continue
      }
      let seg_key = match seg.split_once("=") {
        Some((key, _)) => key.to_owned()
        None => seg
      }
      let mut replaced = false
      for p in params {
        if p.0 == seg_key {
          replaced = true
        }
      }
      if !replaced {
        let piece = StringBuilder()
        piece.write_string(seg)
        if has_query {
          query_buf.write_char('&')
        }
        query_buf.write_string(piece.to_string())
        has_query = true
      }
    }
  }
  for p in params {
    if has_query {
      query_buf.write_char('&')
    }
    query_buf.write_string(percent_encode(p.0))
    query_buf.write_char('=')
    query_buf.write_string(percent_encode(p.1))
    has_query = true
  }
  let buf = StringBuilder()
  buf.write_string(path_part)
  let qs = query_buf.to_string()
  if qs.length() > 0 {
    buf.write_char('?')
    buf.write_string(qs)
  }
  match fragment {
    Some(frag) => {
      buf.write_char('#')
      buf.write_string(frag)
    }
    None => ()
  }
  buf.to_string()
}

///|
fn is_valid_redirect_uri(uri : String) -> Bool {
  if uri.length() == 0 {
    return false
  }
  for c in uri.iter() {
    if c.to_int() <= 0x20 {
      return false
    }
  }
  let (scheme, rest) = match uri.split_once("://") {
    Some((s, r)) => (s.to_lower().to_owned(), r.to_owned())
    None => return false
  }
  if scheme != "https" && scheme != "http" {
    return false
  }
  if rest.length() == 0 {
    return false
  }
  let auth_buf = StringBuilder()
  for c in rest.iter() {
    if c == '/' || c == '?' || c == '#' {
      break
    }
    auth_buf.write_char(c)
  }
  let authority = auth_buf.to_string()
  if authority.length() == 0 {
    return false
  }
  if authority.contains("@") {
    return false
  }
  let mut hostname = authority
  if authority.has_prefix("[") {
    match authority.split_once("]") {
      Some((h, tail)) => {
        hostname = h.to_owned() + "]"
        if tail.length() > 0 {
          if !tail.has_prefix(":") {
            return false
          }
          let port = tail.split_once(":")
          match port {
            Some((_, p)) => {
              if p.length() == 0 {
                return false
              }
              for c in p.iter() {
                let code = c.to_int()
                if code < 48 || code > 57 {
                  return false
                }
              }
            }
            None => return false
          }
        }
      }
      None => return false
    }
  } else if authority == "::1" {
    hostname = "::1"
  } else {
    match authority.split_once(":") {
      Some((h, p)) =>
        if h.contains(":") {
          hostname = authority
        } else {
          hostname = h.to_owned()
          if p.length() == 0 {
            return false
          }
          for c in p.iter() {
            let code = c.to_int()
            if code < 48 || code > 57 {
              return false
            }
          }
        }
      None => ()
    }
  }
  if hostname.length() == 0 {
    return false
  }
  if scheme == "https" {
    return true
  }
  hostname == "localhost" ||
  hostname == "127.0.0.1" ||
  hostname == "[::1]" ||
  hostname == "::1"
}

///|
fn parse_redirect_uris(raw : String) -> Array[String] {
  let out : Array[String] = []
  let parsed = @json.parse(raw) catch { _ => return out }
  match parsed {
    Array(items) =>
      for item in items {
        match item {
          String(s) => out.push(s)
          _ => ()
        }
      }
    _ => ()
  }
  out
}

///|
priv struct AuthorizePageParams {
  client_name : String
  client_id : String
  redirect_uri : String
  state : String
  code_challenge : String
  code_challenge_method : String
  scope : String
  logged_in_username : String?
  error : String?
}

///|
fn render_authorize_page(params : AuthorizePageParams) -> String {
  let esc_client_name = escape_html(params.client_name)
  let buf = StringBuilder()
  buf.write_string("<!doctype html>\n")
  buf.write_string("<html lang=\"en\">\n")
  buf.write_string("<head>\n")
  buf.write_string("  <meta charset=\"utf-8\" />\n")
  buf.write_string(
    "  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\" />\n",
  )
  buf.write_string("  <title>Authorize ")
  buf.write_string(esc_client_name)
  buf.write_string(" — Moon Cards</title>\n")
  buf.write_string("  <style>\n")
  buf.write_string("    :root { color-scheme: light dark; }\n")
  buf.write_string("    * { box-sizing: border-box; }\n")
  buf.write_string(
    "    body { margin: 0; min-height: 100svh; display: flex; align-items: center; justify-content: center; padding: 20px; font-family: -apple-system, BlinkMacSystemFont, \"Inter\", \"Segoe UI\", Roboto, sans-serif; background: #fafafa; color: #171717; }\n",
  )
  buf.write_string(
    "    .card { width: 100%; max-width: 400px; background: #fff; border: 1px solid #e5e5e5; border-radius: 16px; padding: 28px; box-shadow: 0 10px 30px -15px rgba(0,0,0,0.12); }\n",
  )
  buf.write_string(
    "    h1 { font-size: 20px; margin: 0 0 8px; letter-spacing: -0.02em; }\n",
  )
  buf.write_string(
    "    .muted { color: #737373; font-size: 14px; line-height: 1.5; margin: 0 0 20px; }\n",
  )
  buf.write_string(
    "    label { display: block; font-size: 11px; font-weight: 600; text-transform: uppercase; letter-spacing: 0.08em; color: #737373; margin-bottom: 6px; }\n",
  )
  buf.write_string(
    "    input[type=\"text\"], input[type=\"password\"] { width: 100%; padding: 10px 12px; border-radius: 8px; border: 1px solid #d4d4d4; font-size: 15px; margin-bottom: 14px; }\n",
  )
  buf.write_string(
    "    .error { background: #fef2f2; border: 1px solid #fecaca; color: #b91c1c; padding: 10px 12px; border-radius: 8px; font-size: 13px; margin-bottom: 16px; }\n",
  )
  buf.write_string(
    "    .actions { display: flex; gap: 10px; margin-top: 8px; }\n",
  )
  buf.write_string(
    "    button { flex: 1; padding: 11px 16px; border-radius: 10px; font-size: 14px; font-weight: 600; cursor: pointer; border: none; }\n",
  )
  buf.write_string("    .btn-primary { background: #16a34a; color: #fff; }\n")
  buf.write_string(
    "    .btn-secondary { background: #f5f5f5; color: #404040; border: 1px solid #e5e5e5; }\n",
  )
  buf.write_string(
    "    .pill { display: inline-block; font-size: 12px; font-weight: 500; padding: 3px 8px; border-radius: 999px; background: rgba(22,163,74,0.12); color: #16a34a; margin-bottom: 12px; }\n",
  )
  buf.write_string("    @media (prefers-color-scheme: dark) {\n")
  buf.write_string("      body { background: #0a0a0a; color: #f5f5f5; }\n")
  buf.write_string(
    "      .card { background: #171717 !important; border-color: #262626 !important; }\n",
  )
  buf.write_string(
    "      input { background: #0a0a0a !important; border-color: #404040 !important; color: #f5f5f5 !important; }\n",
  )
  buf.write_string("      .muted { color: #a3a3a3 !important; }\n")
  buf.write_string(
    "      .btn-secondary { background: #262626 !important; color: #e5e5e5 !important; border-color: #404040 !important; }\n",
  )
  buf.write_string("    }\n")
  buf.write_string("  </style>\n")
  buf.write_string("</head>\n")
  buf.write_string("<body>\n")
  buf.write_string("  <div class=\"card\">\n")
  buf.write_string("    <div class=\"pill\">Moon Cards MCP</div>\n")
  buf.write_string("    <h1>Connect ")
  buf.write_string(esc_client_name)
  buf.write_string("?</h1>\n")
  buf.write_string("    <p class=\"muted\"><strong>")
  buf.write_string(esc_client_name)
  buf.write_string(
    "</strong> is requesting permission to view, create, edit, and organize cards in your Moon Cards account. You can revoke access anytime in Moon Cards &rarr; Sync &amp; MCP.</p>\n",
  )
  match params.error {
    Some(err) =>
      if err.length() > 0 {
        buf.write_string("    <div class=\"error\">")
        buf.write_string(escape_html(err))
        buf.write_string("</div>\n")
      }
    None => ()
  }
  buf.write_string("    <form method=\"post\" action=\"/oauth/authorize\">\n")
  buf.write_string("      <input type=\"hidden\" name=\"client_id\" value=\"")
  buf.write_string(escape_html(params.client_id))
  buf.write_string("\" />\n")
  buf.write_string(
    "      <input type=\"hidden\" name=\"redirect_uri\" value=\"",
  )
  buf.write_string(escape_html(params.redirect_uri))
  buf.write_string("\" />\n")
  buf.write_string("      <input type=\"hidden\" name=\"state\" value=\"")
  buf.write_string(escape_html(params.state))
  buf.write_string("\" />\n")
  buf.write_string(
    "      <input type=\"hidden\" name=\"code_challenge\" value=\"",
  )
  buf.write_string(escape_html(params.code_challenge))
  buf.write_string("\" />\n")
  buf.write_string(
    "      <input type=\"hidden\" name=\"code_challenge_method\" value=\"",
  )
  buf.write_string(escape_html(params.code_challenge_method))
  buf.write_string("\" />\n")
  buf.write_string("      <input type=\"hidden\" name=\"scope\" value=\"")
  buf.write_string(escape_html(params.scope))
  buf.write_string("\" />\n")
  match params.logged_in_username {
    Some(username) => {
      buf.write_string(
        "      <p class=\"muted\" style=\"margin-bottom:16px\">Signed in as <strong>",
      )
      buf.write_string(escape_html(username))
      buf.write_string("</strong></p>\n")
    }
    None => {
      buf.write_string("      <label for=\"username\">Username</label>\n")
      buf.write_string(
        "      <input id=\"username\" name=\"username\" type=\"text\" autocomplete=\"username\" required autofocus />\n",
      )
      buf.write_string("      <label for=\"password\">Password</label>\n")
      buf.write_string(
        "      <input id=\"password\" name=\"password\" type=\"password\" autocomplete=\"current-password\" required />\n",
      )
    }
  }
  buf.write_string("      <div class=\"actions\">\n")
  buf.write_string(
    "        <button type=\"submit\" name=\"decision\" value=\"deny\" class=\"btn-secondary\">Deny</button>\n",
  )
  buf.write_string(
    "        <button type=\"submit\" name=\"decision\" value=\"approve\" class=\"btn-primary\">Approve</button>\n",
  )
  buf.write_string("      </div>\n")
  buf.write_string("    </form>\n")
  buf.write_string("  </div>\n")
  buf.write_string("</body>\n")
  buf.write_string("</html>")
  buf.to_string()
}

///|
fn oauth_json_error(
  status : Int32,
  error : String,
  description : String?,
) -> @worker_runtime.ResponseHandle {
  let body : Map[String, Json] = Map([])
  body.set("error", Json::string(error))
  match description {
    Some(desc) => body.set("error_description", Json::string(desc))
    None => ()
  }
  @worker_runtime.json_response(
    status,
    Json::object(body),
    headers=cors_headers([]),
  )
}

///|
fn oauth_text_error(
  status : Int32,
  message : String,
) -> @worker_runtime.ResponseHandle {
  @worker_runtime.text_response(status, message, headers=cors_headers([]))
}

///|
fn authorize_html_headers() -> Array[(String, String)] {
  cors_headers([
    ("X-Frame-Options", "DENY"),
    ("Content-Security-Policy", "frame-ancestors 'none'"),
  ])
}

///|
fn protected_resource_metadata(
  origin : String,
) -> @worker_runtime.ResponseHandle {
  let body : Map[String, Json] = Map([])
  body.set("resource", Json::string("\{origin}/mcp"))
  body.set("authorization_servers", json_string_array([origin]))
  body.set("scopes_supported", json_string_array(["cards:read", "cards:write"]))
  body.set("bearer_methods_supported", json_string_array(["header"]))
  @worker_runtime.json_response(
    200,
    Json::object(body),
    headers=cors_headers([]),
  )
}

///|
fn authorization_server_metadata(
  origin : String,
) -> @worker_runtime.ResponseHandle {
  let body : Map[String, Json] = Map([])
  body.set("issuer", Json::string(origin))
  body.set("authorization_endpoint", Json::string("\{origin}/oauth/authorize"))
  body.set("token_endpoint", Json::string("\{origin}/oauth/token"))
  body.set("registration_endpoint", Json::string("\{origin}/oauth/register"))
  body.set("response_types_supported", json_string_array(["code"]))
  body.set("grant_types_supported", json_string_array(["authorization_code"]))
  body.set("token_endpoint_auth_methods_supported", json_string_array(["none"]))
  body.set("code_challenge_methods_supported", json_string_array(["S256"]))
  body.set("scopes_supported", json_string_array(["cards:read", "cards:write"]))
  @worker_runtime.json_response(
    200,
    Json::object(body),
    headers=cors_headers([]),
  )
}

///|
fn handle_register(
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
) -> @worker_runtime.ResponseHandle {
  let parsed = @json.parse(req.body) catch { _ => Json::null() }
  let body = match parsed {
    Object(m) => Some(m)
    _ => None
  }
  let body_map : Map[String, Json] = match body {
    Some(m) => m
    None =>
      return oauth_json_error(
        400,
        "invalid_client_metadata",
        Some("redirect_uris is required"),
      )
  }
  let raw_redirect_uris = match body_map.get("redirect_uris") {
    Some(Array(arr)) => if arr.length() > 0 { Some(arr) } else { None }
    _ => None
  }
  let redirect_uris = match raw_redirect_uris {
    Some(arr) => arr
    None =>
      return oauth_json_error(
        400,
        "invalid_client_metadata",
        Some("redirect_uris is required"),
      )
  }
  let valid_uris : Array[String] = []
  for item in redirect_uris {
    match item {
      String(uri) => if is_valid_redirect_uri(uri) { valid_uris.push(uri) }
      _ => ()
    }
  }
  if valid_uris.length() == 0 {
    return oauth_json_error(400, "invalid_redirect_uri", None)
  }
  let client_id = "mc_client_\{@worker_runtime.random_hex(12)}"
  let raw_name = json_field(body_map, "client_name")
  let client_name = if raw_name.length() > 0 {
    truncate_utf16(raw_name.trim().to_owned(), 80)
  } else {
    "MCP Client"
  }
  let now_iso = @types.format_iso8601_ms(@worker_runtime.now_ms())
  let redirect_json = json_string_array(valid_uris).stringify()
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO oauth_clients (client_id, client_name, redirect_uris_json, token_endpoint_auth_method, created_at) VALUES (?, ?, ?, ?, ?)",
    [
      @worker_runtime.Str(client_id),
      @worker_runtime.Str(client_name),
      @worker_runtime.Str(redirect_json),
      @worker_runtime.Str("none"),
      @worker_runtime.Str(now_iso),
    ],
  )
  let response : Map[String, Json] = Map([])
  response.set("client_id", Json::string(client_id))
  response.set("client_name", Json::string(client_name))
  response.set("redirect_uris", json_string_array(valid_uris))
  response.set("grant_types", json_string_array(["authorization_code"]))
  response.set("response_types", json_string_array(["code"]))
  response.set("token_endpoint_auth_method", Json::string("none"))
  response.set(
    "client_id_issued_at",
    Json::number(@worker_runtime.now_sec().to_double()),
  )
  @worker_runtime.json_response(
    201,
    Json::object(response),
    headers=cors_headers([]),
  )
}

///|
async fn handle_authorize_get(
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> @worker_runtime.ResponseHandle {
  let client_id = query_or_default(req, "client_id", "")
  let redirect_uri = query_or_default(req, "redirect_uri", "")
  let response_type = query_or_default(req, "response_type", "")
  let state = query_or_default(req, "state", "")
  let code_challenge = query_or_default(req, "code_challenge", "")
  let code_challenge_method = query_or_default(
    req, "code_challenge_method", "S256",
  )
  let scope = query_or_default(req, "scope", DEFAULT_SCOPE)
  if response_type != "code" ||
    client_id.length() == 0 ||
    redirect_uri.length() == 0 ||
    code_challenge.length() == 0 {
    return oauth_text_error(
      400, "Invalid OAuth authorization request (missing required parameters).",
    )
  }
  if code_challenge_method != "S256" {
    return oauth_text_error(400, "Only PKCE S256 is supported.")
  }
  let client_row = @worker_runtime.sql_first_json(
    sql,
    "SELECT client_id, client_name, redirect_uris_json FROM oauth_clients WHERE client_id = ?",
    [@worker_runtime.Str(client_id)],
  )
  let client = match client_row {
    Some(row) => row
    None => return oauth_text_error(400, "Unknown OAuth client_id.")
  }
  let client_name = match @types.json_get_string(client, "client_name") {
    Some(v) => v
    None => ""
  }
  let allowed_raw = match @types.json_get_string(client, "redirect_uris_json") {
    Some(v) => v
    None => "[]"
  }
  let allowed_uris = parse_redirect_uris(allowed_raw)
  if !allowed_uris.contains(redirect_uri) {
    return oauth_text_error(
      400, "redirect_uri does not match registered client.",
    )
  }
  let user = @worker_auth.authenticate_request(sql, env, req)
  let logged_in_username = match user {
    Some(u) => Some(u.username)
    None => None
  }
  let html = render_authorize_page({
    client_name,
    client_id,
    redirect_uri,
    state,
    code_challenge,
    code_challenge_method,
    scope,
    logged_in_username,
    error: None,
  })
  @worker_runtime.html_response(200, html, headers=authorize_html_headers())
}

///|
async fn handle_authorize_post(
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> @worker_runtime.ResponseHandle {
  let form = @worker_runtime.parse_form_urlencoded(req.body)
  let client_id = form_or_default(form, "client_id", "")
  let redirect_uri = form_or_default(form, "redirect_uri", "")
  let state = form_or_default(form, "state", "")
  let code_challenge = form_or_default(form, "code_challenge", "")
  let code_challenge_method = form_or_default(
    form, "code_challenge_method", "S256",
  )
  let scope = form_or_default(form, "scope", DEFAULT_SCOPE)
  let decision = form_or_default(form, "decision", "")
  let client_row = @worker_runtime.sql_first_json(
    sql,
    "SELECT client_id, client_name, redirect_uris_json FROM oauth_clients WHERE client_id = ?",
    [@worker_runtime.Str(client_id)],
  )
  let client = match client_row {
    Some(row) => row
    None => return oauth_text_error(400, "Unknown OAuth client_id.")
  }
  let client_name = match @types.json_get_string(client, "client_name") {
    Some(v) => v
    None => ""
  }
  let allowed_raw = match @types.json_get_string(client, "redirect_uris_json") {
    Some(v) => v
    None => "[]"
  }
  let allowed_uris = parse_redirect_uris(allowed_raw)
  if !allowed_uris.contains(redirect_uri) {
    return oauth_text_error(400, "Invalid redirect_uri.")
  }
  if code_challenge.length() == 0 {
    return oauth_text_error(
      400, "Invalid OAuth authorization request (missing code_challenge).",
    )
  }
  if code_challenge_method != "S256" {
    return oauth_text_error(400, "Only PKCE S256 is supported.")
  }
  if decision == "deny" {
    let params : Array[(String, String)] = [("error", "access_denied")]
    if state.length() > 0 {
      params.push(("state", state))
    }
    let target = url_with_params(redirect_uri, params)
    return @worker_runtime.redirect_response(
      target,
      status=302,
      headers=cors_headers([]),
    )
  }
  let mut set_cookie : (String, String)? = None
  let session_user = @worker_auth.authenticate_request(sql, env, req)
  let user_id = match session_user {
    Some(u) => Some(u.id)
    None => {
      let username = form_or_default(form, "username", "").trim().to_owned()
      let password = form_or_default(form, "password", "")
      let row = @worker_runtime.sql_first_json(
        sql,
        "SELECT id, username, password_hash FROM users WHERE username = ?",
        [@worker_runtime.Str(username)],
      )
      let verified = match row {
        Some(r) =>
          match @types.json_get_int(r, "id") {
            Some(id) =>
              match @types.json_get_string(r, "password_hash") {
                Some(password_hash) =>
                  if @worker_auth.verify_password(password, password_hash) {
                    Some(id)
                  } else {
                    None
                  }
                None => None
              }
            None => None
          }
        None => None
      }
      match verified {
        Some(id) => {
          let session_token = @worker_auth.create_session_token(sql, env, id)
          set_cookie = Some(
            @worker_auth.build_session_cookie_header(req, session_token),
          )
          Some(id)
        }
        None => {
          let html = render_authorize_page({
            client_name,
            client_id,
            redirect_uri,
            state,
            code_challenge,
            code_challenge_method,
            scope,
            logged_in_username: None,
            error: Some("Invalid username or password."),
          })
          return @worker_runtime.html_response(
            401,
            html,
            headers=authorize_html_headers(),
          )
        }
      }
    }
  }
  let uid = match user_id {
    Some(id) => id
    None => return oauth_text_error(400, "Invalid OAuth authorization request.")
  }
  let code = @worker_runtime.random_hex(24)
  let now_ms = @worker_runtime.now_ms()
  let created_at = @types.format_iso8601_ms(now_ms)
  let expires_at = @types.format_iso8601_ms(now_ms + 600_000L)
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO oauth_codes (code, client_id, user_id, redirect_uri, code_challenge, code_challenge_method, scope, expires_at, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
    [
      @worker_runtime.Str(code),
      @worker_runtime.Str(client_id),
      @worker_runtime.Int(uid),
      @worker_runtime.Str(redirect_uri),
      @worker_runtime.Str(code_challenge),
      @worker_runtime.Str(code_challenge_method),
      @worker_runtime.Str(scope),
      @worker_runtime.Str(expires_at),
      @worker_runtime.Str(created_at),
    ],
  )
  let params : Array[(String, String)] = [("code", code)]
  if state.length() > 0 {
    params.push(("state", state))
  }
  let target = url_with_params(redirect_uri, params)
  let headers = cors_headers([])
  match set_cookie {
    Some(cookie_header) => headers.push(cookie_header)
    None => ()
  }
  @worker_runtime.redirect_response(target, status=302, headers~)
}

///|
async fn handle_token(
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
) -> @worker_runtime.ResponseHandle {
  let content_type = match req.header("content-type") {
    Some(v) => v.to_lower()
    None => ""
  }
  let mut grant_type = ""
  let mut code = ""
  let mut redirect_uri = ""
  let mut client_id = ""
  let mut code_verifier = ""
  if content_type.contains("application/json") {
    let parsed = @json.parse(req.body) catch { _ => Json::object(Map([])) }
    let obj : Map[String, Json] = match parsed {
      Object(m) => m
      _ => Map([])
    }
    grant_type = json_field(obj, "grant_type")
    code = json_field(obj, "code")
    redirect_uri = json_field(obj, "redirect_uri")
    client_id = json_field(obj, "client_id")
    code_verifier = json_field(obj, "code_verifier")
  } else {
    let form = @worker_runtime.parse_form_urlencoded(req.body)
    grant_type = form_or_default(form, "grant_type", "")
    code = form_or_default(form, "code", "")
    redirect_uri = form_or_default(form, "redirect_uri", "")
    client_id = form_or_default(form, "client_id", "")
    code_verifier = form_or_default(form, "code_verifier", "")
  }
  if grant_type != "authorization_code" {
    return oauth_json_error(400, "unsupported_grant_type", None)
  }
  if code.length() == 0 || code_verifier.length() == 0 {
    return oauth_json_error(
      400,
      "invalid_request",
      Some("code and code_verifier are required"),
    )
  }
  let row_opt = @worker_runtime.sql_first_json(
    sql,
    "SELECT oc.*, c.client_name FROM oauth_codes oc JOIN oauth_clients c ON c.client_id = oc.client_id WHERE oc.code = ?",
    [@worker_runtime.Str(code)],
  )
  let row = match row_opt {
    Some(r) => r
    None =>
      return oauth_json_error(
        400,
        "invalid_grant",
        Some("Authorization code not found or already used"),
      )
  }
  let _ = @worker_runtime.sql_run(
    sql,
    "DELETE FROM oauth_codes WHERE code = ?",
    [@worker_runtime.Str(code)],
  )
  let row_client_id = match @types.json_get_string(row, "client_id") {
    Some(v) => v
    None => ""
  }
  let row_client_name = match @types.json_get_string(row, "client_name") {
    Some(v) => v
    None => ""
  }
  let row_user_id = match @types.json_get_int(row, "user_id") {
    Some(v) => v
    None => 0
  }
  let row_redirect_uri = match @types.json_get_string(row, "redirect_uri") {
    Some(v) => v
    None => ""
  }
  let code_challenge = match @types.json_get_string(row, "code_challenge") {
    Some(v) => v
    None => ""
  }
  let scope = match @types.json_get_string(row, "scope") {
    Some(v) => v
    None => DEFAULT_SCOPE
  }
  let expires_at = match @types.json_get_string(row, "expires_at") {
    Some(v) => v
    None => ""
  }
  let expired = match @types.parse_iso8601_ms(expires_at) {
    Some(exp) => exp < @worker_runtime.now_ms()
    None => true
  }
  if expired {
    return oauth_json_error(
      400,
      "invalid_grant",
      Some("Authorization code expired"),
    )
  }
  if client_id.length() == 0 || client_id != row_client_id {
    return oauth_json_error(400, "invalid_grant", Some("client_id mismatch"))
  }
  if redirect_uri.length() == 0 || redirect_uri != row_redirect_uri {
    return oauth_json_error(400, "invalid_grant", Some("redirect_uri mismatch"))
  }
  let computed_challenge = @worker_runtime.sha256_base64url(code_verifier)
  if !@worker_runtime.timing_safe_equal_str(computed_challenge, code_challenge) {
    return oauth_json_error(
      400,
      "invalid_grant",
      Some("PKCE code_verifier mismatch"),
    )
  }
  let minted = @worker_auth.mint_api_key(
    sql,
    row_user_id,
    "OAuth: \{row_client_name}",
  )
  let response : Map[String, Json] = Map([])
  response.set("access_token", Json::string(minted.plaintext))
  response.set("token_type", Json::string("Bearer"))
  response.set("expires_in", Json::number(31_536_000.0))
  response.set("scope", Json::string(scope))
  @worker_runtime.json_response(
    200,
    Json::object(response),
    headers=cors_headers([("Cache-Control", "no-store"), ("Pragma", "no-cache")]),
  )
}

///|
pub async fn handle_oauth_request(
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> @worker_runtime.ResponseHandle? {
  let path = req.pathname
  let http_method = req.method_
  let cors_path = path.has_prefix("/.well-known/") || path.has_prefix("/oauth/")
  if cors_path && http_method == "OPTIONS" {
    return Some(@worker_runtime.empty_response(204, headers=cors_headers([])))
  }
  let is_protected_resource = path == "/.well-known/oauth-protected-resource" ||
    path.has_prefix("/.well-known/oauth-protected-resource/")
  if is_protected_resource && http_method == "GET" {
    return Some(protected_resource_metadata(req.origin))
  }
  let is_auth_server = path == "/.well-known/oauth-authorization-server" ||
    path == "/.well-known/openid-configuration"
  if is_auth_server && http_method == "GET" {
    return Some(authorization_server_metadata(req.origin))
  }
  if path == "/oauth/register" && http_method == "POST" {
    return Some(handle_register(req, sql))
  }
  if path == "/oauth/authorize" && http_method == "GET" {
    return Some(handle_authorize_get(req, sql, env))
  }
  if path == "/oauth/authorize" && http_method == "POST" {
    return Some(handle_authorize_post(req, sql, env))
  }
  if path == "/oauth/token" && http_method == "POST" {
    return Some(handle_token(req, sql))
  }
  None
}
