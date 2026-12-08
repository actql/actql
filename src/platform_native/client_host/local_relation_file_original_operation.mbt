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
  self.base.in_original_read(
    (operations, current) => {
      let journal = self.base.host.journal
      // A different Local connection can commit cancellation during this
      // File Work. The command's retained Run is only a snapshot.
      if observe_fresh_run {
        journal.invalidate_operation_run()
      }
      start
      .require_current(
        journal,
        self.base.request,
        current,
        reads=Some(operations.reads),
      )
      .map_err(issue => Start(issue))
    },
    source=self.source,
  )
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
  let mut remaining = interval
  let mut transport_observed = false
  for round in 0..<max_rounds {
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
      }
    }
  }
  Err(Configuration)
}
