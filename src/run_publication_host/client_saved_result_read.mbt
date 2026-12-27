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
    drive_saved_result(request, journal, material, sink, clock, cancelled)
  }).unwrap_or(Err(SavedResultCancelled)) catch {
    cause => Err(SavedResultExecutionFailure(cause))
  }
}

///|
/// Settle a delivered Result or its failed terminal record using only the
/// original terminal handle. A failed read keeps its primary error. When
/// settlement remains pending, its caller can return the same handle on close.
pub async fn[Cause] finish_client_saved_result_read(
  initial : Result[SavedResultCompletion, ClientSavedResultReadIssue[Cause]],
) -> Result[SavedResultCompletion, ClientSavedResultReadIssue[Cause]] noraise {
  try {
    match initial {
      Err(SavedResultCompletionUnrecorded(primary, _, original)) =>
        match original.retry_write() {
          Ok(value) => Ok(value)
          Err(issue) if !(original.pending)() => Err(issue)
          Err(issue) =>
            Err(SavedResultCompletionUnrecorded(primary, Some(issue), original))
        }
      Err(
        SavedResultFailureUnrecorded(
          primary,
          SavedResultCommitUnknown(SavedResultTerminalWrite, _, _),
          Some(original),
        ),
      ) =>
        match original.retry_write() {
          Ok(_) => Err(primary)
          Err(issue) => {
            let cleanup = if (original.pending)() {
              Some(original)
            } else {
              None
            }
            Err(SavedResultFailureUnrecorded(primary, issue, cleanup))
          }
        }
      reply => reply
    }
  } catch {
    // No observation was confirmed. Keep the original result and its handle.
    _ => initial
  }
}

///|
priv struct SavedResultWriteFailure[Attempt, Cause] {
  issue : ClientSavedResultReadIssue[Cause]
  attempt : Attempt?
  retry_terminal : Bool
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
  SavedResultWriteFailure[Attempt, Cause],
] {
  match outcome {
    Committed(mark) => Ok((mark, FirstDelivery))
    Conflict(issue) | DefinitelyNotCommitted(issue) | Unavailable(issue) =>
      Err({ issue, attempt: None, retry_terminal: false, })
    OutcomeUnknown(attempt, cause) => {
      let issue = SavedResultCommitUnknown(phase, attempt_id, cause)
      guard attempt is Some(attempt) else {
        return Err({ issue, attempt: None, retry_terminal: false, })
      }
      let predecessor = Ref(false)
      let observed = (journal.read_attempt)(
        attempt,
        ObserveSavedResultWrite(mark, plan.mutations),
        reply => {
          guard reply.original is SavedResultWriteOriginal(rows) else {
            return false
          }
          if matches_saved_result_successor(plan.mutations, rows) {
            return true
          }
          predecessor.val = phase is SavedResultTerminalWrite &&
            matches_saved_result_terminal_predecessor(plan, rows)
          predecessor.val
        },
      ) catch {
        _ =>
          return Err({ issue, attempt: Some(attempt), retry_terminal: false, })
      }
      // A lookup can finish the terminal response. Delivery cannot resume after a lost START response.
      match observed {
        Ok(true) if predecessor.val =>
          Err({ issue, attempt: None, retry_terminal: true, })
        Ok(true) if phase is SavedResultTerminalWrite =>
          Ok((None, RecoveredDeliveryCommit))
        Ok(_) => Err({ issue, attempt: None, retry_terminal: false, })
        Err(_) => Err({ issue, attempt: Some(attempt), retry_terminal: false, })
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
      change.successor_revision() == row.revision &&
      row.body == change.body) {
      return false
    }
  }
  true
}

///|
fn matches_saved_result_terminal_predecessor(
  plan : ClientJournalPhysicalWritePlan,
  rows : FixedArray[ClientJournalPhysicalRow?],
) -> Bool {
  guard plan.guards.length() == 1 &&
    (plan.mutations.length() == 2 || plan.mutations.length() == 3) &&
    rows.length() == plan.mutations.length() else {
    return false
  }
  let { namespace_name, row: original, } = plan.guards[0]
  guard namespace_name == @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE else {
    return false
  }
  let mut head_matched = false
  for i, change in plan.mutations {
    if change.expected_revision is Some(revision) {
      guard !head_matched &&
        change.target.namespace_name == namespace_name &&
        change.target.key == original.key &&
        revision == original.revision &&
        rows[i] is Some(row) &&
        row.key == original.key &&
        row.revision == original.revision &&
        row.body == original.body else {
        return false
      }
      head_matched = true
    } else {
      guard change.target.namespace_name ==
        @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE &&
        rows[i] is None else {
        return false
      }
    }
  }
  head_matched
}

///|
fn[Cause] check_saved_result_before_send(
  sample_time : () -> Result[String, ClientSavedResultReadIssue[Cause]],
  grant : @publication.PublicationContract,
) -> Result[Unit, ClientSavedResultReadIssue[Cause]] {
  sample_time().bind(at => {
    if @publication.result_read_grant_valid_at(grant, at) {
      Ok(())
    } else {
      Err(SavedResultIssuanceFailure(DeliveryIssuanceExpiredGrant))
    }
  })
}

///|
async fn[Evidence, Cause] transfer_saved_result(
  request : ClientSavedResultReadRequest,
  start : ClientSavedResultStart[Evidence],
  material : ClientSavedResultMaterialPort[Evidence, Cause],
  sink : ClientSavedResultSink[Cause],
  sample_time : () -> Result[String, ClientSavedResultReadIssue[Cause]],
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
      // Check after hashing and before invoking the sink. Once the sink
      // acknowledges bytes, the original authority applies until settlement.
      if offset == 0L &&
        check_saved_result_before_send(sample_time, start.grant) is Err(issue) {
        ignore(progress.observe_failure(OfferNotInvoked))
        return Err(issue)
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
async fn[Mark, Evidence, Attempt, Cause] drive_saved_result(
  request : ClientSavedResultReadRequest,
  journal : ClientSavedResultJournal[Mark, Evidence, Attempt, Cause],
  material : ClientSavedResultMaterialPort[Evidence, Cause],
  sink : ClientSavedResultSink[Cause],
  clock : ClientSavedResultClock[Cause],
  cancelled : () -> Bool,
) -> Result[SavedResultCompletion, ClientSavedResultReadIssue[Cause]] {
  let observed_at : Ref[Result[String, ClientSavedResultReadIssue[Cause]]?] = Ref(
    None,
  )
  let accept_time = @publication.bind_result_access_clock()
  let invalid_time : ClientSavedResultReadIssue[Cause] = SavedResultIssuanceFailure(
    DeliveryIssuanceContract(InvalidField("observed_at")),
  )
  let failure_tail = Ref(None)
  let limits = request.limits
  fn sample_time() -> Result[String, ClientSavedResultReadIssue[Cause]] {
    (clock.read)()
    .map_err(cause => SavedResultClockFailure(cause))
    .bind(at => if accept_time(at, None) { Ok(at) } else { Err(invalid_time) })
  }
  fn terminal_time() -> Result[String, ClientSavedResultReadIssue[Cause]] {
    match observed_at.val {
      Some(observed) => observed
      None => {
        let value = sample_time()
        observed_at.val = Some(value)
        value
      }
    }
  }
  @publication.drive_result_delivery_publication(
    () => {
      let at = match (clock.read)() {
        Ok(at) => at
        Err(cause) => return Err(SavedResultClockFailure(cause))
      }
      let view = match (journal.read_original)(ReadSavedResult(at)) {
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
        ConfirmSavedResult(completion) => Ok(ReturnResultDelivery(completion))
        BeginSavedResult(start) =>
          if accept_time(at, None) {
            Ok(ContinueResultDelivery((start, view.stamp)))
          } else {
            Err(invalid_time)
          }
      }
    },
    selected => {
      let (start, stamp) = selected
      let progress = match
        @publication.prepare_delivery_sink_progress(start.max_bytes) {
        Ok(value) => value
        Err(issue) => return Err(SavedResultProgressFailure(issue))
      }
      if check_saved_result_before_send(sample_time, start.grant) is Err(issue) {
        return Err(issue)
      }
      @async.protect_from_cancel(() => {
        let outcome = (journal.compare_exchange)(start.plan, start.evidence)
        confirm_saved_result_write(
          journal,
          SavedResultStartWrite,
          request.attempt_id,
          stamp,
          start.plan,
          outcome,
        )
      })
      .map(reply => {
        @publication.ContinueResultDelivery((start, reply.0, progress))
      })
      .map_err(failure => failure.issue)
    },
    delivery => {
      let (start, _, progress) = delivery
      transfer_saved_result(
        request, start, material, sink, sample_time, progress, failure_tail, cancelled,
      )
    },
    (delivery, confirmed) => {
      let (start, _, _) = delivery
      @async.handle_cancellation(() => {
        if cancelled() {
          return Err(SavedResultCancelled)
        }
        if confirmed == 0L &&
          check_saved_result_before_send(sample_time, start.grant) is Err(issue) {
          return Err(issue)
        }
        (sink.finish)().map_err(cause => SavedResultSinkFinishFailure(cause))
      }).unwrap_or(Err(SavedResultCancelled)) catch {
        cause => Err(SavedResultExecutionFailure(cause))
      }
    },
    (delivery, _) => {
      let (start, _, progress) = delivery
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
    (delivery, primary) => {
      let (start, mark, progress) = delivery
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
    (delivery, prepared, confirmed) => {
      let (start, mark, _) = delivery
      let (receipt, record, digest) = prepared
      let plan = saved_result_terminal_plan(start, record, Some(receipt))
      let (pending, write) = bind_saved_result_terminal_write(
        journal,
        request.attempt_id,
        start.evidence,
        mark,
        plan,
      )
      let attempt = start.attempt
      async fn retry() -> Result[
        SavedResultCompletion,
        ClientSavedResultReadIssue[Cause],
      ] {
        write().map(origin => {
          attempt,
          record,
          receipt,
          origin,
          confirmed,
          sha256: digest,
        })
      }
      match retry() {
        Err(issue) if pending() =>
          Err(SavedResultCompletionUnrecorded(issue, None, { retry, pending, }))
        result => result
      }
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
  let (key, revision, body) = terminal.streaming_head()
  {
    guards: [
      {
        namespace_name: @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
        row: { key, revision, body, },
      },
    ],
    mutations: saved_result_mutations(terminal.mutations()),
    exact_replacement: None,
  }
}

///|
priv enum SavedResultTerminalState[Attempt, Cause] {
  WriteSavedResultTerminal
  ObserveSavedResultTerminal(Attempt, Cause?)
  SavedResultTerminalReturned(
    Result[
      @publication.ResultDeliveryCompletionOrigin,
      ClientSavedResultReadIssue[Cause],
    ],
  )
}

///|
fn[Mark, Evidence, Attempt, Cause] bind_saved_result_terminal_write(
  journal : ClientSavedResultJournal[Mark, Evidence, Attempt, Cause],
  attempt_id : String,
  evidence : Evidence,
  mark : Mark?,
  plan : ClientJournalPhysicalWritePlan,
) -> (
  () -> Bool,
  async () -> Result[
    @publication.ResultDeliveryCompletionOrigin,
    ClientSavedResultReadIssue[Cause],
  ],
) {
  let phase : Ref[SavedResultTerminalState[Attempt, Cause]] = Ref(
    WriteSavedResultTerminal,
  )
  let in_flight : Ref[
    (
      @async.Cond,
      Ref[
        Result[
          Result[
            @publication.ResultDeliveryCompletionOrigin,
            ClientSavedResultReadIssue[Cause],
          ],
          Error,
        ]?,
      ],
    )?,
  ] = Ref(None)
  async fn settle() -> Result[
    @publication.ResultDeliveryCompletionOrigin,
    ClientSavedResultReadIssue[Cause],
  ] {
    let outcome = match phase.val {
      SavedResultTerminalReturned(value) => return value
      ObserveSavedResultTerminal(attempt, cause) =>
        OutcomeUnknown(Some(attempt), cause)
      WriteSavedResultTerminal => (journal.compare_exchange)(plan, evidence)
    }
    let confirmation = confirm_saved_result_write(
      journal,
      SavedResultTerminalWrite,
      attempt_id,
      mark,
      plan,
      outcome,
    )
    let confirmed = confirmation
      .map(reply => reply.1)
      .map_err(failure => failure.issue)
    phase.val = match (outcome, confirmation) {
      (DefinitelyNotCommitted(_) | Unavailable(_), _) =>
        WriteSavedResultTerminal
      (OutcomeUnknown(_, _), Err({ retry_terminal: true, .. })) =>
        WriteSavedResultTerminal
      (OutcomeUnknown(_, cause), Err({ attempt: Some(attempt), .. })) =>
        ObserveSavedResultTerminal(attempt, cause)
      (Committed(_) | Conflict(_) | OutcomeUnknown(_, _), _) =>
        SavedResultTerminalReturned(confirmed)
    }
    confirmed
  }
  async fn write() -> Result[
    @publication.ResultDeliveryCompletionOrigin,
    ClientSavedResultReadIssue[Cause],
  ] {
    @async.protect_from_cancel(() => {
      if phase.val is SavedResultTerminalReturned(value) {
        return value
      }
      // A concurrent caller retains this reply even if a later explicit
      // request starts a new observation or Write before that caller wakes.
      let result = if in_flight.val is Some((ready, reply)) {
        while reply.val is None {
          ready.wait()
        }
        reply.val.unwrap()
      } else {
        let ready = @async.Cond()
        let reply = Ref(None)
        in_flight.val = Some((ready, reply))
        let result = Ok(settle()) catch { cause => Err(cause) }
        reply.val = Some(result)
        in_flight.val = None
        ready.broadcast()
        result
      }
      match result {
        Ok(value) => value
        Err(cause) => raise cause
      }
    })
  }
  (() => !(phase.val is SavedResultTerminalReturned(_)), write)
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
  let (pending, write) = bind_saved_result_terminal_write(
    journal,
    attempt_id,
    start.evidence,
    mark,
    saved_result_terminal_plan(start, record, None),
  )
  async fn retry() -> Result[Unit, ClientSavedResultReadIssue[Cause]] {
    write().map(_ => ())
  }
  match retry() {
    Ok(_) => primary
    Err(issue) => {
      let cleanup = if pending() { Some({ retry, pending, }) } else { None }
      SavedResultFailureUnrecorded(primary, issue, cleanup)
    }
  }
}
