///|
test "worker bridge dispatches worker operations" {
  let raw = js_worker_call(
    "{\"op\":\"worker_validate_auth\",\"username\":\" alice \",\"password\":\"secret\",\"is_setup\":true}",
  )
  assert_true(raw.contains("\"ok\":true"))
  assert_true(raw.contains("\"username\":\"alice\""))
}
