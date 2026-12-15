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
extern "js" fn make_mock_chat_env(
  run_script_json : String,
  search_script_json : String,
) -> @worker_runtime.EnvHandle =
  #| (runScriptJson, searchScriptJson) => {
  #|   const runQueue = JSON.parse(runScriptJson || '[]');
  #|   const searchQueue = JSON.parse(searchScriptJson || '[]');
  #|   const env = { __runCalls: [], __searchCalls: [] };
  #|   env.AI = {
  #|     async run(model, payload) {
  #|       env.__runCalls.push({ model: model, payload: payload });
  #|       if (runQueue.length === 0) {
  #|         throw new Error('No scripted AI response');
  #|       }
  #|       const item = runQueue.shift();
  #|       if (item && item.ok === false) {
  #|         throw new Error(item.error || 'AI failed');
  #|       }
  #|       return item.value;
  #|     },
  #|     async websearch(options) {
  #|       env.__searchCalls.push({
  #|         gatewayId: options.gatewayId,
  #|         query: options.query,
  #|         limit: options.limit,
  #|       });
  #|       if (searchQueue.length === 0) {
  #|         throw new Error('No scripted search response');
  #|       }
  #|       const item = searchQueue.shift();
  #|       if (item && item.ok === false) {
  #|         throw new Error(item.error || 'Search failed');
  #|       }
  #|       return new Response(JSON.stringify(item.value), {
  #|         status: 200,
  #|         headers: { 'content-type': 'application/json' },
  #|       });
  #|     },
  #|   };
  #|   return env;
  #| }

///|
extern "js" fn mock_run_calls_json(env : @worker_runtime.EnvHandle) -> String =
  #| (env) => JSON.stringify(env.__runCalls)

///|
extern "js" fn mock_search_calls_json(
  env : @worker_runtime.EnvHandle,
) -> String =
  #| (env) => JSON.stringify(env.__searchCalls)

///|
fn setup_chat_db() -> @worker_runtime.SqlHandle {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO users (id, username, password_hash, card_style, speech_lang, created_at) VALUES (?, ?, ?, ?, ?, ?)",
    [
      @worker_runtime.Int(1),
      @worker_runtime.Str("alice"),
      @worker_runtime.Str("hash"),
      @worker_runtime.Str("sans"),
      @worker_runtime.Str("es-MX"),
      @worker_runtime.Str("2026-01-01T00:00:00.000Z"),
    ],
  )
  let _ = @worker_runtime.sql_run(
    sql,
    "INSERT INTO users (id, username, password_hash, card_style, speech_lang, created_at) VALUES (?, ?, ?, ?, ?, ?)",
    [
      @worker_runtime.Int(2),
      @worker_runtime.Str("bob"),
      @worker_runtime.Str("hash"),
      @worker_runtime.Str("sans"),
      @worker_runtime.Str("es-MX"),
      @worker_runtime.Str("2026-01-01T00:00:00.000Z"),
    ],
  )
  sql
}

///|
fn seed_chat_card(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  uuid : String,
  front : String,
  back : String,
  context : String?,
  tags : Array[String],
) -> @types.CardRecord raise {
  let context_patch = match context {
    Some(value) => @types.Set(value)
    None => @types.Omit
  }
  match
    @worker_db.create_card(sql, user_id, {
      uuid: Some(uuid),
      front,
      back,
      context: context_patch,
      tags,
      flagged: false,
    }) {
    Some(card) => card
    None => fail("failed to seed card")
  }
}

///|
fn script_ok(value : Json) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("ok", Json::boolean(true))
  m.set("value", value)
  Json::object(m)
}

///|
fn script_err(message : String) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("ok", Json::boolean(false))
  m.set("error", Json::string(message))
  Json::object(m)
}

///|
fn ai_text_response(text : String) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("response", Json::string(text))
  Json::object(m)
}

///|
fn ai_tool_calls_response(calls : Array[Json]) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("tool_calls", Json::array(calls))
  Json::object(m)
}

///|
fn ai_choices_tool_calls_response(calls : Array[Json]) -> Json {
  let message : Map[String, Json] = Map([])
  message.set("content", Json::null())
  message.set("tool_calls", Json::array(calls))
  let choice : Map[String, Json] = Map([])
  choice.set("message", Json::object(message))
  let root : Map[String, Json] = Map([])
  root.set("choices", Json::array([Json::object(choice)]))
  Json::object(root)
}

///|
fn tool_call_json(id : String, name : String, arguments_json : String) -> Json {
  let fn_map : Map[String, Json] = Map([])
  fn_map.set("name", Json::string(name))
  fn_map.set("arguments", Json::string(arguments_json))
  let m : Map[String, Json] = Map([])
  m.set("id", Json::string(id))
  m.set("type", Json::string("function"))
  m.set("function", Json::object(fn_map))
  Json::object(m)
}

///|
fn search_item_json(url : String, title : String, description : String) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("url", Json::string(url))
  m.set("title", Json::string(title))
  m.set("description", Json::string(description))
  Json::object(m)
}

///|
fn search_response_body(items : Array[Json]) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("items", Json::array(items))
  Json::object(m)
}

///|
fn ok_response(res : Result[Json, String]) -> Map[String, Json] raise {
  match res {
    Ok(Object(m)) => m
    Ok(_) => fail("expected chat response object")
    Err(e) => fail("unexpected error: " + e)
  }
}

///|
fn object_array_field(
  obj : Map[String, Json],
  key : String,
) -> Array[Map[String, Json]] raise {
  match obj.get(key) {
    Some(Array(items)) => {
      let out : Array[Map[String, Json]] = []
      for item in items {
        match item {
          Object(m) => out.push(m)
          _ => fail("expected object in array field " + key)
        }
      }
      out
    }
    _ => fail("expected array field " + key)
  }
}

///|
fn parse_object_array(raw : String) -> Array[Map[String, Json]] raise {
  let parsed = @json.parse(raw) catch {
    _ => fail("invalid JSON array: " + raw)
  }
  match parsed {
    Array(items) => {
      let out : Array[Map[String, Json]] = []
      for item in items {
        match item {
          Object(m) => out.push(m)
          _ => fail("expected object array item")
        }
      }
      out
    }
    _ => fail("expected JSON array")
  }
}

///|
fn mock_run_calls(
  env : @worker_runtime.EnvHandle,
) -> Array[Map[String, Json]] raise {
  parse_object_array(mock_run_calls_json(env))
}

///|
fn mock_search_calls(
  env : @worker_runtime.EnvHandle,
) -> Array[Map[String, Json]] raise {
  parse_object_array(mock_search_calls_json(env))
}

///|
fn run_call_payload(call : Map[String, Json]) -> Map[String, Json] raise {
  match call.get("payload") {
    Some(Object(m)) => m
    _ => fail("missing run payload")
  }
}

///|
fn payload_messages(
  payload : Map[String, Json],
) -> Array[Map[String, Json]] raise {
  object_array_field(payload, "messages")
}

///|
fn payload_system_content(payload : Map[String, Json]) -> String raise {
  let messages = payload_messages(payload)
  if messages.length() == 0 {
    fail("missing system message")
  }
  match messages[0].get("content") {
    Some(String(s)) => s
    _ => fail("missing system content")
  }
}

///|
fn payload_last_message(payload : Map[String, Json]) -> Map[String, Json] raise {
  let messages = payload_messages(payload)
  if messages.length() == 0 {
    fail("missing messages")
  }
  messages[messages.length() - 1]
}

///|
fn user_request(card_uuid : String?, content : String) -> @types.ChatRequest {
  {
    card_uuid,
    card_snapshot: None,
    messages: [{ role: @types.User, content, }],
  }
}

///|
async test "primary qwen tool calls web_search and update_card with reply sources and actions" {
  let sql = setup_chat_db()
  let _ = seed_chat_card(sql, 1, "current", "Chido", "Cool", Some("México"), [
    "mexico",
  ])
  let turn1 = script_ok(
    ai_choices_tool_calls_response([
      tool_call_json(
        "search-1", "web_search", "{\"query\":\"chido\",\"limit\":12}",
      ),
      tool_call_json(
        "update-1", "update_card", "{\"uuid\":\"current\",\"back\":\"Cool!\",\"flagged\":true}",
      ),
    ]),
  )
  let turn2 = script_ok(ai_text_response("Used informally."))
  let search_body = search_response_body([
    search_item_json(
      "https://example.org/chido", "Dictionary", "Informal Mexican Spanish.",
    ),
    search_item_json(
      "https://example.org/chido", "Dictionary Updated", "Duplicate URL.",
    ),
    search_item_json("javascript:bad()", "Bad", "Should be ignored."),
  ])
  let env = make_mock_chat_env(
    Json::array([turn1, turn2]).stringify(),
    Json::array([script_ok(search_body)]).stringify(),
  )
  let request = user_request(
    Some("current"),
    "What does chido mean? Fix the back.",
  )
  let result = run_card_chat(sql, env, 1, request)
  let out = ok_response(result)
  assert_eq(@types.json_get_string(out, "reply"), Some("Used informally."))
  assert_eq(@types.json_get_bool(out, "mutated"), Some(true))
  let sources = object_array_field(out, "sources")
  assert_eq(sources.length(), 1)
  assert_eq(
    @types.json_get_string(sources[0], "url"),
    Some("https://example.org/chido"),
  )
  assert_eq(
    @types.json_get_string(sources[0], "title"),
    Some("Dictionary Updated"),
  )
  let actions = object_array_field(out, "actions")
  assert_eq(actions.length(), 1)
  assert_eq(@types.json_get_string(actions[0], "type"), Some("update_card"))
  assert_eq(@types.json_get_string(actions[0], "uuid"), Some("current"))
  assert_eq(@types.json_get_string(actions[0], "card_uuid"), Some("current"))
  assert_eq(
    @types.json_get_string(actions[0], "summary"),
    Some("Updated “Chido”"),
  )
  match actions[0].get("card") {
    Some(Object(card)) => {
      assert_eq(@types.json_get_string(card, "uuid"), Some("current"))
      assert_eq(@types.json_get_string(card, "front"), Some("Chido"))
      assert_eq(@types.json_get_string(card, "back"), Some("Cool!"))
      assert_eq(@types.json_get_string(card, "context"), Some("México"))
      assert_eq(@types.json_get_bool(card, "flagged"), Some(true))
      assert_eq(@types.json_get_string_array(card, "tags"), Some(["mexico"]))
    }
    _ => fail("missing action card")
  }
  let stored = @worker_db.get_card_by_uuid(sql, 1, "current").unwrap()
  assert_eq(stored.card.back, "Cool!")
  assert_true(stored.card.flagged)
  let search_calls = mock_search_calls(env)
  assert_eq(search_calls.length(), 1)
  assert_eq(
    @types.json_get_string(search_calls[0], "gatewayId"),
    Some("default"),
  )
  assert_eq(@types.json_get_string(search_calls[0], "query"), Some("chido"))
  assert_eq(@types.json_get_int(search_calls[0], "limit"), Some(6))
  let calls = mock_run_calls(env)
  assert_eq(calls.length(), 2)
  assert_eq(
    @types.json_get_string(calls[0], "model"),
    Some("@cf/qwen/qwen3.8-27b"),
  )
  let payload0 = run_call_payload(calls[0])
  match payload0.get("chat_template_kwargs") {
    Some(Object(kwargs)) =>
      assert_eq(kwargs.get("enable_thinking"), Some(Json::boolean(false)))
    _ => fail("missing qwen chat_template_kwargs")
  }
  assert_true(payload_system_content(payload0).contains("México"))
  assert_true(payload0.contains("tools"))
  let payload1 = run_call_payload(calls[1])
  let messages1 = payload_messages(payload1)
  assert_eq(messages1.length(), 5)
  assert_eq(
    @types.json_get_string(messages1[3], "tool_call_id"),
    Some("search-1"),
  )
  assert_true(
    @types.json_get_string(messages1[3], "content")
    .unwrap_or("")
    .contains("Informal Mexican Spanish."),
  )
  assert_eq(
    @types.json_get_string(messages1[4], "tool_call_id"),
    Some("update-1"),
  )
}

///|
async test "primary model failure and malformed response fall back to llama 3.3 70b" {
  let sql = setup_chat_db()
  let request : @types.ChatRequest = {
    card_uuid: None,
    card_snapshot: Some({
      front: "Unsynced front",
      back: "Unsynced back",
      tags: ["offline"],
      context: Some("offline notes"),
    }),
    messages: [{ role: @types.User, content: "Help me study this.", }],
  }
  let env = make_mock_chat_env(
    Json::array([
      script_err("model busy"),
      script_ok(
        ai_tool_calls_response([
          tool_call_json("search-1", "search_cards", "{\"search\":\"hola\"}"),
        ]),
      ),
      script_ok(ai_text_response("Fallback worked.")),
    ]).stringify(),
    "[]",
  )
  let result = run_card_chat(sql, env, 1, request)
  let out = ok_response(result)
  assert_eq(@types.json_get_string(out, "reply"), Some("Fallback worked."))
  assert_eq(@types.json_get_bool(out, "mutated"), Some(false))
  assert_eq(object_array_field(out, "actions").length(), 0)
  assert_eq(object_array_field(out, "sources").length(), 0)
  let calls = mock_run_calls(env)
  assert_eq(calls.length(), 3)
  assert_eq(
    @types.json_get_string(calls[0], "model"),
    Some("@cf/qwen/qwen3.8-27b"),
  )
  assert_eq(
    @types.json_get_string(calls[1], "model"),
    Some("@cf/meta/llama-3.3-70b-instruct-fp8-fast"),
  )
  assert_eq(
    @types.json_get_string(calls[2], "model"),
    Some("@cf/meta/llama-3.3-70b-instruct-fp8-fast"),
  )
  let payload0 = run_call_payload(calls[0])
  let system0 = payload_system_content(payload0)
  assert_true(system0.contains("offline notes"))
  assert_true(system0.contains("Unsynced front"))
  assert_eq(payload0.get("chat_template_kwargs") != None, true)
  let payload1 = run_call_payload(calls[1])
  assert_eq(payload1.get("chat_template_kwargs"), None)

  let parse_fail_env = make_mock_chat_env(
    Json::array([
      script_ok(ai_choices_tool_calls_response_empty()),
      script_ok(ai_text_response("Fallback after parse error.")),
    ]).stringify(),
    "[]",
  )
  let parse_fail_result = run_card_chat(sql, parse_fail_env, 1, request)
  let parse_fail_out = ok_response(parse_fail_result)
  assert_eq(
    @types.json_get_string(parse_fail_out, "reply"),
    Some("Fallback after parse error."),
  )
  let parse_fail_calls = mock_run_calls(parse_fail_env)
  assert_eq(parse_fail_calls.length(), 2)
  assert_eq(
    @types.json_get_string(parse_fail_calls[1], "model"),
    Some("@cf/meta/llama-3.3-70b-instruct-fp8-fast"),
  )
}

///|
fn ai_choices_tool_calls_response_empty() -> Json {
  let root : Map[String, Json] = Map([])
  root.set("choices", Json::array([]))
  Json::object(root)
}

///|
async test "duplicate create_card dedupes and uses default follow-up context" {
  let sql = setup_chat_db()
  let _ = seed_chat_card(sql, 1, "current", "Chido", "Cool", Some("México"), [
    "mexico",
  ])
  let env = make_mock_chat_env(
    Json::array([
      script_ok(
        ai_tool_calls_response([
          tool_call_json(
            "create-1", "create_card", "{\"front\":\" Órale \",\"back\":\" Wow \",\"tags\":[\"mexico\"]}",
          ),
          tool_call_json(
            "create-2", "create_card", "{\"front\":\"Órale\",\"back\":\"Wow\"}",
          ),
        ]),
      ),
      script_ok(ai_text_response("Saved one card.")),
    ]).stringify(),
    "[]",
  )
  let request = user_request(Some("current"), "Add a card for Órale.")
  let result = run_card_chat(sql, env, 1, request)
  let out = ok_response(result)
  assert_eq(@types.json_get_string(out, "reply"), Some("Saved one card."))
  assert_eq(@types.json_get_bool(out, "mutated"), Some(true))
  let actions = object_array_field(out, "actions")
  assert_eq(actions.length(), 1)
  assert_eq(@types.json_get_string(actions[0], "type"), Some("create_card"))
  assert_eq(
    @types.json_get_string(actions[0], "summary"),
    Some("Created “Órale”"),
  )
  let created_uuid = @types.json_get_string(actions[0], "uuid").unwrap()
  match actions[0].get("card") {
    Some(Object(card)) => {
      assert_eq(@types.json_get_string(card, "uuid"), Some(created_uuid))
      assert_eq(@types.json_get_string(card, "front"), Some("Órale"))
      assert_eq(@types.json_get_string(card, "back"), Some("Wow"))
      assert_eq(
        @types.json_get_string(card, "context"),
        Some("Follow-up while studying “Chido”."),
      )
      assert_eq(@types.json_get_string_array(card, "tags"), Some(["mexico"]))
    }
    _ => fail("missing created card")
  }
  let active = @worker_db.get_all_active_cards(sql, 1)
  assert_eq(active.length(), 2)
  let stored = @worker_db.get_card_by_uuid(sql, 1, created_uuid).unwrap()
  assert_eq(stored.card.context, Some("Follow-up while studying “Chido”."))
  let calls = mock_run_calls(env)
  assert_eq(calls.length(), 2)
  let payload1 = run_call_payload(calls[1])
  let last_message = payload_last_message(payload1)
  assert_eq(@types.json_get_string(last_message, "role"), Some("tool"))
  assert_true(
    @types.json_get_string(last_message, "content")
    .unwrap_or("")
    .contains("Already created card \{created_uuid}. Do not create it again."),
  )
}

///|
async test "cross-user isolation blocks update and delete of another user's card" {
  let sql = setup_chat_db()
  let _ = seed_chat_card(
    sql,
    1,
    "current",
    "Private",
    "Secret",
    Some("México"),
    ["mexico"],
  )
  let _ = seed_chat_card(sql, 2, "other", "Bob card", "Bob back", None, [])
  let env = make_mock_chat_env(
    Json::array([
      script_ok(
        ai_tool_calls_response([
          tool_call_json(
            "update-cross", "update_card", "{\"uuid\":\"current\",\"back\":\"Hacked\"}",
          ),
          tool_call_json(
            "delete-cross", "delete_card", "{\"uuid\":\"current\"}",
          ),
        ]),
      ),
      script_ok(ai_text_response("Card not found.")),
    ]).stringify(),
    "[]",
  )
  let request = user_request(Some("current"), "Update and delete my card.")
  let result = run_card_chat(sql, env, 2, request)
  let out = ok_response(result)
  assert_eq(@types.json_get_string(out, "reply"), Some("Card not found."))
  assert_eq(@types.json_get_bool(out, "mutated"), Some(false))
  assert_eq(object_array_field(out, "actions").length(), 0)
  let user1_card = @worker_db.get_card_by_uuid(sql, 1, "current").unwrap()
  assert_eq(user1_card.card.front, "Private")
  assert_eq(user1_card.card.back, "Secret")
  assert_eq(user1_card.card.context, Some("México"))
  assert_eq(@worker_db.get_all_active_cards(sql, 1).length(), 1)
  assert_eq(@worker_db.get_all_active_cards(sql, 2).length(), 1)
  let calls = mock_run_calls(env)
  assert_eq(calls.length(), 2)
  let payload1 = run_call_payload(calls[1])
  let messages = payload_messages(payload1)
  let update_message = messages[messages.length() - 2]
  let delete_message = messages[messages.length() - 1]
  assert_true(
    @types.json_get_string(update_message, "content")
    .unwrap_or("")
    .contains("Card not found. It may need to sync first."),
  )
  assert_true(
    @types.json_get_string(delete_message, "content")
    .unwrap_or("")
    .contains("Card not found. Nothing was deleted."),
  )
}

///|
async test "post-write model failure returns committed actions with fallback reply" {
  let sql = setup_chat_db()
  let env = make_mock_chat_env(
    Json::array([
      script_ok(
        ai_tool_calls_response([
          tool_call_json(
            "create-1", "create_card", "{\"front\":\"A\",\"back\":\"B\"}",
          ),
        ]),
      ),
      script_err("busy"),
      script_err("busy"),
    ]).stringify(),
    "[]",
  )
  let request = user_request(None, "Create a card.")
  let result = run_card_chat(sql, env, 1, request)
  let out = ok_response(result)
  assert_eq(
    @types.json_get_string(out, "reply"),
    Some("The changes below were saved, but I couldn’t finish my reply."),
  )
  assert_eq(@types.json_get_bool(out, "mutated"), Some(true))
  assert_eq(object_array_field(out, "sources").length(), 0)
  let actions = object_array_field(out, "actions")
  assert_eq(actions.length(), 1)
  assert_eq(@types.json_get_string(actions[0], "type"), Some("create_card"))
  match actions[0].get("card") {
    Some(Object(card)) => {
      assert_eq(@types.json_get_string(card, "front"), Some("A"))
      assert_eq(@types.json_get_string(card, "back"), Some("B"))
      assert_eq(
        @types.json_get_string(card, "context"),
        Some("Practice for A."),
      )
    }
    _ => fail("missing committed card")
  }
  let active = @worker_db.get_all_active_cards(sql, 1)
  assert_eq(active.length(), 1)
  assert_eq(active[0].front, "A")
  assert_eq(active[0].back, "B")
  assert_eq(active[0].context, Some("Practice for A."))
  let calls = mock_run_calls(env)
  assert_eq(calls.length(), 3)
  assert_eq(
    @types.json_get_string(calls[0], "model"),
    Some("@cf/qwen/qwen3.8-27b"),
  )
  assert_eq(
    @types.json_get_string(calls[1], "model"),
    Some("@cf/qwen/qwen3.8-27b"),
  )
  assert_eq(
    @types.json_get_string(calls[2], "model"),
    Some("@cf/meta/llama-3.3-70b-instruct-fp8-fast"),
  )
}

///|
async test "no assistant response without writes returns an error" {
  let sql = setup_chat_db()
  let env = make_mock_chat_env(
    Json::array([script_err("busy"), script_err("busy")]).stringify(),
    "[]",
  )
  let request = user_request(None, "Hello?")
  match run_card_chat(sql, env, 1, request) {
    Err(message) => assert_eq(message, "No assistant response")
    Ok(_) => fail("expected an error")
  }
}

///|
async test "six turn tool loop omits tools on the final turn" {
  let sql = setup_chat_db()
  let script : Array[Json] = []
  for turn = 1; turn <= 6; turn = turn + 1 {
    let call_id = "create-\{turn}"
    script.push(
      script_ok(
        ai_tool_calls_response([
          tool_call_json(
            call_id, "create_card", "{\"front\":\"A\",\"back\":\"B\"}",
          ),
        ]),
      ),
    )
  }
  let env = make_mock_chat_env(Json::array(script).stringify(), "[]")
  let request = user_request(None, "Keep creating.")
  let result = run_card_chat(sql, env, 1, request)
  let out = ok_response(result)
  assert_eq(
    @types.json_get_string(out, "reply"),
    Some("I reached the tool limit. Please narrow your question."),
  )
  assert_eq(@types.json_get_bool(out, "mutated"), Some(true))
  assert_eq(object_array_field(out, "actions").length(), 1)
  assert_eq(@worker_db.get_all_active_cards(sql, 1).length(), 1)
  let calls = mock_run_calls(env)
  assert_eq(calls.length(), 6)
  let payload5 = run_call_payload(calls[5])
  assert_eq(payload5.get("tools"), None)
  assert_true(
    payload_system_content(payload5).contains(
      "Answer now using the results so far. No more tools.",
    ),
  )
}
