///|
/// Narrow return facts from the same already-admitted Live Result delivery.
/// Retained by the existing first delivery until payload retirement.
struct ClientLocalSDKLiveReturn {
  key : ClientJournalPhysicalKey
  revision : Int64
  body_bytes : Int64
  expires_at_ms : Int64
}

///|
#derive(Debug, Eq)
pub(all) enum ClientLocalSDKLiveReturnIssue[E] {
  Physical(E)
  InvalidClock
  Expired
  ChangedRun
}

///|
/// Retain only the original Run coordinates and admitted finite deadline.
pub fn retain_client_local_sdk_live_return(
  snapshot : ClientSavedSubmissionSnapshot,
  policy : ClientLocalRunPolicyOriginal,
) -> ClientLocalSDKLiveReturn? {
  guard snapshot.inspection is Some(inspection) &&
    snapshot.run is Some(row) &&
    client_local_run_policy_original_run_dependencies(
      policy,
      inspection.request,
      inspection.definition,
    )
    is Ok(_) &&
    local_run_policy_original_cid(row.key) &&
    row.revision >= 0L &&
    row.body.length() > 0 &&
    row.body.length() <= 262144 &&
    @values.timestamp_epoch_milliseconds(
      client_local_run_policy_original_read_expires_at(policy),
    )
    is Some(expires_at_ms) else {
    return None
  }
  Some({
    key: { namespace_name: "client_runs", key: row.key, },
    revision: row.revision,
    body_bytes: row.body.length().to_int64(),
    expires_at_ms,
  })
}

///|
fn[E] check_client_local_sdk_live_return_clock(
  original : ClientLocalSDKLiveReturn,
  clock : (ClientJournalPhysicalClock) -> Result[Int64, E],
) -> Result[Unit, ClientLocalSDKLiveReturnIssue[E]] {
  match clock(UnixMilliseconds) {
    Err(issue) => Err(Physical(issue))
    Ok(now) if now < 0L || now > 253402300799999L => Err(InvalidClock)
    Ok(now) if now >= original.expires_at_ms => Err(Expired)
    Ok(_) => Ok(())
  }
}

///|
/// Observe the selected Run header between fresh clock samples on the
/// caller's original synchronous Read. The Host supplies raw physical facts.
pub fn[E] observe_client_local_sdk_live_return(
  original : ClientLocalSDKLiveReturn,
  clock : (ClientJournalPhysicalClock) -> Result[Int64, E],
  header : (ClientJournalPhysicalReadTarget) -> Result[
    ClientJournalPhysicalHeader?,
    E,
  ],
) -> Result[Unit, ClientLocalSDKLiveReturnIssue[E]] {
  match check_client_local_sdk_live_return_clock(original, clock) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match header(ReadKey(original.key)) {
    Err(issue) => return Err(Physical(issue))
    Ok(Some(header)) if header.key == original.key.key &&
      header.revision == original.revision &&
      header.body_bytes == original.body_bytes => ()
    Ok(_) => return Err(ChangedRun)
  }
  check_client_local_sdk_live_return_clock(original, clock)
}
