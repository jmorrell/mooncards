///|
/// Hand-written JSON wire codecs matching Moon Cards' snake_case REST / Sync / iOS schema.

///|
pub fn json_get_string(obj : Map[String, Json], key : String) -> String? {
  match obj.get(key) {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
pub fn json_get_bool(obj : Map[String, Json], key : String) -> Bool? {
  match obj.get(key) {
    Some(True) => Some(true)
    Some(False) => Some(false)
    _ => None
  }
}

///|
pub fn json_get_double(obj : Map[String, Json], key : String) -> Double? {
  match obj.get(key) {
    Some(Number(n, ..)) => Some(n)
    _ => None
  }
}

///|
pub fn json_get_int(obj : Map[String, Json], key : String) -> Int? {
  match obj.get(key) {
    Some(Number(n, ..)) => Some(n.to_int())
    _ => None
  }
}

///|
pub fn json_get_int64(obj : Map[String, Json], key : String) -> Int64? {
  match obj.get(key) {
    Some(Number(n, ..)) => Some(n.to_int64())
    Some(String(s)) => try Some(@string.parse_int64(s)) catch { _ => None }
    _ => None
  }
}

///|
pub fn json_get_string_array(
  obj : Map[String, Json],
  key : String,
) -> Array[String]? {
  match obj.get(key) {
    Some(Array(items)) => {
      let out : Array[String] = []
      for item in items {
        match item {
          String(s) => out.push(s)
          _ => ()
        }
      }
      Some(out)
    }
    _ => None
  }
}

///|
fn opt_string_json(v : String?) -> Json {
  match v {
    Some(s) => Json::string(s)
    None => Json::null()
  }
}

///|
pub fn CardRecord::to_wire_json(self : CardRecord) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("uuid", Json::string(self.uuid))
  m.set("front", Json::string(self.front))
  m.set("back", Json::string(self.back))
  m.set("context", opt_string_json(self.context))
  m.set("tags", Json::array(self.tags.map(fn(t) { Json::string(t) })))
  m.set("flagged", Json::boolean(self.flagged))
  m.set("fsrs_state", Json::number(self.fsrs_state.to_double()))
  m.set("stability", Json::number(self.stability))
  m.set("difficulty", Json::number(self.difficulty))
  m.set("elapsed_days", Json::number(self.elapsed_days.to_double()))
  m.set("scheduled_days", Json::number(self.scheduled_days.to_double()))
  m.set("learning_steps", Json::number(self.learning_steps.to_double()))
  m.set("reps", Json::number(self.reps.to_double()))
  m.set("lapses", Json::number(self.lapses.to_double()))
  m.set("last_reviewed", opt_string_json(self.last_reviewed))
  m.set("next_due", opt_string_json(self.next_due))
  m.set("times_reviewed", Json::number(self.times_reviewed.to_double()))
  m.set(
    "last_rating",
    match self.last_rating {
      Some(r) => Json::string(r.to_wire())
      None => Json::null()
    },
  )
  m.set("created_at", Json::string(self.created_at))
  m.set("updated_at", Json::string(self.updated_at))
  match self.deleted_at {
    Some(d) => m.set("deleted_at", Json::string(d))
    None => ()
  }
  Json::object(m)
}

///|
pub fn card_record_from_json(j : Json) -> CardRecord? {
  let obj = match j {
    Object(m) => m
    _ => return None
  }
  let uuid = match json_get_string(obj, "uuid") {
    Some(v) => v
    None => return None
  }
  let front = match json_get_string(obj, "front") {
    Some(v) => v
    None => return None
  }
  let back = match json_get_string(obj, "back") {
    Some(v) => v
    None => return None
  }
  let tags = match json_get_string_array(obj, "tags") {
    Some(arr) => arr
    None => []
  }
  let last_rating = match json_get_string(obj, "last_rating") {
    Some(s) => parse_rating_name(s)
    None => None
  }
  Some({
    uuid,
    front,
    back,
    context: normalize_context(json_get_string(obj, "context")),
    tags,
    flagged: json_get_bool(obj, "flagged").unwrap_or(false),
    fsrs_state: json_get_int(obj, "fsrs_state").unwrap_or(0),
    stability: json_get_double(obj, "stability").unwrap_or(0.0),
    difficulty: json_get_double(obj, "difficulty").unwrap_or(0.0),
    elapsed_days: json_get_int(obj, "elapsed_days").unwrap_or(0),
    scheduled_days: json_get_int(obj, "scheduled_days").unwrap_or(0),
    learning_steps: json_get_int(obj, "learning_steps").unwrap_or(0),
    reps: json_get_int(obj, "reps").unwrap_or(0),
    lapses: json_get_int(obj, "lapses").unwrap_or(0),
    last_reviewed: json_get_string(obj, "last_reviewed"),
    next_due: json_get_string(obj, "next_due"),
    times_reviewed: json_get_int(obj, "times_reviewed").unwrap_or(0),
    last_rating,
    created_at: json_get_string(obj, "created_at").unwrap_or(""),
    updated_at: json_get_string(obj, "updated_at").unwrap_or(""),
    deleted_at: json_get_string(obj, "deleted_at"),
  })
}

///|
pub fn PendingReview::to_wire_json(self : PendingReview) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("client_review_id", Json::string(self.client_review_id))
  m.set("card_uuid", Json::string(self.card_uuid))
  m.set("rating", Json::string(self.rating.to_wire()))
  m.set("mode", Json::string(self.mode.to_wire()))
  m.set("reviewed_at", Json::string(self.reviewed_at))
  Json::object(m)
}

///|
pub fn pending_review_from_json(j : Json) -> PendingReview? {
  let obj = match j {
    Object(m) => m
    _ => return None
  }
  let client_review_id = match json_get_string(obj, "client_review_id") {
    Some(v) => v
    None => return None
  }
  let card_uuid = match json_get_string(obj, "card_uuid") {
    Some(v) => v
    None => return None
  }
  let rating = match json_get_string(obj, "rating") {
    Some(s) =>
      match parse_rating_name(s) {
        Some(r) => r
        None => return None
      }
    None => return None
  }
  let mode = match json_get_string(obj, "mode") {
    Some(s) => parse_review_mode(s)
    None => Flashcard
  }
  let reviewed_at = json_get_string(obj, "reviewed_at").unwrap_or("")
  Some({ client_review_id, card_uuid, rating, mode, reviewed_at })
}

///|
pub fn PendingMutation::to_wire_json(self : PendingMutation) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("id", Json::string(self.id))
  m.set("type", Json::string(self.kind.to_wire()))
  m.set("card_uuid", Json::string(self.card_uuid))
  match self.front {
    Some(v) => m.set("front", Json::string(v))
    None => ()
  }
  match self.back {
    Some(v) => m.set("back", Json::string(v))
    None => ()
  }
  match self.tags {
    Some(ts) => m.set("tags", Json::array(ts.map(fn(t) { Json::string(t) })))
    None => ()
  }
  match self.context {
    Omit => ()
    Clear => m.set("context", Json::null())
    Set(s) => m.set("context", Json::string(s))
  }
  match self.flagged {
    Some(b) => m.set("flagged", Json::boolean(b))
    None => ()
  }
  m.set("timestamp", Json::string(self.timestamp))
  Json::object(m)
}

///|
pub fn pending_mutation_from_json(j : Json) -> PendingMutation? {
  let obj = match j {
    Object(m) => m
    _ => return None
  }
  let id = json_get_string(obj, "id").unwrap_or("")
  let kind = match json_get_string(obj, "type") {
    Some("create") => Create
    Some("update") => Update
    Some("delete") => Delete
    _ => return None
  }
  let card_uuid = match json_get_string(obj, "card_uuid") {
    Some(v) => v
    None => return None
  }
  let context = match obj.get("context") {
    None => Omit
    Some(Null) => Clear
    Some(String(s)) =>
      match normalize_context(Some(s)) {
        Some(clean) => Set(clean)
        None => Clear
      }
    _ => return None
  }
  Some({
    id,
    kind,
    card_uuid,
    front: json_get_string(obj, "front"),
    back: json_get_string(obj, "back"),
    tags: json_get_string_array(obj, "tags"),
    context,
    flagged: json_get_bool(obj, "flagged"),
    timestamp: json_get_string(obj, "timestamp").unwrap_or(""),
  })
}

///|
pub fn TagSummary::to_wire_json(self : TagSummary) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("name", Json::string(self.name))
  m.set("total", Json::number(self.total.to_double()))
  m.set("due", Json::number(self.due.to_double()))
  m.set("new_count", Json::number(self.new_count.to_double()))
  Json::object(m)
}

///|
pub fn DailyActivity::to_wire_json(self : DailyActivity) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("date", Json::string(self.date))
  m.set("count", Json::number(self.count.to_double()))
  Json::object(m)
}

///|
pub fn UserProfile::to_wire_json(self : UserProfile) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("username", Json::string(self.username))
  m.set("card_style", Json::string(self.card_style.to_wire()))
  m.set("speech_lang", Json::string(self.speech_lang))
  Json::object(m)
}

///|
pub fn ChoiceOption::to_wire_json(self : ChoiceOption) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("content", Json::string(self.content))
  m.set("correct", Json::boolean(self.correct))
  m.set("rating", Json::string(self.rating.to_wire()))
  Json::object(m)
}

///|
pub fn PracticeConfig::from_json(j : Json) -> PracticeConfig {
  match j {
    Object(obj) => {
      let selected_tags = match json_get_string_array(obj, "selected_tags") {
        Some(ts) => normalize_tags(ts)
        None => []
      }
      let card_count = json_get_int(obj, "card_count").unwrap_or(20)
      let reverse_cards = json_get_bool(obj, "reverse_cards").unwrap_or(false)
      let multiple_choice = json_get_bool(obj, "multiple_choice").unwrap_or(false)
      let shuffle = json_get_bool(obj, "shuffle").unwrap_or(true)
      let queue_mode = match json_get_string(obj, "queue_mode") {
        Some(s) => parse_queue_mode(s)
        None => Mix
      }
      {
        selected_tags,
        card_count,
        reverse_cards,
        multiple_choice,
        shuffle,
        queue_mode,
      }
    }
    _ =>
      {
        selected_tags: [],
        card_count: 20,
        reverse_cards: false,
        multiple_choice: false,
        shuffle: true,
        queue_mode: Mix,
      }
  }
}

///|
pub fn StarterCardInput::to_wire_json(self : StarterCardInput) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("front", Json::string(self.front))
  m.set("back", Json::string(self.back))
  m.set("tags", Json::array(self.tags.map(fn(t) { Json::string(t) })))
  Json::object(m)
}
