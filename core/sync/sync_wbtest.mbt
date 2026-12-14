///|
fn make_card(
  uuid : String,
  front : String,
  back : String,
  tags : Array[String],
) -> @types.CardRecord {
  @types.CardRecord::new_blank(
    uuid, front, back, tags, "2026-12-08T12:00:00.000Z",
  )
}

///|
fn mutation_create(
  id : String,
  uuid : String,
  front : String,
  back : String,
) -> @types.PendingMutation {
  {
    id,
    kind: Create,
    card_uuid: uuid,
    front: Some(front),
    back: Some(back),
    tags: Some(["slang"]),
    context: Omit,
    flagged: None,
    timestamp: "2026-12-01T00:00:00.000Z",
  }
}

///|
fn mutation_update(id : String, uuid : String) -> @types.PendingMutation {
  {
    id,
    kind: Update,
    card_uuid: uuid,
    front: None,
    back: None,
    tags: None,
    context: Omit,
    flagged: None,
    timestamp: "2026-12-02T00:00:00.000Z",
  }
}

///|
fn stub_rate(
  card : @types.CardRecord,
  rating : @types.Rating,
  reviewed_ms : Int64,
) -> @types.CardRecord {
  let iso = @types.format_iso8601_ms(reviewed_ms)
  {
    ..card,
    times_reviewed: card.times_reviewed + 1,
    last_rating: Some(rating),
    last_reviewed: Some(iso),
    updated_at: iso,
    next_due: Some(iso),
  }
}

///|
test "apply mutation creates updates and deletes cards" {
  let result = apply_mutation(
    [],
    mutation_create("m1", "a", "  Chido  ", "Cool"),
  )
  assert_eq(result.length(), 1)
  assert_eq(result[0].uuid, "a")
  assert_eq(result[0].front, "Chido")
  assert_eq(result[0].back, "Cool")
  assert_eq(result[0].tags, ["slang"])
  assert_eq(result[0].created_at, "2026-12-01T00:00:00.000Z")
  assert_eq(result[0].updated_at, "2026-12-01T00:00:00.000Z")
  let patch : @types.PendingMutation = {
    id: "m2",
    kind: Update,
    card_uuid: "a",
    front: Some("  Edited  "),
    back: None,
    tags: Some(["#Tag", "tag", " Other "]),
    context: Set("  Friends  "),
    flagged: Some(true),
    timestamp: "2026-12-02T00:00:00.000Z",
  }
  let updated = apply_mutation(result, patch)
  assert_eq(updated[0].front, "Edited")
  assert_eq(updated[0].back, "Cool")
  assert_eq(updated[0].tags, ["other", "tag"])
  assert_eq(updated[0].context, Some("Friends"))
  assert_eq(updated[0].flagged, true)
  assert_eq(updated[0].updated_at, "2026-12-02T00:00:00.000Z")
  // Original input was not mutated.
  assert_eq(result[0].front, "Chido")
  let omitted_context = apply_mutation(updated, mutation_update("m3", "a"))
  assert_eq(omitted_context[0].context, Some("Friends"))
  let cleared : @types.PendingMutation = {
    ..mutation_update("m4", "a"),
    context: Clear,
    flagged: Some(false),
  }
  let cleared_cards = apply_mutation(omitted_context, cleared)
  assert_eq(cleared_cards[0].context, None)
  assert_eq(cleared_cards[0].flagged, false)
  let delete : @types.PendingMutation = {
    id: "m5",
    kind: Delete,
    card_uuid: "a",
    front: None,
    back: None,
    tags: None,
    context: Omit,
    flagged: None,
    timestamp: "2026-12-03T00:00:00.000Z",
  }
  assert_true(apply_mutation(cleared_cards, delete).is_empty())
}

///|
test "create inserts at front and replaces existing card" {
  let base = make_card("a", "A", "A", [])
  let created = apply_mutation([base], mutation_create("m", "b", "B", "B"))
  assert_eq(created.map(fn(c) { c.uuid }), ["b", "a"])
  let replacement = apply_mutation(
    created,
    mutation_create("m2", "a", "A2", "A2"),
  )
  assert_eq(replacement.map(fn(c) { c.uuid }), ["b", "a"])
  assert_eq(replacement[1].front, "A2")
}

///|
test "replay pending changes applies context mutations and reviews" {
  let create : @types.PendingMutation = {
    id: "1",
    kind: Create,
    card_uuid: "a",
    front: Some("Chido"),
    back: Some("Cool"),
    tags: Some(["slang"]),
    context: Set("  México  "),
    flagged: None,
    timestamp: "2026-12-01T00:00:00Z",
  }
  let update : @types.PendingMutation = {
    id: "2",
    kind: Update,
    card_uuid: "a",
    front: None,
    back: None,
    tags: None,
    context: Omit,
    flagged: Some(true),
    timestamp: "2026-12-02T00:00:00Z",
  }
  let review : @types.PendingReview = {
    client_review_id: "r",
    card_uuid: "a",
    rating: Good,
    mode: Flashcard,
    reviewed_at: "2026-12-03T00:00:00Z",
  }
  let replayed = replay_pending_changes(
    [],
    [create, update],
    [review],
    stub_rate,
    0L,
  )
  assert_eq(replayed.length(), 1)
  assert_eq(replayed[0].context, Some("México"))
  assert_eq(replayed[0].flagged, true)
  assert_eq(replayed[0].times_reviewed, 1)
  assert_eq(replayed[0].last_rating, Some(Good))
  assert_eq(replayed[0].last_reviewed, Some("2026-12-03T00:00:00.000Z"))
  assert_eq(replayed[0].next_due, Some("2026-12-03T00:00:00.000Z"))

  let base = replayed
  let edited = replay_pending_changes(
    base,
    [{ ..update, id: "3", context: Set("  Friends  "), flagged: None, }],
    [],
    stub_rate,
    0L,
  )
  assert_eq(edited[0].context, Some("Friends"))
  let cleared = replay_pending_changes(
    edited,
    [{ ..update, id: "4", context: Clear, flagged: None, }],
    [],
    stub_rate,
    0L,
  )
  assert_eq(cleared[0].context, None)
  // Input snapshot was not mutated.
  assert_eq(base[0].context, Some("México"))

  let bad_time : @types.PendingReview = {
    ..review,
    client_review_id: "r2",
    rating: Easy,
    reviewed_at: "not a date",
  }
  let fallback = replay_pending_changes(
    base,
    [],
    [bad_time],
    stub_rate,
    1_767_225_600_000L,
  )
  assert_eq(fallback[0].times_reviewed, 2)
  assert_eq(fallback[0].last_rating, Some(Easy))
  assert_eq(fallback[0].last_reviewed, Some("2026-01-01T00:00:00.000Z"))
}

///|
test "reconcile filters sent items and replays newer queued changes" {
  let stamp = "2026-08-01T23:58:00.000Z"
  let server_cards = [
    { ..make_card("a", "sent", "one", ["slang"]), },
    make_card("c", "x", "y", []),
  ]
  let sent_update : @types.PendingMutation = {
    id: "sent",
    kind: Update,
    card_uuid: "a",
    front: Some("sent"),
    back: None,
    tags: None,
    context: Omit,
    flagged: None,
    timestamp: stamp,
  }
  let update : @types.PendingMutation = {
    id: "update",
    kind: Update,
    card_uuid: "a",
    front: None,
    back: Some("newer"),
    tags: None,
    context: Clear,
    flagged: Some(true),
    timestamp: stamp,
  }
  let create : @types.PendingMutation = {
    id: "create",
    kind: Create,
    card_uuid: "b",
    front: Some("dos"),
    back: Some("two"),
    tags: Some(["numbers"]),
    context: Omit,
    flagged: None,
    timestamp: stamp,
  }
  let delete : @types.PendingMutation = {
    id: "delete",
    kind: Delete,
    card_uuid: "c",
    front: None,
    back: None,
    tags: None,
    context: Omit,
    flagged: None,
    timestamp: stamp,
  }
  let review : @types.PendingReview = {
    client_review_id: "review",
    card_uuid: "b",
    rating: Good,
    mode: Flashcard,
    reviewed_at: stamp,
  }
  let sent_review : @types.PendingReview = {
    ..review,
    client_review_id: "sent-review",
    card_uuid: "a",
    rating: Again,
  }
  let (merged, remaining_mutations, remaining_reviews) = reconcile_sync(
    server_cards,
    ["sent"],
    ["sent-review"],
    [sent_update, update, create, delete],
    [sent_review, review],
    stub_rate,
    0L,
  )
  assert_eq(remaining_mutations.map(fn(m) { m.id }), [
    "update", "create", "delete",
  ])
  assert_eq(remaining_reviews.map(fn(r) { r.client_review_id }), ["review"])
  assert_eq(merged.map(fn(c) { c.uuid }), ["b", "a"])
  let card_a = merged[1]
  assert_eq(card_a.front, "sent")
  assert_eq(card_a.back, "newer")
  assert_eq(card_a.flagged, true)
  assert_eq(card_a.context, None)
  let card_b = merged[0]
  assert_eq(card_b.times_reviewed, 1)
  assert_eq(card_b.last_rating, Some(Good))
  assert_eq(card_b.tags, ["numbers"])
}

///|
test "server url validation and normalization" {
  assert_eq(
    validate_server_url("  https://cards.example.org/ "),
    Some("https://cards.example.org"),
  )
  assert_eq(
    validate_server_url("https://cards.example.org///"),
    Some("https://cards.example.org"),
  )
  assert_eq(
    validate_server_url("https://cards.example.org/path/"),
    Some("https://cards.example.org/path"),
  )
  assert_eq(
    validate_server_url("http://localhost:3000/"),
    Some("http://localhost:3000"),
  )
  assert_eq(
    validate_server_url("http://127.0.0.1:8787//"),
    Some("http://127.0.0.1:8787"),
  )
  assert_eq(
    validate_server_url("http://[::1]:3000/"),
    Some("http://[::1]:3000"),
  )
  assert_eq(
    validate_server_url("http://foo.local:8080/x/"),
    Some("http://foo.local:8080/x"),
  )
  assert_eq(validate_server_url("not a server"), None)
  assert_eq(validate_server_url("ftp://example.com"), None)
  assert_eq(validate_server_url("https://"), None)
  assert_eq(validate_server_url("https://name:secret@cards.example.org"), None)
  assert_eq(validate_server_url("https://@cards.example.org"), None)
  assert_eq(validate_server_url("https://cards.example.org/?x=1"), None)
  assert_eq(validate_server_url("https://cards.example.org/#frag"), None)
  assert_eq(validate_server_url("http://example.com"), None)
  assert_eq(validate_server_url("http://foo.local.evil.com"), None)
  assert_eq(validate_server_url("http://LOCALHOST:3000"), None)
  assert_eq(validate_server_url("HTTPS://example.com"), None)
}

///|
test "mcp config is valid pretty sorted json" {
  let raw = build_mcp_config("https://cards.example.org", "example")
  let expected = "{\n  \"mcpServers\" : {\n    \"mooncards\" : {\n      \"headers\" : {\n        \"Authorization\" : \"Bearer example\"\n      },\n      \"type\" : \"http\",\n      \"url\" : \"https://cards.example.org/mcp\"\n    }\n  }\n}"
  assert_eq(raw, expected)
  let parsed = @json.parse(raw)
  match parsed {
    Object(root) =>
      match root.get("mcpServers") {
        Some(Object(servers)) =>
          match servers.get("mooncards") {
            Some(Object(server)) => {
              assert_eq(@types.json_get_string(server, "type"), Some("http"))
              assert_eq(
                @types.json_get_string(server, "url"),
                Some("https://cards.example.org/mcp"),
              )
              match server.get("headers") {
                Some(Object(headers)) =>
                  assert_eq(
                    @types.json_get_string(headers, "Authorization"),
                    Some("Bearer example"),
                  )
                _ => assert_true(false)
              }
            }
            _ => assert_true(false)
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  let escaped = build_mcp_config("https://cards.example.org", "a\"b\\c")
  assert_true(@json.parse(escaped) is Object(_))
}

///|
test "clipboard card formatting" {
  let card = {
    ..make_card("card-1", "¿Qué onda?", "What's up?", ["slang", "mexico"]),
    context: Some("Casual greeting"),
  }
  let text = format_clipboard_card(card)
  assert_eq(
    text, "Front: ¿Qué onda?\nBack: What's up?\nTags: #slang #mexico\nContext: Casual greeting\nCard ID: card-1",
  )
  let plain = make_card("card-2", "A", "B", [])
  assert_eq(format_clipboard_card(plain), "Front: A\nBack: B\nCard ID: card-2")
  let empty_context = { ..card, context: Some(""), }
  assert_eq(
    format_clipboard_card(empty_context),
    "Front: ¿Qué onda?\nBack: What's up?\nTags: #slang #mexico\nCard ID: card-1",
  )
}

///|
test "study stats counts sorts and wire json" {
  let now = @types.parse_iso8601_ms("2026-08-01T23:58:00.000Z").unwrap()
  let due = {
    ..make_card("due", "Due", "Back", ["shared", "travel"]),
    next_due: Some("2026-07-01T00:00:00.000Z"),
    flagged: true,
    times_reviewed: 3,
    lapses: 2,
    difficulty: 5.28243442,
    last_rating: Some(Again),
  }
  let fresh = {
    ..make_card("new", "New", "Back", ["shared"]),
    times_reviewed: 1,
    lapses: 0,
    difficulty: 6.79693258,
    last_rating: Some(Good),
  }
  let scheduled = {
    ..make_card("sched", "Sched", "Back", ["shared"]),
    next_due: Some("2029-01-01T00:00:00.000Z"),
    flagged: true,
  }
  let cards = [due, fresh, scheduled]
  let activity : Array[@types.DailyActivity] = [
    { date: "2026-07-31", count: 4, },
    { date: "2026-08-01", count: 1, },
  ]
  let stats = compute_study_stats(cards, activity, now)
  assert_eq(stats.total_cards, 3)
  assert_eq(stats.due_now, 1)
  assert_eq(stats.new_cards, 1)
  assert_eq(stats.scheduled_cards, 1)
  assert_eq(stats.flagged_count, 2)
  assert_eq(stats.reviews_last_30_days, 5)
  assert_eq(stats.tags.map(fn(t) { t.name }), ["shared", "travel"])
  assert_eq(stats.daily_activity, activity)
  assert_eq(stats.hardest_cards.length(), 2)
  assert_eq(stats.hardest_cards[0].uuid, "due")
  assert_eq(stats.hardest_cards[1].uuid, "new")
  assert_eq(stats.hardest_cards[0].difficulty, 5.28)
  assert_eq(stats.hardest_cards[1].difficulty, 6.8)
  assert_eq(stats.hardest_cards[0].last_rating, Some(Again))
  assert_eq(stats.flagged_cards.map(fn(c) { c.uuid }), ["due", "sched"])
  assert_eq(stats.flagged_cards[0].tags, ["shared", "travel"])

  let json = stats.to_wire_json()
  let root = match json {
    Object(m) => m
    _ => Map([])
  }
  assert_eq(@types.json_get_int(root, "total_cards"), Some(3))
  assert_eq(@types.json_get_int(root, "due_now"), Some(1))
  assert_eq(@types.json_get_int(root, "new_cards"), Some(1))
  assert_eq(@types.json_get_int(root, "scheduled_cards"), Some(1))
  assert_eq(@types.json_get_int(root, "flagged_count"), Some(2))
  assert_eq(@types.json_get_int(root, "reviews_last_30_days"), Some(5))
  assert_true(@json.parse(json.stringify()) is Object(_))
}
