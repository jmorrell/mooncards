///|
#export_name("mc_worker_call")
pub fn js_worker_call(req : String) -> String {
  @bridge.dispatch(req)
}
