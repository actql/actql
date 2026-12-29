///|
pub(all) enum ClientInstalledReceivedRowsIssue {
  NotCurrent
  Read(ClientInstalledSourceReadIssue)
  Row(@row_source_host.RowHostIssue)
}

///|
/// A completed listing keeps its report; ordinary rows return the provider
/// workspace and an installed measured response keeps its exact remainder.
pub(all) enum ClientInstalledReceivedRowsWorkspace {
  RetainListing
  ReturnWorkspace(@row_source_host.RowRunResponseBorrow)
  ReturnMeasuredWorkspace(
    @row_source_host.RowRunResponseBorrow,
    @execution.ExecutionCapacity,
  )
}

///|
/// Complete the original captured rows once their physical protocol has
/// returned. Ordered sources already advanced their checked residual; the
/// final authority check and original capture are shared with every reader.
pub async fn capture_installed_received_rows(
  selected : ClientInstalledOriginalSourceRead,
  run : @row_source_host.RowRun,
  current : () -> Bool,
  yield_turn : async () -> Bool noraise,
  workspace : ClientInstalledReceivedRowsWorkspace,
  quantum~ : Int32 = 64,
  ordered~ : Bool = false,
) -> Result[@row_source_host.RowSourceCapture, ClientInstalledReceivedRowsIssue] noraise {
  if !ordered {
    match @row_source_host.begin_row_capture(run) {
      Ok(_) => ()
      Err(issue) => return Err(Row(issue))
    }
    while current() {
      match @row_source_host.advance_row_capture(run, quantum) {
        Ok((true, _)) => break
        Ok((false, _)) => if !yield_turn() { return Err(NotCurrent) }
        Err(
          InputKeys(DuplicateKey(_, _))
          | Residual(Execution(InputKey(_, DuplicateKey(_, _)))) as issue,
        ) => {
          // No reader can hand a refused key capture to Compute. The same
          // RowRun keeps any residual cleanup still needed after this turn.
          @row_source_host.close_row_run(run)
          while current() &&
                @row_source_host.cleanup_row_capture(run) is Ok(false) {
            if !yield_turn() {
              break
            }
          }
          return Err(Row(issue))
        }
        Err(issue) => return Err(Row(issue))
      }
    }
  }
  guard current() else { return Err(NotCurrent) }
  let capture : Result[_, ClientInstalledReceivedRowsIssue] = match selected {
    OriginalWholeRead(_) =>
      capture_installed_original_source_rows(selected, run).map_err(issue => {
        Read(issue)
      })
    OriginalQueryRead(_) =>
      @row_source_host.capture_row_run(run).map_err(issue => Row(issue))
    SourceOccurrenceMismatch => Err(Read(ForeignOriginal))
  }
  capture.bind(value => {
    let returned = match workspace {
      RetainListing => Ok(())
      ReturnWorkspace(borrow) =>
        @row_source_host.retire_row_run_response_workspace(borrow)
      ReturnMeasuredWorkspace(borrow, remainder) =>
        @row_source_host.complete_row_run_response_construction_capacity(
          borrow, remainder,
        )
    }
    returned.map(_ => value).map_err(issue => Row(issue))
  })
}
