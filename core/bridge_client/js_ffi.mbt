///|
#external
pub type JsVal

///|
extern "js" fn js_obj() -> JsVal =
  #| () => ({})

///|
extern "js" fn js_null() -> JsVal =
  #| () => null

///|
extern "js" fn js_is_nil(v : JsVal) -> Bool =
  #| (v) => v === null || v === undefined

///|
extern "js" fn js_is_str(v : JsVal) -> Bool =
  #| (v) => typeof v === 'string'

///|
extern "js" fn js_is_bool(v : JsVal) -> Bool =
  #| (v) => typeof v === 'boolean'

///|
extern "js" fn js_is_arr(v : JsVal) -> Bool =
  #| (v) => Array.isArray(v)

///|
extern "js" fn js_is_obj(v : JsVal) -> Bool =
  #| (v) => v !== null && typeof v === 'object' && !Array.isArray(v)

///|
extern "js" fn js_as_str(v : JsVal) -> String =
  #| (v) => v

///|
extern "js" fn js_as_bool(v : JsVal) -> Bool =
  #| (v) => v

///|
extern "js" fn js_str_val(s : String) -> JsVal =
  #| (s) => s

///|
extern "js" fn js_has_key(o : JsVal, k : String) -> Bool =
  #| (o, k) => o != null && Object.prototype.hasOwnProperty.call(o, k) && o[k] !== undefined

///|
extern "js" fn js_set_str(o : JsVal, k : String, v : String) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
extern "js" fn js_set_bool(o : JsVal, k : String, v : Bool) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
extern "js" fn js_set_int(o : JsVal, k : String, v : Int32) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
extern "js" fn js_set_double(o : JsVal, k : String, v : Double) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
extern "js" fn js_set_val(o : JsVal, k : String, v : JsVal) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
extern "js" fn js_set_str_farr(
  o : JsVal,
  k : String,
  v : FixedArray[String],
) -> Unit =
  #| (o, k, v) => { o[k] = v; }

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
extern "js" fn js_get_double(
  o : JsVal,
  k : String,
  fallback : Double,
) -> Double =
  #| (o, k, fb) => (o != null && typeof o[k] === 'number' ? o[k] : fb)

///|
extern "js" fn js_get_str_farr(o : JsVal, k : String) -> FixedArray[String] =
  #| (o, k) => (o != null && Array.isArray(o[k]) ? o[k].filter(x => typeof x === 'string') : [])

///|
extern "js" fn js_get_val(o : JsVal, k : String) -> JsVal =
  #| (o, k) => (o != null ? o[k] : undefined)

///|
extern "js" fn js_arr_new() -> JsVal =
  #| () => []

///|
extern "js" fn js_arr_push(a : JsVal, v : JsVal) -> Unit =
  #| (a, v) => { a.push(v); }

///|
extern "js" fn js_arr_len(a : JsVal) -> Int32 =
  #| (a) => (Array.isArray(a) ? a.length : 0)

///|
extern "js" fn js_arr_get(a : JsVal, i : Int32) -> JsVal =
  #| (a, i) => a[i]

///|
extern "js" fn js_to_str_farr(v : JsVal) -> FixedArray[String] =
  #| (v) => (Array.isArray(v) ? v.filter(x => typeof x === 'string') : [])

///|
fn js_set_str_arr(o : JsVal, k : String, v : Array[String]) -> Unit {
  js_set_str_farr(o, k, FixedArray::from_array(v))
}

///|
fn js_get_str_arr(o : JsVal, k : String) -> Array[String] {
  Array::from_fixed_array(js_get_str_farr(o, k))
}

///|
fn js_values_to_str_array(v : JsVal) -> Array[String] {
  Array::from_fixed_array(js_to_str_farr(v))
}

///|
fn str_array_to_js(values : Array[String]) -> JsVal {
  let arr = js_arr_new()
  for value in values {
    js_arr_push(arr, js_str_val(value))
  }
  arr
}
