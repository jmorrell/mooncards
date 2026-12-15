///|
extern "js" fn ai_run_json_raw(
  env : EnvHandle,
  model : String,
  payload_json : String,
) -> @js_async.Promise[JsVal] =
  #| async (env, model, payloadJson) => {
  #|   try {
  #|     const payload = JSON.parse(payloadJson);
  #|     const res = await env.AI.run(model, payload);
  #|     const value = typeof res === 'string' ? res : JSON.stringify(res);
  #|     return { ok: true, value: value === undefined ? '' : value };
  #|   } catch (e) {
  #|     let message;
  #|     try {
  #|       message = (e && e.message) ? String(e.message) : String(e);
  #|     } catch (_) {
  #|       message = 'AI run failed';
  #|     }
  #|     return { ok: false, error: message };
  #|   }
  #| }

///|
pub async fn ai_run_json(
  env : EnvHandle,
  model : String,
  payload_json : String,
) -> Result[String, String] {
  let raw = ai_run_json_raw(env, model, payload_json).wait()
  if js_get_bool(raw, "ok", false) {
    Ok(js_get_str(raw, "value", ""))
  } else {
    Err(js_get_str(raw, "error", "AI run failed"))
  }
}

///|
extern "js" fn ai_websearch_json_raw(
  env : EnvHandle,
  gateway_id : String,
  query : String,
  limit : Int32,
) -> @js_async.Promise[JsVal] =
  #| async (env, gatewayId, query, limit) => {
  #|   try {
  #|     const res = await env.AI.websearch({
  #|       gatewayId: gatewayId,
  #|       query: query,
  #|       limit: limit,
  #|     });
  #|     let body;
  #|     if (res && typeof res.json === 'function') {
  #|       if (typeof res.ok === 'boolean' && !res.ok) {
  #|         const text = typeof res.text === 'function' ? await res.text() : '';
  #|         return {
  #|           ok: false,
  #|           error: text.length > 0 ? text : ('HTTP ' + res.status),
  #|         };
  #|       }
  #|       body = await res.json();
  #|     } else {
  #|       body = res;
  #|     }
  #|     const value = JSON.stringify(body);
  #|     return { ok: true, value: value === undefined ? '' : value };
  #|   } catch (e) {
  #|     let message;
  #|     try {
  #|       message = (e && e.message) ? String(e.message) : String(e);
  #|     } catch (_) {
  #|       message = 'AI websearch failed';
  #|     }
  #|     return { ok: false, error: message };
  #|   }
  #| }

///|
pub async fn ai_websearch_json(
  env : EnvHandle,
  gateway_id : String,
  query : String,
  limit : Int32,
) -> Result[String, String] {
  let raw = ai_websearch_json_raw(env, gateway_id, query, limit).wait()
  if js_get_bool(raw, "ok", false) {
    Ok(js_get_str(raw, "value", ""))
  } else {
    Err(js_get_str(raw, "error", "AI websearch failed"))
  }
}
