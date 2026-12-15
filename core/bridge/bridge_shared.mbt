///|
pub fn utf8_byte_length(text : String) -> Int32 {
  @utf8.encode(text).length()
}

///|
fn ok_json(data : Json) -> String {
  let m : Map[String, Json] = Map([])
  m.set("ok", Json::boolean(true))
  m.set("data", data)
  Json::object(m).stringify()
}

///|
fn err_json(message : String) -> String {
  let m : Map[String, Json] = Map([])
  m.set("ok", Json::boolean(false))
  m.set("error", Json::string(message))
  Json::object(m).stringify()
}

///|
fn strings_json(items : Array[String]) -> Json {
  Json::array(items.map(fn(s) { Json::string(s) }))
}

///|
fn cards_json(cards : Array[@types.CardRecord]) -> Json {
  Json::array(cards.map(fn(card) { card.to_wire_json() }))
}

///|
fn get_bool_default(
  obj : Map[String, Json],
  key : String,
  default : Bool,
) -> Bool {
  @types.json_get_bool(obj, key).unwrap_or(default)
}

///|
fn get_int_default(
  obj : Map[String, Json],
  key : String,
  default : Int32,
) -> Int32 {
  @types.json_get_int(obj, key).unwrap_or(default)
}

///|
fn get_int64_default(
  obj : Map[String, Json],
  key : String,
  default : Int64,
) -> Int64 {
  @types.json_get_int64(obj, key).unwrap_or(default)
}

///|
fn get_string_array_default(
  obj : Map[String, Json],
  key : String,
) -> Array[String] {
  @types.json_get_string_array(obj, key).unwrap_or([])
}

///|
fn card_from_obj(obj : Map[String, Json], key : String) -> @types.CardRecord? {
  match obj.get(key) {
    Some(v) => @types.card_record_from_json(v)
    None => None
  }
}

///|
fn parse_cards(
  obj : Map[String, Json],
  key : String,
) -> Result[Array[@types.CardRecord], String] {
  match obj.get(key) {
    None => Ok([])
    Some(Array(items)) => {
      let out : Array[@types.CardRecord] = []
      for item in items {
        match @types.card_record_from_json(item) {
          Some(card) => out.push(card)
          None => return Err("Invalid card in " + key + ".")
        }
      }
      Ok(out)
    }
    Some(_) => Err("Invalid " + key + ".")
  }
}

///|
fn parse_mutations(
  obj : Map[String, Json],
  key : String,
) -> Result[Array[@types.PendingMutation], String] {
  match obj.get(key) {
    None => Ok([])
    Some(Array(items)) => {
      let out : Array[@types.PendingMutation] = []
      for item in items {
        match @types.pending_mutation_from_json(item) {
          Some(mutation) => out.push(mutation)
          None => return Err("Invalid mutation in " + key + ".")
        }
      }
      Ok(out)
    }
    Some(_) => Err("Invalid " + key + ".")
  }
}

///|
fn parse_reviews(
  obj : Map[String, Json],
  key : String,
) -> Result[Array[@types.PendingReview], String] {
  match obj.get(key) {
    None => Ok([])
    Some(Array(items)) => {
      let out : Array[@types.PendingReview] = []
      for item in items {
        match @types.pending_review_from_json(item) {
          Some(review) => out.push(review)
          None => return Err("Invalid review in " + key + ".")
        }
      }
      Ok(out)
    }
    Some(_) => Err("Invalid " + key + ".")
  }
}

///|
fn mutation_from_obj(
  obj : Map[String, Json],
  key : String,
) -> @types.PendingMutation? {
  match obj.get(key) {
    Some(v) => @types.pending_mutation_from_json(v)
    None => None
  }
}

///|
fn rating_from_obj(obj : Map[String, Json], key : String) -> @types.Rating? {
  match @types.json_get_string(obj, key) {
    Some(s) => @types.parse_rating_name(s)
    None => None
  }
}

///|
fn parse_config(obj : Map[String, Json]) -> @types.PracticeConfig {
  let config_json = match obj.get("config") {
    Some(v) => v
    None => Json::null()
  }
  @types.PracticeConfig::from_json(config_json)
}

///|
fn session_item_to_json(item : @practice.SessionItem) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("card_uuid", Json::string(item.card_uuid))
  m.set("reversed", Json::boolean(item.reversed))
  m.set("choice", Json::boolean(item.choice))
  Json::object(m)
}

///|
fn study_session_to_json(session : @practice.StudySession) -> Json {
  let m : Map[String, Json] = Map([])
  m.set(
    "items",
    Json::array(session.items.map(fn(item) { session_item_to_json(item) })),
  )
  m.set("tags", strings_json(session.tags))
  m.set("again_count", Json::number(session.again_count.to_double()))
  m.set("hard_count", Json::number(session.hard_count.to_double()))
  m.set("good_count", Json::number(session.good_count.to_double()))
  m.set("easy_count", Json::number(session.easy_count.to_double()))
  m.set("finished", Json::boolean(session.finished))
  Json::object(m)
}

///|
fn study_session_from_json(j : Json) -> @practice.StudySession? {
  let obj = match j {
    Object(m) => m
    _ => return None
  }
  let items : Array[@practice.SessionItem] = []
  match obj.get("items") {
    Some(Array(arr)) =>
      for entry in arr {
        let im = match entry {
          Object(m) => m
          _ => return None
        }
        let card_uuid = @types.json_get_string(im, "card_uuid").unwrap_or("")
        let reversed = @types.json_get_bool(im, "reversed").unwrap_or(false)
        let choice = @types.json_get_bool(im, "choice").unwrap_or(false)
        items.push({ card_uuid, reversed, choice, })
      }
    _ => return None
  }
  let tags = @types.json_get_string_array(obj, "tags").unwrap_or([])
  Some({
    items,
    tags,
    again_count: get_int_default(obj, "again_count", 0),
    hard_count: get_int_default(obj, "hard_count", 0),
    good_count: get_int_default(obj, "good_count", 0),
    easy_count: get_int_default(obj, "easy_count", 0),
    finished: get_bool_default(obj, "finished", items.length() == 0),
  })
}

///|
fn parse_activity(
  obj : Map[String, Json],
  key : String,
) -> Result[Array[@types.DailyActivity], String] {
  match obj.get(key) {
    None => Ok([])
    Some(Array(items)) => {
      let out : Array[@types.DailyActivity] = []
      for item in items {
        let m = match item {
          Object(m) => m
          _ => return Err("Invalid activity entry.")
        }
        let date = match @types.json_get_string(m, "date") {
          Some(v) => v
          None => return Err("Invalid activity entry.")
        }
        let count = get_int_default(m, "count", 0)
        out.push({ date, count, })
      }
      Ok(out)
    }
    Some(_) => Err("Invalid " + key + ".")
  }
}

///|
fn put_context_patch(
  m : Map[String, Json],
  patch : @types.ContextPatch,
) -> Unit {
  match patch {
    @types.Omit => {
      m.set("context_mode", Json::string("omit"))
      m.set("context", Json::null())
    }
    @types.Clear => {
      m.set("context_mode", Json::string("clear"))
      m.set("context", Json::null())
    }
    @types.Set(s) => {
      m.set("context_mode", Json::string("set"))
      m.set("context", Json::string(s))
    }
  }
}

///|
fn optional_string_json(value : String?) -> Json {
  match value {
    Some(s) => Json::string(s)
    None => Json::null()
  }
}

///|
fn body_json(obj : Map[String, Json]) -> Result[Json, String] {
  match obj.get("body") {
    None => Err("Missing body.")
    Some(String(s)) => {
      let parsed = @json.parse(s) catch {
        _ => return Err("Invalid JSON body.")
      }
      Ok(parsed)
    }
    Some(v) => Ok(v)
  }
}

///|
fn chat_snapshot_to_json(snapshot : @types.ChatCardSnapshot) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("front", Json::string(snapshot.front))
  m.set("back", Json::string(snapshot.back))
  m.set("tags", strings_json(snapshot.tags))
  m.set("context", optional_string_json(snapshot.context))
  Json::object(m)
}

///|
fn chat_message_to_json(message : @types.ChatMessage) -> Json {
  let m : Map[String, Json] = Map([])
  m.set(
    "role",
    Json::string(
      match message.role {
        @types.User => "user"
        @types.Assistant => "assistant"
      },
    ),
  )
  m.set("content", Json::string(message.content))
  Json::object(m)
}

///|
fn chat_request_to_json(req : @types.ChatRequest) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("card_uuid", optional_string_json(req.card_uuid))
  m.set(
    "card_snapshot",
    match req.card_snapshot {
      Some(snapshot) => chat_snapshot_to_json(snapshot)
      None => Json::null()
    },
  )
  m.set(
    "messages",
    Json::array(req.messages.map(fn(message) { chat_message_to_json(message) })),
  )
  Json::object(m)
}

///|
fn parse_card_draft(
  obj : Map[String, Json],
  key : String,
) -> Result[@client_store.CardDraft, String] {
  match obj.get(key) {
    Some(Object(m)) =>
      Ok({
        uuid: @types.json_get_string(m, "uuid").unwrap_or(""),
        front: @types.json_get_string(m, "front").unwrap_or(""),
        back: @types.json_get_string(m, "back").unwrap_or(""),
        tags: @types.json_get_string_array(m, "tags").unwrap_or([]),
        context: @types.json_get_string(m, "context"),
        flagged: @types.json_get_bool(m, "flagged").unwrap_or(false),
      })
    _ => Err("Missing or invalid " + key + ".")
  }
}

///|
fn coord_from_obj(
  obj : Map[String, Json],
  key : String,
) -> @client_store.SyncCoordinator {
  let m = match obj.get(key) {
    Some(Object(m)) => m
    _ => return { in_flight: false, sync_again: false, fresh_requested: false, }
  }
  {
    in_flight: get_bool_default(m, "in_flight", false),
    sync_again: get_bool_default(m, "sync_again", false),
    fresh_requested: get_bool_default(m, "fresh_requested", false),
  }
}

///|
fn sync_start_decision_json(decision : @client_store.SyncStartDecision) -> Json {
  let m : Map[String, Json] = Map([])
  match decision {
    @client_store.StartNow(coord) => {
      m.set("action", Json::string("start_now"))
      m.set("state", coord.to_wire_json())
    }
    @client_store.WaitInFlight(coord) => {
      m.set("action", Json::string("wait_in_flight"))
      m.set("state", coord.to_wire_json())
    }
  }
  Json::object(m)
}

///|
fn sync_finish_decision_json(
  decision : @client_store.SyncFinishDecision,
) -> Json {
  let m : Map[String, Json] = Map([])
  match decision {
    @client_store.Done(coord) => {
      m.set("action", Json::string("done"))
      m.set("state", coord.to_wire_json())
    }
    @client_store.RunAgain(coord) => {
      m.set("action", Json::string("run_again"))
      m.set("state", coord.to_wire_json())
    }
  }
  Json::object(m)
}

///|
fn chat_guard_json(result : @client_store.ChatGuardResult) -> Json {
  let m : Map[String, Json] = Map([])
  match result {
    @client_store.Proceed => m.set("status", Json::string("proceed"))
    @client_store.NeedsSync => m.set("status", Json::string("needs_sync"))
    @client_store.BlockedOffline =>
      m.set("status", Json::string("blocked_offline"))
    @client_store.BlockedError(message) => {
      m.set("status", Json::string("blocked_error"))
      m.set("error", Json::string(message))
    }
  }
  Json::object(m)
}

///|
fn mapped_api_error_json(error : @client_store.MappedApiError) -> Json {
  let m : Map[String, Json] = Map([])
  match error {
    @client_store.Unauthorized(message) => {
      m.set("kind", Json::string("unauthorized"))
      m.set("message", Json::string(message))
    }
    @client_store.ServerError(status, message) => {
      m.set("kind", Json::string("server_error"))
      m.set("status", Json::number(status.to_double()))
      m.set("message", Json::string(message))
    }
    @client_store.InvalidResponse(message) => {
      m.set("kind", Json::string("invalid_response"))
      m.set("message", Json::string(message))
    }
  }
  Json::object(m)
}

///|
pub fn dispatch(request_json : String) -> String {
  let parsed = @json.parse(request_json) catch {
    _ => return err_json("Invalid request JSON.")
  }
  let obj = match parsed {
    Object(m) => m
    _ => return err_json("Request must be a JSON object.")
  }
  let op = match @types.json_get_string(obj, "op") {
    Some(v) => v
    None => return err_json("Missing op.")
  }
  return match op {
    "normalize_tags" => {
      let tags = match @types.json_get_string_array(obj, "tags") {
        Some(v) => v
        None => return err_json("Missing or invalid tags.")
      }
      ok_json(strings_json(@types.normalize_tags(tags)))
    }
    "normalize_tags_csv" => {
      let csv = match @types.json_get_string(obj, "csv") {
        Some(v) => v
        None => return err_json("Missing or invalid csv.")
      }
      ok_json(strings_json(@types.normalize_tags_csv(csv)))
    }
    "normalize_context" =>
      match obj.get("context") {
        None | Some(Null) => ok_json(Json::null())
        Some(String(s)) =>
          ok_json(
            match @types.normalize_context(Some(s)) {
              Some(v) => Json::string(v)
              None => Json::null()
            },
          )
        Some(_) => err_json("Invalid context.")
      }
    "card_bucket" => {
      let card = match card_from_obj(obj, "card") {
        Some(c) => c
        None => return err_json("Missing or invalid card.")
      }
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      ok_json(Json::string(@types.card_bucket(card, now_ms).to_wire()))
    }
    "parse_rating" => {
      let input = match @types.json_get_string(obj, "input") {
        Some(v) => v
        None => return err_json("Missing or invalid input.")
      }
      match @types.parse_rating_name(input) {
        Some(rating) => ok_json(Json::string(rating.to_wire()))
        None => ok_json(Json::null())
      }
    }
    "fsrs_outcomes" => {
      let card = match card_from_obj(obj, "card") {
        Some(c) => c
        None => return err_json("Missing or invalid card.")
      }
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      ok_json(cards_json(@fsrs.outcomes(card, now_ms)))
    }
    "fsrs_rate" => {
      let card = match card_from_obj(obj, "card") {
        Some(c) => c
        None => return err_json("Missing or invalid card.")
      }
      let rating = match rating_from_obj(obj, "rating") {
        Some(r) => r
        None => return err_json("Missing or invalid rating.")
      }
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      ok_json(@fsrs.apply_fsrs_rating(card, rating, now_ms).to_wire_json())
    }
    "fsrs_preview_intervals" => {
      let card = match card_from_obj(obj, "card") {
        Some(c) => c
        None => return err_json("Missing or invalid card.")
      }
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      let intervals = @fsrs.preview_intervals(card, now_ms)
      let out : Map[String, Json] = Map([])
      for key in intervals.keys() {
        match intervals.get(key) {
          Some(value) => out.set(key, Json::string(value))
          None => ()
        }
      }
      ok_json(Json::object(out))
    }
    "fsrs_format_days" => {
      let days = get_int_default(obj, "days", 0)
      ok_json(Json::string(@fsrs.format_days(days)))
    }
    "starter_deck" => {
      let cards = @starter.mexico_starter_cards()
      ok_json(Json::array(cards.map(fn(card) { card.to_wire_json() })))
    }
    "choice_is_short" => {
      let text = match @types.json_get_string(obj, "text") {
        Some(v) => v
        None => return err_json("Missing or invalid text.")
      }
      ok_json(Json::boolean(@choices.is_short_answer(text)))
    }
    "choice_build_options" => {
      let card = match card_from_obj(obj, "card") {
        Some(c) => c
        None => return err_json("Missing or invalid card.")
      }
      let pool = match parse_cards(obj, "pool") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let reversed = get_bool_default(obj, "reversed", false)
      let seed = get_int64_default(obj, "seed", 0L)
      match @choices.build_choice_options(card, pool, reversed, seed) {
        Some(options) =>
          ok_json(
            Json::array(options.map(fn(option) { option.to_wire_json() })),
          )
        None => ok_json(Json::null())
      }
    }
    "practice_ready_count" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let config = parse_config(obj)
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      ok_json(
        Json::number(@practice.ready_count(cards, config, now_ms).to_double()),
      )
    }
    "practice_select" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let config = parse_config(obj)
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      let ahead = get_bool_default(obj, "ahead", false)
      let seed = get_int64_default(obj, "seed", 0L)
      let selected = @practice.select_practice_cards(
        cards, config, now_ms, ahead, seed,
      )
      ok_json(cards_json(selected))
    }
    "practice_build_session" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let config = parse_config(obj)
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      let ahead = get_bool_default(obj, "ahead", false)
      let seed = get_int64_default(obj, "seed", 0L)
      let session = @practice.build_study_session(
        cards, config, now_ms, ahead, seed,
      )
      ok_json(study_session_to_json(session))
    }
    "practice_advance_session" => {
      let session_json = match obj.get("session") {
        Some(v) => v
        None => return err_json("Missing session.")
      }
      let session = match study_session_from_json(session_json) {
        Some(s) => s
        None => return err_json("Invalid session.")
      }
      let rating = match rating_from_obj(obj, "rating") {
        Some(r) => r
        None => return err_json("Missing or invalid rating.")
      }
      ok_json(study_session_to_json(session.advance(rating)))
    }
    "search_filter_cards" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let query = @types.json_get_string(obj, "query").unwrap_or("")
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      ok_json(cards_json(@practice.filter_cards_search(cards, query, now_ms)))
    }
    "compute_tag_summaries" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      let sort_by_ready = get_bool_default(obj, "sort_by_ready", false)
      let tags = @practice.compute_tag_summaries(cards, now_ms, sort_by_ready~)
      ok_json(Json::array(tags.map(fn(tag) { tag.to_wire_json() })))
    }
    "sync_apply_mutation" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let mutation = match mutation_from_obj(obj, "mutation") {
        Some(m) => m
        None => return err_json("Missing or invalid mutation.")
      }
      ok_json(cards_json(@sync.apply_mutation(cards, mutation)))
    }
    "sync_replay_pending" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let mutations = match parse_mutations(obj, "mutations") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let reviews = match parse_reviews(obj, "reviews") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let fallback_now_ms = get_int64_default(obj, "fallback_now_ms", 0L)
      let replayed = @sync.replay_pending_changes(
        cards, mutations, reviews, @fsrs.apply_fsrs_rating, fallback_now_ms,
      )
      ok_json(cards_json(replayed))
    }
    "sync_reconcile" => {
      let server_cards = match parse_cards(obj, "server_cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let sent_mutation_ids = get_string_array_default(obj, "sent_mutation_ids")
      let sent_review_ids = get_string_array_default(obj, "sent_review_ids")
      let all_pending_mutations = match
        parse_mutations(obj, "all_pending_mutations") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let all_pending_reviews = match
        parse_reviews(obj, "all_pending_reviews") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let fallback_now_ms = get_int64_default(obj, "fallback_now_ms", 0L)
      let (cards, remaining_mutations, remaining_reviews) = @sync.reconcile_sync(
        server_cards, sent_mutation_ids, sent_review_ids, all_pending_mutations,
        all_pending_reviews, @fsrs.apply_fsrs_rating, fallback_now_ms,
      )
      let out : Map[String, Json] = Map([])
      out.set("cards", cards_json(cards))
      out.set(
        "remaining_mutations",
        Json::array(remaining_mutations.map(fn(m) { m.to_wire_json() })),
      )
      out.set(
        "remaining_reviews",
        Json::array(remaining_reviews.map(fn(r) { r.to_wire_json() })),
      )
      ok_json(Json::object(out))
    }
    "compute_study_stats" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let activity = match parse_activity(obj, "activity") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      let stats = @sync.compute_study_stats(cards, activity, now_ms)
      ok_json(stats.to_wire_json())
    }
    "validate_server_url" => {
      let input = @types.json_get_string(obj, "input").unwrap_or("")
      match @sync.validate_server_url(input) {
        Some(url) => ok_json(Json::string(url))
        None => ok_json(Json::null())
      }
    }
    "build_mcp_config" => {
      let base_url = @types.json_get_string(obj, "base_url").unwrap_or("")
      let token = @types.json_get_string(obj, "token").unwrap_or("")
      ok_json(Json::string(@sync.build_mcp_config(base_url, token)))
    }
    "format_clipboard_card" => {
      let card = match card_from_obj(obj, "card") {
        Some(c) => c
        None => return err_json("Missing or invalid card.")
      }
      ok_json(Json::string(@sync.format_clipboard_card(card)))
    }
    "worker_validate_auth" => {
      let username = @types.json_get_string(obj, "username").unwrap_or("")
      let password = @types.json_get_string(obj, "password").unwrap_or("")
      let is_setup = get_bool_default(obj, "is_setup", false)
      match
        @worker_logic.validate_auth_credentials(username, password, is_setup) {
        Ok((u, p)) => {
          let m : Map[String, Json] = Map([])
          m.set("username", Json::string(u))
          m.set("password", Json::string(p))
          ok_json(Json::object(m))
        }
        Err(e) => err_json(e)
      }
    }
    "worker_validate_password_change" => {
      let current_pw = @types.json_get_string(obj, "current_pw").unwrap_or("")
      let new_pw = @types.json_get_string(obj, "new_pw").unwrap_or("")
      match @worker_logic.validate_password_change(current_pw, new_pw) {
        Ok(_) => ok_json(Json::boolean(true))
        Err(e) => err_json(e)
      }
    }
    "worker_validate_profile_patch" => {
      let card_style = @types.json_get_string(obj, "card_style")
      let speech_lang = @types.json_get_string(obj, "speech_lang")
      let current_style = match @types.json_get_string(obj, "current_style") {
        Some(s) => @types.parse_card_style(s).unwrap_or(@types.Sans)
        None => @types.Sans
      }
      let current_lang = @types.json_get_string(obj, "current_lang").unwrap_or(
        "",
      )
      let (style, lang) = @worker_logic.validate_profile_patch(
        card_style, speech_lang, current_style, current_lang,
      )
      let m : Map[String, Json] = Map([])
      m.set("card_style", Json::string(style.to_wire()))
      m.set("speech_lang", Json::string(lang))
      ok_json(Json::object(m))
    }
    "worker_parse_card_create" => {
      let body = match body_json(obj) {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      match @worker_logic.parse_card_create_json(body) {
        Ok(card) => {
          let m : Map[String, Json] = Map([])
          m.set("uuid", optional_string_json(card.uuid))
          m.set("front", Json::string(card.front))
          m.set("back", Json::string(card.back))
          put_context_patch(m, card.context)
          m.set("tags", strings_json(card.tags))
          m.set("flagged", Json::boolean(card.flagged))
          ok_json(Json::object(m))
        }
        Err(e) => err_json(e)
      }
    }
    "worker_parse_card_patch" => {
      let body = match body_json(obj) {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      match @worker_logic.parse_card_patch_json(body) {
        Ok(card) => {
          let m : Map[String, Json] = Map([])
          m.set("uuid", optional_string_json(card.uuid))
          m.set("front", optional_string_json(card.front))
          m.set("back", optional_string_json(card.back))
          put_context_patch(m, card.context)
          m.set(
            "tags",
            match card.tags {
              Some(tags) => strings_json(tags)
              None => Json::null()
            },
          )
          m.set(
            "flagged",
            match card.flagged {
              Some(v) => Json::boolean(v)
              None => Json::null()
            },
          )
          ok_json(Json::object(m))
        }
        Err(e) => err_json(e)
      }
    }
    "worker_parse_sync_request" => {
      let body = match body_json(obj) {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      match @worker_logic.parse_sync_request_json(body) {
        Ok(req) => {
          let m : Map[String, Json] = Map([])
          m.set(
            "reviews",
            Json::array(req.reviews.map(fn(r) { r.to_wire_json() })),
          )
          m.set(
            "mutations",
            Json::array(
              req.mutations.map(fn(mutation) { mutation.to_wire_json() }),
            ),
          )
          ok_json(Json::object(m))
        }
        Err(e) => err_json(e)
      }
    }
    "worker_parse_chat_request" => {
      let body = match body_json(obj) {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      match @worker_logic.parse_chat_request_json(body) {
        Ok(req) => ok_json(chat_request_to_json(req))
        Err(e) => err_json(e)
      }
    }
    "worker_filter_and_paginate" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let search = @types.json_get_string(obj, "search")
      let or_tags = get_string_array_default(obj, "or_tags")
      let flagged = @types.json_get_bool(obj, "flagged")
      let status = @types.json_get_string(obj, "status").unwrap_or("all")
      let page = get_int_default(obj, "page", 1)
      let per_page = get_int_default(obj, "per_page", 50)
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      let result = @worker_logic.filter_and_paginate_cards(
        cards, search, or_tags, flagged, status, page, per_page, now_ms,
      )
      ok_json(result.to_wire_json())
    }
    "worker_select_due" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let limit = get_int_default(obj, "limit", 20)
      let tags = get_string_array_default(obj, "tags")
      let include_new = get_bool_default(obj, "include_new", false)
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      let result = @worker_logic.select_due_cards(
        cards, limit, tags, include_new, now_ms,
      )
      ok_json(result.to_wire_json())
    }
    "worker_format_markdown" => {
      let card = match card_from_obj(obj, "card") {
        Some(c) => c
        None => return err_json("Missing or invalid card.")
      }
      ok_json(Json::string(@worker_logic.format_card_markdown(card)))
    }
    "worker_check_review_timestamp" => {
      let last_reviewed = @types.json_get_string(obj, "last_reviewed")
      let requested = @types.json_get_string(obj, "requested_reviewed_at")
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      match
        @worker_logic.check_review_timestamp(last_reviewed, requested, now_ms) {
        @worker_logic.Proceed(reviewed_at_ms) => {
          let m : Map[String, Json] = Map([])
          m.set("status", Json::string("proceed"))
          m.set("reviewed_at_ms", Json::number(reviewed_at_ms.to_double()))
          m.set(
            "reviewed_at_iso",
            Json::string(@types.format_iso8601_ms(reviewed_at_ms)),
          )
          ok_json(Json::object(m))
        }
        @worker_logic.Stale => {
          let m : Map[String, Json] = Map([])
          m.set("status", Json::string("stale"))
          ok_json(Json::object(m))
        }
      }
    }
    "worker_extract_bearer" => {
      let auth_header = @types.json_get_string(obj, "auth_header")
      let x_api_key = @types.json_get_string(obj, "x_api_key")
      let query_token = @types.json_get_string(obj, "query_token")
      let token = @worker_logic.extract_bearer_token(
        auth_header, x_api_key, query_token,
      )
      ok_json(optional_string_json(token))
    }
    "worker_parse_api_key_lookup" => {
      let token = @types.json_get_string(obj, "token").unwrap_or("")
      let lookup = @worker_logic.parse_api_key_lookup(token)
      ok_json(optional_string_json(lookup))
    }
    "worker_validate_session_payload" => {
      let payload_json = @types.json_get_string(obj, "payload_json").unwrap_or(
        "",
      )
      let now_sec = get_int64_default(obj, "now_sec", 0L)
      match @worker_logic.validate_session_payload(payload_json, now_sec) {
        Some(uid) => ok_json(Json::number(uid.to_double()))
        None => ok_json(Json::null())
      }
    }
    "worker_parse_pbkdf2" => {
      let stored = @types.json_get_string(obj, "stored").unwrap_or("")
      match @worker_logic.parse_pbkdf2_hash(stored) {
        Some((iterations, salt_hex, hash_hex)) => {
          let m : Map[String, Json] = Map([])
          m.set("iterations", Json::number(iterations.to_double()))
          m.set("salt_hex", Json::string(salt_hex))
          m.set("hash_hex", Json::string(hash_hex))
          ok_json(Json::object(m))
        }
        None => ok_json(Json::null())
      }
    }
    "worker_build_chat_prompt" => {
      let card_json = @types.json_get_string(obj, "card_json").unwrap_or("")
      ok_json(Json::string(@worker_logic.build_chat_system_prompt(card_json)))
    }
    "worker_parse_ai_response" => {
      let raw_json = @types.json_get_string(obj, "raw_json").unwrap_or("")
      let fallback_id_prefix = @types.json_get_string(obj, "fallback_id_prefix").unwrap_or(
        "call_",
      )
      match
        @worker_logic.parse_workers_ai_response(raw_json, fallback_id_prefix) {
        Ok(completion) => ok_json(completion.to_wire_json())
        Err(e) => err_json(e)
      }
    }
    "worker_format_web_search" => {
      let raw_json = @types.json_get_string(obj, "raw_json").unwrap_or("")
      let limit = get_int_default(obj, "limit", 6)
      let (text, sources) = @worker_logic.format_web_search_results(
        raw_json, limit,
      )
      let source_jsons : Array[Json] = []
      for source in sources {
        let sm : Map[String, Json] = Map([])
        sm.set("title", Json::string(source.title))
        sm.set("url", Json::string(source.url))
        source_jsons.push(Json::object(sm))
      }
      let m : Map[String, Json] = Map([])
      m.set("text", Json::string(text))
      m.set("sources", Json::array(source_jsons))
      ok_json(Json::object(m))
    }
    "parse_markdown" => {
      let input = match @types.json_get_string(obj, "input") {
        Some(v) => v
        None => return err_json("Missing or invalid input.")
      }
      ok_json(@markdown.parse_markdown(input).to_wire_json())
    }
    "sanitize_url" => {
      let raw = @types.json_get_string(obj, "raw").unwrap_or("")
      match @markdown.sanitize_url(raw) {
        Some(url) => ok_json(Json::string(url))
        None => ok_json(Json::null())
      }
    }
    "store_build_create_card" => {
      let draft = match parse_card_draft(obj, "draft") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let mutation_id = @types.json_get_string(obj, "mutation_id").unwrap_or("")
      let now_iso = @types.json_get_string(obj, "now_iso").unwrap_or("")
      match @client_store.build_create_card_op(draft, mutation_id, now_iso) {
        Ok((card, mutation)) => {
          let m : Map[String, Json] = Map([])
          m.set("card", card.to_wire_json())
          m.set("mutation", mutation.to_wire_json())
          ok_json(Json::object(m))
        }
        Err(e) => err_json(e)
      }
    }
    "store_build_update_card" => {
      let previous = match card_from_obj(obj, "previous") {
        Some(v) => v
        None => return err_json("Missing or invalid previous.")
      }
      let draft = match parse_card_draft(obj, "draft") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let mutation_id = @types.json_get_string(obj, "mutation_id").unwrap_or("")
      let now_iso = @types.json_get_string(obj, "now_iso").unwrap_or("")
      match
        @client_store.build_update_card_op(
          previous, draft, mutation_id, now_iso,
        ) {
        Ok(Some((card, mutation))) => {
          let m : Map[String, Json] = Map([])
          m.set("changed", Json::boolean(true))
          m.set("card", card.to_wire_json())
          m.set("mutation", mutation.to_wire_json())
          ok_json(Json::object(m))
        }
        Ok(None) => {
          let m : Map[String, Json] = Map([])
          m.set("changed", Json::boolean(false))
          m.set("card", Json::null())
          m.set("mutation", Json::null())
          ok_json(Json::object(m))
        }
        Err(e) => err_json(e)
      }
    }
    "store_build_delete_cards" => {
      let cards = match parse_cards(obj, "cards") {
        Ok(v) => v
        Err(e) => return err_json(e)
      }
      let uuids = get_string_array_default(obj, "uuids")
      let mutation_ids = get_string_array_default(obj, "mutation_ids")
      let now_iso = @types.json_get_string(obj, "now_iso").unwrap_or("")
      let (remaining, mutations) = @client_store.build_delete_cards_ops(
        cards, uuids, mutation_ids, now_iso,
      )
      let m : Map[String, Json] = Map([])
      m.set("cards", cards_json(remaining))
      m.set(
        "mutations",
        Json::array(mutations.map(fn(entry) { entry.to_wire_json() })),
      )
      ok_json(Json::object(m))
    }
    "store_build_rate_card" => {
      let card = match card_from_obj(obj, "card") {
        Some(v) => v
        None => return err_json("Missing or invalid card.")
      }
      let rating = match @types.json_get_string(obj, "rating") {
        Some(s) =>
          match @types.parse_rating_name(s) {
            Some(r) => r
            None => @types.Again
          }
        None => @types.Again
      }
      let mode = match @types.json_get_string(obj, "mode") {
        Some(s) => @types.parse_review_mode(s)
        None => @types.Flashcard
      }
      let review_id = @types.json_get_string(obj, "review_id").unwrap_or("")
      let now_ms = get_int64_default(obj, "now_ms", 0L)
      let (updated, review) = @client_store.build_rate_card_op(
        card, rating, mode, review_id, now_ms,
      )
      let m : Map[String, Json] = Map([])
      m.set("card", updated.to_wire_json())
      m.set("review", review.to_wire_json())
      ok_json(Json::object(m))
    }
    "store_sync_request" => {
      let coord = coord_from_obj(obj, "coord")
      let fresh = get_bool_default(obj, "fresh", false)
      let decision = @client_store.SyncCoordinator::request_sync(coord, fresh)
      ok_json(sync_start_decision_json(decision))
    }
    "store_sync_finish" => {
      let coord = coord_from_obj(obj, "coord")
      let online = get_bool_default(obj, "online", false)
      let pending_count = get_int_default(obj, "pending_count", 0)
      let decision = @client_store.SyncCoordinator::finish_sync(
        coord, online, pending_count,
      )
      ok_json(sync_finish_decision_json(decision))
    }
    "store_check_server_switch" => {
      let current_server = @types.json_get_string(obj, "current_server").unwrap_or(
        "",
      )
      let target_server_raw = @types.json_get_string(obj, "target_server_raw").unwrap_or(
        "",
      )
      let pending_count = get_int_default(obj, "pending_count", 0)
      match
        @client_store.check_server_switch(
          current_server, target_server_raw, pending_count,
        ) {
        Ok(url) => ok_json(Json::string(url))
        Err(e) => err_json(e)
      }
    }
    "store_check_account_switch" => {
      let current_username = @types.json_get_string(obj, "current_username")
      let incoming_username = @types.json_get_string(obj, "incoming_username").unwrap_or(
        "",
      )
      let pending_count = get_int_default(obj, "pending_count", 0)
      match
        @client_store.check_account_switch(
          current_username, incoming_username, pending_count,
        ) {
        Ok(clear_cache) => {
          let m : Map[String, Json] = Map([])
          m.set("clear_cache", Json::boolean(clear_cache))
          ok_json(Json::object(m))
        }
        Err(e) => err_json(e)
      }
    }
    "store_check_chat_precondition" => {
      let online = get_bool_default(obj, "online", false)
      let signed_in = get_bool_default(obj, "signed_in", false)
      let pending_count = get_int_default(obj, "pending_count", 0)
      let last_sync_error = @types.json_get_string(obj, "last_sync_error")
      let result = @client_store.check_chat_precondition(
        online, signed_in, pending_count, last_sync_error,
      )
      ok_json(chat_guard_json(result))
    }
    "store_api_endpoint" => {
      let name = @types.json_get_string(obj, "name").unwrap_or("")
      let param = @types.json_get_string(obj, "param").unwrap_or("")
      match @client_store.api_endpoint(name, param~) {
        Some(spec) => ok_json(spec.to_wire_json())
        None => ok_json(Json::null())
      }
    }
    "store_map_http_error" => {
      let path = @types.json_get_string(obj, "path").unwrap_or("")
      let status = get_int_default(obj, "status", 0)
      let error_field = @types.json_get_string(obj, "error_field")
      let mapped = @client_store.map_http_error(path, status, error_field)
      ok_json(mapped_api_error_json(mapped))
    }
    _ => err_json("Unknown op: " + op)
  }
}
