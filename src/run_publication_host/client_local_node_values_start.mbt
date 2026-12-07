///|
/// The same live pending caller's first accepted Values Run. This observation
/// precedes the existing async authorization and supplies no dispatch grant.
struct ClientLocalNodeValuesPendingStart {
  first : ClientLocalNodeValuesFirstWrite
  submission : ClientJournalPhysicalRow
}

///|
struct ClientLocalNodeValuesStartStep {
  pending : ClientLocalNodeValuesPendingStart
  physical : Bool
  before : ClientJournalPhysicalRow
  submission : ClientJournalPhysicalRow
  body : Bytes
}

///|
struct ClientLocalNodeValuesObservedStartStep {
  selected : ClientLocalNodeValuesStartStep
  row : ClientJournalPhysicalRow
  submission : ClientJournalPhysicalRow
}

///|
/// Read the output inventory from the same captured Task compilation.
pub fn ClientLocalNodeValuesStartStep::captured_result_names(
  self : Self,
  definition : @publication.PublicationContract,
) -> Array[String] {
  let original = self.pending.first.original
  guard self.physical &&
    @publication.publication_contract_identity(original.definition) ==
    @publication.publication_contract_identity(definition) &&
    original.captured_task_materials is Some(material) else {
    return []
  }
  client_compiled_run_result_names(material.compiled)
}

///|
pub(all) enum ClientLocalNodeValuesStartIssue[E] {
  Observation(E)
  Start(ClientRunStartIssue)
  RequestCancelled
  ChangedOriginal
  Encoding(ClientJournalEncodingIssue)
}

///|
pub fn[E] read_client_local_node_values_pending_start(
  first : ClientLocalNodeValuesFirstWrite,
  reference : ClientSubmissionReferenceRecord,
  requested : ClientRequestIdentity,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
) -> Result[ClientLocalNodeValuesPendingStart, E] {
  if client_request_identity_relation(requested, first.original.request) !=
    SameRequest ||
    !client_local_node_values_first_write_matches_reference(first, reference) {
    return Err(custody_lost)
  }
  read_node_values_start_submission(
    first,
    first.original.preparing,
    0L,
    read,
    fund_submission,
    custody_lost,
  ).bind(submission => {
    confirm_node_values_first_run_rows(first, read, custody_lost).map(_ => {
      first,
      submission,
    })
  })
}

///|
pub fn client_local_node_values_pending_start_originals(
  value : ClientLocalNodeValuesPendingStart,
) -> (
  ClientSubmissionReferenceRecord,
  ClientRequestIdentity,
  @publication.PublicationContract,
) {
  let original = value.first.original
  (original.reference, original.request, original.definition)
}

///|
fn[E] read_node_values_start_submission(
  first : ClientLocalNodeValuesFirstWrite,
  prior : ClientJournalPhysicalRow,
  run_revision : Int64,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
) -> Result[ClientJournalPhysicalRow, E] {
  let original = first.original
  let (target, bound) = client_local_node_values_preparing_point(
    original.reference,
  )
  // Only Preparing can change here. Once the real Ready was selected, later
  // phases must check that same exact row, even if its generation is reused.
  let limit = if prior.revision == original.preparing.revision {
    bound
  } else {
    prior.body.length().to_int64()
  }
  let actual = match read(target.namespace_name, target.key, limit) {
    Ok(Some(row)) if row.key == target.key &&
      row.body.length().to_int64() <= limit => row
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  if actual.revision == prior.revision && actual.body == prior.body {
    return Ok(actual)
  }
  if prior.revision != original.preparing.revision ||
    prior.revision == 9223372036854775807L ||
    actual.revision != prior.revision + 1L {
    return Err(custody_lost)
  }
  // Outer Ready can commit after submit returns admission while this original
  // dispatch awaits authorization or its physical owner. Bind only the
  // canonical initial Ready for the same intent, acceptance and live Run.
  guard decode_client_submitted_journal_row(
      actual.body,
      before_construction=Some(fund_submission),
    )
    is Ok(record) &&
    client_submission_reference_record_wire(record.reference) ==
    client_submission_reference_record_wire(original.reference) &&
    client_submitted_intent_wire(record.intent) ==
    client_submitted_intent_wire(original.intent) &&
    record.run_state_original is None &&
    record.run_state_observation == Some((0L, None)) &&
    record.preparation_problem is None &&
    record.run_admission is Some(admission) &&
    validate_client_submitted_retained_run(
      record.reference,
      admission,
      original.request,
      original.definition,
      run_revision,
    )
    is Ok(_) else {
    return Err(custody_lost)
  }
  Ok(actual)
}

///|
fn[E] read_node_values_start_original(
  first : ClientLocalNodeValuesFirstWrite,
  submission : ClientJournalPhysicalRow,
  revision : Int64,
  body : Bytes,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
) -> Result[(ClientJournalPhysicalRow, ClientJournalPhysicalRow), E] {
  read_node_values_start_submission(
    first, submission, revision, read, fund_submission, custody_lost,
  ).bind(submission => {
    confirm_node_values_exact_row(
      read,
      first.locator.target.namespace_name,
      first.locator.target.key,
      0L,
      first.locator.body,
      custody_lost,
    ).bind(_ => {
      confirm_node_values_exact_row(
        read,
        "client_runs",
        first.run.key,
        revision,
        body,
        custody_lost,
      ).map(run => (submission, run))
    })
  })
}

///|
/// Reobserve the exact pending Run after the external authorization. Physical
/// start has a separate predecessor and uses the original dispatch observation.
pub fn[E] prepare_client_local_node_values_start_step(
  pending : ClientLocalNodeValuesPendingStart,
  requested : ClientRequestIdentity,
  current_authorization : Bool,
  publication : ClientLocalNodeValuesPublicationBinding,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  custody_lost : E,
  dispatch~ : ClientLocalNodeValuesObservedStartStep? = None,
) -> Result[ClientLocalNodeValuesStartStep, ClientLocalNodeValuesStartIssue[E]] {
  if !current_authorization {
    return Err(Start(AuthorizationDenied))
  }
  let original = pending.first.original
  match client_request_identity_relation(requested, original.request) {
    SameRequest => ()
    DifferentRequest => return Err(Start(DifferentRequest))
    ChangedIntent => return Err(Start(ChangedIntent))
  }
  if !physical_equal(publication.definition, original.definition) ||
    publication.body != pending.first.publication.body {
    return Err(ChangedOriginal)
  }
  let (submission, revision, expected) = match dispatch {
    None => (pending.submission, 0L, pending.first.run.body)
    Some(observed) => {
      if !physical_equal(observed.selected.pending, pending) ||
        observed.selected.physical {
        return Err(ChangedOriginal)
      }
      (observed.submission, observed.row.revision, observed.row.body)
    }
  }
  match
    observe_node_request_cancellation(
      original.request,
      original.definition,
      original.reference,
      original.intent,
      read,
      custody_lost,
    ) {
    Ok(false) => ()
    Ok(true) => return Err(RequestCancelled)
    Err(issue) => return Err(Observation(issue))
  }
  let (submission, before) = match
    read_node_values_start_original(
      pending.first,
      submission,
      revision,
      expected,
      read,
      fund_submission,
      custody_lost,
    ) {
    Ok(rows) => rows
    Err(issue) => return Err(Observation(issue))
  }
  guard decode_client_run_journal_row_with_retained_identity(
      before.body,
      original.request,
      original.definition,
      require_retained_identity=true,
      before_construction=Some(fund_decode),
    )
    is Ok((record, Some(policy), Some(observation))) &&
    record.publication_binding == Some(publication.body) &&
    record.checkpoint is None &&
    !record.cancellation_requested() &&
    !record.physical_start_claimed else {
    return Err(ChangedOriginal)
  }
  let definition_cid = @publication.publication_contract_identity(
    original.definition,
  )
  let changed = if dispatch is None {
    match
      prepare_client_run_start(
        requested,
        record.request,
        record.definition,
        definition_cid,
        record.dispatch_reserved,
        current_authorization,
      ) {
      Ok(ReserveDispatch) => { ..record, dispatch_reserved: true, }
      Ok(ReconcileReservedDispatch) => return Err(ChangedOriginal)
      Err(issue) => return Err(Start(issue))
    }
  } else {
    match
      prepare_client_run_physical_start(
        requested,
        record.request,
        record.definition,
        definition_cid,
        record.dispatch_reserved,
        !record.physical_start_claimed,
        current_authorization,
        cancellation_requested=record.cancellation_requested(),
      ) {
      Ok(true) => { ..record, physical_start_claimed: true, }
      Ok(false) => return Err(ChangedOriginal)
      Err(issue) => return Err(Start(issue))
    }
  }
  client_run_journal_row_body(
    changed,
    local_run_policy_originals=Some(policy),
    run_observation_originals=Some(observation),
    before_construction=Some(fund_encode),
  )
  .bind(body => {
    if body.length() > CLIENT_RUN_JOURNAL_BODY_BYTES {
      Err(CapacityExceeded)
    } else {
      Ok({ pending, physical: dispatch is Some(_), before, submission, body, })
    }
  })
  .map_err(issue => Encoding(issue))
}

///|
pub fn client_local_node_values_start_step_rows(
  value : ClientLocalNodeValuesStartStep,
) -> (Array[ClientJournalPhysicalExactRow], ClientJournalPhysicalRow, Bytes) {
  let first = value.pending.first
  let (preparing, _) = client_local_node_values_preparing_point(
    first.original.reference,
  )
  let locator : ClientJournalPhysicalRow = {
    key: first.locator.target.key,
    revision: 0L,
    body: first.locator.body,
  }
  (
    [
      { namespace_name: preparing.namespace_name, row: value.submission, },
      { namespace_name: first.locator.target.namespace_name, row: locator, },
    ],
    value.before,
    value.body,
  )
}

///|
/// A fresh original Read can establish the candidate's durable successor.
/// Only the physical owner knows whether the original transaction returned.
pub fn[E] observe_client_local_node_values_start_step(
  value : ClientLocalNodeValuesStartStep,
  reference : ClientSubmissionReferenceRecord,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
) -> Result[ClientLocalNodeValuesObservedStartStep, E] {
  let first = value.pending.first
  if !client_local_node_values_first_write_matches_reference(first, reference) {
    return Err(custody_lost)
  }
  read_node_values_start_original(
    first,
    value.submission,
    value.before.revision + 1L,
    value.body,
    read,
    fund_submission,
    custody_lost,
  ).map(rows => {
    let (submission, row) = rows
    { selected: value, row, submission, }
  })
}
