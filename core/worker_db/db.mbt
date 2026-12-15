///|
#derive(Eq, Debug)
pub(all) struct CardWithId {
  id : Int32
  card : @types.CardRecord
}

///|
#derive(Eq, Debug)
pub(all) struct ApiKeyRow {
  id : Int32
  name : String
  lookup : String
  created_at : String
  last_used_at : String?
}

///|
pub fn ApiKeyRow::to_wire_json(self : ApiKeyRow) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("id", Json::number(self.id.to_double()))
  m.set("name", Json::string(self.name))
  m.set("lookup", Json::string(self.lookup))
  m.set("created_at", Json::string(self.created_at))
  m.set(
    "last_used_at",
    match self.last_used_at {
      Some(v) => Json::string(v)
      None => Json::null()
    },
  )
  Json::object(m)
}

///|
#derive(Eq, Debug)
pub(all) struct CardReviewRow {
  rating : String
  mode : String
  reviewed_at : String
  stability : Double?
  difficulty : Double?
}

///|
pub fn CardReviewRow::to_wire_json(self : CardReviewRow) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("rating", Json::string(self.rating))
  m.set("mode", Json::string(self.mode))
  m.set("reviewed_at", Json::string(self.reviewed_at))
  m.set(
    "stability",
    match self.stability {
      Some(v) => Json::number(v)
      None => Json::null()
    },
  )
  m.set(
    "difficulty",
    match self.difficulty {
      Some(v) => Json::number(v)
      None => Json::null()
    },
  )
  Json::object(m)
}

///|
#derive(Eq, Debug)
pub(all) struct BulkCreateResult {
  created : Array[@types.CardRecord]
  skipped : Int32
}

///|
#derive(Eq, Debug)
pub(all) struct RenameTagResult {
  affected_cards : Int32
  from : String
  to : String
}

///|
pub fn RenameTagResult::to_wire_json(self : RenameTagResult) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("affected_cards", Json::number(self.affected_cards.to_double()))
  m.set("from", Json::string(self.from))
  m.set("to", Json::string(self.to))
  Json::object(m)
}

///|
#derive(Eq, Debug)
pub(all) enum ReviewOutcome {
  Applied(@types.CardRecord)
  Duplicate(@types.CardRecord?)
  Stale(@types.CardRecord)
  NotFound
  InvalidRating
}

///|
const CARD_SELECT_WITH_TAGS : String = "SELECT c.*,\n" +
  "  (SELECT GROUP_CONCAT(t.name, char(31))\n" +
  "   FROM card_tags ct\n" +
  "   JOIN tags t ON t.id = ct.tag_id\n" +
  "   WHERE ct.card_id = c.id) AS tags_csv\n" +
  "FROM cards c\n"

///|
fn param_opt_str(value : String?) -> @worker_runtime.SqlParam {
  match value {
    Some(s) => @worker_runtime.Str(s)
    None => @worker_runtime.Null
  }
}

///|
fn row_string(row : Map[String, Json], key : String) -> String? {
  @types.json_get_string(row, key)
}

///|
fn row_int_default(
  row : Map[String, Json],
  key : String,
  default : Int32,
) -> Int32 {
  match @types.json_get_int(row, key) {
    Some(v) => v
    None => default
  }
}

///|
fn row_double_default(
  row : Map[String, Json],
  key : String,
  default : Double,
) -> Double {
  match @types.json_get_double(row, key) {
    Some(v) => v
    None => default
  }
}

///|
fn row_opt_double(row : Map[String, Json], key : String) -> Double? {
  match row.get(key) {
    Some(Number(v, ..)) => Some(v)
    _ => None
  }
}

///|
fn row_bool(row : Map[String, Json], key : String) -> Bool {
  match row.get(key) {
    Some(True) => true
    Some(False) => false
    Some(Number(v, ..)) => v != 0.0
    _ => false
  }
}

///|
fn split_unit_separator(input : String) -> Array[String] {
  let out : Array[String] = []
  let mut buf = StringBuilder()
  for c in input.iter() {
    if c.to_int() == 31 {
      out.push(buf.to_string())
      buf = StringBuilder()
    } else {
      buf.write_char(c)
    }
  }
  out.push(buf.to_string())
  out
}

///|
fn row_to_card(row : Map[String, Json]) -> @types.CardRecord {
  let tags = match row_string(row, "tags_csv") {
    Some(s) =>
      if s.length() > 0 {
        @types.normalize_tags(split_unit_separator(s))
      } else {
        []
      }
    None => []
  }
  let last_rating = match row_string(row, "last_rating") {
    Some(s) => @types.parse_rating_name(s)
    None => None
  }
  {
    uuid: row_string(row, "card_uuid").unwrap_or(""),
    front: row_string(row, "front").unwrap_or(""),
    back: row_string(row, "back").unwrap_or(""),
    context: @types.normalize_context(row_string(row, "context")),
    tags,
    flagged: row_bool(row, "flagged"),
    fsrs_state: row_int_default(row, "fsrs_state", 0),
    stability: row_double_default(row, "stability", 0.0),
    difficulty: row_double_default(row, "difficulty", 0.0),
    elapsed_days: row_int_default(row, "elapsed_days", 0),
    scheduled_days: row_int_default(row, "scheduled_days", 0),
    learning_steps: row_int_default(row, "learning_steps", 0),
    reps: row_int_default(row, "reps", 0),
    lapses: row_int_default(row, "lapses", 0),
    last_reviewed: row_string(row, "last_reviewed"),
    next_due: row_string(row, "next_due"),
    times_reviewed: row_int_default(row, "times_reviewed", 0),
    last_rating,
    created_at: row_string(row, "created_at").unwrap_or(""),
    updated_at: row_string(row, "updated_at").unwrap_or(""),
    deleted_at: row_string(row, "deleted_at"),
  }
}

///|
pub fn get_all_active_cards(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
) -> Array[@types.CardRecord] {
  let rows = @worker_runtime.sql_all_json(
    sql,
    CARD_SELECT_WITH_TAGS +
    " WHERE c.user_id = ? AND c.deleted_at IS NULL ORDER BY c.created_at DESC, c.id DESC",
    [@worker_runtime.Int(user_id)],
  )
  rows.map(fn(row) { row_to_card(row) })
}

///|
pub fn get_card_by_uuid(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  uuid : String,
) -> CardWithId? {
  let row = @worker_runtime.sql_first_json(
    sql,
    CARD_SELECT_WITH_TAGS +
    " WHERE c.user_id = ? AND c.card_uuid = ? AND c.deleted_at IS NULL",
    [@worker_runtime.Int(user_id), @worker_runtime.Str(uuid)],
  )
  match row {
    None => None
    Some(r) => Some({ id: row_int_default(r, "id", 0), card: row_to_card(r), })
  }
}

///|
pub fn set_card_tags(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  card_id : Int32,
  raw_tags : Array[String],
) -> Array[String] {
  let tags = @types.normalize_tags(raw_tags)
  let _ = @worker_runtime.sql_run(
    sql,
    "DELETE FROM card_tags WHERE card_id = ?",
    [@worker_runtime.Int(card_id)],
  )
  for name in tags {
    let _ = @worker_runtime.sql_run(
      sql,
      "INSERT OR IGNORE INTO tags (user_id, name) VALUES (?, ?)",
      [@worker_runtime.Int(user_id), @worker_runtime.Str(name)],
    )
    let tag_row = @worker_runtime.sql_first_json(
      sql,
      "SELECT id FROM tags WHERE user_id = ? AND name = ?",
      [@worker_runtime.Int(user_id), @worker_runtime.Str(name)],
    )
    match tag_row {
      Some(tr) => {
        let tag_id = row_int_default(tr, "id", 0)
        let _ = @worker_runtime.sql_run(
          sql,
          "INSERT OR IGNORE INTO card_tags (card_id, tag_id) VALUES (?, ?)",
          [@worker_runtime.Int(card_id), @worker_runtime.Int(tag_id)],
        )
      }
      None => ()
    }
  }
  tags
}

///|
pub fn create_card(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  input : @worker_logic.ValidatedCardCreate,
) -> @types.CardRecord? {
  let now = @types.format_iso8601_ms(@worker_runtime.now_ms())
  let uuid = match input.uuid {
    Some(raw) => {
      let trimmed = raw.trim().to_owned()
      if trimmed.length() > 0 {
        trimmed
      } else {
        @worker_runtime.random_uuid()
      }
    }
    None => @worker_runtime.random_uuid()
  }
  let front = input.front.trim().to_owned()
  let back = input.back.trim().to_owned()
  let flagged = if input.flagged { 1 } else { 0 }
  let (context_value, has_context) = match input.context {
    @types.Omit => (None, false)
    @types.Clear => (None, true)
    @types.Set(s) => (@types.normalize_context(Some(s)), true)
  }
  let row = @worker_runtime.sql_first_json(
    sql,
    "INSERT INTO cards (user_id, card_uuid, front, back, context, flagged, created_at, updated_at)\n" +
    "VALUES (?, ?, ?, ?, ?, ?, ?, ?)\n" +
    "ON CONFLICT(user_id, card_uuid) DO UPDATE SET\n" +
    "  front = excluded.front, back = excluded.back, flagged = excluded.flagged,\n" +
    "  context = CASE WHEN ? THEN excluded.context ELSE cards.context END,\n" +
    "  deleted_at = NULL, updated_at = excluded.updated_at\n" +
    "RETURNING id",
    [
      @worker_runtime.Int(user_id),
      @worker_runtime.Str(uuid),
      @worker_runtime.Str(front),
      @worker_runtime.Str(back),
      param_opt_str(context_value),
      @worker_runtime.Int(flagged),
      @worker_runtime.Str(now),
      @worker_runtime.Str(now),
      @worker_runtime.Int(if has_context { 1 } else { 0 }),
    ],
  )
  let card_id = match row {
    Some(r) => row_int_default(r, "id", 0)
    None => return None
  }
  let _ = set_card_tags(sql, user_id, card_id, input.tags)
  match get_card_by_uuid(sql, user_id, uuid) {
    Some(created) => Some(created.card)
    None => None
  }
}

///|
pub fn bulk_create_cards(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  inputs : Array[@worker_logic.ValidatedCardCreate],
  skip_duplicates~ : Bool = true,
) -> BulkCreateResult {
  let existing_fronts : Map[String, Bool] = Map([])
  if skip_duplicates {
    let rows = @worker_runtime.sql_all_json(
      sql,
      "SELECT front FROM cards WHERE user_id = ? AND deleted_at IS NULL",
      [@worker_runtime.Int(user_id)],
    )
    for row in rows {
      match row_string(row, "front") {
        Some(front) =>
          existing_fronts.set(front.trim().to_owned().to_lower(), true)
        None => ()
      }
    }
  }
  let created : Array[@types.CardRecord] = []
  let mut skipped = 0
  for item in inputs {
    let front = item.front.trim().to_owned()
    let back = item.back.trim().to_owned()
    if front.length() == 0 || back.length() == 0 {
      skipped = skipped + 1
      continue
    }
    if skip_duplicates {
      let key = front.to_lower()
      if existing_fronts.contains(key) {
        skipped = skipped + 1
        continue
      }
      existing_fronts.set(key, true)
    }
    match create_card(sql, user_id, item) {
      Some(card) => created.push(card)
      None => skipped = skipped + 1
    }
  }
  { created, skipped, }
}

///|
pub fn update_card(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  uuid : String,
  patch : @worker_logic.ValidatedCardPatch,
) -> @types.CardRecord? {
  let (has_context, normalized_context) = match patch.context {
    @types.Omit => (false, None)
    @types.Clear => (true, None)
    @types.Set(s) => (true, @types.normalize_context(Some(s)))
  }
  let front_param = match patch.front {
    Some(s) => @worker_runtime.Str(s.trim().to_owned())
    None => @worker_runtime.Null
  }
  let back_param = match patch.back {
    Some(s) => @worker_runtime.Str(s.trim().to_owned())
    None => @worker_runtime.Null
  }
  let flagged_param = match patch.flagged {
    Some(b) => @worker_runtime.Int(if b { 1 } else { 0 })
    None => @worker_runtime.Null
  }
  let now = @types.format_iso8601_ms(@worker_runtime.now_ms())
  let found = @worker_runtime.sql_first_json(
    sql,
    "UPDATE cards SET front = COALESCE(?, front), back = COALESCE(?, back),\n" +
    "  flagged = COALESCE(?, flagged),\n" +
    "  context = CASE WHEN ? THEN ? ELSE context END,\n" +
    "  updated_at = ?\n" +
    " WHERE user_id = ? AND card_uuid = ? AND deleted_at IS NULL\n" +
    " RETURNING id",
    [
      front_param,
      back_param,
      flagged_param,
      @worker_runtime.Int(if has_context { 1 } else { 0 }),
      param_opt_str(normalized_context),
      @worker_runtime.Str(now),
      @worker_runtime.Int(user_id),
      @worker_runtime.Str(uuid),
    ],
  )
  let found_id = match found {
    Some(row) => row_int_default(row, "id", 0)
    None => return None
  }
  match patch.tags {
    Some(tags) => {
      let _ = set_card_tags(sql, user_id, found_id, tags)
    }
    None => ()
  }
  match get_card_by_uuid(sql, user_id, uuid) {
    Some(updated) => Some(updated.card)
    None => None
  }
}

///|
pub fn delete_card(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  uuid : String,
) -> Bool {
  let found = match get_card_by_uuid(sql, user_id, uuid) {
    Some(value) => value
    None => return false
  }
  let now = @types.format_iso8601_ms(@worker_runtime.now_ms())
  let _ = @worker_runtime.sql_run(
    sql,
    "DELETE FROM card_tags WHERE card_id = ?",
    [@worker_runtime.Int(found.id)],
  )
  let _ = @worker_runtime.sql_run(
    sql,
    "UPDATE cards SET deleted_at = ?, updated_at = ? WHERE id = ?",
    [
      @worker_runtime.Str(now),
      @worker_runtime.Str(now),
      @worker_runtime.Int(found.id),
    ],
  )
  true
}

///|
pub fn list_cards(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  search~ : String? = None,
  tags~ : Array[String] = [],
  flagged~ : Bool? = None,
  status~ : String = "all",
  page~ : Int32 = 1,
  per_page~ : Int32 = 50,
) -> @worker_logic.PaginatedCards {
  let all = get_all_active_cards(sql, user_id)
  @worker_logic.filter_and_paginate_cards(
    all,
    search,
    tags,
    flagged,
    status,
    page,
    per_page,
    @worker_runtime.now_ms(),
  )
}

///|
pub fn select_due_cards(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  limit~ : Int32 = 20,
  tags~ : Array[String] = [],
  include_new~ : Bool = true,
) -> @worker_logic.DueCardsResult {
  let all = get_all_active_cards(sql, user_id)
  @worker_logic.select_due_cards(
    all,
    limit,
    tags,
    include_new,
    @worker_runtime.now_ms(),
  )
}

///|
pub fn apply_review(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  card_uuid : String,
  rating_input : String,
  client_review_id~ : String? = None,
  mode~ : @types.ReviewMode = @types.Flashcard,
  reviewed_at~ : String? = None,
) -> ReviewOutcome {
  let rating = match @types.parse_rating_name(rating_input) {
    Some(r) => r
    None => return InvalidRating
  }
  let has_client_review_id = match client_review_id {
    Some(cid) => cid.length() > 0
    None => false
  }
  if has_client_review_id {
    let cid = client_review_id.unwrap()
    let dup = @worker_runtime.sql_first_json(
      sql,
      "SELECT id FROM reviews WHERE client_review_id = ?",
      [@worker_runtime.Str(cid)],
    )
    match dup {
      Some(_) => {
        let existing = get_card_by_uuid(sql, user_id, card_uuid)
        return Duplicate(
          match existing {
            Some(found) => Some(found.card)
            None => None
          },
        )
      }
      None => ()
    }
  }
  let found = match get_card_by_uuid(sql, user_id, card_uuid) {
    Some(value) => value
    None => return NotFound
  }
  let now_ms = @worker_runtime.now_ms()
  let reviewed_at_ms = match
    @worker_logic.check_review_timestamp(
      found.card.last_reviewed,
      reviewed_at,
      now_ms,
    ) {
    @worker_logic.Stale => return Stale(found.card)
    @worker_logic.Proceed(ms) => ms
  }
  let updated = @fsrs.apply_fsrs_rating(found.card, rating, reviewed_at_ms)
  let reviewed_at_iso = @types.format_iso8601_ms(reviewed_at_ms)
  let _ = @worker_runtime.sql_run(
    sql,
    "UPDATE cards SET\n" +
    "  fsrs_state = ?,\n" +
    "  stability = ?,\n" +
    "  difficulty = ?,\n" +
    "  elapsed_days = ?,\n" +
    "  scheduled_days = ?,\n" +
    "  learning_steps = ?,\n" +
    "  reps = ?,\n" +
    "  lapses = ?,\n" +
    "  last_reviewed = ?,\n" +
    "  next_due = ?,\n" +
    "  times_reviewed = ?,\n" +
    "  last_rating = ?,\n" +
    "  updated_at = ?\n" +
    "WHERE id = ?",
    [
      @worker_runtime.Int(updated.fsrs_state),
      @worker_runtime.Float(updated.stability),
      @worker_runtime.Float(updated.difficulty),
      @worker_runtime.Int(updated.elapsed_days),
      @worker_runtime.Int(updated.scheduled_days),
      @worker_runtime.Int(updated.learning_steps),
      @worker_runtime.Int(updated.reps),
      @worker_runtime.Int(updated.lapses),
      param_opt_str(updated.last_reviewed),
      param_opt_str(updated.next_due),
      @worker_runtime.Int(updated.times_reviewed),
      param_opt_str(
        match updated.last_rating {
          Some(r) => Some(r.to_wire())
          None => None
        },
      ),
      @worker_runtime.Str(updated.updated_at),
      @worker_runtime.Int(found.id),
    ],
  )
  let client_id_param = if has_client_review_id {
    @worker_runtime.Str(client_review_id.unwrap())
  } else {
    @worker_runtime.Null
  }
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO reviews (user_id, card_id, client_review_id, rating, mode, reviewed_at, stability, difficulty)\n" +
    " VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
    [
      @worker_runtime.Int(user_id),
      @worker_runtime.Int(found.id),
      client_id_param,
      @worker_runtime.Str(rating.to_wire()),
      @worker_runtime.Str(mode.to_wire()),
      @worker_runtime.Str(reviewed_at_iso),
      @worker_runtime.Float(updated.stability),
      @worker_runtime.Float(updated.difficulty),
    ],
  )
  Applied(updated)
}

///|
pub fn rename_tag(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  old_name : String,
  new_name : String,
) -> Result[RenameTagResult, String] {
  let from_arr = @types.normalize_tags([old_name])
  let to_arr = @types.normalize_tags([new_name])
  if from_arr.length() == 0 || to_arr.length() == 0 {
    return Err("Both old and new tag names must be non-empty")
  }
  let from = from_arr[0]
  let to = to_arr[0]
  if from == to {
    return Ok({ affected_cards: 0, from, to, })
  }
  let old_tag = @worker_runtime.sql_first_json(
    sql,
    "SELECT id FROM tags WHERE user_id = ? AND name = ?",
    [@worker_runtime.Int(user_id), @worker_runtime.Str(from)],
  )
  let old_tag_id = match old_tag {
    Some(row) => row_int_default(row, "id", 0)
    None => return Ok({ affected_cards: 0, from, to, })
  }
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT OR IGNORE INTO tags (user_id, name) VALUES (?, ?)",
    [@worker_runtime.Int(user_id), @worker_runtime.Str(to)],
  )
  let new_tag = @worker_runtime.sql_first_json(
    sql,
    "SELECT id FROM tags WHERE user_id = ? AND name = ?",
    [@worker_runtime.Int(user_id), @worker_runtime.Str(to)],
  )
  let new_tag_id = match new_tag {
    Some(row) => row_int_default(row, "id", 0)
    None => return Err("Failed to create destination tag")
  }
  let linked = @worker_runtime.sql_all_json(
    sql,
    "SELECT card_id FROM card_tags WHERE tag_id = ?",
    [@worker_runtime.Int(old_tag_id)],
  )
  let card_ids : Array[Int32] = []
  for row in linked {
    match @types.json_get_int(row, "card_id") {
      Some(id) => card_ids.push(id)
      None => ()
    }
  }
  let now = @types.format_iso8601_ms(@worker_runtime.now_ms())
  for card_id in card_ids {
    let _ = @worker_runtime.sql_run(
      sql,
      "INSERT OR IGNORE INTO card_tags (card_id, tag_id) VALUES (?, ?)",
      [@worker_runtime.Int(card_id), @worker_runtime.Int(new_tag_id)],
    )
    let _ = @worker_runtime.sql_run(
      sql,
      "UPDATE cards SET updated_at = ? WHERE id = ?",
      [@worker_runtime.Str(now), @worker_runtime.Int(card_id)],
    )
  }
  let _ = @worker_runtime.sql_run(
    sql,
    "DELETE FROM card_tags WHERE tag_id = ?",
    [@worker_runtime.Int(old_tag_id)],
  )
  let _ = @worker_runtime.sql_run(sql, "DELETE FROM tags WHERE id = ?", [
    @worker_runtime.Int(old_tag_id),
  ])
  Ok({ affected_cards: card_ids.length(), from, to, })
}

///|
pub fn get_recent_activity(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  days~ : Int32 = 90,
) -> Array[@types.DailyActivity] {
  let since = @types.format_iso8601_ms(
    @worker_runtime.now_ms() - days.to_int64() * @types.MS_PER_DAY,
  )
  let rows = @worker_runtime.sql_all_json(
    sql,
    "SELECT substr(reviewed_at, 1, 10) AS date, COUNT(*) AS count\n" +
    "     FROM reviews\n" +
    "     WHERE user_id = ? AND reviewed_at >= ?\n" +
    "     GROUP BY substr(reviewed_at, 1, 10)\n" +
    "     ORDER BY date ASC",
    [@worker_runtime.Int(user_id), @worker_runtime.Str(since)],
  )
  let out : Array[@types.DailyActivity] = []
  for row in rows {
    out.push({
      date: row_string(row, "date").unwrap_or(""),
      count: row_int_default(row, "count", 0),
    })
  }
  out
}

///|
pub fn get_card_reviews(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  card_id : Int32,
  limit~ : Int32 = 15,
) -> Array[CardReviewRow] {
  let rows = @worker_runtime.sql_all_json(
    sql,
    "SELECT rating, mode, reviewed_at, stability, difficulty\n" +
    "     FROM reviews\n" +
    "     WHERE user_id = ? AND card_id = ?\n" +
    "     ORDER BY reviewed_at DESC\n" +
    "     LIMIT ?",
    [
      @worker_runtime.Int(user_id),
      @worker_runtime.Int(card_id),
      @worker_runtime.Int(limit),
    ],
  )
  let out : Array[CardReviewRow] = []
  for row in rows {
    out.push({
      rating: row_string(row, "rating").unwrap_or(""),
      mode: row_string(row, "mode").unwrap_or("flashcard"),
      reviewed_at: row_string(row, "reviewed_at").unwrap_or(""),
      stability: row_opt_double(row, "stability"),
      difficulty: row_opt_double(row, "difficulty"),
    })
  }
  out
}

///|
pub fn get_study_stats(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
) -> @sync.StudyStats {
  let cards = get_all_active_cards(sql, user_id)
  let activity = get_recent_activity(sql, user_id, days=30)
  @sync.compute_study_stats(cards, activity, @worker_runtime.now_ms())
}

///|
pub fn list_api_keys(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
) -> Array[ApiKeyRow] {
  let rows = @worker_runtime.sql_all_json(
    sql,
    "SELECT id, name, lookup, created_at, last_used_at FROM api_keys WHERE user_id = ? ORDER BY created_at DESC",
    [@worker_runtime.Int(user_id)],
  )
  let out : Array[ApiKeyRow] = []
  for row in rows {
    out.push({
      id: row_int_default(row, "id", 0),
      name: row_string(row, "name").unwrap_or(""),
      lookup: row_string(row, "lookup").unwrap_or(""),
      created_at: row_string(row, "created_at").unwrap_or(""),
      last_used_at: row_string(row, "last_used_at"),
    })
  }
  out
}

///|
pub fn process_sync(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  user : @types.UserProfile,
  payload : @types.SyncRequest,
) -> @types.SyncResponse {
  let mut applied_mutations = 0
  let mut applied_reviews = 0
  let mut skipped_reviews = 0
  for m in payload.mutations {
    match m.kind {
      @types.Create => {
        let input : @worker_logic.ValidatedCardCreate = {
          uuid: Some(m.card_uuid),
          front: m.front.unwrap_or(""),
          back: m.back.unwrap_or(""),
          context: m.context,
          tags: match m.tags {
            Some(tags) => tags
            None => []
          },
          flagged: m.flagged.unwrap_or(false),
        }
        let _ = create_card(sql, user_id, input)
        applied_mutations = applied_mutations + 1
      }
      @types.Update => {
        let patch : @worker_logic.ValidatedCardPatch = {
          uuid: None,
          front: m.front,
          back: m.back,
          context: m.context,
          tags: m.tags,
          flagged: m.flagged,
        }
        match update_card(sql, user_id, m.card_uuid, patch) {
          Some(_) => applied_mutations = applied_mutations + 1
          None => ()
        }
      }
      @types.Delete =>
        if delete_card(sql, user_id, m.card_uuid) {
          applied_mutations = applied_mutations + 1
        }
    }
  }
  for r in payload.reviews {
    let outcome = apply_review(
      sql,
      user_id,
      r.card_uuid,
      r.rating.to_wire(),
      client_review_id=Some(r.client_review_id),
      mode=r.mode,
      reviewed_at=Some(r.reviewed_at),
    )
    match outcome {
      Applied(_) => applied_reviews = applied_reviews + 1
      _ => skipped_reviews = skipped_reviews + 1
    }
  }
  let cards = get_all_active_cards(sql, user_id)
  let now_ms = @worker_runtime.now_ms()
  let now_iso = @types.format_iso8601_ms(now_ms)
  let tags = @practice.compute_tag_summaries(cards, now_ms)
  let activity = get_recent_activity(sql, user_id, days=90)
  {
    server_time: now_iso,
    applied_reviews,
    skipped_reviews,
    applied_mutations,
    cards,
    tags,
    activity,
    user,
  }
}

///|
pub fn sync_response_to_json(res : @types.SyncResponse) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("server_time", Json::string(res.server_time))
  m.set("applied_reviews", Json::number(res.applied_reviews.to_double()))
  m.set("skipped_reviews", Json::number(res.skipped_reviews.to_double()))
  m.set("applied_mutations", Json::number(res.applied_mutations.to_double()))
  m.set("cards", Json::array(res.cards.map(fn(card) { card.to_wire_json() })))
  m.set("tags", Json::array(res.tags.map(fn(tag) { tag.to_wire_json() })))
  m.set(
    "activity",
    Json::array(res.activity.map(fn(entry) { entry.to_wire_json() })),
  )
  m.set("user", res.user.to_wire_json())
  Json::object(m)
}
