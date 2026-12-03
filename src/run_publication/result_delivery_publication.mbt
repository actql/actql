///|
pub suberror ResultDeliveryPublicationIssue {
  DeliveryAuthorizationDenied
  DeliveryGrantExpired
  DeliveryByteLimit
  DeliveryInvalidDigest
  DeliveryUnresolvedAttempt
  DeliveryTerminalAttempt
}

///|
pub(all) enum ResultDeliveryPublicationStage {
  StartDeliveryAttempt
  WriteDeliveryBytes
  FinishDeliverySink
  PublishDeliveryReceipt
}

///|
pub(all) enum ResultDeliveryStart {
  OpenDeliveryStream
  ConfirmExistingDelivery
  UnresolvedDelivery
  ClosedDelivery
}

///|
pub(all) struct ResultDeliveryPublicationIO {
  resolve : async () -> Bool
  clock : () -> String raise
  authorize : async (ResultDeliveryPublicationStage, String, Double, Double) -> Bool
  start : async (String) -> ResultDeliveryStart
  confirm_existing : async () -> Unit
  read_receipt : async () -> Unit
  open_stream : async () -> Unit
  transfer : async (async (Bytes) -> Unit) -> Unit
  write : async (Bytes) -> Unit
  finish : async () -> Unit
  grant_valid_at : (String) -> Bool raise
  grant_allows_bytes : (Double) -> Bool raise
  hash : (Bytes) -> Unit raise
  digest : async () -> String
  publish : async (String, String, Double) -> Unit
  fail : async (Error, Double) -> Unit
}

///|
/// Keep the original Start and terminal writes ordered around one physical
/// stream, and never reopen an existing attempt to write bytes.
pub async fn drive_result_delivery_publication(
  io : ResultDeliveryPublicationIO,
) -> Unit {
  if !(io.resolve)() {
    raise DeliveryAuthorizationDenied
  }
  let requested_at = (io.clock)()
  if !(io.authorize)(StartDeliveryAttempt, requested_at, 0.0, 0.0) {
    raise DeliveryAuthorizationDenied
  }
  match (io.start)(requested_at) {
    UnresolvedDelivery => raise DeliveryUnresolvedAttempt
    ClosedDelivery => raise DeliveryTerminalAttempt
    ConfirmExistingDelivery => {
      (io.confirm_existing)()
      if !(io.authorize)(PublishDeliveryReceipt, (io.clock)(), 0.0, 0.0) {
        raise DeliveryAuthorizationDenied
      }
      (io.read_receipt)()
      return
    }
    OpenDeliveryStream => (io.open_stream)()
  }
  let mut confirmed = 0.0
  let outcome : Result[Unit, Error] = try {
    (io.transfer)(bytes => {
      let size = bytes.length()
      if size == 0 {
        return
      }
      let at = (io.clock)()
      if !(io.grant_valid_at)(at) {
        raise DeliveryGrantExpired
      }
      let next = confirmed + size.to_double()
      if !(io.grant_allows_bytes)(next) {
        raise DeliveryByteLimit
      }
      if !(io.authorize)(WriteDeliveryBytes, at, confirmed, next) {
        raise DeliveryAuthorizationDenied
      }
      if !(io.grant_valid_at)((io.clock)()) {
        raise DeliveryGrantExpired
      }
      (io.write)(bytes)
      (io.hash)(bytes)
      confirmed = next
    })
    if !(io.authorize)(FinishDeliverySink, (io.clock)(), confirmed, confirmed) {
      raise DeliveryAuthorizationDenied
    }
    (io.finish)()
    let committed = (io.clock)()
    if !(io.grant_valid_at)(committed) {
      raise DeliveryGrantExpired
    }
    if !(io.authorize)(PublishDeliveryReceipt, committed, confirmed, confirmed) {
      raise DeliveryAuthorizationDenied
    }
    let digest = (io.digest)()
    if !valid_digest(digest) {
      raise DeliveryInvalidDigest
    }
    (io.publish)(digest, committed, confirmed)
    Ok(())
  } catch {
    cause => Err(cause)
  }
  if outcome is Err(cause) {
    (io.fail)(cause, confirmed)
    raise cause
  }
}
