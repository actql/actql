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
      // Another Local connection can commit cancellation while this File
      // Work owns Compute. The command's retained Run is only a snapshot.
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
