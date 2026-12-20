///|
/// Store the original delivery alongside the newly admitted intent using
/// the Coordinator's existing Write. This does not commit that Write or
/// authorize delivery. A failed insert leaves rollback with the Write owner.
pub fn insert_coordinator_dispatch_delivery_in_original_write(
  write : @sqlite.NativeStoreWrite,
  admission : @remote.CoordinatorDispatchIntentAdmission,
  delivery : String,
) -> Result[Unit, NativeRemoteJournalIssue] {
  if @remote.coordinator_dispatch_intent_kind(admission) != @remote.NewDispatch {
    return Err(StateCollision)
  }
  original_coordinator_transaction(write.read_access()).bind(_ => {
    let request = @remote.coordinator_dispatch_admission_request(admission)
    let original = @remote.coordinator_delivery_envelope_json(request, delivery)
    let history = @remote.coordinator_dispatch_admission_durable_json(admission)
    let attempt = @remote.dispatch_request_attempt_identity(request)
    match (attempt, history, original) {
      (Ok(attempt), Ok(history), Ok(original)) =>
        write
        .insert("coordinator_dispatch", attempt, @utf8.encode(history))
        .bind(_ => {
          write.insert(
            "coordinator_dispatch_delivery",
            attempt,
            @utf8.encode(original),
          )
        })
        .map(_ => ())
        .map_err(issue => Physical(issue))
      (Err(issue), _, _) | (_, Err(issue), _) | (_, _, Err(issue)) =>
        Err(Protocol(issue))
    }
  })
}

///|
fn original_coordinator_transaction(
  read : @sqlite.NativeStoreRead,
) -> Result[Unit, NativeRemoteJournalIssue] {
  match read.transaction_active() {
    Ok(true) => Ok(())
    Ok(false) =>
      Err(Physical(@sqlite.Physical("Coordinator transaction inactive")))
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn coordinator_original_delivery_bytes(
  read : @sqlite.NativeStoreRead,
  attempt : String,
) -> Result[Bytes, NativeRemoteJournalIssue] {
  match read.read("coordinator_dispatch_delivery", attempt) {
    Ok(row) => Ok(row.body)
    Err(@sqlite.NotFound) => Err(MissingDispatch)
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Read the exact accepted attempt and its original immutable delivery on the
/// Coordinator's already entered Store Read. The caller owns that transaction
/// and supplies the request it selected. This operation does not start or
/// finish a transaction, change live execution state, or grant Site authority.
pub fn read_coordinator_dispatch_delivery_in_original_read(
  read : @sqlite.NativeStoreRead,
  coordinator : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
) -> Result[(String, String), NativeRemoteJournalIssue] {
  read_original_coordinator_delivery(read, coordinator, request).map(pair => {
    (@remote.durable_coordinator_dispatch_record_json(pair.0), pair.1)
  })
}

///|
/// Read the saved dispatch and the current history from one Coordinator
/// transaction. The input route and authorization still belong to the Run.
pub fn read_coordinator_consumer_in_original_read(
  read : @sqlite.NativeStoreRead,
  coordinator : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
) -> Result[
  (@remote.RemotePollDispatch, @remote.CoordinatorDispatchIntentRecord),
  NativeRemoteJournalIssue,
] {
  read_original_coordinator_delivery(read, coordinator, request).bind(value => {
    let (durable, _, delivery) = value
    @remote.restore_durable_coordinator_dispatch_record(coordinator, durable)
    .map(record => (delivery, record))
    .map_err(issue => Protocol(issue))
  })
}

///|
fn read_original_coordinator_delivery(
  read : @sqlite.NativeStoreRead,
  coordinator : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
) -> Result[
  (@remote.DurableCoordinatorDispatchRecord, String, @remote.RemotePollDispatch),
  NativeRemoteJournalIssue,
] {
  read_original_coordinator_history(read, coordinator, request).bind(pair => {
    let (attempt, history) = pair
    coordinator_original_delivery_bytes(read, attempt).bind(body => {
      let wire = @utf8.decode(body) catch { _ => return Err(StateCollision) }
      @remote.admit_coordinator_delivery_envelope(request, wire)
      .map(delivery => (history, wire, delivery))
      .map_err(issue => Protocol(issue))
    })
  })
}

///|
fn read_original_coordinator_history(
  read : @sqlite.NativeStoreRead,
  coordinator : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
) -> Result[
  (String, @remote.DurableCoordinatorDispatchRecord),
  NativeRemoteJournalIssue,
] {
  match original_coordinator_transaction(read) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // Another process can persist a different Coordinator's rows after this
  // connection opens. Use the selected Coordinator's authority at this Read.
  match @remote.prepare_coordinator_dispatch_intent(coordinator, request) {
    Ok(_) => ()
    Err(issue) => return Err(Protocol(issue))
  }
  let attempt = match @remote.dispatch_request_attempt_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let row = match read.read("coordinator_dispatch", attempt) {
    Ok(row) => row
    Err(@sqlite.NotFound) => return Err(MissingDispatch)
    Err(issue) => return Err(Physical(issue))
  }
  let history = match
    @remote.admit_durable_coordinator_dispatch_record(row.body) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  if @remote.durable_coordinator_dispatch_record_request_identity(history) !=
    @remote.dispatch_request_identity(request) ||
    @remote.durable_coordinator_dispatch_record_revision(history).to_int64() !=
    row.revision {
    return Err(StateCollision)
  }
  Ok((attempt, history))
}

///|
/// Refresh the current record of a producer whose original delivery is already
/// admitted. This comparison observes the original Coordinator transaction.
pub fn read_current_coordinator_dispatch_in_original_read(
  read : @sqlite.NativeStoreRead,
  coordinator : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
) -> Result[@remote.CoordinatorDispatchIntentRecord, NativeRemoteJournalIssue] {
  read_original_coordinator_history(read, coordinator, request).bind(pair => {
    @remote.restore_durable_coordinator_dispatch_record(coordinator, pair.1).map_err(issue => {
        Protocol(issue)
      },
    )
  })
}

///|
/// Stage the initial send barrier on the same Write that reads the original
/// attempt and envelope. The owner may offer these exact bytes only after
/// confirmed COMMIT and return of that Write. An existing outcome must go
/// through the Site's authenticated observation before any retransmission.
pub fn claim_coordinator_initial_delivery_in_original_write(
  write : @sqlite.NativeStoreWrite,
  coordinator : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
  authority : String,
  destination : @remote.RemoteRetainedInputDestination,
  authorization_current : Bool,
  cancellation_requested : Bool,
  expected_delivery~ : String? = None,
) -> Result[String?, NativeRemoteJournalIssue] {
  let scope = @remote.dispatch_request_execution_scope(request)
  if scope[2] != destination.runtime_bundle_cid {
    return Err(Protocol(ForeignSite))
  }
  let (current, wire, _) = match
    read_original_coordinator_delivery(
      write.read_access(),
      coordinator,
      request,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if expected_delivery is Some(expected) && wire != expected {
    return Err(StateCollision)
  }
  let record = match
    @remote.restore_durable_coordinator_dispatch_record(coordinator, current) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match
    @remote.coordinator_initial_delivery_eligible(
      record,
      request,
      authority,
      destination.site_key,
      destination.site_generation,
      authorization_current,
      cancellation_requested,
      true,
    ) {
    Ok(true) => ()
    Ok(false) => return Ok(None)
    Err(issue) => return Err(Protocol(issue))
  }
  let transition = match @remote.prepare_coordinator_outcome_unknown(record) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  stage_original_coordinator_transition(write, current, transition).map(_ => {
    Some(wire)
  })
}

///|
/// Observe the exact attempt in the already entered Read. This also supports
/// resolving an unknown Write return without accepting or resending a dispatch.
pub fn read_coordinator_dispatch_observation_in_original_read(
  read : @sqlite.NativeStoreRead,
  coordinator : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
) -> Result[RecoveredCoordinatorDispatch, NativeRemoteJournalIssue] {
  let (durable, _, _) = match
    read_original_coordinator_delivery(read, coordinator, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key = match
    @remote.durable_coordinator_dispatch_record_attempt_identity(durable) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  restore_coordinator_dispatch_observation(coordinator, key, durable)
}

///|
fn restore_coordinator_dispatch_observation(
  coordinator : @remote.CoordinatorDispatchJournal,
  key : String,
  durable : @remote.DurableCoordinatorDispatchRecord,
) -> Result[RecoveredCoordinatorDispatch, NativeRemoteJournalIssue] {
  @remote.restore_durable_coordinator_dispatch_record(coordinator, durable)
  .map_err(issue => Protocol(issue))
  .map(record => {
    key,
    record,
    evidence: @remote.durable_coordinator_dispatch_record_evidence(durable),
    subject: @remote.durable_coordinator_dispatch_record_subject(durable),
    measurement: @remote.durable_coordinator_dispatch_record_measurement(
      durable,
    ),
    source_observation: @remote.durable_coordinator_dispatch_record_source_observation(
      durable,
    ),
  })
}

///|
pub(all) enum CoordinatorResponseAdmission {
  ExecutionObservation
  OutputReleaseObservation
  CancellationCleanupObservation
}

///|
/// Stage an authenticated Site response on the original Coordinator Write.
/// Only its owner can confirm COMMIT and commit the returned in-memory
/// transition. Exact replay keeps the prior revision.
pub fn stage_coordinator_dispatch_response_in_original_write(
  write : @sqlite.NativeStoreWrite,
  coordinator : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
  response : @remote.RemoteDispatchResponse,
  admission~ : CoordinatorResponseAdmission = ExecutionObservation,
) -> Result[
  (
    @remote.CoordinatorDispatchIntentRecord,
    @remote.CoordinatorDispatchTransition,
  ),
  NativeRemoteJournalIssue,
] {
  let (current, _, _) = match
    read_original_coordinator_delivery(
      write.read_access(),
      coordinator,
      request,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let record = match
    @remote.restore_durable_coordinator_dispatch_record(coordinator, current) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let response = match admission {
    CancellationCleanupObservation =>
      match @remote.remote_dispatch_cancellation_cleanup_status(response) {
        Ok(value) => value
        Err(issue) => return Err(Protocol(issue))
      }
    ExecutionObservation | OutputReleaseObservation => response
  }
  let observation = match admission {
    OutputReleaseObservation =>
      @remote.prepare_coordinator_output_release_observation(record, response)
    ExecutionObservation | CancellationCleanupObservation =>
      @remote.prepare_coordinator_response_observation(record, response)
  }
  let transition = match observation {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  stage_original_coordinator_transition(
    write,
    current,
    transition,
    response=Some(response),
  ).map(_ => (record, transition))
}

///|
fn stage_original_coordinator_transition(
  write : @sqlite.NativeStoreWrite,
  current : @remote.DurableCoordinatorDispatchRecord,
  transition : @remote.CoordinatorDispatchTransition,
  response~ : @remote.RemoteDispatchResponse? = None,
) -> Result[Unit, NativeRemoteJournalIssue] {
  let body = match
    @remote.coordinator_dispatch_transition_durable_json(
      current,
      transition,
      evidence=response.bind(@remote.remote_dispatch_response_evidence),
      subject=response.bind(@remote.remote_dispatch_response_subject),
      measurement=response.bind(@remote.remote_dispatch_response_measurement),
      source_observation=response.bind(
        @remote.remote_dispatch_response_source_observation,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  if @remote.coordinator_dispatch_transition_is_replay(transition) {
    return if body == @remote.durable_coordinator_dispatch_record_json(current) {
      Ok(())
    } else {
      Err(StateCollision)
    }
  }
  let key = match
    @remote.coordinator_dispatch_transition_attempt_identity(transition) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let expected = @remote.coordinator_dispatch_transition_expected_revision(
    transition,
  ).to_int64()
  match
    write.compare_exchange(
      "coordinator_dispatch",
      key,
      expected,
      @utf8.encode(body),
    ) {
    Ok(revision) if revision == expected + 1L => Ok(())
    Ok(_) | Err(@sqlite.Collision) => Err(StateCollision)
    Err(issue) => Err(Physical(issue))
  }
}
