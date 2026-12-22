///|
/// Read the retained output plan on the Coordinator's existing transaction.
/// The checked dispatch history remains the source of the output subject.
fn read_original_output_occurrence(
  read : @sqlite.NativeStoreRead,
  dispatch : @remote.DurableCoordinatorDispatchRecord,
  key : String,
  result_definition : String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[@remote.DurableCoordinatorOutputRecord, NativeRemoteJournalIssue] {
  let row = match read.read("native_coordinator_output", key) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Err(MissingDispatch)
    Err(issue) => return Err(Physical(issue))
  }
  @remote.admit_durable_coordinator_output_record(
    row.body,
    dispatch,
    result_definition,
    max_chunks,
    max_manifest_bytes,
    max_referenced_bytes,
  )
  .map_err(issue => Protocol(issue))
  .bind(value => {
    if @remote.durable_coordinator_output_record_revision(value).to_int64() !=
      row.revision {
      Err(StateCollision)
    } else {
      Ok(value)
    }
  })
}

///|
/// Save a Site Output Plan under the existing output occurrence on the
/// original Run's Coordinator Write. The caller must return that Write before
/// exposing the plan to Transfer. A concurrent exact replay keeps its revision.
fn stage_coordinator_output_plan_in_original_write(
  write : @sqlite.NativeStoreWrite,
  coordinator : @remote.CoordinatorDispatchJournal,
  poll : @remote.RemotePollOutput,
  plan_wire : String,
  result_definition : String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[@remote.DurableCoordinatorOutputRecord, NativeRemoteJournalIssue] {
  let read = write.read_access()
  let (_, dispatch) = match
    read_original_coordinator_history(
      read,
      coordinator,
      @remote.remote_poll_output_request(poll),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (output, plan) = match
    @remote.admit_coordinator_output_plan_for_poll(
      dispatch, poll, plan_wire, result_definition, max_chunks, max_manifest_bytes,
      max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let original = match
    @remote.prepare_durable_coordinator_output_record(output, plan) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let key = @remote.coordinator_output_occurrence_key(output)
  let body = @remote.durable_coordinator_output_record_json(original)
  match write.insert("native_coordinator_output", key, @utf8.encode(body)) {
    Ok(_) => Ok(original)
    Err(@sqlite.Collision) =>
      read_original_output_occurrence(
        read, dispatch, key, result_definition, max_chunks, max_manifest_bytes, max_referenced_bytes,
      ).bind(saved => {
        if saved.matches_plan(output, plan) {
          Ok(saved)
        } else {
          Err(StateCollision)
        }
      })
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Save the checked plan and mark unknown responsibility on one Write before
/// offering physical Output. A replay can observe its outcome without
/// receiving a second offer. The caller owns COMMIT and return.
pub fn claim_coordinator_output_plan_in_original_write(
  write : @sqlite.NativeStoreWrite,
  coordinator : @remote.CoordinatorDispatchJournal,
  poll : @remote.RemotePollOutput,
  plan_wire : String,
  result_definition : String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[
  (@remote.DurableCoordinatorOutputRecord, String?),
  NativeRemoteJournalIssue,
] {
  let durable = match
    stage_coordinator_output_plan_in_original_write(
      write, coordinator, poll, plan_wire, result_definition, max_chunks, max_manifest_bytes,
      max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (next, wire) = match
    @remote.prepare_durable_coordinator_output_offer(durable) {
    Ok(Some(value)) => value
    Ok(None) => return Ok((durable, None))
    Err(issue) => return Err(Protocol(issue))
  }
  let key = @remote.durable_coordinator_output_occurrence_key(durable)
  let revision = @remote.durable_coordinator_output_record_revision(durable)
  write
  .compare_exchange(
    "native_coordinator_output",
    key,
    revision.to_int64(),
    @utf8.encode(@remote.durable_coordinator_output_record_json(next)),
  )
  .map(_ => (next, Some(wire)))
  .map_err(issue => Physical(issue))
}

///|
/// Match the already offered plan and verify the receiver's seal on the same
/// Write before recording the result. The ACK is usable only after COMMIT.
pub fn[Issue] stage_coordinator_output_report_in_original_write(
  write : @sqlite.NativeStoreWrite,
  coordinator : @remote.CoordinatorDispatchJournal,
  request : @remote.DispatchRequest,
  expected : @remote.DurableCoordinatorOutputRecord,
  body : String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
  verify_payload : (
    @payload.PublicationPayloadRequest,
    String,
    @transfer.RemoteTransferRequest,
    String,
  ) -> Result[Unit, Issue],
  map_journal_issue : (NativeRemoteJournalIssue) -> Issue,
) -> Result[String, Issue] {
  let read = write.read_access()
  let (_, dispatch) = match
    read_original_coordinator_history(read, coordinator, request) {
    Ok(value) => value
    Err(issue) => return Err(map_journal_issue(issue))
  }
  let definition = @remote.durable_coordinator_output_publication_facts(
      expected,
    ).result_definition_cid
  let key = @remote.durable_coordinator_output_occurrence_key(expected)
  let current = match
    read_original_output_occurrence(
      read, dispatch, key, definition, max_chunks, max_manifest_bytes, max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(map_journal_issue(issue))
  }
  if !current.same_plan(expected) {
    return Err(map_journal_issue(StateCollision))
  }
  let (next, digest, transfer, transfer_reply, ack) = match
    @remote.prepare_durable_coordinator_output_report(current, body) {
    Ok(value) => value
    Err(issue) => return Err(map_journal_issue(Protocol(issue)))
  }
  guard next is Some(next) else { return Ok(ack) }
  verify_payload(
    @remote.durable_coordinator_output_payload_request(current),
    digest,
    transfer,
    transfer_reply,
  ).bind(_ => {
    let revision = @remote.durable_coordinator_output_record_revision(current)
    write
    .compare_exchange(
      "native_coordinator_output",
      key,
      revision.to_int64(),
      @utf8.encode(@remote.durable_coordinator_output_record_json(next)),
    )
    .map(_ => ack)
    .map_err(issue => map_journal_issue(Physical(issue)))
  })
}
