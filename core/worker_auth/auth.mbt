///|
pub const SESSION_COOKIE : String = "mooncards_session"

///|
pub const SESSION_TTL_SECONDS : Int64 = 7_776_000L

///|
pub const PBKDF2_ITERATIONS : Int32 = 100_000

///|
#derive(Eq, Debug)
pub(all) enum AuthMethod {
  Session
  ApiKey
  EnvKey
}

///|
#derive(Eq, Debug)
pub(all) struct AuthUser {
  id : Int32
  username : String
  card_style : @types.CardStyle
  speech_lang : String
  auth_method : AuthMethod
}

///|
pub fn AuthUser::to_profile(self : AuthUser) -> @types.UserProfile {
  {
    username: self.username,
    card_style: self.card_style,
    speech_lang: self.speech_lang,
  }
}

///|
#derive(Eq, Debug)
pub(all) struct MintedKey {
  plaintext : String
  id : Int32
  lookup : String
  created_at : String
}

///|
pub async fn hash_password(password : String) -> String {
  let salt = @worker_runtime.random_hex(16)
  let derived = @worker_runtime.pbkdf2_sha256_hex(
    password,
    salt,
    PBKDF2_ITERATIONS,
  )
  "pbkdf2$\{PBKDF2_ITERATIONS}$\{salt}$\{derived}"
}

///|
pub async fn verify_password(password : String, stored_hash : String) -> Bool {
  match @worker_logic.parse_pbkdf2_hash(stored_hash) {
    Some((iterations, salt_hex, hash_hex)) => {
      if hash_hex.length() == 0 {
        return false
      }
      let derived = @worker_runtime.pbkdf2_sha256_hex(
        password, salt_hex, iterations,
      )
      @worker_runtime.timing_safe_equal_str(derived, hash_hex.to_lower())
    }
    None => false
  }
}

///|
fn config_secret(sql : @worker_runtime.SqlHandle) -> String? {
  match
    @worker_runtime.sql_first_json(
      sql,
      "SELECT value FROM app_config WHERE key = ?",
      [@worker_runtime.Str("cookie_secret")],
    ) {
    Some(row) =>
      match @types.json_get_string(row, "value") {
        Some(value) => if value.length() > 0 { Some(value) } else { None }
        None => None
      }
    None => None
  }
}

///|
pub fn get_signing_secret(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> String {
  match @worker_runtime.env_get_secret(env, "AUTH_SECRET") {
    Some(secret) => if secret.length() >= 16 { return secret }
    None => ()
  }
  match config_secret(sql) {
    Some(secret) => return secret
    None => ()
  }
  let generated = @worker_runtime.random_hex(32)
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT OR IGNORE INTO app_config (key, value) VALUES (?, ?)",
    [@worker_runtime.Str("cookie_secret"), @worker_runtime.Str(generated)],
  )
  match config_secret(sql) {
    Some(secret) => secret
    None => generated
  }
}

///|
pub async fn create_session_token(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  user_id : Int32,
) -> String {
  let secret = get_signing_secret(sql, env)
  let exp = @worker_runtime.now_sec() + SESSION_TTL_SECONDS
  let payload = "{\"uid\":\{user_id},\"exp\":\{exp}}"
  let encoded = @worker_runtime.base64url_encode_str(payload)
  let sig = @worker_runtime.hmac_sha256_base64url(secret, encoded)
  "\{encoded}.\{sig}"
}

///|
pub async fn verify_session_token(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  token : String,
) -> Int32? {
  let parts = token.split(".").collect()
  if parts.length() != 2 {
    return None
  }
  let encoded = parts[0].to_owned()
  let sig_str = parts[1].to_owned()
  if encoded.length() == 0 || sig_str.length() == 0 {
    return None
  }
  let secret = get_signing_secret(sql, env)
  let expected = @worker_runtime.hmac_sha256_base64url(secret, encoded)
  if !@worker_runtime.timing_safe_equal_str(expected, sig_str) {
    return None
  }
  match @worker_runtime.base64url_decode_str(encoded) {
    Some(payload_json) =>
      match
        @worker_logic.validate_session_payload(
          payload_json,
          @worker_runtime.now_sec(),
        ) {
        Some(uid) => Some(uid)
        None => None
      }
    None => None
  }
}

///|
pub fn build_session_cookie_header(
  req : @worker_runtime.HttpRequest,
  token : String,
) -> (String, String) {
  let secure_suffix = if req.protocol == "https:" { "; Secure" } else { "" }
  (
    "Set-Cookie",
    "mooncards_session=\{token}; Path=/; HttpOnly; SameSite=Lax; Max-Age=7776000\{secure_suffix}",
  )
}

///|
pub fn build_clear_cookie_header(is_https~ : Bool = false) -> (String, String) {
  let secure_suffix = if is_https { "; Secure" } else { "" }
  (
    "Set-Cookie",
    "mooncards_session=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0\{secure_suffix}",
  )
}

///|
pub async fn mint_api_key(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  name : String,
) -> MintedKey {
  let lookup = @worker_runtime.random_hex(8)
  let secret = @worker_runtime.random_hex(24)
  let plaintext = "mc_\{lookup}_\{secret}"
  let key_hash = @worker_runtime.sha256_hex(plaintext)
  let created_at = @types.format_iso8601_ms(@worker_runtime.now_ms())
  let trimmed_name = name.trim().to_owned()
  let key_name = if trimmed_name.length() > 0 {
    trimmed_name
  } else {
    "API Key"
  }
  let res = @worker_runtime.sql_run(
    sql,
    "INSERT INTO api_keys (user_id, name, lookup, key_hash, created_at) VALUES (?, ?, ?, ?, ?)",
    [
      @worker_runtime.Int(user_id),
      @worker_runtime.Str(key_name),
      @worker_runtime.Str(lookup),
      @worker_runtime.Str(key_hash),
      @worker_runtime.Str(created_at),
    ],
  )
  { plaintext, id: res.last_row_id, lookup, created_at, }
}

///|
fn user_row_to_tuple(
  row : Map[String, Json],
) -> (Int32, String, @types.CardStyle, String)? {
  match @types.json_get_int(row, "id") {
    Some(id) =>
      match @types.json_get_string(row, "username") {
        Some(username) =>
          match @types.json_get_string(row, "card_style") {
            Some(style_str) =>
              match @types.json_get_string(row, "speech_lang") {
                Some(speech_lang) => {
                  let card_style = match @types.parse_card_style(style_str) {
                    Some(style) => style
                    None => Sans
                  }
                  Some((id, username, card_style, speech_lang))
                }
                None => None
              }
            None => None
          }
        None => None
      }
    None => None
  }
}

///|
pub fn fetch_user_by_id(
  sql : @worker_runtime.SqlHandle,
  id : Int32,
) -> (Int32, String, @types.CardStyle, String)? {
  let row = @worker_runtime.sql_first_json(
    sql,
    "SELECT id, username, card_style, speech_lang FROM users WHERE id = ?",
    [@worker_runtime.Int(id)],
  )
  match row {
    Some(r) => user_row_to_tuple(r)
    None => None
  }
}

///|
pub fn fetch_primary_user(
  sql : @worker_runtime.SqlHandle,
) -> (Int32, String, @types.CardStyle, String)? {
  let row = @worker_runtime.sql_first_json(
    sql,
    "SELECT id, username, card_style, speech_lang FROM users ORDER BY id ASC LIMIT 1",
    [],
  )
  match row {
    Some(r) => user_row_to_tuple(r)
    None => None
  }
}

///|
async fn authenticate_with_token(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  token : String,
) -> AuthUser? {
  match @worker_runtime.env_get_secret(env, "MCP_API_KEY") {
    Some(mcp_key) =>
      if mcp_key.length() >= 8 &&
        @worker_runtime.timing_safe_equal_str(token, mcp_key) {
        match fetch_primary_user(sql) {
          Some((id, username, card_style, speech_lang)) =>
            return Some({
              id,
              username,
              card_style,
              speech_lang,
              auth_method: EnvKey,
            })
          None => ()
        }
      }
    None => ()
  }
  match @worker_logic.parse_api_key_lookup(token) {
    Some(lookup) => {
      let row = @worker_runtime.sql_first_json(
        sql,
        "SELECT id, user_id, key_hash FROM api_keys WHERE lookup = ?",
        [@worker_runtime.Str(lookup)],
      )
      match row {
        Some(r) =>
          match @types.json_get_int(r, "id") {
            Some(key_id) =>
              match @types.json_get_int(r, "user_id") {
                Some(user_id) =>
                  match @types.json_get_string(r, "key_hash") {
                    Some(key_hash) => {
                      let provided_hash = @worker_runtime.sha256_hex(token)
                      if @worker_runtime.timing_safe_equal_str(
                          provided_hash, key_hash,
                        ) {
                        match fetch_user_by_id(sql, user_id) {
                          Some((id, username, card_style, speech_lang)) => {
                            let now_iso = @types.format_iso8601_ms(
                              @worker_runtime.now_ms(),
                            )
                            let _ = @worker_runtime.sql_run(
                              sql,
                              "UPDATE api_keys SET last_used_at = ? WHERE id = ?",
                              [
                                @worker_runtime.Str(now_iso),
                                @worker_runtime.Int(key_id),
                              ],
                            )
                            return Some({
                              id,
                              username,
                              card_style,
                              speech_lang,
                              auth_method: ApiKey,
                            })
                          }
                          None => ()
                        }
                      }
                    }
                    None => ()
                  }
                None => ()
              }
            None => ()
          }
        None => ()
      }
    }
    None => ()
  }
  None
}

///|
pub async fn authenticate_request(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  req : @worker_runtime.HttpRequest,
) -> AuthUser? {
  let auth_header = req.header("authorization")
  let x_api_key = req.header("x-api-key")
  let query_token = match req.query_param("token") {
    Some(t) => if t.length() > 0 { Some(t) } else { req.query_param("api_key") }
    None => req.query_param("api_key")
  }
  let token = @worker_logic.extract_bearer_token(
    auth_header, x_api_key, query_token,
  )
  match token {
    Some(t) => if t.length() > 0 { return authenticate_with_token(sql, env, t) }
    None => ()
  }
  match req.cookie(SESSION_COOKIE) {
    Some(session_cookie) =>
      match verify_session_token(sql, env, session_cookie) {
        Some(user_id) =>
          match fetch_user_by_id(sql, user_id) {
            Some((id, username, card_style, speech_lang)) =>
              return Some({
                id,
                username,
                card_style,
                speech_lang,
                auth_method: Session,
              })
            None => ()
          }
        None => ()
      }
    None => ()
  }
  None
}
