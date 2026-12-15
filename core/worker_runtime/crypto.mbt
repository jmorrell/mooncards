///|
extern "js" fn random_uuid_raw() -> String =
  #| () => crypto.randomUUID()

///|
pub fn random_uuid() -> String {
  random_uuid_raw()
}

///|
extern "js" fn random_hex_raw(byte_len : Int32) -> String =
  #| (byteLen) => {
  #|   const len = Math.max(0, byteLen | 0);
  #|   const bytes = new Uint8Array(len);
  #|   crypto.getRandomValues(bytes);
  #|   let out = '';
  #|   for (const b of bytes) out += b.toString(16).padStart(2, '0');
  #|   return out;
  #| }

///|
pub fn random_hex(byte_len : Int32) -> String {
  random_hex_raw(byte_len)
}

///|
extern "js" fn timing_safe_equal_raw(a : String, b : String) -> Bool =
  #| (a, b) => {
  #|   const enc = new TextEncoder();
  #|   const x = enc.encode(a);
  #|   const y = enc.encode(b);
  #|   if (
  #|     typeof crypto !== 'undefined' &&
  #|     typeof crypto?.subtle?.timingSafeEqual === 'function' &&
  #|     x.length === y.length
  #|   ) {
  #|     return crypto.subtle.timingSafeEqual(x, y);
  #|   }
  #|   let diff = x.length ^ y.length;
  #|   const n = Math.max(x.length, y.length);
  #|   for (let i = 0; i < n; i++) {
  #|     const xv = i < x.length ? x[i] : 0;
  #|     const yv = i < y.length ? y[i] : 0;
  #|     diff |= xv ^ yv;
  #|   }
  #|   return diff === 0;
  #| }

///|
pub fn timing_safe_equal_str(a : String, b : String) -> Bool {
  timing_safe_equal_raw(a, b)
}

///|
extern "js" fn base64url_encode_raw(s : String) -> String =
  #| (s) => {
  #|   const bytes = new TextEncoder().encode(s);
  #|   let bin = '';
  #|   for (const b of bytes) bin += String.fromCharCode(b);
  #|   return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  #| }

///|
pub fn base64url_encode_str(s : String) -> String {
  base64url_encode_raw(s)
}

///|
extern "js" fn base64url_decode_raw(s : String) -> JsVal =
  #| (s) => {
  #|   try {
  #|     if (!/^[A-Za-z0-9_-]*$/.test(s)) return null;
  #|     let b64 = s.replace(/-/g, '+').replace(/_/g, '/');
  #|     while (b64.length % 4) b64 += '=';
  #|     const bin = atob(b64);
  #|     const bytes = new Uint8Array(bin.length);
  #|     for (let i = 0; i < bin.length; i++) {
  #|       bytes[i] = bin.charCodeAt(i);
  #|     }
  #|     return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  #|   } catch (_) {
  #|     return null;
  #|   }
  #| }

///|
pub fn base64url_decode_str(s : String) -> String? {
  let value = base64url_decode_raw(s)
  if js_is_nil(value) {
    None
  } else {
    Some(js_as_str(value))
  }
}

///|
extern "js" fn sha256_hex_raw(input : String) -> @js_async.Promise[String] =
  #| async (input) => {
  #|   const bytes = new TextEncoder().encode(input);
  #|   const digest = await crypto.subtle.digest('SHA-256', bytes);
  #|   let out = '';
  #|   for (const b of new Uint8Array(digest)) out += b.toString(16).padStart(2, '0');
  #|   return out;
  #| }

///|
pub async fn sha256_hex(input : String) -> String {
  sha256_hex_raw(input).wait()
}

///|
extern "js" fn sha256_base64url_raw(
  input : String,
) -> @js_async.Promise[String] =
  #| async (input) => {
  #|   const bytes = new TextEncoder().encode(input);
  #|   const digest = await crypto.subtle.digest('SHA-256', bytes);
  #|   let bin = '';
  #|   for (const b of new Uint8Array(digest)) bin += String.fromCharCode(b);
  #|   return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  #| }

///|
pub async fn sha256_base64url(input : String) -> String {
  sha256_base64url_raw(input).wait()
}

///|
extern "js" fn pbkdf2_sha256_hex_raw(
  password : String,
  salt_hex : String,
  iterations : Int32,
) -> @js_async.Promise[String] =
  #| async (password, saltHex, iterations) => {
  #|   const len = Math.floor(saltHex.length / 2);
  #|   const salt = new Uint8Array(len);
  #|   for (let i = 0; i < len; i++) {
  #|     salt[i] = parseInt(saltHex.substr(i * 2, 2), 16) & 0xff;
  #|   }
  #|   const keyMaterial = await crypto.subtle.importKey(
  #|     'raw',
  #|     new TextEncoder().encode(password),
  #|     'PBKDF2',
  #|     false,
  #|     ['deriveBits'],
  #|   );
  #|   const bits = await crypto.subtle.deriveBits(
  #|     { name: 'PBKDF2', salt: salt, iterations: iterations, hash: 'SHA-256' },
  #|     keyMaterial,
  #|     256,
  #|   );
  #|   let out = '';
  #|   for (const b of new Uint8Array(bits)) out += b.toString(16).padStart(2, '0');
  #|   return out;
  #| }

///|
pub async fn pbkdf2_sha256_hex(
  password : String,
  salt_hex : String,
  iterations : Int32,
) -> String {
  pbkdf2_sha256_hex_raw(password, salt_hex, iterations).wait()
}

///|
extern "js" fn hmac_sha256_base64url_raw(
  secret : String,
  data : String,
) -> @js_async.Promise[String] =
  #| async (secret, data) => {
  #|   const enc = new TextEncoder();
  #|   const key = await crypto.subtle.importKey(
  #|     'raw',
  #|     enc.encode(secret),
  #|     { name: 'HMAC', hash: 'SHA-256' },
  #|     false,
  #|     ['sign'],
  #|   );
  #|   const signature = await crypto.subtle.sign('HMAC', key, enc.encode(data));
  #|   let bin = '';
  #|   for (const b of new Uint8Array(signature)) bin += String.fromCharCode(b);
  #|   return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  #| }

///|
pub async fn hmac_sha256_base64url(secret : String, data : String) -> String {
  hmac_sha256_base64url_raw(secret, data).wait()
}
