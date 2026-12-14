///|
test "validate auth credentials setup and login" {
  assert_eq(
    validate_auth_credentials("  alice  ", "secret", true),
    Ok(("alice", "secret")),
  )
  assert_eq(
    validate_auth_credentials("alice", "123456", true),
    Ok(("alice", "123456")),
  )
  assert_true(validate_auth_credentials("a", "123456", true) is Err(_))
  assert_true(validate_auth_credentials("  a  ", "123456", true) is Err(_))
  let long_name = "a".repeat(65)
  assert_true(validate_auth_credentials(long_name, "123456", true) is Err(_))
  let max_name = "a".repeat(64)
  assert_true(validate_auth_credentials(max_name, "123456", true) is Ok(_))
  assert_true(validate_auth_credentials("alice", "12345", true) is Err(_))
  assert_eq(
    validate_auth_credentials("  bob  ", " pw ", false),
    Ok(("bob", " pw ")),
  )
  assert_true(validate_auth_credentials("   ", "pw", false) is Err(_))
  assert_true(validate_auth_credentials("bob", "", false) is Err(_))
  assert_true(validate_auth_credentials("bob", "   ", false) is Err(_))
}

///|
test "validate password change" {
  assert_eq(validate_password_change("old", "newpw1"), Ok(()))
  assert_true(validate_password_change("", "newpw1") is Err(_))
  assert_true(validate_password_change("old", "12345") is Err(_))
  assert_true(validate_password_change("old", "") is Err(_))
  assert_eq(validate_password_change("old", "123456"), Ok(()))
}

///|
test "validate profile patch" {
  assert_eq(
    validate_profile_patch(
      Some("serif"),
      Some("  en-US  "),
      @types.Sans,
      "es-MX",
    ),
    (@types.Serif, "en-US"),
  )
  assert_eq(
    validate_profile_patch(Some("mono"), None, @types.Serif, "es-MX"),
    (@types.Mono, "es-MX"),
  )
  assert_eq(
    validate_profile_patch(Some("bogus"), Some("   "), @types.Mono, "es-MX"),
    (@types.Mono, "es-MX"),
  )
  assert_eq(
    validate_profile_patch(
      Some("SERIF"),
      Some("x".repeat(30)),
      @types.Sans,
      "es-MX",
    ),
    (@types.Sans, "xxxxxxxxxxxxxxxxxxxx"),
  )
  assert_eq(
    validate_profile_patch(None, None, @types.Serif, "ja-JP"),
    (@types.Serif, "ja-JP"),
  )
}

///|
test "parse card create json variants" {
  let j = @json.parse(
    "{\"uuid\":\" u1 \",\"front\":\"  Front  \",\"back\":\" Back \",\"context\":\"  note  \",\"tags\":\"#Spanish, food, spanish\",\"flagged\":true}",
  )
  match parse_card_create_json(j) {
    Ok(c) => {
      assert_eq(c.uuid, Some("u1"))
      assert_eq(c.front, "Front")
      assert_eq(c.back, "Back")
      assert_eq(c.context, @types.Set("note"))
      assert_eq(c.tags, ["food", "spanish"])
      assert_eq(c.flagged, true)
    }
    Err(_) => fail("expected valid card create")
  }
  let minimal = @json.parse("{\"front\":\"A\",\"back\":\"B\"}")
  match parse_card_create_json(minimal) {
    Ok(c) => {
      assert_eq(c.uuid, None)
      assert_eq(c.context, @types.Omit)
      assert_eq(c.tags, [])
      assert_eq(c.flagged, false)
    }
    Err(_) => fail("expected minimal card create")
  }
  let clear_null = @json.parse(
    "{\"front\":\"A\",\"back\":\"B\",\"context\":null,\"tags\":[\"z\",\"A\",\"z\"]}",
  )
  match parse_card_create_json(clear_null) {
    Ok(c) => {
      assert_eq(c.context, @types.Clear)
      assert_eq(c.tags, ["a", "z"])
    }
    Err(_) => fail("expected clear context card create")
  }
  let clear_blank = @json.parse(
    "{\"front\":\"A\",\"back\":\"B\",\"context\":\"   \"}",
  )
  match parse_card_create_json(clear_blank) {
    Ok(c) => assert_eq(c.context, @types.Clear)
    Err(_) => fail("expected blank context to clear")
  }
  let bad_cases = [
    "{\"front\":\"\",\"back\":\"B\"}", "{\"front\":\"   \",\"back\":\"B\"}", "{\"front\":\"A\"}",
    "{\"front\":\"A\",\"back\":\"   \"}", "{\"front\":1,\"back\":\"B\"}", "{\"front\":\"A\",\"back\":\"B\",\"context\":42}",
    "{\"front\":\"A\",\"back\":\"B\",\"tags\":42}", "{\"front\":\"A\",\"back\":\"B\",\"tags\":[1]}",
    "{\"front\":\"A\",\"back\":\"B\",\"flagged\":\"yes\"}", "{\"front\":\"A\",\"back\":\"B\",\"uuid\":\"  \"}",
    "{\"front\":\"A\",\"back\":\"B\",\"uuid\":5}", "[]", "\"nope\"",
  ]
  for raw in bad_cases {
    match parse_card_create_json(@json.parse(raw)) {
      Ok(_) => fail("expected invalid create: \{raw}")
      Err(_) => ()
    }
  }
}

///|
test "parse card patch json variants" {
  let patch = @json.parse(
    "{\"uuid\":\" u1 \",\"front\":\" New \",\"flagged\":false}",
  )
  match parse_card_patch_json(patch) {
    Ok(p) => {
      assert_eq(p.uuid, Some("u1"))
      assert_eq(p.front, Some("New"))
      assert_eq(p.back, None)
      assert_eq(p.context, @types.Omit)
      assert_eq(p.tags, None)
      assert_eq(p.flagged, Some(false))
    }
    Err(_) => fail("expected valid patch")
  }
  let clear = @json.parse("{\"context\":null}")
  match parse_card_patch_json(clear) {
    Ok(p) => assert_eq(p.context, @types.Clear)
    Err(_) => fail("expected null clear")
  }
  let blank = @json.parse("{\"context\":\"  \"}")
  match parse_card_patch_json(blank) {
    Ok(p) => assert_eq(p.context, @types.Clear)
    Err(_) => fail("expected blank clear")
  }
  let set = @json.parse("{\"context\":\"  note  \",\"tags\":\"a, #B, a\"}")
  match parse_card_patch_json(set) {
    Ok(p) => {
      assert_eq(p.context, @types.Set("note"))
      assert_eq(p.tags, Some(["a", "b"]))
    }
    Err(_) => fail("expected set context and tags")
  }
  let tags_arr = @json.parse("{\"tags\":[\"Z\",\"a\"]}")
  match parse_card_patch_json(tags_arr) {
    Ok(p) => assert_eq(p.tags, Some(["a", "z"]))
    Err(_) => fail("expected tags array")
  }
  let bad_cases = [
    "{\"front\":\"  \"}", "{\"back\":\"\"}", "{\"front\":42}", "{\"context\":42}",
    "{\"tags\":[true]}", "{\"flagged\":1}", "{\"uuid\":\" \"}", "[]", "null",
  ]
  for raw in bad_cases {
    match parse_card_patch_json(@json.parse(raw)) {
      Ok(_) => fail("expected invalid patch: \{raw}")
      Err(_) => ()
    }
  }
}

///|
test "parse sync request sorts and validates entries" {
  let raw =
    #|{"mutations":[
    #|  {"id":"m2","type":"update","card_uuid":"u1","front":"Late","timestamp":"2026-01-02"},
    #|  {"id":"m1","type":"create","card_uuid":"u1","front":"Early","back":"B","context":" n ","tags":["x"],"flagged":true,"timestamp":"2026-01-01"},
    #|  {"id":"m3","type":"delete","card_uuid":"u2","context":null,"timestamp":"2026-01-02"}
    #|],"reviews":[
    #|  {"client_review_id":"r2","card_uuid":"u1","rating":"Good","mode":"choice","reviewed_at":"2026-01-02T00:00:00Z"},
    #|  {"client_review_id":"r1","card_uuid":"u1","rating":"Easy","reviewed_at":"2026-01-01T00:00:00Z"}
    #|]}
  match parse_sync_request_json(@json.parse(raw)) {
    Ok(req) => {
      assert_eq(req.mutations.length(), 3)
      assert_eq(req.mutations[0].id, "m1")
      assert_eq(req.mutations[0].context, @types.Set("n"))
      assert_eq(req.mutations[0].tags, Some(["x"]))
      assert_eq(req.mutations[0].flagged, Some(true))
      // Stable chronological sort: m2 stays before m3 for equal timestamps.
      assert_eq(req.mutations[1].id, "m2")
      assert_eq(req.mutations[1].context, @types.Omit)
      assert_eq(req.mutations[2].id, "m3")
      assert_eq(req.mutations[2].context, @types.Clear)
      assert_eq(req.reviews.length(), 2)
      assert_eq(req.reviews[0].client_review_id, "r1")
      assert_eq(req.reviews[0].mode, @types.Flashcard)
      assert_eq(req.reviews[1].client_review_id, "r2")
      assert_eq(req.reviews[1].mode, @types.Choice)
    }
    Err(_) => fail("expected valid sync request")
  }
  match parse_sync_request_json(@json.parse("{}")) {
    Ok(req) => {
      assert_eq(req.mutations.length(), 0)
      assert_eq(req.reviews.length(), 0)
    }
    Err(_) => fail("expected empty sync request")
  }
  let bad_cases = [
    "[]", "\"x\"", "{\"mutations\":{}}", "{\"reviews\":{}}", "{\"mutations\":[{\"type\":\"create\",\"card_uuid\":\"u\",\"context\":42}]}",
    "{\"mutations\":[{\"type\":\"bogus\",\"card_uuid\":\"u\"}]}", "{\"mutations\":[{\"type\":\"create\"}]}",
    "{\"mutations\":[{\"type\":\"create\",\"card_uuid\":\"u\",\"front\":42}]}", "{\"mutations\":[{\"type\":\"create\",\"card_uuid\":\"u\",\"tags\":[1]}]}",
    "{\"reviews\":[{\"client_review_id\":\"r\",\"card_uuid\":\"u\",\"rating\":\"Bad\"}]}",
    "{\"reviews\":[{\"client_review_id\":\"r\",\"card_uuid\":\"u\"}]}", "{\"reviews\":[{\"card_uuid\":\"u\",\"rating\":\"Good\"}]}",
    "{\"reviews\":[{\"client_review_id\":\"r\",\"card_uuid\":\"u\",\"rating\":\"Good\",\"mode\":7}]}",
  ]
  for raw in bad_cases {
    match parse_sync_request_json(@json.parse(raw)) {
      Ok(_) => fail("expected invalid sync request: \{raw}")
      Err(_) => ()
    }
  }
}

///|
test "parse chat request json variants" {
  let raw =
    #|{"card_uuid":"  u1  ","card_snapshot":{"front":"F","back":"B","tags":["a"],"context":"note"},"messages":[{"role":"user","content":"  hi  "},{"role":"assistant","content":"yo"},{"role":"user","content":"  again "}]}
  match parse_chat_request_json(@json.parse(raw)) {
    Ok(req) => {
      assert_eq(req.card_uuid, Some("u1"))
      match req.card_snapshot {
        Some(s) => {
          assert_eq(s.front, "F")
          assert_eq(s.back, "B")
          assert_eq(s.tags, ["a"])
          assert_eq(s.context, Some("note"))
        }
        None => fail("expected snapshot")
      }
      assert_eq(req.messages.length(), 3)
      assert_eq(req.messages[0].role, @types.User)
      assert_eq(req.messages[0].content, "hi")
      assert_eq(req.messages[1].role, @types.Assistant)
      assert_eq(req.messages[2].content, "again")
    }
    Err(_) => fail("expected valid chat request")
  }
  let minimal =
    #|{"card_snapshot":{"front":"","back":"","tags":[],"context":null},"messages":[{"role":"user","content":"Q"}]}
  match parse_chat_request_json(@json.parse(minimal)) {
    Ok(req) => {
      assert_eq(req.card_uuid, None)
      match req.card_snapshot {
        Some(s) => assert_eq(s.context, None)
        None => fail("expected snapshot")
      }
    }
    Err(_) => fail("expected minimal chat request")
  }
  // 24 messages is allowed when the last is a user message.
  let msgs : Array[String] = []
  for i = 0; i < 24; i = i + 1 {
    let role = if i % 2 == 0 || i == 23 { "user" } else { "assistant" }
    let content = if i == 23 { "last" } else { "m\{i}" }
    msgs.push("{\"role\":\"\{role}\",\"content\":\"\{content}\"}")
  }
  let max_msgs = "{\"messages\":[" + msgs.join(",") + "]}"
  assert_true(parse_chat_request_json(@json.parse(max_msgs)) is Ok(_))
  let long_uuid = "a".repeat(129)
  let too_long_uuid = "{\"card_uuid\":\"\{long_uuid}\",\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}"
  let bad_cases = [
    "[]", "null", "{}", "{\"messages\":[]}", "{\"messages\":[{\"role\":\"system\",\"content\":\"x\"}]}",
    "{\"messages\":[{\"role\":\"user\",\"content\":\"   \"}]}", "{\"messages\":[{\"role\":\"assistant\",\"content\":\"hi\"}]}",
    "{\"messages\":[{\"role\":\"user\",\"content\":\"hi\"},{\"role\":\"assistant\",\"content\":\"yo\"}]}",
    "{\"messages\":42}", "{\"card_uuid\":\"\",\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}",
    too_long_uuid, "{\"card_uuid\":null,\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}",
    "{\"card_snapshot\":null,\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}",
    "{\"card_snapshot\":{\"front\":\"f\",\"back\":\"b\"},\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}",
    "{\"card_snapshot\":{\"front\":\"f\",\"back\":\"b\",\"tags\":[1]},\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}",
    "{\"card_snapshot\":{\"front\":\"f\",\"back\":\"b\",\"tags\":[],\"context\":4},\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}",
    "{\"messages\":[{\"role\":\"user\",\"content\":\"x\"},{\"role\":\"user\",\"content\":\"y\"},{\"role\":\"user\",\"content\":\"z\"},{\"role\":\"user\",\"content\":\"w\"},{\"role\":\"user\",\"content\":\"v\"},{\"role\":\"user\",\"content\":\"u\"},{\"role\":\"user\",\"content\":\"t\"},{\"role\":\"user\",\"content\":\"s\"},{\"role\":\"user\",\"content\":\"r\"},{\"role\":\"user\",\"content\":\"q\"},{\"role\":\"user\",\"content\":\"p\"},{\"role\":\"user\",\"content\":\"o\"},{\"role\":\"user\",\"content\":\"n\"},{\"role\":\"user\",\"content\":\"m\"},{\"role\":\"user\",\"content\":\"l\"},{\"role\":\"user\",\"content\":\"k\"},{\"role\":\"user\",\"content\":\"j\"},{\"role\":\"user\",\"content\":\"i\"},{\"role\":\"user\",\"content\":\"h\"},{\"role\":\"user\",\"content\":\"g\"},{\"role\":\"user\",\"content\":\"f\"},{\"role\":\"user\",\"content\":\"e\"},{\"role\":\"user\",\"content\":\"d\"},{\"role\":\"user\",\"content\":\"c\"},{\"role\":\"user\",\"content\":\"b\"}]}",
  ]
  for raw in bad_cases {
    match parse_chat_request_json(@json.parse(raw)) {
      Ok(_) => fail("expected invalid chat request: \{raw}")
      Err(_) => ()
    }
  }
  // Length limits
  let big_front_text = "f".repeat(32001)
  let big_front = "{\"card_snapshot\":{\"front\":\"\{big_front_text}\",\"back\":\"b\",\"tags\":[]},\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}"
  assert_true(parse_chat_request_json(@json.parse(big_front)) is Err(_))
  let big_context_text = "c".repeat(16001)
  let big_context = "{\"card_snapshot\":{\"front\":\"f\",\"back\":\"b\",\"tags\":[],\"context\":\"\{big_context_text}\"},\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}"
  assert_true(parse_chat_request_json(@json.parse(big_context)) is Err(_))
  let tag_items : Array[String] = []
  for i = 0; i < 101; i = i + 1 {
    tag_items.push("\"t\{i}\"")
  }
  let too_many_tags = "{\"card_snapshot\":{\"front\":\"f\",\"back\":\"b\",\"tags\":[" +
    tag_items.join(",") +
    "]},\"messages\":[{\"role\":\"user\",\"content\":\"x\"}]}"
  assert_true(parse_chat_request_json(@json.parse(too_many_tags)) is Err(_))
  let long_content_text = "c".repeat(8001)
  let long_content = "{\"messages\":[{\"role\":\"user\",\"content\":\"\{long_content_text}\"}]}"
  assert_true(parse_chat_request_json(@json.parse(long_content)) is Err(_))
}

///|
fn make_card(
  uuid : String,
  front : String,
  back : String,
  tags : Array[String],
  flagged : Bool,
  next_due : String?,
  created_at : String,
) -> @types.CardRecord {
  let base = @types.CardRecord::new_blank(
    uuid,
    front,
    back,
    tags,
    created_at,
    flagged~,
  )
  { ..base, next_due, }
}

///|
test "filter and paginate cards matches search syntax and paging" {
  let now = @types.parse_iso8601_ms("2026-08-01T12:00:00Z").unwrap()
  let cards = [
    make_card(
      "c1",
      "Ahorita",
      "Right now",
      ["spanish", "slang"],
      true,
      Some("2026-08-01T11:00:00Z"),
      "2026-07-01T00:00:00Z",
    ),
    make_card(
      "c2",
      "Órale",
      "Wow",
      ["spanish"],
      false,
      Some("2026-08-02T00:00:00Z"),
      "2026-07-02T00:00:00Z",
    ),
    make_card(
      "c3",
      "Chido",
      "Cool",
      ["slang"],
      false,
      None,
      "2026-07-03T00:00:00Z",
    ),
    make_card(
      "c4",
      "Comida",
      "Food",
      ["food", "spanish"],
      true,
      None,
      "2026-07-04T00:00:00Z",
    ),
  ]
  let all = filter_and_paginate_cards(cards, None, [], None, "all", 1, 50, now)
  assert_eq(all.total, 4)
  assert_eq(all.cards.length(), 4)
  assert_eq(all.page, 1)
  assert_eq(all.per_page, 50)
  assert_eq(all.cards[0].uuid, "c1")
  // #tag tokens are ANDed
  let and_tag = filter_and_paginate_cards(
    cards,
    Some("  #slang   #SPANISH "),
    [],
    None,
    "all",
    1,
    50,
    now,
  )
  assert_eq(and_tag.total, 1)
  assert_eq(and_tag.cards[0].uuid, "c1")
  // is:flagged and is:due / is:new
  let flagged = filter_and_paginate_cards(
    cards,
    Some("is:flagged"),
    [],
    None,
    "all",
    1,
    50,
    now,
  )
  assert_eq(flagged.total, 2)
  let due = filter_and_paginate_cards(
    cards,
    Some("is:due"),
    [],
    None,
    "all",
    1,
    50,
    now,
  )
  assert_eq(due.total, 1)
  assert_eq(due.cards[0].uuid, "c1")
  let fresh = filter_and_paginate_cards(
    cards,
    Some("is:new"),
    [],
    None,
    "all",
    1,
    50,
    now,
  )
  assert_eq(fresh.total, 2)
  // flag filter and OR tags
  let unflagged = filter_and_paginate_cards(
    cards,
    None,
    [],
    Some(false),
    "all",
    1,
    50,
    now,
  )
  assert_eq(unflagged.total, 2)
  let or_tags = filter_and_paginate_cards(
    cards,
    None,
    ["#FOOD", "slang"],
    None,
    "all",
    1,
    50,
    now,
  )
  assert_eq(or_tags.total, 3)
  // status parameter
  let scheduled = filter_and_paginate_cards(
    cards,
    None,
    [],
    None,
    "scheduled",
    1,
    50,
    now,
  )
  assert_eq(scheduled.total, 1)
  assert_eq(scheduled.cards[0].uuid, "c2")
  // free text across front, back, and tags
  let text = filter_and_paginate_cards(
    cards,
    Some("spanish wow"),
    [],
    None,
    "all",
    1,
    50,
    now,
  )
  assert_eq(text.total, 1)
  assert_eq(text.cards[0].uuid, "c2")
  // pagination clamping and empty page
  let page2 = filter_and_paginate_cards(cards, None, [], None, "all", 2, 2, now)
  assert_eq(page2.total, 4)
  assert_eq(page2.cards.length(), 2)
  assert_eq(page2.cards[0].uuid, "c3")
  assert_eq(page2.cards[1].uuid, "c4")
  let page0 = filter_and_paginate_cards(cards, None, [], None, "all", 0, 0, now)
  assert_eq(page0.page, 1)
  assert_eq(page0.per_page, 1)
  assert_eq(page0.cards.length(), 1)
  let huge = filter_and_paginate_cards(
    cards,
    None,
    [],
    None,
    "all",
    10,
    500,
    now,
  )
  assert_eq(huge.per_page, 200)
  assert_eq(huge.cards.length(), 0)
  // wire shape
  let wire = all.to_wire_json()
  match wire {
    Object(m) => {
      assert_eq(@types.json_get_int(m, "total"), Some(4))
      assert_eq(@types.json_get_int(m, "page"), Some(1))
      assert_eq(@types.json_get_int(m, "per_page"), Some(50))
      assert_true(m.get("cards") is Some(Array(arr)) && arr.length() == 4)
    }
    _ => fail("expected object")
  }
  match @json.parse(all.to_wire_json().stringify()) {
    Object(m) => assert_eq(@types.json_get_int(m, "total"), Some(4))
    _ => fail("wire json should roundtrip")
  }
}

///|
test "select due cards orders due then new and filters tags" {
  let now = @types.parse_iso8601_ms("2026-08-01T12:00:00Z").unwrap()
  let cards = [
    make_card(
      "new2",
      "N2",
      "b",
      ["spanish"],
      false,
      None,
      "2026-07-03T00:00:00Z",
    ),
    make_card(
      "due2",
      "D2",
      "b",
      ["spanish"],
      false,
      Some("2026-08-01T11:30:00Z"),
      "2026-07-01T00:00:00Z",
    ),
    make_card(
      "sched",
      "S",
      "b",
      ["spanish"],
      false,
      Some("2026-08-03T00:00:00Z"),
      "2026-07-01T00:00:00Z",
    ),
    make_card(
      "due1",
      "D1",
      "b",
      ["food"],
      false,
      Some("2026-08-01T10:00:00Z"),
      "2026-07-01T00:00:00Z",
    ),
    make_card(
      "new1",
      "N1",
      "b",
      ["spanish"],
      false,
      None,
      "2026-07-02T00:00:00Z",
    ),
  ]
  let res = select_due_cards(cards, 20, [], true, now)
  assert_eq(res.due_total, 2)
  assert_eq(res.new_total, 2)
  assert_eq(res.cards.map(fn(c) { c.uuid }), ["due1", "due2", "new1", "new2"])
  let limited = select_due_cards(cards, 2, [], true, now)
  assert_eq(limited.cards.map(fn(c) { c.uuid }), ["due1", "due2"])
  assert_eq(limited.due_total, 2)
  assert_eq(limited.new_total, 2)
  let no_new = select_due_cards(cards, 20, [], false, now)
  assert_eq(no_new.new_total, 0)
  assert_eq(no_new.cards.map(fn(c) { c.uuid }), ["due1", "due2"])
  let tagged = select_due_cards(cards, 20, ["#Spanish"], true, now)
  assert_eq(tagged.due_total, 1)
  assert_eq(tagged.new_total, 2)
  assert_eq(tagged.cards.map(fn(c) { c.uuid }), ["due2", "new1", "new2"])
  let clamped_low = select_due_cards(cards, 0, [], true, now)
  assert_eq(clamped_low.cards.length(), 1)
  let clamped_high = select_due_cards(cards, 999, [], true, now)
  assert_eq(clamped_high.cards.length(), 4)
  match @json.parse(res.to_wire_json().stringify()) {
    Object(m) => {
      assert_eq(@types.json_get_int(m, "due_total"), Some(2))
      assert_eq(@types.json_get_int(m, "new_total"), Some(2))
    }
    _ => fail("wire due result must be object")
  }
}

///|
test "format card markdown" {
  let start = @types.parse_iso8601_ms("2026-08-01T12:00:00Z").unwrap()
  let with_tags = @types.CardRecord::new_blank(
    "u1",
    "Ahorita",
    "Right now",
    ["mexico", "slang"],
    "2026-08-01T12:00:00Z",
  )
  assert_eq(
    format_card_markdown(with_tags),
    "---\nuuid: u1\ntags: [slang, mexico]\n---\n\nAhorita\n\n---\n\nRight now\n",
  )
  let without = @types.CardRecord::new_blank(
    "u2",
    "F",
    "B",
    [],
    "2026-08-01T12:00:00Z",
  )
  assert_eq(
    format_card_markdown(without),
    "---\nuuid: u2\n---\n\nF\n\n---\n\nB\n",
  )
  assert_eq(start, start)
}

///|
test "review timestamp clamping and stale checks" {
  let now = @types.parse_iso8601_ms("2026-08-01T12:00:00Z").unwrap()
  assert_eq(check_review_timestamp(None, None, now), Proceed(now))
  assert_eq(
    check_review_timestamp(None, Some("2026-08-01T11:00:00Z"), now),
    Proceed(@types.parse_iso8601_ms("2026-08-01T11:00:00Z").unwrap()),
  )
  // Invalid or future timestamps clamp to now.
  assert_eq(check_review_timestamp(None, Some("garbage"), now), Proceed(now))
  assert_eq(
    check_review_timestamp(None, Some("2026-08-02T00:00:00Z"), now),
    Proceed(now),
  )
  let last = "2026-08-01T11:30:00Z"
  // Requested time before last_reviewed is stale.
  assert_eq(
    check_review_timestamp(Some(last), Some("2026-08-01T11:00:00Z"), now),
    Stale,
  )
  // Exactly equal is not stale.
  assert_eq(
    check_review_timestamp(Some(last), Some("2026-08-01T11:30:00Z"), now),
    Proceed(@types.parse_iso8601_ms("2026-08-01T11:30:00Z").unwrap()),
  )
  // Future requested clamps to now.
  assert_eq(
    check_review_timestamp(Some(last), Some("2027-01-01T00:00:00Z"), now),
    Proceed(now),
  )
  // Clamping a future request to now can still be stale if last_reviewed is ahead of now.
  assert_eq(
    check_review_timestamp(
      Some("2026-08-01T12:30:00Z"),
      Some("2027-01-01T00:00:00Z"),
      now,
    ),
    Stale,
  )
  // Invalid last_reviewed is ignored.
  assert_eq(check_review_timestamp(Some("nope"), None, now), Proceed(now))
}

///|
test "extract bearer token precedence" {
  assert_eq(
    extract_bearer_token(Some("Bearer  abc  "), Some("key"), Some("q")),
    Some("abc"),
  )
  assert_eq(extract_bearer_token(Some("bEaReR xyz"), None, None), Some("xyz"))
  assert_eq(
    extract_bearer_token(Some("Basic abc"), Some("  k1  "), Some("q")),
    Some("k1"),
  )
  assert_eq(extract_bearer_token(None, Some("k"), Some("q")), Some("k"))
  assert_eq(extract_bearer_token(None, None, Some(" q1 ")), Some("q1"))
  assert_eq(extract_bearer_token(None, None, None), None)
  assert_eq(extract_bearer_token(None, Some(""), Some("q")), Some("q"))
  assert_eq(extract_bearer_token(Some("Bearer "), None, None), Some(""))
  assert_eq(extract_bearer_token(Some("Basic x"), None, None), None)
}

///|
test "parse api key lookup" {
  assert_eq(parse_api_key_lookup("cc_ABCD12_abcdef09"), Some("abcd12"))
  assert_eq(parse_api_key_lookup("mc_00ff_FF"), Some("00ff"))
  assert_eq(parse_api_key_lookup("RC_aB_12"), Some("ab"))
  assert_eq(parse_api_key_lookup("cc_abc_def"), Some("abc"))
  assert_eq(parse_api_key_lookup("xx_abc_def"), None)
  assert_eq(parse_api_key_lookup("cc_xyz_def"), None)
  assert_eq(parse_api_key_lookup("cc_abc_zz"), None)
  assert_eq(parse_api_key_lookup("cc_abc"), None)
  assert_eq(parse_api_key_lookup("cc__def"), None)
  assert_eq(parse_api_key_lookup("cc_abc_def_extra"), None)
  assert_eq(parse_api_key_lookup("cc_abc_def"), Some("abc"))
  assert_eq(parse_api_key_lookup(""), None)
}

///|
test "validate session payload" {
  assert_eq(validate_session_payload("{\"uid\":7,\"exp\":200}", 100L), Some(7))
  assert_eq(validate_session_payload("{\"uid\":7,\"exp\":100}", 100L), Some(7))
  assert_eq(validate_session_payload("{\"uid\":7,\"exp\":99}", 100L), None)
  assert_eq(validate_session_payload("{\"uid\":0,\"exp\":200}", 100L), None)
  assert_eq(validate_session_payload("{\"uid\":-3,\"exp\":200}", 100L), None)
  assert_eq(validate_session_payload("{\"uid\":\"7\",\"exp\":200}", 100L), None)
  assert_eq(validate_session_payload("{\"uid\":7,\"exp\":\"200\"}", 100L), None)
  assert_eq(validate_session_payload("{\"uid\":7}", 100L), None)
  assert_eq(validate_session_payload("{\"exp\":200}", 100L), None)
  assert_eq(validate_session_payload("not json", 100L), None)
  assert_eq(validate_session_payload("[]", 100L), None)
  assert_eq(validate_session_payload("null", 100L), None)
}

///|
test "parse pbkdf2 hash" {
  let salt = "0123456789abcdef0123456789abcdef"
  let hash = "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
  assert_eq(
    parse_pbkdf2_hash("pbkdf2$100000$\{salt}$\{hash}"),
    Some((100000, salt, hash)),
  )
  assert_eq(
    parse_pbkdf2_hash("pbkdf2$10000$abCD$EF01"),
    Some((10000, "abCD", "EF01")),
  )
  assert_eq(parse_pbkdf2_hash("pbkdf2$9999$abcd$ef01"), None)
  assert_eq(parse_pbkdf2_hash("pbkdf2$abc$abcd$ef01"), None)
  assert_eq(parse_pbkdf2_hash("scrypt$100000$abcd$ef01"), None)
  assert_eq(parse_pbkdf2_hash("pbkdf2$100000$abc$ef01"), None)
  assert_eq(parse_pbkdf2_hash("pbkdf2$100000$abcd$ef0"), None)
  assert_eq(parse_pbkdf2_hash("pbkdf2$100000$zzzz$ef01"), None)
  assert_eq(parse_pbkdf2_hash("pbkdf2$100000$$ef01"), None)
  assert_eq(parse_pbkdf2_hash("pbkdf2$100000$abcd$"), None)
  assert_eq(parse_pbkdf2_hash("pbkdf2$100000$abcd$ef01$extra"), None)
  assert_eq(parse_pbkdf2_hash("pbkdf2$100000$abcd"), None)
}

///|
test "chat system prompt includes card json and guidance" {
  let card_json = "{\"uuid\":\"u1\",\"front\":\"Ahorita\"}"
  let prompt = build_chat_system_prompt(card_json)
  assert_true(prompt.contains("Moon Cards"))
  assert_true(prompt.contains("Mexican Spanish"))
  assert_true(prompt.contains("web_search"))
  assert_true(prompt.contains("search_cards"))
  assert_true(prompt.contains("Never invent a UUID"))
  assert_true(prompt.contains(card_json))
}

///|
test "parse workers ai response openai legacy and plain string" {
  let openai = @json.parse(
    "{\"choices\":[{\"message\":{\"content\":\"  Checking…  \",\"tool_calls\":[{\"id\":\"a\",\"type\":\"function\",\"function\":{\"name\":\"web_search\",\"arguments\":\"{\\\"query\\\":\\\"chido\\\"}\"}}]}}]}",
  ).stringify()
  match parse_workers_ai_response(openai, "fb-") {
    Ok(res) => {
      assert_eq(res.text, "Checking…")
      assert_eq(res.calls.length(), 1)
      assert_eq(res.calls[0].id, "a")
      assert_eq(res.calls[0].name, "web_search")
      assert_eq(res.calls[0].arguments_json, "{\"query\":\"chido\"}")
      match @json.parse(res.to_wire_json().stringify()) {
        Object(m) => {
          assert_eq(@types.json_get_string(m, "text"), Some("Checking…"))
          match m.get("calls") {
            Some(Array(calls)) =>
              match calls[0] {
                Object(cm) => {
                  assert_eq(@types.json_get_string(cm, "id"), Some("a"))
                  assert_eq(
                    @types.json_get_string(cm, "name"),
                    Some("web_search"),
                  )
                  assert_eq(
                    @types.json_get_string(cm, "arguments_json"),
                    Some("{\"query\":\"chido\"}"),
                  )
                }
                _ => fail("call wire object")
              }
            _ => fail("calls wire array")
          }
        }
        _ => fail("completion wire object")
      }
    }
    Err(_) => fail("expected openai parse")
  }
  let legacy =
    #|{"response":null,"tool_calls":[{"name":"search_cards","arguments":{"tags":["mexico"]}},{"id":"","name":"search_cards","arguments":"{}"}]}
  match parse_workers_ai_response(legacy, "call_") {
    Ok(res) => {
      assert_eq(res.text, "")
      assert_eq(res.calls.length(), 2)
      assert_eq(res.calls[0].id, "call_0")
      assert_eq(res.calls[1].id, "call_1")
      assert_eq(res.calls[0].arguments_json, "{\"tags\":[\"mexico\"]}")
      assert_eq(res.calls[1].arguments_json, "{}")
    }
    Err(_) => fail("expected legacy parse")
  }
  let plain = "\"  Hello!  \""
  match parse_workers_ai_response(plain, "x") {
    Ok(res) => {
      assert_eq(res.text, "Hello!")
      assert_eq(res.calls.length(), 0)
    }
    Err(_) => fail("expected plain string parse")
  }
  match parse_workers_ai_response("{\"response\":\" Hello! \"}", "x") {
    Ok(res) => assert_eq(res.text, "Hello!")
    Err(_) => fail("expected response parse")
  }
  match
    parse_workers_ai_response(
      "{\"choices\":[{\"message\":{\"content\":\"Done\"}}]}", "x",
    ) {
    Ok(res) => {
      assert_eq(res.text, "Done")
      assert_eq(res.calls.length(), 0)
    }
    Err(_) => fail("expected openai content parse")
  }
}

///|
test "parse workers ai response rejects malformed and empty completions" {
  // Empty completions
  let empty_cases = [
    "{}", "{\"choices\":[]}", "{\"choices\":[{\"message\":{\"content\":\"   \"}}]}",
    "{\"response\":\"   \"}", "\"   \"", "{\"tool_calls\":[]}",
  ]
  for raw in empty_cases {
    match parse_workers_ai_response(raw, "p") {
      Ok(_) => fail("expected empty completion error: \{raw}")
      Err(_) => ()
    }
  }
  // Malformed raw JSON and non-object top level
  for raw in ["not json", "[]", "42", "null", "true"] {
    match parse_workers_ai_response(raw, "p") {
      Ok(_) => fail("expected invalid response error: \{raw}")
      Err(_) => ()
    }
  }
  // Strict tool arguments
  let bad_args = ["{", "[]", "null", "42", "\"str\""]
  for args in bad_args {
    let m : Map[String, Json] = Map([])
    m.set("name", Json::string("delete_card"))
    m.set("arguments", Json::string(args))
    let tc_obj : Map[String, Json] = Map([])
    tc_obj.set("tool_calls", Json::array([Json::object(m)]))
    let raw2 = Json::object(tc_obj).stringify()
    match parse_workers_ai_response(raw2, "p") {
      Ok(_) => fail("expected bad args error: \{args}")
      Err(_) => ()
    }
  }
  let non_string_args = [
    "{\"tool_calls\":[{\"name\":\"delete_card\",\"arguments\":42}]}", "{\"tool_calls\":[{\"name\":\"delete_card\",\"arguments\":null}]}",
    "{\"tool_calls\":[{\"name\":\"delete_card\",\"arguments\":[]}]}", "{\"tool_calls\":[{\"name\":\"delete_card\"}]}",
  ]
  for raw in non_string_args {
    match parse_workers_ai_response(raw, "p") {
      Ok(_) => fail("expected invalid args error: \{raw}")
      Err(_) => ()
    }
  }
  let bad_calls = [
    "{\"tool_calls\":[{\"arguments\":\"{}\"}]}", "{\"tool_calls\":[{\"name\":\"\",\"arguments\":\"{}\"}]}",
    "{\"tool_calls\":[{\"id\":5,\"name\":\"x\",\"arguments\":\"{}\"}]}", "{\"tool_calls\":[{\"name\":\"x\",\"function\":null,\"arguments\":\"{}\"}]}",
    "{\"tool_calls\":[{\"id\":\"a\",\"function\":{\"name\":\"x\",\"arguments\":\"{bad\"}}]}",
    "{\"choices\":[{\"message\":{\"content\":42}}]}", "{\"choices\":[{\"message\":{}}]}",
    "{\"choices\":[42]}", "{\"choices\":[{\"message\":{\"content\":\"x\",\"tool_calls\":{}}}]}",
  ]
  for raw in bad_calls {
    match parse_workers_ai_response(raw, "p") {
      Ok(_) => fail("expected bad calls error: \{raw}")
      Err(_) => ()
    }
  }
  // Exactly six calls is accepted; seven is rejected.
  let calls_ok : Array[Json] = []
  for i = 0; i < 6; i = i + 1 {
    let cm : Map[String, Json] = Map([])
    cm.set("name", Json::string("f"))
    cm.set("arguments", Json::string("{}"))
    calls_ok.push(Json::object(cm))
  }
  let ok_map : Map[String, Json] = Map([])
  ok_map.set("tool_calls", Json::array(calls_ok))
  match parse_workers_ai_response(Json::object(ok_map).stringify(), "p") {
    Ok(res) => assert_eq(res.calls.length(), 6)
    Err(_) => fail("six calls should parse")
  }
  calls_ok.push(calls_ok[0])
  let too_many : Map[String, Json] = Map([])
  too_many.set("tool_calls", Json::array(calls_ok))
  match parse_workers_ai_response(Json::object(too_many).stringify(), "p") {
    Ok(_) => fail("seven calls should be rejected")
    Err(_) => ()
  }
}

///|
test "format web search results validates URLs and truncates descriptions" {
  let long_desc = "x".repeat(900)
  // Build raw JSON using Json values to safely escape multiline data.
  let item1 : Map[String, Json] = Map([])
  item1.set("url", Json::string("https://example.org/chido"))
  item1.set("title", Json::string("  Dictionary  "))
  item1.set("description", Json::string(long_desc))
  let item2 : Map[String, Json] = Map([])
  item2.set("url", Json::string("https://example.org/chido"))
  item2.set("title", Json::string("Duplicate"))
  item2.set("description", Json::string("dup"))
  let item3 : Map[String, Json] = Map([])
  item3.set("url", Json::string("HTTPS://Example.ORG:8080/path"))
  item3.set("title", Json::string("   "))
  item3.set("description", Json::null())
  let item4 : Map[String, Json] = Map([])
  item4.set("url", Json::string("https://no-title.example/a"))
  let invalid_js : Map[String, Json] = Map([])
  invalid_js.set("url", Json::string("javascript:bad()"))
  let invalid_ftp : Map[String, Json] = Map([])
  invalid_ftp.set("url", Json::string("ftp://example.org"))
  let invalid_relative : Map[String, Json] = Map([])
  invalid_relative.set("url", Json::string("/relative"))
  let invalid_host : Map[String, Json] = Map([])
  invalid_host.set("url", Json::string("https://"))
  let overrides : Map[String, Json] = Map([])
  overrides.set(
    "items",
    Json::array([
      Json::object(item1),
      Json::object(item2),
      Json::object(item3),
      Json::object(item4),
      Json::object(invalid_js),
      Json::object(invalid_ftp),
      Json::object(invalid_relative),
      Json::object(invalid_host),
    ]),
  )
  let (text, sources) = format_web_search_results(
    Json::object(overrides).stringify(),
    10,
  )
  match @json.parse(text) {
    Array(results) => {
      assert_eq(results.length(), 4)
      match results[0] {
        Object(m) => {
          assert_eq(
            @types.json_get_string(m, "url"),
            Some("https://example.org/chido"),
          )
          assert_eq(@types.json_get_string(m, "title"), Some("Dictionary"))
          assert_eq(
            @types.json_get_string(m, "description"),
            Some("x".repeat(600)),
          )
        }
        _ => fail("result 0 object")
      }
      match results[2] {
        Object(m) => {
          assert_eq(@types.json_get_string(m, "title"), Some("example.org"))
          assert_eq(@types.json_get_string(m, "description"), Some(""))
        }
        _ => fail("result 2 object")
      }
      match results[3] {
        Object(m) =>
          assert_eq(
            @types.json_get_string(m, "title"),
            Some("no-title.example"),
          )
        _ => fail("result 3 object")
      }
    }
    _ => fail("expected results array json")
  }
  assert_eq(sources.length(), 3)
  assert_eq(sources[0].url, "https://example.org/chido")
  assert_eq(sources[0].title, "Duplicate")
  assert_eq(sources[1].url, "HTTPS://Example.ORG:8080/path")
  assert_eq(sources[1].title, "example.org")
  assert_eq(sources[2].url, "https://no-title.example/a")
  assert_eq(sources[2].title, "no-title.example")
  // Limit caps at 6.
  let many : Array[Json] = []
  for i = 0; i < 8; i = i + 1 {
    let m : Map[String, Json] = Map([])
    m.set("url", Json::string("https://e\{i}.example/x"))
    m.set("title", Json::string("T\{i}"))
    many.push(Json::object(m))
  }
  let many_map : Map[String, Json] = Map([])
  many_map.set("items", Json::array(many))
  let (text6, sources6) = format_web_search_results(
    Json::object(many_map).stringify(),
    99,
  )
  assert_eq(sources6.length(), 6)
  match @json.parse(text6) {
    Array(arr) => assert_eq(arr.length(), 6)
    _ => fail("expected six results")
  }
  let (text2, sources2) = format_web_search_results(
    Json::object(many_map).stringify(),
    2,
  )
  assert_eq(sources2.length(), 2)
  match @json.parse(text2) {
    Array(arr) => assert_eq(arr.length(), 2)
    _ => fail("expected two results")
  }
}

///|
test "format web search results error and empty paths" {
  let unavailable = "Web search is unavailable. Tell the learner you could not verify this online."
  let (t1, s1) = format_web_search_results("not json", 4)
  assert_eq(t1, unavailable)
  assert_eq(s1.length(), 0)
  let (t2, s2) = format_web_search_results("[]", 4)
  assert_eq(t2, unavailable)
  assert_eq(s2.length(), 0)
  let (t3, s3) = format_web_search_results("{}", 4)
  assert_eq(t3, unavailable)
  assert_eq(s3.length(), 0)
  let (t4, s4) = format_web_search_results("{\"items\":{}}", 4)
  assert_eq(t4, unavailable)
  assert_eq(s4.length(), 0)
  let (t5, s5) = format_web_search_results("{\"items\":[]}", 4)
  assert_eq(t5, "No web results found.")
  assert_eq(s5.length(), 0)
  let (t6, s6) = format_web_search_results(
    "{\"items\":[{\"url\":\"javascript:bad()\"},{\"url\":\"https://ok.example\"}]}",
    4,
  )
  assert_eq(s6.length(), 1)
  assert_eq(s6[0].title, "ok.example")
  match @json.parse(t6) {
    Array(arr) => assert_eq(arr.length(), 1)
    _ => fail("expected only valid item")
  }
  let (t7, s7) = format_web_search_results(
    "{\"items\":[{\"url\":\"javascript:bad()\"}]}", 4,
  )
  assert_eq(t7, "No web results found.")
  assert_eq(s7.length(), 0)
}
