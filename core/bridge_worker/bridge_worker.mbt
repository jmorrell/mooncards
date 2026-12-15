///|
fn json_object(pairs : Array[(String, Json)]) -> Json {
  let m : Map[String, Json] = Map([])
  for pair in pairs {
    m.set(pair.0, pair.1)
  }
  Json::object(m)
}

///|
fn health_response() -> @worker_runtime.ResponseHandle {
  @worker_runtime.json_response(
    200,
    json_object([
      ("ok", Json::boolean(true)),
      ("service", Json::string("moon-cards")),
      ("storage", Json::string("durable-object-sqlite")),
      ("runtime", Json::string("moonbit")),
      ("time", Json::string(@types.format_iso8601_ms(@worker_runtime.now_ms()))),
    ]),
  )
}

///|
fn not_found_response() -> @worker_runtime.ResponseHandle {
  @worker_runtime.json_response(
    404,
    json_object([("error", Json::string("Not Found"))]),
  )
}

///|
extern "js" fn request_pathname(req : @worker_runtime.RequestHandle) -> String =
  #| (req) => {
  #|   try {
  #|     const raw = req && typeof req.url === 'string' ? req.url : '';
  #|     return new URL(raw).pathname || '';
  #|   } catch (_) {
  #|     return '';
  #|   }
  #| }

///|
async fn route_do_request(
  req_handle : @worker_runtime.RequestHandle,
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> @worker_runtime.ResponseHandle {
  let req = @worker_runtime.parse_request(req_handle)
  if req.pathname == "/health" && req.method_ == "GET" {
    let _ = @worker_runtime.sql_first_json(sql, "SELECT 1 AS ok", [])
    return health_response()
  }
  if req.pathname.has_prefix("/.well-known/") ||
    req.pathname.has_prefix("/oauth/") {
    match @worker_oauth.handle_oauth_request(req, sql, env) {
      Some(resp) => return resp
      None => ()
    }
  }
  if req.pathname == "/mcp" || req.pathname.has_prefix("/mcp/") {
    return @worker_mcp.handle_mcp_request(req, sql, env)
  }
  if req.pathname.has_prefix("/api/") {
    return @worker_api.handle_api_request(req, sql, env, async fn(
      user_id,
      chat_req,
    ) {
      @worker_chat.run_card_chat(sql, env, user_id, chat_req)
    })
  }
  not_found_response()
}

///|
async fn route_worker_fetch(
  req : @worker_runtime.RequestHandle,
  env : @worker_runtime.EnvHandle,
) -> @worker_runtime.ResponseHandle {
  let path = request_pathname(req)
  let is_backend = path == "/health" ||
    path == "/mcp" ||
    path.has_prefix("/mcp/") ||
    path.has_prefix("/api/") ||
    path.has_prefix("/oauth/") ||
    path.has_prefix("/.well-known/")
  if is_backend {
    return @worker_runtime.env_do_fetch(env, "MOONCARDS_DO", "primary", req).wait()
  }
  if @worker_runtime.env_has_assets(env) {
    return @worker_runtime.env_assets_fetch(env, req).wait()
  }
  not_found_response()
}

///|
#export_name("mc_worker_call")
pub fn js_worker_call(req : String) -> String {
  @bridge.dispatch(req)
}

///|
#export_name("init_do_schema")
pub fn js_init_do_schema(sql : @worker_runtime.SqlHandle) -> Unit {
  @worker_db.init_schema(sql)
}

///|
#export_name("handle_do_request")
pub fn js_handle_do_request(
  req : @worker_runtime.RequestHandle,
  sql : @worker_runtime.SqlHandle,
  env : @worker_runtime.EnvHandle,
) -> @js_async.Promise[@worker_runtime.ResponseHandle] {
  @js_async.Promise::from_async(async fn() { route_do_request(req, sql, env) })
}

///|
#export_name("create_do_class")
pub fn js_create_do_class(
  base_class : @worker_runtime.JsVal,
) -> @worker_runtime.JsVal {
  @worker_runtime.make_do_class(
    base_class,
    fn(sql, _env) { @worker_db.init_schema(sql) },
    fn(req, sql, env) { js_handle_do_request(req, sql, env) },
  )
}

///|
#export_name("worker_fetch")
pub fn js_worker_fetch(
  req : @worker_runtime.RequestHandle,
  env : @worker_runtime.EnvHandle,
) -> @js_async.Promise[@worker_runtime.ResponseHandle] {
  @js_async.Promise::from_async(async fn() { route_worker_fetch(req, env) })
}
