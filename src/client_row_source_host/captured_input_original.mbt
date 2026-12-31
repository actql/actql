///|
/// Closed borrowed Source custody. A restored input borrows its actual receiving
/// allocation and buffer; it never acquires a RowRun or completed task identity.
struct RowCapturedInput {
  original : RowCapturedInputOriginal
}

///|
priv enum RowCapturedInputOriginal {
  Live(RowSourceCapture)
  BorrowedQuery(
    Int32,
    @planning.QueryRequirement,
    @query.CapturedInputSource,
    @resources.Ledger,
    @resources.Reservation,
    @resources.Holding,
  )
  Restored(
    RowInputAcquisition,
    RowRestoredOriginalInput,
    @query.CapturedInputSource,
    @resources.Ledger,
    @resources.Reservation,
    @resources.Holding,
    Ref[Bool],
  )
}

///|
pub fn row_capture_input(capture : RowSourceCapture) -> RowCapturedInput? {
  guard capture.run.configuration is DirectConfiguration(_) ||
    capture.run.configuration is InputConfiguration(_) else {
    return None
  }
  let value = RowCapturedInput::{ original: Live(capture), }
  if row_captured_input_source(value) is Some(_) {
    Some(value)
  } else {
    None
  }
}

///|
/// Borrow the existing query allocation. Only the original owner retires it.
pub fn borrow_query_row_capture(
  task : Int32,
  requirement : @planning.QueryRequirement,
  source : @query.CapturedInputSource,
  ledger : @resources.Ledger,
  reservation : @resources.Reservation,
  holding : @resources.Holding,
) -> RowCapturedInput? {
  let input = RowCapturedInput::{
    original: BorrowedQuery(
      task, requirement, source, ledger, reservation, holding,
    ),
  }
  guard task >= 0 && row_captured_input_source(input) is Some(_) else {
    return None
  }
  Some(input)
}

///|
pub fn row_captured_query_matches(
  input : RowCapturedInput,
  ledger : @resources.Ledger,
  task : Int32,
  requirement : @planning.QueryRequirement,
) -> Bool {
  input.original is BorrowedQuery(actual, selected, _, owner, _, holding) &&
  actual == task &&
  physical_equal(selected, requirement) &&
  physical_equal(owner, ledger) &&
  @resources.holding_available(ledger, holding)
}

///|
/// Only the existing receiving Source owner supplies these exact typed tokens.
pub fn restored_row_capture_input(
  acquisition : RowInputAcquisition,
  original : RowRestoredOriginalInput,
  source : @query.CapturedInputSource,
  ledger : @resources.Ledger,
  reservation : @resources.Reservation,
  holding : @resources.Holding,
  live : Ref[Bool],
) -> RowCapturedInput? {
  let value = RowCapturedInput::{
    original: Restored(
      acquisition, original, source, ledger, reservation, holding, live,
    ),
  }
  guard row_captured_input_source(value) is Some(_) &&
    row_captured_input_fence(value, ledger, reservation, holding, false) else {
    return None
  }
  Some(value)
}

///|
pub fn row_captured_input_source(
  value : RowCapturedInput,
) -> @query.CapturedInputSource? {
  match value.original {
    Live(capture) => {
      guard row_capture_source(capture) is Ok(source) else { return None }
      let matches = match capture.run.configuration {
        DirectConfiguration(configuration) =>
          @query.captured_source_matches_query(
            source,
            @planning.query_material_owner(
              @planning.query_requirement_material(configuration.requirement),
            ),
          )
        InputConfiguration(acquisition) =>
          @query.captured_source_matches_selected_acquisition(
            source,
            acquisition.preparation.original,
          )
        _ => false
      }
      if matches {
        Some(source)
      } else {
        None
      }
    }
    BorrowedQuery(_, requirement, source, ledger, _, holding) => {
      guard @query.captured_source_matches_query(
          source,
          @planning.query_material_owner(
            @planning.query_requirement_material(requirement),
          ),
        ) &&
        @resources.holding_available(ledger, holding) else {
        return None
      }
      Some(source)
    }
    Restored(acquisition, original, source, ledger, _, holding, live) => {
      guard live.val &&
        restored_row_original_read(original) is Some(read) &&
        @query.captured_source_matches_input_acquisition(
          source,
          acquisition.preparation.original,
        ) &&
        @query.captured_source_original_input_read(source) is Some(actual) &&
        @execution.supplied_relation_read_same_binding(read, actual) &&
        live.val &&
        original.live.val &&
        @resources.holding_available(ledger, holding) else {
        return None
      }
      Some(source)
    }
  }
}

///|
/// Borrow the live capture already retained by the input. Evidence issuers
/// still bind the capture to its own acquisition and completed observation.
pub fn row_captured_input_live_capture(
  value : RowCapturedInput,
) -> RowSourceCapture? {
  match value.original {
    Live(capture) => Some(capture)
    Restored(_, _, _, _, _, _, _) | BorrowedQuery(_, _, _, _, _, _) => None
  }
}

///|
/// Lend the actual read retained by this capture to a keyed locator.
pub fn row_captured_input_original_read(
  value : RowCapturedInput,
) -> @execution.SuppliedRelationRead? {
  match value.original {
    Live(capture) => row_capture_original_read(capture)
    Restored(_, original, _, _, _, _, _) =>
      row_captured_input_source(value).bind(_ => {
        restored_row_original_read(original)
      })
    BorrowedQuery(_, _, _, _, _, _) => None
  }
}

///|
pub fn row_captured_input_source_original(
  value : RowCapturedInput,
) -> @sourcequery.SourceAcquisition? {
  match value.original {
    Live(capture) =>
      match capture.run.configuration {
        InputConfiguration(acquisition) =>
          Some(acquisition.preparation.original)
        _ => None
      }
    BorrowedQuery(_, _, _, _, _, _) => None
    Restored(acquisition, _, _, _, _, _, _) =>
      Some(acquisition.preparation.original)
  }
}

///|
fn live_row_captured_input_allocation(
  capture : RowSourceCapture,
  physical : RowPhysical,
) -> @resources.Holding? {
  match physical.allocation {
    Unallocated => None
    RowOwned(holding) => Some(holding)
    CapturedTaskOwned(dag, task) =>
      @strategy.borrow_captured_task_source_allocation(
        dag,
        task,
        capture.source,
        physical.reservation,
      )
  }
}

///|
fn row_captured_input_pair(
  value : RowCapturedInput,
  ledger : @resources.Ledger,
) -> (@resources.Reservation, @resources.Holding)? {
  match value.original {
    Live(capture) => {
      guard !capture.run.closed &&
        capture.run.physical is Some(physical) &&
        physical_equal(physical.ledger, ledger) &&
        live_row_captured_input_allocation(capture, physical) is Some(holding) else {
        return None
      }
      Some((physical.reservation, holding))
    }
    BorrowedQuery(_, _, _, original, reservation, holding)
    | Restored(_, _, _, original, reservation, holding, _) =>
      if physical_equal(original, ledger) {
        Some((reservation, holding))
      } else {
        None
      }
  }
}

///|
// Callback-free census after ALL Source/current callbacks, including siblings.
fn row_captured_input_fence(
  value : RowCapturedInput,
  ledger : @resources.Ledger,
  reservation : @resources.Reservation,
  original : @resources.Holding,
  allow_dag : Bool,
) -> Bool {
  match value.original {
    Live(capture) => {
      guard !capture.run.closed &&
        capture.run.physical is Some(physical) &&
        physical_equal(physical.ledger, ledger) &&
        physical_equal(physical.reservation, reservation) &&
        (allow_dag || physical.allocation is RowOwned(_)) else {
        return false
      }
      live_row_captured_input_allocation(capture, physical)
      is Some(holding) &&
      physical_equal(holding, original)
    }
    BorrowedQuery(_, _, _, owner, token, holding) =>
      physical_equal(owner, ledger) &&
      physical_equal(token, reservation) &&
      physical_equal(holding, original) &&
      @resources.holding_available(ledger, holding)
    Restored(_, input, _, actual_ledger, actual_reservation, holding, live) =>
      live.val &&
      input.live.val &&
      physical_equal(actual_ledger, ledger) &&
      physical_equal(actual_reservation, reservation) &&
      physical_equal(holding, original) &&
      @resources.holding_available(ledger, holding)
  }
}
