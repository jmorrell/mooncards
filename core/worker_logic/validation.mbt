///|
pub fn validate_auth_credentials(
  username : String,
  password : String,
  is_setup : Bool,
) -> Result[(String, String), String] {
  let trimmed = username.trim().to_owned()
  if is_setup {
    if trimmed.length() < 2 || trimmed.length() > 64 {
      return Err("Username must be 2–64 characters.")
    }
    if password.length() < 6 {
      return Err("Password must be at least 6 characters.")
    }
  } else {
    if trimmed.length() == 0 {
      return Err("Username is required.")
    }
    if password.trim().length() == 0 {
      return Err("Password is required.")
    }
  }
  Ok((trimmed, password))
}

///|
pub fn validate_password_change(
  current_pw : String,
  new_pw : String,
) -> Result[Unit, String] {
  if current_pw.length() == 0 {
    return Err("Current password is required.")
  }
  if new_pw.length() < 6 {
    return Err("New password must be at least 6 characters.")
  }
  Ok(())
}

///|
pub fn validate_profile_patch(
  card_style : String?,
  speech_lang : String?,
  current_style : @types.CardStyle,
  current_lang : String,
) -> (@types.CardStyle, String) {
  let style = match card_style {
    Some(raw) =>
      match raw {
        "sans" => @types.Sans
        "serif" => @types.Serif
        "mono" => @types.Mono
        _ => current_style
      }
    None => current_style
  }
  let lang = match speech_lang {
    Some(raw) => {
      let trimmed = raw.trim().to_owned()
      if trimmed.length() == 0 {
        current_lang
      } else if trimmed.length() > 20 {
        trimmed[:20].to_owned()
      } else {
        trimmed
      }
    }
    None => current_lang
  }
  (style, lang)
}

///|
#derive(Eq, Debug)
pub(all) struct ValidatedCardCreate {
  uuid : String?
  front : String
  back : String
  context : @types.ContextPatch
  tags : Array[String]
  flagged : Bool
}

///|
#derive(Eq, Debug)
pub(all) struct ValidatedCardPatch {
  uuid : String?
  front : String?
  back : String?
  context : @types.ContextPatch
  tags : Array[String]?
  flagged : Bool?
}

///|
fn parse_context_patch_value(
  obj : Map[String, Json],
) -> Result[@types.ContextPatch, String] {
  match obj.get("context") {
    None => Ok(@types.Omit)
    Some(Null) => Ok(@types.Clear)
    Some(String(s)) =>
      match @types.normalize_context(Some(s)) {
        Some(clean) => Ok(@types.Set(clean))
        None => Ok(@types.Clear)
      }
    Some(_) => Err("Invalid card context.")
  }
}

///|
fn parse_tags_value(v : Json) -> Result[Array[String], String] {
  match v {
    String(s) => Ok(@types.normalize_tags_csv(s))
    Array(items) => {
      let raw : Array[String] = []
      for item in items {
        match item {
          String(s) => raw.push(s)
          _ => return Err("Invalid card tags.")
        }
      }
      Ok(@types.normalize_tags(raw))
    }
    _ => Err("Invalid card tags.")
  }
}

///|
fn parse_optional_uuid(obj : Map[String, Json]) -> Result[String?, String] {
  match obj.get("uuid") {
    None => Ok(None)
    Some(String(s)) => {
      let trimmed = s.trim().to_owned()
      if trimmed.length() == 0 {
        Err("Invalid card UUID.")
      } else {
        Ok(Some(trimmed))
      }
    }
    Some(_) => Err("Invalid card UUID.")
  }
}

///|
fn parse_required_card_text(
  obj : Map[String, Json],
  key : String,
) -> Result[String, String] {
  match obj.get(key) {
    Some(String(s)) => {
      let trimmed = s.trim().to_owned()
      if trimmed.length() == 0 {
        Err("Invalid card. Both front and back are required.")
      } else {
        Ok(trimmed)
      }
    }
    _ => Err("Invalid card. Both front and back are required.")
  }
}

///|
pub fn parse_card_create_json(j : Json) -> Result[ValidatedCardCreate, String] {
  let obj = match j {
    Object(m) => m
    _ => return Err("Invalid card. Both front and back are required.")
  }
  let front = match parse_required_card_text(obj, "front") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let back = match parse_required_card_text(obj, "back") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let context = match parse_context_patch_value(obj) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let tags = match obj.get("tags") {
    None => []
    Some(v) =>
      match parse_tags_value(v) {
        Ok(ts) => ts
        Err(e) => return Err(e)
      }
  }
  let flagged = match obj.get("flagged") {
    None => false
    Some(True) => true
    Some(False) => false
    Some(_) => return Err("Invalid card flagged value.")
  }
  let uuid = match parse_optional_uuid(obj) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  Ok({ uuid, front, back, context, tags, flagged, })
}

///|
pub fn parse_card_patch_json(j : Json) -> Result[ValidatedCardPatch, String] {
  let obj = match j {
    Object(m) => m
    _ => return Err("Invalid card update.")
  }
  let uuid = match parse_optional_uuid(obj) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let front = match obj.get("front") {
    None => None
    Some(String(s)) => {
      let trimmed = s.trim().to_owned()
      if trimmed.length() == 0 {
        return Err("Invalid card update.")
      }
      Some(trimmed)
    }
    Some(_) => return Err("Invalid card update.")
  }
  let back = match obj.get("back") {
    None => None
    Some(String(s)) => {
      let trimmed = s.trim().to_owned()
      if trimmed.length() == 0 {
        return Err("Invalid card update.")
      }
      Some(trimmed)
    }
    Some(_) => return Err("Invalid card update.")
  }
  let context = match parse_context_patch_value(obj) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let tags = match obj.get("tags") {
    None => None
    Some(v) =>
      match parse_tags_value(v) {
        Ok(ts) => Some(ts)
        Err(e) => return Err(e)
      }
  }
  let flagged = match obj.get("flagged") {
    None => None
    Some(True) => Some(true)
    Some(False) => Some(false)
    Some(_) => return Err("Invalid card update.")
  }
  Ok({ uuid, front, back, context, tags, flagged, })
}

///|
fn parse_optional_string_field(
  obj : Map[String, Json],
  key : String,
) -> Result[String?, String] {
  match obj.get(key) {
    None => Ok(None)
    Some(String(s)) => Ok(Some(s))
    Some(_) => Err("Invalid sync payload or card context.")
  }
}

///|
fn parse_optional_tags_field(
  obj : Map[String, Json],
  key : String,
) -> Result[Array[String]?, String] {
  match obj.get(key) {
    None => Ok(None)
    Some(Array(items)) => {
      let out : Array[String] = []
      for item in items {
        match item {
          String(s) => out.push(s)
          _ => return Err("Invalid sync payload or card context.")
        }
      }
      Ok(Some(out))
    }
    Some(_) => Err("Invalid sync payload or card context.")
  }
}

///|
fn parse_optional_bool_field(
  obj : Map[String, Json],
  key : String,
) -> Result[Bool?, String] {
  match obj.get(key) {
    None => Ok(None)
    Some(True) => Ok(Some(true))
    Some(False) => Ok(Some(false))
    Some(_) => Err("Invalid sync payload or card context.")
  }
}

///|
fn parse_sync_mutation(j : Json) -> Result[@types.PendingMutation, String] {
  let obj = match j {
    Object(m) => m
    _ => return Err("Invalid sync payload or card context.")
  }
  // Validate the shape of known fields before delegating to the shared codec.
  match obj.get("context") {
    None | Some(Null) | Some(String(_)) => ()
    Some(_) => return Err("Invalid sync payload or card context.")
  }
  match parse_optional_string_field(obj, "id") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match parse_optional_string_field(obj, "type") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match parse_optional_string_field(obj, "card_uuid") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match parse_optional_string_field(obj, "front") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match parse_optional_string_field(obj, "back") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match parse_optional_string_field(obj, "timestamp") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match parse_optional_tags_field(obj, "tags") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match parse_optional_bool_field(obj, "flagged") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match @types.pending_mutation_from_json(j) {
    Some(m) => Ok(m)
    None => Err("Invalid sync payload or card context.")
  }
}

///|
fn parse_sync_review(j : Json) -> Result[@types.PendingReview, String] {
  let obj = match j {
    Object(m) => m
    _ => return Err("Invalid sync payload or card context.")
  }
  // PendingReview's required fields must be present strings.
  match obj.get("client_review_id") {
    Some(String(_)) => ()
    _ => return Err("Invalid sync payload or card context.")
  }
  match obj.get("card_uuid") {
    Some(String(_)) => ()
    _ => return Err("Invalid sync payload or card context.")
  }
  match obj.get("rating") {
    Some(String(_)) => ()
    _ => return Err("Invalid sync payload or card context.")
  }
  match parse_optional_string_field(obj, "mode") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match parse_optional_string_field(obj, "reviewed_at") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match @types.pending_review_from_json(j) {
    Some(r) => Ok(r)
    None => Err("Invalid sync payload or card context.")
  }
}

///|
fn compare_lex_validation(a : String, b : String) -> Int32 {
  let ca = a.iter().collect()
  let cb = b.iter().collect()
  let n = if ca.length() < cb.length() { ca.length() } else { cb.length() }
  for i = 0; i < n; i = i + 1 {
    if ca[i] < cb[i] {
      return -1
    } else if ca[i] > cb[i] {
      return 1
    }
  }
  ca.length().compare(cb.length())
}

///|
fn stable_sort_mutations_by_timestamp(
  items : Array[@types.PendingMutation],
) -> Array[@types.PendingMutation] {
  let out = items.copy()
  for i = 1; i < out.length(); i = i + 1 {
    let current = out[i]
    let mut j = i - 1
    while j >= 0 &&
          compare_lex_validation(out[j].timestamp, current.timestamp) > 0 {
      out[j + 1] = out[j]
      j = j - 1
    }
    out[j + 1] = current
  }
  out
}

///|
fn stable_sort_reviews_by_time(
  items : Array[@types.PendingReview],
) -> Array[@types.PendingReview] {
  let out = items.copy()
  for i = 1; i < out.length(); i = i + 1 {
    let current = out[i]
    let mut j = i - 1
    while j >= 0 &&
          compare_lex_validation(out[j].reviewed_at, current.reviewed_at) > 0 {
      out[j + 1] = out[j]
      j = j - 1
    }
    out[j + 1] = current
  }
  out
}

///|
pub fn parse_sync_request_json(j : Json) -> Result[@types.SyncRequest, String] {
  let obj = match j {
    Object(m) => m
    _ => return Err("Invalid sync payload or card context.")
  }
  let mutations : Array[@types.PendingMutation] = []
  match obj.get("mutations") {
    None => ()
    Some(Array(items)) =>
      for item in items {
        match parse_sync_mutation(item) {
          Ok(m) => mutations.push(m)
          Err(e) => return Err(e)
        }
      }
    Some(_) => return Err("Invalid sync payload or card context.")
  }
  let reviews : Array[@types.PendingReview] = []
  match obj.get("reviews") {
    None => ()
    Some(Array(items)) =>
      for item in items {
        match parse_sync_review(item) {
          Ok(r) => reviews.push(r)
          Err(e) => return Err(e)
        }
      }
    Some(_) => return Err("Invalid sync payload or card context.")
  }
  Ok({
    reviews: stable_sort_reviews_by_time(reviews),
    mutations: stable_sort_mutations_by_timestamp(mutations),
  })
}

///|
pub fn parse_chat_request_json(j : Json) -> Result[@types.ChatRequest, String] {
  let obj = match j {
    Object(m) => m
    _ => return Err("Send a valid card and a user message.")
  }
  let card_uuid = match obj.get("card_uuid") {
    None => None
    Some(String(s)) => {
      let trimmed = s.trim().to_owned()
      if trimmed.length() < 1 || trimmed.length() > 128 {
        return Err("Send a valid card and a user message.")
      }
      Some(trimmed)
    }
    Some(_) => return Err("Send a valid card and a user message.")
  }
  let card_snapshot = match obj.get("card_snapshot") {
    None => None
    Some(Object(m)) => {
      let front = match m.get("front") {
        Some(String(s)) =>
          if s.length() > 32000 {
            return Err("Send a valid card and a user message.")
          } else {
            s
          }
        _ => return Err("Send a valid card and a user message.")
      }
      let back = match m.get("back") {
        Some(String(s)) =>
          if s.length() > 32000 {
            return Err("Send a valid card and a user message.")
          } else {
            s
          }
        _ => return Err("Send a valid card and a user message.")
      }
      let tags = match m.get("tags") {
        Some(Array(items)) => {
          if items.length() > 100 {
            return Err("Send a valid card and a user message.")
          }
          let out : Array[String] = []
          for item in items {
            match item {
              String(s) =>
                if s.length() > 256 {
                  return Err("Send a valid card and a user message.")
                } else {
                  out.push(s)
                }
              _ => return Err("Send a valid card and a user message.")
            }
          }
          out
        }
        _ => return Err("Send a valid card and a user message.")
      }
      let context = match m.get("context") {
        None | Some(Null) => None
        Some(String(s)) =>
          if s.length() > 16000 {
            return Err("Send a valid card and a user message.")
          } else {
            Some(s)
          }
        Some(_) => return Err("Send a valid card and a user message.")
      }
      let snap : @types.ChatCardSnapshot = { front, back, tags, context, }
      Some(snap)
    }
    Some(_) => return Err("Send a valid card and a user message.")
  }
  let messages = match obj.get("messages") {
    Some(Array(items)) => {
      if items.length() < 1 || items.length() > 24 {
        return Err("Send a valid card and a user message.")
      }
      let out : Array[@types.ChatMessage] = []
      for item in items {
        let mo = match item {
          Object(m) => m
          _ => return Err("Send a valid card and a user message.")
        }
        let role = match mo.get("role") {
          Some(String("user")) => @types.User
          Some(String("assistant")) => @types.Assistant
          _ => return Err("Send a valid card and a user message.")
        }
        let content = match mo.get("content") {
          Some(String(s)) => {
            let trimmed = s.trim().to_owned()
            if trimmed.length() < 1 || trimmed.length() > 8000 {
              return Err("Send a valid card and a user message.")
            }
            trimmed
          }
          _ => return Err("Send a valid card and a user message.")
        }
        out.push({ role, content, })
      }
      out
    }
    _ => return Err("Send a valid card and a user message.")
  }
  let last_role_ok = match messages[messages.length() - 1].role {
    @types.User => true
    _ => false
  }
  if !last_role_ok {
    return Err("Send a valid card and a user message.")
  }
  Ok({ card_uuid, card_snapshot, messages, })
}
