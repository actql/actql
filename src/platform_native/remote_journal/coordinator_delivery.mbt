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
  coordinator_original_delivery_bytes(read, attempt).bind(body => {
    let wire = @utf8.decode(body) catch { _ => return Err(StateCollision) }
    @remote.coordinator_delivery_envelope_json(request, wire)
    .map(original => {
      (@remote.durable_coordinator_dispatch_record_json(history), original)
    })
    .map_err(issue => Protocol(issue))
  })
}
