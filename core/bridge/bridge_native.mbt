///|
#export_name("mc_call_bytes")
pub fn native_mc_call(input : Bytes) -> Bytes {
  let req = @utf8.decode(input) catch { _ => "" }
  @utf8.encode(dispatch(req))
}
