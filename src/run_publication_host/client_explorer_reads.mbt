///|
pub(all) struct ClientStaticPlanReadPorts[View, Value, Failure] {
  authorize : async () -> Result[Bool, Failure]
  live : () -> Result[Unit, Failure]
  original : async ((() -> Unit) -> Bool) -> Result[View, Failure]
  debug_entry : (View) -> Bool
  authorize_debug : () -> Result[Bool, Failure]
  current : (() -> Unit) -> Result[Unit, Failure]
  deliver : (View, () -> Result[Unit, Failure]) -> Result[Value, Failure]
  denied : () -> Failure
}

///|
pub async fn[View, Value, Failure] client_read_static_plan(
  ports : ClientStaticPlanReadPorts[View, Value, Failure],
) -> Result[Value, Failure] {
  let reject = ports.denied
  match (ports.authorize)() {
    Err(cause) => return Err(cause)
    Ok(false) => return Err(reject())
    Ok(true) => ()
  }
  if (ports.live)() is Err(cause) {
    return Err(cause)
  }
  let egress = Ref(None)
  let original = (ports.original)(assert_current => {
    guard egress.val is None else { return false }
    egress.val = Some(assert_current)
    true
  })
  let view = match original {
    Ok(view) => view
    Err(cause) => return Err(cause)
  }
  if (ports.live)() is Err(cause) {
    return Err(cause)
  }
  match (ports.authorize)() {
    Err(cause) => return Err(cause)
    Ok(false) => return Err(reject())
    Ok(true) => ()
  }
  if (ports.debug_entry)(view) {
    match (ports.authorize_debug)() {
      Err(cause) => return Err(cause)
      Ok(false) => return Err(reject())
      Ok(true) => ()
    }
  }
  let delivering = Ref(true)
  let answer = (ports.deliver)(view, () => {
    guard delivering.val else { return Err(reject()) }
    if (ports.live)() is Err(cause) {
      return Err(cause)
    }
    if egress.val is Some(assert_current) {
      (ports.current)(assert_current)
    } else {
      Ok(())
    }
  })
  egress.val = None
  delivering.val = false
  answer
}

///|
pub(all) struct ClientResultDescriptionPorts[Value, Failure] {
  live : () -> Result[Unit, Failure]
  authorize : async () -> Result[Bool, Failure]
  begin : () -> Result[Unit, Failure]
  describe : () -> Result[Value, Failure]
  close : (Failure?) -> Result[Unit, Failure]
  denied : () -> Failure
}

///|
pub async fn[Value, Failure] client_describe_result(
  ports : ClientResultDescriptionPorts[Value, Failure],
) -> Result[Value, Failure] {
  if (ports.live)() is Err(cause) {
    return Err(cause)
  }
  guard (ports.authorize)() is Ok(true) else { return Err((ports.denied)()) }
  if (ports.live)() is Err(cause) {
    return Err(cause)
  }
  if (ports.begin)() is Err(cause) {
    return Err(cause)
  }
  let result = (ports.describe)()
  let failure = match result {
    Ok(_) => None
    Err(cause) => Some(cause)
  }
  match (ports.close)(failure) {
    Ok(_) => result
    Err(cause) => Err(cause)
  }
}
