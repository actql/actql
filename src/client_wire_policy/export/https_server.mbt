///|
extern "js" fn body_port(
  accept : (Double) -> Bool,
  received : () -> Double,
  read_count : (Double, Double) -> Double,
) -> WireValue =
  #|(accept, received, readCount) => Object.freeze({accept, received, readCount})

///|
#export_name("httpsRequestBodyBudget")
pub fn https_request_body_budget(maximum : Double) -> WireValue {
  let budget = @https.BodyBudget::new(maximum.to_int64())
  body_port(
    bytes => budget.accept(bytes.to_int64()),
    () => budget.received().to_double(),
    (available, quantum) => {
      budget.read_count(available.to_int64(), quantum.to_int64()).to_double()
    },
  )
}

///|
#export_name("httpsDeclaredBodyFits")
pub fn https_declared_body_fits(value : String, maximum : Double) -> Bool {
  @https.declared_body_fits(value, maximum.to_int64())
}

///|
#export_name("httpsExactRoute")
pub fn https_exact_route(
  received_method : String,
  path : String,
  expected_method : String,
  expected_path : String,
) -> Bool {
  @https.exact_route(received_method, path, expected_method, expected_path)
}

///|
#export_name("httpsRoutePrefix")
pub fn https_route_prefix(
  received_method : String,
  path : String,
  expected_method : String,
  expected_prefix : String,
) -> Bool {
  @https.route_prefix(received_method, path, expected_method, expected_prefix)
}

///|
extern "js" fn exact_body_port(
  accept : (Double) -> Bool,
  complete : () -> Bool,
) -> WireValue =
  #|(accept, complete) => Object.freeze({accept, complete})

///|
extern "js" fn null_wire_value() -> WireValue =
  #|() => null

///|
#export_name("httpsExactRequestBody")
pub fn https_exact_request_body(
  announced : String,
  expected : String,
) -> WireValue {
  match @https.BodyBudget::exact(announced, expected) {
    Some(budget) =>
      exact_body_port(bytes => budget.accept(bytes.to_int64()), () => {
        budget.complete()
      })
    None => null_wire_value()
  }
}

///|
#export_name("httpsListenerPort")
pub fn https_listener_port(port : Int32) -> Bool {
  port > 0 && port <= 65535
}

///|
extern "js" fn listener_port(
  accepting : () -> Bool,
  stop_admission : () -> Bool,
  draining : (Int32) -> Bool,
  listener_closed : () -> Bool,
  record_listener_closed : () -> Unit,
  finished : () -> Bool,
  finish : () -> Unit,
) -> WireValue =
  #|(accepting, stopAdmission, draining, listenerClosed, recordListenerClosed, finished, finish) =>
  #|  Object.freeze({accepting, stopAdmission, draining, listenerClosed, recordListenerClosed, finished, finish})

///|
#export_name("httpsListenerProgress")
pub fn https_listener_progress() -> WireValue {
  let state = @https.ListenerProgress::new()
  listener_port(
    () => state.accepting(),
    () => state.stop_admission(),
    outstanding => state.draining(outstanding),
    () => state.listener_closed(),
    () => state.record_listener_closed(),
    () => state.finished(),
    () => state.finish(),
  )
}

///|
extern "js" fn response_port(
  may_reply : (Bool) -> Bool,
  start : (Int32, Bool, () -> Unit) -> Bool,
  write : (Double) -> Bool,
  end : () -> Bool,
) -> WireValue =
  #|(mayReply, start, write, end) => Object.freeze({mayReply, start, write, end})

///|
#export_name("httpsResponseProgress")
pub fn https_response_progress() -> WireValue {
  let state = @https.ResponseProgress::new(None)
  response_port(
    headers_sent => state.may_reply(headers_sent),
    (status, headers_sent, write_head) => {
      state.start(status, headers_sent, write_head)
    },
    bytes => state.write(bytes.to_int64()),
    () => state.end(),
  )
}

///|
#export_name("installedHttpHostFields")
pub fn installed_http_host_fields(names : FixedArray[String]) -> Bool {
  @policy.InstalledHttpFields::Host.accepts(names)
}

///|
#export_name("installedHttpAuthorizationFields")
pub fn installed_http_authorization_fields(names : FixedArray[String]) -> Bool {
  @policy.InstalledHttpFields::Authorization.accepts(names)
}

///|
#export_name("defaultHttpRequestBytes")
pub fn default_http_request_bytes() -> Int32 {
  @policy.default_http_request_bytes()
}

///|
#export_name("acceptsInstalledHttpHostOpening")
pub fn accepts_installed_http_host_opening(
  opening : @policy.InstalledHttpHostOpening,
) -> Bool {
  opening.accepts()
}

///|
#export_name("acceptsInstalledHttpAuthorizationOpening")
pub fn accepts_installed_http_authorization_opening(
  opening : @policy.InstalledHttpAuthorizationOpening,
) -> Bool {
  opening.accepts()
}
