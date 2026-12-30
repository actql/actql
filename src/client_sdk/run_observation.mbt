///|
pub(all) struct RunReference {
  namespace_id : String
  authority_scope_cid : String
  run_definition_cid : String
}

///|
pub struct RunWaitRequest {
  until : String?
  since : Double?
}

///|
pub(all) enum RunObservationRequest {
  Status(RunReference)
  Wait(RunReference, RunWaitRequest)
  Reconcile(RunReference)
}

///|
pub(all) enum WaitRequestIssue {
  InvalidWaitInput
}

///|
pub fn make_wait_request(
  reference : RunReference,
  until : Json,
  since : Json,
) -> Result[RunObservationRequest, WaitRequestIssue] {
  let until = match until {
    Null => None
    String(value) if @wire_policy.valid_wait_condition_text(value) =>
      Some(value)
    _ => return Err(InvalidWaitInput)
  }
  let since = match since {
    Null => None
    Number(value, ..) if @wire_policy.valid_wait_revision(value) => Some(value)
    _ => return Err(InvalidWaitInput)
  }
  Ok(Wait(reference, { until, since, }))
}

///|
pub fn RunWaitRequest::until(self : RunWaitRequest) -> String? {
  self.until
}

///|
pub fn RunWaitRequest::since(self : RunWaitRequest) -> Double? {
  self.since
}

///|
/// A single reply distinguishes physical delivery, wire decoding and capture
/// of the transport's DATA. The operation's decoder supplies its own issue.
pub(all) enum ClientReplyIssue[Cause] {
  TransportFailure(ClientTransportIssue[Cause])
  UnreadableWire
  UncapturableData
}

///|
pub(all) enum ClientTransportIssue[Cause] {
  InterruptedOrUnconfirmed(Cause)
  TransportFailed(Cause)
}

///|
pub(all) struct ClientReply[Data] {
  json : Json
  presentation : Data
}

///|
pub(all) enum ClientAbort {
  Aborted
  TimedOut
}

///|
pub(all) enum RunObservationIssue[Cause] {
  InvalidRunState(@publication.RunStateWireIssue)
  StaleObservation
  ReplyFailure(ClientReplyIssue[Cause])
  WaitInterrupted(ClientAbort)
}

///|
/// The last accepted observation belongs to one SDK handle. It carries no
/// authority for a later exchange and never replaces a Host's observation.
pub struct RunObservation {
  mut latest : @publication.RunStateOrder?
}

///|
pub fn RunObservation::new() -> RunObservation {
  { latest: None, }
}

///|
fn RunObservation::admit(
  self : RunObservation,
  run : @publication.RunStateOrder,
) -> Bool {
  let mut control = run.control
  if self.latest is Some(previous) {
    if run.id != previous.id || run.revision < previous.revision {
      return false
    }
    match (previous.control, run.control) {
      (Some(before), Some(after)) =>
        if after.revision < before.revision ||
          (after.revision == before.revision && after != before) {
          return false
        }
      (Some(before), None) => control = Some(before)
      (None, _) => ()
    }
  }
  self.latest = Some({ ..run, control, })
  true
}

///|
/// One exchange per observation. Wait retains its request guard and stable
/// reply correlation. Failed admission never changes the last accepted facts.
pub async fn[Data, Cause] RunObservation::observe(
  self : RunObservation,
  request : RunObservationRequest,
  exchange : async (RunObservationRequest) -> Result[
    ClientReply[Data],
    ClientReplyIssue[Cause],
  ],
  abort : () -> ClientAbort?,
) -> Result[Data, RunObservationIssue[Cause]] {
  if request is Wait(_, _) && abort() is Some(interrupted) {
    return Err(WaitInterrupted(interrupted))
  }
  let reply = match exchange(request) {
    Ok(reply) => reply
    Err(issue) => {
      if request is Wait(_, _) &&
        issue is TransportFailure(InterruptedOrUnconfirmed(_)) &&
        abort() is Some(interrupted) {
        return Err(WaitInterrupted(interrupted))
      }
      return Err(ReplyFailure(issue))
    }
  }
  let state = match @publication.decode_run_state_wire(reply.json) {
    Ok(state) => state
    Err(issue) => return Err(InvalidRunState(issue))
  }
  if request is Wait(_, waiting) {
    guard state.wait_ready(
        waiting.since.map(revision => revision.to_int64()),
        Stable,
      )
      is Ok(true) else {
      return Err(InvalidRunState(MalformedRunState))
    }
  }
  guard self.admit(state.order()) else { return Err(StaleObservation) }
  Ok(reply.presentation)
}

///|
pub(all) enum ResultSelectionIssue {
  NameRequired
  NameNotDeclared
}

///|
/// The caller owns the admitted inventory and the meaning of each entry.
/// An explicit request needs only a keyed lookup, never a scan of all names.
pub fn[T] select_declared_result(
  selected : String?,
  names : () -> Iter[String],
  lookup : (String) -> T?,
) -> Result[(String, T), ResultSelectionIssue] {
  let name = match selected {
    Some(name) => name
    None => {
      let inventory = names()
      guard inventory.next() is Some(sole) && inventory.next() is None else {
        return Err(NameRequired)
      }
      sole
    }
  }
  match lookup(name) {
    Some(entry) => Ok((name, entry))
    None => Err(NameNotDeclared)
  }
}

///|
/// Select a Result from one admitted wait reply. Neither a nonterminal
/// observation nor unavailable Result evidence permits another operation.
pub fn select_source_query_result(
  status : String,
  next_action : () -> String,
  selected : String?,
  names : () -> FixedArray[String],
  result_state : (String) -> String?,
) -> Result[String, String] {
  match status {
    "succeeded" => ()
    "failed" | "cancelled" => return Err("ExecutionUnsuccessful")
    "waiting_checkpoint" | "needs_reconciliation" =>
      return Err("ExecutionBlocked")
    _ =>
      return Err(
        if next_action() == "reconcile_run" {
          "ExecutionBlocked"
        } else {
          "ExecutionPending"
        },
      )
  }
  match select_declared_result(selected, () => names().iter(), result_state) {
    Err(NameRequired) => Err("ResultSelectionRequired")
    Err(NameNotDeclared) => Err("UnknownResultName")
    Ok((name, "available")) => Ok(name)
    Ok(_) => Err("ResultUnavailable")
  }
}
