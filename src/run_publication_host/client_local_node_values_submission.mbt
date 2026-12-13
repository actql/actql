///|
/// The original Submission and any internally accepted Run from one scoped
/// physical observation. The locator is part of the same Run evidence.
struct ClientLocalNodeValuesSubmission {
  snapshot : ClientSavedSubmissionSnapshot
  locator : ClientJournalPhysicalRow?
  authority : ClientJournalPhysicalRow
  clock : ClientNodeSubmissionEpochClock
  restart : ClientSubmittedJournalRestart?
}

///|
struct ClientLocalNodeValuesReadyWrite {
  original : ClientLocalNodeValuesSubmission
  successor : ClientSavedSubmissionSnapshot
  ready : ClientJournalPhysicalMutation
  next_authority : Bytes?
  lookup_deadline : ClientJournalPhysicalMutation?
  retained_lookup_deadline : ClientJournalPhysicalRow?
}

///|
pub(all) enum ClientLocalNodeValuesReadyIssue {
  ChangedOriginal
  ChangedOutcome
  Encoding(ClientJournalEncodingIssue)
}

///|
/// Observe through the current, authenticated reference and one original
/// Read or Write loan. A Preparing row can have an internal Run; observing it
/// leaves the external submission phase and existing execution owner intact.
pub fn[E] read_client_local_node_values_submission(
  namespace_id : String,
  reference : ClientSubmissionReferenceRecord,
  clock : ClientNodeSubmissionEpochClock,
  authority : ClientJournalPhysicalRow,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_run : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
  lookup_only~ : Bool = false,
  retained~ : (
    ClientLocalNodeValuesInstalledPolicy,
    (Int32, Int32, Int32) -> Result[Unit, E],
    (Int64) -> Result[Unit, E],
  )? = None,
) -> Result[ClientLocalNodeValuesSubmission?, E] {
  let epoch = client_submission_reference_record_epoch(reference)
  if client_submission_epoch_token_wire(epoch) !=
    client_submission_epoch_token_wire(clock.epoch) ||
    !client_node_submission_epoch_clock_custody_matches(clock, authority) {
    return Err(custody_lost)
  }
  let (target, bound) = client_local_node_values_preparing_point(reference)
  let submission = match read(target.namespace_name, target.key, bound) {
    Ok(None) => return Ok(None)
    Ok(Some(row)) if row.key == target.key &&
      row.revision >= 0L &&
      row.body.length().to_int64() <= bound => row
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  guard clock.validity is (Admissible | Expired) else {
    return Err(custody_lost)
  }
  let construction_refused = Ref(false)
  let record = match
    decode_client_submitted_journal_row(
      submission.body,
      before_construction=Some(stage => {
        let funded = fund_submission(stage)
        construction_refused.val = funded is Err(_)
        funded
      }),
    ) {
    Ok(record) => record
    // A malformed original leaves public history unresolved. An allocation
    // or current-authority refusal from the observer still fails the read.
    Err(_) if lookup_only && !construction_refused.val => return Ok(None)
    Err(_) => return Err(custody_lost)
  }
  guard client_submission_reference_record_wire(record.reference) ==
    client_submission_reference_record_wire(reference) else {
    return Err(custody_lost)
  }
  let restart = match record.restart_cid {
    None => None
    Some(_) => {
      let binding = match
        read(
          CLIENT_SUBMISSION_RESTART_NAMESPACE,
          target.key,
          CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match verify_client_submitted_journal_restart(record, binding) {
        Ok(value) => value
        Err(_) => return Err(custody_lost)
      }
    }
  }
  let empty : ClientSavedSubmissionSnapshot = {
    record,
    submission,
    run: None,
    inspection: None,
    physical_start_unclaimed: false,
    effect_start_without_checkpoint: false,
    state_original: None,
    task_materials: None,
    physically_unstarted: false,
  }
  if record.preparation_problem is Some(_) {
    return confirm_client_saved_initial_problem_attempt(
      empty, namespace_id, read, custody_lost,
    ).map(_ => {
      Some({ snapshot: empty, locator: None, authority, clock, restart, })
    })
  }
  let scope_cid = client_submission_epoch_token_authority_scope_cid(epoch)
  guard @request_scope.prepare_logical_request_scope(scope_cid, target.key, 256)
    is Ok(scope) else {
    return Err(custody_lost)
  }
  let run_key = @request_scope.logical_request_scope_cid(scope)
  let run = match
    read("client_runs", run_key, CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()) {
    Ok(None) if record.run_admission is None =>
      return Ok(
        Some({ snapshot: empty, locator: None, authority, clock, restart, }),
      )
    // A public history lookup is passive when the exact accepted Run row
    // disappeared. Submit and mutation paths must still refuse the lost original.
    Ok(None) if lookup_only &&
      record.run_admission is Some((scope, _, _)) &&
      client_request_scope_cid(scope) == run_key => return Ok(None)
    Ok(Some(row)) if row.key == run_key => row
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  guard retained is Some((policy, fund_nested, fund_tasks)) else {
    return Err(custody_lost)
  }
  read_client_local_node_retained_submission(
    namespace_id, scope_cid, record, submission, run, policy, read, fund_run, fund_nested,
    fund_tasks, custody_lost,
  ).map(original => {
    let (selected, locator) = original
    Some({
      snapshot: selected.snapshot,
      locator: Some(locator),
      authority,
      clock,
      restart,
    })
  })
}

///|
/// The caller has authenticated the saved Reference and observed these two
/// exact rows within one live Read. Reuse the full saved Run validator and
/// pass its inspection to the original joint reader.
fn[E] read_client_local_node_retained_submission(
  namespace_id : String,
  scope_cid : String,
  record : ClientSubmittedJournalEncoding,
  submission : ClientJournalPhysicalRow,
  run : ClientJournalPhysicalRow,
  policy : ClientLocalNodeValuesInstalledPolicy,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_run : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_nested : (Int32, Int32, Int32) -> Result[Unit, E],
  fund_tasks : (Int64) -> Result[Unit, E],
  custody_lost : E,
) -> Result[(ClientLocalSavedRunOriginal, ClientJournalPhysicalRow), E] {
  guard record.preparation_problem is None &&
    policy.referenced_scope(scope_cid) is (CurrentScope | RetainedSourceScope) else {
    return Err(custody_lost)
  }
  let reference = record.reference
  let wire = @utf8.encode(client_submission_reference_record_wire(reference))
  let read_locator = definition_cid => {
    let key = client_saved_run_reference_locator_key(
      namespace_id, scope_cid, definition_cid,
    )
    match read("client_run_reference_index", key, wire.length().to_int64()) {
      Ok(Some(row)) if row.key == key && row.revision == 0L && row.body == wire =>
        Ok(row)
      Err(issue) => Err(issue)
      _ => Err(custody_lost)
    }
  }
  let retained_locator = match record.run_admission {
    Some((_, definition_cid, _)) =>
      match read_locator(definition_cid) {
        Ok(locator) => Some((definition_cid, locator))
        Err(issue) => return Err(issue)
      }
    None => None
  }
  let read_original = (namespace_name, key) => {
    if namespace_name == "client_runs" {
      return if key == run.key { Ok(Some(run)) } else { Err(custody_lost) }
    }
    guard client_saved_run_reference_point_extent(
        namespace_name,
        CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
      )
      is Some(extent) else {
      return Err(custody_lost)
    }
    read(namespace_name, key, extent)
  }
  let selection = match
    inspect_client_local_saved_run_reference(
      reference,
      run,
      record.intent,
      policy.saved_policy(),
      read_original,
      fund_run,
      custody_lost,
      fund_nested=Some(fund_nested),
    ) {
    Ok(selection) => selection
    Err(issue) => return Err(issue)
  }
  let selected = selection.inspection
  guard @publication.run_definition_namespace(selected.definition) ==
    Some(namespace_id) else {
    return Err(custody_lost)
  }
  let definition_cid = @publication.publication_contract_identity(
    selected.definition,
  )
  let locator = match retained_locator {
    Some((expected, locator)) if expected == definition_cid => locator
    Some(_) => return Err(custody_lost)
    None =>
      match read_locator(definition_cid) {
        Ok(locator) => locator
        Err(issue) => return Err(issue)
      }
  }
  let no_task : ClientTaskMaterialsOriginal[Unit]? = None
  read_decoded_client_saved_submission_row(
    submission,
    record,
    read_original,
    (_, _) => Ok(selected),
    custody_lost,
    no_task,
    fund_task_read=Some(fund_tasks),
    internally_accepted=Some((run, selected)),
  )
  .bind(selection.complete)
  .map(original => (original, locator))
}

///|
/// The observed outer record and the accepted Run's current control revision.
/// Only the durable outer admission may be rendered by the Saved wire view.
pub fn client_local_node_values_submission_originals(
  value : ClientLocalNodeValuesSubmission,
) -> (ClientSavedSubmissionSnapshot, (String, Int64)?) {
  let snapshot = value.snapshot
  let run = match (snapshot.run, snapshot.inspection) {
    (Some(row), Some(original)) =>
      Some(
        (
          @publication.publication_contract_identity(original.definition),
          row.revision,
        ),
      )
    _ => None
  }
  (snapshot, run)
}

///|
/// Project a completed admission without adopting a Preparing row or
/// refreshing its clock. The original bounded Read already authenticated
/// the reference and selected the Run.
pub fn client_local_node_values_replay_admission(
  value : ClientLocalNodeValuesSubmission,
  namespace_id : String,
  authority_scope_cid : String,
) -> Result[(String, String)?, ClientSavedSubmissionViewIssue] {
  let snapshot = value.snapshot
  guard snapshot.record.run_admission is Some(_) &&
    snapshot.run is Some(_) &&
    snapshot.inspection is Some(original) &&
    @publication.run_definition_namespace(original.definition) ==
    Some(namespace_id) &&
    client_request_authority_scope_cid(original.request) == authority_scope_cid else {
    return Ok(None)
  }
  client_saved_submission_admission_wire(snapshot).map(wire => {
    Some((client_submitted_intent_cid(snapshot.record.intent), wire))
  })
}

///|
/// Select the Ready CAS after the ordinary submit/refresh reply and current
/// authorization. The caller reobserves under the original Write after those
/// awaits. The reply's admission revision is retained, even if Run advanced.
pub fn prepare_client_local_node_values_ready_write(
  observed : ClientLocalNodeValuesSubmission,
  expected_preparing : ClientJournalPhysicalRow,
  intent_cid : String,
  definition_cid : String,
  admission_revision : Int64,
  before_construction : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  request_observed_at~ : String? = None,
  read_deadline~ : ((String, String, Int64) -> Result[
    ClientJournalPhysicalRow?,
    Unit,
  ])? = None,
) -> Result[ClientLocalNodeValuesReadyWrite?, ClientLocalNodeValuesReadyIssue] {
  let current = observed.snapshot
  let record = current.record
  guard current.run is Some(run) &&
    current.inspection is Some(inspection) &&
    observed.locator is Some(_) &&
    client_submitted_intent_cid(record.intent) == intent_cid &&
    admission_revision <= 9007199254740991L &&
    validate_client_submitted_retained_run(
      record.reference,
      (inspection.request, definition_cid, admission_revision),
      inspection.request,
      inspection.definition,
      run.revision,
    )
    is Ok(_) else {
    return Err(ChangedOutcome)
  }
  if record.run_admission is Some(_) {
    return Ok(None)
  }
  if current.submission.key != expected_preparing.key ||
    current.submission.revision != expected_preparing.revision ||
    current.submission.body != expected_preparing.body ||
    expected_preparing.revision == 9223372036854775807L ||
    !client_submitted_intent_transition("preparing", "ready") {
    return Err(ChangedOriginal)
  }
  guard client_node_submission_epoch_floor_body(
      observed.clock,
      observed.authority.revision,
    )
    is Ok(next_authority) else {
    return Err(ChangedOriginal)
  }
  let admission = (inspection.request, definition_cid, admission_revision)
  // Only this original Preparing-to-Ready CAS issues the initial observation
  // sequence. Merely reading a retained historical Ready row issues nothing.
  let run_state_observation : (Int64, String?)? = Some((0L, None))
  let ready = match
    prepare_client_first_run_ready_mutation(
      record.reference,
      record.intent,
      admission,
      expected_preparing.revision,
      InitializeSavedObservation,
      restart_cid=record.restart_cid,
      before_construction=Some(before_construction),
    ) {
    Ok(row) if row.body.length() <= CLIENT_SUBMITTED_JOURNAL_BODY_BYTES => row
    Ok(_) => return Err(Encoding(CapacityExceeded))
    Err(issue) => return Err(Encoding(issue))
  }
  // Source Runs bind the lookup deadline at the first Write, before acquisition.
  let retained_lookup_deadline = if read_deadline is Some(read) &&
    client_request_input_cid(inspection.request) !=
    source_free_caller_input_intent_cid() {
    let key = client_request_scope_cid(inspection.request)
    match
      read(
        CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE,
        key,
        CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES.to_int64(),
      ) {
      Ok(None) => None
      Ok(Some(row)) if row.key == key &&
        row.revision == 0L &&
        row.body.length() == CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES &&
        client_request_lookup_deadline_expiry(
          record.reference,
          definition_cid,
          row,
        )
        is Some(_) => Some(row)
      _ => return Err(ChangedOriginal)
    }
  } else {
    None
  }
  let lookup_deadline = match (retained_lookup_deadline, request_observed_at) {
    (None, Some(observed_at)) =>
      match
        prepare_client_request_lookup_deadline(
          record.reference,
          inspection.request,
          definition_cid,
          observed_at,
          before_construction,
        ) {
        Ok(value) => Some(value)
        Err(issue) => return Err(Encoding(issue))
      }
    _ => None
  }
  let successor = {
    ..current,
    record: { ..record, run_admission: Some(admission), run_state_observation, },
    submission: {
      ..current.submission,
      revision: expected_preparing.revision + 1L,
      body: ready.body,
    },
  }
  Ok(
    Some({
      original: observed,
      successor,
      ready,
      next_authority,
      lookup_deadline,
      retained_lookup_deadline,
    }),
  )
}

///|
pub fn client_local_node_values_ready_write_guards(
  value : ClientLocalNodeValuesReadyWrite,
) -> Array[ClientJournalPhysicalExactRow] {
  let current = value.original.snapshot
  let (authority, _, _) = client_node_submission_preparing_points()
  let (target, _) = client_local_node_values_preparing_point(
    current.record.reference,
  )
  let guards : Array[ClientJournalPhysicalExactRow] = [
    { namespace_name: authority.namespace_name, row: value.original.authority, },
    { namespace_name: target.namespace_name, row: current.submission, },
    { namespace_name: "client_runs", row: current.run.unwrap(), },
    {
      namespace_name: "client_run_reference_index",
      row: value.original.locator.unwrap(),
    },
  ]
  if value.retained_lookup_deadline is Some(row) {
    guards.push({
      namespace_name: CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE,
      row,
    })
  }
  guards
}

///|
/// The first Effect Run and its Ready record share a Write along with the
/// same epoch floor and lookup deadline as an ordinary Ready transition.
pub fn[E] prepare_client_local_node_effect_first_write(
  observed : ClientLocalNodeValuesSubmission,
  candidate : ClientEffectRunJournalAppend,
  installed_policy : ClientLocalNodeValuesInstalledPolicy,
  request_observed_at : String,
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
  custody_lost : E,
) -> Result[
  (ClientLocalNodeValuesPendingStart, String, ClientJournalPhysicalWritePlan),
  ClientRunJournalAppendIssue[E],
] {
  guard observed.clock.validity is Admissible &&
    physical_equal(observed.snapshot.submission, candidate.preparing) &&
    candidate.node_original is Some((publication, materials)) &&
    client_node_submission_epoch_floor_body(
      observed.clock,
      observed.authority.revision,
    )
    is Ok(next_authority) else {
    return Err(InvalidOriginal)
  }
  let locators = match
    prepare_client_saved_run_locators(
      observed.snapshot.record.reference,
      candidate.request,
      candidate.definition,
      read,
      _ => Err(custody_lost),
    ) {
    Ok(locators) => locators
    Err(Observation(issue)) => return Err(Observation(issue))
    Err(_) => return Err(InvalidOriginal)
  }
  guard candidate.write_plan(locators) is Some(plan) &&
    locators.by_definition is Some(locator) else {
    return Err(ForeignRun)
  }
  let admission_wire = match
    client_saved_run_admission_wire(candidate.request, candidate.definition, 0L) {
    Ok(wire) => wire
    Err(_) => return Err(Encoding(ClientJournalEncodingIssue::Encoding))
  }
  let deadline = match
    prepare_client_request_lookup_deadline(
      observed.snapshot.record.reference,
      candidate.request,
      locators.by_id.definition_cid,
      request_observed_at,
      fund,
    ) {
    Ok(row) => row
    Err(issue) => return Err(Encoding(issue))
  }
  let (authority, _, _) = client_node_submission_preparing_points()
  let guards = Array::from_fixed_array(plan.guards)
  guards.push({
    namespace_name: authority.namespace_name,
    row: observed.authority,
  })
  let mutations = Array::from_fixed_array(plan.mutations)
  if next_authority is Some(body) {
    mutations.push({
      target: authority,
      expected_revision: Some(observed.authority.revision),
      body,
    })
  }
  mutations.push(deadline)
  let pending : ClientLocalNodeValuesPendingStart = {
    request: candidate.request,
    reference: observed.snapshot.record.reference,
    intent: observed.snapshot.record.intent,
    definition: candidate.definition,
    publication,
    account: installed_policy.account,
    run: { key: candidate.run.key, revision: 0L, body: candidate.run.body, },
    locator,
    source_original: None,
    submission: {
      key: candidate.ready.target.key,
      revision: candidate.ready.successor_revision(),
      body: candidate.ready.body,
    },
    preparing_revision: None,
    reopened_debug_park: None,
    companion: Effect(materials),
  }
  Ok(
    (
      pending,
      admission_wire,
      {
        guards: FixedArray::from_array(guards),
        mutations: FixedArray::from_array(mutations),
        exact_replacement: None,
      },
    ),
  )
}

///|
/// Visit the optional epoch floor and lookup deadline ahead of the Ready
/// CAS. Every mutation belongs to the same guarded physical transaction.
pub fn visit_client_local_node_values_ready_writes(
  value : ClientLocalNodeValuesReadyWrite,
  write : (String, String, Int64?, Bytes) -> Bool,
) -> Bool {
  let (authority, _, _) = client_node_submission_preparing_points()
  if value.next_authority is Some(body) &&
    !write(
      authority.namespace_name,
      authority.key,
      Some(value.original.authority.revision),
      body,
    ) {
    return false
  }
  if value.lookup_deadline is Some(original) &&
    !write(
      original.target.namespace_name,
      original.target.key,
      original.expected_revision,
      original.body,
    ) {
    return false
  }
  write(
    value.ready.target.namespace_name,
    value.ready.target.key,
    value.ready.expected_revision,
    value.ready.body,
  )
}

///|
/// The original Write owner transfers this successor only after the exact
/// CAS, physical COMMIT and scope return have all been acknowledged.
pub fn client_local_node_values_ready_write_successor(
  value : ClientLocalNodeValuesReadyWrite,
) -> ClientSavedSubmissionSnapshot {
  value.successor
}

///|
pub fn client_local_node_values_ready_write_matches_reference(
  value : ClientLocalNodeValuesReadyWrite,
  reference : ClientSubmissionReferenceRecord,
) -> Bool {
  client_submission_reference_record_wire(
    value.original.snapshot.record.reference,
  ) ==
  client_submission_reference_record_wire(reference)
}

///|
/// On an ambiguous return, compare the exact successor against a fresh
/// authorized observation. It can include a later revision of the same Run.
pub fn confirm_client_local_node_values_ready_write(
  value : ClientLocalNodeValuesReadyWrite,
  observed : ClientLocalNodeValuesSubmission,
  read_deadline~ : ((String, String, Int64) -> ClientJournalPhysicalRow?)? = None,
) -> ClientSavedSubmissionSnapshot? {
  let actual = observed.snapshot
  let expected = value.successor.submission
  if actual.submission.key == expected.key &&
    actual.submission.revision == expected.revision &&
    actual.submission.body == expected.body &&
    client_node_submission_epoch_floor_acknowledged(
      value.original.authority,
      value.next_authority,
      observed.authority,
    ) {
    let deadline = match value.lookup_deadline {
      Some(expected) =>
        Some({ key: expected.target.key, revision: 0L, body: expected.body, })
      None => value.retained_lookup_deadline
    }
    if deadline is Some(expected) {
      guard read_deadline is Some(read) &&
        read(
          CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE,
          expected.key,
          expected.body.length().to_int64(),
        )
        is Some(row) &&
        row.key == expected.key &&
        row.revision == expected.revision &&
        row.body == expected.body else {
        return None
      }
    }
    Some(actual)
  } else {
    None
  }
}

///|
pub fn client_local_node_values_submission_restart(
  value : ClientLocalNodeValuesSubmission,
) -> (String, String)? {
  value.restart.map(restart => (restart.previous.wire, restart.acknowledgement))
}

///|
pub fn client_local_node_values_submission_restart_matches(
  value : ClientLocalNodeValuesSubmission,
  expected : ClientSubmittedJournalRestart?,
) -> Bool {
  match (value.restart, expected) {
    (None, None) => true
    (Some(retained), Some(expected)) =>
      retained.previous.wire == expected.previous.wire &&
      retained.fresh.wire == expected.fresh.wire &&
      retained.actor == expected.actor &&
      retained.intent_cid == expected.intent_cid &&
      retained.acknowledgement == expected.acknowledgement
    _ => false
  }
}
