///|
pub(all) struct HttpRequest {
  method_ : String
  url : String
  origin : String
  protocol : String
  pathname : String
  search : String
  headers : Map[String, String]
  query : Map[String, String]
  body : String
}

///|
extern "js" fn request_meta_json(req : RequestHandle) -> String =
  #| (req) => {
  #|   const urlStr = (req && typeof req.url === 'string') ? req.url : '';
  #|   let parsed = null;
  #|   try { parsed = new URL(urlStr); } catch (_) { parsed = null; }
  #|   const headers = Object.create(null);
  #|   if (req && req.headers && typeof req.headers.forEach === 'function') {
  #|     req.headers.forEach((value, key) => {
  #|       headers[String(key).toLowerCase()] = String(value);
  #|     });
  #|   }
  #|   const query = Object.create(null);
  #|   if (parsed) {
  #|     for (const [key, value] of parsed.searchParams) {
  #|       query[key] = value;
  #|     }
  #|   }
  #|   const method = (req && typeof req.method === 'string') ? req.method : 'GET';
  #|   const origin = (req && typeof req.origin === 'string' && req.origin.length > 0)
  #|     ? req.origin
  #|     : (parsed ? parsed.origin : '');
  #|   return JSON.stringify({
  #|     method: method,
  #|     url: urlStr,
  #|     origin: origin,
  #|     protocol: parsed ? parsed.protocol : '',
  #|     pathname: parsed ? parsed.pathname : '',
  #|     search: parsed ? parsed.search : '',
  #|     headers: headers,
  #|     query: query,
  #|   });
  #| }

///|
extern "js" fn request_text_raw(
  req : RequestHandle,
) -> @js_async.Promise[String] =
  #| (req) => {
  #|   if (req && typeof req.text === 'function') {
  #|     return req.text();
  #|   }
  #|   return Promise.resolve('');
  #| }

///|
fn json_get_str(obj : Map[String, Json], key : String) -> String {
  match obj.get(key) {
    Some(String(s)) => s
    _ => ""
  }
}

///|
fn json_object_to_str_map(m : Map[String, Json]) -> Map[String, String] {
  let out : Map[String, String] = Map([])
  for k, v in m {
    match v {
      String(s) => out.set(k, s)
      _ => ()
    }
  }
  out
}

///|
fn json_get_str_map(
  obj : Map[String, Json],
  key : String,
) -> Map[String, String] {
  match obj.get(key) {
    Some(Object(m)) => json_object_to_str_map(m)
    _ => Map([])
  }
}

///|
pub async fn parse_request(req : RequestHandle) -> HttpRequest {
  let meta_json = request_meta_json(req)
  let parsed = @json.parse(meta_json) catch { _ => Json::object(Map([])) }
  let meta = match parsed {
    Object(m) => m
    _ => Map([])
  }
  let method_ = json_get_str(meta, "method")
  let url = json_get_str(meta, "url")
  let origin = json_get_str(meta, "origin")
  let protocol = json_get_str(meta, "protocol")
  let pathname = json_get_str(meta, "pathname")
  let search = json_get_str(meta, "search")
  let headers = json_get_str_map(meta, "headers")
  let query = json_get_str_map(meta, "query")
  let body = if method_ == "GET" || method_ == "HEAD" {
    ""
  } else {
    request_text_raw(req).wait()
  }
  { method_, url, origin, protocol, pathname, search, headers, query, body, }
}

///|
pub fn HttpRequest::header(self : HttpRequest, name : String) -> String? {
  self.headers.get(name.to_lower())
}

///|
pub fn HttpRequest::query_param(self : HttpRequest, name : String) -> String? {
  self.query.get(name)
}

///|
pub fn HttpRequest::cookie(self : HttpRequest, name : String) -> String? {
  guard self.header("cookie") is Some(raw) else { return None }
  for part in raw.split(";") {
    let segment = part.trim()
    if segment.length() == 0 {
      continue
    }
    match segment.split_once("=") {
      Some((key, value)) =>
        if key.trim().to_owned() == name {
          return Some(value.trim().to_owned())
        }
      None => ()
    }
  }
  None
}

///|
extern "js" fn parse_form_urlencoded_json(body : String) -> String =
  #| (body) => {
  #|   const params = new URLSearchParams(body || '');
  #|   const obj = Object.create(null);
  #|   for (const [key, value] of params) {
  #|     obj[key] = value;
  #|   }
  #|   return JSON.stringify(obj);
  #| }

///|
pub fn parse_form_urlencoded(body : String) -> Map[String, String] {
  let raw = parse_form_urlencoded_json(body)
  let parsed = @json.parse(raw) catch { _ => return Map([]) }
  match parsed {
    Object(m) => json_object_to_str_map(m)
    _ => Map([])
  }
}

///|
fn headers_to_js(headers : Array[(String, String)]) -> JsVal {
  let arr = js_arr_new()
  for pair in headers {
    let (key, value) = pair
    let entry = js_arr_new()
    js_arr_push(entry, js_str_val(key))
    js_arr_push(entry, js_str_val(value))
    js_arr_push(arr, entry)
  }
  arr
}

///|
extern "js" fn make_body_response_raw(
  status : Int32,
  body : String,
  content_type : String,
  headers : JsVal,
) -> ResponseHandle =
  #| (status, body, contentType, headers) => {
  #|   const h = new Headers();
  #|   for (const [key, value] of headers) h.append(key, value);
  #|   if (contentType && contentType.length > 0 && !h.has('content-type')) {
  #|     h.set('content-type', contentType);
  #|   }
  #|   return new Response(body, { status: status, headers: h });
  #| }

///|
extern "js" fn make_empty_response_raw(
  status : Int32,
  headers : JsVal,
) -> ResponseHandle =
  #| (status, headers) => {
  #|   const h = new Headers();
  #|   for (const [key, value] of headers) h.append(key, value);
  #|   return new Response(null, { status: status, headers: h });
  #| }

///|
extern "js" fn make_redirect_response_raw(
  location : String,
  status : Int32,
  headers : JsVal,
) -> ResponseHandle =
  #| (location, status, headers) => {
  #|   const h = new Headers();
  #|   for (const [key, value] of headers) h.append(key, value);
  #|   if (!h.has('location')) h.set('location', location);
  #|   return new Response(null, { status: status, headers: h });
  #| }

///|
pub fn json_response(
  status : Int32,
  body : Json,
  headers~ : Array[(String, String)] = [],
) -> ResponseHandle {
  json_str_response(status, body.stringify(), headers~)
}

///|
pub fn json_str_response(
  status : Int32,
  body : String,
  headers~ : Array[(String, String)] = [],
) -> ResponseHandle {
  make_body_response_raw(
    status,
    body,
    "application/json; charset=utf-8",
    headers_to_js(headers),
  )
}

///|
pub fn text_response(
  status : Int32,
  body : String,
  content_type~ : String = "text/plain; charset=utf-8",
  headers~ : Array[(String, String)] = [],
) -> ResponseHandle {
  make_body_response_raw(status, body, content_type, headers_to_js(headers))
}

///|
pub fn html_response(
  status : Int32,
  body : String,
  headers~ : Array[(String, String)] = [],
) -> ResponseHandle {
  text_response(status, body, content_type="text/html; charset=utf-8", headers~)
}

///|
pub fn redirect_response(
  location : String,
  status~ : Int32 = 302,
  headers~ : Array[(String, String)] = [],
) -> ResponseHandle {
  make_redirect_response_raw(location, status, headers_to_js(headers))
}

///|
pub fn empty_response(
  status : Int32,
  headers~ : Array[(String, String)] = [],
) -> ResponseHandle {
  make_empty_response_raw(status, headers_to_js(headers))
}
