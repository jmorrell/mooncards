///|
const PRIMARY_MODEL : String = "@cf/qwen/qwen3.8-27b"

///|
const FALLBACK_MODEL : String = "@cf/meta/llama-3.3-70b-instruct-fp8-fast"

///|
const MAX_TURNS : Int32 = 6

///|
const MAX_TOKENS : Int32 = 1536

///|
const WEB_SEARCH_UNAVAILABLE : String = "Web search is unavailable. Tell the learner you could not verify this online."

///|
#derive(Eq, Debug)
struct ChatActionEntry {
  action_type : String
  uuid : String
  summary : String
  card : @types.CardRecord?
}

///|
fn slice_text(s : String, max_len : Int32) -> String {
  if s.length() > max_len {
    s[:max_len].to_owned()
  } else {
    s
  }
}

///|
fn strings_to_json(values : Array[String]) -> Json {
  let out : Array[Json] = []
  for value in values {
    out.push(Json::string(value))
  }
  Json::array(out)
}

///|
fn card_details_json(card : @types.CardRecord) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("uuid", Json::string(card.uuid))
  m.set("front", Json::string(card.front))
  m.set("back", Json::string(card.back))
  m.set("tags", strings_to_json(card.tags))
  m.set(
    "context",
    match card.context {
      Some(context) => Json::string(context)
      None => Json::null()
    },
  )
  m.set("flagged", Json::boolean(card.flagged))
  Json::object(m)
}

///|
fn action_to_json(action : ChatActionEntry) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("type", Json::string(action.action_type))
  m.set("uuid", Json::string(action.uuid))
  m.set("card_uuid", Json::string(action.uuid))
  m.set("summary", Json::string(action.summary))
  match action.card {
    Some(card) => m.set("card", card_details_json(card))
    None => ()
  }
  Json::object(m)
}

///|
fn schema_string(description : String) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("type", Json::string("string"))
  m.set("description", Json::string(description))
  Json::object(m)
}

///|
fn schema_integer(description : String) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("type", Json::string("integer"))
  m.set("description", Json::string(description))
  Json::object(m)
}

///|
fn schema_boolean(description : String) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("type", Json::string("boolean"))
  m.set("description", Json::string(description))
  Json::object(m)
}

///|
fn schema_string_array(description : String) -> Json {
  let items : Map[String, Json] = Map([])
  items.set("type", Json::string("string"))
  let m : Map[String, Json] = Map([])
  m.set("type", Json::string("array"))
  m.set("items", Json::object(items))
  m.set("description", Json::string(description))
  Json::object(m)
}

///|
fn make_parameters(
  properties : Map[String, Json],
  required : Array[String],
) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("type", Json::string("object"))
  m.set("properties", Json::object(properties))
  if required.length() > 0 {
    m.set("required", strings_to_json(required))
  }
  m.set("additionalProperties", Json::boolean(false))
  Json::object(m)
}

///|
fn make_tool_def(
  name : String,
  description : String,
  parameters : Json,
) -> Json {
  let fn_map : Map[String, Json] = Map([])
  fn_map.set("name", Json::string(name))
  fn_map.set("description", Json::string(description))
  fn_map.set("parameters", parameters)
  let m : Map[String, Json] = Map([])
  m.set("type", Json::string("function"))
  m.set("function", Json::object(fn_map))
  Json::object(m)
}

///|
fn tool_definitions_json() -> Json {
  let web_props : Map[String, Json] = Map([])
  web_props.set("query", schema_string("Public search terms only"))
  web_props.set("limit", schema_integer("Number of results, up to six"))
  let web_search = make_tool_def(
    "web_search",
    "Find reliable evidence for factual or language usage questions.",
    make_parameters(web_props, ["query"]),
  )

  let search_props : Map[String, Json] = Map([])
  search_props.set("search", schema_string("Keywords or #tag"))
  search_props.set("tags", schema_string_array("Card tags"))
  let search_cards = make_tool_def(
    "search_cards",
    "Find up to ten related cards in the learner’s deck.",
    make_parameters(search_props, []),
  )

  let create_props : Map[String, Json] = Map([])
  create_props.set("front", schema_string("Prompt in Markdown"))
  create_props.set("back", schema_string("Concise answer in Markdown"))
  create_props.set("tags", schema_string_array("Card tags"))
  create_props.set(
    "context",
    schema_string(
      "Include the usage scenario, region, grammar or reason for creating this card.",
    ),
  )
  let create_card = make_tool_def(
    "create_card",
    "Add a requested flashcard with useful creation context.",
    make_parameters(create_props, ["front", "back"]),
  )

  let update_props : Map[String, Json] = Map([])
  update_props.set("uuid", schema_string("Exact UUID of an existing card"))
  update_props.set("front", schema_string("Prompt in Markdown"))
  update_props.set("back", schema_string("Concise answer in Markdown"))
  update_props.set("tags", schema_string_array("Card tags"))
  update_props.set("context", schema_string("Creation context or usage notes"))
  update_props.set("flagged", schema_boolean("Flag for review"))
  let update_card = make_tool_def(
    "update_card",
    "Edit only requested fields. Preserve other fields and review history.",
    make_parameters(update_props, ["uuid"]),
  )

  let delete_props : Map[String, Json] = Map([])
  delete_props.set("uuid", schema_string("Exact UUID of an existing card"))
  let delete_card = make_tool_def(
    "delete_card",
    "Remove a card only at the learner’s explicit request.",
    make_parameters(delete_props, ["uuid"]),
  )

  Json::array([web_search, search_cards, create_card, update_card, delete_card])
}

///|
fn build_chat_input_json(
  system : String,
  transcript : Array[Json],
  final_turn : Bool,
  primary : Bool,
) -> String {
  let sys_map : Map[String, Json] = Map([])
  sys_map.set("role", Json::string("system"))
  sys_map.set("content", Json::string(system))
  let messages : Array[Json] = [Json::object(sys_map)]
  for message in transcript {
    messages.push(message)
  }
  let input : Map[String, Json] = Map([])
  input.set("messages", Json::array(messages))
  input.set("max_tokens", Json::number(MAX_TOKENS.to_double()))
  input.set("temperature", Json::number(0.3))
  if !final_turn {
    input.set("tools", tool_definitions_json())
  }
  if primary {
    let kwargs : Map[String, Json] = Map([])
    kwargs.set("enable_thinking", Json::boolean(false))
    input.set("chat_template_kwargs", Json::object(kwargs))
  }
  Json::object(input).stringify()
}

///|
fn parse_tool_arguments(
  call : @worker_logic.ParsedToolCall,
) -> Result[Map[String, Json], String] {
  let parsed = @json.parse(call.arguments_json) catch {
    _ => return Err("Tool call arguments must be a JSON object.")
  }
  match parsed {
    Object(map) => Ok(map)
    _ => Err("Tool call arguments must be a JSON object.")
  }
}

///|
async fn perform_web_search(
  env : @worker_runtime.EnvHandle,
  query : String,
  limit : Int32,
  sources : Array[@types.ChatSource],
  source_index : Map[String, Int32],
) -> String {
  match @worker_runtime.ai_websearch_json(env, "default", query, limit) {
    Ok(raw_json) => {
      let (text, found) = @worker_logic.format_web_search_results(
        raw_json, limit,
      )
      for source in found {
        match source_index.get(source.url) {
          Some(index) => sources[index] = source
          None => {
            source_index.set(source.url, sources.length())
            sources.push(source)
          }
        }
      }
      text
    }
    Err(_) => WEB_SEARCH_UNAVAILABLE
  }
}

///|
async fn run_tool_inner(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  user_id : Int32,
  call : @worker_logic.ParsedToolCall,
  actions : Array[ChatActionEntry],
  sources : Array[@types.ChatSource],
  source_index : Map[String, Int32],
  current_front : String?,
) -> Result[String, String] {
  let args = match parse_tool_arguments(call) {
    Ok(map) => map
    Err(e) => return Err(e)
  }
  if call.name == "web_search" {
    let query = match args.get("query") {
      Some(String(s)) => s.trim().to_owned()
      _ => ""
    }
    if query.length() == 0 {
      return Ok("Query is required.")
    }
    let requested = match args.get("limit") {
      Some(Number(v, ..)) => @math.floor(v).to_int()
      _ => 4
    }
    let limit = if requested < 1 {
      1
    } else if requested > 6 {
      6
    } else {
      requested
    }
    let text = perform_web_search(env, query, limit, sources, source_index)
    return Ok(text)
  }
  if call.name == "search_cards" {
    let search_value = match args.get("search") {
      Some(String(s)) => Some(s)
      _ => None
    }
    let tags : Array[String] = match args.get("tags") {
      Some(Array(items)) => {
        let out : Array[String] = []
        for item in items {
          match item {
            String(s) => out.push(s)
            _ => ()
          }
        }
        out
      }
      _ => []
    }
    let listed = @worker_db.list_cards(
      sql,
      user_id,
      search=search_value,
      tags~,
      per_page=10,
    )
    let cards_json : Array[Json] = []
    for card in listed.cards {
      cards_json.push(card_details_json(card))
    }
    return Ok(Json::array(cards_json).stringify())
  }
  if call.name == "create_card" {
    let parsed = match
      @worker_logic.parse_card_create_json(Json::object(args)) {
      Ok(value) => value
      Err(e) => return Err(e)
    }
    let mut existing_uuid : String? = None
    for action in actions {
      if action.action_type == "create_card" {
        match action.card {
          Some(card) =>
            if card.front == parsed.front && card.back == parsed.back {
              existing_uuid = Some(action.uuid)
            }
          None => ()
        }
      }
    }
    match existing_uuid {
      Some(uuid) =>
        return Ok("Already created card \{uuid}. Do not create it again.")
      None => ()
    }
    let cleaned_context = match parsed.context {
      @types.Set(value) => @types.normalize_context(Some(value))
      _ => None
    }
    let context = match cleaned_context {
      Some(value) => value
      None =>
        match current_front {
          Some(front) =>
            "Follow-up while studying “\{slice_text(front, 200)}”."
          None => "Practice for \{slice_text(parsed.front, 200)}."
        }
    }
    let created = match
      @worker_db.create_card(sql, user_id, {
        uuid: None,
        front: parsed.front,
        back: parsed.back,
        context: @types.Set(context),
        tags: parsed.tags,
        flagged: parsed.flagged,
      }) {
      Some(card) => card
      None => return Err("Failed to create card")
    }
    actions.push({
      action_type: "create_card",
      uuid: created.uuid,
      summary: "Created “\{slice_text(created.front, 60)}”",
      card: Some(created),
    })
    return Ok(card_details_json(created).stringify())
  }
  if call.name == "update_card" {
    let uuid = match args.get("uuid") {
      Some(String(s)) => s.trim().to_owned()
      _ => ""
    }
    if uuid.length() == 0 {
      return Err("uuid is required.")
    }
    let has_patch_field = args.contains("front") ||
      args.contains("back") ||
      args.contains("tags") ||
      args.contains("context") ||
      args.contains("flagged")
    if !has_patch_field {
      return Err("At least one field to update is required.")
    }
    let parsed = match @worker_logic.parse_card_patch_json(Json::object(args)) {
      Ok(value) => value
      Err(e) => return Err(e)
    }
    let updated = match
      @worker_db.update_card(sql, user_id, uuid, {
        uuid: None,
        front: parsed.front,
        back: parsed.back,
        context: parsed.context,
        tags: parsed.tags,
        flagged: parsed.flagged,
      }) {
      Some(card) => card
      None => return Ok("Card not found. It may need to sync first.")
    }
    actions.push({
      action_type: "update_card",
      uuid,
      summary: "Updated “\{slice_text(updated.front, 60)}”",
      card: Some(updated),
    })
    return Ok(card_details_json(updated).stringify())
  }
  if call.name == "delete_card" {
    let uuid = match args.get("uuid") {
      Some(String(s)) => s.trim().to_owned()
      _ => ""
    }
    if uuid.length() == 0 {
      return Err("uuid is required.")
    }
    let deleted = @worker_db.delete_card(sql, user_id, uuid)
    if !deleted {
      return Ok("Card not found. Nothing was deleted.")
    }
    actions.push({
      action_type: "delete_card",
      uuid,
      summary: "Deleted card",
      card: None,
    })
    return Ok("Card deleted.")
  }
  Ok("Unknown tool: \{call.name}")
}

///|
async fn run_chat_tool(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  user_id : Int32,
  call : @worker_logic.ParsedToolCall,
  actions : Array[ChatActionEntry],
  sources : Array[@types.ChatSource],
  source_index : Map[String, Int32],
  current_front : String?,
) -> String {
  match
    run_tool_inner(
      sql, env, user_id, call, actions, sources, source_index, current_front,
    ) {
    Ok(result) => result
    Err(message) => message
  }
}

///|
pub async fn run_card_chat(
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
  user_id : Int32,
  request : @types.ChatRequest,
) -> Result[Json, String] {
  let mut current_front : String? = None
  let mut resolved_card_json : Json? = None
  match request.card_uuid {
    Some(uuid) =>
      if uuid.length() > 0 {
        match @worker_db.get_card_by_uuid(sql, user_id, uuid) {
          Some(found) => {
            current_front = Some(found.card.front)
            resolved_card_json = Some(card_details_json(found.card))
          }
          None => ()
        }
      }
    None => ()
  }
  match resolved_card_json {
    None =>
      match request.card_snapshot {
        Some(snapshot) => {
          current_front = Some(snapshot.front)
          let m : Map[String, Json] = Map([])
          match request.card_uuid {
            Some(uuid) => m.set("uuid", Json::string(uuid))
            None => ()
          }
          m.set("front", Json::string(snapshot.front))
          m.set("back", Json::string(snapshot.back))
          m.set("tags", strings_to_json(snapshot.tags))
          m.set(
            "context",
            match snapshot.context {
              Some(context) => Json::string(context)
              None => Json::null()
            },
          )
          resolved_card_json = Some(Json::object(m))
        }
        None => ()
      }
    Some(_) => ()
  }
  let card_json = match resolved_card_json {
    Some(value) => value
    None => Json::null()
  }
  let system_prompt = @worker_logic.build_chat_system_prompt(
    card_json.stringify(),
  )

  let actions : Array[ChatActionEntry] = []
  let sources : Array[@types.ChatSource] = []
  let source_index : Map[String, Int32] = Map([])

  let transcript : Array[Json] = []
  for message in request.messages {
    let m : Map[String, Json] = Map([])
    m.set("role", Json::string(message.role.to_wire()))
    m.set("content", Json::string(message.content))
    transcript.push(Json::object(m))
  }

  let mut reply = ""
  let mut use_fallback = false

  for turn = 1; turn <= MAX_TURNS; turn = turn + 1 {
    let final_turn = turn >= MAX_TURNS
    let system = system_prompt +
      (if final_turn {
        "\nAnswer now using the results so far. No more tools."
      } else {
        ""
      })
    let prefix = "call_\{turn}_"
    let mut completion : @worker_logic.ParsedAiCompletion? = None
    if !use_fallback {
      let payload = build_chat_input_json(system, transcript, final_turn, true)
      match @worker_runtime.ai_run_json(env, PRIMARY_MODEL, payload) {
        Ok(raw) =>
          match @worker_logic.parse_workers_ai_response(raw, prefix) {
            Ok(parsed) => completion = Some(parsed)
            Err(_) => use_fallback = true
          }
        Err(_) => use_fallback = true
      }
    }
    match completion {
      None => {
        let payload = build_chat_input_json(
          system, transcript, final_turn, false,
        )
        match @worker_runtime.ai_run_json(env, FALLBACK_MODEL, payload) {
          Ok(raw) =>
            match @worker_logic.parse_workers_ai_response(raw, prefix) {
              Ok(parsed) => {
                completion = Some(parsed)
                use_fallback = true
              }
              Err(_) => ()
            }
          Err(_) => ()
        }
      }
      Some(_) => ()
    }
    match completion {
      None => break
      Some(comp) => {
        if final_turn && comp.calls.length() > 0 {
          reply = "I reached the tool limit. Please narrow your question."
          break
        }
        if comp.calls.length() == 0 {
          reply = comp.text
          break
        }
        let calls_json : Array[Json] = []
        for call in comp.calls {
          let fn_map : Map[String, Json] = Map([])
          fn_map.set("name", Json::string(call.name))
          fn_map.set("arguments", Json::string(call.arguments_json))
          let call_map : Map[String, Json] = Map([])
          call_map.set("id", Json::string(call.id))
          call_map.set("type", Json::string("function"))
          call_map.set("function", Json::object(fn_map))
          calls_json.push(Json::object(call_map))
        }
        let assistant_map : Map[String, Json] = Map([])
        assistant_map.set("role", Json::string("assistant"))
        assistant_map.set("content", Json::string(comp.text))
        assistant_map.set("tool_calls", Json::array(calls_json))
        transcript.push(Json::object(assistant_map))
        for call in comp.calls {
          let result = run_chat_tool(
            sql, env, user_id, call, actions, sources, source_index, current_front,
          )
          let tool_map : Map[String, Json] = Map([])
          tool_map.set("role", Json::string("tool"))
          tool_map.set("tool_call_id", Json::string(call.id))
          tool_map.set("name", Json::string(call.name))
          tool_map.set("content", Json::string(result))
          transcript.push(Json::object(tool_map))
        }
      }
    }
  }

  if reply.length() == 0 && actions.length() == 0 {
    return Err("No assistant response")
  }
  let final_reply = if reply.length() > 0 {
    reply
  } else {
    "The changes below were saved, but I couldn’t finish my reply."
  }
  let sources_json : Array[Json] = []
  for source in sources {
    let sm : Map[String, Json] = Map([])
    sm.set("title", Json::string(source.title))
    sm.set("url", Json::string(source.url))
    sources_json.push(Json::object(sm))
  }
  let actions_json : Array[Json] = []
  for action in actions {
    actions_json.push(action_to_json(action))
  }
  let out : Map[String, Json] = Map([])
  out.set("reply", Json::string(final_reply))
  out.set("sources", Json::array(sources_json))
  out.set("actions", Json::array(actions_json))
  out.set("mutated", Json::boolean(actions.length() > 0))
  Ok(Json::object(out))
}
