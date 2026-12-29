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
  let result = finish_received_rows(
    selected, run, current, yield_turn, workspace, quantum, ordered,
  )
  match result {
    Ok(_) | Err(NotCurrent) => return result
    Err(_) => ()
  }
  // No failed capture can be handed to Compute. Only drain finite local
  // reclamation here. The read owner still checks the transport ACK and
  // returns the response and reservation, including after a lost turn.
  guard current() else { return Err(NotCurrent) }
  @row_source_host.close_row_run(run)
  while @row_source_host.row_capture_cleanup_is_local(run) &&
        @row_source_host.cleanup_row_capture(run) is Ok(false) {
    if !yield_turn() || !current() {
      return Err(NotCurrent)
    }
  }
  result
}

///|
async fn finish_received_rows(
  selected : ClientInstalledOriginalSourceRead,
  run : @row_source_host.RowRun,
  current : () -> Bool,
  yield_turn : async () -> Bool noraise,
  workspace : ClientInstalledReceivedRowsWorkspace,
  quantum : Int32,
  ordered : Bool,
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
    }
    returned.map(_ => value).map_err(issue => Row(issue))
  })
}
