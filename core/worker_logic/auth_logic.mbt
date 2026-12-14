///|
pub fn extract_bearer_token(
  auth_header : String?,
  x_api_key : String?,
  query_token : String?,
) -> String? {
  match auth_header {
    Some(auth) => {
      let lower = auth.to_lower()
      if lower.has_prefix("bearer ") {
        return Some(auth[7:].trim().to_owned())
      }
    }
    None => ()
  }
  match x_api_key {
    Some(key) => if key.length() > 0 { return Some(key.trim().to_owned()) }
    None => ()
  }
  match query_token {
    Some(tok) => if tok.length() > 0 { return Some(tok.trim().to_owned()) }
    None => ()
  }
  None
}

///|
fn is_hex_string(s : String) -> Bool {
  if s.length() == 0 {
    return false
  }
  for c in s.iter() {
    if !c.is_ascii_hexdigit() {
      return false
    }
  }
  true
}

///|
fn is_valid_even_hex(s : String) -> Bool {
  s.length() > 0 && s.length() % 2 == 0 && is_hex_string(s)
}

///|
pub fn parse_api_key_lookup(token : String) -> String? {
  let parts = token.split("_").collect()
  if parts.length() != 3 {
    return None
  }
  let prefix = parts[0].to_owned().to_lower()
  if prefix != "cc" && prefix != "mc" && prefix != "rc" {
    return None
  }
  let lookup = parts[1].to_owned()
  let secret = parts[2].to_owned()
  if !is_hex_string(lookup) || !is_hex_string(secret) {
    return None
  }
  Some(lookup.to_lower())
}

///|
pub fn validate_session_payload(
  payload_json : String,
  now_sec : Int64,
) -> Int32? {
  let parsed = @json.parse(payload_json) catch { _ => return None }
  let obj = match parsed {
    Object(m) => m
    _ => return None
  }
  let uid = match obj.get("uid") {
    Some(Number(n, ..)) =>
      if n <= 0.0 {
        return None
      } else {
        let v = n.to_int()
        if v <= 0 {
          return None
        }
        v
      }
    _ => return None
  }
  let exp = match obj.get("exp") {
    Some(Number(n, ..)) => n.to_int64()
    _ => return None
  }
  if exp < now_sec {
    return None
  }
  Some(uid)
}

///|
pub fn parse_pbkdf2_hash(stored : String) -> (Int32, String, String)? {
  let parts = stored.split("$").collect()
  if parts.length() != 4 {
    return None
  }
  if parts[0].to_owned() != "pbkdf2" {
    return None
  }
  let iter_str = parts[1].to_owned()
  let iterations = @string.parse_int(iter_str) catch { _ => return None }
  if iterations < 10000 {
    return None
  }
  let salt = parts[2].to_owned()
  let hash = parts[3].to_owned()
  if !is_valid_even_hex(salt) || !is_valid_even_hex(hash) {
    return None
  }
  Some((iterations, salt, hash))
}
