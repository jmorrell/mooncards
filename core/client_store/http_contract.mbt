///|
#derive(Eq, Debug)
pub(all) struct HttpEndpointSpec {
  http_method : String
  path : String
  timeout_sec : Int32
  expect_auth : Bool
}

///|
pub fn api_endpoint(name : String, param~ : String = "") -> HttpEndpointSpec? {
  match name {
    "auth_status" =>
      Some({
        http_method: "GET",
        path: "auth/status",
        timeout_sec: 30,
        expect_auth: false,
      })
    "auth_setup" =>
      Some({
        http_method: "POST",
        path: "auth/setup",
        timeout_sec: 30,
        expect_auth: false,
      })
    "auth_login" =>
      Some({
        http_method: "POST",
        path: "auth/login",
        timeout_sec: 30,
        expect_auth: false,
      })
    "auth_logout" =>
      Some({
        http_method: "POST",
        path: "auth/logout",
        timeout_sec: 30,
        expect_auth: false,
      })
    "auth_password" =>
      Some({
        http_method: "POST",
        path: "auth/password",
        timeout_sec: 30,
        expect_auth: true,
      })
    "profile" =>
      Some({
        http_method: "PATCH",
        path: "profile",
        timeout_sec: 30,
        expect_auth: true,
      })
    "keys_list" =>
      Some({
        http_method: "GET",
        path: "keys",
        timeout_sec: 30,
        expect_auth: true,
      })
    "keys_mint" =>
      Some({
        http_method: "POST",
        path: "keys",
        timeout_sec: 30,
        expect_auth: true,
      })
    "keys_revoke" =>
      Some({
        http_method: "DELETE",
        path: "keys/\{param}",
        timeout_sec: 30,
        expect_auth: true,
      })
    "sync" =>
      Some({
        http_method: "POST",
        path: "sync",
        timeout_sec: 30,
        expect_auth: true,
      })
    "starter_deck" =>
      Some({
        http_method: "POST",
        path: "starter-deck",
        timeout_sec: 30,
        expect_auth: true,
      })
    "chat" =>
      Some({
        http_method: "POST",
        path: "chat",
        timeout_sec: 120,
        expect_auth: true,
      })
    "stats" =>
      Some({
        http_method: "GET",
        path: "stats",
        timeout_sec: 30,
        expect_auth: true,
      })
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum MappedApiError {
  Unauthorized(String)
  ServerError(Int32, String)
  InvalidResponse(String)
}

///|
pub fn map_http_error(
  path : String,
  status : Int32,
  error_field : String?,
) -> MappedApiError {
  if status == 401 && path != "auth/login" {
    return Unauthorized("Your session expired. Sign in to sync your changes.")
  }
  let fallback = if status == 404 && path == "chat" {
    "This server doesn’t offer card chat yet."
  } else {
    "HTTP \{status}"
  }
  let message = match error_field {
    Some(value) => if value.length() > 0 { value } else { fallback }
    None => fallback
  }
  ServerError(status, message)
}
