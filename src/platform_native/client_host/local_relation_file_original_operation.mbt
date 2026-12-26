///|
// Only Row Work retains this wrapper. The existing Values access record and
// its SourceFree current/fence closure shapes remain unchanged. This is a
// closed original-purpose projection, never another routing or Account owner.
priv struct NativeLocalRelationOriginalAccess {
  base : NativeLocalValuesOriginalAccess
  source : NativeLocalWorkSourceOriginal
}

///|
fn NativeLocalRelationOriginalAccess::current(
  self : NativeLocalRelationOriginalAccess,
) -> Bool {
  self.base.current(source=self.source)
}

///|
fn NativeLocalRelationOriginalAccess::lookup(
  self : NativeLocalRelationOriginalAccess,
) -> Result[NativeClientRunLookup, NativeClientValuesWorkIssue] {
  self.base.lookup(source=self.source)
}

///|
fn NativeLocalRelationOriginalAccess::claim(
  self : NativeLocalRelationOriginalAccess,
) -> Result[NativeClientWorkFirstStart, NativeClientValuesWorkIssue] {
  self.base.claim(source=self.source)
}

///|
fn NativeLocalRelationOriginalAccess::require_start_current(
  self : NativeLocalRelationOriginalAccess,
  start : NativeClientWorkFirstStart,
  observe_fresh_run~ : Bool = false,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  self.base.require_start_current(start, source=self.source, observe_fresh_run~)
}

///|
fn NativeLocalRelationOriginalAccess::require_execution_current(
  self : NativeLocalRelationOriginalAccess,
  start : NativeClientWorkFirstStart,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  match self.base.require_execution_scope() {
    Ok(_) => self.require_start_current(start, observe_fresh_run=true)
    Err(issue) => Err(issue)
  }
}

///|
/// Drive the exact capture under its original Resource owner. Charge each
/// completed bounded advance to the observation interval. On completion,
/// freshly observe the Run before handing the acquired capture onward.
fn NativeLocalRelationOriginalAccess::advance_file_acquisition(
  self : Self,
  start : NativeClientWorkFirstStart,
  source : @row_file.NativeRelationFileCapture,
  definition : @publication.PublicationContract,
  quantum : Int32,
  max_rounds : Int32,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  let observe_start = if self.base.operation.receiver.capture.installed_run_observation()
    is Some(observer) &&
    @publication.run_definition_namespace(definition) is Some(namespace_id) {
    let key : @sqlite.NativeJournalObservationKey = {
      namespace_id,
      authority_scope_cid: @host.client_request_authority_scope_cid(
        start.request,
      ),
      definition_cid: start.definition_cid,
    }
    Some(() => (observer.emit)(key, ObservedSourceAttemptStarted))
  } else {
    None
  }
  let interval = @local.whole_file_current_work()
  // A Live Account callback or a delegated Source has to be checked at
  // every original advance. An installed authority with neither can use
  // the existing durable observation interval after transport closes.
  let stable_authority = self.base.configured_https is None &&
    self.base.source_delegation is None
  let mut remaining = interval
  let mut transport_observed = false
  let mut round = 0
  while round < max_rounds {
    let finished_transport = !transport_observed && source.transport_finished()
    let due = remaining == 0 || finished_transport
    match self.require_start_current(start, observe_fresh_run=due) {
      Err(issue) => return Err(OriginalOperation(issue))
      Ok(_) => ()
    }
    if due {
      remaining = interval
      transport_observed = transport_observed || finished_transport
    }
    // Only the synchronous key cursor can consume a larger slice. Retain the
    // original round budget and the next durable observation boundary.
    while round < max_rounds {
      let (checking_keys, before) = source.key_progress()
      let batch = if checking_keys &&
        stable_authority &&
        transport_observed &&
        quantum > 0 {
        Int32::max(1, Int32::min(max_rounds - round, remaining / quantum))
      } else {
        1
      }
      let advanced = source.advance(quantum * batch)
      // The first successful advance opened the physical input. Queue its
      // fact on the original Journal; delivery happens after the loan returns.
      if round == 0 && advanced is Ok(_) && observe_start is Some(observe) {
        observe()
      }
      match advanced {
        Err(failure) => return Err(RelationFile(failure.issue()))
        Ok(true) =>
          return self
            .require_start_current(start, observe_fresh_run=true)
            .map_err(issue => OriginalOperation(issue))
        Ok(false) => {
          let used = if batch == 1 {
            1
          } else {
            let (_, after) = source.key_progress()
            Int32::max(
              1,
              ((after - before + quantum.to_int64() - 1L) / quantum.to_int64()).to_int(),
            )
          }
          remaining -= Int32::min(remaining, quantum * used)
          // The installed test pauses after opening and reading the original.
          if round == 1 {
            native_file_work_observe(6)
          }
          round += used
          if !stable_authority || !transport_observed || remaining == 0 {
            break
          }
        }
      }
    }
  }
  Err(Configuration)
}
