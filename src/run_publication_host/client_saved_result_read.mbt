///|
type SavedResultCompletion = @publication.ResultDeliveryCompletion[
  @publication.PublicationContract,
]

///|
pub async fn[Mark, Evidence, Attempt, Cause] client_read_saved_result(
  request : ClientSavedResultReadRequest,
  journal : ClientSavedResultJournal[Mark, Evidence, Attempt, Cause],
  material : ClientSavedResultMaterialPort[Evidence, Cause],
  sink : ClientSavedResultSink[Cause],
  clock : ClientSavedResultClock[Cause],
  cancelled : () -> Bool,
) -> Result[SavedResultCompletion, ClientSavedResultReadIssue[Cause]] noraise {
  @async.handle_cancellation(() => {
    if cancelled() {
      return Err(SavedResultCancelled)
    }
    if request.chunk_bytes <= 0 {
      return Err(SavedResultInvalidChunkBound)
    }
    let at = match (clock.read)() {
      Ok(at) => at
      Err(cause) => return Err(SavedResultClockFailure(cause))
    }
    let view = match (journal.read_original)(ReadSavedResult(request, at)) {
      Ok(view) => view
      Err(issue) => return Err(issue)
    }
    guard view.original is SavedResultReadOriginal(original) else {
      return Err(SavedResultOriginalMismatch)
    }
    if cancelled() || @async.is_being_cancelled() {
      return Err(SavedResultCancelled)
    }
    match original {
      ConfirmSavedResult(completion) => Ok(completion)
      BeginSavedResult(start) => {
        let progress = match
          @publication.prepare_delivery_sink_progress(start.max_bytes) {
          Ok(value) => value
          Err(issue) => return Err(SavedResultProgressFailure(issue))
        }
        let mark = match
          @async.protect_from_cancel(() => {
            let outcome = (journal.compare_exchange)(start.plan, start.evidence)
            confirm_saved_result_write(
              journal,
              SavedResultStartWrite,
              request.attempt_id,
              view.stamp,
              start.plan,
              outcome,
            )
          }) {
          Ok((mark, _)) => mark
          Err(issue) => return Err(issue)
        }
        complete_saved_result(
          request, journal, material, sink, clock, cancelled, start, mark, progress,
        )
      }
    }
  }).unwrap_or(Err(SavedResultCancelled)) catch {
    cause => Err(SavedResultExecutionFailure(cause))
  }
}

///|
async fn[Mark, Evidence, Attempt, Cause] confirm_saved_result_write(
  journal : ClientSavedResultJournal[Mark, Evidence, Attempt, Cause],
  phase : ClientSavedResultWritePhase,
  attempt_id : String,
  mark : Mark?,
  plan : ClientJournalPhysicalWritePlan,
  outcome : ClientJournalCommitObservation[
    Mark,
    Attempt,
    Cause,
    ClientSavedResultReadIssue[Cause],
  ],
) -> Result[
  (Mark?, @publication.ResultDeliveryCompletionOrigin),
  ClientSavedResultReadIssue[Cause],
] {
  match outcome {
    Committed(mark) => Ok((mark, FirstDelivery))
    Conflict(issue) | DefinitelyNotCommitted(issue) | Unavailable(issue) =>
      Err(issue)
    OutcomeUnknown(attempt, cause) => {
      let unknown = SavedResultCommitUnknown(phase, attempt_id, cause)
      guard attempt is Some(attempt) else { return Err(unknown) }
      let observed = (journal.read_attempt)(
        attempt,
        ObserveSavedResultWrite(mark, plan.mutations),
        reply => {
          reply.original is SavedResultWriteOriginal(rows) &&
          matches_saved_result_successor(plan.mutations, rows)
        },
      ) catch {
        _ => Ok(false)
      }
      // A START recovered by lookup does not reopen the fenced writer.
      if phase is SavedResultTerminalWrite && observed is Ok(true) {
        Ok((None, RecoveredDeliveryCommit))
      } else {
        Err(unknown)
      }
    }
  }
}

///|
fn matches_saved_result_successor(
  changes : FixedArray[ClientJournalPhysicalMutation],
  rows : FixedArray[ClientJournalPhysicalRow?],
) -> Bool {
  if changes.length() != rows.length() {
    return false
  }
  for i, change in changes {
    if !(rows[i] is Some(row) &&
      row.key == change.target.key &&
      row.revision == change.expected_revision.unwrap_or(-1L) + 1L &&
      row.body == change.body) {
      return false
    }
  }
  true
}

///|
async fn[Evidence, Cause] transfer_saved_result(
  request : ClientSavedResultReadRequest,
  start : ClientSavedResultStart[Evidence],
  material : ClientSavedResultMaterialPort[Evidence, Cause],
  sink : ClientSavedResultSink[Cause],
  progress : @publication.DeliverySinkProgress,
  failure_tail : Ref[Int32?],
  cancelled : () -> Bool,
) -> Result[Int64, ClientSavedResultReadIssue[Cause]] {
  if cancelled() || @async.is_being_cancelled() {
    return Err(SavedResultCancelled)
  }
  let selected = start.selected.material()
  let returned : Ref[Result[Unit, Cause]] = Ref(Ok(()))
  let delivered = @async.handle_cancellation(() => {
    let lease = match
      (material.open)(selected, request.format, start.evidence) {
      Ok(lease) => lease
      Err(cause) => return Err(SavedResultMaterialFailure(cause))
    }
    defer {
      returned.val = @async.protect_from_cancel(() => (lease.release)())
    }
    let mut rows = 0L
    let mut offset = 0L
    while true {
      if cancelled() {
        return Err(SavedResultCancelled)
      }
      let next = match (lease.read)(offset, request.chunk_bytes) {
        Err(cause) => return Err(SavedResultMaterialFailure(cause))
        Ok(next) => next
      }
      if cancelled() || @async.is_being_cancelled() {
        return Err(SavedResultCancelled)
      }
      guard next is Some(chunk) else { break }
      if chunk.bytes.is_empty() ||
        chunk.bytes.length() > request.chunk_bytes ||
        chunk.rows < 0L ||
        chunk.rows > selected.row_count - rows {
        return Err(SavedResultOriginalMismatch)
      }
      if progress.offer(chunk.bytes, false) is Err(issue) {
        return Err(SavedResultProgressFailure(issue))
      }
      match (sink.write)(chunk.bytes) {
        Ok(_) =>
          // No suspension or hashing between the acknowledgement and credit.
          match progress.confirm_chunk() {
            Ok(bytes) => offset = bytes
            Err(issue) => return Err(SavedResultProgressFailure(issue))
          }
        Err((cause, exposure)) => {
          if progress.observe_failure(exposure) is Ok((_, tail)) {
            failure_tail.val = tail
          }
          return Err(SavedResultSinkWriteFailure(cause))
        }
      }
      rows += chunk.rows
    }
    if rows != selected.row_count {
      return Err(SavedResultOriginalMismatch)
    }
    progress
    .offer(b"", true)
    .map(_ => offset)
    .map_err(issue => SavedResultProgressFailure(issue))
  }).unwrap_or(Err(SavedResultCancelled)) catch {
    cause => Err(SavedResultExecutionFailure(cause))
  }
  match returned.val {
    Ok(_) => delivered
    Err(cause) => {
      let primary = match delivered {
        Ok(_) => None
        Err(issue) => Some(issue)
      }
      Err(SavedResultMaterialReturnFailure(primary, cause))
    }
  }
}

///|
async fn[Mark, Evidence, Attempt, Cause] complete_saved_result(
  request : ClientSavedResultReadRequest,
  journal : ClientSavedResultJournal[Mark, Evidence, Attempt, Cause],
  material : ClientSavedResultMaterialPort[Evidence, Cause],
  sink : ClientSavedResultSink[Cause],
  clock : ClientSavedResultClock[Cause],
  cancelled : () -> Bool,
  start : ClientSavedResultStart[Evidence],
  mark : Mark?,
  progress : @publication.DeliverySinkProgress,
) -> Result[SavedResultCompletion, ClientSavedResultReadIssue[Cause]] {
  let observed_at : Ref[Result[String, Cause]?] = Ref(None)
  let failure_tail = Ref(None)
  let limits = request.limits
  fn terminal_time() -> Result[String, ClientSavedResultReadIssue[Cause]] {
    let at = match observed_at.val {
      Some(at) => at
      None => {
        let value = (clock.read)()
        observed_at.val = Some(value)
        value
      }
    }
    at.map_err(cause => SavedResultClockFailure(cause))
  }
  @publication.complete_result_delivery_transfer(
    () => {
      transfer_saved_result(
        request, start, material, sink, progress, failure_tail, cancelled,
      )
    },
    _ => {
      @async.handle_cancellation(() => {
        if cancelled() {
          return Err(SavedResultCancelled)
        }
        (sink.finish)().map_err(cause => SavedResultSinkFinishFailure(cause))
      }).unwrap_or(Err(SavedResultCancelled)) catch {
        cause => Err(SavedResultExecutionFailure(cause))
      }
    },
    _ => {
      let summary = match progress.confirm_finished() {
        Ok(value) => value
        Err(issue) => return Err(SavedResultProgressFailure(issue))
      }
      let digest = summary.delivered_sha256[7:].to_owned()
      terminal_time().bind(at => {
        start.selected
        .prepare_delivery_success(
          start.grant,
          start.attempt,
          start.streaming,
          summary.confirmed_bytes,
          digest,
          at,
          limits,
        )
        .map(pair => (pair.0, pair.1, digest))
        .map_err(issue => SavedResultIssuanceFailure(issue))
      })
    },
    primary => {
      let (confirmed, outstanding) = match progress.stop_unaccepted_offer() {
        Ok(value) => value
        Err(issue) =>
          return SavedResultFailureUnrecorded(
            primary,
            SavedResultProgressFailure(issue),
            None,
          )
      }
      let tail = if failure_tail.val is Some(_) {
        failure_tail.val
      } else {
        outstanding
      }
      let was_cancelled = primary
        is (SavedResultCancelled
        | SavedResultMaterialReturnFailure(Some(SavedResultCancelled), _)) ||
        cancelled()
      let state = @publication.delivery_failure_terminal_state(
        @publication.prepare_delivery_failure_terminal(was_cancelled),
      )
      let record = terminal_time().bind(at => {
        @publication.issue_delivery_record(
          start.attempt,
          Some(start.streaming),
          state,
          confirmed,
          if tail is None {
            "exact"
          } else {
            "unknown_additional"
          },
          tail.map(length => length.to_int64()),
          None,
          None,
          None,
          at,
          [],
          limits.wire_bytes,
          limits.nodes,
          limits.depth,
        ).map_err(issue => SavedResultIssuanceFailure(issue))
      })
      match record {
        Ok(record) =>
          record_saved_result_failure(
            journal,
            request.attempt_id,
            start,
            mark,
            record,
            primary,
          )
        Err(issue) => SavedResultFailureUnrecorded(primary, issue, None)
      }
    },
    (prepared, confirmed) => {
      let (receipt, record, digest) = prepared
      let plan = saved_result_terminal_plan(start, record, Some(receipt))
      @async.protect_from_cancel(() => {
        let outcome = (journal.compare_exchange)(plan, start.evidence)
        confirm_saved_result_write(
          journal,
          SavedResultTerminalWrite,
          request.attempt_id,
          mark,
          plan,
          outcome,
        ).map(reply => {
          attempt: start.attempt,
          record,
          receipt,
          origin: reply.1,
          confirmed,
          sha256: digest,
        })
      })
    },
  )
}

///|
fn[Evidence] saved_result_terminal_plan(
  start : ClientSavedResultStart[Evidence],
  record : @publication.PublicationContract,
  receipt : @publication.PublicationContract?,
) -> ClientJournalPhysicalWritePlan {
  let terminal = @publication.publication_store_terminal_proposal(
    start.attempt,
    start.streaming,
    record,
    receipt,
  )
  { guards: [], mutations: saved_result_mutations(terminal.mutations()), }
}

///|
priv enum SavedResultFailureState[Attempt, Cause] {
  WriteSavedResultFailure
  ObserveSavedResultFailure(Attempt, Cause?)
  SavedResultFailureReturned(Result[Unit, ClientSavedResultReadIssue[Cause]])
}

///|
async fn[Mark, Evidence, Attempt, Cause] record_saved_result_failure(
  journal : ClientSavedResultJournal[Mark, Evidence, Attempt, Cause],
  attempt_id : String,
  start : ClientSavedResultStart[Evidence],
  mark : Mark?,
  record : @publication.PublicationContract,
  primary : ClientSavedResultReadIssue[Cause],
) -> ClientSavedResultReadIssue[Cause] {
  let plan = saved_result_terminal_plan(start, record, None)
  let phase : Ref[SavedResultFailureState[Attempt, Cause]] = Ref(
    WriteSavedResultFailure,
  )
  async fn retry() -> Result[Unit, ClientSavedResultReadIssue[Cause]] {
    @async.protect_from_cancel(() => {
      let outcome = match phase.val {
        SavedResultFailureReturned(value) => return value
        ObserveSavedResultFailure(attempt, cause) =>
          OutcomeUnknown(Some(attempt), cause)
        WriteSavedResultFailure =>
          (journal.compare_exchange)(plan, start.evidence)
      }
      let confirmed = confirm_saved_result_write(
        journal,
        SavedResultTerminalWrite,
        attempt_id,
        mark,
        plan,
        outcome,
      ).map(_ => ())
      phase.val = match (confirmed, outcome) {
        (Ok(_), _) | (Err(_), Conflict(_) | OutcomeUnknown(None, _)) =>
          SavedResultFailureReturned(confirmed)
        (Err(_), OutcomeUnknown(Some(attempt), cause)) =>
          ObserveSavedResultFailure(attempt, cause)
        (Err(_), _) => WriteSavedResultFailure
      }
      confirmed
    })
  }
  match retry() {
    Ok(_) => primary
    Err(issue) => {
      let cleanup = if phase.val is SavedResultFailureReturned(_) {
        None
      } else {
        Some({ retry, })
      }
      SavedResultFailureUnrecorded(primary, issue, cleanup)
    }
  }
}
