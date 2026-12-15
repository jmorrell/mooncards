///|
fn test_card_js(
  uuid : String,
  front : String,
  back : String,
  tags : Array[String],
) -> JsVal {
  let o = js_obj()
  js_set_str(o, "uuid", uuid)
  js_set_str(o, "front", front)
  js_set_str(o, "back", back)
  js_set_str_arr(o, "tags", tags)
  js_set_str(o, "created_at", "2026-01-01T00:00:00.000Z")
  js_set_str(o, "updated_at", "2026-01-01T00:00:00.000Z")
  o
}

///|
fn test_config_js() -> JsVal {
  let cfg = js_obj()
  js_set_str_arr(cfg, "selected_tags", ["slang"])
  js_set_int(cfg, "card_count", 3)
  js_set_bool(cfg, "reverse_cards", false)
  js_set_bool(cfg, "multiple_choice", false)
  js_set_bool(cfg, "shuffle", false)
  js_set_str(cfg, "queue_mode", "mix")
  cfg
}

///|
test "client bridge normalizes tags and context" {
  let tags = mc_normalize_tags(str_array_to_js(["#Food", " food ", "SLANG"]))
  assert_eq(js_arr_len(tags), 2)
  assert_eq(js_as_str(js_arr_get(tags, 0)), "food")
  assert_eq(js_as_str(js_arr_get(tags, 1)), "slang")
  let csv = mc_normalize_tags_csv("Spanish, #food, spanish")
  assert_eq(js_arr_len(csv), 2)
  assert_eq(js_as_str(js_arr_get(csv, 0)), "food")
  assert_eq(js_as_str(js_arr_get(csv, 1)), "spanish")
  let ctx = mc_normalize_context(js_str_val("  note  "))
  assert_true(js_is_str(ctx))
  assert_eq(js_as_str(ctx), "note")
  assert_true(js_is_nil(mc_normalize_context(js_null())))
  assert_true(js_is_nil(mc_normalize_context(js_str_val("   "))))
}

///|
test "client bridge parses cards and fsrs operations" {
  let now = 1_767_268_680_000.0
  let card = test_card_js("c1", "¿Qué onda?", "What's up?", ["slang"])
  let parsed = card_from_js(card)
  assert_eq(parsed.uuid, "c1")
  assert_eq(parsed.front, "¿Qué onda?")
  assert_eq(parsed.tags, ["slang"])
  let outcomes = mc_fsrs_outcomes(card, now)
  assert_eq(js_arr_len(outcomes), 4)
  assert_eq(js_get_int(js_arr_get(outcomes, 0), "scheduled_days", -1), 1)
  assert_eq(js_get_int(js_arr_get(outcomes, 3), "scheduled_days", -1), 16)
  let rated = mc_fsrs_rate(card, "Good", now)
  assert_eq(js_get_int(rated, "scheduled_days", -1), 3)
  assert_eq(js_get_str(rated, "last_rating", ""), "Good")
  let intervals = mc_fsrs_preview_intervals(card, now)
  assert_eq(js_get_str(intervals, "Again", ""), "1d")
  assert_eq(js_get_str(intervals, "Hard", ""), "2d")
  assert_eq(js_get_str(intervals, "Good", ""), "3d")
  assert_eq(js_get_str(intervals, "Easy", ""), "16d")
  assert_eq(mc_fsrs_format_days(45), "2mo")
  assert_eq(js_as_str(mc_parse_rating("3")), "Good")
  assert_true(js_is_nil(mc_parse_rating("bogus")))
  assert_eq(mc_card_bucket(card, now), "new")
}

///|
test "client bridge applies mutations with context patches" {
  let mutation = js_obj()
  js_set_str(mutation, "id", "m1")
  js_set_str(mutation, "type", "create")
  js_set_str(mutation, "card_uuid", "u1")
  js_set_str(mutation, "front", " Hola ")
  js_set_str(mutation, "back", "Hi")
  js_set_str_arr(mutation, "tags", ["#Spanish"])
  js_set_str(mutation, "context", "  note  ")
  js_set_str(mutation, "timestamp", "2026-01-01T00:00:00.000Z")
  let cards = mc_sync_apply_mutation(js_arr_new(), mutation)
  assert_eq(js_arr_len(cards), 1)
  let created = js_arr_get(cards, 0)
  assert_eq(js_get_str(created, "front", ""), "Hola")
  assert_eq(js_get_str(created, "context", ""), "note")
  assert_eq(js_get_str_arr(created, "tags"), ["spanish"])
  let omit = js_obj()
  js_set_str(omit, "id", "m2")
  js_set_str(omit, "type", "update")
  js_set_str(omit, "card_uuid", "u1")
  js_set_str(omit, "timestamp", "2026-01-02T00:00:00.000Z")
  let kept = mc_sync_apply_mutation(cards, omit)
  assert_eq(js_get_str(js_arr_get(kept, 0), "context", ""), "note")
  let clear = js_obj()
  js_set_str(clear, "id", "m3")
  js_set_str(clear, "type", "update")
  js_set_str(clear, "card_uuid", "u1")
  js_set_val(clear, "context", js_null())
  js_set_str(clear, "timestamp", "2026-01-03T00:00:00.000Z")
  let cleared = mc_sync_apply_mutation(kept, clear)
  assert_true(js_is_nil(js_get_val(js_arr_get(cleared, 0), "context")))
}

///|
test "client bridge builds practice sessions and stats" {
  let now = 1_767_268_680_000.0
  let cards = js_arr_new()
  js_arr_push(cards, test_card_js("a", "Ahorita", "Right now", ["slang"]))
  js_arr_push(cards, test_card_js("b", "Chido", "Cool", ["slang"]))
  js_arr_push(cards, test_card_js("c", "Órale", "Wow", ["slang"]))
  let config = test_config_js()
  assert_eq(mc_practice_ready_count(cards, config, now), 3)
  let selected = mc_practice_select(cards, config, now, false, 1.0)
  assert_eq(js_arr_len(selected), 3)
  let session = mc_practice_build_session(cards, config, now, false, 1.0)
  assert_eq(js_get_int(session, "again_count", -1), 0)
  assert_false(js_get_bool(session, "finished", true))
  let advanced = mc_practice_advance_session(session, "Again")
  assert_eq(js_get_int(advanced, "again_count", -1), 1)
  let filtered = mc_search_filter_cards(cards, "ahorita", now)
  assert_eq(js_arr_len(filtered), 1)
  let summaries = mc_compute_tag_summaries(cards, now, false)
  assert_eq(js_arr_len(summaries), 1)
  assert_eq(js_get_str(js_arr_get(summaries, 0), "name", ""), "slang")
  let stats = mc_compute_study_stats(cards, js_arr_new(), now)
  assert_eq(js_get_int(stats, "total_cards", -1), 3)
  assert_eq(js_get_int(stats, "new_cards", -1), 3)
}
