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
extern "js" fn make_test_env(mcp_api_key : String) -> @worker_runtime.EnvHandle =
  #| (key) => ({ MCP_API_KEY: key })

///|
extern "js" fn test_response_status(
  res : @worker_runtime.ResponseHandle,
) -> Int32 =
  #| (res) => res.status

///|
extern "js" fn test_response_header(
  res : @worker_runtime.ResponseHandle,
  name : String,
) -> String =
  #| (res, name) => res.headers.get(name) || ''

///|
extern "js" fn test_response_text(
  res : @worker_runtime.ResponseHandle,
) -> @js_async.Promise[String] =
  #| (res) => res.text()

///|
fn setup_test_db() -> @worker_runtime.SqlHandle {
  let sql = make_test_sql_handle()
  @worker_db.init_schema(sql)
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
fn make_request(
  method_ : String,
  body : String,
  headers : Map[String, String],
) -> @worker_runtime.HttpRequest {
  {
    method_,
    url: "https://example.com/mcp",
    origin: "https://example.com",
    protocol: "https:",
    pathname: "/mcp",
    search: "",
    headers,
    query: Map([]),
    body,
  }
}

///|
fn authenticated_headers() -> Map[String, String] {
  let headers : Map[String, String] = Map([])
  headers.set("authorization", "Bearer test-mcp-api-key")
  headers.set("content-type", "application/json")
  headers
}

///|
fn authenticated_post(body : String) -> @worker_runtime.HttpRequest {
  make_request("POST", body, authenticated_headers())
}

///|
fn parse_json_value(raw : String) -> Json raise {
  @json.parse(raw) catch {
    _ => fail("expected valid JSON")
  }
}

///|
fn as_object(value : Json) -> Map[String, Json] raise {
  match value {
    Object(m) => m
    _ => fail("expected JSON object")
  }
}

///|
fn as_array(value : Json) -> Array[Json] raise {
  match value {
    Array(a) => a
    _ => fail("expected JSON array")
  }
}

///|
fn tool_result_text(result : Json) -> String raise {
  let obj = as_object(result)
  let content = as_array(obj.get("content").unwrap())
  assert_true(content.length() > 0)
  let first = as_object(content[0])
  @types.json_get_string(first, "text").unwrap_or("")
}

///|
fn is_tool_error(result : Json) -> Bool raise {
  let obj = as_object(result)
  obj.get("isError") == Some(Json::boolean(true))
}

///|
async fn call_tool_raw(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  name : String,
  arguments_json : String,
) -> Json {
  let body = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"" +
    name +
    "\",\"arguments\":" +
    arguments_json +
    "}}"
  let res = handle_mcp_request(authenticated_post(body), sql, env)
  assert_eq(test_response_status(res), 200)
  let parsed = parse_json_value(test_response_text(res).wait())
  let obj = as_object(parsed)
  match obj.get("result") {
    Some(result) => result
    None => fail("expected tool result")
  }
}

///|
async fn call_tool_data(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  name : String,
  arguments_json : String,
) -> Json {
  let result = call_tool_raw(sql, env, name, arguments_json)
  assert_false(is_tool_error(result))
  parse_json_value(tool_result_text(result))
}

///|
async fn create_test_card(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  args_json : String,
) -> Map[String, Json] {
  let data = as_object(call_tool_data(sql, env, "create_card", args_json))
  as_object(data.get("card").unwrap())
}

///|
async test "mcp initialize returns server info and CORS" {
  let sql = setup_test_db()
  let env = make_test_env("test-mcp-api-key")
  let req = authenticated_post(
    "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-03-26\",\"capabilities\":{},\"clientInfo\":{\"name\":\"test\",\"version\":\"1\"}}}",
  )
  let res = handle_mcp_request(req, sql, env)
  assert_eq(test_response_status(res), 200)
  assert_eq(test_response_header(res, "access-control-allow-origin"), "*")
  assert_eq(
    test_response_header(res, "access-control-expose-headers"),
    "Mcp-Session-Id, WWW-Authenticate",
  )
  let body = as_object(parse_json_value(test_response_text(res).wait()))
  assert_eq(@types.json_get_string(body, "jsonrpc"), Some("2.0"))
  assert_eq(body.get("id"), Some(Json::number(1.0)))
  let result = as_object(body.get("result").unwrap())
  assert_eq(
    @types.json_get_string(result, "protocolVersion"),
    Some("2025-03-26"),
  )
  let capabilities = as_object(result.get("capabilities").unwrap())
  assert_true(capabilities.get("tools") is Some(_))
  let server_info = as_object(result.get("serverInfo").unwrap())
  assert_eq(@types.json_get_string(server_info, "name"), Some("moon-cards"))
  assert_eq(@types.json_get_string(server_info, "version"), Some("1.0.0"))
}

///|
async test "mcp tools/list exposes all 12 tools with schemas" {
  let sql = setup_test_db()
  let env = make_test_env("test-mcp-api-key")
  let req = authenticated_post(
    "{\"jsonrpc\":\"2.0\",\"id\":\"list-1\",\"method\":\"tools/list\"}",
  )
  let res = handle_mcp_request(req, sql, env)
  assert_eq(test_response_status(res), 200)
  assert_eq(
    test_response_header(res, "access-control-allow-methods"),
    "GET, POST, DELETE, OPTIONS",
  )
  let body = as_object(parse_json_value(test_response_text(res).wait()))
  let result = as_object(body.get("result").unwrap())
  let tools = as_array(result.get("tools").unwrap())
  assert_eq(tools.length(), 12)
  let expected = [
    "list_cards", "get_card", "create_card", "bulk_create_cards", "update_card",
    "delete_card", "bulk_delete_cards", "list_tags", "rename_tag", "get_study_stats",
    "get_due_cards", "review_card",
  ]
  let names : Array[String] = []
  for tool in tools {
    let obj = as_object(tool)
    let name = @types.json_get_string(obj, "name").unwrap()
    names.push(name)
    let schema = as_object(obj.get("inputSchema").unwrap())
    assert_eq(@types.json_get_string(schema, "type"), Some("object"))
    assert_true(schema.get("properties") is Some(_))
  }
  for name in expected {
    assert_true(names.contains(name))
  }
  let create_tool = as_object(tools[2])
  let create_schema = as_object(create_tool.get("inputSchema").unwrap())
  let create_required = as_array(create_schema.get("required").unwrap())
  assert_true(create_required.contains(Json::string("front")))
  assert_true(create_required.contains(Json::string("back")))
  let create_props = as_object(create_schema.get("properties").unwrap())
  assert_true(create_props.get("context") is Some(_))
  assert_true(create_props.get("tags") is Some(_))
  assert_true(create_props.get("flagged") is Some(_))
  let bulk_tool = as_object(tools[3])
  let bulk_schema = as_object(bulk_tool.get("inputSchema").unwrap())
  let bulk_props = as_object(bulk_schema.get("properties").unwrap())
  let bulk_cards = as_object(bulk_props.get("cards").unwrap())
  assert_eq(bulk_cards.get("minItems"), Some(Json::number(1.0)))
  assert_eq(bulk_cards.get("maxItems"), Some(Json::number(100.0)))
  let review_tool = as_object(tools[11])
  let review_schema = as_object(review_tool.get("inputSchema").unwrap())
  let review_props = as_object(review_schema.get("properties").unwrap())
  let rating_schema = as_object(review_props.get("rating").unwrap())
  let rating_enum = as_array(rating_schema.get("enum").unwrap())
  assert_eq(rating_enum.length(), 4)
  assert_true(rating_enum.contains(Json::string("Good")))
}

///|
async test "mcp create_card list_cards and get_card" {
  let sql = setup_test_db()
  let env = make_test_env("test-mcp-api-key")
  let card = create_test_card(
    sql, env, "{\"front\":\"Hola\",\"back\":\"Hello\",\"context\":\" greeting \",\"tags\":[\"Spanish\",\"#food\"],\"flagged\":true}",
  )
  let uuid = @types.json_get_string(card, "uuid").unwrap()
  assert_eq(card.get("front"), Some(Json::string("Hola")))
  assert_eq(card.get("context"), Some(Json::string("greeting")))
  assert_eq(card.get("flagged"), Some(Json::boolean(true)))
  let tags = as_array(card.get("tags").unwrap())
  assert_true(tags.contains(Json::string("spanish")))
  assert_true(tags.contains(Json::string("food")))

  let listed = as_object(
    call_tool_data(sql, env, "list_cards", "{\"search\":\"#spanish\"}"),
  )
  assert_eq(listed.get("total"), Some(Json::number(1.0)))
  let cards = as_array(listed.get("cards").unwrap())
  assert_eq(cards.length(), 1)
  let listed_card = as_object(cards[0])
  assert_eq(@types.json_get_string(listed_card, "uuid"), Some(uuid))

  let fetched = as_object(
    call_tool_data(sql, env, "get_card", "{\"uuid\":\"" + uuid + "\"}"),
  )
  let fetched_card = as_object(fetched.get("card").unwrap())
  assert_eq(@types.json_get_string(fetched_card, "front"), Some("Hola"))
  let reviews = as_array(fetched.get("recent_reviews").unwrap())
  assert_eq(reviews.length(), 0)

  let missing = call_tool_raw(
    sql, env, "get_card", "{\"uuid\":\"does-not-exist\"}",
  )
  assert_true(is_tool_error(missing))
  assert_true(
    tool_result_text(missing).contains("Card not found: does-not-exist"),
  )
}

///|
async test "mcp update_card preserves context when omitted and clears on null" {
  let sql = setup_test_db()
  let env = make_test_env("test-mcp-api-key")
  let card = create_test_card(
    sql, env, "{\"front\":\"Front\",\"back\":\"Back\",\"context\":\"orig\",\"tags\":[\"one\"],\"flagged\":true}",
  )
  let uuid = @types.json_get_string(card, "uuid").unwrap()

  let omitted = as_object(
    call_tool_data(
      sql,
      env,
      "update_card",
      "{\"uuid\":\"" + uuid + "\",\"front\":\"Front 2\"}",
    ),
  )
  let omitted_card = as_object(omitted.get("card").unwrap())
  assert_eq(@types.json_get_string(omitted_card, "front"), Some("Front 2"))
  assert_eq(@types.json_get_string(omitted_card, "context"), Some("orig"))
  assert_eq(omitted_card.get("flagged"), Some(Json::boolean(true)))

  let cleared = as_object(
    call_tool_data(
      sql,
      env,
      "update_card",
      "{\"uuid\":\"" + uuid + "\",\"context\":null,\"flagged\":false}",
    ),
  )
  let cleared_card = as_object(cleared.get("card").unwrap())
  assert_eq(cleared_card.get("context"), Some(Json::null()))
  assert_eq(cleared_card.get("flagged"), Some(Json::boolean(false)))
  assert_eq(@types.json_get_string(cleared_card, "front"), Some("Front 2"))

  let set_again = as_object(
    call_tool_data(
      sql,
      env,
      "update_card",
      "{\"uuid\":\"" +
      uuid +
      "\",\"context\":\" new note \",\"tags\":[\"two\"]}",
    ),
  )
  let set_card = as_object(set_again.get("card").unwrap())
  assert_eq(@types.json_get_string(set_card, "context"), Some("new note"))
  let tags = as_array(set_card.get("tags").unwrap())
  assert_eq(tags.length(), 1)
  assert_eq(tags[0], Json::string("two"))

  let missing = call_tool_raw(
    sql, env, "update_card", "{\"uuid\":\"missing\",\"front\":\"x\"}",
  )
  assert_true(is_tool_error(missing))
}

///|
async test "mcp review_card and get_study_stats" {
  let sql = setup_test_db()
  let env = make_test_env("test-mcp-api-key")
  let card = create_test_card(
    sql, env, "{\"front\":\"Hola\",\"back\":\"Hello\",\"tags\":[\"spanish\"],\"flagged\":true}",
  )
  let uuid = @types.json_get_string(card, "uuid").unwrap()
  let reviewed = as_object(
    call_tool_data(
      sql,
      env,
      "review_card",
      "{\"uuid\":\"" + uuid + "\",\"rating\":\"Good\"}",
    ),
  )
  assert_eq(@types.json_get_string(reviewed, "status"), Some("applied"))
  let reviewed_card = as_object(reviewed.get("card").unwrap())
  assert_eq(reviewed_card.get("times_reviewed"), Some(Json::number(1.0)))
  assert_eq(@types.json_get_string(reviewed_card, "last_rating"), Some("Good"))
  assert_eq(reviewed_card.get("scheduled_days"), Some(Json::number(3.0)))

  let stats = as_object(call_tool_data(sql, env, "get_study_stats", "{}"))
  assert_eq(stats.get("total_cards"), Some(Json::number(1.0)))
  assert_eq(stats.get("new_cards"), Some(Json::number(0.0)))
  assert_eq(stats.get("scheduled_cards"), Some(Json::number(1.0)))
  assert_eq(stats.get("reviews_last_30_days"), Some(Json::number(1.0)))
  assert_eq(stats.get("flagged_count"), Some(Json::number(1.0)))
  let tag_list = as_array(stats.get("tags").unwrap())
  assert_eq(tag_list.length(), 1)
  let tag = as_object(tag_list[0])
  assert_eq(@types.json_get_string(tag, "name"), Some("spanish"))
  assert_eq(tag.get("total"), Some(Json::number(1.0)))
  let hardest = as_array(stats.get("hardest_cards").unwrap())
  assert_eq(hardest.length(), 1)
  let flagged = as_array(stats.get("flagged_cards").unwrap())
  assert_eq(flagged.length(), 1)

  let invalid = call_tool_raw(
    sql,
    env,
    "review_card",
    "{\"uuid\":\"" + uuid + "\",\"rating\":\"Bogus\"}",
  )
  assert_true(is_tool_error(invalid))
  assert_true(tool_result_text(invalid).contains("Invalid rating"))
  let missing = call_tool_raw(
    sql, env, "review_card", "{\"uuid\":\"missing\",\"rating\":\"Good\"}",
  )
  assert_true(is_tool_error(missing))
}

///|
async test "mcp delete_card and bulk tools" {
  let sql = setup_test_db()
  let env = make_test_env("test-mcp-api-key")
  let card = create_test_card(sql, env, "{\"front\":\"A\",\"back\":\"a\"}")
  let uuid = @types.json_get_string(card, "uuid").unwrap()
  let deleted = as_object(
    call_tool_data(sql, env, "delete_card", "{\"uuid\":\"" + uuid + "\"}"),
  )
  assert_eq(deleted.get("deleted"), Some(Json::boolean(true)))
  assert_eq(@types.json_get_string(deleted, "uuid"), Some(uuid))
  let again = call_tool_raw(
    sql,
    env,
    "delete_card",
    "{\"uuid\":\"" + uuid + "\"}",
  )
  assert_true(is_tool_error(again))

  let bulk = as_object(
    call_tool_data(
      sql, env, "bulk_create_cards", "{\"cards\":[{\"front\":\"One\",\"back\":\"1\"},{\"front\":\"Two\",\"back\":\"2\",\"tags\":[\"per\"]}],\"shared_tags\":[\"Shared\"]}",
    ),
  )
  assert_eq(bulk.get("created_count"), Some(Json::number(2.0)))
  assert_eq(bulk.get("skipped_count"), Some(Json::number(0.0)))
  let created_cards = as_array(bulk.get("cards").unwrap())
  assert_eq(created_cards.length(), 2)
  let first_tags = as_array(as_object(created_cards[0]).get("tags").unwrap())
  assert_true(first_tags.contains(Json::string("shared")))

  let tags_result = as_object(call_tool_data(sql, env, "list_tags", "{}"))
  assert_eq(tags_result.get("total_tags"), Some(Json::number(2.0)))

  let renamed = as_object(
    call_tool_data(
      sql, env, "rename_tag", "{\"old_name\":\"shared\",\"new_name\":\"merged\"}",
    ),
  )
  assert_eq(renamed.get("affected_cards"), Some(Json::number(2.0)))
  assert_eq(@types.json_get_string(renamed, "to"), Some("merged"))

  let due = as_object(
    call_tool_data(
      sql, env, "get_due_cards", "{\"limit\":5,\"tags\":[\"merged\"]}",
    ),
  )
  assert_eq(due.get("new_total"), Some(Json::number(2.0)))

  let bulk_deleted = as_object(
    call_tool_data(
      sql,
      env,
      "bulk_delete_cards",
      "{\"uuids\":[\"" +
      @types.json_get_string(as_object(created_cards[0]), "uuid").unwrap() +
      "\",\"missing\"]}",
    ),
  )
  assert_eq(bulk_deleted.get("deleted_count"), Some(Json::number(1.0)))
  let missing = as_array(bulk_deleted.get("not_found").unwrap())
  assert_eq(missing.length(), 1)
  assert_eq(missing[0], Json::string("missing"))
}

///|
async test "mcp unauthorized returns 401 with WWW-Authenticate" {
  let sql = setup_test_db()
  let env = make_test_env("test-mcp-api-key")
  let req = make_request(
    "POST",
    "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\"}",
    Map([]),
  )
  let res = handle_mcp_request(req, sql, env)
  assert_eq(test_response_status(res), 401)
  assert_eq(test_response_header(res, "access-control-allow-origin"), "*")
  assert_eq(
    test_response_header(res, "www-authenticate"),
    "Bearer resource_metadata=\"https://example.com/.well-known/oauth-protected-resource\"",
  )
  let body = as_object(parse_json_value(test_response_text(res).wait()))
  assert_eq(body.get("id"), Some(Json::null()))
  let error = as_object(body.get("error").unwrap())
  assert_eq(error.get("code"), Some(Json::number(-32001.0)))
  assert_eq(
    @types.json_get_string(error, "message"),
    Some("Unauthorized. Authenticate via OAuth or Bearer API key."),
  )
}

///|
async test "mcp cors options non-post notifications parse errors and methods" {
  let sql = setup_test_db()
  let env = make_test_env("test-mcp-api-key")

  let options_res = handle_mcp_request(
    make_request("OPTIONS", "", Map([])),
    sql,
    env,
  )
  assert_eq(test_response_status(options_res), 204)
  assert_eq(
    test_response_header(options_res, "access-control-allow-origin"),
    "*",
  )
  assert_eq(
    test_response_header(options_res, "access-control-allow-headers"),
    "Content-Type, Authorization, X-API-Key, Mcp-Session-Id, Accept, MCP-Protocol-Version",
  )

  let get_res = handle_mcp_request(
    make_request("GET", "", authenticated_headers()),
    sql,
    env,
  )
  assert_eq(test_response_status(get_res), 405)
  assert_eq(test_response_header(get_res, "access-control-allow-origin"), "*")

  let notify_res = handle_mcp_request(
    authenticated_post(
      "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}",
    ),
    sql,
    env,
  )
  assert_eq(test_response_status(notify_res), 202)
  assert_eq(test_response_text(notify_res).wait(), "")
  assert_eq(
    test_response_header(notify_res, "access-control-allow-origin"),
    "*",
  )

  let parse_res = handle_mcp_request(authenticated_post("not-json"), sql, env)
  assert_eq(test_response_status(parse_res), 400)
  let parse_body = as_object(
    parse_json_value(test_response_text(parse_res).wait()),
  )
  let parse_error = as_object(parse_body.get("error").unwrap())
  assert_eq(parse_error.get("code"), Some(Json::number(-32700.0)))

  let unknown_res = handle_mcp_request(
    authenticated_post(
      "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"does/not/exist\"}",
    ),
    sql,
    env,
  )
  assert_eq(test_response_status(unknown_res), 200)
  let unknown_body = as_object(
    parse_json_value(test_response_text(unknown_res).wait()),
  )
  let unknown_error = as_object(unknown_body.get("error").unwrap())
  assert_eq(unknown_error.get("code"), Some(Json::number(-32601.0)))

  let ping_res = handle_mcp_request(
    authenticated_post("{\"jsonrpc\":\"2.0\",\"id\":8,\"method\":\"ping\"}"),
    sql,
    env,
  )
  assert_eq(test_response_status(ping_res), 200)
  let ping_body = as_object(
    parse_json_value(test_response_text(ping_res).wait()),
  )
  assert_eq(ping_body.get("result"), Some(Json::object(Map([]))))

  let batch_res = handle_mcp_request(
    authenticated_post(
      "[{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"},{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"},{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"ping\"}]",
    ),
    sql,
    env,
  )
  assert_eq(test_response_status(batch_res), 200)
  let batch_body = parse_json_value(test_response_text(batch_res).wait())
  let batch_items = as_array(batch_body)
  assert_eq(batch_items.length(), 2)
}
