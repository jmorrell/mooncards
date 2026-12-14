///|
fn sorted_tags(tags : Array[String]) -> Array[String] {
  let out = tags.copy()
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
fn find_card_index(cards : Array[@types.CardRecord], uuid : String) -> Int32? {
  for i = 0; i < cards.length(); i = i + 1 {
    if cards[i].uuid == uuid {
      return Some(i)
    }
  }
  None
}

///|
pub fn apply_mutation(
  cards : Array[@types.CardRecord],
  mutation : @types.PendingMutation,
) -> Array[@types.CardRecord] {
  let out = cards.copy()
  match mutation.kind {
    Create => {
      let ctx : String? = match mutation.context {
        Omit => None
        Clear => None
        Set(s) => Some(s)
      }
      let created = @types.CardRecord::new_blank(
        mutation.card_uuid,
        mutation.front.unwrap_or(""),
        mutation.back.unwrap_or(""),
        mutation.tags.unwrap_or([]),
        mutation.timestamp,
        context=ctx,
        flagged=mutation.flagged.unwrap_or(false),
      )
      let card = { ..created, tags: sorted_tags(created.tags), }
      match find_card_index(out, mutation.card_uuid) {
        Some(index) => out[index] = card
        None => out.insert(0, card)
      }
    }
    Update =>
      match find_card_index(out, mutation.card_uuid) {
        Some(index) => {
          let current = out[index]
          let front = match mutation.front {
            Some(value) => value.trim().to_owned()
            None => current.front
          }
          let back = match mutation.back {
            Some(value) => value.trim().to_owned()
            None => current.back
          }
          let tags = match mutation.tags {
            Some(value) => sorted_tags(@types.normalize_tags(value))
            None => current.tags
          }
          let context = match mutation.context {
            Omit => current.context
            Clear => None
            Set(value) => @types.normalize_context(Some(value))
          }
          let flagged = match mutation.flagged {
            Some(value) => value
            None => current.flagged
          }
          out[index] = {
            ..current,
            front,
            back,
            tags,
            context,
            flagged,
            updated_at: mutation.timestamp,
          }
        }
        None => ()
      }
    Delete =>
      match find_card_index(out, mutation.card_uuid) {
        Some(index) => ignore(out.remove(index))
        None => ()
      }
  }
  out
}

///|
pub fn replay_pending_changes(
  cards : Array[@types.CardRecord],
  mutations : Array[@types.PendingMutation],
  reviews : Array[@types.PendingReview],
  rate_fn : (@types.CardRecord, @types.Rating, Int64) -> @types.CardRecord,
  fallback_now_ms : Int64,
) -> Array[@types.CardRecord] {
  if mutations.length() == 0 && reviews.length() == 0 {
    return cards
  }
  let mut state = cards.copy()
  for mutation in mutations {
    state = apply_mutation(state, mutation)
  }
  for review in reviews {
    match find_card_index(state, review.card_uuid) {
      Some(index) => {
        let reviewed_ms = match @types.parse_iso8601_ms(review.reviewed_at) {
          Some(value) => value
          None => fallback_now_ms
        }
        state[index] = rate_fn(state[index], review.rating, reviewed_ms)
      }
      None => ()
    }
  }
  state
}

///|
pub fn reconcile_sync(
  server_cards : Array[@types.CardRecord],
  sent_mutation_ids : Array[String],
  sent_review_ids : Array[String],
  all_pending_mutations : Array[@types.PendingMutation],
  all_pending_reviews : Array[@types.PendingReview],
  rate_fn : (@types.CardRecord, @types.Rating, Int64) -> @types.CardRecord,
  fallback_now_ms : Int64,
) -> (
  Array[@types.CardRecord],
  Array[@types.PendingMutation],
  Array[@types.PendingReview],
) {
  let remaining_mutations : Array[@types.PendingMutation] = []
  for mutation in all_pending_mutations {
    if !sent_mutation_ids.contains(mutation.id) {
      remaining_mutations.push(mutation)
    }
  }
  let remaining_reviews : Array[@types.PendingReview] = []
  for review in all_pending_reviews {
    if !sent_review_ids.contains(review.client_review_id) {
      remaining_reviews.push(review)
    }
  }
  let merged_cards = replay_pending_changes(
    server_cards, remaining_mutations, remaining_reviews, rate_fn, fallback_now_ms,
  )
  (merged_cards, remaining_mutations, remaining_reviews)
}

///|
fn is_all_digits(s : String) -> Bool {
  if s.length() == 0 {
    return false
  }
  for c in s.iter() {
    if !c.is_ascii_digit() {
      return false
    }
  }
  true
}

///|
pub fn validate_server_url(input : String) -> String? {
  let trimmed = input.trim().to_owned()
  let (scheme, rest) = if trimmed.has_prefix("https://") {
    ("https", trimmed[8:].to_owned())
  } else if trimmed.has_prefix("http://") {
    ("http", trimmed[7:].to_owned())
  } else {
    return None
  }
  if rest.length() == 0 {
    return None
  }
  if rest.contains("?") || rest.contains("#") {
    return None
  }
  let (authority, path) = match rest.split_once("/") {
    Some((before, after)) => (before.to_owned(), "/" + after.to_owned())
    None => (rest, "")
  }
  if authority.length() == 0 || authority.contains("@") {
    return None
  }
  let host = if authority.has_prefix("[") {
    let close = match authority.find("]") {
      Some(index) => index
      None => return None
    }
    if close < 2 {
      return None
    }
    let host_part = authority[0:close + 1].to_owned()
    let after = authority[close + 1:].to_owned()
    if after.length() > 0 {
      if !after.has_prefix(":") || !is_all_digits(after[1:].to_owned()) {
        return None
      }
    }
    host_part
  } else {
    match authority.split_once(":") {
      Some((before, after)) => {
        let host_part = before.to_owned()
        let port = after.to_owned()
        if host_part.length() == 0 || !is_all_digits(port) {
          return None
        }
        host_part
      }
      None => authority
    }
  }
  if host.length() == 0 {
    return None
  }
  for c in host.iter() {
    if c.is_whitespace() {
      return None
    }
  }
  if scheme == "http" {
    let allowed = host == "localhost" ||
      host == "127.0.0.1" ||
      host == "[::1]" ||
      host.has_suffix(".local")
    if !allowed {
      return None
    }
  }
  let path_chars = path.iter().collect()
  let mut end = path_chars.length()
  while end > 0 && path_chars[end - 1] == '/' {
    end = end - 1
  }
  let path_buf = StringBuilder()
  for i = 0; i < end; i = i + 1 {
    path_buf.write_char(path_chars[i])
  }
  Some(scheme + "://" + authority + path_buf.to_string())
}

///|
fn json_escape(s : String) -> String {
  let buf = StringBuilder()
  for c in s.iter() {
    match c {
      '"' => buf.write_string("\\\"")
      '\\' => buf.write_string("\\\\")
      '\n' => buf.write_string("\\n")
      '\r' => buf.write_string("\\r")
      '\t' => buf.write_string("\\t")
      _ =>
        if c.to_int() < 0x20 {
          buf.write_string("\\u00")
          let code = c.to_int()
          let hi = code / 16
          let lo = code % 16
          buf.write_char(
            (if hi < 10 { 48 + hi } else { 87 + hi }).unsafe_to_char(),
          )
          buf.write_char(
            (if lo < 10 { 48 + lo } else { 87 + lo }).unsafe_to_char(),
          )
        } else {
          buf.write_char(c)
        }
    }
  }
  buf.to_string()
}

///|
pub fn build_mcp_config(base_url : String, token : String) -> String {
  let url = base_url + "/mcp"
  let authorization = "Bearer " + token
  let buf = StringBuilder()
  buf.write_string("{\n")
  buf.write_string("  \"mcpServers\" : {\n")
  buf.write_string("    \"mooncards\" : {\n")
  buf.write_string("      \"headers\" : {\n")
  buf.write_string("        \"Authorization\" : \"")
  buf.write_string(json_escape(authorization))
  buf.write_string("\"\n")
  buf.write_string("      },\n")
  buf.write_string("      \"type\" : \"http\",\n")
  buf.write_string("      \"url\" : \"")
  buf.write_string(json_escape(url))
  buf.write_string("\"\n")
  buf.write_string("    }\n")
  buf.write_string("  }\n")
  buf.write_string("}")
  buf.to_string()
}

///|
pub fn format_clipboard_card(card : @types.CardRecord) -> String {
  let buf = StringBuilder()
  buf.write_string("Front: ")
  buf.write_string(card.front)
  buf.write_string("\nBack: ")
  buf.write_string(card.back)
  if card.tags.length() > 0 {
    buf.write_string("\nTags: ")
    for i = 0; i < card.tags.length(); i = i + 1 {
      if i > 0 {
        buf.write_char(' ')
      }
      buf.write_char('#')
      buf.write_string(card.tags[i])
    }
  }
  match card.context {
    Some(context) =>
      if context.length() > 0 {
        buf.write_string("\nContext: ")
        buf.write_string(context)
      }
    None => ()
  }
  buf.write_string("\nCard ID: ")
  buf.write_string(card.uuid)
  buf.to_string()
}

///|
#derive(Eq, Debug)
pub(all) struct HardestCardSummary {
  uuid : String
  front : String
  back : String
  context : String?
  tags : Array[String]
  difficulty : Double
  lapses : Int32
  times_reviewed : Int32
  last_rating : @types.Rating?
}

///|
#derive(Eq, Debug)
pub(all) struct FlaggedCardSummary {
  uuid : String
  front : String
  back : String
  context : String?
  tags : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct StudyStats {
  total_cards : Int32
  due_now : Int32
  new_cards : Int32
  scheduled_cards : Int32
  flagged_count : Int32
  reviews_last_30_days : Int32
  tags : Array[@types.TagSummary]
  daily_activity : Array[@types.DailyActivity]
  hardest_cards : Array[HardestCardSummary]
  flagged_cards : Array[FlaggedCardSummary]
}

///|
fn round2(value : Double) -> Double {
  @math.round(value * 100.0) / 100.0
}

///|
pub fn compute_study_stats(
  cards : Array[@types.CardRecord],
  activity : Array[@types.DailyActivity],
  now_ms : Int64,
) -> StudyStats {
  let mut due_now = 0
  let mut new_cards = 0
  let mut scheduled_cards = 0
  let mut flagged_count = 0
  let eligible_hardest : Array[@types.CardRecord] = []
  let flagged_cards : Array[FlaggedCardSummary] = []
  for card in cards {
    if card.flagged {
      flagged_count = flagged_count + 1
    }
    match @types.card_bucket(card, now_ms) {
      Due => due_now = due_now + 1
      New => new_cards = new_cards + 1
      Scheduled => scheduled_cards = scheduled_cards + 1
    }
    if card.times_reviewed > 0 {
      eligible_hardest.push(card)
    }
    if card.flagged && flagged_cards.length() < 20 {
      flagged_cards.push({
        uuid: card.uuid,
        front: card.front,
        back: card.back,
        context: card.context,
        tags: card.tags.copy(),
      })
    }
  }
  eligible_hardest.sort_by(fn(a, b) {
    if a.lapses != b.lapses {
      if a.lapses > b.lapses {
        -1
      } else {
        1
      }
    } else if a.difficulty != b.difficulty {
      if a.difficulty > b.difficulty {
        -1
      } else {
        1
      }
    } else {
      0
    }
  })
  let hardest_cards : Array[HardestCardSummary] = []
  let hardest_limit = if eligible_hardest.length() < 10 {
    eligible_hardest.length()
  } else {
    10
  }
  for i = 0; i < hardest_limit; i = i + 1 {
    let card = eligible_hardest[i]
    hardest_cards.push({
      uuid: card.uuid,
      front: card.front,
      back: card.back,
      context: card.context,
      tags: card.tags.copy(),
      difficulty: round2(card.difficulty),
      lapses: card.lapses,
      times_reviewed: card.times_reviewed,
      last_rating: card.last_rating,
    })
  }
  let mut reviews_last_30_days = 0
  for entry in activity {
    reviews_last_30_days = reviews_last_30_days + entry.count
  }
  let tags = @practice.compute_tag_summaries(cards, now_ms)
  {
    total_cards: cards.length(),
    due_now,
    new_cards,
    scheduled_cards,
    flagged_count,
    reviews_last_30_days,
    tags,
    daily_activity: activity.copy(),
    hardest_cards,
    flagged_cards,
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
fn hardest_summary_to_json(summary : HardestCardSummary) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("uuid", Json::string(summary.uuid))
  m.set("front", Json::string(summary.front))
  m.set("back", Json::string(summary.back))
  m.set("context", optional_string_json(summary.context))
  m.set("tags", Json::array(summary.tags.map(fn(tag) { Json::string(tag) })))
  m.set("difficulty", Json::number(summary.difficulty))
  m.set("lapses", Json::number(summary.lapses.to_double()))
  m.set("times_reviewed", Json::number(summary.times_reviewed.to_double()))
  m.set(
    "last_rating",
    match summary.last_rating {
      Some(rating) => Json::string(rating.to_wire())
      None => Json::null()
    },
  )
  Json::object(m)
}

///|
fn flagged_summary_to_json(summary : FlaggedCardSummary) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("uuid", Json::string(summary.uuid))
  m.set("front", Json::string(summary.front))
  m.set("back", Json::string(summary.back))
  m.set("context", optional_string_json(summary.context))
  m.set("tags", Json::array(summary.tags.map(fn(tag) { Json::string(tag) })))
  Json::object(m)
}

///|
pub fn StudyStats::to_wire_json(self : StudyStats) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("total_cards", Json::number(self.total_cards.to_double()))
  m.set("due_now", Json::number(self.due_now.to_double()))
  m.set("new_cards", Json::number(self.new_cards.to_double()))
  m.set("scheduled_cards", Json::number(self.scheduled_cards.to_double()))
  m.set("flagged_count", Json::number(self.flagged_count.to_double()))
  m.set(
    "reviews_last_30_days",
    Json::number(self.reviews_last_30_days.to_double()),
  )
  m.set("tags", Json::array(self.tags.map(fn(tag) { tag.to_wire_json() })))
  m.set(
    "daily_activity",
    Json::array(self.daily_activity.map(fn(day) { day.to_wire_json() })),
  )
  m.set(
    "hardest_cards",
    Json::array(
      self.hardest_cards.map(fn(summary) { hardest_summary_to_json(summary) }),
    ),
  )
  m.set(
    "flagged_cards",
    Json::array(
      self.flagged_cards.map(fn(summary) { flagged_summary_to_json(summary) }),
    ),
  )
  Json::object(m)
}
