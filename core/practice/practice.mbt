///|
#derive(Eq, Debug)
pub(all) struct SessionItem {
  card_uuid : String
  reversed : Bool
  choice : Bool
}

///|
#derive(Eq, Debug)
pub(all) struct StudySession {
  items : Array[SessionItem]
  tags : Array[String]
  again_count : Int32
  hard_count : Int32
  good_count : Int32
  easy_count : Int32
  finished : Bool
}

///|
pub fn StudySession::completed(self : StudySession) -> Int32 {
  self.hard_count + self.good_count + self.easy_count
}

///|
pub fn StudySession::advance(
  self : StudySession,
  rating : @types.Rating,
) -> StudySession {
  if self.items.length() == 0 {
    return self
  }
  let first = self.items[0]
  let new_items : Array[SessionItem] = []
  for i = 1; i < self.items.length(); i = i + 1 {
    new_items.push(self.items[i])
  }
  let mut again_count = self.again_count
  let mut hard_count = self.hard_count
  let mut good_count = self.good_count
  let mut easy_count = self.easy_count
  match rating {
    Again => {
      again_count = again_count + 1
      new_items.push({
        card_uuid: first.card_uuid,
        reversed: first.reversed,
        choice: false,
      })
    }
    Hard => hard_count = hard_count + 1
    Good => good_count = good_count + 1
    Easy => easy_count = easy_count + 1
  }
  {
    items: new_items,
    tags: self.tags,
    again_count,
    hard_count,
    good_count,
    easy_count,
    finished: new_items.length() == 0,
  }
}

///|
priv struct Rng {
  mut state : UInt64
}

///|
fn Rng::new(seed : Int64) -> Rng {
  let state = if seed == 0L {
    0x9e3779b97f4a7c15UL
  } else {
    seed.reinterpret_as_uint64()
  }
  { state, }
}

///|
fn Rng::next_u64(self : Rng) -> UInt64 {
  let mut x = self.state
  x = x ^ (x << 13)
  x = x ^ (x >> 7)
  x = x ^ (x << 17)
  self.state = x
  x
}

///|
fn Rng::next_bound(self : Rng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  let value = self.next_u64()
  (value % bound.to_uint64()).to_int()
}

///|
fn shuffle_cards(arr : Array[@types.CardRecord], rng : Rng) -> Unit {
  let mut i = arr.length() - 1
  while i > 0 {
    let j = rng.next_bound(i + 1)
    let tmp = arr[i]
    arr[i] = arr[j]
    arr[j] = tmp
    i = i - 1
  }
}

///|
fn pool_for_config(
  cards : Array[@types.CardRecord],
  config : @types.PracticeConfig,
) -> Array[@types.CardRecord] {
  let out : Array[@types.CardRecord] = []
  if config.selected_tags.length() == 0 {
    for card in cards {
      out.push(card)
    }
    return out
  }
  for card in cards {
    let mut matched = false
    for tag in card.tags {
      if config.selected_tags.contains(tag) {
        matched = true
      }
    }
    if matched {
      out.push(card)
    }
  }
  out
}

///|
fn next_due_cmp(a : @types.CardRecord, b : @types.CardRecord) -> Int32 {
  a.next_due.unwrap_or("").lexical_compare(b.next_due.unwrap_or(""))
}

///|
fn created_at_cmp(a : @types.CardRecord, b : @types.CardRecord) -> Int32 {
  a.created_at.lexical_compare(b.created_at)
}

///|
fn append_prefix_cards(
  out : Array[@types.CardRecord],
  source : Array[@types.CardRecord],
  count : Int32,
) -> Unit {
  let n = if count < source.length() { count } else { source.length() }
  for i = 0; i < n; i = i + 1 {
    out.push(source[i])
  }
}

///|
pub fn ready_count(
  cards : Array[@types.CardRecord],
  config : @types.PracticeConfig,
  now_ms : Int64,
) -> Int32 {
  let pool = pool_for_config(cards, config)
  let mut due = 0
  let mut fresh = 0
  for card in pool {
    match @types.card_bucket(card, now_ms) {
      Due => due = due + 1
      New => fresh = fresh + 1
      Scheduled => ()
    }
  }
  let ready = match config.queue_mode {
    NewOnly => fresh
    _ => fresh + due
  }
  let limit = if config.card_count < 0 { 0 } else { config.card_count }
  if ready < limit {
    ready
  } else {
    limit
  }
}

///|
pub fn select_practice_cards(
  cards : Array[@types.CardRecord],
  config : @types.PracticeConfig,
  now_ms : Int64,
  ahead : Bool,
  seed : Int64,
) -> Array[@types.CardRecord] {
  let pool = pool_for_config(cards, config)
  let due : Array[@types.CardRecord] = []
  let fresh : Array[@types.CardRecord] = []
  for card in pool {
    match @types.card_bucket(card, now_ms) {
      Due => due.push(card)
      New => fresh.push(card)
      Scheduled => ()
    }
  }
  let rng = Rng::new(seed)
  let ordered_due = if config.shuffle {
    let copy = due.copy()
    shuffle_cards(copy, rng)
    copy
  } else {
    let copy = due.copy()
    copy.sort_by(next_due_cmp)
    copy
  }
  let ordered_new = if config.shuffle {
    let copy = fresh.copy()
    shuffle_cards(copy, rng)
    copy
  } else {
    let copy = fresh.copy()
    copy.sort_by(created_at_cmp)
    copy
  }
  let limit = if config.card_count < 0 { 0 } else { config.card_count }
  let selected : Array[@types.CardRecord] = []
  match config.queue_mode {
    Mix => {
      let half = (limit + 1) / 2
      let target_due = if due.length() < half { due.length() } else { half }
      let remaining = limit - target_due
      let target_new = if fresh.length() < remaining {
        fresh.length()
      } else {
        remaining
      }
      let due_slots = limit - target_new
      append_prefix_cards(selected, ordered_due, due_slots)
      append_prefix_cards(selected, ordered_new, target_new)
    }
    DueFirst => {
      append_prefix_cards(selected, ordered_due, limit)
      let used = selected.length()
      append_prefix_cards(selected, ordered_new, limit - used)
    }
    NewOnly => append_prefix_cards(selected, ordered_new, limit)
  }
  if selected.length() == 0 && ahead {
    let fallback = pool.copy()
    if config.shuffle {
      shuffle_cards(fallback, rng)
    } else {
      fallback.sort_by(next_due_cmp)
    }
    append_prefix_cards(selected, fallback, limit)
  }
  if config.shuffle {
    shuffle_cards(selected, rng)
  }
  selected
}

///|
pub fn build_study_session(
  cards : Array[@types.CardRecord],
  config : @types.PracticeConfig,
  now_ms : Int64,
  ahead : Bool,
  seed : Int64,
) -> StudySession {
  let selected = select_practice_cards(cards, config, now_ms, ahead, seed)
  let items : Array[SessionItem] = []
  for i = 0; i < selected.length(); i = i + 1 {
    let reverse = config.reverse_cards && i % 2 == 1
    let slot = if config.reverse_cards { i / 2 } else { i }
    let choice = config.multiple_choice &&
      config.selected_tags.length() == 1 &&
      slot % 2 == 0
    items.push({ card_uuid: selected[i].uuid, reversed: reverse, choice, })
  }
  {
    items,
    tags: config.selected_tags.copy(),
    again_count: 0,
    hard_count: 0,
    good_count: 0,
    easy_count: 0,
    finished: items.length() == 0,
  }
}

///|
fn split_whitespace_lower(query : String) -> Array[String] {
  let lower = query.to_lower()
  let tokens : Array[String] = []
  let mut buf = StringBuilder()
  let mut has = false
  for c in lower.iter() {
    if c.is_whitespace() {
      if has {
        tokens.push(buf.to_string())
        buf = StringBuilder()
        has = false
      }
    } else {
      buf.write_char(c)
      has = true
    }
  }
  if has {
    tokens.push(buf.to_string())
  }
  tokens
}

///|
pub fn filter_cards_search(
  cards : Array[@types.CardRecord],
  query : String,
  now_ms : Int64,
) -> Array[@types.CardRecord] {
  let required_tags : Array[String] = []
  let terms : Array[String] = []
  let mut only_flagged = false
  let mut bucket_filter : @types.Bucket? = None
  for token in split_whitespace_lower(query) {
    match token {
      "is:flagged" => only_flagged = true
      "is:due" => bucket_filter = Some(Due)
      "is:new" => bucket_filter = Some(New)
      _ =>
        if token.length() > 1 && token.has_prefix("#") {
          required_tags.push(token[1:].to_owned())
        } else {
          terms.push(token)
        }
    }
  }
  let out : Array[@types.CardRecord] = []
  for card in cards {
    if only_flagged && !card.flagged {
      continue
    }
    match bucket_filter {
      Some(expected) =>
        if @types.card_bucket(card, now_ms) != expected {
          continue
        }
      None => ()
    }
    let mut tags_ok = true
    for tag in required_tags {
      if !card.tags.contains(tag) {
        tags_ok = false
      }
    }
    if !tags_ok {
      continue
    }
    if terms.length() > 0 {
      let hay = StringBuilder()
      hay.write_string(card.front)
      hay.write_char('\n')
      hay.write_string(card.back)
      for tag in card.tags {
        hay.write_char('\n')
        hay.write_string(tag)
      }
      let haystack = hay.to_string().to_lower()
      let mut terms_ok = true
      for term in terms {
        if !haystack.contains(term) {
          terms_ok = false
        }
      }
      if !terms_ok {
        continue
      }
    }
    out.push(card)
  }
  out
}

///|
pub fn compute_tag_summaries(
  cards : Array[@types.CardRecord],
  now_ms : Int64,
  sort_by_ready~ : Bool = false,
) -> Array[@types.TagSummary] {
  let totals : Map[String, Int32] = Map([])
  let due_counts : Map[String, Int32] = Map([])
  let new_counts : Map[String, Int32] = Map([])
  for card in cards {
    let bucket = @types.card_bucket(card, now_ms)
    for tag in card.tags {
      totals.set(tag, totals.get(tag).unwrap_or(0) + 1)
      if bucket == Due {
        due_counts.set(tag, due_counts.get(tag).unwrap_or(0) + 1)
      }
      if bucket == New {
        new_counts.set(tag, new_counts.get(tag).unwrap_or(0) + 1)
      }
    }
  }
  let out : Array[@types.TagSummary] = []
  for name in totals.keys() {
    out.push({
      name,
      total: totals.get(name).unwrap_or(0),
      due: due_counts.get(name).unwrap_or(0),
      new_count: new_counts.get(name).unwrap_or(0),
    })
  }
  if sort_by_ready {
    out.sort_by(fn(a, b) {
      let ar = a.due + a.new_count
      let br = b.due + b.new_count
      if ar != br {
        if ar > br {
          -1
        } else {
          1
        }
      } else {
        a.name.lexical_compare(b.name)
      }
    })
  } else {
    out.sort_by(fn(a, b) { a.name.lexical_compare(b.name) })
  }
  out
}
