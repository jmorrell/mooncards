///|
fn test_draft(
  uuid : String,
  front : String,
  back : String,
  tags : Array[String],
  context : String?,
  flagged : Bool,
) -> CardDraft {
  { uuid, front, back, tags, context, flagged, }
}

///|
fn test_base_card() -> @types.CardRecord {
  @types.CardRecord::new_blank(
    "card-1",
    "Ahorita",
    "Right now",
    ["slang", "time"],
    "2026-12-01T00:00:00.000Z",
    context=Some("Mexican dialect"),
    flagged=false,
  )
}

///|
fn test_json_bool(raw : String, key : String) -> Bool? {
  let parsed = @json.parse(raw) catch { _ => return None }
  match parsed {
    Object(map) => @types.json_get_bool(map, key)
    _ => None
  }
}

///|
fn test_json_string(raw : String, key : String) -> String? {
  let parsed = @json.parse(raw) catch { _ => return None }
  match parsed {
    Object(map) => @types.json_get_string(map, key)
    _ => None
  }
}

///|
fn test_json_int(raw : String, key : String) -> Int32? {
  let parsed = @json.parse(raw) catch { _ => return None }
  match parsed {
    Object(map) =>
      @types.json_get_int(map, key).map(fn(value) { value.to_int() })
    _ => None
  }
}

///|
test "build create card validates trims normalizes and builds canonical mutation" {
  match
    build_create_card_op(
      test_draft(
        "card-1",
        "  ¿Qué onda?  ",
        "  What's up?  ",
        ["#Spanish", "slang", "spanish"],
        Some("  Casual greeting  "),
        true,
      ),
      "m-create",
      "2026-12-08T12:00:00.000Z",
    ) {
    Ok((card, mutation)) => {
      assert_eq(card.uuid, "card-1")
      assert_eq(card.front, "¿Qué onda?")
      assert_eq(card.back, "What's up?")
      assert_eq(card.tags, ["slang", "spanish"])
      assert_eq(card.context, Some("Casual greeting"))
      assert_true(card.flagged)
      assert_eq(card.created_at, "2026-12-08T12:00:00.000Z")
      assert_eq(mutation.id, "m-create")
      assert_eq(mutation.kind, Create)
      assert_eq(mutation.card_uuid, "card-1")
      assert_eq(mutation.front, Some("¿Qué onda?"))
      assert_eq(mutation.back, Some("What's up?"))
      assert_eq(mutation.tags, Some(["slang", "spanish"]))
      assert_eq(mutation.context, Set("Casual greeting"))
      assert_eq(mutation.flagged, Some(true))
      assert_eq(mutation.timestamp, "2026-12-08T12:00:00.000Z")
    }
    Err(_) => fail("expected create op to succeed")
  }
  match
    build_create_card_op(
      test_draft("card-2", "Hello", "World", [], None, false),
      "m-create-2",
      "2026-12-08T12:00:00.000Z",
    ) {
    Ok((card, mutation)) => {
      assert_eq(card.context, None)
      assert_eq(card.tags, [])
      assert_eq(mutation.context, Omit)
      assert_eq(mutation.flagged, Some(false))
    }
    Err(_) => fail("expected create op without context to succeed")
  }
  match
    build_create_card_op(
      test_draft("card-3", "Hello", "World", [], Some("   "), false),
      "m-create-3",
      "2026-12-08T12:00:00.000Z",
    ) {
    Ok((card, mutation)) => {
      assert_eq(card.context, None)
      assert_eq(mutation.context, Clear)
    }
    Err(_) => fail("expected blank create context to normalize")
  }
}

///|
test "build create card rejects blank front or back" {
  match
    build_create_card_op(
      test_draft("u", "   ", "Back", [], None, false),
      "m",
      "2026-12-08T12:00:00.000Z",
    ) {
    Err(message) => assert_true(message.length() > 0)
    Ok(_) => fail("expected blank front error")
  }
  match
    build_create_card_op(
      test_draft("u", "Front", "\n\t", [], None, false),
      "m",
      "2026-12-08T12:00:00.000Z",
    ) {
    Err(message) => assert_true(message.length() > 0)
    Ok(_) => fail("expected blank back error")
  }
}

///|
test "update card no-op returns none even with unnormalized equivalent draft" {
  let previous = test_base_card()
  let unchanged = test_draft(
    "card-1",
    "  Ahorita  ",
    " Right now ",
    ["time", "#SLANG"],
    Some("  Mexican dialect  "),
    false,
  )
  match
    build_update_card_op(
      previous, unchanged, "m-noop", "2026-12-09T00:00:00.000Z",
    ) {
    Ok(None) => ()
    Ok(Some(_)) => fail("expected no-op update to return None")
    Err(message) => fail("unexpected error: \{message}")
  }
}

///|
test "update card partial patch populates only changed fields" {
  let previous = test_base_card()
  let draft = test_draft(
    "card-1",
    "Ahorita",
    "In a moment",
    ["time", "#SLANG"],
    Some("Mexican dialect"),
    false,
  )
  match
    build_update_card_op(previous, draft, "m-back", "2026-12-09T00:00:00.000Z") {
    Ok(Some((updated, mutation))) => {
      assert_eq(updated.back, "In a moment")
      assert_eq(updated.front, "Ahorita")
      assert_eq(updated.updated_at, "2026-12-09T00:00:00.000Z")
      assert_eq(mutation.kind, Update)
      assert_eq(mutation.card_uuid, "card-1")
      assert_eq(mutation.front, None)
      assert_eq(mutation.back, Some("In a moment"))
      assert_eq(mutation.tags, None)
      assert_eq(mutation.context, Omit)
      assert_eq(mutation.flagged, None)
      assert_eq(mutation.timestamp, "2026-12-09T00:00:00.000Z")
    }
    Ok(None) => fail("expected an update patch")
    Err(message) => fail("unexpected error: \{message}")
  }
}

///|
test "update card patches tags and flag without touching context" {
  let previous = test_base_card()
  let draft = test_draft(
    "card-1",
    "Ahorita",
    "Right now",
    ["#COLOMBIA", "slang", "time"],
    Some("Mexican dialect"),
    true,
  )
  match
    build_update_card_op(previous, draft, "m-tags", "2026-12-09T00:00:00.000Z") {
    Ok(Some((updated, mutation))) => {
      assert_eq(updated.tags, ["colombia", "slang", "time"])
      assert_true(updated.flagged)
      assert_eq(mutation.front, None)
      assert_eq(mutation.back, None)
      assert_eq(mutation.tags, Some(["colombia", "slang", "time"]))
      assert_eq(mutation.context, Omit)
      assert_eq(mutation.flagged, Some(true))
    }
    Ok(None) => fail("expected tags/flag update")
    Err(message) => fail("unexpected error: \{message}")
  }
}

///|
test "update card context distinguishes omit clear and set" {
  let previous = test_base_card()
  let unchanged_context = test_draft(
    "card-1",
    "Updated front",
    "Right now",
    ["slang", "time"],
    Some("  Mexican dialect  "),
    false,
  )
  match
    build_update_card_op(
      previous, unchanged_context, "m-front", "2026-12-09T00:00:00.000Z",
    ) {
    Ok(Some((updated, mutation))) => {
      assert_eq(updated.front, "Updated front")
      assert_eq(updated.context, Some("Mexican dialect"))
      assert_eq(mutation.front, Some("Updated front"))
      assert_eq(mutation.context, Omit)
    }
    _ => fail("expected front-only update with omitted context")
  }

  let cleared_context = test_draft(
    "card-1",
    "Ahorita",
    "Right now",
    ["slang", "time"],
    Some("   "),
    false,
  )
  match
    build_update_card_op(
      previous, cleared_context, "m-clear", "2026-12-09T00:00:00.000Z",
    ) {
    Ok(Some((updated, mutation))) => {
      assert_eq(updated.context, None)
      assert_eq(mutation.context, Clear)
      assert_eq(mutation.front, None)
      assert_eq(mutation.back, None)
      assert_eq(mutation.tags, None)
      assert_eq(mutation.flagged, None)
    }
    _ => fail("expected context clear update")
  }

  let set_context = test_draft(
    "card-1",
    "Ahorita",
    "Right now",
    ["slang", "time"],
    Some("  Restored note  "),
    false,
  )
  match
    build_update_card_op(
      previous, set_context, "m-set", "2026-12-09T00:00:00.000Z",
    ) {
    Ok(Some((updated, mutation))) => {
      assert_eq(updated.context, Some("Restored note"))
      assert_eq(mutation.context, Set("Restored note"))
      assert_eq(mutation.front, None)
      assert_eq(mutation.back, None)
    }
    _ => fail("expected context set update")
  }

  let set_from_none = { ..previous, context: None, }
  match
    build_update_card_op(
      set_from_none,
      test_draft(
        "card-1",
        "Ahorita",
        "Right now",
        ["slang", "time"],
        Some("New note"),
        false,
      ),
      "m-set-none",
      "2026-12-09T00:00:00.000Z",
    ) {
    Ok(Some((updated, mutation))) => {
      assert_eq(updated.context, Some("New note"))
      assert_eq(mutation.context, Set("New note"))
    }
    _ => fail("expected context set from none")
  }
}

///|
test "update card rejects blank front or back" {
  let previous = test_base_card()
  match
    build_update_card_op(
      previous,
      test_draft(
        "card-1",
        "  ",
        "Right now",
        ["slang", "time"],
        Some("Mexican dialect"),
        false,
      ),
      "m",
      "2026-12-09T00:00:00.000Z",
    ) {
    Err(message) => assert_true(message.length() > 0)
    Ok(_) => fail("expected blank front error")
  }
  match
    build_update_card_op(
      previous,
      test_draft(
        "card-1",
        "Ahorita",
        "",
        ["slang", "time"],
        Some("Mexican dialect"),
        false,
      ),
      "m",
      "2026-12-09T00:00:00.000Z",
    ) {
    Err(message) => assert_true(message.length() > 0)
    Ok(_) => fail("expected blank back error")
  }
}

///|
test "delete cards filters cards and emits one delete mutation per match" {
  let a = test_base_card()
  let b = { ..a, uuid: "card-2", front: "B", }
  let c = { ..a, uuid: "card-3", front: "C", }
  let (remaining, mutations) = build_delete_cards_ops(
    [a, b, c],
    ["card-2", "missing", "card-1", "card-2"],
    ["m2", "missing-id", "m1", "dup"],
    "2026-12-09T00:00:00.000Z",
  )
  assert_eq(remaining.length(), 1)
  assert_eq(remaining[0].uuid, "card-3")
  assert_eq(mutations.length(), 2)
  assert_eq(mutations[0].id, "m2")
  assert_eq(mutations[0].kind, Delete)
  assert_eq(mutations[0].card_uuid, "card-2")
  assert_eq(mutations[0].front, None)
  assert_eq(mutations[0].back, None)
  assert_eq(mutations[0].tags, None)
  assert_eq(mutations[0].context, Omit)
  assert_eq(mutations[0].flagged, None)
  assert_eq(mutations[0].timestamp, "2026-12-09T00:00:00.000Z")
  assert_eq(mutations[1].id, "m1")
  assert_eq(mutations[1].card_uuid, "card-1")
}

///|
test "rate card applies fsrs and builds pending review with canonical timestamp" {
  let card = test_base_card()
  let now_ms = @types.parse_iso8601_ms("2026-12-08T12:34:56.789Z").unwrap()
  let (updated, review) = build_rate_card_op(
    card,
    Good,
    Choice,
    "review-1",
    now_ms,
  )
  assert_eq(updated.uuid, card.uuid)
  assert_eq(updated.times_reviewed, 1)
  assert_eq(updated.last_rating, Some(Good))
  assert_eq(updated.last_reviewed, Some("2026-12-08T12:34:56.789Z"))
  assert_eq(review.client_review_id, "review-1")
  assert_eq(review.card_uuid, card.uuid)
  assert_eq(review.rating, Good)
  assert_eq(review.mode, Choice)
  assert_eq(review.reviewed_at, "2026-12-08T12:34:56.789Z")
}

///|
test "sync coordinator coalesces single-flight requests" {
  let idle = SyncCoordinator::idle()
  assert_eq(idle, {
    in_flight: false,
    sync_again: false,
    fresh_requested: false,
  })
  let started = match idle.request_sync(false) {
    StartNow(coordinator) => coordinator
    WaitInFlight(_) => fail("expected immediate start")
  }
  assert_eq(started, {
    in_flight: true,
    sync_again: false,
    fresh_requested: false,
  })
  let done = match started.finish_sync(true, 0) {
    Done(coordinator) => coordinator
    RunAgain(_) => fail("expected completion")
  }
  assert_eq(done, SyncCoordinator::idle())

  let waiting = match started.request_sync(false) {
    WaitInFlight(coordinator) => coordinator
    StartNow(_) => fail("expected wait while in flight")
  }
  assert_eq(waiting, {
    in_flight: true,
    sync_again: true,
    fresh_requested: false,
  })
  let run_again = match waiting.finish_sync(true, 0) {
    RunAgain(coordinator) => coordinator
    Done(_) => fail("expected another pass for coalesced request")
  }
  assert_eq(run_again, {
    in_flight: true,
    sync_again: false,
    fresh_requested: false,
  })

  let fresh_wait = match run_again.request_sync(true) {
    WaitInFlight(coordinator) => coordinator
    StartNow(_) => fail("expected wait while in flight")
  }
  assert_eq(fresh_wait, {
    in_flight: true,
    sync_again: true,
    fresh_requested: true,
  })
  let fresh_again = match fresh_wait.finish_sync(true, 0) {
    RunAgain(coordinator) => coordinator
    Done(_) => fail("expected fresh request to run again")
  }
  assert_eq(fresh_again, {
    in_flight: true,
    sync_again: false,
    fresh_requested: false,
  })
  match fresh_again.finish_sync(true, 0) {
    Done(coordinator) => assert_eq(coordinator, SyncCoordinator::idle())
    RunAgain(_) => fail("expected final completion")
  }

  let pending_again = match started.finish_sync(true, 3) {
    RunAgain(coordinator) => coordinator
    Done(_) => fail("expected pending items to run again")
  }
  assert_true(pending_again.in_flight)
  assert_false(pending_again.sync_again)
  assert_false(pending_again.fresh_requested)
  match pending_again.finish_sync(false, 3) {
    Done(coordinator) => assert_eq(coordinator, SyncCoordinator::idle())
    RunAgain(_) => fail("expected offline completion")
  }
}

///|
test "server switch guard validates url and blocks switching with pending changes" {
  assert_eq(
    check_server_switch("https://old.example", "https://new.example/", 0),
    Ok("https://new.example"),
  )
  assert_eq(
    check_server_switch("https://old.example", "https://old.example", 5),
    Ok("https://old.example"),
  )
  assert_eq(
    check_server_switch("https://old.example/", "https://old.example", 5),
    Ok("https://old.example"),
  )
  match check_server_switch("https://old.example", "https://new.example", 2) {
    Err(message) =>
      assert_eq(
        message, "Sign in to your previous server to sync queued changes before switching servers.",
      )
    Ok(_) => fail("expected server switch conflict")
  }
  match check_server_switch("https://old.example", "http://evil.example", 0) {
    Err(message) =>
      assert_eq(
        message, "Enter an HTTPS server URL, or a local development URL.",
      )
    Ok(_) => fail("expected invalid url error")
  }
}

///|
test "account switch guard clears cache only for different owner with no pending changes" {
  assert_eq(check_account_switch(None, "alice", 10), Ok(false))
  assert_eq(check_account_switch(Some("alice"), "alice", 10), Ok(false))
  assert_eq(check_account_switch(Some("alice"), "bob", 0), Ok(true))
  match check_account_switch(Some("alice"), "bob", 1) {
    Err(message) =>
      assert_eq(message, "Sign in as alice to sync pending changes first.")
    Ok(_) => fail("expected account switch conflict")
  }
}

///|
test "chat precondition reports offline auth pending sync and sync error" {
  assert_eq(check_chat_precondition(true, true, 0, None), Proceed)
  assert_eq(check_chat_precondition(true, true, 0, Some("ignored")), Proceed)
  assert_eq(check_chat_precondition(false, true, 0, None), BlockedOffline)
  assert_eq(
    check_chat_precondition(false, false, 3, Some("offline")),
    BlockedOffline,
  )
  assert_eq(
    check_chat_precondition(true, false, 0, None),
    BlockedError("Your session expired. Sign in to sync your changes."),
  )
  assert_eq(check_chat_precondition(true, true, 2, None), NeedsSync)
  assert_eq(
    check_chat_precondition(true, true, 2, Some("Server rejected sync")),
    BlockedError("Server rejected sync"),
  )
}

///|
test "api endpoints map methods paths timeouts and auth expectations" {
  let status = api_endpoint("auth_status").unwrap()
  assert_eq(status.http_method, "GET")
  assert_eq(status.path, "auth/status")
  assert_eq(status.timeout_sec, 30)
  assert_false(status.expect_auth)

  let setup = api_endpoint("auth_setup").unwrap()
  assert_eq(setup.http_method, "POST")
  assert_eq(setup.path, "auth/setup")
  assert_false(setup.expect_auth)

  let login = api_endpoint("auth_login").unwrap()
  assert_eq(login.http_method, "POST")
  assert_eq(login.path, "auth/login")
  assert_false(login.expect_auth)

  let logout = api_endpoint("auth_logout").unwrap()
  assert_eq(logout.http_method, "POST")
  assert_eq(logout.path, "auth/logout")
  assert_false(logout.expect_auth)

  let password = api_endpoint("auth_password").unwrap()
  assert_eq(password.http_method, "POST")
  assert_eq(password.path, "auth/password")
  assert_true(password.expect_auth)

  let profile = api_endpoint("profile").unwrap()
  assert_eq(profile.http_method, "PATCH")
  assert_eq(profile.path, "profile")
  assert_true(profile.expect_auth)

  let keys_list = api_endpoint("keys_list").unwrap()
  assert_eq(keys_list.http_method, "GET")
  assert_eq(keys_list.path, "keys")
  assert_true(keys_list.expect_auth)

  let keys_mint = api_endpoint("keys_mint").unwrap()
  assert_eq(keys_mint.http_method, "POST")
  assert_eq(keys_mint.path, "keys")
  assert_true(keys_mint.expect_auth)

  let keys_revoke = api_endpoint("keys_revoke", param="42").unwrap()
  assert_eq(keys_revoke.http_method, "DELETE")
  assert_eq(keys_revoke.path, "keys/42")
  assert_true(keys_revoke.expect_auth)

  let sync = api_endpoint("sync").unwrap()
  assert_eq(sync.http_method, "POST")
  assert_eq(sync.path, "sync")
  assert_true(sync.expect_auth)

  let starter = api_endpoint("starter_deck").unwrap()
  assert_eq(starter.http_method, "POST")
  assert_eq(starter.path, "starter-deck")
  assert_true(starter.expect_auth)

  let chat = api_endpoint("chat").unwrap()
  assert_eq(chat.http_method, "POST")
  assert_eq(chat.path, "chat")
  assert_eq(chat.timeout_sec, 120)
  assert_true(chat.expect_auth)

  let stats = api_endpoint("stats").unwrap()
  assert_eq(stats.http_method, "GET")
  assert_eq(stats.path, "stats")
  assert_true(stats.expect_auth)

  assert_eq(api_endpoint("missing"), None)
}

///|
test "http error mapping covers unauthorized chat fallback and server errors" {
  assert_eq(
    map_http_error("sync", 401, Some("Unauthorized")),
    Unauthorized("Your session expired. Sign in to sync your changes."),
  )
  assert_eq(
    map_http_error("auth/login", 401, Some("Invalid username or password.")),
    ServerError(401, "Invalid username or password."),
  )
  assert_eq(
    map_http_error("auth/login", 401, None),
    ServerError(401, "HTTP 401"),
  )
  assert_eq(
    map_http_error("chat", 404, None),
    ServerError(404, "This server doesn’t offer card chat yet."),
  )
  assert_eq(
    map_http_error("chat", 404, Some("")),
    ServerError(404, "This server doesn’t offer card chat yet."),
  )
  assert_eq(
    map_http_error("chat", 404, Some("Custom missing")),
    ServerError(404, "Custom missing"),
  )
  assert_eq(map_http_error("sync", 500, None), ServerError(500, "HTTP 500"))
  assert_eq(
    map_http_error("sync", 400, Some("Bad payload")),
    ServerError(400, "Bad payload"),
  )
}

///|
test "wire json helpers serialize client store values" {
  let coordinator : SyncCoordinator = {
    in_flight: true,
    sync_again: true,
    fresh_requested: false,
  }
  let raw = coordinator.to_wire_json().stringify()
  assert_eq(test_json_bool(raw, "in_flight"), Some(true))
  assert_eq(test_json_bool(raw, "sync_again"), Some(true))
  assert_eq(test_json_bool(raw, "fresh_requested"), Some(false))

  let start_raw = StartNow(coordinator).to_wire_json().stringify()
  assert_eq(test_json_string(start_raw, "decision"), Some("start_now"))
  let wait_raw = WaitInFlight(coordinator).to_wire_json().stringify()
  assert_eq(test_json_string(wait_raw, "decision"), Some("wait_in_flight"))
  let done_raw = Done(SyncCoordinator::idle()).to_wire_json().stringify()
  assert_eq(test_json_string(done_raw, "decision"), Some("done"))
  let again_raw = RunAgain(coordinator).to_wire_json().stringify()
  assert_eq(test_json_string(again_raw, "decision"), Some("run_again"))

  let proceed_raw = Proceed.to_wire_json().stringify()
  assert_eq(test_json_string(proceed_raw, "result"), Some("proceed"))
  let needs_raw = NeedsSync.to_wire_json().stringify()
  assert_eq(test_json_string(needs_raw, "result"), Some("needs_sync"))
  let offline_raw = BlockedOffline.to_wire_json().stringify()
  assert_eq(test_json_string(offline_raw, "result"), Some("blocked_offline"))
  let blocked_raw = BlockedError("Nope").to_wire_json().stringify()
  assert_eq(test_json_string(blocked_raw, "result"), Some("blocked_error"))
  assert_eq(test_json_string(blocked_raw, "message"), Some("Nope"))

  let endpoint = api_endpoint("chat").unwrap()
  let endpoint_raw = endpoint.to_wire_json().stringify()
  assert_eq(test_json_string(endpoint_raw, "http_method"), Some("POST"))
  assert_eq(test_json_string(endpoint_raw, "path"), Some("chat"))
  assert_eq(test_json_int(endpoint_raw, "timeout_sec"), Some(120))
  assert_eq(test_json_bool(endpoint_raw, "expect_auth"), Some(true))

  let unauthorized_raw = Unauthorized("Expired").to_wire_json().stringify()
  assert_eq(test_json_string(unauthorized_raw, "error"), Some("unauthorized"))
  assert_eq(test_json_string(unauthorized_raw, "message"), Some("Expired"))
  let server_raw = ServerError(500, "Boom").to_wire_json().stringify()
  assert_eq(test_json_string(server_raw, "error"), Some("server_error"))
  assert_eq(test_json_int(server_raw, "status"), Some(500))
  let invalid_raw = InvalidResponse("Unexpected").to_wire_json().stringify()
  assert_eq(test_json_string(invalid_raw, "error"), Some("invalid_response"))
}
