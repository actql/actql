///|
async test "a reply lost after possible dispatch retains the cause and cannot send on recovery" {
  let trace : Array[String] = []
  let mut acquired = false
  let mut retained = ""
  let acquire = () => {
    trace.push("claim")
    if acquired {
      Ok(Retained(retained))
    } else {
      acquired = true
      Ok(Acquired("original"))
    }
  }
  let send : async (String) -> Result[Bytes, EffectSendFailure[String]] noraise = ticket => {
    trace.push("send:" + ticket)
    Err(PossiblySent("reply interrupted"))
  }
  let unexpected : (String, String) -> Result[String, String] = (_, _) => {
    Err("unexpected unsent")
  }
  let unexpected_response : (String, Bytes) -> Result[String, String] = (_, _) => {
    Err("unexpected response")
  }
  let record_unknown = (ticket, cause) => {
    trace.push("unknown:" + ticket + ":" + cause)
    retained = cause
    Ok(cause)
  }
  assert_true(
    send_effect_once(
      acquire, send, unexpected_response, unexpected, record_unknown,
    )
    is Ok(Acquired("reply interrupted")),
  )
  assert_true(
    send_effect_once(
      acquire, send, unexpected_response, unexpected, record_unknown,
    )
    is Ok(Retained("reply interrupted")),
  )
  assert_eq(trace, [
    "claim", "send:original", "unknown:original:reply interrupted", "claim",
  ])
}

///|
async test "only a fresh durable claim reaches the executor" {
  let reject = () => Err("claim not durable")
  let send : async (Int32) -> Result[Bytes, EffectSendFailure[String]] noraise = _ => {
    abort("executed without a durable claim")
  }
  let response : (Int32, Bytes) -> Result[Unit, String] = (_, _) => {
    abort("recorded without a durable claim")
  }
  let failure : (Int32, String) -> Result[Unit, String] = (_, _) => {
    abort("recorded without a durable claim")
  }
  let result : Result[EffectSendClaim[Unit, Unit], String] = send_effect_once(
    reject, send, response, failure, failure,
  )
  assert_true(result is Err("claim not durable"))
}

///|
async test "a proven unsent request and an observed response take separate ledger paths" {
  let trace : Array[String] = []
  let acquire : () -> Result[EffectSendClaim[Int32, Unit], String] = () => {
    Ok(Acquired(7))
  }
  let record_response = (ticket, body) => {
    if ticket != 7 || body != b"original bytes" {
      return Err("changed response facts")
    }
    trace.push("response")
    Ok(())
  }
  let record_unsent = (ticket, cause) => {
    if ticket != 7 {
      return Err("changed unsent ticket")
    }
    trace.push(cause)
    Ok(())
  }
  let record_unknown = (_, _) => Err("unexpected uncertainty")
  assert_true(
    send_effect_once(
      acquire,
      _ => Ok(b"original bytes"),
      record_response,
      record_unsent,
      record_unknown,
    )
    is Ok(Acquired(_)),
  )
  assert_true(
    send_effect_once(
      acquire,
      _ => Err(DefinitelyNotSent("pre-send refusal")),
      record_response,
      record_unsent,
      record_unknown,
    )
    is Ok(Acquired(_)),
  )
  assert_eq(trace, ["response", "pre-send refusal"])
}
