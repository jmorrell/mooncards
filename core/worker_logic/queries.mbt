///|
#derive(Eq, Debug)
pub(all) struct PaginatedCards {
  cards : Array[@types.CardRecord]
  total : Int32
  page : Int32
  per_page : Int32
}

///|
pub fn PaginatedCards::to_wire_json(self : PaginatedCards) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("cards", Json::array(self.cards.map(fn(c) { c.to_wire_json() })))
  m.set("total", Json::number(self.total.to_double()))
  m.set("page", Json::number(self.page.to_double()))
  m.set("per_page", Json::number(self.per_page.to_double()))
  Json::object(m)
}

///|
fn split_search_tokens(input : String) -> Array[String] {
  let out : Array[String] = []
  let chars = input.iter().collect()
  let mut buf = StringBuilder()
  let mut has_token = false
  for c in chars {
    if c.is_whitespace() {
      if has_token {
        out.push(buf.to_string())
        buf = StringBuilder()
        has_token = false
      }
    } else {
      buf.write_char(c)
      has_token = true
    }
  }
  if has_token {
    out.push(buf.to_string())
  }
  out
}

///|
fn card_matches_search_status(
  card : @types.CardRecord,
  status_filter : String,
  now_ms : Int64,
) -> Bool {
  if status_filter == "all" || status_filter.length() == 0 {
    return true
  }
  @types.card_bucket(card, now_ms).to_wire() == status_filter
}

///|
pub fn filter_and_paginate_cards(
  all_cards : Array[@types.CardRecord],
  search : String?,
  or_tags : Array[String],
  flagged : Bool?,
  status : String,
  page : Int32,
  per_page : Int32,
  now_ms : Int64,
) -> PaginatedCards {
  let required_tags : Array[String] = []
  let text_terms : Array[String] = []
  let mut flagged_only = flagged
  let mut status_filter = if status.length() == 0 { "all" } else { status }
  let raw_search = match search {
    Some(s) => s
    None => ""
  }
  let tokens = split_search_tokens(raw_search)
  for tok in tokens {
    let lower = tok.to_lower()
    if lower.has_prefix("#") && lower.length() > 1 {
      required_tags.push(lower[1:].to_owned())
    } else if lower == "is:flagged" {
      flagged_only = Some(true)
    } else if lower == "is:due" {
      status_filter = "due"
    } else if lower == "is:new" {
      status_filter = "new"
    } else {
      text_terms.push(lower)
    }
  }
  let or_tags_norm = @types.normalize_tags(or_tags)
  let filtered : Array[@types.CardRecord] = []
  for card in all_cards {
    let mut keep = true
    match flagged_only {
      Some(true) => if !card.flagged { keep = false }
      Some(false) => if card.flagged { keep = false }
      None => ()
    }
    if keep && !card_matches_search_status(card, status_filter, now_ms) {
      keep = false
    }
    if keep && or_tags_norm.length() > 0 {
      let mut matched = false
      for t in card.tags {
        if or_tags_norm.contains(t) {
          matched = true
        }
      }
      if !matched {
        keep = false
      }
    }
    if keep && required_tags.length() > 0 {
      for t in required_tags {
        if !card.tags.contains(t) {
          keep = false
        }
      }
    }
    if keep && text_terms.length() > 0 {
      let haystack = "\{card.front}\n\{card.back}\n\{card.tags.join(" ")}".to_lower()
      for term in text_terms {
        if !haystack.contains(term) {
          keep = false
        }
      }
    }
    if keep {
      filtered.push(card)
    }
  }
  let actual_page = if page < 1 { 1 } else { page }
  let clamped_per_page = if per_page < 1 {
    1
  } else if per_page > 200 {
    200
  } else {
    per_page
  }
  let start64 = (actual_page.to_int64() - 1L) * clamped_per_page.to_int64()
  let page_cards : Array[@types.CardRecord] = []
  if start64 < filtered.length().to_int64() {
    let start = start64.to_int()
    let mut count = 0
    let mut i = start
    while i < filtered.length() && count < clamped_per_page {
      page_cards.push(filtered[i])
      i = i + 1
      count = count + 1
    }
  }
  {
    cards: page_cards,
    total: filtered.length(),
    page: actual_page,
    per_page: clamped_per_page,
  }
}

///|
#derive(Eq, Debug)
pub(all) struct DueCardsResult {
  cards : Array[@types.CardRecord]
  due_total : Int32
  new_total : Int32
}

///|
pub fn DueCardsResult::to_wire_json(self : DueCardsResult) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("cards", Json::array(self.cards.map(fn(c) { c.to_wire_json() })))
  m.set("due_total", Json::number(self.due_total.to_double()))
  m.set("new_total", Json::number(self.new_total.to_double()))
  Json::object(m)
}

///|
fn compare_lex(a : String, b : String) -> Int32 {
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
fn stable_sort_due_cards(
  cards : Array[@types.CardRecord],
) -> Array[@types.CardRecord] {
  let out = cards.copy()
  for i = 1; i < out.length(); i = i + 1 {
    let current = out[i]
    let mut j = i - 1
    while j >= 0 &&
          compare_lex(
            out[j].next_due.unwrap_or(""),
            current.next_due.unwrap_or(""),
          ) >
          0 {
      out[j + 1] = out[j]
      j = j - 1
    }
    out[j + 1] = current
  }
  out
}

///|
fn stable_sort_new_cards(
  cards : Array[@types.CardRecord],
) -> Array[@types.CardRecord] {
  let out = cards.copy()
  for i = 1; i < out.length(); i = i + 1 {
    let current = out[i]
    let mut j = i - 1
    while j >= 0 && compare_lex(out[j].created_at, current.created_at) > 0 {
      out[j + 1] = out[j]
      j = j - 1
    }
    out[j + 1] = current
  }
  out
}

///|
pub fn select_due_cards(
  all_cards : Array[@types.CardRecord],
  limit : Int32,
  tags : Array[String],
  include_new : Bool,
  now_ms : Int64,
) -> DueCardsResult {
  let actual_limit = if limit < 1 {
    1
  } else if limit > 200 {
    200
  } else {
    limit
  }
  let tag_filter = @types.normalize_tags(tags)
  let eligible : Array[@types.CardRecord] = []
  for card in all_cards {
    if tag_filter.length() == 0 {
      eligible.push(card)
    } else {
      let mut matched = false
      for t in card.tags {
        if tag_filter.contains(t) {
          matched = true
        }
      }
      if matched {
        eligible.push(card)
      }
    }
  }
  let due : Array[@types.CardRecord] = []
  let fresh : Array[@types.CardRecord] = []
  for card in eligible {
    match @types.card_bucket(card, now_ms) {
      @types.Due => due.push(card)
      @types.New => if include_new { fresh.push(card) }
      @types.Scheduled => ()
    }
  }
  let sorted_due = stable_sort_due_cards(due)
  let sorted_fresh = stable_sort_new_cards(fresh)
  let combined : Array[@types.CardRecord] = []
  for c in sorted_due {
    combined.push(c)
  }
  for c in sorted_fresh {
    combined.push(c)
  }
  let cards : Array[@types.CardRecord] = []
  let mut i = 0
  while i < combined.length() && i < actual_limit {
    cards.push(combined[i])
    i = i + 1
  }
  { cards, due_total: sorted_due.length(), new_total: sorted_fresh.length(), }
}

///|
pub fn format_card_markdown(card : @types.CardRecord) -> String {
  let buf = StringBuilder()
  buf.write_string("---\nuuid: ")
  buf.write_string(card.uuid)
  buf.write_char('\n')
  if card.tags.length() > 0 {
    buf.write_string("tags: [")
    buf.write_string(card.tags.join(", "))
    buf.write_string("]\n")
  }
  buf.write_string("---\n\n")
  buf.write_string(card.front)
  buf.write_string("\n\n---\n\n")
  buf.write_string(card.back)
  buf.write_char('\n')
  buf.to_string()
}

///|
#derive(Eq, Debug)
pub(all) enum ReviewCheck {
  Proceed(Int64)
  Stale
}

///|
pub fn check_review_timestamp(
  last_reviewed : String?,
  requested_reviewed_at : String?,
  now_ms : Int64,
) -> ReviewCheck {
  let requested_ms = match requested_reviewed_at {
    None => now_ms
    Some(raw) =>
      match @types.parse_iso8601_ms(raw) {
        None => now_ms
        Some(ms) => if ms > now_ms { now_ms } else { ms }
      }
  }
  match last_reviewed {
    None => Proceed(requested_ms)
    Some(last_raw) =>
      match @types.parse_iso8601_ms(last_raw) {
        None => Proceed(requested_ms)
        Some(last_ms) =>
          if requested_ms < last_ms {
            Stale
          } else {
            Proceed(requested_ms)
          }
      }
  }
}
