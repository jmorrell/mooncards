///|
fn start_ms() -> Int64 {
  @types.parse_iso8601_ms("2026-08-01T23:58:00.000Z").unwrap()
}

///|
fn make_card(
  uuid : String,
  front : String,
  back : String,
  tags : Array[String],
  created_at : String,
) -> @types.CardRecord {
  @types.CardRecord::new_blank(uuid, front, back, tags, created_at)
}

///|
fn config_with(
  selected_tags : Array[String],
  card_count : Int32,
  reverse_cards : Bool,
  multiple_choice : Bool,
  shuffle : Bool,
  queue_mode : @types.QueueMode,
) -> @types.PracticeConfig {
  {
    selected_tags,
    card_count,
    reverse_cards,
    multiple_choice,
    shuffle,
    queue_mode,
  }
}

///|
test "queue modes shuffle off and ahead fallback" {
  let start = start_ms()
  let cards : Array[@types.CardRecord] = []
  for i = 0; i < 8; i = i + 1 {
    cards.push(
      make_card(
        "id-\{i}",
        "Card \{i}",
        "Answer \{i}",
        ["shared"],
        "2026-01-0\{i + 1}",
      ),
    )
  }
  for i = 0; i < 4; i = i + 1 {
    cards[i] = { ..cards[i], next_due: Some("2026-01-0\{i + 1}T00:00:00Z"), }
  }
  cards[7] = { ..cards[7], next_due: Some("2029-01-01T00:00:00Z"), }
  let config = config_with(["shared"], 5, true, true, false, Mix)
  let reversed_cards = cards.rev()
  let selected = select_practice_cards(reversed_cards, config, start, false, 1L)
  let expected_ids = ["id-0", "id-1", "id-2", "id-4", "id-5"]
  assert_eq(selected.map(fn(c) { c.uuid }), expected_ids)
  let session = build_study_session(reversed_cards, config, start, false, 1L)
  assert_eq(session.items.map(fn(item) { item.reversed }), [
    false, true, false, true, false,
  ])
  assert_eq(session.items.map(fn(item) { item.choice }), [
    true, true, false, false, true,
  ])
  assert_false(session.finished)
  assert_eq(session.completed(), 0)

  let due_config = { ..config, queue_mode: DueFirst, }
  let due_first = select_practice_cards(
    reversed_cards, due_config, start, false, 1L,
  )
  assert_eq(due_first.map(fn(c) { c.uuid }), [
    "id-0", "id-1", "id-2", "id-3", "id-4",
  ])

  let new_config = { ..config, queue_mode: NewOnly, }
  assert_eq(ready_count(reversed_cards, new_config, start), 3)
  let new_only = select_practice_cards(
    reversed_cards, new_config, start, false, 1L,
  )
  assert_eq(new_only.map(fn(c) { c.uuid }), ["id-4", "id-5", "id-6"])

  let stats = compute_tag_summaries(cards, start, sort_by_ready=true)
  assert_eq(stats.length(), 1)
  assert_eq(stats[0].due + stats[0].new_count, 7)
  assert_eq(stats[0].total, 8)

  let only_scheduled = [cards[7]]
  assert_true(
    select_practice_cards(only_scheduled, new_config, start, false, 1L).is_empty(),
  )
  let ahead = select_practice_cards(only_scheduled, new_config, start, true, 1L)
  assert_eq(ahead.length(), 1)
  assert_eq(ahead[0].uuid, "id-7")
}

///|
test "again moves to end as plain card" {
  let session : StudySession = {
    items: [
      { card_uuid: "a", reversed: true, choice: true, },
      { card_uuid: "b", reversed: false, choice: false, },
    ],
    tags: [],
    again_count: 0,
    hard_count: 0,
    good_count: 0,
    easy_count: 0,
    finished: false,
  }
  let after_again = session.advance(Again)
  assert_eq(after_again.items.map(fn(i) { i.card_uuid }), ["b", "a"])
  assert_false(after_again.items[1].choice)
  assert_true(after_again.items[1].reversed)
  assert_eq(after_again.completed(), 0)
  assert_eq(after_again.again_count, 1)
  assert_false(after_again.finished)
  let after_good = after_again.advance(Good)
  let after_easy = after_good.advance(Easy)
  assert_true(after_easy.finished)
  assert_eq(after_easy.completed(), 2)
  assert_eq(after_easy.again_count, 1)
  assert_eq(after_easy.good_count, 1)
  assert_eq(after_easy.easy_count, 1)
  let after_empty = after_easy.advance(Hard)
  assert_eq(after_empty, after_easy)
}

///|
test "combined library filters and activity" {
  let start = start_ms()
  let mut due = make_card(
    "due",
    "Ahorita",
    "Right now",
    ["slang"],
    "2026-01-01T00:00:00.000Z",
  )
  due = {
    ..due,
    flagged: true,
    next_due: Some(@types.format_iso8601_ms(start)),
  }
  let due_tags = due.tags.copy()
  due_tags.push("travel")
  due = { ..due, tags: due_tags, }
  let other = make_card(
    "other",
    "Ahorita",
    "Later",
    ["slang"],
    "2026-01-02T00:00:00.000Z",
  )
  let cards = [due, other]
  assert_eq(
    filter_cards_search(cards, "Right #Slang #travel IS:flagged is:due", start),
    [due],
  )
  assert_eq(filter_cards_search(cards, "is:new ahorita", start), [other])
  assert_eq(filter_cards_search(cards, "#slang #other", start), [])
  assert_eq(filter_cards_search(cards, "", start), cards)
  assert_eq(filter_cards_search(cards, "is:due", start), [due])
}

///|
test "tag summaries sort alphabetically or by ready count" {
  let start = start_ms()
  let mut a = make_card("a", "A", "A", ["zeta"], "2026-01-01T00:00:00.000Z")
  a = { ..a, next_due: Some("2026-07-01T00:00:00.000Z"), }
  let b = make_card("b", "B", "B", ["alpha"], "2026-01-02T00:00:00.000Z")
  let c = make_card(
    "c",
    "C",
    "C",
    ["alpha", "zeta"],
    "2026-01-03T00:00:00.000Z",
  )
  let d = make_card("d", "D", "D", ["zeta"], "2026-01-04T00:00:00.000Z")
  let cards = [a, b, c, d]
  let alphabetical = compute_tag_summaries(cards, start)
  assert_eq(alphabetical.map(fn(t) { t.name }), ["alpha", "zeta"])
  let by_ready = compute_tag_summaries(cards, start, sort_by_ready=true)
  assert_eq(by_ready.map(fn(t) { t.name }), ["zeta", "alpha"])
  assert_eq(by_ready[0].due, 1)
  assert_eq(by_ready[0].new_count, 2)
  assert_eq(by_ready[0].total, 3)
  assert_eq(by_ready[1].new_count, 2)
}

///|
test "tag filters use OR and scheduled cards are excluded" {
  let start = start_ms()
  let a = make_card("a", "A", "A", ["one"], "2026-01-01T00:00:00.000Z")
  let b = make_card("b", "B", "B", ["two"], "2026-01-02T00:00:00.000Z")
  let c0 = make_card("c", "C", "C", ["two"], "2026-01-03T00:00:00.000Z")
  let c = { ..c0, next_due: Some("2029-01-01T00:00:00.000Z"), }
  let config = config_with(["one", "two"], 10, false, false, false, Mix)
  assert_eq(ready_count([a, b, c], config, start), 2)
  let picked = select_practice_cards([a, b, c], config, start, false, 5L)
  assert_eq(picked.map(fn(card) { card.uuid }), ["a", "b"])
}

///|
test "shuffle is deterministic for a given seed" {
  let start = start_ms()
  let cards : Array[@types.CardRecord] = []
  for i = 0; i < 10; i = i + 1 {
    cards.push(
      make_card(
        "id-\{i}",
        "Front \{i}",
        "Back \{i}",
        ["tag"],
        "2026-01-0\{i + 1}",
      ),
    )
  }
  let config = config_with(["tag"], 5, true, true, true, NewOnly)
  let a = select_practice_cards(cards, config, start, false, 99L)
  let b = select_practice_cards(cards, config, start, false, 99L)
  assert_eq(a.map(fn(c) { c.uuid }), b.map(fn(c) { c.uuid }))
  assert_eq(a.length(), 5)
  // No duplicates from the shuffle.
  let seen : Map[String, Bool] = Map([])
  for card in a {
    seen.set(card.uuid, true)
  }
  assert_eq(seen.length(), 5)
}
