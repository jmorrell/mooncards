///|
#external
pub type JsVal

///|
#external
pub type SqlHandle

///|
#external
pub type EnvHandle

///|
#external
pub type RequestHandle

///|
#external
pub type ResponseHandle

///|
extern "js" fn js_null() -> JsVal =
  #| () => null

///|
extern "js" fn js_is_nil(v : JsVal) -> Bool =
  #| (v) => v === null || v === undefined

///|
extern "js" fn js_as_str(v : JsVal) -> String =
  #| (v) => v

///|
extern "js" fn js_str_val(s : String) -> JsVal =
  #| (s) => s

///|
extern "js" fn js_int_val(i : Int32) -> JsVal =
  #| (i) => i

///|
extern "js" fn js_number_val(d : Double) -> JsVal =
  #| (d) => d

///|
extern "js" fn js_arr_new() -> JsVal =
  #| () => []

///|
extern "js" fn js_arr_push(arr : JsVal, v : JsVal) -> Unit =
  #| (arr, v) => { arr.push(v); }

///|
extern "js" fn js_get_str(o : JsVal, k : String, fallback : String) -> String =
  #| (o, k, fb) => (o != null && typeof o[k] === 'string' ? o[k] : fb)

///|
extern "js" fn js_get_bool(o : JsVal, k : String, fallback : Bool) -> Bool =
  #| (o, k, fb) => (o != null && typeof o[k] === 'boolean' ? o[k] : fb)

///|
extern "js" fn js_get_int(o : JsVal, k : String, fallback : Int32) -> Int32 =
  #| (o, k, fb) => (o != null && typeof o[k] === 'number' ? (o[k] | 0) : fb)

///|
extern "js" fn env_get_secret_raw(env : EnvHandle, key : String) -> JsVal =
  #| (env, key) => {
  #|   try {
  #|     if (env == null) return null;
  #|     const value = env[key];
  #|     return (typeof value === 'string' && value.length > 0) ? value : null;
  #|   } catch (_) {
  #|     return null;
  #|   }
  #| }

///|
pub fn env_get_secret(env : EnvHandle, key : String) -> String? {
  let value = env_get_secret_raw(env, key)
  if js_is_nil(value) {
    None
  } else {
    Some(js_as_str(value))
  }
}

///|
extern "js" fn env_has_assets_raw(env : EnvHandle) -> Bool =
  #| (env) => {
  #|   try {
  #|     return env != null && env.ASSETS != null;
  #|   } catch (_) {
  #|     return false;
  #|   }
  #| }

///|
pub fn env_has_assets(env : EnvHandle) -> Bool {
  env_has_assets_raw(env)
}

///|
extern "js" fn env_assets_fetch_raw(
  env : EnvHandle,
  req : RequestHandle,
) -> @js_async.Promise[ResponseHandle] =
  #| (env, req) => {
  #|   if (env != null && env.ASSETS != null && typeof env.ASSETS.fetch === 'function') {
  #|     return Promise.resolve(env.ASSETS.fetch(req));
  #|   }
  #|   return Promise.reject(new Error('ASSETS binding is not available'));
  #| }

///|
pub fn env_assets_fetch(
  env : EnvHandle,
  req : RequestHandle,
) -> @js_async.Promise[ResponseHandle] {
  env_assets_fetch_raw(env, req)
}

///|
extern "js" fn env_do_fetch_raw(
  env : EnvHandle,
  binding_name : String,
  do_name : String,
  req : RequestHandle,
) -> @js_async.Promise[ResponseHandle] =
  #| (env, bindingName, doName, req) => {
  #|   try {
  #|     const binding = env != null ? env[bindingName] : null;
  #|     if (binding == null) {
  #|       return Promise.reject(
  #|         new Error('Durable Object binding is not available: ' + bindingName)
  #|       );
  #|     }
  #|     if (typeof binding.getByName === 'function') {
  #|       return Promise.resolve(binding.getByName(doName).fetch(req));
  #|     }
  #|     if (typeof binding.idFromName === 'function' && typeof binding.get === 'function') {
  #|       return Promise.resolve(binding.get(binding.idFromName(doName)).fetch(req));
  #|     }
  #|     if (typeof binding.fetch === 'function') {
  #|       return Promise.resolve(binding.fetch(req));
  #|     }
  #|     return Promise.reject(
  #|       new Error('Durable Object binding has no fetch method: ' + bindingName)
  #|     );
  #|   } catch (error) {
  #|     return Promise.reject(error);
  #|   }
  #| }

///|
pub fn env_do_fetch(
  env : EnvHandle,
  binding_name : String,
  do_name : String,
  req : RequestHandle,
) -> @js_async.Promise[ResponseHandle] {
  env_do_fetch_raw(env, binding_name, do_name, req)
}

///|
extern "js" fn now_ms_raw() -> Double =
  #| () => Date.now()

///|
pub fn now_ms() -> Int64 {
  now_ms_raw().to_int64()
}

///|
extern "js" fn now_sec_raw() -> Double =
  #| () => Math.floor(Date.now() / 1000)

///|
pub fn now_sec() -> Int64 {
  now_sec_raw().to_int64()
}

///|
extern "js" fn make_do_class_raw(
  base_class : JsVal,
  on_init : (SqlHandle, EnvHandle) -> Unit,
  on_fetch : (RequestHandle, SqlHandle, EnvHandle) -> @js_async.Promise[
    ResponseHandle,
  ],
) -> JsVal =
  #| (Base, onInit, onFetch) => {
  #|   const Cls = Base ? class MoonCardsDO extends Base {
  #|     constructor(ctx, env) {
  #|       super(ctx, env);
  #|       this._sql = ctx.storage.sql;
  #|       this._env = env;
  #|       ctx.blockConcurrencyWhile(async () => { onInit(ctx.storage.sql, env); });
  #|     }
  #|     fetch(req) {
  #|       return onFetch(req, this._sql, this._env);
  #|     }
  #|   } : class MoonCardsDO {
  #|     constructor(ctx, env) {
  #|       this._sql = ctx.storage.sql;
  #|       this._env = env;
  #|       ctx.blockConcurrencyWhile(async () => { onInit(ctx.storage.sql, env); });
  #|     }
  #|     fetch(req) {
  #|       return onFetch(req, this._sql, this._env);
  #|     }
  #|   };
  #|   return Cls;
  #| }

///|
pub fn make_do_class(
  base_class : JsVal,
  on_init : (SqlHandle, EnvHandle) -> Unit,
  on_fetch : (RequestHandle, SqlHandle, EnvHandle) -> @js_async.Promise[
    ResponseHandle,
  ],
) -> JsVal {
  make_do_class_raw(base_class, on_init, on_fetch)
}
