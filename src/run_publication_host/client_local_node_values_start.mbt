///|
priv enum ClientLocalNodeRunCompanion {
  Compiled(ClientCompiledRun)
  Effect(ClientEffectRunMaterials)
}

///|
/// The same live pending caller's first accepted Local Run. This observation
/// precedes the existing async authorization and supplies no dispatch grant.
struct ClientLocalNodeValuesPendingStart {
  request : ClientRequestIdentity
  reference : ClientSubmissionReferenceRecord
  intent : ClientSubmittedIntent
  definition : @publication.PublicationContract
  publication : ClientLocalNodeValuesPublicationBinding
  account : ClientLocalNodePolicyAccount
  run : ClientJournalPhysicalRow
  locator : ClientJournalPhysicalMutation
  source_original : ClientJournalPhysicalExactRow?
  submission : ClientJournalPhysicalRow
  preparing_revision : Int64?
  reopened_debug_park : ClientDebugPark?
  companion : ClientLocalNodeRunCompanion
}

///|
struct ClientLocalNodeValuesStartStep {
  pending : ClientLocalNodeValuesPendingStart
  physical : Bool
  retained_reservation : Bool
  before : ClientJournalPhysicalRow
  submission : ClientJournalPhysicalRow
  debug_receipt : ClientJournalPhysicalExactRow?
  body : Bytes
}

///|
struct ClientLocalNodeValuesObservedStartStep {
  selected : ClientLocalNodeValuesStartStep
  row : ClientJournalPhysicalRow
  submission : ClientJournalPhysicalRow
}

///|
pub fn ClientLocalNodeValuesObservedStartStep::revision(self : Self) -> Int64 {
  self.row.revision
}

///|
/// Read the output inventory from the original Task or Model compilation.
pub fn ClientLocalNodeValuesStartStep::captured_result_names(
  self : Self,
  definition : @publication.PublicationContract,
) -> Array[String] {
  let original = self.pending
  guard self.physical &&
    @publication.publication_contract_identity(original.definition) ==
    @publication.publication_contract_identity(definition) &&
    original.companion is Compiled(compiled) else {
    return []
  }
  client_compiled_run_result_names(compiled)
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
  let original = first.original
  let pending = {
    request: original.request,
    reference: original.reference,
    intent: original.intent,
    definition: original.definition,
    publication: first.publication,
    account: first.account,
    run: { key: first.run.key, revision: 0L, body: first.run.body, },
    locator: first.locator,
    source_original: first.owned.source_original.map(row => {
      namespace_name: row.target.namespace_name,
      row: { key: row.target.key, revision: 0L, body: row.body, },
    }),
    submission: original.preparing,
    preparing_revision: Some(original.preparing.revision),
    reopened_debug_park: None,
    companion: Compiled(original.compiled),
  }
  read_node_values_start_submission(
    pending,
    pending.submission,
    0L,
    read,
    fund_submission,
    custody_lost,
  ).bind(submission => {
    confirm_node_values_first_run_rows(first, read, custody_lost).map(_ => {
      ..pending,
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
  (value.reference, value.request, value.definition)
}

///|
/// Re-enter dispatch only with the retained unstarted Values or Source Run.
pub fn client_local_saved_values_resume(
  saved : ClientLocalSavedRunOriginal,
) -> (@publication.PublicationContract, @publication.PublicationContract?)? {
  let (_, run) = saved.run()
  let control = client_run_state_storage_retained_control(saved.snapshot)
  // A retained Debug request needs the explicit control operation even if
  // the process stopped before parking or after a resume acceptance.
  guard !run.physical_start_claimed &&
    !run.cancellation_requested() &&
    run.debug_park is None &&
    client_submitted_intent_execution_profile(saved.snapshot.record.intent) !=
    Debug &&
    !(saved.snapshot.state_original is Some(state) &&
    state.original.is_unpublished_terminal()) &&
    (control is Ok(None) || control is Ok(Some((_, false)))) else {
    return None
  }
  match saved.support() {
    Some(SavedSourceOwnerRequired) => Some((run.definition, None))
    None if run.checkpoint is None &&
      run.effect_material_originals is None &&
      run.task_materials_cid is None &&
      client_request_input_cid(run.request) ==
      source_free_caller_input_intent_cid() =>
      Some((run.definition, Some(saved.policy.retention)))
    _ => None
  }
}

///|
fn[E] confirm_no_saved_source_original(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  let point = client_source_acquisition_original_point(request, definition)
  match
    read(
      point.namespace_name,
      point.key,
      CLIENT_SOURCE_ADMISSION_EVIDENCE_BYTES.to_int64(),
    ) {
    Ok(None) => Ok(())
    Ok(Some(_)) => Err(custody_lost)
    Err(issue) => Err(issue)
  }
}

///|
fn ClientLocalNodeValuesPendingStart::is_restored_values(self : Self) -> Bool {
  self.preparing_revision is None && self.companion is Compiled(_)
}

///|
pub fn[E] restore_client_local_node_values_start(
  saved : ClientLocalSavedRunOriginal,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  publication : ClientLocalNodeValuesPublicationBinding,
  selected : ClientLocalNodeValuesInstalledPolicy,
  proposed : ClientSourceAcquisitionOriginals?,
  retained : @publication.PublicationContract?,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  before_construction : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  custody_lost : E,
  reopen_debug~ : Bool = false,
) -> Result[
  ClientLocalNodeValuesPendingStart,
  ClientLocalNodeValuesStartIssue[E],
] {
  let (row, original) = saved.run()
  let (selection, reopened_debug_park) = if reopen_debug {
    match client_local_saved_debug_entry_resume(saved) {
      Some((_, values_retention, park, _, _, _)) =>
        (Some((original.definition, Some(values_retention))), Some(park))
      None => (None, None)
    }
  } else {
    (client_local_saved_values_resume(saved), None)
  }
  guard selection is Some((_, saved_retention)) &&
    client_request_identity_relation(request, original.request) is SameRequest &&
    @publication.publication_contract_identity(definition) ==
    @publication.publication_contract_identity(original.definition) &&
    client_compiled_run_has_original_definition(compiled, definition) &&
    selected.authority_scope_cid == client_request_authority_scope_cid(request) &&
    physical_equal(publication.definition, definition) &&
    original.publication_binding == Some(publication.body) &&
    capture_client_run_observation_originals(compiled, definition)
    is Ok(observation) else {
    return Err(ChangedOriginal)
  }
  let saved_observation = saved.original.evidence.observation
  if @publication.run_evidence_value_json(observation.prepared()) !=
    @publication.run_evidence_value_json(saved_observation.prepared()) ||
    @publication.run_evidence_value_json(observation.authorization()) !=
    @publication.run_evidence_value_json(saved_observation.authorization()) {
    return Err(ChangedOriginal)
  }
  let acquisition_count = prepared_client_acquisition_count(compiled.owner)
  let original_source = match (saved_retention, proposed, retained) {
    (None, Some(source), None) if acquisition_count ==
      source.acquisitions.length() =>
      match
        confirm_client_saved_source_acquisition_original(
          saved, source, read, before_construction, custody_lost,
        ) {
        Ok(row) => Some(row)
        Err(issue) => return Err(issue)
      }
    (Some(policy), None, Some(retention)) if acquisition_count == 0 &&
      @publication.publication_contract_identity(retention) ==
      @publication.publication_contract_identity(policy) =>
      match
        confirm_no_saved_source_original(
          request, definition, read, custody_lost,
        ) {
        Ok(_) => None
        Err(issue) => return Err(Observation(issue))
      }
    _ => return Err(ChangedOriginal)
  }
  let snapshot = saved.snapshot
  let reference = snapshot.record.reference
  guard client_saved_run_reference_locator(reference, request, definition)
    is Ok((key, body)) else {
    return Err(ChangedOriginal)
  }
  Ok({
    request,
    reference,
    intent: snapshot.record.intent,
    definition,
    publication,
    account: selected.account,
    run: row,
    locator: {
      target: {
        namespace_name: CLIENT_LOCAL_RUN_REFERENCE_INDEX_NAMESPACE,
        key,
      },
      expected_revision: None,
      body,
    },
    source_original: original_source,
    submission: snapshot.submission,
    preparing_revision: None,
    reopened_debug_park,
    companion: Compiled(compiled),
  })
}

///|
fn[E] read_node_values_start_submission(
  original : ClientLocalNodeValuesPendingStart,
  prior : ClientJournalPhysicalRow,
  run_revision : Int64,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
  allow_observation_progress~ : Bool = false,
) -> Result[ClientJournalPhysicalRow, E] {
  let (target, bound) = client_local_node_values_preparing_point(
    original.reference,
  )
  let preparing = original.preparing_revision == Some(prior.revision)
  let limit = if preparing || allow_observation_progress {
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
  guard prior.revision >= 0L &&
    actual.revision > prior.revision &&
    (preparing || allow_observation_progress) else {
    return Err(custody_lost)
  }
  let progress = actual.revision - prior.revision
  // The current canonical Ready must name the same admitted Submission,
  // definition and Run. A status read can advance its separate observation
  // counter while dispatch waits. The Write still guards the actual row.
  guard decode_client_submitted_journal_row(
      actual.body,
      before_construction=Some(fund_submission),
    )
    is Ok(record) &&
    client_submission_reference_record_wire(record.reference) ==
    client_submission_reference_record_wire(original.reference) &&
    client_submitted_intent_wire(record.intent) ==
    client_submitted_intent_wire(original.intent) &&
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
  let (_, _, admitted_revision) = admission
  guard !preparing || admitted_revision == original.run.revision else {
    return Err(custody_lost)
  }
  if preparing &&
    progress == 1L &&
    record.run_state_original is None &&
    record.run_state_observation == Some((0L, None)) {
    return Ok(actual)
  }
  guard allow_observation_progress &&
    record.run_state_observation is Some((observed, Some(_))) &&
    observed >= 0L &&
    observed < 9223372036854775807L else {
    return Err(custody_lost)
  }
  let (previous, ready_advance) = if preparing {
    (0L, 1L)
  } else {
    guard decode_client_submitted_journal_row(
        prior.body,
        before_construction=Some(fund_submission),
      )
      is Ok(previous) &&
      previous.run_admission is Some((_, _, prior_admitted_revision)) &&
      admitted_revision == prior_admitted_revision &&
      previous.run_state_observation is Some((at, key)) &&
      at >= 0L &&
      at < 9223372036854775807L else {
      return Err(custody_lost)
    }
    (if key is Some(_) { at + 1L } else { 0L }, 0L)
  }
  // The first saved observation acquires a key at public revision zero.
  let observations = observed + 1L
  guard observations > previous &&
    observations - previous == progress - ready_advance &&
    inspect_client_saved_submission_state_original(
      record,
      Some(original.definition),
      custody_lost,
      Some(fund_submission),
    )
    is Ok(Some(observation)) &&
    observation.resolve() is Ok(state) &&
    state.status is (@publication.Preparing | @publication.Running) else {
    return Err(custody_lost)
  }
  Ok(actual)
}

///|
fn[E] read_node_values_start_original(
  first : ClientLocalNodeValuesPendingStart,
  submission : ClientJournalPhysicalRow,
  revision : Int64,
  body : Bytes,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
  allow_observation_progress~ : Bool = false,
) -> Result[(ClientJournalPhysicalRow, ClientJournalPhysicalRow), E] {
  if first.source_original is Some(original) {
    match
      confirm_node_values_exact_row(
        read,
        original.namespace_name,
        original.row.key,
        original.row.revision,
        original.row.body,
        custody_lost,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  } else if first.is_restored_values() {
    match
      confirm_no_saved_source_original(
        first.request,
        first.definition,
        read,
        custody_lost,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  read_node_values_start_submission(
    first,
    submission,
    revision,
    read,
    fund_submission,
    custody_lost,
    allow_observation_progress~,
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
  debug_entry~ : ClientCombinedDebugAcceptedEntry? = None,
) -> Result[ClientLocalNodeValuesStartStep, ClientLocalNodeValuesStartIssue[E]] {
  if !current_authorization {
    return Err(Start(AuthorizationDenied))
  }
  let original = pending
  match client_request_identity_relation(requested, original.request) {
    SameRequest => ()
    DifferentRequest => return Err(Start(DifferentRequest))
    ChangedIntent => return Err(Start(ChangedIntent))
  }
  if !physical_equal(publication.definition, original.definition) ||
    publication.body != pending.publication.body {
    return Err(ChangedOriginal)
  }
  let debug = client_submitted_intent_execution_profile(original.intent)
    is Debug
  let (submission, revision, expected, debug_receipt) = match dispatch {
    None if debug_entry is None =>
      (pending.submission, pending.run.revision, pending.run.body, None)
    None => return Err(ChangedOriginal)
    Some(observed) => {
      if !physical_equal(observed.selected.pending, pending) ||
        observed.selected.physical {
        return Err(ChangedOriginal)
      }
      match debug_entry {
        None if !debug =>
          (observed.submission, observed.row.revision, observed.row.body, None)
        Some(entry) if debug &&
          entry.matches_dispatch(
            observed.row,
            reopened=pending.reopened_debug_park is Some(_),
          ) =>
          (
            observed.submission,
            entry.run.revision,
            entry.run.body,
            Some(entry.receipt),
          )
        _ => return Err(ChangedOriginal)
      }
    }
  }
  match
    observe_client_request_cancellation(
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
      pending,
      submission,
      revision,
      expected,
      read,
      fund_submission,
      custody_lost,
      allow_observation_progress=dispatch is Some(_),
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
    (
      record.debug_park is None ||
      (
        dispatch is None &&
        pending.reopened_debug_park is Some(park) &&
        record.debug_park == Some(park)
      )
    ) &&
    !record.cancellation_requested() &&
    !record.physical_start_claimed else {
    return Err(ChangedOriginal)
  }
  let definition_cid = @publication.publication_contract_identity(
    original.definition,
  )
  if dispatch is None && pending.reopened_debug_park is Some(_) {
    guard record.dispatch_reserved else { return Err(ChangedOriginal) }
    return Ok({
      pending,
      physical: false,
      retained_reservation: true,
      before,
      submission,
      debug_receipt: None,
      body: before.body,
    })
  }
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
      Ok(ReconcileReservedDispatch) if pending.is_restored_values() =>
        return Ok({
          pending,
          physical: false,
          retained_reservation: true,
          before,
          submission,
          debug_receipt: None,
          body: before.body,
        })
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
      Ok({
        pending,
        physical: dispatch is Some(_),
        retained_reservation: false,
        before,
        submission,
        debug_receipt,
        body,
      })
    }
  })
  .map_err(issue => Encoding(issue))
}

///|
pub fn client_local_node_values_start_step_rows(
  value : ClientLocalNodeValuesStartStep,
) -> (Array[ClientJournalPhysicalExactRow], ClientJournalPhysicalRow, Bytes) {
  let first = value.pending
  let (preparing, _) = client_local_node_values_preparing_point(first.reference)
  let locator : ClientJournalPhysicalRow = {
    key: first.locator.target.key,
    revision: 0L,
    body: first.locator.body,
  }
  let guards : Array[ClientJournalPhysicalExactRow] = [
    { namespace_name: preparing.namespace_name, row: value.submission, },
    { namespace_name: first.locator.target.namespace_name, row: locator, },
  ]
  if first.source_original is Some(row) {
    guards.push(row)
  }
  if value.debug_receipt is Some(row) {
    guards.push(row)
  }
  (guards, value.before, value.body)
}

///|
/// The Sample start shares the physical Run claim's Write. The profile
/// supplies its own checked compilation and original admission identities.
pub fn client_local_node_values_sample_start(
  value : ClientLocalNodeValuesStartStep,
  compiled : ClientCompiledRun,
  control_admission_cid : String,
  resolved_profile_cid : String,
  fund : (Int32, Int32, Int32) -> Bool,
) -> ClientJournalPhysicalMutation? {
  let pending = value.pending
  let revision = value.before.revision + 1L
  guard value.physical &&
    value.debug_receipt is Some(_) &&
    pending.companion is Compiled(original) &&
    physical_equal(compiled, original) else {
    return None
  }
  client_relation_sample_start_write(
    pending.request,
    pending.definition,
    pending.intent,
    revision,
    control_admission_cid,
    resolved_profile_cid,
    fund,
  )
}

///|
/// Both Journal owners supply their checked driver and the physical claim's
/// revision. No Sample can be attached to a mere dispatch reservation.
pub fn client_relation_sample_start_write(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  intent : ClientSubmittedIntent,
  revision : Int64,
  control_admission_cid : String,
  resolved_profile_cid : String,
  fund : (Int32, Int32, Int32) -> Bool,
) -> ClientJournalPhysicalMutation? {
  guard revision > 0L &&
    revision <= 2147483647L &&
    @publication.run_definition_namespace(definition) is Some(namespace_id) &&
    fund(SAMPLE_START_HEADER_BYTES + @utf8.encode(namespace_id).length(), 1, 1) &&
    encode_client_relation_sample_start({
      run_definition_cid: @publication.publication_contract_identity(definition),
      authority_scope_cid: client_request_authority_scope_cid(request),
      submitted_intent_cid: client_submitted_intent_cid(intent),
      control_admission_cid,
      resolved_profile_cid,
      namespace_id,
      start_revision: revision.to_int(),
    })
    is Some(body) else {
    return None
  }
  Some({
    target: {
      namespace_name: CLIENT_RELATION_SAMPLE_STARTS,
      key: client_request_scope_cid(request),
    },
    expected_revision: None,
    body,
  })
}

///|
pub fn ClientLocalNodeValuesStartStep::retained_reservation(
  self : Self,
) -> Bool {
  self.retained_reservation
}

///|
/// Borrow the immutable Source acquisition selected by this Run's physical
/// start. The caller must compare the row inside the capture's Write.
pub fn ClientLocalNodeValuesStartStep::source_capture_original(
  self : Self,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> ClientJournalPhysicalExactRow? {
  guard self.physical &&
    client_request_identity_relation(request, self.pending.request)
    is SameRequest &&
    @publication.publication_contract_identity(definition) ==
    @publication.publication_contract_identity(self.pending.definition) else {
    return None
  }
  self.pending.source_original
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
  let first = value.pending
  if client_submission_reference_record_wire(first.reference) !=
    client_submission_reference_record_wire(reference) {
    return Err(custody_lost)
  }
  if value.debug_receipt is Some({ namespace_name, row, }) {
    match
      confirm_node_values_exact_row(
        read,
        namespace_name,
        row.key,
        row.revision,
        row.body,
        custody_lost,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  read_node_values_start_original(
    first,
    value.submission,
    value.before.revision + (if value.retained_reservation { 0L } else { 1L }),
    value.body,
    read,
    fund_submission,
    custody_lost,
  ).map(rows => {
    let (submission, row) = rows
    { selected: value, row, submission, }
  })
}
