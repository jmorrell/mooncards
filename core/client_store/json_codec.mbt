///|
pub fn SyncCoordinator::to_wire_json(self : SyncCoordinator) -> Json {
  let map : Map[String, Json] = Map([])
  map.set("in_flight", Json::boolean(self.in_flight))
  map.set("sync_again", Json::boolean(self.sync_again))
  map.set("fresh_requested", Json::boolean(self.fresh_requested))
  Json::object(map)
}

///|
pub fn SyncStartDecision::to_wire_json(self : SyncStartDecision) -> Json {
  let map : Map[String, Json] = Map([])
  match self {
    StartNow(coordinator) => {
      map.set("decision", Json::string("start_now"))
      map.set("coordinator", coordinator.to_wire_json())
    }
    WaitInFlight(coordinator) => {
      map.set("decision", Json::string("wait_in_flight"))
      map.set("coordinator", coordinator.to_wire_json())
    }
  }
  Json::object(map)
}

///|
pub fn SyncFinishDecision::to_wire_json(self : SyncFinishDecision) -> Json {
  let map : Map[String, Json] = Map([])
  match self {
    Done(coordinator) => {
      map.set("decision", Json::string("done"))
      map.set("coordinator", coordinator.to_wire_json())
    }
    RunAgain(coordinator) => {
      map.set("decision", Json::string("run_again"))
      map.set("coordinator", coordinator.to_wire_json())
    }
  }
  Json::object(map)
}

///|
pub fn ChatGuardResult::to_wire_json(self : ChatGuardResult) -> Json {
  let map : Map[String, Json] = Map([])
  match self {
    Proceed => map.set("result", Json::string("proceed"))
    NeedsSync => map.set("result", Json::string("needs_sync"))
    BlockedOffline => map.set("result", Json::string("blocked_offline"))
    BlockedError(message) => {
      map.set("result", Json::string("blocked_error"))
      map.set("message", Json::string(message))
    }
  }
  Json::object(map)
}

///|
pub fn HttpEndpointSpec::to_wire_json(self : HttpEndpointSpec) -> Json {
  let map : Map[String, Json] = Map([])
  map.set("http_method", Json::string(self.http_method))
  map.set("path", Json::string(self.path))
  map.set("timeout_sec", Json::number(self.timeout_sec.to_double()))
  map.set("expect_auth", Json::boolean(self.expect_auth))
  Json::object(map)
}

///|
pub fn MappedApiError::to_wire_json(self : MappedApiError) -> Json {
  let map : Map[String, Json] = Map([])
  match self {
    Unauthorized(message) => {
      map.set("error", Json::string("unauthorized"))
      map.set("message", Json::string(message))
    }
    ServerError(status, message) => {
      map.set("error", Json::string("server_error"))
      map.set("status", Json::number(status.to_double()))
      map.set("message", Json::string(message))
    }
    InvalidResponse(message) => {
      map.set("error", Json::string("invalid_response"))
      map.set("message", Json::string(message))
    }
  }
  Json::object(map)
}
