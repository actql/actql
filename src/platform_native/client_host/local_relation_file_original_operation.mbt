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
  self.base.in_original_read(
    (_operations, current) => {
      if current() {
        Ok(())
      } else {
        Err(AuthorizationDenied)
      }
    },
    source=self.source,
  )
  is Ok(_)
}

///|
fn NativeLocalRelationOriginalAccess::lookup(
  self : NativeLocalRelationOriginalAccess,
) -> Result[NativeClientRunLookup, NativeClientValuesWorkIssue] {
  self.base.in_original_read(
    (operations, current) => {
      self.base.host.journal
      .lookup_with_reads(
        self.base.request,
        current(),
        reads=Some(operations.reads),
      )
      .map_err(issue => Journal(issue))
    },
    source=self.source,
  )
}

///|
fn NativeLocalRelationOriginalAccess::claim(
  self : NativeLocalRelationOriginalAccess,
) -> Result[NativeClientWorkFirstStart, NativeClientValuesWorkIssue] {
  self.base.in_original_read(
    (operations, current) => {
      claim_native_client_retained_work_first_start_with_operations(
        self.base.host.journal,
        self.base.request,
        current,
        operations~,
      ).map_err(issue => Start(issue))
    },
    source=self.source,
  )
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
  quantum : Int32,
  max_rounds : Int32,
) -> Result[Unit, NativeClientSourceWorkIssue] {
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
    // Keep each original capture advance and the same hard round budget.
    // Once transport has retired, share the original Read until the next
    // durable observation. Each inner advance still observes the Source owner.
    while round < max_rounds {
      match source.advance(quantum) {
        Err(failure) => return Err(RelationFile(failure.issue()))
        Ok(true) =>
          return self
            .require_start_current(start, observe_fresh_run=true)
            .map_err(issue => OriginalOperation(issue))
        Ok(false) => {
          remaining -= Int32::min(remaining, quantum)
          // The installed test pauses after opening and reading the original.
          if round == 1 {
            native_file_work_observe(6)
          }
          round += 1
          if !stable_authority || !transport_observed || remaining == 0 {
            break
          }
        }
      }
    }
  }
  Err(Configuration)
}
