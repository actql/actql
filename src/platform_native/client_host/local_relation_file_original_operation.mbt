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
// One original Read validates the Run and Account for a synchronous response
// census. Each retained child still checks its own RowRun and transport, with
// no new Journal read while this exact flight is borrowed.
fn NativeLocalRelationOriginalAccess::keyed_response_read_scope(
  self : Self,
  journal : NativeLocalJournalCapture,
  start : NativeClientWorkFirstStart,
  owner_current~ : () -> Bool = () => true,
  outside_read~ : () -> Bool = () => true,
) -> (() -> Bool, (() -> Unit) -> Bool) {
  let borrowed : Ref[NativeLocalJournalOriginalResources?] = Ref(None)
  let borrowed_current = (original : NativeLocalJournalOriginalResources) => {
    owner_current() &&
    journal.original_resources is Some(active) &&
    physical_equal(active, original) &&
    self.base.operation.bridge is Some(bridge) &&
    self.base.matches_original_read_flight(original, bridge) &&
    journal.check_original_read_lifetime() is Ok(_)
  }
  let current = () => {
    if borrowed.val is Some(original) {
      return borrowed_current(original)
    }
    owner_current() &&
    outside_read() &&
    self.require_start_current(start, observe_fresh_run=true) is Ok(_)
  }
  let with_read = (observe : () -> Unit) => {
    guard borrowed.val is None && owner_current() && outside_read() else {
      return false
    }
    self.base.with_start_current(
      start,
      () => {
        guard journal.original_resources is Some(original) &&
          borrowed_current(original) else {
          return false
        }
        borrowed.val = Some(original)
        defer {
          borrowed.val = None
        }
        observe()
        borrowed_current(original)
      },
      source=self.source,
      observe_fresh_run=true,
    )
    is Ok(true) &&
    owner_current() &&
    outside_read()
  }
  (current, with_read)
}
