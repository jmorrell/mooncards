///|
extern "js" fn make_test_sql_handle() -> @worker_runtime.SqlHandle =
  #| () => {
  #|   const { DatabaseSync } = require('node:sqlite');
  #|   const db = new DatabaseSync(':memory:');
  #|   return {
  #|     exec(sql, ...params) {
  #|       const raw = String(sql);
  #|       const stripped = raw.replace(/--[^\n]*/g, '').trim();
  #|       const firstWord = (stripped.match(/^[A-Za-z]+/) || [''])[0].toLowerCase();
  #|       if (
  #|         params.length === 0 &&
  #|         (stripped.includes(';') ||
  #|           ['create', 'drop', 'alter', 'pragma', 'begin', 'commit', 'rollback'].includes(firstWord))
  #|       ) {
  #|         db.exec(raw);
  #|         return { toArray: () => [], one: () => undefined, rowsWritten: 0 };
  #|       }
  #|       const stmt = db.prepare(raw);
  #|       const returnsRows =
  #|         firstWord === 'select' || firstWord === 'with' || /\breturning\b/i.test(stripped);
  #|       if (returnsRows) {
  #|         const rows = stmt.all(...params);
  #|         return { toArray: () => rows, one: () => rows[0], rowsWritten: 0 };
  #|       }
  #|       const info = stmt.run(...params);
  #|       const changes = Number(info.changes ?? 0);
  #|       const lastId =
  #|         info.lastInsertRowid !== undefined ? Number(info.lastInsertRowid) : 0;
  #|       return {
  #|         toArray: () => [],
  #|         one: () => undefined,
  #|         rowsWritten: changes,
  #|         lastInsertRowid: lastId,
  #|         changes: changes,
  #|       };
  #|     },
  #|   };
  #| }

///|
fn setup_test_db() -> @worker_runtime.SqlHandle {
  let sql = make_test_sql_handle()
  init_schema(sql)
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO users (username, password_hash, card_style, speech_lang, created_at) VALUES (?, ?, ?, ?, ?)",
    [
      @worker_runtime.Str("alice"),
      @worker_runtime.Str("hash"),
      @worker_runtime.Str("sans"),
      @worker_runtime.Str("es-MX"),
      @worker_runtime.Str("2026-01-01T00:00:00.000Z"),
    ],
  )
  sql
}

///|
fn mk_create(
  front : String,
  back : String,
  uuid~ : String? = None,
  context~ : @types.ContextPatch = @types.Omit,
  tags~ : Array[String] = [],
  flagged~ : Bool = false,
) -> @worker_logic.ValidatedCardCreate {
  { uuid, front, back, context, tags, flagged, }
}

///|
fn mk_patch(
  front~ : String? = None,
  back~ : String? = None,
  context~ : @types.ContextPatch = @types.Omit,
  tags~ : Array[String]? = None,
  flagged~ : Bool? = None,
) -> @worker_logic.ValidatedCardPatch {
  { uuid: None, front, back, context, tags, flagged, }
}

///|
fn tag_total(tags : Array[@types.TagSummary], name : String) -> Int32 {
  for tag in tags {
    if tag.name == name {
      return tag.total
    }
  }
  -1
}

///|
test "init_schema and create card with tags and context" {
  let sql = setup_test_db()
  let card = match
    create_card(
      sql,
      1,
      mk_create(
        "  Hola  ",
        " Hello ",
        uuid=Some("card-1"),
        context=@types.Set("  greeting  "),
        tags=["#Spanish", "food", "spanish"],
        flagged=true,
      ),
    ) {
    Some(c) => c
    None => fail("expected card")
  }
  assert_eq(card.uuid, "card-1")
  assert_eq(card.front, "Hola")
  assert_eq(card.back, "Hello")
  assert_eq(card.context, Some("greeting"))
  assert_eq(card.tags, ["food", "spanish"])
  assert_true(card.flagged)
  assert_eq(card.times_reviewed, 0)
  let found = get_card_by_uuid(sql, 1, "card-1").unwrap()
  assert_eq(found.card, card)
  assert_true(found.id > 0)
  assert_eq(get_card_by_uuid(sql, 1, "missing"), None)

  let generated = create_card(sql, 1, mk_create("Q", "A")).unwrap()
  assert_eq(generated.uuid.length(), 36)

  let upserted = create_card(
    sql,
    1,
    mk_create("Hola 2", "Hello 2", uuid=Some("card-1")),
  ).unwrap()
  assert_eq(upserted.front, "Hola 2")
  assert_eq(upserted.context, Some("greeting"))
  assert_eq(upserted.tags, [])
}

///|
test "update_card handles omit, set, and clear context" {
  let sql = setup_test_db()
  let _ = create_card(
    sql,
    1,
    mk_create(
      "Front",
      "Back",
      uuid=Some("u1"),
      context=@types.Set("orig"),
      tags=["one"],
      flagged=true,
    ),
  )
  let omitted = update_card(
    sql,
    1,
    "u1",
    mk_patch(front=Some(" Front 2 "), context=@types.Omit),
  ).unwrap()
  assert_eq(omitted.front, "Front 2")
  assert_eq(omitted.context, Some("orig"))
  assert_eq(omitted.tags, ["one"])
  assert_eq(omitted.flagged, true)

  let set_new = update_card(
    sql,
    1,
    "u1",
    mk_patch(
      context=@types.Set("  new note "),
      tags=Some(["two"]),
      flagged=Some(false),
    ),
  ).unwrap()
  assert_eq(set_new.context, Some("new note"))
  assert_eq(set_new.tags, ["two"])
  assert_eq(set_new.flagged, false)

  let cleared = update_card(sql, 1, "u1", mk_patch(context=@types.Clear)).unwrap()
  assert_eq(cleared.context, None)
  assert_eq(cleared.tags, ["two"])

  assert_eq(
    update_card(sql, 1, "missing", mk_patch(context=@types.Clear)),
    None,
  )
}

///|
test "delete_card soft deletes and removes tags" {
  let sql = setup_test_db()
  let _ = create_card(
    sql,
    1,
    mk_create("Front", "Back", uuid=Some("u1"), tags=["tag"]),
  )
  assert_eq(get_all_active_cards(sql, 1).length(), 1)
  assert_true(delete_card(sql, 1, "u1"))
  assert_eq(get_card_by_uuid(sql, 1, "u1"), None)
  assert_eq(get_all_active_cards(sql, 1).length(), 0)
  assert_false(delete_card(sql, 1, "u1"))
}

///|
test "bulk_create_cards skips duplicates and blank cards" {
  let sql = setup_test_db()
  let _ = create_card(sql, 1, mk_create("One", "1")).unwrap()
  let res = bulk_create_cards(sql, 1, [
    mk_create("one", "dup"),
    mk_create("Two", "2"),
    mk_create("   ", "bad"),
    mk_create("two", "dup2"),
  ])
  assert_eq(res.created.length(), 1)
  assert_eq(res.created[0].front, "Two")
  assert_eq(res.skipped, 3)
  let res2 = bulk_create_cards(
    sql,
    1,
    [mk_create("two", "dup3")],
    skip_duplicates=false,
  )
  assert_eq(res2.created.length(), 1)
  assert_eq(res2.skipped, 0)
}

///|
test "list_cards and select_due_cards delegate filtering" {
  let sql = setup_test_db()
  let _ = create_card(
    sql,
    1,
    mk_create("Hola", "Hello", uuid=Some("c1"), tags=["spanish"], flagged=true),
  ).unwrap()
  let _ = create_card(
    sql,
    1,
    mk_create("Adiós", "Goodbye", uuid=Some("c2"), tags=["spanish"]),
  ).unwrap()
  let listed = list_cards(
    sql,
    1,
    search=Some("#spanish"),
    tags=["spanish"],
    flagged=Some(true),
    status="new",
    page=1,
    per_page=10,
  )
  assert_eq(listed.total, 1)
  assert_eq(listed.cards.length(), 1)
  assert_eq(listed.cards[0].uuid, "c1")
  let due = select_due_cards(
    sql,
    1,
    limit=20,
    tags=["spanish"],
    include_new=true,
  )
  assert_eq(due.new_total, 2)
  assert_eq(due.cards.length(), 2)
  let due_no_new = select_due_cards(sql, 1, include_new=false)
  assert_eq(due_no_new.cards.length(), 0)
}

///|
test "apply_review applied, duplicate, stale, invalid, and not found" {
  let sql = setup_test_db()
  let _ = create_card(
    sql,
    1,
    mk_create("Hola", "Hello", uuid=Some("card-1"), tags=["spanish"]),
  ).unwrap()
  assert_eq(apply_review(sql, 1, "card-1", "bogus"), InvalidRating)
  assert_eq(apply_review(sql, 1, "missing", "Good"), NotFound)
  let now = @worker_runtime.now_ms()
  let t1 = @types.format_iso8601_ms(now - 10_000L)
  let t0 = @types.format_iso8601_ms(now - 20_000L)
  let outcome = apply_review(
    sql,
    1,
    "card-1",
    "good",
    client_review_id=Some("rev-1"),
    reviewed_at=Some(t1),
  )
  match outcome {
    Applied(card) => {
      assert_eq(card.times_reviewed, 1)
      assert_eq(card.last_rating, Some(@types.Good))
      assert_eq(card.last_reviewed, Some(t1))
      assert_true(card.next_due is Some(_))
      assert_true(card.stability > 0.0)
    }
    _ => fail("expected applied review")
  }
  match
    apply_review(sql, 1, "card-1", "Again", client_review_id=Some("rev-1")) {
    Duplicate(Some(card)) => {
      assert_eq(card.times_reviewed, 1)
      assert_eq(card.last_rating, Some(@types.Good))
    }
    _ => fail("expected duplicate review")
  }
  match apply_review(sql, 1, "card-1", "Easy", reviewed_at=Some(t0)) {
    Stale(card) => assert_eq(card.times_reviewed, 1)
    _ => fail("expected stale review")
  }
  let found = get_card_by_uuid(sql, 1, "card-1").unwrap()
  let reviews = get_card_reviews(sql, 1, found.id)
  assert_eq(reviews.length(), 1)
  assert_eq(reviews[0].rating, "Good")
  assert_eq(reviews[0].mode, "flashcard")
  assert_eq(reviews[0].reviewed_at, t1)
  assert_true(reviews[0].stability is Some(_))
  assert_true(reviews[0].difficulty is Some(_))
  let review_json = reviews[0].to_wire_json().stringify()
  assert_true(review_json.contains("\"rating\":\"Good\""))
}

///|
test "rename_tag moves cards and reports affected count" {
  let sql = setup_test_db()
  let _ = create_card(
    sql,
    1,
    mk_create("A", "a", uuid=Some("a"), tags=["old", "keep"]),
  ).unwrap()
  let _ = create_card(sql, 1, mk_create("B", "b", uuid=Some("b"), tags=["old"])).unwrap()
  match rename_tag(sql, 1, "#OLD", "New Tag") {
    Ok(res) => {
      assert_eq(res.affected_cards, 2)
      assert_eq(res.from, "old")
      assert_eq(res.to, "new tag")
      let wire = res.to_wire_json().stringify()
      assert_true(wire.contains("\"affected_cards\":2"))
    }
    Err(_) => fail("expected rename to succeed")
  }
  let a = get_card_by_uuid(sql, 1, "a").unwrap().card
  assert_eq(a.tags, ["keep", "new tag"])
  let b = get_card_by_uuid(sql, 1, "b").unwrap().card
  assert_eq(b.tags, ["new tag"])
  match rename_tag(sql, 1, "old", "new tag") {
    Ok(res) => assert_eq(res.affected_cards, 0)
    Err(_) => fail("expected no-op rename")
  }
  match rename_tag(sql, 1, "   ", "new tag") {
    Ok(_) => fail("expected invalid tag error")
    Err(_) => ()
  }
  match rename_tag(sql, 1, "#New Tag", "new tag") {
    Ok(res) => assert_eq(res.affected_cards, 0)
    Err(_) => fail("expected same-name no-op")
  }
}

///|
test "process_sync applies mutations and reviews and returns snapshot" {
  let sql = setup_test_db()
  let now = @worker_runtime.now_ms()
  let t1 = @types.format_iso8601_ms(now - 5_000L)
  let user : @types.UserProfile = {
    username: "alice",
    card_style: @types.Serif,
    speech_lang: "es-MX",
  }
  let payload : @types.SyncRequest = {
    mutations: [
      {
        id: "m1",
        kind: @types.Create,
        card_uuid: "sync-1",
        front: Some("Hola"),
        back: Some("Hello"),
        tags: Some(["spanish"]),
        context: @types.Set("greeting"),
        flagged: Some(true),
        timestamp: "2026-01-01T00:00:00.000Z",
      },
      {
        id: "m2",
        kind: @types.Update,
        card_uuid: "sync-1",
        front: Some("Hola!"),
        back: None,
        tags: Some(["spanish", "greeting"]),
        context: @types.Omit,
        flagged: Some(false),
        timestamp: "2026-01-01T00:00:01.000Z",
      },
      {
        id: "m3",
        kind: @types.Create,
        card_uuid: "sync-2",
        front: Some("Adiós"),
        back: Some("Goodbye"),
        tags: Some(["spanish"]),
        context: @types.Omit,
        flagged: None,
        timestamp: "2026-01-01T00:00:02.000Z",
      },
      {
        id: "m4",
        kind: @types.Delete,
        card_uuid: "sync-2",
        front: None,
        back: None,
        tags: None,
        context: @types.Omit,
        flagged: None,
        timestamp: "2026-01-01T00:00:03.000Z",
      },
    ],
    reviews: [
      {
        client_review_id: "rev-1",
        card_uuid: "sync-1",
        rating: @types.Good,
        mode: @types.Flashcard,
        reviewed_at: t1,
      },
      {
        client_review_id: "rev-1",
        card_uuid: "sync-1",
        rating: @types.Again,
        mode: @types.Choice,
        reviewed_at: t1,
      },
      {
        client_review_id: "rev-2",
        card_uuid: "sync-missing",
        rating: @types.Good,
        mode: @types.Choice,
        reviewed_at: t1,
      },
    ],
  }
  let res = process_sync(sql, 1, user, payload)
  assert_eq(res.applied_mutations, 4)
  assert_eq(res.applied_reviews, 1)
  assert_eq(res.skipped_reviews, 2)
  assert_eq(res.cards.length(), 1)
  let card = res.cards[0]
  assert_eq(card.uuid, "sync-1")
  assert_eq(card.front, "Hola!")
  assert_eq(card.back, "Hello")
  assert_eq(card.context, Some("greeting"))
  assert_eq(card.tags, ["spanish", "greeting"])
  assert_eq(card.flagged, false)
  assert_eq(card.times_reviewed, 1)
  assert_eq(card.last_rating, Some(@types.Good))
  assert_eq(res.user, user)
  assert_eq(res.activity.length(), 1)
  assert_eq(res.activity[0].count, 1)
  assert_eq(tag_total(res.tags, "spanish"), 1)
  assert_eq(tag_total(res.tags, "greeting"), 1)
  let wire = sync_response_to_json(res).stringify()
  assert_true(wire.contains("\"applied_mutations\":4"))
  assert_true(wire.contains("\"uuid\":\"sync-1\""))

  let stats = get_study_stats(sql, 1)
  assert_eq(stats.total_cards, 1)
  assert_eq(stats.new_cards, 0)
  assert_eq(stats.scheduled_cards, 1)
  assert_eq(stats.due_now, 0)
  assert_eq(stats.reviews_last_30_days, 1)
  assert_eq(stats.daily_activity.length(), 1)
  assert_eq(tag_total(stats.tags, "spanish"), 1)
}

///|
test "list_api_keys returns rows in creation order" {
  let sql = setup_test_db()
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO api_keys (user_id, name, lookup, key_hash, created_at, last_used_at) VALUES (?, ?, ?, ?, ?, ?)",
    [
      @worker_runtime.Int(1),
      @worker_runtime.Str("laptop"),
      @worker_runtime.Str("lookup-1"),
      @worker_runtime.Str("hash-1"),
      @worker_runtime.Str("2026-01-01T00:00:00.000Z"),
      @worker_runtime.Null,
    ],
  )
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO api_keys (user_id, name, lookup, key_hash, created_at, last_used_at) VALUES (?, ?, ?, ?, ?, ?)",
    [
      @worker_runtime.Int(1),
      @worker_runtime.Str("phone"),
      @worker_runtime.Str("lookup-2"),
      @worker_runtime.Str("hash-2"),
      @worker_runtime.Str("2026-01-02T00:00:00.000Z"),
      @worker_runtime.Str("2026-01-03T00:00:00.000Z"),
    ],
  )
  let keys = list_api_keys(sql, 1)
  assert_eq(keys.length(), 2)
  assert_eq(keys[0].name, "phone")
  assert_eq(keys[0].last_used_at, Some("2026-01-03T00:00:00.000Z"))
  assert_eq(keys[1].name, "laptop")
  assert_eq(keys[1].last_used_at, None)
  let wire = keys[1].to_wire_json().stringify()
  assert_true(wire.contains("\"last_used_at\":null"))
}
