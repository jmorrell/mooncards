///|
pub fn mcp_cors_headers() -> Array[(String, String)] {
  [
    ("Access-Control-Allow-Origin", "*"),
    ("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS"),
    (
      "Access-Control-Allow-Headers", "Content-Type, Authorization, X-API-Key, Mcp-Session-Id, Accept, MCP-Protocol-Version",
    ),
    ("Access-Control-Expose-Headers", "Mcp-Session-Id, WWW-Authenticate"),
  ]
}

///|
fn json_obj(pairs : Array[(String, Json)]) -> Json {
  let m : Map[String, Json] = Map([])
  for pair in pairs {
    let (key, value) = pair
    m.set(key, value)
  }
  Json::object(m)
}

///|
fn json_string_array(items : Array[String]) -> Json {
  Json::array(items.map(fn(item) { Json::string(item) }))
}

///|
fn json_int(n : Int32) -> Json {
  Json::number(n.to_double())
}

///|
fn rpc_result(id : Json, result : Json) -> Json {
  json_obj([("jsonrpc", Json::string("2.0")), ("id", id), ("result", result)])
}

///|
fn rpc_error(id : Json, code : Int32, message : String) -> Json {
  json_obj([
    ("jsonrpc", Json::string("2.0")),
    (
      "error",
      json_obj([
        ("code", Json::number(code.to_double())),
        ("message", Json::string(message)),
      ]),
    ),
    ("id", id),
  ])
}

///|
fn tool_text(data : Json) -> Json {
  json_obj([
    (
      "content",
      Json::array([
        json_obj([
          ("type", Json::string("text")),
          ("text", Json::string(data.stringify())),
        ]),
      ]),
    ),
  ])
}

///|
fn tool_error(message : String) -> Json {
  json_obj([
    ("isError", Json::boolean(true)),
    (
      "content",
      Json::array([
        json_obj([
          ("type", Json::string("text")),
          ("text", Json::string(message)),
        ]),
      ]),
    ),
  ])
}

///|
fn schema_string(description : String) -> Json {
  json_obj([
    ("type", Json::string("string")),
    ("description", Json::string(description)),
  ])
}

///|
fn schema_nonempty_string(description : String) -> Json {
  json_obj([
    ("type", Json::string("string")),
    ("minLength", Json::number(1.0)),
    ("description", Json::string(description)),
  ])
}

///|
fn schema_nullable_string(description : String) -> Json {
  json_obj([
    ("type", Json::array([Json::string("string"), Json::string("null")])),
    ("description", Json::string(description)),
  ])
}

///|
fn schema_boolean(description : String) -> Json {
  json_obj([
    ("type", Json::string("boolean")),
    ("description", Json::string(description)),
  ])
}

///|
fn schema_integer(
  description : String,
  minimum : Int32,
  maximum : Int32,
) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("type", Json::string("integer"))
  m.set("description", Json::string(description))
  if minimum > 0 {
    m.set("minimum", Json::number(minimum.to_double()))
  }
  if maximum > 0 {
    m.set("maximum", Json::number(maximum.to_double()))
  }
  Json::object(m)
}

///|
fn schema_enum(description : String, values : Array[String]) -> Json {
  json_obj([
    ("type", Json::string("string")),
    ("enum", json_string_array(values)),
    ("description", Json::string(description)),
  ])
}

///|
fn schema_string_array(description : String) -> Json {
  json_obj([
    ("type", Json::string("array")),
    ("items", json_obj([("type", Json::string("string"))])),
    ("description", Json::string(description)),
  ])
}

///|
fn schema_bounded_string_array(
  description : String,
  min_items : Int32,
  max_items : Int32,
) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("type", Json::string("array"))
  m.set(
    "items",
    json_obj([
      ("type", Json::string("string")),
      ("minLength", Json::number(1.0)),
    ]),
  )
  if min_items > 0 {
    m.set("minItems", Json::number(min_items.to_double()))
  }
  if max_items > 0 {
    m.set("maxItems", Json::number(max_items.to_double()))
  }
  m.set("description", Json::string(description))
  Json::object(m)
}

///|
fn schema_tool(
  name : String,
  description : String,
  properties : Array[(String, Json)],
  required : Array[String],
) -> Json {
  let props : Map[String, Json] = Map([])
  for pair in properties {
    let (key, value) = pair
    props.set(key, value)
  }
  let schema : Map[String, Json] = Map([])
  schema.set("type", Json::string("object"))
  schema.set("properties", Json::object(props))
  if required.length() > 0 {
    schema.set("required", json_string_array(required))
  }
  json_obj([
    ("name", Json::string(name)),
    ("description", Json::string(description)),
    ("inputSchema", Json::object(schema)),
  ])
}

///|
const CARD_CONTEXT_DESCRIPTION : String = "Include helpful creation context for each card whenever possible. Note dialect or region, grammar, a usage scenario, or why the learner wanted this card. Omit on update to preserve notes, or pass null to clear them."

///|
fn bulk_card_item_schema() -> Json {
  json_obj([
    ("type", Json::string("object")),
    (
      "properties",
      json_obj([
        ("front", schema_nonempty_string("Front/prompt text")),
        ("back", schema_nonempty_string("Back/answer text")),
        ("context", schema_nullable_string(CARD_CONTEXT_DESCRIPTION)),
        ("tags", schema_string_array("Per-card tags")),
        ("flagged", schema_boolean("Whether to mark the card as flagged")),
      ]),
    ),
    ("required", json_string_array(["front", "back"])),
  ])
}

///|
fn tools_json() -> Json {
  let tools : Array[Json] = []
  tools.push(
    schema_tool(
      "list_cards",
      "List and search flashcards. Supports free-text search, #tag tokens, is:flagged, is:due, is:new, OR tag lists, and pagination.",
      [
        (
          "search",
          schema_string(
            "Search query (supports keywords, #tag, is:flagged, is:due, is:new)",
          ),
        ),
        (
          "tags",
          schema_string_array("Filter to cards matching ANY of these tags"),
        ),
        ("flagged", schema_boolean("Filter by flagged state")),
        (
          "status",
          schema_enum("Filter by FSRS scheduling bucket", [
            "all", "due", "new", "scheduled",
          ]),
        ),
        ("page", schema_integer("Page number (default 1)", 1, 0)),
        ("per_page", schema_integer("Items per page (default 50)", 1, 200)),
      ],
      [],
    ),
  )
  tools.push(
    schema_tool(
      "get_card",
      "Fetch a single flashcard by UUID, including its FSRS scheduling state and recent review history.",
      [("uuid", schema_nonempty_string("The card UUID"))],
      ["uuid"],
    ),
  )
  tools.push(
    schema_tool(
      "create_card",
      "Create a single flashcard. Front and back support Markdown (bold, italics, bullet lists, tables, etc.). Keep answers concise when possible so multiple-choice mode works cleanly.",
      [
        ("context", schema_nullable_string(CARD_CONTEXT_DESCRIPTION)),
        (
          "front",
          schema_nonempty_string(
            "Prompt / front side of the card (Markdown supported)",
          ),
        ),
        (
          "back",
          schema_nonempty_string(
            "Answer / back side of the card (Markdown supported)",
          ),
        ),
        (
          "tags",
          schema_string_array(
            "Tags/deck labels for organizing cards, e.g. [\"spanish\", \"food\", \"mexico\"]",
          ),
        ),
        ("flagged", schema_boolean("Whether to mark the card as flagged")),
      ],
      ["front", "back"],
    ),
  )
  let bulk_cards_schema = json_obj([
    ("type", Json::string("array")),
    ("items", bulk_card_item_schema()),
    ("minItems", Json::number(1.0)),
    ("maxItems", Json::number(100.0)),
    ("description", Json::string("Array of cards to create")),
  ])
  let skip_duplicates_schema = json_obj([
    ("type", Json::string("boolean")),
    ("default", Json::boolean(true)),
    (
      "description",
      Json::string(
        "Skip cards whose front text already exists (case-insensitive). Defaults to true.",
      ),
    ),
  ])
  tools.push(
    schema_tool(
      "bulk_create_cards",
      "Create up to 100 flashcards in one call. Ideal for generating a themed vocabulary deck (e.g., ordering street food in Mexico, airport phrases, colloquial slang). Automatically skips exact front-text duplicates by default.",
      [
        ("cards", bulk_cards_schema),
        (
          "shared_tags",
          schema_string_array(
            "Tags applied to every card in this batch (merged with per-card tags)",
          ),
        ),
        ("skip_duplicates", skip_duplicates_schema),
      ],
      ["cards"],
    ),
  )
  tools.push(
    schema_tool(
      "update_card",
      "Update an existing flashcard by UUID. Only provided fields are changed; FSRS review history is preserved.",
      [
        ("uuid", schema_nonempty_string("The UUID of the card to update")),
        ("context", schema_nullable_string(CARD_CONTEXT_DESCRIPTION)),
        ("front", schema_nonempty_string("New front content")),
        ("back", schema_nonempty_string("New back content")),
        ("tags", schema_string_array("Replacement list of tags for this card")),
        ("flagged", schema_boolean("Set or clear the flagged marker")),
      ],
      ["uuid"],
    ),
  )
  tools.push(
    schema_tool(
      "delete_card",
      "Delete a flashcard by UUID.",
      [("uuid", schema_nonempty_string("The UUID of the card to delete"))],
      ["uuid"],
    ),
  )
  tools.push(
    schema_tool(
      "bulk_delete_cards",
      "Delete multiple flashcards by UUID.",
      [
        (
          "uuids",
          schema_bounded_string_array("UUIDs of cards to delete", 1, 100),
        ),
      ],
      ["uuids"],
    ),
  )
  tools.push(
    schema_tool(
      "list_tags",
      "List all tags currently attached to active cards, along with total, due, and new card counts for each tag.",
      [],
      [],
    ),
  )
  tools.push(
    schema_tool(
      "rename_tag",
      "Rename or merge a tag across all cards that carry it.",
      [
        ("old_name", schema_nonempty_string("Current tag name")),
        (
          "new_name",
          schema_nonempty_string("New tag name (merges if it already exists)"),
        ),
      ],
      ["old_name", "new_name"],
    ),
  )
  tools.push(
    schema_tool(
      "get_study_stats",
      "Get a full overview of study progress: total/due/new/flagged counts, per-tag breakdown, 30-day review activity, hardest cards (highest lapses/difficulty), and flagged cards.",
      [],
      [],
    ),
  )
  tools.push(
    schema_tool(
      "get_due_cards",
      "Get cards currently due for review (overdue first, followed by new cards), optionally filtered by tags.",
      [
        (
          "limit",
          schema_integer("Maximum cards to return (default 20)", 1, 100),
        ),
        ("tags", schema_string_array("Optional tags filter (OR semantics)")),
        (
          "include_new",
          schema_boolean("Include never-reviewed cards (default true)"),
        ),
      ],
      [],
    ),
  )
  tools.push(
    schema_tool(
      "review_card",
      "Grade a card using FSRS (Again, Hard, Good, Easy) and reschedule its next due date.",
      [
        ("uuid", schema_nonempty_string("Card UUID")),
        (
          "rating",
          schema_enum("FSRS recall rating", ["Again", "Hard", "Good", "Easy"]),
        ),
        (
          "mode",
          schema_enum("Review mode (default flashcard)", ["flashcard", "choice"]),
        ),
      ],
      ["uuid", "rating"],
    ),
  )
  Json::array(tools)
}

///|
fn parse_string_array_field(
  value : Json,
  label : String,
) -> Result[Array[String], String] {
  match value {
    Array(items) => {
      let out : Array[String] = []
      for item in items {
        match item {
          String(s) => out.push(s)
          _ => return Err("Invalid \{label}.")
        }
      }
      Ok(out)
    }
    _ => Err("Invalid \{label}.")
  }
}

///|
fn optional_string_field(
  obj : Map[String, Json],
  key : String,
  label : String,
) -> Result[String?, String] {
  match obj.get(key) {
    None => Ok(None)
    Some(String(s)) => Ok(Some(s))
    Some(_) => Err("Invalid \{label}.")
  }
}

///|
fn optional_bool_field(
  obj : Map[String, Json],
  key : String,
  label : String,
) -> Result[Bool?, String] {
  match obj.get(key) {
    None => Ok(None)
    Some(True) => Ok(Some(true))
    Some(False) => Ok(Some(false))
    Some(_) => Err("Invalid \{label}.")
  }
}

///|
fn optional_string_array_field(
  obj : Map[String, Json],
  key : String,
  label : String,
) -> Result[Array[String]?, String] {
  match obj.get(key) {
    None => Ok(None)
    Some(value) =>
      match parse_string_array_field(value, label) {
        Ok(arr) => Ok(Some(arr))
        Err(e) => Err(e)
      }
  }
}

///|
fn optional_int_field(
  obj : Map[String, Json],
  key : String,
  label : String,
  minimum : Int32,
  maximum : Int32,
) -> Result[Int32?, String] {
  match obj.get(key) {
    None => Ok(None)
    Some(Number(n, ..)) => {
      let value = n.to_int()
      if n != value.to_double() || value < minimum || value > maximum {
        Err("Invalid \{label}.")
      } else {
        Ok(Some(value))
      }
    }
    Some(_) => Err("Invalid \{label}.")
  }
}

///|
fn required_nonempty_string(
  obj : Map[String, Json],
  key : String,
  label : String,
) -> Result[String, String] {
  match obj.get(key) {
    Some(String(s)) =>
      if s.length() == 0 {
        Err("Invalid \{label}.")
      } else {
        Ok(s)
      }
    _ => Err("Invalid \{label}.")
  }
}

///|
fn handle_list_cards(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  args : Map[String, Json],
) -> Json {
  let search = match optional_string_field(args, "search", "search query") {
    Ok(v) => v
    Err(e) => return tool_error(e)
  }
  let tags = match optional_string_array_field(args, "tags", "tags") {
    Ok(v) => v.unwrap_or([])
    Err(e) => return tool_error(e)
  }
  let flagged = match optional_bool_field(args, "flagged", "flagged") {
    Ok(v) => v
    Err(e) => return tool_error(e)
  }
  let status = match optional_string_field(args, "status", "status") {
    Ok(v) =>
      match v {
        None => "all"
        Some(s) =>
          if s == "all" || s == "due" || s == "new" || s == "scheduled" {
            s
          } else {
            return tool_error("Invalid status.")
          }
      }
    Err(e) => return tool_error(e)
  }
  let page = match optional_int_field(args, "page", "page", 1, 2_147_483_647) {
    Ok(v) => v.unwrap_or(1)
    Err(e) => return tool_error(e)
  }
  let per_page = match
    optional_int_field(args, "per_page", "per_page", 1, 200) {
    Ok(v) => v.unwrap_or(50)
    Err(e) => return tool_error(e)
  }
  let result = @worker_db.list_cards(
    sql,
    user_id,
    search~,
    tags~,
    flagged~,
    status~,
    page~,
    per_page~,
  )
  tool_text(result.to_wire_json())
}

///|
fn handle_get_card(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  args : Map[String, Json],
) -> Json {
  let uuid = match required_nonempty_string(args, "uuid", "uuid") {
    Ok(v) => v
    Err(e) => return tool_error(e)
  }
  match @worker_db.get_card_by_uuid(sql, user_id, uuid) {
    None => tool_error("Card not found: \{uuid}")
    Some(found) => {
      let reviews = @worker_db.get_card_reviews(
        sql,
        user_id,
        found.id,
        limit=15,
      )
      tool_text(
        json_obj([
          ("card", found.card.to_wire_json()),
          (
            "recent_reviews",
            Json::array(reviews.map(fn(review) { review.to_wire_json() })),
          ),
        ]),
      )
    }
  }
}

///|
fn handle_create_card(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  args : Map[String, Json],
) -> Json {
  match @worker_logic.parse_card_create_json(Json::object(args)) {
    Err(message) => tool_error(message)
    Ok(input) =>
      match @worker_db.create_card(sql, user_id, input) {
        Some(card) => tool_text(json_obj([("card", card.to_wire_json())]))
        None => tool_error("Failed to create card")
      }
  }
}

///|
fn handle_bulk_create_cards(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  args : Map[String, Json],
) -> Json {
  let cards = match args.get("cards") {
    Some(Array(items)) =>
      if items.length() < 1 || items.length() > 100 {
        return tool_error("Invalid cards. Provide between 1 and 100 cards.")
      } else {
        items
      }
    _ => return tool_error("Invalid cards. Provide between 1 and 100 cards.")
  }
  let shared_tags = match
    optional_string_array_field(args, "shared_tags", "shared_tags") {
    Ok(v) => @types.normalize_tags(v.unwrap_or([]))
    Err(e) => return tool_error(e)
  }
  let skip_duplicates = match
    optional_bool_field(args, "skip_duplicates", "skip_duplicates") {
    Ok(v) => v.unwrap_or(true)
    Err(e) => return tool_error(e)
  }
  let inputs : Array[@worker_logic.ValidatedCardCreate] = []
  for item in cards {
    match @worker_logic.parse_card_create_json(item) {
      Err(message) => return tool_error(message)
      Ok(parsed) => {
        let combined : Array[String] = []
        for tag in shared_tags {
          combined.push(tag)
        }
        for tag in parsed.tags {
          combined.push(tag)
        }
        let tags = @types.normalize_tags(combined)
        inputs.push({
          uuid: None,
          front: parsed.front,
          back: parsed.back,
          context: parsed.context,
          tags,
          flagged: parsed.flagged,
        })
      }
    }
  }
  let result = @worker_db.bulk_create_cards(
    sql,
    user_id,
    inputs,
    skip_duplicates~,
  )
  tool_text(
    json_obj([
      ("created_count", Json::number(result.created.length().to_double())),
      ("skipped_count", Json::number(result.skipped.to_double())),
      (
        "cards",
        Json::array(result.created.map(fn(card) { card.to_wire_json() })),
      ),
    ]),
  )
}

///|
fn handle_update_card(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  args : Map[String, Json],
) -> Json {
  let uuid = match required_nonempty_string(args, "uuid", "uuid") {
    Ok(v) => v
    Err(e) => return tool_error(e)
  }
  let patch = match @worker_logic.parse_card_patch_json(Json::object(args)) {
    Err(message) => return tool_error(message)
    Ok(p) => p
  }
  match @worker_db.update_card(sql, user_id, uuid, patch) {
    Some(card) => tool_text(json_obj([("card", card.to_wire_json())]))
    None => tool_error("Card not found: \{uuid}")
  }
}

///|
fn handle_delete_card(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  args : Map[String, Json],
) -> Json {
  let uuid = match required_nonempty_string(args, "uuid", "uuid") {
    Ok(v) => v
    Err(e) => return tool_error(e)
  }
  if @worker_db.delete_card(sql, user_id, uuid) {
    tool_text(
      json_obj([("deleted", Json::boolean(true)), ("uuid", Json::string(uuid))]),
    )
  } else {
    tool_error("Card not found: \{uuid}")
  }
}

///|
fn handle_bulk_delete_cards(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  args : Map[String, Json],
) -> Json {
  let uuids = match args.get("uuids") {
    Some(Array(items)) =>
      if items.length() < 1 || items.length() > 100 {
        return tool_error("Invalid uuids. Provide between 1 and 100 UUIDs.")
      } else {
        let out : Array[String] = []
        for item in items {
          match item {
            String(s) =>
              if s.length() < 1 {
                return tool_error("Invalid uuids.")
              } else {
                out.push(s)
              }
            _ => return tool_error("Invalid uuids.")
          }
        }
        out
      }
    _ => return tool_error("Invalid uuids. Provide between 1 and 100 UUIDs.")
  }
  let mut deleted = 0
  let missing : Array[String] = []
  for uuid in uuids {
    if @worker_db.delete_card(sql, user_id, uuid) {
      deleted = deleted + 1
    } else {
      missing.push(uuid)
    }
  }
  tool_text(
    json_obj([
      ("deleted_count", json_int(deleted)),
      ("not_found", json_string_array(missing)),
    ]),
  )
}

///|
fn handle_list_tags(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  _args : Map[String, Json],
) -> Json {
  let cards = @worker_db.get_all_active_cards(sql, user_id)
  let tags = @practice.compute_tag_summaries(cards, @worker_runtime.now_ms())
  tool_text(
    json_obj([
      ("total_tags", Json::number(tags.length().to_double())),
      ("tags", Json::array(tags.map(fn(tag) { tag.to_wire_json() }))),
    ]),
  )
}

///|
fn handle_rename_tag(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  args : Map[String, Json],
) -> Json {
  let old_name = match required_nonempty_string(args, "old_name", "old_name") {
    Ok(v) => v
    Err(e) => return tool_error(e)
  }
  let new_name = match required_nonempty_string(args, "new_name", "new_name") {
    Ok(v) => v
    Err(e) => return tool_error(e)
  }
  match @worker_db.rename_tag(sql, user_id, old_name, new_name) {
    Ok(result) => tool_text(result.to_wire_json())
    Err(message) =>
      if message.length() > 0 {
        tool_error(message)
      } else {
        tool_error("Failed to rename tag")
      }
  }
}

///|
fn handle_get_study_stats(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  _args : Map[String, Json],
) -> Json {
  let stats = @worker_db.get_study_stats(sql, user_id)
  tool_text(stats.to_wire_json())
}

///|
fn handle_get_due_cards(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  args : Map[String, Json],
) -> Json {
  let limit = match optional_int_field(args, "limit", "limit", 1, 100) {
    Ok(v) => v.unwrap_or(20)
    Err(e) => return tool_error(e)
  }
  let tags = match optional_string_array_field(args, "tags", "tags") {
    Ok(v) => v.unwrap_or([])
    Err(e) => return tool_error(e)
  }
  let include_new = match
    optional_bool_field(args, "include_new", "include_new") {
    Ok(v) => v.unwrap_or(true)
    Err(e) => return tool_error(e)
  }
  let result = @worker_db.select_due_cards(
    sql,
    user_id,
    limit~,
    tags~,
    include_new~,
  )
  tool_text(result.to_wire_json())
}

///|
fn handle_review_card(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  args : Map[String, Json],
) -> Json {
  let uuid = match required_nonempty_string(args, "uuid", "uuid") {
    Ok(v) => v
    Err(e) => return tool_error(e)
  }
  let rating = match args.get("rating") {
    Some(String(s)) =>
      if s == "Again" || s == "Hard" || s == "Good" || s == "Easy" {
        s
      } else {
        return tool_error("Invalid rating: \{s}")
      }
    _ => return tool_error("Invalid rating.")
  }
  let mode : @types.ReviewMode = match args.get("mode") {
    None | Some(Null) => @types.Flashcard
    Some(String("flashcard")) => @types.Flashcard
    Some(String("choice")) => @types.Choice
    Some(String(s)) => return tool_error("Invalid mode: \{s}")
    Some(_) => return tool_error("Invalid mode.")
  }
  match @worker_db.apply_review(sql, user_id, uuid, rating, mode~) {
    Applied(card) =>
      tool_text(
        json_obj([
          ("status", Json::string("applied")),
          ("card", card.to_wire_json()),
        ]),
      )
    Duplicate(card_opt) => {
      let m : Map[String, Json] = Map([])
      m.set("status", Json::string("duplicate"))
      match card_opt {
        Some(card) => m.set("card", card.to_wire_json())
        None => ()
      }
      tool_text(Json::object(m))
    }
    Stale(card) =>
      tool_text(
        json_obj([
          ("status", Json::string("stale")),
          ("card", card.to_wire_json()),
        ]),
      )
    NotFound => tool_error("Card not found: \{uuid}")
    InvalidRating => tool_error("Invalid rating: \{rating}")
  }
}

///|
fn dispatch_tool(
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
  name : String,
  args : Map[String, Json],
) -> Json {
  match name {
    "list_cards" => handle_list_cards(sql, user_id, args)
    "get_card" => handle_get_card(sql, user_id, args)
    "create_card" => handle_create_card(sql, user_id, args)
    "bulk_create_cards" => handle_bulk_create_cards(sql, user_id, args)
    "update_card" => handle_update_card(sql, user_id, args)
    "delete_card" => handle_delete_card(sql, user_id, args)
    "bulk_delete_cards" => handle_bulk_delete_cards(sql, user_id, args)
    "list_tags" => handle_list_tags(sql, user_id, args)
    "rename_tag" => handle_rename_tag(sql, user_id, args)
    "get_study_stats" => handle_get_study_stats(sql, user_id, args)
    "get_due_cards" => handle_get_due_cards(sql, user_id, args)
    "review_card" => handle_review_card(sql, user_id, args)
    _ => tool_error("Unknown tool: \{name}")
  }
}

///|
fn initialize_result() -> Json {
  json_obj([
    ("protocolVersion", Json::string("2025-03-26")),
    ("capabilities", json_obj([("tools", json_obj([]))])),
    (
      "serverInfo",
      json_obj([
        ("name", Json::string("moon-cards")),
        ("version", Json::string("1.0.0")),
      ]),
    ),
  ])
}

///|
fn handle_tools_call(
  id : Json,
  request_obj : Map[String, Json],
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
) -> Json {
  let params = match request_obj.get("params") {
    Some(Object(m)) => m
    _ => return rpc_error(id, -32602, "Invalid params")
  }
  let name = match params.get("name") {
    Some(String(s)) => s
    _ => return rpc_error(id, -32602, "Invalid params")
  }
  let args = match params.get("arguments") {
    None | Some(Null) => Map([])
    Some(Object(m)) => m
    Some(_) => return rpc_result(id, tool_error("Invalid arguments."))
  }
  let result = dispatch_tool(sql, user_id, name, args)
  rpc_result(id, result)
}

///|
fn process_request(
  value : Json,
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
) -> Json? {
  let obj = match value {
    Object(m) => m
    _ => return Some(rpc_error(Json::null(), -32600, "Invalid Request"))
  }
  let id_value = obj.get("id")
  let id = match id_value {
    Some(v) => v
    None => Json::null()
  }
  let rpc_method = match obj.get("method") {
    Some(String(s)) => s
    _ => return Some(rpc_error(id, -32600, "Invalid Request"))
  }
  if rpc_method == "notifications/initialized" {
    return None
  }
  match id_value {
    None => return None
    Some(_) => ()
  }
  match rpc_method {
    "initialize" => Some(rpc_result(id, initialize_result()))
    "ping" => Some(rpc_result(id, json_obj([])))
    "tools/list" => Some(rpc_result(id, json_obj([("tools", tools_json())])))
    "tools/call" => Some(handle_tools_call(id, obj, sql, user_id))
    _ => Some(rpc_error(id, -32601, "Method not found"))
  }
}

///|
fn handle_jsonrpc_body(
  body : String,
  sql : @worker_runtime.SqlHandle,
  user_id : Int32,
) -> @worker_runtime.ResponseHandle {
  let cors = mcp_cors_headers()
  let parsed = @json.parse(body) catch {
    _ =>
      return @worker_runtime.json_response(
        400,
        rpc_error(Json::null(), -32700, "Parse error"),
        headers=cors,
      )
  }
  match parsed {
    Array(items) => {
      if items.length() == 0 {
        return @worker_runtime.json_response(
          400,
          rpc_error(Json::null(), -32600, "Invalid Request"),
          headers=cors,
        )
      }
      let responses : Array[Json] = []
      for item in items {
        match process_request(item, sql, user_id) {
          Some(response) => responses.push(response)
          None => ()
        }
      }
      if responses.length() == 0 {
        @worker_runtime.empty_response(202, headers=cors)
      } else {
        @worker_runtime.json_response(200, Json::array(responses), headers=cors)
      }
    }
    Object(_) =>
      match process_request(parsed, sql, user_id) {
        Some(response) =>
          @worker_runtime.json_response(200, response, headers=cors)
        None => @worker_runtime.empty_response(202, headers=cors)
      }
    _ =>
      @worker_runtime.json_response(
        400,
        rpc_error(Json::null(), -32600, "Invalid Request"),
        headers=cors,
      )
  }
}

///|
pub async fn handle_mcp_request(
  req : @worker_runtime.HttpRequest,
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> @worker_runtime.ResponseHandle {
  let cors = mcp_cors_headers()
  if req.method_ == "OPTIONS" {
    return @worker_runtime.empty_response(204, headers=cors)
  }
  let user = @worker_auth.authenticate_request(sql, env, req)
  let user = match user {
    Some(u) => u
    None => {
      let headers = cors.copy()
      headers.push(
        (
          "WWW-Authenticate",
          "Bearer resource_metadata=\"" +
          req.origin +
          "/.well-known/oauth-protected-resource\"",
        ),
      )
      return @worker_runtime.json_response(
        401,
        rpc_error(
          Json::null(),
          -32001,
          "Unauthorized. Authenticate via OAuth or Bearer API key.",
        ),
        headers~,
      )
    }
  }
  if req.method_ != "POST" {
    return @worker_runtime.empty_response(405, headers=cors)
  }
  handle_jsonrpc_body(req.body, sql, user.id)
}
