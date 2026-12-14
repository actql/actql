///|
pub(all) struct OpenQueryPorts[Credential, Read] {
  current : async () -> Result[Unit, @journal.HostError] noraise
  initial : async () -> Result[Credential, @journal.HostError] noraise
  open : (Credential) -> Unit
  borrow : () -> Result[Read, @journal.HostError]
  retain : (Read) -> Unit
  bind : (Read, () -> Bool) -> Result[Unit, @journal.HostError]
  close : () -> Bool
}

///|
pub async fn[Credential, Read] open_query(
  lifetime : QueryLifetime,
  ports : OpenQueryPorts[Credential, Read],
) -> Result[(Credential, Read), @journal.HostError] noraise {
  if (ports.current)() is Err(cause) {
    return Err(cause)
  }
  let credential = match (ports.initial)() {
    Ok(credential) => credential
    Err(cause) => return Err(cause)
  }
  if (ports.current)() is Err(cause) {
    return Err(cause)
  }
  if @journal.attempt(() => (ports.open)(credential)) is Err(cause) {
    return Err(cause)
  }
  lifetime.opened()
  let read = match (ports.borrow)() {
    Ok(read) => read
    Err(cause) => return Err(cause)
  }
  (ports.retain)(read)
  if (ports.bind)(read, () => lifetime.transport_stopped(ports.close))
    is Err(cause) {
    return Err(cause)
  }
  lifetime.bound()
  Ok((credential, read))
}

///|
/// One selected request executes once after its currentness check and claim.
/// A lost reply is recorded against that request before the cause is returned.
pub async fn[Response] send_query_request(
  progress : @query.HttpReadProgress,
  current : async () -> Result[Unit, @journal.HostError] noraise,
  attempt : () -> Result[Unit, @journal.HostError],
  send : async () -> Result[Response, @journal.HostError] noraise,
  record_loss : () -> Unit,
) -> Result[Response, @journal.HostError] noraise {
  if current() is Err(cause) {
    return Err(cause)
  }
  if attempt() is Err(cause) {
    return Err(cause)
  }
  progress.attempt()
  match send() {
    Ok(response) => Ok(response)
    Err(cause) => {
      progress.lose_response()
      record_loss()
      Err(cause)
    }
  }
}
