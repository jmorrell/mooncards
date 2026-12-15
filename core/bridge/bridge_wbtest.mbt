///|
fn test_call_ok(op : String, params : Map[String, Json]) -> Json raise {
  params.set("op", Json::string(op))
  let raw = dispatch(Json::object(params).stringify())
  let parsed = @json.parse(raw) catch { _ => fail("invalid response json") }
  match parsed {
    Object(m) =>
      match m.get("ok") {
        Some(True) =>
          match m.get("data") {
            Some(data) => data
            None => fail("missing data")
          }
        _ => fail("expected ok response")
      }
    _ => fail("response not an object")
  }
}

///|
fn test_call_err(op : String, params : Map[String, Json]) -> String raise {
  params.set("op", Json::string(op))
  let raw = dispatch(Json::object(params).stringify())
  let parsed = @json.parse(raw) catch { _ => fail("invalid response json") }
  match parsed {
    Object(m) =>
      match m.get("ok") {
        Some(False) =>
          match @types.json_get_string(m, "error") {
            Some(e) => e
            None => fail("missing error")
          }
        _ => fail("expected error response")
      }
    _ => fail("response not an object")
  }
}

///|
fn test_card(
  uuid : String,
  front : String,
  back : String,
  tags : Array[String],
) -> Json {
  @types.CardRecord::new_blank(
    uuid, front, back, tags, "2026-01-01T00:00:00.000Z",
  ).to_wire_json()
}

///|
fn params() -> Map[String, Json] {
  Map([])
}

///|
test "dispatch types and starter" {
  let p = params()
  p.set("tags", Json::array(["#Food", " food ", "SLANG"]))
  let tags = test_call_ok("normalize_tags", p)
  match tags {
    Array(items) => {
      assert_eq(items.length(), 2)
      assert_eq(items[0], Json::string("food"))
      assert_eq(items[1], Json::string("slang"))
    }
    _ => fail("expected array")
  }
  let p2 = params()
  p2.set("csv", Json::string("Spanish, #food, spanish"))
  match test_call_ok("normalize_tags_csv", p2) {
    Array(items) => assert_eq(items.length(), 2)
    _ => fail("expected array")
  }
  let p3 = params()
  p3.set("context", Json::string("  note  "))
  assert_eq(test_call_ok("normalize_context", p3), Json::string("note"))
  let p4 = params()
  p4.set("context", Json::null())
  assert_eq(test_call_ok("normalize_context", p4), Json::null())
  let starter = test_call_ok("starter_deck", params())
  match starter {
    Array(items) => assert_eq(items.length(), 20)
    _ => fail("expected starter array")
  }
}

///|
test "dispatch fsrs operations" {
  let now = 1_767_268_680_000.0
  let p = params()
  p.set("card", test_card("c1", "¿Qué onda?", "What's up?", ["slang"]))
  p.set("now_ms", Json::number(now))
  match test_call_ok("fsrs_outcomes", p) {
    Array(items) => assert_eq(items.length(), 4)
    _ => fail("expected 4 outcomes")
  }
  let p2 = params()
  p2.set("card", test_card("c1", "A", "B", []))
  p2.set("now_ms", Json::number(now))
  match test_call_ok("fsrs_preview_intervals", p2) {
    Object(m) => {
      assert_true(m.contains("Again"))
      assert_true(m.contains("Hard"))
      assert_true(m.contains("Good"))
      assert_true(m.contains("Easy"))
    }
    _ => fail("expected intervals object")
  }
  let p3 = params()
  p3.set("card", test_card("c1", "A", "B", []))
  p3.set("rating", Json::string("Good"))
  p3.set("now_ms", Json::number(now))
  match test_call_ok("fsrs_rate", p3) {
    Object(m) => {
      assert_eq(@types.json_get_int(m, "times_reviewed"), Some(1))
      assert_eq(@types.json_get_string(m, "last_rating"), Some("Good"))
    }
    _ => fail("expected rated card")
  }
  let p4 = params()
  p4.set("days", Json::number(45.0))
  assert_eq(test_call_ok("fsrs_format_days", p4), Json::string("2mo"))
}

///|
test "dispatch choices operations" {
  let p = params()
  p.set("text", Json::string("Right now"))
  assert_eq(test_call_ok("choice_is_short", p), Json::boolean(true))
  let p2 = params()
  p2.set("text", Json::string("a\nb"))
  assert_eq(test_call_ok("choice_is_short", p2), Json::boolean(false))
  let card = test_card("c1", "Ahorita", "Right now", [])
  let pool = Json::array([
    card,
    test_card("c2", "Chido", "Cool", []),
    test_card("c3", "Órale", "Wow", []),
    test_card("c4", "Comida", "Food", []),
  ])
  let p3 = params()
  p3.set("card", card)
  p3.set("pool", pool)
  p3.set("reversed", Json::boolean(false))
  p3.set("seed", Json::number(42.0))
  match test_call_ok("choice_build_options", p3) {
    Array(items) => {
      assert_eq(items.length(), 4)
      let mut correct = 0
      for item in items {
        match item {
          Object(m) =>
            if @types.json_get_bool(m, "correct").unwrap_or(false) {
              correct = correct + 1
            }
          _ => fail("expected option object")
        }
      }
      assert_eq(correct, 1)
    }
    _ => fail("expected choice options")
  }
}

///|
test "dispatch practice operations" {
  let cards = Json::array([
    test_card("a", "Ahorita", "Right now", ["slang"]),
    test_card("b", "Chido", "Cool", ["slang"]),
    test_card("c", "Órale", "Wow", ["slang"]),
  ])
  let cfg : Map[String, Json] = Map([])
  cfg.set("selected_tags", Json::array(["slang"]))
  cfg.set("card_count", Json::number(3.0))
  cfg.set("reverse_cards", Json::boolean(false))
  cfg.set("multiple_choice", Json::boolean(false))
  cfg.set("shuffle", Json::boolean(false))
  cfg.set("queue_mode", Json::string("mix"))
  let config = Json::object(cfg)
  let p = params()
  p.set("cards", cards)
  p.set("config", config)
  p.set("now_ms", Json::number(1_767_268_680_000.0))
  assert_eq(test_call_ok("practice_ready_count", p), Json::number(3.0))
  let p2 = params()
  p2.set("cards", cards)
  p2.set("config", config)
  p2.set("now_ms", Json::number(1_767_268_680_000.0))
  p2.set("ahead", Json::boolean(false))
  p2.set("seed", Json::number(1.0))
  match test_call_ok("practice_select", p2) {
    Array(items) => assert_eq(items.length(), 3)
    _ => fail("expected selected cards")
  }
  let p3 = params()
  p3.set("cards", cards)
  p3.set("config", config)
  p3.set("now_ms", Json::number(1_767_268_680_000.0))
  p3.set("ahead", Json::boolean(false))
  p3.set("seed", Json::number(1.0))
  let session = test_call_ok("practice_build_session", p3)
  match session {
    Object(m) => {
      assert_eq(@types.json_get_int(m, "again_count"), Some(0))
      assert_eq(@types.json_get_bool(m, "finished"), Some(false))
    }
    _ => fail("expected session object")
  }
  let p4 = params()
  p4.set("session", session)
  p4.set("rating", Json::string("Again"))
  match test_call_ok("practice_advance_session", p4) {
    Object(m) => assert_eq(@types.json_get_int(m, "again_count"), Some(1))
    _ => fail("expected advanced session")
  }
  let p5 = params()
  p5.set("cards", cards)
  p5.set("query", Json::string("slang"))
  p5.set("now_ms", Json::number(1_767_268_680_000.0))
  match test_call_ok("search_filter_cards", p5) {
    Array(items) => assert_eq(items.length(), 3)
    _ => fail("expected filtered cards")
  }
  let p6 = params()
  p6.set("cards", cards)
  p6.set("now_ms", Json::number(1_767_268_680_000.0))
  p6.set("sort_by_ready", Json::boolean(true))
  match test_call_ok("compute_tag_summaries", p6) {
    Array(items) => {
      assert_eq(items.length(), 1)
      match items[0] {
        Object(m) => {
          assert_eq(@types.json_get_string(m, "name"), Some("slang"))
          assert_eq(@types.json_get_int(m, "total"), Some(3))
        }
        _ => fail("expected tag summary")
      }
    }
    _ => fail("expected summaries")
  }
}

///|
test "dispatch sync and stats operations" {
  let mutation_json : Map[String, Json] = Map([])
  mutation_json.set("id", Json::string("m1"))
  mutation_json.set("type", Json::string("create"))
  mutation_json.set("card_uuid", Json::string("u1"))
  mutation_json.set("front", Json::string("Hola"))
  mutation_json.set("back", Json::string("Hi"))
  mutation_json.set("tags", Json::array(["spanish"]))
  mutation_json.set("timestamp", Json::string("2026-01-01T00:00:00.000Z"))
  let mutation = Json::object(mutation_json)
  let p = params()
  p.set("cards", Json::array([]))
  p.set("mutation", mutation)
  match test_call_ok("sync_apply_mutation", p) {
    Array(items) => assert_eq(items.length(), 1)
    _ => fail("expected card after mutation")
  }
  let p2 = params()
  p2.set("cards", Json::array([]))
  p2.set("mutations", Json::array([mutation]))
  p2.set("reviews", Json::array([]))
  p2.set("fallback_now_ms", Json::number(1_767_225_600_000.0))
  match test_call_ok("sync_replay_pending", p2) {
    Array(items) => assert_eq(items.length(), 1)
    _ => fail("expected replayed card")
  }
  let p3 = params()
  p3.set("server_cards", Json::array([test_card("a", "A", "B", [])]))
  p3.set("sent_mutation_ids", Json::array(["m1"]))
  p3.set("sent_review_ids", Json::array([]))
  p3.set("all_pending_mutations", Json::array([mutation]))
  p3.set("all_pending_reviews", Json::array([]))
  p3.set("fallback_now_ms", Json::number(1_767_225_600_000.0))
  match test_call_ok("sync_reconcile", p3) {
    Object(m) => {
      assert_eq(@types.json_get_int(m, "remaining_mutations"), None)
      match m.get("remaining_mutations") {
        Some(Array(arr)) => assert_eq(arr.length(), 0)
        _ => fail("expected remaining mutations")
      }
    }
    _ => fail("expected reconcile result")
  }
  let p4 = params()
  p4.set("cards", Json::array([test_card("a", "A", "B", ["x"])]))
  p4.set("activity", Json::array([]))
  p4.set("now_ms", Json::number(1_767_268_680_000.0))
  match test_call_ok("compute_study_stats", p4) {
    Object(m) => assert_eq(@types.json_get_int(m, "total_cards"), Some(1))
    _ => fail("expected study stats")
  }
  let p5 = params()
  p5.set("input", Json::string("  https://cards.example.org/ "))
  assert_eq(
    test_call_ok("validate_server_url", p5),
    Json::string("https://cards.example.org"),
  )
  let p6 = params()
  p6.set("base_url", Json::string("https://cards.example.org"))
  p6.set("token", Json::string("tok"))
  match test_call_ok("build_mcp_config", p6) {
    String(s) =>
      assert_true(s.contains("\"url\" : \"https://cards.example.org/mcp\""))
    _ => fail("expected string")
  }
  let p7 = params()
  p7.set("card", test_card("a", "A", "B", []))
  match test_call_ok("format_clipboard_card", p7) {
    String(s) => assert_true(s.contains("Card ID: a"))
    _ => fail("expected clipboard string")
  }
}

///|
test "dispatch worker logic operations" {
  let p = params()
  p.set("username", Json::string(" alice "))
  p.set("password", Json::string("secret"))
  p.set("is_setup", Json::boolean(true))
  match test_call_ok("worker_validate_auth", p) {
    Object(m) => {
      assert_eq(@types.json_get_string(m, "username"), Some("alice"))
      assert_eq(@types.json_get_string(m, "password"), Some("secret"))
    }
    _ => fail("expected auth result")
  }
  let p_bad = params()
  p_bad.set("username", Json::string("a"))
  p_bad.set("password", Json::string("1"))
  p_bad.set("is_setup", Json::boolean(true))
  assert_true(test_call_err("worker_validate_auth", p_bad).length() > 0)
  let p2 = params()
  p2.set("current_pw", Json::string("old"))
  p2.set("new_pw", Json::string("newpass"))
  assert_eq(
    test_call_ok("worker_validate_password_change", p2),
    Json::boolean(true),
  )
  let p3 = params()
  p3.set("card_style", Json::string("serif"))
  p3.set("speech_lang", Json::string("  en-US  "))
  p3.set("current_style", Json::string("sans"))
  p3.set("current_lang", Json::string("es-MX"))
  match test_call_ok("worker_validate_profile_patch", p3) {
    Object(m) => {
      assert_eq(@types.json_get_string(m, "card_style"), Some("serif"))
      assert_eq(@types.json_get_string(m, "speech_lang"), Some("en-US"))
    }
    _ => fail("expected profile patch")
  }
  let p4 = params()
  p4.set(
    "body",
    Json::string(
      "{\"front\":\" Hola \",\"back\":\"Hi\",\"context\":\" note \",\"tags\":\"#A, b\",\"flagged\":true}",
    ),
  )
  match test_call_ok("worker_parse_card_create", p4) {
    Object(m) => {
      assert_eq(@types.json_get_string(m, "front"), Some("Hola"))
      assert_eq(@types.json_get_string(m, "context_mode"), Some("set"))
      assert_eq(@types.json_get_string(m, "context"), Some("note"))
    }
    _ => fail("expected parsed card create")
  }
  let p5 = params()
  p5.set("body", Json::string("{\"front\":\" A \",\"context\":null}"))
  match test_call_ok("worker_parse_card_patch", p5) {
    Object(m) => {
      assert_eq(@types.json_get_string(m, "front"), Some("A"))
      assert_eq(@types.json_get_string(m, "context_mode"), Some("clear"))
    }
    _ => fail("expected parsed card patch")
  }
  let p6 = params()
  p6.set(
    "body",
    Json::string(
      "{\"mutations\":[{\"id\":\"m1\",\"type\":\"create\",\"card_uuid\":\"u\",\"front\":\"F\",\"back\":\"B\",\"timestamp\":\"2026-01-01\"}],\"reviews\":[]}",
    ),
  )
  match test_call_ok("worker_parse_sync_request", p6) {
    Object(m) =>
      match m.get("mutations") {
        Some(Array(items)) => assert_eq(items.length(), 1)
        _ => fail("expected mutations array")
      }
    _ => fail("expected sync request")
  }
  let p7 = params()
  p7.set(
    "body",
    Json::string(
      "{\"card_uuid\":\"u1\",\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}",
    ),
  )
  match test_call_ok("worker_parse_chat_request", p7) {
    Object(m) => assert_eq(@types.json_get_string(m, "card_uuid"), Some("u1"))
    _ => fail("expected chat request")
  }
  let p8 = params()
  p8.set("cards", Json::array([test_card("a", "Hola", "Hi", ["x"])]))
  p8.set("or_tags", Json::array([]))
  p8.set("status", Json::string("all"))
  p8.set("page", Json::number(1.0))
  p8.set("per_page", Json::number(50.0))
  p8.set("now_ms", Json::number(1_767_268_680_000.0))
  match test_call_ok("worker_filter_and_paginate", p8) {
    Object(m) => assert_eq(@types.json_get_int(m, "total"), Some(1))
    _ => fail("expected paginated cards")
  }
  let p9 = params()
  p9.set("cards", Json::array([test_card("a", "Hola", "Hi", ["x"])]))
  p9.set("limit", Json::number(10.0))
  p9.set("tags", Json::array([]))
  p9.set("include_new", Json::boolean(true))
  p9.set("now_ms", Json::number(1_767_268_680_000.0))
  match test_call_ok("worker_select_due", p9) {
    Object(m) => assert_eq(@types.json_get_int(m, "new_total"), Some(1))
    _ => fail("expected due cards result")
  }
  let p10 = params()
  p10.set("card", test_card("a", "Hola", "Hi", ["x"]))
  match test_call_ok("worker_format_markdown", p10) {
    String(s) => assert_true(s.contains("uuid: a"))
    _ => fail("expected markdown")
  }
  let p11 = params()
  p11.set("last_reviewed", Json::string("2026-01-02T00:00:00Z"))
  p11.set("requested_reviewed_at", Json::string("2026-01-01T00:00:00Z"))
  p11.set("now_ms", Json::number(1_767_268_680_000.0))
  match test_call_ok("worker_check_review_timestamp", p11) {
    Object(m) => assert_eq(@types.json_get_string(m, "status"), Some("stale"))
    _ => fail("expected stale")
  }
  let p12 = params()
  p12.set("auth_header", Json::string("Bearer abc"))
  assert_eq(test_call_ok("worker_extract_bearer", p12), Json::string("abc"))
  let p13 = params()
  p13.set("token", Json::string("mc_abcd_ef01"))
  assert_eq(
    test_call_ok("worker_parse_api_key_lookup", p13),
    Json::string("abcd"),
  )
  let p14 = params()
  p14.set("payload_json", Json::string("{\"uid\":7,\"exp\":2000}"))
  p14.set("now_sec", Json::number(1000.0))
  assert_eq(
    test_call_ok("worker_validate_session_payload", p14),
    Json::number(7.0),
  )
  let p15 = params()
  p15.set("stored", Json::string("pbkdf2$10000$abcd$ef01"))
  match test_call_ok("worker_parse_pbkdf2", p15) {
    Object(m) => assert_eq(@types.json_get_int(m, "iterations"), Some(10000))
    _ => fail("expected pbkdf2")
  }
  let p16 = params()
  p16.set("card_json", Json::string("{}"))
  match test_call_ok("worker_build_chat_prompt", p16) {
    String(s) => assert_true(s.contains("{}"))
    _ => fail("expected prompt")
  }
  let p17 = params()
  p17.set("raw_json", Json::string("{\"response\":\"hi\"}"))
  p17.set("fallback_id_prefix", Json::string("call_"))
  match test_call_ok("worker_parse_ai_response", p17) {
    Object(m) => assert_eq(@types.json_get_string(m, "text"), Some("hi"))
    _ => fail("expected ai completion")
  }
  let p18 = params()
  p18.set(
    "raw_json",
    Json::string(
      "{\"items\":[{\"url\":\"https://example.com\",\"title\":\"Ex\"}]}",
    ),
  )
  p18.set("limit", Json::number(5.0))
  match test_call_ok("worker_format_web_search", p18) {
    Object(m) => {
      assert_eq(
        @types.json_get_string(m, "text"),
        Some(
          "[{\"url\":\"https://example.com\",\"title\":\"Ex\",\"description\":\"\"}]",
        ),
      )
      match m.get("sources") {
        Some(Array(arr)) => assert_eq(arr.length(), 1)
        _ => fail("expected sources")
      }
    }
    _ => fail("expected web search result")
  }
}

///|
test "dispatch markdown operations" {
  let p = params()
  p.set(
    "input",
    Json::string("# Title\n\n**bold** [x](https://example.com)\n\n- a\n- b"),
  )
  match test_call_ok("parse_markdown", p) {
    Object(m) =>
      match m.get("blocks") {
        Some(Array(blocks)) => {
          assert_eq(blocks.length(), 3)
          match blocks[0] {
            Object(h) => {
              assert_eq(@types.json_get_string(h, "type"), Some("heading"))
              assert_eq(@types.json_get_int(h, "level"), Some(1))
            }
            _ => fail("expected heading block")
          }
          match blocks[1] {
            Object(para) =>
              match para.get("children") {
                Some(Array(inlines)) => {
                  assert_eq(inlines.length(), 3)
                  match inlines[0] {
                    Object(strong) =>
                      assert_eq(
                        @types.json_get_string(strong, "type"),
                        Some("strong"),
                      )
                    _ => fail("expected strong inline")
                  }
                }
                _ => fail("expected inline children")
              }
            _ => fail("expected paragraph block")
          }
        }
        _ => fail("expected blocks array")
      }
    _ => fail("expected markdown doc")
  }
  let p2 = params()
  p2.set("raw", Json::string("  https://ok.test "))
  assert_eq(test_call_ok("sanitize_url", p2), Json::string("https://ok.test"))
  let p3 = params()
  p3.set("raw", Json::string("javascript:alert(1)"))
  assert_eq(test_call_ok("sanitize_url", p3), Json::null())
}

///|
fn test_draft_json(
  uuid : String,
  front : String,
  back : String,
  tags : Array[String],
  context : Json,
  flagged : Bool,
) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("uuid", Json::string(uuid))
  m.set("front", Json::string(front))
  m.set("back", Json::string(back))
  m.set("tags", Json::array(tags.map(fn(tag) { Json::string(tag) })))
  m.set("context", context)
  m.set("flagged", Json::boolean(flagged))
  Json::object(m)
}

///|
test "dispatch client store operations" {
  let draft = test_draft_json(
    "u1",
    "  Hola  ",
    "  Hi  ",
    ["#Spanish", "greeting"],
    Json::string("  note  "),
    true,
  )
  let p = params()
  p.set("draft", draft)
  p.set("mutation_id", Json::string("m1"))
  p.set("now_iso", Json::string("2026-12-08T12:00:00.000Z"))
  let created = test_call_ok("store_build_create_card", p)
  let card = match created {
    Object(m) =>
      match m.get("card") {
        Some(c) => c
        None => fail("missing card")
      }
    _ => fail("expected create result")
  }
  match card {
    Object(m) => {
      assert_eq(@types.json_get_string(m, "front"), Some("Hola"))
      assert_eq(@types.json_get_string(m, "context"), Some("note"))
    }
    _ => fail("expected card object")
  }

  let noop_params = params()
  noop_params.set("previous", card)
  noop_params.set("draft", draft)
  noop_params.set("mutation_id", Json::string("m2"))
  noop_params.set("now_iso", Json::string("2026-12-08T13:00:00.000Z"))
  match test_call_ok("store_build_update_card", noop_params) {
    Object(m) => assert_eq(@types.json_get_bool(m, "changed"), Some(false))
    _ => fail("expected noop update result")
  }

  let changed_draft = test_draft_json(
    "u1",
    "Hola!",
    "Hi",
    ["greeting", "spanish"],
    Json::string("note"),
    true,
  )
  let changed_params = params()
  changed_params.set("previous", card)
  changed_params.set("draft", changed_draft)
  changed_params.set("mutation_id", Json::string("m3"))
  changed_params.set("now_iso", Json::string("2026-12-08T13:00:00.000Z"))
  match test_call_ok("store_build_update_card", changed_params) {
    Object(m) => {
      assert_eq(@types.json_get_bool(m, "changed"), Some(true))
      match m.get("card") {
        Some(Object(c)) =>
          assert_eq(@types.json_get_string(c, "front"), Some("Hola!"))
        _ => fail("expected updated card")
      }
    }
    _ => fail("expected changed update result")
  }

  let delete_params = params()
  delete_params.set("cards", Json::array([card]))
  delete_params.set("uuids", Json::array(["u1"]))
  delete_params.set("mutation_ids", Json::array(["m4"]))
  delete_params.set("now_iso", Json::string("2026-12-08T14:00:00.000Z"))
  match test_call_ok("store_build_delete_cards", delete_params) {
    Object(m) => {
      match m.get("cards") {
        Some(Array(items)) => assert_eq(items.length(), 0)
        _ => fail("expected remaining cards")
      }
      match m.get("mutations") {
        Some(Array(items)) => assert_eq(items.length(), 1)
        _ => fail("expected delete mutations")
      }
    }
    _ => fail("expected delete result")
  }

  let rate_params = params()
  rate_params.set("card", card)
  rate_params.set("rating", Json::string("Good"))
  rate_params.set("mode", Json::string("choice"))
  rate_params.set("review_id", Json::string("r1"))
  rate_params.set("now_ms", Json::number(1_766_000_000_000.0))
  match test_call_ok("store_build_rate_card", rate_params) {
    Object(m) => {
      match m.get("card") {
        Some(Object(c)) =>
          assert_eq(@types.json_get_int(c, "times_reviewed"), Some(1))
        _ => fail("expected rated card")
      }
      match m.get("review") {
        Some(Object(r)) =>
          assert_eq(@types.json_get_string(r, "mode"), Some("choice"))
        _ => fail("expected pending review")
      }
    }
    _ => fail("expected rate result")
  }

  let idle : Map[String, Json] = Map([])
  idle.set("in_flight", Json::boolean(false))
  idle.set("sync_again", Json::boolean(false))
  idle.set("fresh_requested", Json::boolean(false))
  let start_params = params()
  start_params.set("coord", Json::object(idle))
  start_params.set("fresh", Json::boolean(false))
  let start = test_call_ok("store_sync_request", start_params)
  let started = match start {
    Object(m) => {
      assert_eq(@types.json_get_string(m, "action"), Some("start_now"))
      match m.get("state") {
        Some(s) => s
        None => fail("missing sync state")
      }
    }
    _ => fail("expected sync start decision")
  }

  let wait_params = params()
  wait_params.set("coord", started)
  wait_params.set("fresh", Json::boolean(true))
  match test_call_ok("store_sync_request", wait_params) {
    Object(m) => {
      assert_eq(@types.json_get_string(m, "action"), Some("wait_in_flight"))
      match m.get("state") {
        Some(Object(s)) =>
          assert_eq(@types.json_get_bool(s, "fresh_requested"), Some(true))
        _ => fail("expected waiting state")
      }
    }
    _ => fail("expected sync wait decision")
  }
  let finish_params = params()
  finish_params.set("coord", started)
  finish_params.set("online", Json::boolean(true))
  finish_params.set("pending_count", Json::number(1.0))
  match test_call_ok("store_sync_finish", finish_params) {
    Object(m) =>
      assert_eq(@types.json_get_string(m, "action"), Some("run_again"))
    _ => fail("expected run_again decision")
  }
  let done_params = params()
  done_params.set("coord", started)
  done_params.set("online", Json::boolean(true))
  done_params.set("pending_count", Json::number(0.0))
  match test_call_ok("store_sync_finish", done_params) {
    Object(m) => assert_eq(@types.json_get_string(m, "action"), Some("done"))
    _ => fail("expected done decision")
  }

  let switch_params = params()
  switch_params.set("current_server", Json::string("https://old.example"))
  switch_params.set("target_server_raw", Json::string("https://new.example/"))
  switch_params.set("pending_count", Json::number(0.0))
  assert_eq(
    test_call_ok("store_check_server_switch", switch_params),
    Json::string("https://new.example"),
  )
  let blocked_switch = params()
  blocked_switch.set("current_server", Json::string("https://old.example"))
  blocked_switch.set("target_server_raw", Json::string("https://new.example"))
  blocked_switch.set("pending_count", Json::number(1.0))
  assert_true(
    test_call_err("store_check_server_switch", blocked_switch).length() > 0,
  )

  let account_params = params()
  account_params.set("current_username", Json::string("alice"))
  account_params.set("incoming_username", Json::string("bob"))
  account_params.set("pending_count", Json::number(0.0))
  match test_call_ok("store_check_account_switch", account_params) {
    Object(m) => assert_eq(@types.json_get_bool(m, "clear_cache"), Some(true))
    _ => fail("expected account switch result")
  }
  let same_account = params()
  same_account.set("current_username", Json::string("alice"))
  same_account.set("incoming_username", Json::string("alice"))
  same_account.set("pending_count", Json::number(5.0))
  match test_call_ok("store_check_account_switch", same_account) {
    Object(m) => assert_eq(@types.json_get_bool(m, "clear_cache"), Some(false))
    _ => fail("expected same account result")
  }
  let blocked_account = params()
  blocked_account.set("current_username", Json::string("alice"))
  blocked_account.set("incoming_username", Json::string("bob"))
  blocked_account.set("pending_count", Json::number(1.0))
  assert_true(
    test_call_err("store_check_account_switch", blocked_account).length() > 0,
  )

  let chat_params = params()
  chat_params.set("online", Json::boolean(true))
  chat_params.set("signed_in", Json::boolean(true))
  chat_params.set("pending_count", Json::number(0.0))
  chat_params.set("last_sync_error", Json::null())
  match test_call_ok("store_check_chat_precondition", chat_params) {
    Object(m) => assert_eq(@types.json_get_string(m, "status"), Some("proceed"))
    _ => fail("expected proceed guard")
  }
  let blocked_chat = params()
  blocked_chat.set("online", Json::boolean(true))
  blocked_chat.set("signed_in", Json::boolean(true))
  blocked_chat.set("pending_count", Json::number(2.0))
  blocked_chat.set("last_sync_error", Json::string("Server rejected sync"))
  match test_call_ok("store_check_chat_precondition", blocked_chat) {
    Object(m) => {
      assert_eq(@types.json_get_string(m, "status"), Some("blocked_error"))
      assert_eq(
        @types.json_get_string(m, "error"),
        Some("Server rejected sync"),
      )
    }
    _ => fail("expected blocked error guard")
  }

  let endpoint_params = params()
  endpoint_params.set("name", Json::string("keys_revoke"))
  endpoint_params.set("param", Json::string("42"))
  match test_call_ok("store_api_endpoint", endpoint_params) {
    Object(m) => {
      assert_eq(@types.json_get_string(m, "http_method"), Some("DELETE"))
      assert_eq(@types.json_get_string(m, "path"), Some("keys/42"))
    }
    _ => fail("expected endpoint spec")
  }
  let missing_endpoint = params()
  missing_endpoint.set("name", Json::string("missing"))
  assert_eq(test_call_ok("store_api_endpoint", missing_endpoint), Json::null())

  let map_params = params()
  map_params.set("path", Json::string("sync"))
  map_params.set("status", Json::number(401.0))
  map_params.set("error_field", Json::null())
  match test_call_ok("store_map_http_error", map_params) {
    Object(m) =>
      assert_eq(@types.json_get_string(m, "kind"), Some("unauthorized"))
    _ => fail("expected unauthorized mapped error")
  }
  let map_params2 = params()
  map_params2.set("path", Json::string("chat"))
  map_params2.set("status", Json::number(404.0))
  map_params2.set("error_field", Json::null())
  match test_call_ok("store_map_http_error", map_params2) {
    Object(m) => {
      assert_eq(@types.json_get_string(m, "kind"), Some("server_error"))
      assert_eq(@types.json_get_int(m, "status"), Some(404))
      assert_eq(
        @types.json_get_string(m, "message"),
        Some("This server doesn’t offer card chat yet."),
      )
    }
    _ => fail("expected server error mapping")
  }
}
